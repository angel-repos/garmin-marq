# Marquez (watch face, MARQ Commander Gen 1)

Esfera de alto contraste para Garmin MARQ Commander (Gen 1, pantalla MIP).
Datos: hora, fecha, bateria, pulso, pasos, km corridos de la semana, recuperacion.

Compilar (SDK de Connect IQ 9.x + openjdk de Homebrew):

    export PATH=/opt/homebrew/opt/openjdk/bin:$PATH
    monkeyc -d marqcommander -f monkey.jungle -o bin/CommanderFace.prg -y ../keys/developer_key.der -w

Paquete para la tienda: `monkeyc -e -r -o Marquez.iq -f monkey.jungle -y ../keys/developer_key.der`

IMPORTANTE: `../keys/developer_key.der` es la clave de firma. Hay que usar siempre la misma
en cada actualizacion en el Connect IQ Store. Haz copia de seguridad fuera de este equipo.

Licencia: MIT (ver LICENSE).
