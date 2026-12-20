import Toybox.Activity;
import Toybox.ActivityMonitor;
import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.UserProfile;
import Toybox.WatchUi;

// Esfera de alto contraste para MARQ Commander (Gen 1, pantalla MIP).
// Fondo claro con texto negro por defecto; fondo oscuro opcional en ajustes.
class CommanderFaceView extends WatchUi.WatchFace {

    private const DAYS = ["DOM", "LUN", "MAR", "MIE", "JUE", "VIE", "SAB"];

    private var bigFont as FontResource or Null = null;

    function initialize() {
        WatchFace.initialize();
        bigFont = WatchUi.loadResource(Rez.Fonts.BigDigits) as FontResource;
    }

    function onUpdate(dc as Dc) as Void {
        var dark = Application.Properties.getValue("DarkTheme") == true;
        // Fondo oscuro: color del texto elegible. La pantalla MIP solo tiene 4 niveles
        // por canal (00, 55, AA, FF), asi que los verdes brillantes son estos:
        var ink = 0x005500;                       // numeros grandes y fecha (fondo claro)
        var bg = Graphics.COLOR_WHITE;
        var track = 0xAAAAAA;                     // pista del arco de bateria
        var arc = 0x00FF00;                       // relleno del arco de bateria
        var boxBg = Graphics.COLOR_BLACK;         // recuadro de los minutos
        var boxFg = Graphics.COLOR_WHITE;
        if (dark) {
            var c = numSetting("DarkTextColor", 0);
            var cols = [0x55FF55, 0x55FF00, 0xAAFF00, 0x00FF00, 0xFFFFFF] as Array<Number>;
            ink = (c >= 0 && c < cols.size()) ? cols[c] : cols[0];
            bg = Graphics.COLOR_BLACK;
            track = 0x555555;
            arc = ink;
            boxBg = ink;
            boxFg = Graphics.COLOR_BLACK;
        }
        var panelGreen = 0x005500;
        var white = Graphics.COLOR_WHITE;
        var pale = 0xAAFFAA;                      // etiquetas sobre los paneles

        var w = dc.getWidth();
        var h = dc.getHeight();
        var mid = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        var left = Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER;

        dc.setColor(ink, bg);
        dc.clear();

        // Arco de bateria en el borde izquierdo (de las 6 a las 12 por las 9)
        var batt = System.getSystemStats().battery;
        var r = w / 2 - 7;
        dc.setPenWidth(10);
        dc.setColor(track, Graphics.COLOR_TRANSPARENT);
        dc.drawArc(w / 2, h / 2, r, Graphics.ARC_CLOCKWISE, 270, 90);
        if (batt > 1) {
            dc.setColor(arc, Graphics.COLOR_TRANSPARENT);
            dc.drawArc(w / 2, h / 2, r, Graphics.ARC_CLOCKWISE, 270, 270 - (180 * batt / 100).toNumber());
        }
        dc.setPenWidth(1);

        // Panel rojo arriba a la derecha: pulso (cifras blancas sobre rojo, maximo contraste)
        dc.setColor(0xAA0000, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(w * 0.52, h * 0.06, w, h * 0.22);
        dc.setColor(0xFFAAAA, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w * 0.68, h * 0.105, Graphics.FONT_XTINY, "PULSO", mid);
        dc.setColor(white, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w * 0.68, h * 0.205, Graphics.FONT_NUMBER_MILD, heartRateText(), mid);

        // Fecha arriba a la izquierda
        dc.setColor(ink, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w * 0.335, h * 0.17, Graphics.FONT_SMALL, dateText(), mid);

        // Hora: horas en el color de tinta, minutos en recuadro de alto contraste
        var t = System.getClockTime();
        var hour = t.hour;
        if (!System.getDeviceSettings().is24Hour) {
            hour = hour % 12;
            if (hour == 0) {
                hour = 12;
            }
        }
        var hh = hour.format("%02d");
        var mm = t.min.format("%02d");
        var font = bigFont != null ? bigFont : Graphics.FONT_NUMBER_HOT;
        dc.drawText(w * 0.30, h * 0.455, font, hh, mid);
        dc.setColor(boxBg, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(w * 0.52, h * 0.29, w, h * 0.35);
        dc.setColor(boxFg, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w * 0.74, h * 0.455, font, mm, mid);

        // Recuperacion abajo a la izquierda
        dc.setColor(ink, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w * 0.34, h * 0.75, Graphics.FONT_MEDIUM, recoveryText(), mid);
        dc.drawText(w * 0.34, h * 0.855, Graphics.FONT_XTINY, "RECUP", mid);

        // Panel verde abajo a la derecha: pasos, km semanales y bateria
        dc.setColor(panelGreen, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(w * 0.52, h * 0.66, w, h);
        drawRow(dc, w * 0.545, h * 0.715, stepsText(), "PAS", white, pale, left);
        drawRow(dc, w * 0.545, h * 0.805, weeklyKmText(), "KM", white, pale, left);
        drawRow(dc, w * 0.545, h * 0.895, batteryText(), "", white, pale, left);
    }

    // Una fila del panel: valor grande y etiqueta pequena a su derecha.
    private function drawRow(dc as Dc, x as Numeric, y as Numeric, value as String, label as String,
                             valueColor as Number, labelColor as Number, just as Number) as Void {
        dc.setColor(valueColor, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, y, Graphics.FONT_TINY, value, just);
        var vw = dc.getTextWidthInPixels(value, Graphics.FONT_TINY);
        dc.setColor(labelColor, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x + vw + 4, y + 2, Graphics.FONT_XTINY, label, just);
    }

    private function dateText() as String {
        var info = Gregorian.info(Time.now(), Time.FORMAT_SHORT);
        return DAYS[info.day_of_week - 1] + " " + info.day.format("%d");
    }

    private function batteryText() as String {
        return System.getSystemStats().battery.format("%d") + "%";
    }

    private function heartRateText() as String {
        var hr = currentHeartRate();
        return hr == null ? "--" : hr.format("%d");
    }

    private function currentHeartRate() as Number or Null {
        var hr = null;
        var act = Activity.getActivityInfo();
        if (act != null) {
            hr = act.currentHeartRate;
        }
        if (hr == null) {
            var it = ActivityMonitor.getHeartRateHistory(1, true);
            var sample = it.next();
            if (sample != null && sample.heartRate != ActivityMonitor.INVALID_HR_SAMPLE) {
                hr = sample.heartRate;
            }
        }
        return hr;
    }

    private function stepsText() as String {
        var info = ActivityMonitor.getInfo();
        if (info == null || info.steps == null) {
            return "--";
        }
        var steps = info.steps;
        if (steps < 1000) {
            return steps.format("%d");
        }
        return (steps / 1000).format("%d") + "," + ((steps % 1000) / 100).format("%d") + "k";
    }

    // Cache del recorrido por el historial de actividades (es lo mas pesado de la esfera):
    // se recalcula como mucho cada 5 minutos y en una sola pasada.
    private var cacheAt as Number = 0;
    private var cacheStartDay as Number = -1;
    private var cacheKm as String = "--";
    private var cacheEnd as Number or Null = null;

    private function refreshActivities() as Void {
        var now = Time.now().value();
        var startDay = numSetting("WeekStartDay", 0);
        if (cacheAt != 0 && startDay == cacheStartDay && now - cacheAt < 300 && now >= cacheAt) {
            return;
        }
        cacheAt = now;
        cacheStartDay = startDay;
        var it = UserProfile.getUserActivityHistory();
        if (it == null) {
            cacheKm = "--";
            cacheEnd = null;
            return;
        }

        // Inicio de la semana segun el ajuste WeekStartDay, a las 00:00 hora local
        var dow = Gregorian.info(Time.now(), Time.FORMAT_SHORT).day_of_week; // 1 = domingo
        var daysSinceStart = (dow - 1 - startDay + 7) % 7; // 0 = domingo, 1 = lunes...
        var weekStart = Time.today().subtract(new Time.Duration(daysSinceStart * 86400)).value();

        var meters = 0;
        var lastEnd = null;
        var count = 0;
        var entry = it.next();
        // El historial puede ser largo (cientos de actividades): limite alto
        while (entry != null && count < 2000) {
            if (entry.startTime != null) {
                var t = toUnix(entry.startTime.value(), now);
                if (t <= now + 86400) {
                    var end = t;
                    if (entry.duration != null) {
                        end += entry.duration.value();
                    }
                    if (lastEnd == null || end > lastEnd) {
                        lastEnd = end;
                    }
                    if (entry.type == Activity.SPORT_RUNNING
                        && entry.distance != null
                        && t >= weekStart) {
                        meters += entry.distance;
                    }
                }
            }
            entry = it.next();
            count++;
        }
        cacheKm = (meters / 1000.0).format("%.1f");
        cacheEnd = lastEnd;
    }

    // Kilometros corridos en la semana actual (desde el dia de inicio configurado).
    private function weeklyKmText() as String {
        refreshActivities();
        return cacheKm;
    }

    // El MARQ Gen 1 entrega startTime en segundos desde 1989-12-31 (epoca de Garmin)
    // y no desde 1970. Si la fecha sale con mas de ~9,5 anos de antiguedad, se
    // convierte sumando 631065600 s. Un valor antiguo en epoca Unix, convertido,
    // queda en el futuro y se descarta en la comprobacion de arriba.
    private function toUnix(t as Number, now as Number) as Number {
        if (now - t > 300000000) {
            return t + 631065600;
        }
        return t;
    }

    // Lee un ajuste numerico de la esfera, con valor por defecto si falta.
    private function numSetting(id as String, def as Number) as Number {
        var v = Application.Properties.getValue(id);
        return (v instanceof Number) ? v : def;
    }

    private var tracker as RecoveryTracker = new RecoveryTracker();

    // RECUP: cuenta atras de 4 h tras el ultimo entreno y despues horas estimadas
    // hasta volver al pulso basal (ver RecoveryTracker).
    private function recoveryText() as String {
        try {
            refreshActivities();
            var now = Time.now().value();
            var margin = numSetting("RestMargin", 5);
            tracker.update(now, cacheEnd, margin);
            return tracker.text(now, cacheEnd, margin);
        } catch (e) {
            return "--";
        }
    }
}
