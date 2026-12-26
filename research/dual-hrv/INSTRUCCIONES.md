# HRV Pair Test · Guía rápida

**Antes de abrir la aplicación, desactiva la banda en Sensores y accesorios
del reloj. Déjatela puesta.** Si el reloj se conecta a ella por su cuenta,
puede entregar sus intervalos también en la columna **Garmin**. Acabarías
comparando la banda consigo misma.

## Preparar el reloj

1. Si ya tienes abierta la aplicación, sal de ella.
2. En un fēnix 7, mantén pulsado **MENU**. Entra en **Sensores y accesorios**.
   Selecciona la banda y cambia **Estado** a **Desactivado**. Si aparece
   guardada como ANT+ y como Bluetooth, desactiva las dos entradas.
   No hace falta borrar la vinculación.
3. Deja **FC en la muñeca**, luego **Estado**, en **Automático**. Si está disponible,
   selecciona el registro de datos **Por segundo**.
4. Si necesitas instalar o actualizar la prueba, copia únicamente el archivo
   `PairTest-<modelo>.prg` de `bin` en `GARMIN/APPS`. Para el fēnix 7 Pro usa
   `PairTest-fenix7pro.prg`. Consulta la [lista de modelos](README.md#record-on-a-watch).
   Expulsa y desconecta el reloj.

## Grabar un minuto

1. Ponte la banda y ajusta el reloj a la muñeca. Abre **HRV Pair Test**.
   La aplicación se conecta directamente a la banda por ANT+ o Bluetooth.
2. **Espera a que aumenten los dos contadores de intervalos** durante varios
   segundos. Mostrar pulsaciones por minuto no garantiza que estén llegando
   intervalos. Si aparece **Check native HRM** o **Turn off pairing**, revisa
   las conexiones guardadas y abre de nuevo la aplicación. Si ves
   **Wait for Garmin**, espera a que el reloj reciba intervalos.
   **Start anyway** permite grabar una prueba de diagnóstico.
3. Cuando veas **Start 60 s**, pulsa **START** o toca la pantalla.
   Para comparar el rMSSD, mantén ambos sensores puestos durante los
   60 segundos. **BACK** cancela la medición.
4. Al ver **FIT saved**, sal con **BACK**. Restaura los ajustes del reloj
   después de las pruebas.

La actividad puede sincronizarse con Garmin Connect y servicios vinculados.
El archivo FIT original puede contener datos personales. La prueba funciona
por separado de TrueHRV y no modifica su historial.

## Comprobar de dónde viene la lectura Garmin

Haz esta prueba en una grabación aparte. Con ambos contadores en marcha,
empieza con el reloj puesto. Cuando queden **45 s**, separa el reloj de la
piel sin tocar la banda. Cuando queden **15 s**, vuelve a ponértelo.

La banda debería seguir registrando intervalos. Observa si el contador de
Garmin se para y vuelve a avanzar. El pulso puede volver antes que los
intervalos. Si Garmin ya estaba a cero antes de quitarte el reloj, no puedes
comprobar si dejó de recibir intervalos al perder el contacto.

Usa esta grabación solo para comprobar el origen de la señal. Para comparar
valores de rMSSD, usa una grabación continua sin incidencias.

## Interpretar los resultados

- **Garmin = strap** significa que ambas series completas de intervalos
  coinciden al milisegundo. Se conserva la banda. Se descarta el rMSSD
  de Garmin y el lector omite sus filas al exportar el CSV. El FIT mantiene
  los intervalos originales para poder revisar la prueba.
- Que coincidan los dos valores de rMSSD, las pulsaciones o solo un tramo
  de intervalos no basta para descartar Garmin.
- **-- ms** indica que esa fuente no ofrece un resultado válido. Un contador
  de intervalos distinto de cero tampoco garantiza cobertura suficiente.
- **Garmin setup 3** indica que se solicitó el sensor interno y se activó
  la recepción sin detectar una banda externa habilitada. Por sí solo no
  identifica el origen de cada intervalo. **Garmin setup 7** indica que el
  reloj detectó una conexión externa habilitada en algún momento de la prueba.

Para leer el FIT original con Python 3.9 o posterior, ejecuta desde
`dual-hrv` el siguiente comando. Elige un nombre de CSV que no exista.

```sh
python3 -B read_pair.py /ruta/actividad.fit --csv /ruta/intervalos.csv
```

El lector actualizado también detecta duplicados en archivos de versiones
anteriores. Conserva la carpeta `real-data` junto a `dual-hrv`.

Consulta la [guía del sensor de muñeca de Garmin](https://www8.garmin.com/manuals/webhelp/GUID-C001C335-A8EC-4A41-AB0E-BAC434259F92/ES-XM/GUID-AB9A0CB2-FA4B-4AD0-894B-B4B6808642A7.html)
y la [referencia del formato FIT de la prueba](README.md#fit-format-and-screening-rules).
