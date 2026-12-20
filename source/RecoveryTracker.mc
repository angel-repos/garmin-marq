import Toybox.ActivityMonitor;
import Toybox.Application;
import Toybox.Lang;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.UserProfile;

// Seguimiento de recuperacion tras el ultimo entreno.
//  - Hasta 4 h despues del entreno: cuenta atras en horas ("-3h").
//  - Despues: mide el "suelo" de pulso (menor media de 10 muestras en las ultimas 2 h),
//    lo compara con el basal personal aprendido y estima las horas que faltan.
// Todo se recalcula como mucho cada 5 minutos y se guarda en Application.Storage.
class RecoveryTracker {

    private const GATE = 14400;       // 4 h en segundos
    private const WINDOW = 10;        // muestras por ventana para el suelo
    private const PERIOD = 300;       // recalculo cada 5 min
    private const POINT_GAP = 900;    // un punto de la serie cada 15 min
    private const MAX_POINTS = 16;
    private const MAX_LOG = 10;

    private var lastAt as Number = 0;
    private var floorNow as Number or Null = null;
    private var slope as Float or Null = null;   // lpm por hora (negativo = bajando)
    private var baseline as Float or Null = null;
    private var anomalies as Number = 0;
    private var dayKey as Number or Null = null;
    private var dayFloor as Number or Null = null;
    private var okCount as Number = 0;
    private var okEnd as Number or Null = null;
    private var log as Array<Number> = [] as Array<Number>;    // segundos hasta recuperar, por entreno
    private var series as Array<Number> = [] as Array<Number>; // [ts, suelo, ts, suelo...]

    function initialize() {
        load();
    }

    function update(now as Number, lastEnd as Number or Null, margin as Number) as Void {
        if (lastAt != 0 && now >= lastAt && now - lastAt < PERIOD) {
            return;
        }
        lastAt = now;

        if (lastEnd != null && now - lastEnd < GATE) {
            // Dentro de la puerta de 4 h: no se mide ni se aprende nada
            floorNow = null;
            slope = null;
            okCount = 0;
            series = [] as Array<Number>;
            return;
        }

        process(now, lastEnd, margin, restFloor());
    }

    // Parte de update() que usa el suelo ya medido (separada para poder probarla).
    function process(now as Number, lastEnd as Number or Null, margin as Number, f as Number or Null) as Void {
        floorNow = f;
        if (f == null) {
            return;
        }
        updateDay(f);
        addPoint(now, f);
        slope = computeSlope(now);

        var base = effectiveBase();
        if (base != null) {
            if (f <= base + margin) {
                okCount++;
            } else {
                okCount = 0;
            }
            if (okCount >= 2 && lastEnd != null && okEnd != lastEnd) {
                addLog(now - lastEnd - 2 * PERIOD);
                okEnd = lastEnd;
            }
        }
        save();
    }

    // Solo para pruebas
    function setBaseline(b as Float or Null) as Void {
        baseline = b;
    }

    function text(now as Number, lastEnd as Number or Null, margin as Number) as String {
        if (lastEnd == null) {
            return "--";
        }
        var el = now - lastEnd;
        if (el < GATE) {
            var h = (GATE - el + 3599) / 3600;
            return "-" + h.format("%d") + "h";
        }
        var base = effectiveBase();
        if (floorNow == null) {
            return "?1";   // sin suficientes muestras de pulso en las ultimas 2 h
        }
        if (base == null) {
            return "?2";   // sin basal todavia
        }
        var gap = floorNow - (base + margin);
        if (gap <= 0) {
            return okCount >= 2 ? "OK" : "<1h";
        }
        var eta = null;
        if (slope != null && slope < -0.3) {
            eta = gap / (0.0 - slope);
        } else {
            var typ = median();
            if (typ != null) {
                eta = (typ - el) / 3600.0;
            } else {
                // Sin pendiente ni entrenos previos: ritmo supuesto de 4 lpm/hora
                eta = gap / 4.0;
            }
        }
        if (eta > 24) {
            return ">24h";
        }
        var n = eta.toNumber();
        if (eta > n) {
            n++;
        }
        if (n < 1) {
            n = 1;
        }
        return "~" + n.format("%d") + "h";
    }

    // Basal: el aprendido (media movil de tus suelos diarios) o, al principio, el pulso
    // en reposo que da Garmin.
    private function effectiveBase() as Float or Null {
        if (baseline != null) {
            return baseline;
        }
        var p = UserProfile.getProfile();
        if (p != null && p.restingHeartRate != null) {
            return p.restingHeartRate.toFloat();
        }
        // Primer dia, sin basal aun: provisional = mejor suelo visto hoy
        if (dayFloor != null) {
            return dayFloor.toFloat();
        }
        return null;
    }

    // Menor media de WINDOW muestras seguidas en las ultimas 2 h: es el pulso en reposo
    // porque el movimiento solo sube la media.
    private function restFloor() as Number or Null {
        var it = ActivityMonitor.getHeartRateHistory(new Time.Duration(7200), true);
        if (it == null) {
            return null;
        }
        var buf = [] as Array<Number>;
        for (var i = 0; i < WINDOW; i++) {
            buf.add(0);
        }
        var n = 0;
        var idx = 0;
        var sum = 0;
        var best = null;
        var seen = 0;
        var s = it.next();
        while (s != null && seen < 1500) {
            var v = s.heartRate;
            if (v != null && v != ActivityMonitor.INVALID_HR_SAMPLE) {
                if (n >= WINDOW) {
                    sum -= buf[idx];
                } else {
                    n++;
                }
                buf[idx] = v;
                sum += v;
                idx = (idx + 1) % WINDOW;
                if (n >= WINDOW) {
                    var avg = sum.toFloat() / WINDOW;
                    if (best == null || avg < best) {
                        best = avg;
                    }
                }
            }
            seen++;
            s = it.next();
        }
        if (best == null) {
            // Menos de WINDOW muestras validas: media de las que haya si son al menos 3
            if (n < 3) {
                return null;
            }
            return (sum.toFloat() / n + 0.5).toNumber();
        }
        return (best + 0.5).toNumber();
    }

    // Mejor suelo del dia -> se incorpora al basal al cambiar de dia (media movil de ~14 dias).
    private function updateDay(f as Number) as Void {
        var info = Gregorian.info(Time.now(), Time.FORMAT_SHORT);
        var key = info.year * 10000 + info.month * 100 + info.day;
        if (dayKey == null) {
            dayKey = key;
            dayFloor = f;
        } else if (key != dayKey) {
            foldDay(dayFloor);
            dayKey = key;
            dayFloor = f;
        } else if (dayFloor == null || f < dayFloor) {
            dayFloor = f;
        }
    }

    private function foldDay(df as Number or Null) as Void {
        if (df == null) {
            return;
        }
        if (baseline == null) {
            baseline = df.toFloat();
            anomalies = 0;
            return;
        }
        var delta = df - baseline;
        if (delta > 10 || delta < -10) {
            // Dia anomalo (enfermedad, alcohol, mala noche...): no mueve el basal,
            // salvo que se repita 3 dias seguidos.
            anomalies++;
            if (anomalies >= 3) {
                baseline = df.toFloat();
                anomalies = 0;
            }
        } else {
            baseline = baseline + delta / 14.0;
            anomalies = 0;
        }
    }

    private function addPoint(now as Number, f as Number) as Void {
        var n = series.size();
        if (n >= 2 && now - series[n - 2] < POINT_GAP) {
            return;
        }
        series.add(now);
        series.add(f);
        while (series.size() > MAX_POINTS * 2) {
            series = series.slice(2, series.size()) as Array<Number>;
        }
    }

    // Pendiente (lpm/h) del suelo en las ultimas 2 h por minimos cuadrados.
    private function computeSlope(now as Number) as Float or Null {
        var c = 0;
        var sx = 0.0;
        var sy = 0.0;
        var sxx = 0.0;
        var sxy = 0.0;
        var tmin = null;
        var tmax = null;
        for (var i = 0; i + 1 < series.size(); i += 2) {
            var t = series[i];
            if (now - t > 7200) {
                continue;
            }
            var x = (t - now) / 3600.0;
            var y = series[i + 1].toFloat();
            c++;
            sx += x;
            sy += y;
            sxx += x * x;
            sxy += x * y;
            if (tmin == null || t < tmin) {
                tmin = t;
            }
            if (tmax == null || t > tmax) {
                tmax = t;
            }
        }
        if (c < 3 || tmax - tmin < 1800) {
            return null;
        }
        var den = c * sxx - sx * sx;
        if (den < 0.000001) {
            return null;
        }
        return (c * sxy - sx * sy) / den;
    }

    private function addLog(secs as Number) as Void {
        if (secs < 0) {
            secs = 0;
        }
        log.add(secs);
        while (log.size() > MAX_LOG) {
            log = log.slice(1, log.size()) as Array<Number>;
        }
    }

    // Mediana del tiempo que has tardado en recuperarte en entrenos anteriores.
    private function median() as Number or Null {
        var n = log.size();
        if (n == 0) {
            return null;
        }
        var a = [] as Array<Number>;
        for (var i = 0; i < n; i++) {
            var v = log[i];
            var j = a.size();
            a.add(v);
            while (j > 0 && a[j - 1] > v) {
                a[j] = a[j - 1];
                j--;
            }
            a[j] = v;
        }
        return a[n / 2];
    }

    private function load() as Void {
        try {
            var d = Application.Storage.getValue("rec");
            if (d == null || !(d instanceof Dictionary)) {
                return;
            }
            var b = d["bl"];
            if (b != null && (b instanceof Float || b instanceof Number)) {
                baseline = b.toFloat();
            }
            if (d["an"] instanceof Number) { anomalies = d["an"]; }
            if (d["dk"] instanceof Number) { dayKey = d["dk"]; }
            if (d["df"] instanceof Number) { dayFloor = d["df"]; }
            if (d["ok"] instanceof Number) { okCount = d["ok"]; }
            if (d["oe"] instanceof Number) { okEnd = d["oe"]; }
            if (d["lg"] instanceof Array) { log = d["lg"] as Array<Number>; }
            if (d["sr"] instanceof Array) { series = d["sr"] as Array<Number>; }
        } catch (e) {
            // datos corruptos: se empieza de cero
        }
    }

    private function save() as Void {
        try {
            Application.Storage.setValue("rec", {
                "bl" => baseline,
                "an" => anomalies,
                "dk" => dayKey,
                "df" => dayFloor,
                "ok" => okCount,
                "oe" => okEnd,
                "lg" => log,
                "sr" => series
            });
        } catch (e) {
            // sin espacio o fallo de escritura: se sigue sin guardar
        }
    }
}
