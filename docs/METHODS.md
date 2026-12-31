# Métodos algorítmicos de TrueHRV

---

## 0. Alcance, notación y convenciones

Este documento describe de forma reproducible la totalidad de los algoritmos implementados en **TrueHRV**, una aplicación de reloj (*watch-app*) escrita en Monkey C para la plataforma Garmin Connect IQ (`minApiLevel="3.2.0"`, 94 modelos de reloj declarados en el manifiesto) `[manifest.xml:3-116]`. Su finalidad es servir como especificación técnica y base de un capítulo de metodología en ingeniería biomédica: cada constante, umbral, fórmula y orden de evaluación procede directamente del código fuente.

### Revisión del filtro `cloud2`

Las reglas siguientes sustituyen el re-sembrado y la aceptación inmediata
del pseudocódigo de la versión anterior. Cloud conserva el filtro anterior
para reproducir las mediciones `cloud1`.

- Para reiniciar la ventana hacen falta cuatro rechazos consecutivos dentro
  de los límites fisiológicos, al mismo lado de la mediana y con una razón
  máximo/mínimo de hasta 1,25. Un hueco interrumpe la serie.
- Con ocho intervalos en la ventana y un predecesor limpio, un intervalo
  corto aún admisible queda pendiente si cae al menos un 6 % de la mediana
  respecto al anterior y se aleja de la mediana al menos
  `max(40 ms, 0,08 × mediana, 2,5 × MAD)`. Si el siguiente intervalo válido
  por rango supera la mediana al menos en esa cantidad, sus desviaciones
  guardan una razón entre 0,5 y 2 y la suma se aparta de dos medianas como
  máximo en un 10 % de **una** mediana, se rechazan ambos. En otro caso
  se acepta el pendiente. Un hueco, cambio de fase o fin de registro
  resuelve el pendiente sin inventar un intervalo. No se interpola.
- Los patrones de tiempo describen intervalos. No identifican la causa ni
  permiten descartar problemas de contacto. Una lectura POOR no genera
  consejo ni entra en el historial del reloj o la referencia. Se descarta
  el FIT y se ofrece repetir. Un reloj vinculado puede enviar el registro
  RR completo con al menos 20 intervalos a Cloud para inspección.
- En la prueba sintética `rsa_br09_a30[extreme]:5` (180 s, umbral del 20 %),
  los rechazos pasan de 21 a 30 sobre 254 intervalos. La calidad pasa de
  FAIR a POOR. El filtro puede excluir lecturas de variabilidad extrema y
  aún puede aceptar pares suaves, en particular después de un rechazo.
  Por ejemplo, tras 12 intervalos de 1000 ms, tres pares de 900 y 1100 ms
  producen la máscara `001100` al 20 % (1 indica aceptación). El par central
  aporta una diferencia de 200 ms al rMSSD. El contador descriptivo observa
  tres pares, aunque solo uno aporta una diferencia al cálculo.

### Separación epistemológica

A lo largo del documento se distinguen explícitamente tres categorías:

1. **Práctica estándar de HRV.** Definiciones y convenciones asentadas en la literatura de variabilidad de la frecuencia cardiaca y monitorización deportiva (citadas únicamente por clave bibliográfica). Cuando exista incertidumbre o se mencione un valor numérico concreto atribuido a una referencia, se indica explícitamente con *(por verificar)*.
2. **Decisión de diseño o heurística de TrueHRV.** Constantes, reglas compuestas, suelos de desviación estándar, políticas de rechazo o mapeos elegidos por criterios de ingeniería, ergonomía en reloj o ajuste empírico interno.
3. **Aspectos no validados.** Cualquier regla heurística o algoritmo que **no** ha sido validado prospectivamente frente a ECG anotado o desenlaces clínicos/deportivos se declara explícitamente como tal. Ninguna heurística de esta aplicación constituye un criterio diagnóstico ni clínico.

### Convenciones de código y comparación de filtros

El filtro de artefactos se presenta en dos versiones comparadas directamente:

- **Filtro integrado actual.** Implementación vigente en el árbol de trabajo (`source/hrv/HrvCalculator.mc`, citada como `[HrvCalculator.mc:línea]`).
- **Filtro heredado (versión previa).** Implementación anterior de ventana de 5 latidos conservada en la rama `main` (`git show main:source/hrv/HrvCalculator.mc`, citada explícitamente como `[main:HrvCalculator.mc:línea]`, y reproducida en `LegacyHrvCalc` dentro de `tests/hrv_filter_study.py`).

El resto de los módulos descritos (`AntHrmReceiver.mc`, `BleHrmReceiver.mc`, `SensorManager.mc`, `MeasureView.mc`, `PoorSignalView.mc`, `PoorSignalDelegate.mc`, `QuestionnaireDelegate.mc`, `SummaryView.mc`, `HomeView.mc`, `TrendsView.mc`, `InsightsView.mc`, `SettingsMenu.mc`, `Theme.mc`, `BaselineEngine.mc`, `InsightsEngine.mc`, `HistoryStore.mc`, `HistoryView.mc`, `HistoryDelegate.mc`, `FitRecorder.mc`, `IntervalsSync.mc`, `HrvModels.mc`, `AppConfig.mc`, `GlanceView.mc`, `TrueHrvApp.mc`) corresponde al estado integrado del árbol de trabajo actual.

### Unidades, símbolos y aritmética en dispositivo

| Símbolo / Tipo | Significado | Unidad / Representación | Observaciones en Monkey C |
|---|---|---|---|
| $RR_i, r_i$ | Intervalo entre latidos R-R | ms | `Float` (IEEE-754 *float32*) `[HrvCalculator.mc:16,58]` |
| $\mathrm{HR}, \mathrm{RHR}$ | Frecuencia cardiaca / FC en reposo | bpm | `Number` (`int32`) para FC instantánea; `Float` para $\mathrm{RHR}$ `[HrvModels.mc:107,111-112]` |
| $\ln(\cdot)$ | Logaritmo natural (base $e$) | adimensional (`ln`) | `Math.ln(...).toFloat()` `[HrvCalculator.mc:208]` |
| $\tau$ | Umbral relativo de artefactos del usuario | fracción $\in \lbrace 0.15, 0.20, 0.25\rbrace$ | `artifactThresholdPct / 100.0f` `[HrvCalculator.mc:35]`, `[settings.xml:40-46]` |
| `ts` | Marca temporal Unix | s | `Number` (`int32`, segundos desde 1970-01-01 UTC) `[HistoryStore.mc:91-100]`, `[HrvModels.mc:194-197]`, `[QuestionnaireDelegate.mc:106-107]` |
| `date` | Clave de fecha civil local | `"YYYY-MM-DD"` | Derivada con `Gregorian.info(..., FORMAT_SHORT)` `[HistoryStore.mc:54-57]` |
| `Float` / `Double` | Coma flotante en dispositivo | 32 bits / 64 bits | Toda la aritmética persistente y de acumulación usa `float32`; `Double` solo aparece de forma transitoria en `Math.pow` `[InsightsEngine.mc:89]` y en el retorno interno de `Math.sqrt` / `Math.ln` antes de `.toFloat()` |
| $\mathrm{clamp}(x, a, b)$ | Acotación cerrada $\min(\max(x, a), b)$ | misma que $x$ | `BaselineEngine.clampFloat` `[BaselineEngine.mc:14-18]` |

---

## 1. Adquisición de la señal RR

TrueHRV obtiene intervalos R-R latido a latido exclusivamente de sensores externos de frecuencia cardiaca mediante dos receptores dedicados (ANT+ y Bluetooth Low Energy) arbitrados por `SensorManager` `[SensorManager.mc:3-46]`.

### 1.1 Receptor ANT+ (`AntHrmReceiver.mc`)

El receptor ANT+ abre un canal genérico pasivo de solo recepción (`Ant.CHANNEL_TYPE_RX_NOT_TX`) sobre la red `Ant.NETWORK_PLUS` `[AntHrmReceiver.mc:26-31]`. Los parámetros de radio y perfil HRM se configuran mediante `Ant.DeviceConfig` `[AntHrmReceiver.mc:5-7,33-42]`:

| Parámetro | Valor en código | Significado | Traza |
|---|---|---|---|
| `deviceType` (`DEVICE_TYPE_HRM`) | `120` | Perfil ANT+ Heart Rate Monitor | `[AntHrmReceiver.mc:5,35]` |
| `radioFrequency` (`ANT_FREQUENCY`) | `57` | Frecuencia de canal 2457 MHz | `[AntHrmReceiver.mc:6,38]` |
| `messagePeriod` (`MESSAGE_PERIOD`) | `8070` | Periodo de mensaje ($32768/8070 \approx 4.06\,\mathrm{Hz}$) | `[AntHrmReceiver.mc:7,37]` |
| `deviceNumber` | `preferredDeviceId` (`0` = comodín) | ID de sensor preferido almacenado o búsqueda abierta. Si la banda guardada no responde en 30 s, se abre un receptor nuevo con `0` (ver §1.4, punto 6) | `[AntHrmReceiver.mc:34]`, `[AppConfig.mc:131-140]`, `[SensorManager.mc:11,146-167]` |
| `transmissionType` | `0` | Comodín de tipo de transmisión | `[AntHrmReceiver.mc:36]` |
| `searchTimeoutLowPriority` | `10` | Tiempo de búsqueda de baja prioridad (en unidades de 2.5 s del protocolo ANT+, $\equiv 25\,\mathrm{s}$) | `[AntHrmReceiver.mc:39]` |
| `searchThreshold` | `0` | Sin umbral de proximidad | `[AntHrmReceiver.mc:40]` |

En cada paquete de difusión (`Ant.MSG_ID_BROADCAST_DATA`) de longitud $\ge 8$ bytes `[AntHrmReceiver.mc:93-94,122-125]`, el decodificador extrae cuatro campos enmascarando explícitamente cada octeto con `0xFF` (y eliminando el bit de alternancia de página en el bit 7 del byte 0) `[AntHrmReceiver.mc:141-144]`:

- Página de datos: $\mathrm{page} = \mathrm{payload}[0] \;\mathrm{AND}\; \mathrm{0x7F}$.
- Instante del último latido (*heartbeat event time*, uint16 *little-endian*, resolución $1/1024\,\mathrm{s}$): $T_k = (\mathrm{payload}[4] \;\mathrm{AND}\; \mathrm{0xFF}) \;\mathrm{OR}\; ((\mathrm{payload}[5] \;\mathrm{AND}\; \mathrm{0xFF}) \ll 8)$.
- Contador acumulado de latidos (uint8, módulo 256): $c_k = \mathrm{payload}[6] \;\mathrm{AND}\; \mathrm{0xFF}$.
- Frecuencia cardiaca computada por el sensor: $\mathrm{hrBpm} = \mathrm{payload}[7] \;\mathrm{AND}\; \mathrm{0xFF}$.

El primer paquete recibido tras abrir o reconectar inicializa el estado $(\_lastBeatCount, \_lastBeatTime) \leftarrow (c_0, T_0)$ sin emitir intervalo RR `[AntHrmReceiver.mc:146-150]`. Para paquetes sucesivos, se calcula el incremento de latidos módulo 256: $\Delta c = (c_k - c_{k-1}) \;\mathrm{AND}\; \mathrm{0xFF}$ `[AntHrmReceiver.mc:152-154]`:

1. **Sin latido nuevo ($\Delta c = 0$).** El paquete se ignora sin actualizar el estado previo `[AntHrmReceiver.mc:156-158]`.
2. **Latido consecutivo ($\Delta c = 1$).** La diferencia temporal compensa el desbordamiento (*rollover*) de 16 bits (cada $65536/1024 = 64\,\mathrm{s}$) mediante máscara `& 0xFFFF`, y se convierte a milisegundos `[AntHrmReceiver.mc:160-163]`:

**Ec. (1)** ($RR_k$ en ms)

$$
RR_k = ((T_k - T_{k-1}) \;\mathrm{AND}\; \mathrm{0xFFFF}) \cdot \frac{1000.0}{1024.0}
$$

La resolución de cuantización es $1000/1024 \approx 0.9766\,\mathrm{ms}$.

3. **Recuperación de un latido perdido en Página 4 ($\Delta c = 2 \land \mathrm{page} = 4$).** Según el perfil ANT+ HRM, la página 4 transporta en los bytes 2-3 el instante del penúltimo latido $T_{\mathrm{mid}} = (\mathrm{payload}[2] \;\mathrm{AND}\; \mathrm{0xFF}) \;\mathrm{OR}\; ((\mathrm{payload}[3] \;\mathrm{AND}\; \mathrm{0xFF}) \ll 8)$ `[AntHrmReceiver.mc:164-166]`. Se reconstruyen secuencialmente ambos intervalos `[AntHrmReceiver.mc:167-172]`:

**Ec. (2)**

$$
RR_1 = ((T_{\mathrm{mid}} - T_{k-1}) \;\mathrm{AND}\; \mathrm{0xFFFF}) \cdot \frac{1000.0}{1024.0}
$$

$$
RR_2 = ((T_k - T_{\mathrm{mid}}) \;\mathrm{AND}\; \mathrm{0xFFFF}) \cdot \frac{1000.0}{1024.0}
$$

4. **Pérdida irrecuperable o paquete obsoleto ($\mathrm{rxElapsed} < 0$, $\mathrm{rxElapsed} \ge \mathrm{MAX\_RX\_GAP\_MS} = 5000\,\mathrm{ms}$, $\Delta c \ge 3$, o $\Delta c = 2 \land \mathrm{page} \neq 4$).** `processBroadcast()` comprueba primero la frescura por reloj de pared mediante `System.getTimer()` ($\mathrm{rxElapsed} = \mathrm{nowMs} - \_lastBeatRxMs$) para impedir que un desbordamiento de 64 s del temporizador de 16 bits o un desbordamiento de 32 bits del temporizador del sistema emita un intervalo RR falso; en cualquiera de estos casos se invoca `onAntBeatGap()` para señalizar una discontinuidad (*gap*) y romper la cadena de pares adyacentes de rMSSD `[AntHrmReceiver.mc:11,129-199]`.

En todos los casos con $\Delta c \ge 1$, al finalizar se actualiza $(\_lastBeatCount, \_lastBeatTime, \_lastBeatRxMs) \leftarrow (c_k, T_k, \mathrm{nowMs})$ `[AntHrmReceiver.mc:196-198]`.

Respecto a eventos de radiofrecuencia (`Ant.MSG_ID_CHANNEL_RESPONSE_EVENT` con sub-ID `Ant.MSG_ID_RF_EVENT`) `[AntHrmReceiver.mc:95-119]`:

- Ante `MSG_CODE_EVENT_RX_FAIL_GO_TO_SEARCH` o `MSG_CODE_EVENT_RX_SEARCH_TIMEOUT`, se invalida el estado (`_connected = false`, `_lastBeatTime = null`, `_lastBeatCount = null`) y se notifican tanto `onAntBeatGap()` como `onAntSearchState()` `[AntHrmReceiver.mc:99-105]`.
- Ante `MSG_CODE_EVENT_CHANNEL_CLOSED`, el receptor intenta reabrir el canal inmediatamente con `ch.open()`, marcando `_running = false` en caso de fallo `[AntHrmReceiver.mc:106-117]`.

### 1.2 Receptor BLE Heart Rate Service (`BleHrmReceiver.mc`)

El receptor BLE hereda de `BluetoothLowEnergy.BleDelegate` y registra una única vez por ciclo de vida (`static var _profileRegistered`) el perfil GATT estándar del *Heart Rate Service* `[BleHrmReceiver.mc:4-5,23-24,40-58]`:

- Servicio HRS: UUID `0x180D` (`0000180d-0000-1000-8000-00805f9b34fb`).
- Característica *Heart Rate Measurement*: UUID `0x2A37` (`00002a37-0000-1000-8000-00805f9b34fb`).
- Descriptor CCCD: `BluetoothLowEnergy.cccdUuid()` (`0x2902`).

Durante el escaneo (`onScanResults`), se filtran dispositivos que anuncien el UUID `0x180D` `[BleHrmReceiver.mc:128,195-205]`. Si coincide el nombre guardado `_preferredName`, se selecciona de inmediato; en caso contrario, se escoge el anuncio con mayor RSSI (inicializado en `-999`) `[BleHrmReceiver.mc:124-141]`. Tras emparejar (`pairDevice`) y recibir `CONNECTION_STATE_CONNECTED`, `enableHrNotifications()` solicita la escritura `[0x01, 0x00]b` en el CCCD protegida por un cerrojo de operación única `_gattBusy` `[BleHrmReceiver.mc:143-167,207-228]`. Cuando `onDescriptorWrite` confirma `STATUS_SUCCESS`, libera `_gattBusy` y emite `onBleConnected(_deviceName)` `[BleHrmReceiver.mc:178-183]`.

En cada notificación de la característica `0x2A37` con `value.size() >= 2`, `parseHeartRateMeasurement()` decodifica el byte de banderas `flags = bytes[0]` `[BleHrmReceiver.mc:185-193,230-238]`:

| Bit de `flags` | Máscara | Variable | Interpretación en código | Traza |
|---|---|---|---|---|
| Bit 0 | `0x01` | `hr16` | `0`: HR en `uint8` (1 byte); `1`: HR en `uint16` *little-endian* (2 bytes) | `[BleHrmReceiver.mc:235,240-252]` |
| Bits 1-2 | `0x06` | *(no leído)* | Estado de contacto del sensor no inspeccionado | `[BleHrmReceiver.mc:235-237]` |
| Bit 3 | `0x08` | `energyPresent` | Si es `1`, se saltan 2 bytes de gasto energético (`idx += 2`) | `[BleHrmReceiver.mc:236,254-256]` |
| Bit 4 | `0x10` | `rrPresent` | Indica presencia de uno o más intervalos RR al final del paquete | `[BleHrmReceiver.mc:237,258]` |

Si `!rrPresent` o no quedan al menos 2 bytes (`idx + 1 >= bytes.size()`), se incrementa `_noRrPackets`; al alcanzar **15 paquetes consecutivos sin RR** (`_noRrPackets >= 15`), se emite una sola vez `onBleNoRrIntervals(_deviceName)` `[BleHrmReceiver.mc:258-265]`. Esta puerta detecta explícitamente sensores que solo transmiten frecuencia cardiaca agregada (p. ej. brazaletes que solo envían BPM) sin intervalos R-R.

Cuando hay datos RR, `_noRrPackets` se reinicia a `0` y un bucle extrae todos los pares de bytes restantes (*multi-RR* por notificación BLE), convirtiendo cada entero `uint16` *little-endian* (`1/1024 s`, misma resolución que ANT+) `[BleHrmReceiver.mc:267-275]`:

**Ec. (3)** ($RR$ en ms)

$$
RR = (\mathrm{bytes}[\mathrm{idx}] \;\mathrm{OR}\; (\mathrm{bytes}[\mathrm{idx}+1] \ll 8)) \cdot \frac{1000.0}{1024.0}
$$

Cada intervalo extraído invoca secuencialmente `_listener.onBleBeat(hrBpm, rrMs)` `[BleHrmReceiver.mc:274]`.

> **Nota sobre discontinuidades en BLE.** A diferencia de ANT+, el perfil BLE HRS no incluye contador secuencial de latidos; sin embargo, ante caídas del enlace (`CONNECTION_STATE_DISCONNECTED`) o silencios prolongados (`QUIET_S = 30` s), `BleHrmReceiver` invoca `_listener.onBleDisconnected()` `[BleHrmReceiver.mc:267-272,526-531]` y `SensorManager.onBleDisconnected()` emite `onSensorBeatGap()` cuando BLE es la fuente bloqueada `[SensorManager.mc:241-253]`, rompiendo la cadena de pares de rMSSD y pNN50 al reconectar. La pérdida de contacto indicada por la banda también abre una discontinuidad. Si después cae el enlace, el corte no se repite hasta recibir otro intervalo RR válido (ver Sección 8).

### 1.3 Aislamiento del sensor óptico de muñeca (OHR) y comparativa simultánea

Como decisión de diseño orientada a la fidelidad de la señal, la medición principal de TrueHRV (rMSSD, RHR, puntuación, línea base, historial del reloj y recomendación de disposición) utiliza **exclusivamente** la banda pectoral externa y nunca recurre al sensor óptico de muñeca como respaldo:

- Ningún archivo fuera de `source/sensors/OpticalCompareRecorder.mc` puede importar `Toybox.Sensor` ni invocar `registerSensorDataListener` (invariante comprobado estáticamente por `tests/verify_project.py`).
- El archivo `manifest.xml` declara el permiso `Sensor` únicamente para el modo `recordOpticalCompare` (activado por defecto, `true`, desactivable en Ajustes), que no se instancia ni activa el sensor óptico cuando el ajuste se desactiva. Cuando el reloj está vinculado a TrueHRV Cloud, `OpticalCompareRecorder` codifica además la serie óptica cruda en `optical.rr` (uint16 big-endian en ms, `0x0000` = hueco, bit 15 = rechazado, tope 320 eventos en base64) para análisis latido a latido y verificación de duplicados en el servidor.

Cuando `recordOpticalCompare` está activado, `MeasureView` instancia `OpticalCompareRecorder` con su propio `HrvCalculator(artPct)` independiente y registra los intervalos `heartBeatIntervals` de `Toybox.Sensor` exclusivamente durante la ventana supina (`STATE_RECORDING`). Para evitar que un emparejamiento nativo de la banda en **Sensores y accesorios** del reloj contamine el flujo óptico con intervalos procedentes de la propia banda, el usuario debe poner cada banda guardada (ANT+ y Bluetooth) en Estado Desactivado mientras la lleva puesta (TrueHRV abre su propio canal ANT+/BLE). Una banda en Estado Activado (`enabled`) sigue marcando `NATIVE_HRM` aunque esté apagada, no se lleve puesta o no esté conectada. `checkPairing()` limpia los bits `NATIVE_HRM` y `UNKNOWN` antes de cada escaneo y solo cuenta sensores de frecuencia cardiaca no integrados. El grabador evalúa dos máscaras de bits:

- **`optical_setup`.** `ONBOARD = 1` (`enableSensorType(SENSOR_ONBOARD_HEARTRATE)`), `LISTENER = 2` (`registerSensorDataListener`), `NATIVE_HRM = 4` (algún sensor de frecuencia cardiaca nativo no integrado en Estado Activado en `Sensor.getRegisteredSensors(SENSOR_HEARTRATE)`), `UNKNOWN = 8` (`getRegisteredSensors` no soportado o con error).
- **`optical_issues`.** `GAP = 1` (hueco $> 3500\,\mathrm{ms}$ entre callbacks, silencio entre latidos $> 5000\,\mathrm{ms}$, o tiempo transcurrido menos la cobertura RR del lote $> 2500\,\mathrm{ms}$; solo cuentan intervalos en $(0, 2000]$), `INCOMPLETE = 2` (primer o último latido a $> 3000\,\mathrm{ms}$ de los bordes, o duración bruta fuera de $[\mathrm{durationMs} - t,\, \mathrm{durationMs} + t]$ con $t = \max(\mathrm{durationMs}/10,\, 3000)$: $\pm 6\,\mathrm{s}$ a $60\,\mathrm{s}$ y $\pm 12\,\mathrm{s}$ a $120\,\mathrm{s}$), `POOR = 4` ($< 20$ latidos válidos o $> 10\%$ rechazados), `BAD_VALUE = 8` (valor $\le 0$ o $\ge 65535$), `UNVERIFIED = 16` (`setup != 3`), `DUPLICATE = 32` (la secuencia completa de milisegundos brutos redondeados coincide 1 a 1 con todos los latidos supinos de la banda, incluidos los rechazados, con longitud igual y no vacía, redondeando la banda como $(\mathrm{raw}_{1024} \cdot 1000 + 512) / 1024$).

Si `optical_issues != 0` (incluida la detección de duplicado `issues & 32`), `opticalRmssd` y `opticalRhr` se fijan a `null` y no se escriben en el FIT ni como valores numéricos en TrueHRV Cloud. Los resultados ópticos nunca se almacenan en `DailyRecord` ni intervienen en `BaselineEngine` ni en `IntervalsSync.mc`.

En práctica estándar de HRV, las métricas de variabilidad latido a latido, especialmente rMSSD y pNN50, dominadas por componentes de alta frecuencia, se definen sobre intervalos N-N derivados del complejo QRS electrocardiográfico `[Task Force 1996]`. Los sensores PPG de muñeca estiman intervalos pulso-a-pulso (PPI) afectados por la variabilidad del tiempo de tránsito del pulso, artefactos de movimiento y suavizado de firmware (ver `[Penttilä 2001]` *(por verificar respecto a PPG de muñeca)*). Nótese, sin embargo, que TrueHRV valida únicamente la presencia del campo RR en ANT+ o BLE (bit 4 de `flags`); un sensor óptico externo (p. ej. brazalete óptico) que emita intervalos RR en `0x2A37` será aceptado por el receptor BLE.

### 1.4 Arbitraje de sensores y recuperación (`SensorManager.mc`)

`SensorManager` soporta tres modos configurables: `SENSOR_AUTO` (`0`, defecto), `SENSOR_ANT` (`1`) y `SENSOR_BLE` (`2`) `[HrvModels.mc:21-23]`, `[AppConfig.mc:93-95]`.

1. **Arranque simultáneo en `AUTO`.** Instancia e inicia tanto `AntHrmReceiver` (con `pref_ant_id`) como `BleHrmReceiver` (con `pref_ble_name`) `[SensorManager.mc:29-43]`.
2. **Bloqueo al primer latido RR (`lockSource`).** La conexión actualiza el indicador de sensor. El primer intervalo RR válido fija la fuente, permite guardar su identificador y libera la radio competidora. Si el nombre BLE llega más tarde, se guarda al recibir otro RR válido. Durante la sesión, la reconexión BLE se limita al dispositivo que ya emitió un RR válido. Al iniciar una búsqueda con nombre guardado, un prefijo abreviado solo se acepta si el nombre completo se confirma dentro de 20 segundos.
3. **Respaldo en modo `AUTO` ante sensor BLE sin RR.** Si una banda BLE no emite intervalos RR tras 15 paquetes (`onBleNoRrIntervals`), `SensorManager` cierra BLE; si el canal ANT+ sigue activo y `_lockedSource` está vacío, vuelve a `STATUS_SEARCHING` en lugar de emitir `STATUS_ERROR_NO_RR` `[SensorManager.mc:212-233]`. En `MeasureView`, si el estado retrocede a `STATUS_SEARCHING` antes de haber recibido ningún RR (`_liveRr <= 0.0f`), se descarta el FIT, se reinicia `_supineCalc` y se vuelve a `STATE_SEARCHING` `[MeasureView.mc:125-132]`.
4. **Vigilancia periódica de radios.** Mientras `MeasureView` está en `STATE_SEARCHING`, el temporizador de 1 Hz invoca `ensureSearching()` cada 12 s (`_searchTicks % 12 == 0`) para recrear cualquier radio que haya dejado de ejecutarse mientras `_lockedSource` permanezca vacío `[MeasureView.mc:199-203]`, `[SensorManager.mc:48-81]`.
5. **Liberación de la referencia circular (`dispose`).** `MeasureView` crea y conserva el `SensorManager` y éste conserva a `MeasureView` como `_delegate`; el recuento de referencias de Monkey C no libera un ciclo así, de modo que cada medición dejaba vivos la vista, ambas `HrvCalculator`, el `FitRecorder` y los receptores hasta cerrar la app `[MeasureView.mc:56]`, `[SensorManager.mc:11,18-20]`. Al terminar (`finishMeasurement`) o cancelar (`cancelAndExit`) la medición, `MeasureView` llama a `SensorManager.dispose()`, que ejecuta `stop()` y pone `_delegate = null` `[SensorManager.mc:98-105]`, `[MeasureView.mc:92-97,243-247]`. `onHide()` no lo llama a propósito: la recuperación del estado `STATE_SEARCHING` tras un diálogo del sistema reutiliza el mismo gestor (`stopHardware(true)` y reinicio en `onShow()`) `[MeasureView.mc:59-75]`. La memoria retenida antes y después se resume en la Sección 7.1.
6. **Búsqueda ANT+ fijada que se amplía.** Con un `pref_ant_id` guardado, el canal ANT+ solo busca ese número de dispositivo, de modo que una banda nueva o sustituida nunca se encontraba sin usar *Olvidar sensor*. `SensorManager.tick()` (1 Hz) cuenta los segundos que el receptor fijado pasa sin conectar (`isConnected()` falso) mientras no hay fuente bloqueada; a los `ANT_PIN_S = 30` s (algo más de una búsqueda de baja prioridad de 25 s) cierra ese receptor y abre uno nuevo con `deviceNumber = 0`. La banda que conecte entonces pasa a ser la guardada (`onAntConnected`). Se abre un receptor nuevo en lugar de cambiar el número de dispositivo del canal abierto, operación que el SDK no documenta `[SensorManager.mc:11,22-23,35-36,132-167]`, `[AntHrmReceiver.mc:183-185]`.
7. **Ayuda sin banda.** Tras `HELP_AFTER_S = 20` s en `STATE_SEARCHING`, el título pasa a "No strap yet" y la línea de pista rota cada `HELP_STEP_S = 3` s entre la pista habitual y consejos (Bluetooth del móvil, *ANT+ Only*, electrodos húmedos; en modo *ANT+ Only*, *Auto* en lugar del móvil). Una conexión BLE en curso sigue teniendo prioridad en esa línea `[MeasureView.mc:20-21,433-468,479-494]`.

---

## 2. Filtro de artefactos

### 2.1 Contexto y tratamiento de pares tras rechazo

En análisis de HRV, los latidos ectópicos (extrasístoles supraventriculares o ventriculares seguidas de pausa compensatoria), los latidos perdidos (intervalo RR aproximadamente doble) y los falsos disparos de electrodo producen desviaciones abruptas que distorsionan fuertemente métricas cuadráticas como rMSSD y SDNN `[Task Force 1996]`.

En la literatura coexisten dos grandes familias de corrección:

- **Filtros de umbral porcentual local (práctica clásica).** Comparan cada intervalo $RR_i$ frente al latido previo o a una media/mediana local con un umbral relativo fijo (p. ej., la regla clásica del 20% *(por verificar)* atribuida en la literatura a filtros tipo Malik; ver `[Malik 1989]` *(por verificar el detalle exacto de la regla original)*). Son simples y causales, pero una ventana causal corta o un umbral fijo pueden rechazar falsamente latidos sinusales legítimos bajo alta arritmia sinusal respiratoria (RSA).
- **Corrección adaptativa e interpolación (estilo Kubios / Lipponen).** Algoritmos como el filtro basado en diferencias sucesivas escaladas por rango intercuartílico/cuartiles de Lipponen y Tarvainen `[Lipponen 2019]` o los métodos de corrección por interpolación con *splines* cúbicos implementados en Kubios `[Kubios 2014]` clasifican ectópicos, latidos perdidos/extra y sustituyen los intervalos corruptos mediante interpolación. Estos algoritmos son típicamente no causales (requieren el registro completo o ventanas futuras) y modifican la serie antes de calcular las métricas.

**Decisión de diseño en TrueHRV (eliminación con ruptura de cadena de pares, sin interpolación).** TrueHRV opera de forma estrictamente causal, latido a latido, y **no interpola** los intervalos rechazados. El motivo es crítico para rMSSD: si se eliminara simplemente el latido $r_j$ y se concatenara $r_{j-1}$ con $r_{j+1}$, la diferencia $r_{j+1} - r_{j-1}$ cubriría dos intervalos en lugar de uno, fabricando una diferencia artificial que infla rMSSD cuando existe modulación respiratoria o tendencia. Por ello, tanto un latido rechazado como una señal de discontinuidad de radio (`addGap()`) ponen `_prevWasClean = false`, de modo que **se descartan los dos pares adyacentes al artefacto**, $(r_{j-1}, r_j)$ y $(r_j, r_{j+1})$, y únicamente contribuyen a $\sum d_k^2$ y a `pNN50` los pares $(r_{k-1}, r_k)$ formados por dos latidos consecutivos reales aceptados `[HrvCalculator.mc:64,79-82,98,107-116,137]`, `[main:HrvCalculator.mc:45,64,83,90-96,119]`.

### 2.2 Filtro heredado (`main:source/hrv/HrvCalculator.mc`)

El filtro heredado (versión previa conservada en la rama `main`) mantiene un arreglo de latidos aceptados `_cleanRrs`, una ventana deslizante causal `_recentWindow` de tamaño máximo **5**, el indicador `_prevWasClean` y un contador `_consecutiveRejects` `[main:HrvCalculator.mc:5-9,102-105]`. Dado el parámetro de usuario $\tau = \mathrm{artifactThresholdPct}/100 \in \lbrace 0.15, 0.20, 0.25\rbrace$ (por defecto `0.20`) `[main:HrvCalculator.mc:5,19-20]`, `[AppConfig.mc:97-99]`, cada intervalo entrante `rrMs` se procesa en `addBeat(rrMs)` siguiendo exactamente estas reglas:

1. **Contador total y cotas fisiológicas (30-200 bpm).** Se incrementa `_totalBeats`. Si $\mathrm{rrMs} < 300.0\,\mathrm{ms}$ o $\mathrm{rrMs} > 2000.0\,\mathrm{ms}$, se incrementa `_artifactCount`, se fija `_prevWasClean = false` y se retorna `false` sin modificar `_consecutiveRejects` `[main:HrvCalculator.mc:40-47]`.
2. **Filtro de mediana local (ventana de 5 latidos).** Si $\lvert \_recentWindow \rvert \ge 3$, se calcula $m = \mathrm{med}(\_recentWindow)$ (copiando la ventana a un nuevo arreglo y aplicando ordenación burbuja) `[main:HrvCalculator.mc:51-52,243-262]`. Si $m > 0$ y $\lvert \mathrm{rrMs} - m \rvert / m > \tau$, se marca `rejected = true` `[main:HrvCalculator.mc:53-58]`.
3. **Guarda de salto adyacente (25% fijo).** Si `!rejected`, `_prevWasClean` es verdadero y $\lvert \_cleanRrs \rvert > 0$, sea $r_{\mathrm{prev}}$ el último elemento de `_cleanRrs` y $d = \mathrm{rrMs} - r_{\mathrm{prev}}$. Si $\lvert d \rvert / r_{\mathrm{prev}} > 0.25$, se marca `rejected = true`; en caso contrario se marca `addPair = true` `[main:HrvCalculator.mc:62-72]`.
4. **Re-sembrado (*re-seed*) tras 4 rechazos consecutivos:** si `rejected` es verdadero, se incrementa `_consecutiveRejects` `[main:HrvCalculator.mc:74-75]`:
   - Si `_consecutiveRejects < 4`: `_artifactCount += 1`, `_prevWasClean = false`, retorna `false` `[main:HrvCalculator.mc:81-85]`.
   - Si `_consecutiveRejects >= 4`: asume un desplazamiento sostenido real de la frecuencia cardiaca; vacía `_recentWindow = []`, reinicia `_consecutiveRejects = 0`, mantiene `addPair = false` y **acepta** ese cuarto latido (sin contabilizarlo como artefacto y sin formar par con el anterior) `[main:HrvCalculator.mc:76-80]`.
   - Si `!rejected`: reinicia `_consecutiveRejects = 0` `[main:HrvCalculator.mc:86-88]`.
5. **Actualización de acumuladores y ventana.** Si `addPair`, acumula $\_sumSqDiff \mathrel{+}= d^2$, $\_pairCount \mathrel{+}= 1$, e incrementa $\_nn50Count$ si $\lvert d \rvert > 50.0\,\mathrm{ms}$ `[main:HrvCalculator.mc:90-96]`. Añade `rrMs` a `_cleanRrs`, fija `_lastRr = rrMs`, `_prevWasClean = true`, añade `rrMs` a `_recentWindow` y, si su tamaño supera `5`, asigna `_recentWindow = _recentWindow.slice(1, null)` `[main:HrvCalculator.mc:98-105]`. Actualiza `_minHr` y `_maxHr` con `Math.round(60000.0f / rrMs).toNumber()` `[main:HrvCalculator.mc:107-113]`.
6. **Hueco de radio (`addGap`).** Fija `_prevWasClean = false` `[main:HrvCalculator.mc:118-120]`.

### 2.3 Filtro integrado actual (`source/hrv/HrvCalculator.mc`)

El filtro integrado en `source/hrv/HrvCalculator.mc` reemplaza la ventana de 5 latidos y el salto fijo del 25% por una ventana causal de 11 latidos con estadísticos robustos (mediana y MAD no escalada), ensanchamiento con puerta (*gate*), predictor lineal amortiguado de tendencia, anclaje post-rechazo y guarda asimétrica de pausa compensatoria `[HrvCalculator.mc:5-374]`. **Todas las constantes de esta subsección son heurísticas de diseño no validadas clínicamente.**

#### Tabla completa de parámetros del filtro integrado

| Parámetro / Constante | Valor | Rol algorítmico | Traza |
|---|---|---|---|
| `WINDOW_SIZE` | `11` | Capacidad máxima de la ventana causal `_recentWindow` (latidos limpios) | `[HrvCalculator.mc:5]` |
| `MIN_RR_MS` | `300.0f` ms | Cota fisiológica inferior ($\equiv 200\,\mathrm{bpm}$) | `[HrvCalculator.mc:6]` |
| `MAX_RR_MS` | `2000.0f` ms | Cota fisiológica superior ($\equiv 30\,\mathrm{bpm}$) | `[HrvCalculator.mc:7]` |
| `MAX_RSA_DEV` | `0.55f` (55%) | Techo absoluto de `devMed` para `medTol`, `smoothOverride` y `postRejectAnchor` | `[HrvCalculator.mc:8]` |
| `MAX_SLOPE_JUMP` | `0.32f` (32%) | Techo de `jumpFrac` permitido en pasos suaves por tendencia (`smoothStep`) | `[HrvCalculator.mc:9]` |
| `TREND_DAMP` ($\alpha$) | `0.65f` | Factor de amortiguación del predictor lineal $\hat{r} = r_{\mathrm{prev}} + \alpha(r_{\mathrm{prev}} - r_{\mathrm{prev2}})$ | `[HrvCalculator.mc:10]` |
| `HIGH_RSA_MAD_FRAC` | `0.08f` (8%) | Umbral de `madFrac` para activar el régimen de alta RSA en `highRsaOrStartup` | `[HrvCalculator.mc:11]` |
| `MAD_WIDEN_MIN_FRAC` | `0.05f` (5%) | Puerta (*gate*) mínima de `madFrac` para ensanchar `medTol` por encima de $\tau$ (requiere `winSize >= 5`) | `[HrvCalculator.mc:13,301]` |
| `_thresholdFrac` ($\tau$) | `0.15f` / `0.20f` / `0.25f` | Umbral base del usuario (`artifactThresholdPct / 100.0f`; defecto `0.20f`) | `[HrvCalculator.mc:15,35]`, `[settings.xml:40-46]` |
| `jumpCap` (derivado) | $\min(\tau + 0.05,\; 0.25)$ | Tope base de salto adyacente (`0.20` si $\tau=0.15$; `0.25` si $\tau \in \lbrace 0.20, 0.25\rbrace$) | `[HrvCalculator.mc:288]` |
| `predCap` (derivado) | $\min(\tau + 0.05,\; 0.24)$ | Tope de error relativo de predicción (`0.20` si $\tau=0.15$; `0.24` si $\tau \in \lbrace 0.20, 0.25\rbrace$) | `[HrvCalculator.mc:289]` |
| Mínimo para mediana | `winSize >= 3` | Latidos mínimos en `_recentWindow` para calcular `_winMed` | `[HrvCalculator.mc:72,336]` |
| Mínimo para MAD | `winSize >= 5` | Latidos mínimos en `_recentWindow` para calcular `_winMad` y `madFrac` | `[HrvCalculator.mc:290,301,346]` |
| Ventana de arranque | `winSize < 8` | Condición de arranque en `highRsaOrStartup` mientras se llena un ciclo | `[HrvCalculator.mc:291]` |
| `madScale` ($s$) | `2.0f` (`_prevWasClean`) / `1.0f` (si no) | Factor de escala sobre `madFrac` en `medTol` (más conservador tras rechazo/hueco) | `[HrvCalculator.mc:302-303]` |
| Umbral pausa compensatoria | `0.5f * _thresholdFrac` | Umbral unilateral para detectar latido prematuro corto y pausa posterior | `[HrvCalculator.mc:85,272,275]` |
| Umbral de *re-seed* | `_consecutiveRejects >= 4` | Rechazos fisiológicos consecutivos que reinician la ventana y aceptan el 4.º latido | `[HrvCalculator.mc:87]` |
| Umbral `pNN50` | `absFloat(diff) > 50.0f` ms | Umbral estricto sobre pares limpios consecutivos | `[HrvCalculator.mc:110]` |

#### Definición matemática formal

Sea $W = (w_1, \dots, w_n)$ la ventana deslizante de hasta `WINDOW_SIZE = 11` latidos aceptados previos, con $n = \lvert W \rvert$. Al aceptar cada latido se actualizan la mediana local $m$ y la desviación mediana absoluta (MAD, **sin** factor de consistencia normal $1.4826$) `[HrvCalculator.mc:334-355,369-374]`:

**Ec. (4)**

$$
m = \mathrm{med}(W)
$$

si $n \ge 3$ (y $m = 0$ si $n < 3$), y

$$
\mathrm{MAD} = \mathrm{med}(\lbrace \lvert w_k - m \rvert\rbrace_{k=1}^{n})
$$

si $n \ge 5$ (y $\mathrm{MAD} = 0$ si $n < 5$).

donde $\mathrm{med}(\cdot)$ devuelve el elemento central para $n$ impar o la semisuma de los dos elementos centrales para $n$ par `[HrvCalculator.mc:369-374]`. La dispersión relativa se define como $\mathrm{madFrac} = \mathrm{MAD}/m$ si $n \ge 5 \land m > 0$, y $0$ en otro caso `[HrvCalculator.mc:290]`.

**1. Cotas fisiológicas.** Si $r < 300.0$ o $r > 2000.0$, se rechaza inmediatamente, se incrementa `_artifactCount`, se borran `_prevWasClean` y `_prev2WasClean`, y se registra `_lastRejectedShort = (r < 300.0)` sin alterar `_consecutiveRejects` `[HrvCalculator.mc:62-68]`.

**2. Guarda de pausa compensatoria.** Si el latido inmediatamente anterior fue rechazado por corto (`_lastRejectedShort == true`) y $m > 0$, se rechaza un alargamiento excesivo unilateral `[HrvCalculator.mc:271-278]`:

$$
\frac{r - m}{m} > 0.5\,\tau \quad \lor \quad (r_{\mathrm{prev}} > 0 \land \frac{r - r_{\mathrm{prev}}}{r_{\mathrm{prev}}} > 0.5\,\tau \land r > m)
$$

La bandera `_lastRejectedShort` se activa tanto si un latido cayó por debajo de `300.0 ms` `[HrvCalculator.mc:66]` como si fue rechazado por `isBeatArtifact` con $m > 0 \land r < m(1 - 0.5\tau)$ `[HrvCalculator.mc:85]`.

**3. Cinemática local y predictor amortiguado de tendencia.** Sean $r_{\mathrm{prev}}$ el último latido de `_cleanRrs` (si existe) y `_prev2WasClean` verdadero únicamente cuando el latido anterior formó un par continuo limpio (`addPair == true`), lo que garantiza que $(r_{\mathrm{prev2}}, r_{\mathrm{prev}})$ son dos latidos consecutivos reales sin artefactos, huecos ni *re-seed* entre ellos `[HrvCalculator.mc:107-116,280-286]`:

$$
\mathrm{jumpFrac} = \frac{\lvert r - r_{\mathrm{prev}} \rvert}{r_{\mathrm{prev}}}
$$

si $\mathrm{\_prevWasClean} \land r_{\mathrm{prev}} > 0$; en otro caso $\mathrm{jumpFrac} = 0$.

**Ec. (5)**

$$
\hat{r} = r_{\mathrm{prev}} + 0.65\,(r_{\mathrm{prev}} - r_{\mathrm{prev2}})
$$

$$
\mathrm{predErr} = \frac{\lvert r - \hat{r} \rvert}{r_{\mathrm{prev}}}
$$

si $\mathrm{\_prevWasClean} \land \mathrm{\_prev2WasClean} \land \lvert C \rvert \ge 2$; en otro caso $\mathrm{predErr} = 999.0$.

Con $\mathrm{jumpCap} = \min(\tau + 0.05, 0.25)$, $\mathrm{predCap} = \min(\tau + 0.05, 0.24)$ y $\mathrm{highRsaOrStartup} \equiv (n < 8) \lor (\mathrm{madFrac} \ge 0.08)$, se define el paso suave (`smoothStep`) `[HrvCalculator.mc:288-295]`:

$$
\mathrm{smoothStep} \iff \mathrm{\_prevWasClean} \land (\mathrm{jumpFrac} \le \mathrm{jumpCap} \;\lor\; (\mathrm{\_prev2WasClean} \land \mathrm{highRsaOrStartup} \land \mathrm{jumpFrac} \le 0.32 \land \mathrm{predErr} \le \mathrm{predCap}))
$$

**4. Desviación frente a mediana con puerta MAD y dos anulaciones (*overrides*):** si $m > 0$, sea $\mathrm{devMed} = \lvert r - m \rvert/m$. La tolerancia de mediana `medTol` se ensancha mediante $s \cdot \mathrm{madFrac}$ solo cuando $n \ge 5$ y se supera la puerta `MAD_WIDEN_MIN_FRAC = 0.05` `[HrvCalculator.mc:298-304]`:

**Ec. (6)**

$$
\mathrm{medTol} = \min(\tau + s \cdot \mathrm{madFrac},\; 0.55)
$$

si $n \ge 5 \land \mathrm{madFrac} \ge 0.05$; en otro caso $\mathrm{medTol} = \tau$. El factor de escala $s$ vale $2.0$ si $\mathrm{\_prevWasClean}$ y $1.0$ si $\neg\mathrm{\_prevWasClean}$.

Si $\mathrm{devMed} > \mathrm{medTol}$, el latido se rechaza salvo que cumpla una de dos condiciones acotadas por `MAX_RSA_DEV = 0.55` `[HrvCalculator.mc:305-311]`:

- **Anulación por trayectoria suave (`smoothOverride`).**

$$
\mathrm{smoothStep} \land \mathrm{\_prev2WasClean} \land \mathrm{highRsaOrStartup} \land (\mathrm{predErr} \le \mathrm{predCap}) \land (\mathrm{devMed} \le 0.55)
$$

- **Anclaje post-rechazo (`postRejectAnchor`).** Permite reenganchar con el último latido limpio $r_{\mathrm{prev}}$ tras un artefacto o hueco cuando la mediana aún está rezagada:

$$
\neg\mathrm{\_prevWasClean} \land (r_{\mathrm{prev}} > 0) \land (\frac{\lvert r - r_{\mathrm{prev}} \rvert}{r_{\mathrm{prev}}} \le \tau) \land (\mathrm{devMed} \le 0.55)
$$

**5. Guarda de suavidad adyacente.** Finalmente, si `_prevWasClean && prev > 0 && !smoothStep`, se rechaza el latido `[HrvCalculator.mc:315-317]`.

**6. Re-sembrado (*re-seed*) y `addGap()`:**
- Si `isBeatArtifact` retorna `true`, se actualiza `_lastRejectedShort` y se incrementa `_consecutiveRejects`. Al llegar a `4`, se reinician `_recentWindow = []`, `_winMed = 0`, `_winMad = 0`, `_consecutiveRejects = 0`, `_lastRejectedShort = false`, `_prev2WasClean = false`, `addPair = false`, y el cuarto latido se acepta sin sumar a `_artifactCount` `[HrvCalculator.mc:84-105]`.
- `addGap()` pone a `false` las tres banderas `_prevWasClean`, `_prev2WasClean` y `_lastRejectedShort`, preservando `_recentWindow`, `_winMed`, `_winMad` y `_consecutiveRejects` `[HrvCalculator.mc:136-140]`.

#### Complejidad y memoria por latido

- **Tiempo.** En latidos rechazados no se llama a `updateWindowStats()`, por lo que `addBeat` ejecuta un número constante de operaciones aritméticas ($O(1)$). En latidos aceptados, `pushRecentWindow` desplaza a lo sumo $W - 1 = 10$ elementos *in-place* `[HrvCalculator.mc:322-332]` y `updateWindowStats` ejecuta dos ordenaciones burbuja (`sortFloatPrefix`) de tamaño $n \le 11$ (a lo sumo $2 \times \binom{11}{2} = 110$ comparaciones/intercambios) `[HrvCalculator.mc:334-367]`. Así, la complejidad temporal es $O(W^2)$ con $W \le 11$ fijo, es decir, $O(1)$ estrictamente acotado por latido.
- **Memoria.** El arreglo auxiliar `_sortScratch` se preasigna una única vez con longitud `11` (`[0.0f, ..., 0.0f]`) `[HrvCalculator.mc:18]` y `pushRecentWindow` evita `.slice(1, null)`, logrando **cero asignaciones temporales por latido** en el filtrado. (El historial de sesión `_cleanRrs.add(rrMs)` sigue creciendo linealmente con los latidos aceptados para calcular `meanRr` y `sdnn` al finalizar `[HrvCalculator.mc:118,184-202]`.)

#### Pseudocódigo exacto (`addBeat` e `isBeatArtifact`)

El siguiente pseudocódigo reproduce línea por línea `[HrvCalculator.mc:58-140,263-374]`:

```text
function isBeatArtifact(rrMs, med, prev, winSize, cleanCount) -> Boolean:
    # 1. Guarda de pausa compensatoria tras latido prematuro corto
    if _lastRejectedShort and med > 0.0:
        if (rrMs - med) / med > 0.5 * _thresholdFrac:
            return true
        if prev > 0.0 and (rrMs - prev) / prev > 0.5 * _thresholdFrac and rrMs > med:
            return true

    # 2. Salto adyacente y predicción de tendencia amortiguada
    jumpFrac = (_prevWasClean and prev > 0.0) ? abs(rrMs - prev) / prev : 0.0
    predErr  = 999.0
    if _prevWasClean and _prev2WasClean and cleanCount >= 2:
        prev2   = _cleanRrs[cleanCount - 2]
        pred    = prev + TREND_DAMP * (prev - prev2)         # TREND_DAMP = 0.65
        predErr = abs(rrMs - pred) / prev

    jumpCap = min(_thresholdFrac + 0.05, 0.25)
    predCap = min(_thresholdFrac + 0.05, 0.24)
    madFrac = (winSize >= 5 and med > 0.0) ? (_winMad / med) : 0.0
    highRsaOrStartup = (winSize < 8) or (madFrac >= HIGH_RSA_MAD_FRAC)  # 0.08
    smoothStep = _prevWasClean and (
        jumpFrac <= jumpCap or
        (_prev2WasClean and highRsaOrStartup and jumpFrac <= MAX_SLOPE_JUMP and predErr <= predCap)
    )                                                                    # MAX_SLOPE_JUMP = 0.32

    # 3. Chequeo de mediana local con ensanchamiento por MAD con puerta
    if med > 0.0:
        devMed = abs(rrMs - med) / med
        medTol = _thresholdFrac
        if winSize >= 5 and madFrac >= MAD_WIDEN_MIN_FRAC:               # 0.05
            madScale = _prevWasClean ? 2.0 : 1.0
            medTol   = min(_thresholdFrac + madScale * madFrac, MAX_RSA_DEV)  # 0.55
        if devMed > medTol:
            smoothOverride   = smoothStep and _prev2WasClean and highRsaOrStartup
                               and (predErr <= predCap) and (devMed <= MAX_RSA_DEV)
            postRejectAnchor = (not _prevWasClean) and (prev > 0.0)
                               and (abs(rrMs - prev) / prev <= _thresholdFrac)
                               and (devMed <= MAX_RSA_DEV)
            if (not smoothOverride) and (not postRejectAnchor):
                return true

    # 4. Guarda de salto adyacente / suavidad de trayectoria
    if _prevWasClean and prev > 0.0 and (not smoothStep):
        return true

    return false


function addBeat(rrMs) -> Boolean:
    _totalBeats += 1

    # Cotas fisiológicas (30 - 200 bpm)
    if rrMs < MIN_RR_MS or rrMs > MAX_RR_MS:                 # [300.0, 2000.0]
        _artifactCount     += 1
        _prevWasClean       = false
        _prev2WasClean      = false
        _lastRejectedShort  = (rrMs < MIN_RR_MS)
        return false

    winSize    = size(_recentWindow)
    cleanCount = size(_cleanRrs)
    med        = (winSize >= 3) ? _winMed : 0.0
    prev       = (cleanCount > 0) ? _cleanRrs[cleanCount - 1] : 0.0
    rejected   = isBeatArtifact(rrMs, med, prev, winSize, cleanCount)

    addPair = false
    diff    = 0.0
    if (not rejected) and _prevWasClean and prev > 0.0:
        diff    = rrMs - prev
        addPair = true

    if rejected:
        _lastRejectedShort   = (med > 0.0 and rrMs < med * (1.0 - 0.5 * _thresholdFrac))
        _consecutiveRejects += 1
        if _consecutiveRejects >= 4:                         # Re-seed sin formar par
            _recentWindow       = []
            _winMed             = 0.0
            _winMad             = 0.0
            _consecutiveRejects = 0
            _lastRejectedShort  = false
            _prev2WasClean      = false
            addPair             = false
        else:
            _artifactCount += 1
            _prevWasClean   = false
            _prev2WasClean  = false
            return false
    else:
        _consecutiveRejects = 0
        _lastRejectedShort  = false

    if addPair:
        _sumSqDiff += diff * diff
        _pairCount += 1
        if abs(diff) > 50.0:
            _nn50Count += 1
        _prev2WasClean = true
    else:
        _prev2WasClean = false

    append(_cleanRrs, rrMs)
    _lastRr       = rrMs
    _prevWasClean = true

    pushRecentWindow(rrMs)      # desplazamiento in-place si size == 11
    updateWindowStats()         # copia a _sortScratch[0..n-1], ordena -> _winMed; si n>=5 -> _winMad

    instHr = round(60000.0 / rrMs)
    if _minHr == 0 or instHr < _minHr: _minHr = instHr
    if instHr > _maxHr:                _maxHr = instHr
    return true


function addGap():
    _prevWasClean      = false
    _prev2WasClean     = false
    _lastRejectedShort = false
```

### 2.4 Justificación fisiológica y matemática del rediseño

1. **Por qué la respiración guiada a 6 resp/min rompe una ventana causal de 5 latidos.** La guía respiratoria de TrueHRV impone un ciclo de $T_{\mathrm{resp}} = 10\,\mathrm{s}$ (4 s inhalación, 6 s exhalación; $0.1\,\mathrm{Hz}$) `[MeasureView.mc:475-477]`. En un deportista en reposo con $\mathrm{FC} = 50$-$60\,\mathrm{bpm}$ ($\overline{RR} = 1000$-$1200\,\mathrm{ms}$), un ciclo respiratorio completo dura entre 8.3 y 10 latidos. Una ventana causal de **5 latidos** abarca aproximadamente **medio ciclo respiratorio** ($\sim 5$-$6\,\mathrm{s}$). Al culminar la inhalación (o exhalación), los 5 latidos de la ventana se concentran en un extremo de la onda sinusoidal de RSA, desplazando la mediana hacia ese valle o pico. Cuando comienza la semionda opuesta, los latidos legítimos se alejan de la mediana rezagada casi el doble de la amplitud unilateral de RSA: por ejemplo, con una amplitud de $\pm 15\%$ respecto a la media, si la mediana de 5 latidos se sitúa en $0.88\,\overline{RR}$ y el pico espiratorio alcanza $1.15\,\overline{RR}$, la desviación relativa alcanza $(1.15 - 0.88)/0.88 \approx 30.7\%$, superando tanto el umbral del 20% como el del 25%. Los rechazos congelan la ventana en la fase previa hasta forzar el *re-seed* al 4.º latido, amputando sistemáticamente las pendientes de máxima variabilidad y sesgando a la baja rMSSD (pudiendo además degradar la señal a `QUALITY_POOR`).
2. **Por qué una ventana $\ge$ un ciclo respiratorio (`WINDOW_SIZE = 11`).** Con 11 latidos, la ventana cubre $\approx 11\,\mathrm{s}$ a 60 bpm ($\ge 10\,\mathrm{s}$ incluso hasta $66\,\mathrm{bpm}$, y 2-3 ciclos completos bajo respiración espontánea de 12-15 resp/min). Al contener al menos un periodo completo, la mediana permanece anclada cerca del centro del ciclo y la MAD mide la amplitud real de la modulación respiratoria. En el arranque (`winSize < 8`), cuando aún no se completa un ciclo, `highRsaOrStartup` habilita temporalmente el predictor amortiguado para seguir la pendiente inicial `[HrvCalculator.mc:291]`.
3. **Por qué cerrar con puerta el ensanchamiento por MAD (`MAD_WIDEN_MIN_FRAC = 0.05`).** En sujetos con HRV baja (estrés agudo, edad avanzada, FC de reposo alta o respiración superficial), la dispersión fisiológica latido a latido es pequeña ($\mathrm{madFrac} < 0.05$). Ensanchar `medTol` incondicionalmente con $2 \cdot \mathrm{madFrac}$ relajaría innecesariamente el filtro en perfiles de baja variabilidad, elevando los falsos negativos frente a ectópicos leves. El comentario explícito en código recoge este criterio: por debajo del 5% se conserva exactamente el umbral del usuario `_thresholdFrac` `[HrvCalculator.mc:12-13,300-304]`.

> **Estado de validación.** El filtro integrado de 11 latidos fue ajustado mediante simulaciones sintéticas deterministas (`tests/hrv_filter_study.py`: respiración guiada a 6/min, respiración espontánea, baja HRV y artefactos inyectados), pero **no ha sido validado** sobre bases de datos de ECG anotadas clínicamente (p. ej. MIT-BIH) ni sobre registros pareados ECG-banda en humanos.

### 2.5 Clasificación de calidad y puerta de señal pobre

Al finalizar la medición, `classifyQuality(artPct, validBeats)` asigna uno de tres niveles (idénticos en el filtro integrado y en el heredado) `[HrvCalculator.mc:253-261]`, `[main:HrvCalculator.mc:233-241]`, `[HrvModels.mc:15-18]`:

| Nivel | Código | Condición exacta |
|---|---|---|
| `QUALITY_POOR` | `2` | $\mathrm{validBeats} < 20 \;\lor\; \mathrm{artPct} > 10.0\%$ |
| `QUALITY_FAIR` | `1` | $\mathrm{validBeats} \ge 20 \;\land\; 5.0\% \le \mathrm{artPct} \le 10.0\%$ |
| `QUALITY_GOOD` | `0` | $\mathrm{validBeats} \ge 20 \;\land\; \mathrm{artPct} < 5.0\%$ |

donde $\mathrm{artPct} = 100 \cdot \mathrm{artifactCount} / \mathrm{totalBeats}$ (o `0.0` si `totalBeats == 0`) `[HrvCalculator.mc:154-159]`. En el test ortostático, `attachOrthostatic` asigna la peor calidad de ambas fases: `quality = max(supineRes.quality, standRes.quality)` `[HrvCalculator.mc:246-248]`.

**Puerta de señal pobre (`MeasureView.mc:257-261`).** Si `result.quality == QUALITY_POOR` (en protocolo matutino o en **cualquiera** de las dos fases del test ortostático):

1. Se descarta inmediatamente la sesión FIT (`_fitRecorder.discard()`) `[MeasureView.mc:258]`.
2. Se redirige la vista a `PoorSignalView` / `PoorSignalDelegate`, mostrando el motivo principal (`validBeats < 20` si `artifactPct <= 10.0%`, o `artifactPct` en caso contrario) y un aviso para revisar la banda y repetir `[MeasureView.mc:259-260]`, `[PoorSignalView.mc:32-47]`, `[PoorSignalDelegate.mc:9-17]`.
3. **No** se guarda el FIT, **no** se abre el cuestionario, **no** se ejecuta `BaselineEngine.evaluate`, **no** se guarda ningún `DailyRecord` en `HistoryStore` (preservando cualquier lectura previa válida del mismo día) y **no** se sincroniza nada con Intervals.icu `[MeasureView.mc:257-272]`.

Como segunda línea de defensa para registros históricos anteriores a esta puerta, `BaselineEngine.isBaselineEligible` excluye además cualquier registro con `artPct > 10.0f` o `rmssd <= 0.0f` `[BaselineEngine.mc:21-29]`.

---

## 3. Métricas HRV y protocolo de medición

### 3.1 Definición de pares válidos y ecuaciones de métricas

Sea $C = (r_1, \dots, r_N)$ la secuencia de $N = \mathrm{\_cleanRrs.size()}$ intervalos RR aceptados por el filtro (`validBeats`), y sea $\mathcal{P} \subseteq \lbrace 2, \dots, N\rbrace$ el subconjunto de índices donde $r_k$ y $r_{k-1}$ son **latidos consecutivos reales aceptados** sin ningún latido rechazado, hueco de radio (`addGap`) ni *re-seed* intermedio (`addPair == true`), con $M = \lvert \mathcal{P} \rvert = \mathrm{\_pairCount}$ y diferencias sucesivas $d_k = r_k - r_{k-1}$ `[HrvCalculator.mc:79-82,107-116]`, `[main:HrvCalculator.mc:64-72,90-96]`.

En `computeResult()` (`HrvCalculator.mc:172-221`; `main:HrvCalculator.mc:152-201`) se calculan:

**Intervalo RR medio y frecuencia cardiaca en reposo** (para $N > 0$) `[HrvCalculator.mc:184-192]`:

**Ec. (7)** ($\overline{RR}$ en ms; $\mathrm{RHR}$ en bpm)

$$
\overline{RR} = \frac{1}{N} \sum_{i=1}^{N} r_i
$$

$$
\mathrm{RHR} = \frac{60000.0}{\overline{RR}}
$$

Nótese que $\mathrm{RHR}$ equivale a la media armónica de las frecuencias cardiacas instantáneas $60000/r_i$, que es la definición fisiológicamente exacta de frecuencia media sobre el intervalo total de registro (práctica estándar).

**FC mínima y máxima instantáneas.** Se actualizan en línea por cada latido aceptado mediante $\mathrm{HR}_i = \mathrm{round}(60000.0 / r_i)$ convertido a entero (`toNumber()`), tomando $\min_{1\le i\le N} \mathrm{HR}_i$ y $\max_{1\le i\le N} \mathrm{HR}_i$ `[HrvCalculator.mc:125-131]`.

**SDNN** (desviación estándar muestral con corrección de Bessel $N - 1$, para $N > 1$; `0.0` si $N \le 1$) `[HrvCalculator.mc:194-201]`:

**Ec. (8)** ($\mathrm{SDNN}$ en ms)

$$
\mathrm{SDNN} = \sqrt{\frac{1}{N - 1} \sum_{i=1}^{N} (r_i - \overline{RR})^2}
$$

**rMSSD** (raíz cuadrática media de diferencias sucesivas, para $M > 0$; `0.0` si $M = 0$) `[HrvCalculator.mc:204-205]`:

**Ec. (9)** ($\mathrm{rMSSD}$ en ms)

$$
\mathrm{rMSSD} = \sqrt{\frac{1}{M} \sum_{k \in \mathcal{P}} d_k^2}
$$

Durante la medición en curso, `getLiveRmssd()` aplica la misma fórmula pero retorna `0.0` mientras $M < 5$ `[HrvCalculator.mc:165-170]`.

**Logaritmo natural de rMSSD** (práctica estándar para normalizar la distribución asimétrica positiva de rMSSD `[Plews 2013]`), con guarda `rmssd > 0.1f` (si $\mathrm{rMSSD} \le 0.1\,\mathrm{ms}$, `lnRmssd` permanece en `0.0`) `[HrvCalculator.mc:207-208]`:

**Ec. (10)**

$$
\ln\mathrm{rMSSD} = \ln(\mathrm{rMSSD})
$$

**pNN50** (porcentaje de pares adyacentes válidos cuya diferencia absoluta supera **estrictamente** `50.0 ms`, para $M > 0$) `[HrvCalculator.mc:110-112,206]`:

**Ec. (11)** ($\mathrm{pNN50}$ en %)

$$
\mathrm{pNN50} = \frac{100.0}{M} \sum_{k \in \mathcal{P}} \mathbf{1}(\lvert d_k \rvert > 50.0)
$$

### 3.2 Aspectos numéricos

- **Precisión *float32*:** todos los acumuladores (`sumRr`, `sumSqMean`, `_sumSqDiff`) son `Float` de 32 bits (`~7` dígitos significativos). Para `SDNN`, el cálculo emplea un algoritmo en dos pasadas (primero $\overline{RR}$, luego $\sum(r_i - \overline{RR})^2$), evitando la cancelación catastrófica de la fórmula en una pasada $\sum r_i^2 - N\overline{RR}^2$ `[HrvCalculator.mc:185-200]`. Para `rMSSD`, `_sumSqDiff` suma directamente $d_k^2$ (valores no negativos $\sim 10^2$-$10^5\,\mathrm{ms}^2$), sin compensación de Kahan, suficiente para $M \lesssim 600$ en sesiones de hasta 180 s.
- **Guarda del logaritmo.** El umbral `res.rmssd > 0.1f` impide evaluar $\ln(0)$ o producir valores extremos negativos con señales degeneradas de variabilidad casi nula `[HrvCalculator.mc:207]`.

### 3.3 Duraciones, estabilización, respiración guiada y práctica ultra-corta

| Parámetro de protocolo | Valores configurables | Por defecto | Traza |
|---|---|---|---|
| Duración matutina (`measureDurationSec`) | `60`, `90`, `120`, `180` s | `60` s | `[properties.xml:4]`, `[settings.xml:9-16]`, `[SettingsMenu.mc:141-145]` |
| Estabilización (`warmupSec`) | `0`, `10`, `15`, `30`, `45`, `60` s | `10` s | `[properties.xml:6]`, `[settings.xml:23-32]`, `[SettingsMenu.mc:151-156]` |
| Respiración guiada (`guidedBreathing`) | `false` / `true` | `false` | `[properties.xml:9]`, `[settings.xml:53-55]` |

- **Estabilización (*warm-up*):** al recibir `STATUS_CONNECTED` (o el primer latido en `STATE_SEARCHING`), `MeasureView` entra en `STATE_WARMUP` si `_warmupSec > 0` `[MeasureView.mc:122-124,143-145,173-180]`. Durante `STATE_WARMUP` se muestran FC y RR en vivo pero **no** se alimentan `HrvCalculator` ni `FitRecorder`; al completarse `_warmupSec`, `startSupineRecording()` reinicia `_supineCalc.reset()`, inicia el registro FIT y vibra `[MeasureView.mc:182-188,204-208]`.
- **Respiración guiada (6 resp/min).** Cuando está activa, `drawBreathingCue()` dibuja un anillo pulsante y las etiquetas *Inhale*/*Exhale* exclusivamente en `STATE_RECORDING` (no en `STATE_STANDING`), siguiendo `cycle = _phaseElapsed % 10`: inhalación de 4 s (`cycle < 4`) y exhalación de 6 s (`cycle >= 4`), es decir, $0.1\,\mathrm{Hz}$ `[MeasureView.mc:347-351,475-491]`. Dado que la respiración a $0.1\,\mathrm{Hz}$ amplifica notablemente la RSA y eleva rMSSD frente a la respiración espontánea, el usuario debe mantener esta opción constante entre sesiones para preservar la comparabilidad longitudinal (no existe en `DailyRecord` un campo que distinga sesiones guiadas de espontáneas `[HrvModels.mc:163-189]`).
- **Relación con la práctica ultra-corta.** El estándar histórico de análisis de HRV en reposo a corto plazo establece registros de 5 min *(por verificar)* `[Task Force 1996]`. En monitorización deportiva diaria, la práctica ultra-corta (*ultra-short-term HRV*) emplea registros de 60 s *(por verificar)* precedidos de estabilización para $\ln(\mathrm{rMSSD})$, métrica vagal que ha mostrado alta concordancia con registros de 5 min *(por verificar)* en deportistas (ver `[Esco 2014]` *(por verificar duración exacta de estabilización)*, `[Nakamura 2015]` *(por verificar)*, `[Plews 2013]`). Por el contrario, **SDNN** depende directamente de la duración del registro al reflejar la varianza total de todas las componentes espectrales incluidas en la ventana `[Task Force 1996]`, por lo que un SDNN de 60 s no es comparable con referencias de 5 min ni de 24 h *(por verificar)*.

---

## 4. Línea base y motor de preparación (*readiness*)

Toda la lógica de línea base, puntuación relativa y recomendaciones diarias reside en `BaselineEngine` (`source/hrv/BaselineEngine.mc`).

### 4.1 Elegibilidad de registros (`isBaselineEligible`)

Un `DailyRecord` $r$ es elegible para alimentar la línea base si y solo si satisface `[BaselineEngine.mc:21-29]`:

**Ec. (12)**

$$
\mathrm{eligible}(r) \iff (r.\mathrm{rmssd} > 0.0) \;\land\; (r.\mathrm{artPct} \le 10.0) \;\land\; ((r.\mathrm{tags} \;\mathrm{AND}\; (\mathrm{TAG\_SICK} \;\mathrm{OR}\; \mathrm{TAG\_INJURY})) = 0)
$$

donde `TAG_SICK = 4` y `TAG_INJURY = 64` `[HrvModels.mc:33,37]`. Con la métrica normalizada (Sección 4.7) se exige además $r.\mathrm{rhr} > 0$. `TAG_LOW_INTAKE` (`256`) **no** excluye el día: son justo los días que la regla de VFC alta con FC baja necesita ver.

Al invocar `evaluate(todayRecord, history)` `[BaselineEngine.mc:69-102]`:
- Se construye `priorValid` con todos los registros de `history` que cumplen `!r.date.equals(todayRecord.date) && isBaselineEligible(r)` (evitando duplicar el día actual al remedir o reevaluar).
- Se construye `allValid` copiando `priorValid` y añadiendo `todayRecord` **solo** si `isBaselineEligible(todayRecord)` es verdadero.
- Se define `daysCollected = allValid.size()` `[BaselineEngine.mc:102]`.

**Justificación (decisión de diseño).** Excluir señales pobres (`artPct > 10%` o `rmssd <= 0`) y días marcados como enfermedad o lesión evita que episodios patológicos o ruidosos reduzcan artificialmente la media o inflen la desviación estándar de 60 días, lo que ensancharía el rango normal y reduciría la sensibilidad de detección en días posteriores. Aunque `todayRecord` con `TAG_SICK`/`TAG_INJURY` no entra en `allValid`, sí activa los suelos de seguridad en el árbol de decisión (Sección 4.3).

### 4.2 Línea base de 7 días y rango normal de 60 días

Con `SEC_PER_DAY = 86400` `[BaselineEngine.mc:5]`, `BaselineEngine.evaluate` define dos ventanas móviles basadas en la marca temporal `todayRecord.ts` y en el orden cronológico del arreglo:

1. **Línea base móvil de 7 días** `[BaselineEngine.mc:105-129]`: recorre `allValid` desde el final hacia atrás, recopilando hasta **7 registros** que verifiquen `todayRecord.ts <= 0 || rec.ts >= todayRecord.ts - 7 * 86400`. Sea $W_7$ ese conjunto y $n_7 = \mathrm{count7} = \lvert W_7 \rvert$.
   - Si $n_7 > 0$: $\mu_7 = \frac{1}{n_7}\sum_{i \in W_7} \ln\mathrm{rMSSD}_i$ (`baseline7d`) y $\mathrm{RHR}_7 = \frac{1}{n_7}\sum_{i \in W_7} \mathrm{RHR}_i$ (`rhr7d`).
   - Si $n_7 = 0$ (p. ej. hoy está excluido por enfermedad y no hay registros elegibles en los últimos 7 días): se asigna $\mu_7 = \mathrm{todayRecord.lnRmssd}$ y $\mathrm{RHR}_7 = \mathrm{todayRecord.rhr}$.
   - La constante `MIN_7D_SAMPLES = 3` `[BaselineEngine.mc:6]` exige $n_7 \ge 3$ antes de que puedan dispararse las alertas de tendencia de 7 días (`REASON_TREND_DROP`), evitando falsos positivos cuando una ventana dispersa tras huecos de medición contiene solo 1 o 2 muestras `[BaselineEngine.mc:304,316]`.

2. **Ventana de referencia de 60 días** `[BaselineEngine.mc:151-209]`:
   - Selección de fuente: `refSource = (priorValid.size() >= 4) ? priorValid : allValid` `[BaselineEngine.mc:152]`. Así, a partir de 4 días elegibles previos, `todayRecord` queda fuera de su propia referencia; con menos de 4 días previos (incluido el día 4 cuando `priorValid.size() == 3` y `todayRecord` es elegible), `todayRecord` participa en `refSource`.
   - Filtrado: recorre `refSource` hacia atrás, recopilando hasta **60 registros** que verifiquen `todayRecord.ts <= 0 || rec.ts >= todayRecord.ts - 60 * 86400`. Sea $W_{60}$ (`refWindow`) con $n_{\mathrm{ref}} = \lvert W_{60} \rvert$.
   - Si $n_{\mathrm{ref}} > 0$, se calculan las medias $\mu_{60}$ (`mean60d`) y $\mathrm{RHR}_{60}$ (`rhrMean60d`); si además $n_{\mathrm{ref}} > 1$, se calculan las desviaciones estándar muestrales ($n_{\mathrm{ref}} - 1$) $s_{60}$ (`sd60d`) y $s_{\mathrm{RHR},60}$ (`rhrSd60d`). Si $n_{\mathrm{ref}} = 0$, se recurre a los valores de hoy con $s_{60} = s_{\mathrm{RHR},60} = 0$ `[BaselineEngine.mc:163-198]`.

**Ec. (13a)**

$$
\mu_{60} = \frac{1}{n_{\mathrm{ref}}} \sum_{i \in W_{60}} \ln\mathrm{rMSSD}_i
$$

$$
s_{60} = \sqrt{\frac{1}{n_{\mathrm{ref}} - 1} \sum_{i \in W_{60}} (\ln\mathrm{rMSSD}_i - \mu_{60})^2}
$$

**Ec. (13b)**

$$
s_{\mathrm{eff}} = \max(s_{60},\; 0.08)
$$

$$
s_{\mathrm{RHR{,}eff}} = \max(s_{\mathrm{RHR},60},\; 1.5\,\mathrm{bpm})
$$

Los suelos de desviación estándar (`0.08` para $\ln\mathrm{rMSSD}$ y `1.5 bpm` para $\mathrm{RHR}$) son **heurísticas de diseño** que evitan bandas degeneradas o hipersensibles en fases iniciales o rachas muy estables `[BaselineEngine.mc:200-201]`.

A partir de ellos se definen el rango normal basado en el *Smallest Worthwhile Change* (SWC = $\pm 0.5\,\mathrm{SD}$ *(por verificar)* de $\ln\mathrm{rMSSD}$, práctica estándar en monitorización de deportistas `[Plews 2013]`, `[Hopkins 2009]`), el umbral de caída severa (heurística) y la bandera de FC elevada (heurística) `[BaselineEngine.mc:203-205,248]`:

**Ec. (14a)**

$$
\mathrm{swcLow} = \mu_{60} - 0.5\,s_{\mathrm{eff}}
$$

$$
\mathrm{swcHigh} = \mu_{60} + 0.5\,s_{\mathrm{eff}}
$$

$$
\mathrm{severeLow} = \mu_{60} - 1.0\,s_{\mathrm{eff}}
$$

**Ec. (14b)**

$$
\mathrm{rhrHigh} \iff \mathrm{todayRhr} > \mathrm{RHR}_{60} + 1.5\,s_{\mathrm{RHR{,}eff}}
$$

Además, si $\mu_{60} > 0$, se computa `deltaFromBaselinePct = ((todayLn - mean60d) / mean60d) * 100.0f` `[BaselineEngine.mc:207-209]` (almacenado en `BaselineStatus`, no renderizado en la interfaz).

**Efecto del tope de registros sobre las ventanas (relojes de la clase de 128 KB).** Ambas ventanas se recorren sobre el historial almacenado, que `HistoryStore.maxRecords()` limita a `75` registros, o a `7` cuando `System.getSystemStats().totalMemory` es menor que `262144` B (Sección 6.1) `[HistoryStore.mc:11,15-16,19-24]`. En esos relojes (fr245, fenix6, fenix6s y enduro en el simulador) la ventana de referencia de 60 días se construye, por tanto, con **como máximo 7 días**, porque `refWindow` no puede contener más registros que los almacenados `[BaselineEngine.mc:151-160]`. El rango normal (`mean60d ± 0.5 SD`) y `sd60d` se estiman con menos datos y son más ruidosos que con la ventana completa, y la ventana móvil de 7 días y la de referencia se apoyan en casi los mismos registros. El efecto de esta reducción sobre la tasa de falsas alarmas **no se ha cuantificado**: la calibración bajo $H_0$ de `docs/VALIDATION.md` §4 se ejecutó con un máximo de 75 registros. En esos mismos relojes `InsightsView` no se abre, porque necesita `MIN_TAGGED + MIN_UNTAGGED = 13` registros `[TrendsDelegate.mc:35-42]`, `[InsightsEngine.mc:5-6]`, y el indicador de constancia cuenta los últimos 7 días sobre 7 (Sección 5.2) `[HomeView.mc:77-87]`.

### 4.3 Reglas de decisión en orden exacto de evaluación

`BaselineEngine.evaluate` precalcula las banderas de confirmación a dos días (`prevLn`, `hasPrev`, `lowToday`, `severeToday`, `confirmedSevere`, `confirmedLow`), la bandera de RHR elevada (`rhrHigh`) y las etiquetas de seguridad (`isSick`, `isInjured`) `[BaselineEngine.mc:248-278]`, y evalúa a continuación una cascada determinista `if / else if` que retorna en la primera coincidencia `[BaselineEngine.mc:281-339]`. Toda la jerarquía de reglas, la confirmación a dos días, los umbrales ortostáticos fijos (`28.0` y `25.0 bpm`), el factor `1.5` de RHR, el umbral severo `-1.0 SD` y la regla subjetiva son **heurísticas de diseño no validadas clínicamente**.

| Orden | Condición exacta en código | `adviceCode` (Etiqueta UI) | `reasonCode` | Traza |
|---:|---|---|---|---|
| 1 | `isSick && daysCollected >= 4 && (lowToday \|\| rhrHigh)` | `ADVICE_RED` (`3`, REST) | `REASON_SICK_FLAG` (`6`) | `[BaselineEngine.mc:281-285]` |
| 2 | `daysCollected < 4 && isSick` | `ADVICE_AMBER` (`2`, REDUCE) | `REASON_SICK_FLAG` (`6`) | `[BaselineEngine.mc:287-290]` |
| 3 | `daysCollected < 4 && isInjured` | `ADVICE_AMBER` (`2`, REDUCE) | `REASON_INJURY_FLAG` (`9`) | `[BaselineEngine.mc:287,291-293]` |
| 4 | `daysCollected < 4` (en otro caso) | `ADVICE_BUILDING` (`0`, BUILDING) | `REASON_BUILDING` (`0`) | `[BaselineEngine.mc:287,294-298]` |
| 5 | `confirmedSevere && daysCollected >= 7` | `ADVICE_RED` (`3`, REST) | `REASON_SEVERE_DROP` (`4`) | `[BaselineEngine.mc:301-303]` |
| 6 | `count7 >= 3 && baseline7d < swcLow && lowToday` | `ADVICE_RED` (`3`, REST) | `REASON_TREND_DROP` (`3`) | `[BaselineEngine.mc:304-306]` |
| 7 | `todayRecord.ortho && todayRecord.dHr >= 28.0 && lowToday` | `ADVICE_RED` (`3`, REST) | `REASON_ORTHO_STRESS` (`8`) | `[BaselineEngine.mc:307-309]` |
| 8 | `isSick` | `ADVICE_AMBER` (`2`, REDUCE) | `REASON_SICK_FLAG` (`6`) | `[BaselineEngine.mc:310-312]` |
| 9 | `isInjured` | `ADVICE_AMBER` (`2`, REDUCE) | `REASON_INJURY_FLAG` (`9`) | `[BaselineEngine.mc:313-315]` |
| 10 | `count7 >= 3 && baseline7d < swcLow` | `ADVICE_AMBER` (`2`, REDUCE) | `REASON_TREND_DROP` (`3`) | `[BaselineEngine.mc:316-318]` |
| 11 | `severeToday \|\| confirmedLow` | `ADVICE_AMBER` (`2`, REDUCE) | `REASON_ACUTE_DROP` (`2`) | `[BaselineEngine.mc:319-321]` |
| 12 | `rhrHigh` (`todayRhr > rhrMean60d + 1.5 * effRhrSd`) | `ADVICE_AMBER` (`2`, REDUCE) | `REASON_ELEVATED_RHR` (`5`) | `[BaselineEngine.mc:322-324]` |
| 13 | `todayRecord.ortho && todayRecord.dHr >= 25.0` | `ADVICE_AMBER` (`2`, REDUCE) | `REASON_ORTHO_STRESS` (`8`) | `[BaselineEngine.mc:325-327]` |
| 14 | `saturated` (ver abajo) | `ADVICE_AMBER` (`2`, REDUCE) | `REASON_HIGH_HRV_LOW_HR` (`10`) | `[BaselineEngine.mc:328-330]` |
| 15 | `todayRecord.fatigue >= 4 && todayRecord.sleep > 0 && todayRecord.sleep <= 2 && todayLn < mean60d` | `ADVICE_AMBER` (`2`, REDUCE) | `REASON_HIGH_FATIGUE` (`7`) | `[BaselineEngine.mc:331-333]` |
| 16 | Caso por defecto (`else`) | `ADVICE_GREEN` (`1`, PROCEED) | `REASON_NORMAL` (`1`) | `[BaselineEngine.mc:334-336]` |

Con la métrica normalizada (Sección 4.7), las comparaciones de las reglas 1, 5-7, 10, 11 y 15 (`lowToday`, `severeToday`, `confirmed*`, `baseline7d < swcLow`, `todayLn < mean60d`) se hacen sobre la serie de decisión $d$ en lugar de $\ln\mathrm{rMSSD}$.

**Regla 14: VFC alta con FC en reposo baja (`saturated`)** `[BaselineEngine.mc:12,109-119,268-276,328-330]`. Siempre sobre $\ln\mathrm{rMSSD}$ bruto, sea cual sea la métrica:

$$
\mathrm{saturated} \iff \mathrm{daysCollected} \ge 7 \;\land\; n_7 \ge 3 \;\land\; \mathrm{hasPrev} \;\land\; \mathrm{todayLn} > \mathrm{swcHigh} \;\land\; \mathrm{prevLn} > \mathrm{swcHigh} \;\land\; \mu_7 > \mathrm{swcHigh} \;\land\; \mathrm{RHR}_7 < \mathrm{RHR}_{60} - s_{\mathrm{RHR,eff}} \;\land\; \forall r \in W_7 \cup \lbrace\mathrm{hoy}\rbrace : \mathrm{RHR}_r > 0
$$

Es el patrón de saturación parasimpática que Plews et al. (2012) y Buchheit (2014) vigilan con el cociente LnRMSSD:RR. Puede reflejar buena adaptación, pero también fatiga acumulada o baja disponibilidad energética: al alargarse el RR, el rMSSD sube aunque el tono vagal no mejore. Por eso solo pide revisar (ámbar con texto propio en `SummaryView`, `AdviceHighHrvLowHrDesc` o `AdviceHighHrvLowHrShort` si no cabe) `[Theme.mc:235-248]`, `[SummaryView.mc:139]` y nunca da rojo. Un día sin FC en reposo (restaurado o importado) en la ventana de 7 días la desactiva, porque su `0` bajaría $\mathrm{RHR}_7$ artificialmente. Se exige el patrón sostenido (hoy, el día elegible previo y la media de 7 días) para que un solo día alto no lo dispare. **No es un diagnóstico** (p. ej. de RED-S): es una heurística de diseño no validada clínicamente. Va detrás de todas las reglas negativas para no ocultar ninguna.

Observaciones clave de la tabla:
- Durante la fase `BUILDING` (`daysCollected < 4`), las etiquetas `TAG_SICK` y `TAG_INJURY` siguen imponiendo un suelo mínimo de `ADVICE_AMBER`, pero `TAG_SICK` nunca produce `ADVICE_RED` antes de 4 días (la regla 1 exige `daysCollected >= 4` y reutiliza `lowToday` para `todayLn < swcLow`) `[BaselineEngine.mc:263,281,287-299]`.
- Un único día moderadamente bajo ($\mathrm{severeLow} \le \mathrm{todayLn} < \mathrm{swcLow}$, sin confirmación de un día previo elegible bajo `swcLow`) no dispara `REASON_ACUTE_DROP` y permanece en `ADVICE_GREEN` / `REASON_NORMAL` (salvo que concurra otra regla como `TREND_DROP` o `ELEVATED_RHR`), pero `BaselineStatus.rangePos` sigue asignándose a `-1` `[BaselineEngine.mc:234-235]`, de modo que `SummaryView` continúa informando "Por debajo del rango normal" (*Below normal range*).
- En la regla 15, la comprobación `todayRecord.sleep > 0` impide que un cuestionario omitido (`sleep == 0`, `fatigue == 0`) satisfaga `sleep <= 2` `[BaselineEngine.mc:331]`, `[QuestionnaireDelegate.mc:53,109-115]`. Las variables subjetivas `soreness`, `stress` y `cond` no intervienen en ninguna regla.
- `reasonCode` se calcula en `BaselineStatus`, pero no se persiste en `DailyRecord` ni se muestra en ninguna vista `[HrvModels.mc:163-189]`.

#### Confirmación a dos días

- **Definición y límite de antigüedad.** Sea `lastPrior` el último elemento de `priorValid` (es decir, la medición elegible previa más reciente, excluyendo la fecha de hoy, señales con `rmssd <= 0` o `artPct > 10%`, y días con `TAG_SICK` o `TAG_INJURY`) `[BaselineEngine.mc:23-29,86-92]`. Con la constante `MAX_CONFIRM_GAP_DAYS = 3` `[BaselineEngine.mc:9]`, la lectura previa se considera reciente (`hasPrev = true`, `prevLn = lastPrior.lnRmssd`) únicamente si `priorValid.size() > 0` y se cumple `[BaselineEngine.mc:252-262]`:

$$
\mathrm{todayRecord.ts} \le 0 \quad \lor \quad (\mathrm{todayRecord.ts} - \mathrm{lastPrior.ts}) \le 3 \times 86400\,\mathrm{s}
$$

Sobre esta lectura previa se definen cuatro indicadores booleanos `[BaselineEngine.mc:263-266]`:

$$
\mathrm{lowToday} \equiv (\mathrm{todayLn} < \mathrm{swcLow})
$$

$$
\mathrm{severeToday} \equiv (\mathrm{todayLn} < \mathrm{severeLow})
$$

$$
\mathrm{confirmedSevere} \equiv \mathrm{severeToday} \land \mathrm{hasPrev} \land (\mathrm{prevLn} < \mathrm{severeLow})
$$

$$
\mathrm{confirmedLow} \equiv \mathrm{lowToday} \land \mathrm{hasPrev} \land (\mathrm{prevLn} < \mathrm{swcLow})
$$

Así, `RED` / `REASON_SEVERE_DROP` exige que **hoy y la medición elegible previa** (de como máximo 3 días atrás) estén por debajo de `severeLow` ($\mu_{60} - 1.0\,s_{\mathrm{eff}}$) con `daysCollected >= 7` `[BaselineEngine.mc:301-303]`; `AMBER` / `REASON_ACUTE_DROP` se dispara si **hoy** cae por debajo de `severeLow` (caída fuerte en un solo día) **o** si hoy y la medición elegible previa caen ambas por debajo de `swcLow` ($\mu_{60} - 0.5\,s_{\mathrm{eff}}$) `[BaselineEngine.mc:319-321]`. Si no existe medición elegible dentro de los 3 días previos (`hasPrev = false`), un único día por debajo de `severeLow` solo alcanza `AMBER` y un único día entre `severeLow` y `swcLow` permanece en `GREEN`. Las reglas de tendencia de 7 días (`TREND_DROP`), las reglas ortostáticas, la regla de RHR elevada (`ELEVATED_RHR`), las anulaciones `TAG_SICK`/`TAG_INJURY` y la fase `BUILDING` permanecen sin cambios.

- **Justificación (decisión de diseño del 2026-11-27).** En la calibración sintética estacionaria ($H_0$, atleta sin cambio fisiológico real, $\mathrm{SD}(\ln\mathrm{rMSSD}) = 0.12$, AR(1) $\phi = 0.3$; véase [`docs/VALIDATION.md`](VALIDATION.md) §4), la regla anterior de un único día producía un `35.7%` de días no verdes (`18.2%` rojos) aislando HRV (`58.2%` verde / `22.2%` ámbar / `19.7%` rojo con ruido de RHR), porque un umbral unilateral de `-1.0 SD` en un día se cruza por puro azar con alta frecuencia. Al adoptar la opción B (confirmación a dos días), los días no verdes en simulación descienden a `27.5%` (`9.3%` rojos) aislando HRV (`65.5%` verde / `23.7%` ámbar / `10.9%` rojo con ruido de RHR), conservando una detección en $\le 2$ días del `80.7%` ante una caída real de `-1.0 SD` de 5 días (latencia media `1.73 d`, frente a `91.3%` y `1.39 d` antes). En la práctica comercial consultada el 2026-11-27 (comportamiento descrito por sus autores, sin inspección de código), la guía Pro de HRV4Training y sus notas de novedades (`marcoaltini.substack.com/p/hrv4training-pro-user-guide`, `marcoaltini.substack.com/p/whats-new-in-hrv4training`) describen que el consejo se apoya en la línea base de 7 días frente al rango normal (descrito como media de 60 días $\pm 1\,\mathrm{SD}$ en la guía Pro actual; material más antiguo empleaba otra ventana) sin que una lectura aislada de un día anule el consejo salvo al marcar enfermedad, y *HRV Status* de Garmin (`garmin.com/en-SG/blog/?p=1191`) compara la media de 7 días con el rango típico. TrueHRV difiere deliberadamente: mantiene un aviso `AMBER` ante un único día muy bajo (`< -1.0 SD`) por ser una aplicación de medición matutina orientada a ofrecer retroalimentación más temprana, y descartó para esta versión la alternativa basada únicamente en media de 7 días frente a la banda SWC (opción D / `V2`) debido a su baja sensibilidad simulada en $\le 2$ días (`38.0%`) y su elevada latencia (`2.63 d`).
- **Límites explícitos.** La confirmación a dos días y el límite de `3` días son **heurísticas de diseño no validadas clínicamente**, justificadas únicamente por calibración sobre series sintéticas estacionarias AR(1). Además, tanto la regla de tendencia de 7 días (`baseline7d < swcLow`, con banda de `-0.5 SD`) como la regla de RHR elevada en un solo día (`rhrHigh`) se han dejado sin cambios a propósito y constituyen la principal fuente remanente de falsas alarmas bajo $H_0$ (~`7-15%` y ~`5%` de los días, respectivamente; véase [`docs/VALIDATION.md`](VALIDATION.md) §4 y [`docs/RESEARCH.md`](RESEARCH.md) RQ4-RQ5).

### 4.4 Puntuación 1-10 (`score`)

TrueHRV define dos fórmulas de puntuación escaladas a $[1.0, 10.0]$ (ambas heurísticas de presentación):

1. **Fórmula absoluta (respaldo / *fallback*):** utilizada en `HrvCalculator.computeResult` antes de evaluar la línea base `[HrvCalculator.mc:209-215]`, en `BaselineEngine.evaluate` mientras `daysCollected < 4` `[BaselineEngine.mc:241-245]` y al restaurar desde Intervals.icu si falta el campo `readiness` `[IntervalsSync.mc:497-503]`:

**Ec. (15a)**

$$
S_{\mathrm{abs}} = \mathrm{clamp}((\ln\mathrm{rMSSD} - 1.5) \cdot 2.0,\; 1.0,\; 10.0)
$$

si $\mathrm{rMSSD} > 0.1$; en otro caso $S_{\mathrm{abs}} = 1.0$.

En esta escala fija, $\mathrm{rMSSD} \approx 7.4\,\mathrm{ms} \mapsto 1.0$, $60\,\mathrm{ms} \mapsto 5.2$ y $665\,\mathrm{ms} \mapsto 10.0$, sin reflejar la individualidad fisiológica del atleta.

2. **Puntuación relativa al atleta (calibrada, `daysCollected >= 4`).** Mapea la puntuación tipificada ($z$-score) del $\ln\mathrm{rMSSD}$ de hoy frente a la referencia personal de 60 días `[BaselineEngine.mc:231-233]`:

**Ec. (15b)**

$$
z = \frac{\mathrm{todayLn} - \mu_{60}}{s_{\mathrm{eff}}}
$$

$$
S_{\mathrm{rel}} = \mathrm{clamp}(5.0 + 2.5\,z,\; 1.0,\; 10.0)
$$

De este modo, $z = 0 \mapsto 5.0$, los límites SWC ($z = \pm 0.5$) corresponden a $3.75$ y $6.25$, $z = \pm 1.0 \mapsto 2.5$ y $7.5$, y la saturación ocurre en $z = -1.6$ ($1.0$) y $z = +2.0$ ($10.0$).

**Propagación y consecuencias en almacenamiento, FIT e Intervals.icu.** La evaluación de `BaselineEngine.evaluate` se ejecuta en dos momentos del flujo:
1. **Evaluación provisional al concluir la medición (`MeasureView.finishMeasurement`).** Inmediatamente tras superar la puerta de señal pobre y **antes** de abrir el cuestionario, se construye un `DailyRecord` provisional con `HrvModels.DailyRecord.fromResult(result, Time.now())` (`tags = 0` y campos subjetivos a `0`), se evalúa `BaselineEngine.evaluate(provisional, HistoryStore.loadAll())`, se asigna `result.score = status.score` y se guarda inmediatamente la actividad FIT con `_fitRecorder.finishAndSave(result, status.adviceCode)` `[MeasureView.mc:265-268]`. Por tanto, el campo FIT `readiness` almacena el consejo **provisional** (sin etiquetas ni cuestionario), y el campo FIT `hrv_score` almacena la puntuación provisional.
2. **Evaluación final tras el cuestionario (`QuestionnaireDelegate.finalizeAndOpenSummary`).** Una vez completado u omitido el cuestionario, `QuestionnaireDelegate` construye `rec` con las puntuaciones subjetivas y `tags`, carga el historial **una sola vez** (`var history = HistoryStore.loadAll()`), vuelve a ejecutar `BaselineEngine.evaluate(rec, history)`, sobrescribe `rec.score = status.score`, `_result.score = status.score` y `rec.advice = status.adviceCode`, y persiste el registro mediante `HistoryStore.saveRecordInto(history, rec)`, que reutiliza ese mismo arreglo en lugar de cargar una segunda copia (Sección 6.1), sin volver a tocar `FitRecorder` `[QuestionnaireDelegate.mc:105-131]`. En consecuencia, `SummaryView`, `HomeView`, `GlanceView`, `HistoryStore` y el campo `readiness = clamp(round(score * 10), 10, 100)` enviado a Intervals.icu `[IntervalsSync.mc:123-128,134]` reflejan siempre la evaluación **final**. Para `score`, ambos coinciden con el campo FIT `hrv_score` salvo en el caso borde del día 4 (`priorValid.size() == 3`) si el usuario marca `TAG_SICK` o `TAG_INJURY` en el cuestionario (lo que excluye `rec` de `allValid`, bajando `daysCollected` de 4 a 3 y revirtiendo `rec.score` a la Ec. (15a)). Los registros guardados antes de introducir la puntuación relativa (o durante la fase `BUILDING`) **conservan su valor absoluto original** en almacenamiento (no existe migración retroactiva), generando una discontinuidad de escala en series históricas de `score`/`readiness` (no en `rmssd` ni `lnRmssd`).

### 4.5 Indicadores informativos (no alteran el consejo)

Los siguientes cuatro indicadores se calculan únicamente para enriquecer la interpretación en `SummaryView` y **no** modifican `adviceCode`, `reasonCode` ni los umbrales de `BaselineEngine`:

1. **Posición respecto al rango normal (`rangePos`).** Cuando `daysCollected >= 4`, vale `-1` si $\mathrm{todayLn} < \mathrm{swcLow}$, `+1` si $\mathrm{todayLn} > \mathrm{swcHigh}$ y `0` si está dentro; mientras `daysCollected < 4`, se fija en `0` `[BaselineEngine.mc:231-246]`. Se muestra bajo el título de consejo en la página 1 de `SummaryView` solo cuando `daysCollected >= 4` `[SummaryView.mc:102,115-118]`.
2. **Coeficiente de variación de 7 días de $\ln\mathrm{rMSSD}$ (`cv7`, `cv7Valid`).** Requiere `count7 >= MIN_CV_SAMPLES` (`4`) y `baseline7d > 0.0f` `[BaselineEngine.mc:7,132-149]`. Usa los mismos $n_7$ registros elegibles de la ventana $W_7$ centrados en la media de 7 días $\mu_7 = \mathrm{baseline7d}$, con desviación estándar muestral ($n_7 - 1$):

**Ec. (16)**

$$
s_7 = \sqrt{\frac{1}{n_7 - 1} \sum_{i \in W_7} (\ln\mathrm{rMSSD}_i - \mu_7)^2}
$$

$$
\mathrm{CV}_7 = \frac{s_7}{\mu_7} \times 100\%
$$

Se muestra en la página *Context* de `SummaryView` (o `n/a (<4)` si `!cv7Valid`) `[SummaryView.mc:211-214]`. El seguimiento del CV semanal de $\ln\mathrm{rMSSD}$ como índice de estabilidad autonómica es práctica reconocida en monitorización deportiva (ver `[Plews 2013]`, `[Nakamura 2015]` *(por verificar)*).

3. **Relación $\mathrm{rMSSD}/\overline{RR}$ (%).** Calculada directamente en la página *Context* de `SummaryView` (y en las filas compactas del layout `:solar`) cuando `meanRr > 0.0f` `[SummaryView.mc:218-221,314-315]`:

**Ec. (17)**

$$
\mathrm{rMSSD}/\overline{RR} = \frac{\mathrm{rMSSD}}{\overline{RR}} \times 100\% = \frac{\mathrm{rMSSD} \times \mathrm{RHR}}{600}
$$

La segunda igualdad se cumple de forma exacta en lecturas directas porque $\mathrm{RHR} = 60000 / \overline{RR}$ `[HrvCalculator.mc:191]` (coincide con la métrica `HRV:HR` de Intervals.icu). En el test ortostático se calcula únicamente sobre la fase supina, nunca sobre la fase de pie `[HrvCalculator.mc:223-233]`. No se persiste como campo independiente en `DailyRecord` (aunque `rmssd` y `rhr` sí se almacenan; en registros restaurados desde Intervals.icu ambos llegan como enteros y `rhr` puede ser `0` si falta). Su motivación es aplicar una normalización lineal ($k = 1$) parcial frente a la dependencia matemática entre HRV y FC (Sacha, 2014, *Ann Noninvasive Electrocardiol*, 19(3):207-216, doi:10.1111/anec.12148); es una razón distinta del cociente logarítmico $\ln(\mathrm{rMSSD}):\overline{RR}$ empleado por Plews et al. (2013, *Sports Med*, 43:773-781) para monitorizar saturación parasimpática.

4. **Referencia personal ortostática (`orthoDhrMean60d`, `orthoCount60d`).** Durante el recorrido de `refWindow`, `BaselineEngine` promedia `dHr` sobre los registros elegibles con `ortho == true`; si `orthoCount60d >= MIN_ORTHO_REF_SAMPLES` (`5`), rellena `orthoDhrMean60d` `[BaselineEngine.mc:10,166-181]`. En la página ortostática de `SummaryView`, si se cumple el umbral, se muestra `round(orthoDeltaHr - orthoDhrMean60d)` como `+X vs your avg` `[SummaryView.mc:244,274-281]`. No sustituye los umbrales fijos de `25`/`28 bpm`.

### 4.6 Test ortostático

Cuando `protocolType == PROTOCOL_ORTHO` (`1`), `MeasureView` ejecuta una máquina de estados en tres fases activas tras la estabilización opcional `[HrvModels.mc:7]`, `[MeasureView.mc:9-16,204-238]`:

1. **Fase supina (`STATE_RECORDING`).** Duración configurable `orthoPhaseSec` de `90` o `120` s (defecto `120` s) `[properties.xml:5]`, `[settings.xml:17-22]`. Alimenta `_supineCalc` y escribe latidos aceptados al FIT `[MeasureView.mc:146-149]`. Al finalizar, registra una vuelta en el FIT (`_fitRecorder.markLap()`), inicializa `_peakStandHr = _liveHr`, emite vibración doble y pasa a `STATE_STAND_UP` `[MeasureView.mc:211-218]`.
2. **Transición a bipedestación (`STATE_STAND_UP`).** Duración fija `STAND_TRANSITION_SEC = 15` s `[MeasureView.mc:16,224-231]`. Los latidos no se envían a ningún `HrvCalculator` ni a `FitRecorder`, pero cada latido recibido actualiza `_peakStandHr = max(_peakStandHr, hrBpm)` `[MeasureView.mc:150-153]`. Al terminar los 15 s, se reinicia `_standCalc.reset()` y comienza `STATE_STANDING` `[MeasureView.mc:226-230]`.
3. **Fase de pie (`STATE_STANDING`).** Duración igual a `orthoPhaseSec` (`90` o `120` s) `[MeasureView.mc:232-237]`. Durante los primeros 30 s (`_phaseElapsed <= 30`) continúa actualizando `_peakStandHr` con `hrBpm` del sensor `[MeasureView.mc:154-157]`; todos los latidos pasan por `_standCalc.addBeat(rrMs)` (y los aceptados al FIT) `[MeasureView.mc:158-160]`.

Al terminar, `HrvCalculator.attachOrthostatic(supineRes, standRes, _peakStandHr)` combina ambos resultados `[MeasureView.mc:251-255]`, `[HrvCalculator.mc:223-251]`:

**Ec. (18)** ($\Delta\mathrm{HR}$ en bpm)

$$
\Delta\mathrm{HR} = \mathrm{standRes.rhr} - \mathrm{supineRes.rhr}
$$

$$
\mathrm{orthoRmssdRatio} = \frac{\mathrm{standRes.rmssd}}{\mathrm{supineRes.rmssd}}
$$

si $\mathrm{supineRes.rmssd} > 0.1$; en otro caso $\mathrm{orthoRmssdRatio} = 0.0$.

$$
\mathrm{peakStandHr} = \max(\mathrm{\_peakStandHr},\; \mathrm{standRes.maxHr})
$$

Además, se suman `totalBeats`, `validBeats`, `artifactCount` y `durationSec`, se recalcula `artifactPct = 100 * artifactCount / totalBeats` y se conserva `quality = max(supineRes.quality, standRes.quality)` `[HrvCalculator.mc:240-249]`. Obsérvese que `standLnRmssd` y `orthoRmssdRatio` se calculan en `HrvMeasurementResult` (`orthoRmssdRatio` se muestra en `SummaryView.mc:286-287`), pero no se almacenan en `DailyRecord` (que guarda `ortho`, `sRmssd`, `sHr`, `pHr` y `dHr`) `[HrvModels.mc:184-189]`.

---

### 4.7 Métrica de preparación: $\ln\mathrm{rMSSD}$ o normalizada

El ajuste `readinessMetric` (`0` por defecto, `1` normalizada) elige la serie de decisión $d$ `[AppConfig.mc:101-104]`, `[properties.xml:12]`, `[settings.xml:47-52]`, `[SettingsMenu.mc:44-49,166-171]`:

$$
d(r) = \begin{cases} \ln\mathrm{rMSSD}_r & \text{métrica } 0 \\ \ln\left(\mathrm{rMSSD}_r / \overline{RR}_r\right) = \ln\mathrm{rMSSD}_r + \ln(\mathrm{RHR}_r / 60000) & \text{métrica } 1 \end{cases}
$$

con $\overline{RR}_r = 60000/\mathrm{RHR}_r$ ms (el `rhr` guardado, sin cambiar el formato de `DailyRecord`) `[BaselineEngine.mc:32-37]`. Al quedar en unidades logarítmicas, el suelo `0.08`, la puntuación `5 + 2.5 z` y los multiplicadores SWC conservan su significado. Sobre $d$ se calculan $\mu_7$, $\mu_{60}$, $s_{60}$, `swcLow`, `swcHigh`, `severeLow`, la puntuación, `rangePos` y las reglas de caída `[BaselineEngine.mc:40-66,211-266]`. Los campos guardados de `BaselineStatus` (`baseline7d`, `mean60d`, `swc*`, `todayLn`) **siguen siendo** $\ln\mathrm{rMSSD}$, que es lo que dibujan las pantallas y los gráficos web. Si el registro de hoy no tiene RHR, se evalúa con la métrica `0` `[BaselineEngine.mc:78-80]`.

Normalizar quita la dependencia matemática del rMSSD respecto a la FC (Sacha 2013): un rMSSD que sube solo porque la FC baja deja de puntuar como "por encima del rango". El precio es que también se descuenta la señal vagal real cuando la FC baja por buena recuperación, y una FC que sube con rMSSD estable hace subir $d$; la regla `rhrHigh` sigue cubriendo ese caso.

Al cambiar el ajuste (en el menú o desde Garmin Connect, `onSettingsChanged`) y al abrir la app, `HistoryStore.refreshForMetric` vuelve a puntuar todo el historial (consejo y puntuación) si la métrica difiere de la guardada en `AppConfig.SCORED_METRIC_STORE` `[HistoryStore.mc:295-320]`, `[AppConfig.mc:21]`, `[TrueHrvApp.mc:37,47]`. Los días ya enviados a Intervals.icu conservan el `readiness` con el que se subieron. El watch envía `readiness_metric` en `config` a TrueHRV Cloud `[Cloud.mc:411]`, que vuelve a evaluar todo el historial con la métrica de la lectura más reciente, salvo que el usuario haya elegido otra en Lab (Mis datos, `PUT /v1/me/readiness-metric`); esa elección solo cambia el cloud y Lab, nunca el ajuste del reloj.

## 5. Aprendizaje a partir de datos propios

El módulo `InsightsEngine` (`source/hrv/InsightsEngine.mc`) implementa funciones puras sin estado ni almacenamiento adicional para resumir asociaciones con etiquetas y constancia de medición.

### 5.1 Efecto típico de etiquetas (`computeTagInsights`)

TrueHRV permite marcar 9 etiquetas binarias codificadas en una máscara de bits (`DailyRecord.tags`) `[HrvModels.mc:30-39]`: `TAG_ALCOHOL` (`1`), `TAG_TRAVEL` (`2`), `TAG_SICK` (`4`), `TAG_HARD_TRAIN` (`8`), `TAG_LATE_MEAL` (`16`), `TAG_CAFFEINE` (`32`), `TAG_INJURY` (`64`), `TAG_CYCLE` (`128`) y `TAG_LOW_INTAKE` (`256`, "Low Intake / Dieting").

`computeTagInsights(history)` evalúa únicamente las **7 etiquetas de estilo de vida** (`Alcohol`, `Travel`, `Hard Session`, `Late Meal`, `Late Caffeine`, `Cycle`, `Low Intake`) `[InsightsEngine.mc:52-60]`. Las etiquetas `TAG_SICK` y `TAG_INJURY` quedan excluidas tanto de la lista de candidatas como a nivel de registro mediante `BaselineEngine.isBaselineEligible(r)`, que también descarta señales con `rmssd <= 0` o `artPct > 10%` `[InsightsEngine.mc:72-75]`.

Para cada etiqueta candidata $t$:

1. Si `history.size() < MIN_TAGGED + MIN_UNTAGGED` (`13`), retorna inmediatamente una lista vacía `[InsightsEngine.mc:5-6,48-50]`. En los relojes de la clase de 128 KB el historial no puede llegar a 13 registros (`maxRecords() = 7`), por lo que `TrendsDelegate.openInsights()` ni siquiera abre `InsightsView` `[TrendsDelegate.mc:35-42]`.
2. Recorre `history` con acumuladores escalares (sin crear sub-arreglos), dividiendo los registros elegibles en etiquetados $T_t = \lbrace r : (r.\mathrm{tags} \;\mathrm{AND}\; \mathrm{mask}_t) \neq 0\rbrace$ (tamaño $n_1$) y no etiquetados $U_t = \lbrace r : (r.\mathrm{tags} \;\mathrm{AND}\; \mathrm{mask}_t) = 0\rbrace$ (tamaño $n_0$) `[InsightsEngine.mc:65-83]`.
3. **Umbrales de inclusión.** Exige simultáneamente $n_1 \ge \mathrm{MIN\_TAGGED}$ (`3`) y $n_0 \ge \mathrm{MIN\_UNTAGGED}$ (`10`) `[InsightsEngine.mc:5-6,85]`.
4. **Estimador del cambio porcentual típico en rMSSD** `[InsightsEngine.mc:86-90]`:

**Ec. (19)**

$$
\Delta_{\ln,t} = \frac{1}{n_1} \sum_{i \in T_t} \ln\mathrm{rMSSD}_i - \frac{1}{n_0} \sum_{j \in U_t} \ln\mathrm{rMSSD}_j
$$

$$
\widehat{E}_t = (\exp(\Delta_{\ln,t}) - 1) \times 100\%
$$

Dado que $\exp(\overline{\ln x})$ es la media geométrica $\mathrm{GM}(x)$, $\widehat{E}_t$ equivale al cambio porcentual relativo de la media geométrica de rMSSD entre días etiquetados y no etiquetados. Al carecer `Toybox.Math` de `Math.exp`, se evalúa mediante `Math.pow(2.718281828459045d, deltaLn.toDouble()).toFloat()` `[InsightsEngine.mc:89]`.

5. **Indicador de muestra baja y ordenación.** Marca `lowSample = (n1 < LOW_SAMPLE_THRESHOLD)` con `LOW_SAMPLE_THRESHOLD = 6` (mostrado con `*` en `InsightsView`) `[InsightsEngine.mc:7,39-41,91]`, `[InsightsView.mc:99]`. Finalmente ordena los resultados en orden descendente de $\lvert \widehat{E}_t \rvert$ mediante ordenación burbuja `[InsightsEngine.mc:96-105]`. En la UI, `Theme.effectColor` colorea en verde si $\widehat{E}_t \ge +3.0\%$, en ámbar si $\widehat{E}_t \le -3.0\%$ y en blanco en el intervalo intermedio `[Theme.mc:285-289]`.

#### Limitaciones estadísticas (explícitas)

El estimador de la Ec. (19) es **puramente descriptivo y exploratorio** (asociación marginal en datos propios, nunca causalidad):

- **Sin ajuste de covariables ni control de confusión (*confounding*):** la comparación es univariante y uno-contra-el-resto; $U_t$ contiene días con otras etiquetas activas, y etiquetas que co-ocurren con frecuencia (p. ej. `Alcohol` + `Late Meal` + sueño pobre) mezclan sus efectos.
- **Sin intervalos de confianza ni pruebas de significación.** No se estima el error estándar ni la incertidumbre de $\widehat{E}_t$.
- **Sin corrección por comparaciones múltiples.** Se evalúan hasta 7 etiquetas y se ordenan por $\lvert \widehat{E}_t \rvert$, lo que amplifica el sesgo de selección por ruido en las primeras filas.
- **Autocorrelación y no estacionariedad.** Las mediciones diarias de HRV son una serie temporal autocorrelacionada sujeta a ciclos de carga de entrenamiento y estacionalidad (hasta 75 días de historial, y solo 7 en los relojes de la clase de 128 KB, donde esta función no está disponible); la diferencia de medias trata implícitamente las observaciones como independientes.
- **Tamaños muestrales pequeños.** El umbral mínimo de inclusión ($n_1 \ge 3$, con marca `*` por debajo de 6) produce estimaciones muy sensibles a un único valor extremo.

### 5.2 Indicador de constancia 14/7 días (`computeConsistency`)

Para evaluar la adherencia sin añadir claves de almacenamiento ni estructuras dinámicas, `computeConsistency(history, todayDateKey)` emplea una máscara de bits entera de 14 bits sobre las fechas civiles `"YYYY-MM-DD"` `[InsightsEngine.mc:9-11,112-143]`:

1. Convierte `todayDateKey` a número entero de día $D_{\mathrm{hoy}}$ con `parseDateToDayNumber`. Si falla ($< 0$), devuelve `(0, 0, true)` `[InsightsEngine.mc:113-116]`.
2. Inicializa `seenMask = 0`. Para cada registro en `history` (incluidos días de enfermedad o lesión, sin filtrar por `isBaselineEligible`), calcula $D_r = \mathrm{parseDateToDayNumber}(r.\mathrm{date})$ y $\Delta = D_{\mathrm{hoy}} - D_r$. Si $0 \le \Delta < 14$ (`CONSISTENCY_WINDOW_DAYS`), activa el bit correspondiente: `seenMask = seenMask | (1 << diff)` `[InsightsEngine.mc:118-129]`.
3. Cuenta los bits activos en $b \in [0, 13]$ (`days14`) y en $b \in [0, 6]$ (`days7`, con `CONSISTENCY_RECENT_DAYS = 7`), fijando `isLowConsistency = (days7 < 5)` (`CONSISTENCY_AMBER_MIN = 5`) `[InsightsEngine.mc:131-142]`. `HomeView` muestra `days14/14` en color ámbar cuando `isLowConsistency` es verdadero. En los relojes cuyo `maxRecords()` es menor que `CONSISTENCY_WINDOW_DAYS` (los de 7 registros, donde el historial no puede contener 14 días), muestra en su lugar `days7/7` (`CONSISTENCY_RECENT_DAYS`), con el mismo criterio de color `[HomeView.mc:77-87]`.

#### Conversión de fecha civil a número de día (`parseDateToDayNumber`)

La función valida estrictamente el formato ASCII de longitud 10 (`YYYY-MM-DD`, guiones `45` en posiciones 4 y 7, dígitos `48..57`), comprueba $\mathrm{year} \ge 1970$, $1 \le \mathrm{month} \le 12$ y $1 \le \mathrm{day} \le \mathrm{maxDay}(\mathrm{year}, \mathrm{month})$ aplicando la regla gregoriana completa de año bisiesto `(year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)` `[InsightsEngine.mc:147-184]`. A continuación aplica el algoritmo entero de conversión civil de Hinnant (trasladando el origen del año al 1 de marzo para situar el 29 de febrero al final del año) `[InsightsEngine.mc:186-192]`:

**Ec. (20a)**

$$
y = \mathrm{year} - 1
$$

si $\mathrm{month} \le 2$; en otro caso ($\mathrm{month} > 2$) $y = \mathrm{year}$.

$$
\mathrm{era} = \lfloor y / 400 \rfloor
$$

$$
\mathrm{yoe} = y - 400\,\mathrm{era}
$$

**Ec. (20b)**

$$
m' = \mathrm{month} + 9
$$

si $\mathrm{month} \le 2$; en otro caso ($\mathrm{month} > 2$) $m' = \mathrm{month} - 3$.

$$
\mathrm{doy} = \lfloor (153\,m' + 2) / 5 \rfloor + \mathrm{day} - 1
$$

**Ec. (20c)**

$$
\mathrm{doe} = 365\,\mathrm{yoe} + \lfloor \mathrm{yoe} / 4 \rfloor - \lfloor \mathrm{yoe} / 100 \rfloor + \mathrm{doy}
$$

$$
D = 146097\,\mathrm{era} + \mathrm{doe}
$$

Como $y \ge 1969 \ge 0$, la división entera de Monkey C coincide con la parte entera inferior $\lfloor\cdot\rfloor$. Al trabajar exclusivamente con diferencias $D_{\mathrm{hoy}} - D_r$ sobre fechas civiles, el cálculo es inmune a cambios de horario de verano (DST) o husos horarios y no requiere restar el desplazamiento de época Unix.

---

## 6. Persistencia e integraciones

### 6.1 Almacenamiento local (`HistoryStore.mc` y `HrvModels.mc`)

`HistoryStore` persiste el historial en `Toybox.Application.Storage` bajo dos claves `[HistoryStore.mc:8-9]`:

- **`"hrv_history_v1"` (`STORAGE_KEY`).** Arreglo ordenado ascendentemente por marca temporal `ts` (ordenación burbuja `sortByTimestamp`) `[HistoryStore.mc:414-425]` y truncado a los `maxRecords()` registros más recientes cada vez que se escribe (`saveAll`) `[HistoryStore.mc:212-221]`. El tope ya no es una constante única: `maxRecords()` devuelve `MAX_RECORDS = 75` cuando `System.getSystemStats().totalMemory >= LOW_MEMORY_BYTES` (`262144` B) y `LOW_MEMORY_MAX_RECORDS = 7` en caso contrario `[HistoryStore.mc:11,15-16,19-24]`. En el simulador solo la clase de relojes de unos 128 KB de memoria de aplicación (fr245, fenix6, fenix6s y enduro, con `totalMemory = 126784` B) queda por debajo del umbral; el valor `7` se eligió midiendo la memoria libre (Sección 7.1). La fusión de la restauración recorta con el mismo `maxRecords()` `[HistoryStore.mc:145-154]`. La clave y el formato no cambian, por lo que no hay migración.
- **Un solo historial en memoria por acción (`saveRecordInto`, `recentOf`).** `saveRecordInto(history, rec)` sustituye a la antigua `saveRecord(rec)`: recibe el arreglo que el llamador ya cargó, reemplaza in-place la entrada con el mismo `date` (máximo un registro por día natural) o añade `rec`, reordena y llama a `saveAll` `[HistoryStore.mc:241-261]`. Así `QuestionnaireDelegate.finalizeAndOpenSummary` carga el historial una única vez para evaluar y guardar `[QuestionnaireDelegate.mc:118-125]`, en lugar de mantener dos copias a la vez. De igual modo, `recentOf(all, days)` sustituye a `getRecent(days)`: devuelve los últimos `days` registros de un historial ya cargado (o el propio arreglo si no es más largo) `[HistoryStore.mc:341-356]`, y `TrendsView` carga el historial una sola vez `[TrendsView.mc:23-25]`. `HistoryView` también carga una sola vez, con la guarda `_loaded`, y suelta el arreglo anterior antes de cargar el nuevo `[HistoryView.mc:9,29-44]`.
- **Recorte al arrancar (`trimStoredToCap`, `prepareAtStart`).** Los datos guardados por versiones anteriores pueden superar el nuevo tope. En relojes con `maxRecords() < MAX_RECORDS`, `trimStoredToCap()` corta el arreglo crudo de `Storage` a los últimos `maxRecords()` elementos con `slice`, sin construir ningún `DailyRecord`; conserva la clave y el formato, captura cualquier excepción y no hace nada si el arreglo ya cabe `[HistoryStore.mc:34-52]`. `prepareAtStart()` lo ejecuta antes de `ensureGlanceSeeded()` `[HistoryStore.mc:26-32]` y `TrueHrvApp.getInitialView()` lo invoca antes de crear `HomeView` `[TrueHrvApp.mc:34-38]`. No se llama desde `onStart()` porque `onStart()` también se ejecuta en el proceso del *glance*, donde `HistoryStore` no existe `[HistoryStore.mc:26-28]`, `[TrueHrvApp.mc:23-24]`.
- **Borrado (`deleteRecordFrom`, `clearAll`).** La única vía de borrado es la pantalla de historial: START (o un toque sobre la fila seleccionada) elimina una lectura y MENU elimina todas, siempre tras una confirmación del sistema cuyo texto indica que se borra "del reloj" `[HistoryDelegate.mc:28-52,59-70]`, `[Theme.mc:444-452]`. `deleteRecordFrom(all, date)` trabaja sobre el historial que `HistoryView` ya tiene cargado (no llama a `loadAll()`), elimina el día, recalcula `advice` y `score` del nuevo último registro con `BaselineEngine.computeLatestStatus` (los anteriores conservan lo registrado en su día) y reescribe con `saveAll`, que renueva también la clave del *glance*; si no queda ningún registro llama a `clearAll()` `[HistoryStore.mc:263-293]`, `[BaselineEngine.mc:342-348]`. `clearAll()` elimina `STORAGE_KEY` y `GLANCE_KEY` `[HistoryStore.mc:322-331]` y es lo que ejecuta MENU a través de `HistoryView.deleteAll()` `[HistoryView.mc:53-58]`. `ConfirmActionDelegate` libera su *callback* tras la respuesta e ignora un "Sí" recibido antes de `MIN_DECISION_MS = 700` ms desde que se creó el diálogo, porque START abre el diálogo y a la vez lo confirma: una segunda pulsación de START unos 0.3-0.5 s después borraba sin que el usuario decidiera `[HistoryDelegate.mc:85-107]`. El efecto sobre Intervals.icu y Garmin Connect se describe en la Sección 6.3.
- **Serialización posicional compacta (`DailyRecord.toCompact()`).** Cada registro se serializa como un `Array` posicional de **24 elementos** en lugar de un `Dictionary` de pares clave-valor `[HrvModels.mc:215-221]`:
  `[0:date, 1:ts, 2:rmssd, 3:lnRmssd, 4:score, 5:rhr, 6:sdnn, 7:pnn50, 8:artPct, 9:dur, 10:src, 11:sleep, 12:fatigue, 13:soreness, 14:stress, 15:cond, 16:tags, 17:advice, 18:synced, 19:ortho, 20:sRmssd, 21:sHr, 22:pHr, 23:dHr]`.
  La lectura (`loadAll`) mantiene retrocompatibilidad con arreglos de 19 elementos (anteriores a ortostático) en `fromCompact` y con diccionarios antiguos en `fromDict` `[HrvModels.mc:223-284]`, `[HistoryStore.mc:176-183]`.
- **`"hrv_glance_v1"` (`GLANCE_KEY`).** Diccionario ligero de 3 campos (`{"rmssd", "score", "advice"}`) reescrito automáticamente en cada `saveAll()` con el último registro `[HistoryStore.mc:190-200,222-224]`, sembrado al abrir la app mediante `ensureGlanceSeeded()` (dentro de `prepareAtStart()`) `[HistoryStore.mc:202-210]`, `[TrueHrvApp.mc:36]` y eliminado junto con el historial por `clearAll()`.

### 6.2 Campos de desarrollador FIT (`FitRecorder.mc`)

Si `saveFitActivity` está activo (`true` por defecto) y el dispositivo soporta `ActivityRecording`, `FitRecorder.start()` crea una sesión `SPORT_GENERIC` / `SUB_SPORT_GENERIC` titulada `"Morning HRV"` o `"Ortho HRV"` `[FitRecorder.mc:29-41]`, `[properties.xml:10]`.

**Ciclo de vida y guardado inmediato al finalizar la medición.** Al concluir la fase activa en `MeasureView.finishMeasurement()`, se detiene el hardware, se libera el gestor de sensores (`SensorManager.dispose()`, Sección 1.4), se invoca `_fitRecorder.stopRecording()` y se calcula el resultado `[MeasureView.mc:244-255]`. Si la señal es `QUALITY_POOR` (o si el usuario cancela), la sesión se descarta con `_fitRecorder.discard()` `[MeasureView.mc:94,107-109,257-260]`, `[FitRecorder.mc:176-189]`. Si la señal supera la puerta de calidad, `MeasureView.finishMeasurement()` evalúa inmediatamente un `DailyRecord` provisional (`HrvModels.DailyRecord.fromResult(result, Time.now())`, con `tags = 0` y sin cuestionario), actualiza `result.score = status.score` y llama a `_fitRecorder.finishAndSave(result, status.adviceCode)` **antes** de abrir el cuestionario, pasando a `QuestionnaireDelegate` únicamente el booleano `fitSaved` `[MeasureView.mc:265-272]`, `[FitRecorder.mc:141-174]`. `QuestionnaireDelegate` ya no tiene referencia ni interactúa con `FitRecorder` `[QuestionnaireDelegate.mc:5-23,105-131]`. En consecuencia, el campo FIT `readiness` contiene el consejo **provisional** (sin etiquetas ni respuestas subjetivas), mientras que `HistoryStore`, `SummaryView`, `HomeView`, `GlanceView` e Intervals.icu emplean la evaluación **final** realizada tras el cuestionario.

*Comportamiento observado en grabaciones reales (motivo del guardado inmediato):* en un Garmin fēnix 7 Pro real (firmware 26.09), llamar únicamente a `Session.stop()` al terminar la medición y diferir `Session.save()` hasta después del cuestionario **no detuvo el temporizador de la actividad**: los archivos FIT resultantes registraron un único evento `start` y un único evento `stop_all`, con duraciones de sesión de **100-244 s** para mediciones reales de **58-118 s** (absorbiendo el tiempo del cuestionario). Aunque la causa raíz en el firmware del dispositivo no ha sido establecida, se adoptó invocar `finishAndSave()` inmediatamente al finalizar la medición para que la duración y los registros FIT excluyan el tiempo del cuestionario.

| ID | Nombre campo FIT | Tipo FIT | Unidad | `mesgType` | Precisión XML | Origen y redondeo en código | Traza |
|---:|---|---|---|---|---:|---|---|
| 0 | `rmssd` | `FLOAT` | `ms` | `SESSION` | 1 | `res.rmssd` | `[FitRecorder.mc:44-47,147]`, `[fitcontributions.xml:3]` |
| 1 | `ln_rmssd` | `FLOAT` | `ln` | `SESSION` | 2 | `res.lnRmssd` | `[FitRecorder.mc:48-51,148]`, `[fitcontributions.xml:4]` |
| 2 | `hrv_score` | `FLOAT` | `pts` | `SESSION` | 1 | `res.score` (provisional calibrado si `daysCollected >= 4` sin etiquetas) | `[FitRecorder.mc:52-55,149]`, `[MeasureView.mc:265-268]`, `[fitcontributions.xml:5]` |
| 3 | `resting_hr` | `UINT16` | `bpm` | `SESSION` | 0 | `Math.round(res.rhr).toNumber()` | `[FitRecorder.mc:56-59,150]`, `[fitcontributions.xml:6]` |
| 4 | `sdnn` | `FLOAT` | `ms` | `SESSION` | 1 | `res.sdnn` | `[FitRecorder.mc:60-63,151]`, `[fitcontributions.xml:7]` |
| 5 | `pnn50` | `FLOAT` | `%` | `SESSION` | 1 | `res.pnn50` | `[FitRecorder.mc:64-67,152]`, `[fitcontributions.xml:8]` |
| 6 | `artifacts` | `FLOAT` | `%` | `SESSION` | 1 | `res.artifactPct` | `[FitRecorder.mc:68-71,153]`, `[fitcontributions.xml:9]` |
| 7 | `readiness` | `UINT8` | `lvl` | `SESSION` | 0 | `adviceCode` provisional (`0..3`, sin etiquetas ni check-in) | `[FitRecorder.mc:72-75,154]`, `[MeasureView.mc:265-268]`, `[fitcontributions.xml:10]` |
| 8 | `rr_interval` | `UINT16` | `ms` | `RECORD` | 0 | `Math.round(rrMs).toNumber()` solo por latido aceptado | `[FitRecorder.mc:76-79,131-139]`, `[fitcontributions.xml:11]` |
| 9 | `stand_rmssd`* | `FLOAT` | `ms` | `SESSION` | 1 | `res.standRmssd` | `[FitRecorder.mc:82-85,157]`, `[fitcontributions.xml:12]` |
| 10 | `stand_hr`* | `UINT16` | `bpm` | `SESSION` | 0 | `Math.round(res.standHr).toNumber()` | `[FitRecorder.mc:86-89,158]`, `[fitcontributions.xml:13]` |
| 11 | `peak_hr`* | `UINT16` | `bpm` | `SESSION` | 0 | `res.peakStandHr` | `[FitRecorder.mc:90-93,159]`, `[fitcontributions.xml:14]` |
| 12 | `delta_hr`* | `SINT16` | `bpm` | `SESSION` | 0 | `Math.round(res.orthoDeltaHr).toNumber()` | `[FitRecorder.mc:94-97,160]`, `[fitcontributions.xml:15]` |
| 13 | `optical_rmssd`** | `FLOAT` | `ms` | `SESSION` | 1 | `res.opticalRmssd` (solo si `opticalRmssd != null`) | `[FitRecorder.mc]`, `[fitcontributions.xml:16]` |
| 14 | `optical_rhr`** | `UINT16` | `bpm` | `SESSION` | 0 | `Math.round(res.opticalRhr).toNumber()` (solo si `opticalRhr != null`) | `[FitRecorder.mc]`, `[fitcontributions.xml:17]` |
| 15 | `optical_setup`** | `UINT8` | - | `SESSION` | 0 | `res.opticalSetup` (máscara de configuración) | `[FitRecorder.mc]`, `[fitcontributions.xml:18]` |
| 16 | `optical_issues`** | `UINT8` | - | `SESSION` | 0 | `res.opticalIssues` (máscara de incidencias y duplicados) | `[FitRecorder.mc]`, `[fitcontributions.xml:19]` |

*\*Campos 9-12 creados y escritos solo cuando `isOrthostatic == true`. \*\*Campos 13-16 creados solo cuando `recordOpticalCompare == true`; los campos 13 y 14 se escriben únicamente cuando `opticalIssues == 0`.*

**Observaciones en grabaciones reales sobre `rr_interval` y el tipo de deporte FIT.**
- **Semántica y resolución de `rr_interval` (observado en grabaciones reales).** `rr_interval` es un campo de desarrollador de tipo de mensaje `RECORD` (`MESG_TYPE_RECORD`) actualizado mediante `setData()` únicamente para cada **latido aceptado** (`MeasureView` llama a `_fitRecorder.recordBeat(rrMs)` solo cuando `addBeat(rrMs)` retorna `true` durante `STATE_RECORDING` o `STATE_STANDING`, excluyendo estabilización, transición ortostática, latidos rechazados y huecos) `[MeasureView.mc:147-149,158-160]`, `[FitRecorder.mc:76-79,131-139]`. En grabaciones reales, los mensajes `record` del archivo FIT presentan resolución temporal de **1 s**: a frecuencias cardiacas de reposo por debajo de ~60 bpm resulta aproximadamente un registro por latido aceptado, pero por encima de ~60 bpm pueden perderse latidos al sobrescribirse `setData()` antes del siguiente volcado de 1 s. Por consiguiente, esta serie **no constituye un registro RR bruto fiel** (ni almacena latidos rechazados ni huecos, ni equivale a mensajes nativos FIT `hrv`).
- **Clasificación deportiva en reloj y Garmin Connect (observado en grabaciones reales).** Aunque la sesión se crea con `Activity.SPORT_GENERIC` y `Activity.SUB_SPORT_GENERIC` `[FitRecorder.mc:39-40]`, el reloj almacenó la actividad en el FIT como `sport=training` / `sub_sport=generic`, lo que Garmin Connect muestra como **"Strength Training"**.

### 6.3 Integración y restauración con Intervals.icu (`IntervalsSync.mc`)

La comunicación utiliza HTTP directo desde el reloj vía teléfono conectado (`phoneConnected`) con autenticación HTTP Basic sobre `"API_KEY:" + apiKey` codificada en Base64 mediante `StringUtil.convertEncodedString`, y saneamiento alfanumérico ASCII de `athleteId` (defecto `"0"`) `[IntervalsSync.mc:78-112]`.

#### Subida de registros (*upload*)

Cada envío ejecuta `PUT https://intervals.icu/api/v1/athlete/{athleteId}/wellness/{date}` con cuerpo JSON `[IntervalsSync.mc:119-179]`:

| Campo JSON | Valor enviado | Transformación / Notas | Traza |
|---|---|---|---|
| `hrv` | `Math.round(rec.rmssd).toNumber()` | Entero (ms) | `[IntervalsSync.mc:131]` |
| `hrvSDNN` | `Math.round(rec.sdnn).toNumber()` | Entero (ms) | `[IntervalsSync.mc:132]` |
| `restingHR` | `Math.round(rec.rhr).toNumber()` | Entero (bpm) | `[IntervalsSync.mc:133]` |
| `readiness` | `clamp(Math.round(rec.score * 10), 10, 100)` | Escala entera `10..100` | `[IntervalsSync.mc:123-128,134]` |
| `sleepQuality` | `mapInverseTo4(rec.sleep)` (si `sleep > 0`) | **Inverso con pérdida.** $5\to 1,\; 4\to 2,\; 3\to 3,\; \lbrace 1,2\rbrace \to 4$ | `[IntervalsSync.mc:137-139,565-570]` |
| `fatigue` | `mapDirectTo4(rec.fatigue)` (si `fatigue > 0`) | **Directo con pérdida.** $1\to 1,\; 2\to 2,\; 3\to 3,\; \lbrace 4,5\rbrace \to 4$ | `[IntervalsSync.mc:140-142,581-586]` |
| `soreness` | `mapDirectTo4(rec.soreness)` (si `soreness > 0`) | Igual que `fatigue` | `[IntervalsSync.mc:143-145]` |
| `stress` | `mapDirectTo4(rec.stress)` (si `stress > 0`) | Igual que `fatigue` | `[IntervalsSync.mc:146-148]` |
| `comments` | Una línea propia que empieza por `"TrueHRV"`, fusionada con las notas del usuario (`IntervalsNotes.merge`: se conservan sus líneas y se sustituye la línea `TrueHRV` previa) | Añade resumen ortostático si `rec.ortho` y `" \| Tags: ..."` si `rec.tags != 0` | `[IntervalsSync.mc]` |

El campo `cond` (*Physical Readiness*) no se sube `[IntervalsSync.mc:130-148]`. La sincronización por lotes (`syncNextUnsynced`) envía registros no sincronizados del más reciente al más antiguo, limitada a `MAX_BATCH = 15` por pasada con guarda anti-bucle `!nextRec.date.equals(pendingDate)` `[IntervalsSync.mc:14,44-58,202-211]`. `startUpload` memoriza la fecha y la marca temporal del registro enviado (`_pendingDate`, `_pendingTs`) `[IntervalsSync.mc:162-163]`; al recibir `200`, `201` o `204`, `onWebResponse` llama a `HistoryStore.markSynced(date, ts)`, que marca como sincronizado únicamente el registro de esa fecha cuyo `ts` coincide con el subido (con `ts <= 0` marca por fecha) `[IntervalsSync.mc:189-200]`, `[HistoryStore.mc:358-401]`. Así, la respuesta de una subida no marca como sincronizada otra lectura del mismo día con distinto `ts`.

**Liberación del *callback*:** `onWebResponse` copia `_callback` en una variable local, lo pone a `null` y después invoca la copia `[IntervalsSync.mc:213-220]`. El llamador (p. ej. `SummaryView`, que posee la instancia de `IntervalsSync` y le pasa `method(:onSyncResult)`) `[SummaryView.mc:11,34,43]` formaría con ella un ciclo de referencias que el recuento de Monkey C no libera si `IntervalsSync` conservara el `Method`; la liberación lo rompe (Sección 7.1). Si `makeWebRequest` lanza una excepción, `startUpload` devuelve `false` sin poner `_callback` a `null` `[IntervalsSync.mc:177-186]`.

#### El marcador `TrueHRV` y la advertencia sobre el campo `hrv` nocturno de Garmin

El Lab prepara los campos privados `TrueHrvRmssd`, `TrueHrvSdnn` y `TrueHrvRhr`. El reloj y la nube escriben en ellos y añaden ` | Custom HRV` a su línea de notas. La restauración usa los campos integrados solo para lecturas antiguas marcadas, sin mezclar valores de ambas fuentes.

#### Algoritmo de restauración (`restoreHistory` y `mergeImportedRecords`)

1. **Particionado en bloques cronológicos.** Abarca `RESTORE_DAYS = 75` días divididos en `RESTORE_CHUNKS = 5` bloques secuenciales de `RESTORE_CHUNK_DAYS = 15` días, solicitados **del más antiguo al más reciente** (`chunkIdx = 0` cubre $[t_0 - 74\,\mathrm{d}, t_0 - 60\,\mathrm{d}]$ hasta `chunkIdx = 4` en $[t_0 - 14\,\mathrm{d}, t_0]$) `[IntervalsSync.mc:10-12,60-76,234-239]`.
2. **Endpoint de lista con proyección de campos.** Consulta `GET /api/v1/athlete/{id}/wellness?oldest=...&newest=...&fields=id,TrueHrvRmssd,TrueHrvSdnn,TrueHrvRhr,hrv,hrvSDNN,restingHR,readiness,sleepQuality,fatigue,soreness,stress,comments` para minimizar el tamaño del JSON en RAM `[IntervalsSync.mc:15,242-244]`.
3. **Conmutación automática a modo día-a-día.** En ciertos firmwares de Connect IQ, el analizador JSON de `Communications.makeWebRequest` no soporta arreglos JSON en la raíz (`[...]`) y devuelve código `-400` (`INVALID_HTTP_BODY_IN_NETWORK_RESPONSE`) o un objeto no-`Array` con código `200`. Al detectar `responseCode == -400 || (responseCode == 200 && !(rawObj instanceof Array))`, el cliente activa `_restorePerDayMode = true` y reintenta el mismo bloque consultando individualmente `GET /api/v1/athlete/{id}/wellness/{YYYY-MM-DD}` (que devuelve un objeto JSON `{...}`) `[IntervalsSync.mc:268-275,307-391]`. En modo día-a-día omite fechas ya existentes localmente (`_restoreExisting`) o ya capturadas en el bloque, trata `404` como día vacío y detiene la operación ante cualquier otro error HTTP conservando lo ya fusionado `[IntervalsSync.mc:315-318,396-413]`.
4. **Reconstrucción de registros (`parseWellnessEntry`).** Verifica la presencia de `"TrueHRV"` en `comments`, una fecha válida (`id` o `date`, convertida a `ts` mediante `HistoryStore.dateKeyToTimestamp` fijando las 07:00 UTC menos `System.getClockTime().timeZoneOffset`) y `hrv > 0.0` `[IntervalsSync.mc:443-478]`, `[HistoryStore.mc:69-104]`. Calcula `lnRmssd = Math.ln(hrv).toFloat()`, `score = clamp(readiness / 10, 1, 10)` (o la Ec. (15a) si `readiness <= 0`), mapea de vuelta las escalas subjetivas (`mapInverseFrom4`: $1\to 5, 2\to 4, 3\to 3, \ge 4\to 2$; `mapDirectFrom4`: $1\to 1, 2\to 2, 3\to 3, \ge 4\to 4$), reconstruye `tags` buscando los nombres completos tras `"Tags:"` en `comments`, y fija `artPct = 0.0f`, `dur = 60`, `src = SRC_RESTORED` (`"Intervals"`) y `synced = true` `[IntervalsSync.mc:480-550,573-594]`. Las métricas ortostáticas no se reconstruyen desde `comments`.
5. **Fusión y evaluación incremental solo de nuevos registros (`HistoryStore.mergeImportedRecords`).**
   - Nunca sobrescribe una fecha ya presente localmente (`!hasDate(merged, rec.date)`) `[HistoryStore.mc:136-139]`.
   - Ordena por `ts` ascendente y recorta a `maxRecords()` registros (`75`, o `7` en los relojes de la clase de 128 KB: la restauración de 75 días conserva allí solo los 7 más recientes) `[HistoryStore.mc:145-154]`.
   - Recorre `merged` manteniendo un prefijo cronológico `prefix`, y evalúa `BaselineEngine.evaluate(cur, prefix)` **únicamente** para los registros recién añadidos de origen `SRC_RESTORED` (`cur.src.equals(SRC_RESTORED) && hasDateKey(addedDates, cur.date)`), actualizando solo `cur.advice = status.adviceCode` (sin reevaluar registros locales previos ni bloques ya fusionados, y preservando `cur.score`) `[HistoryStore.mc:155-163]`. Guarda una vez por bloque con `saveAll(merged)` `[HistoryStore.mc:164-167]`.

#### Borrado local, Intervals.icu y Garmin Connect

La app **nunca** emite una petición `DELETE`: los únicos métodos HTTP que usa son `PUT` (subida) y `GET` (restauración) `[IntervalsSync.mc:168,248,376]`. Borrar una lectura en el reloj (Sección 6.1) elimina por tanto solo la copia local:

- La entrada de *wellness* subida a Intervals.icu **permanece** en Intervals.icu, y la actividad FIT guardada en Garmin Connect **permanece** en Garmin Connect: la app no elimina ni modifica una actividad ya guardada.
- La restauración solo omite las fechas presentes localmente `[HistoryStore.mc:136-139]`, `[IntervalsSync.mc:230,315-318]`. Un día borrado en el reloj cuenta, por tanto, como **ausente** y **vuelve a restaurarse** desde Intervals.icu si su entrada conserva el marcador `TrueHRV` y `hrv > 0`, con `synced = true`, `src = "Intervals"`, los valores redondeados de Intervals.icu y sin métricas ortostáticas (paso 4). La app no registra qué días se borraron.
- Una lectura borrada antes de subirse deja de figurar en `getUnsynced()` y ya no se sube `[HistoryStore.mc:403-412]`.
- El borrado no es, pues, una vía para retirar un dato de Intervals.icu ni de Garmin Connect: eso debe hacerse en esos servicios.

---

## 7. Restricciones de ingeniería en dispositivos con recursos limitados

El diseño algorítmico de TrueHRV está condicionado directamente por la máquina virtual Monkey C de Garmin Connect IQ:

| Restricción de plataforma | Respuesta de diseño en TrueHRV | Traza |
|---|---|---|
| **Heap y almacenamiento reducidos** (especialmente en relojes con `minApiLevel 3.2.0` como Forerunner 245 / Fenix 6) | Serialización posicional compacta en arreglos de 24 elementos (`toCompact`) evitando 24 cadenas de clave repetidas por registro; tope de historial `maxRecords()` (75 registros, o 7 si `totalMemory` es menor que `262144` B; Sección 7.1); restauración de Intervals.icu en 5 bloques de 15 días con proyección `fields=`; cálculo de constancia 14/7 días mediante una máscara entera de 14 bits sin claves de almacenamiento adicionales. | `[HrvModels.mc:215-221]`, `[HistoryStore.mc:11,15-16,19-24]`, `[IntervalsSync.mc:10-15]`, `[InsightsEngine.mc:118-129]` |
| **Aislamiento y presupuesto mínimo de memoria en Glance** | `TrueHrvGlanceView` y `TrueHrvApp.getGlanceView()` llevan `(:glance)`. `GlanceView` lee directamente la clave ligera `"hrv_glance_v1"` (diccionario de 3 valores) sin importar `HistoryStore`, `Theme`, `BaselineEngine`, `InsightsEngine`, `AppConfig` ni recursos de cadena del primer plano. `HistoryStore.prepareAtStart()` (recorte de `Storage` y `ensureGlanceSeeded()`) se invoca en `getInitialView()` y nunca en `onStart()`, porque `onStart()` también se ejecuta en el proceso del *glance*, donde `HistoryStore` no existe. | `[GlanceView.mc:6-7,27-35]`, `[TrueHrvApp.mc:23-43]`, `[HistoryStore.mc:26-32]`, `[verify_project.py:300-305]` |
| **Presupuesto de ejecución por invocación (*watchdog*)** | Actualización incremental $O(1)$ de `_sumSqDiff`, `_pairCount`, `_nn50Count`, `_minHr` y `_maxHr` en cada latido; ventana de filtro acotada a $W \le 11$ ($\le 110$ operaciones en el peor caso); restauración HTTP asíncrona particionada por bloques o días; `mergeImportedRecords` evalúa `BaselineEngine` solo sobre las fechas nuevas de cada bloque; `computeTagInsights` usa acumuladores escalares sin crear sub-arreglos. | `[HrvCalculator.mc:107-131,334-367]`, `[HistoryStore.mc:155-163]`, `[InsightsEngine.mc:65-83]` |
| **Un solo historial vivo por acción** (relojes de la clase de 128 KB) | `loadAll()` crea un `DailyRecord` por registro y el flujo del cuestionario llegaba a mantener dos copias a la vez. El cuestionario, las tendencias y el historial cargan ahora una sola vez y reutilizan el arreglo (`saveRecordInto`, `recentOf`, `deleteRecordFrom`, guarda `_loaded`). | `[HistoryStore.mc:241-261,263-293,341-356]`, `[QuestionnaireDelegate.mc:118-125]`, `[TrendsView.mc:23-25]`, `[HistoryView.mc:29-44]` |
| **Ciclos de referencias** (el recuento de referencias de Monkey C no los libera) | `SensorManager.dispose()` rompe el ciclo entre `MeasureView` y `SensorManager`; `IntervalsSync` pone `_callback = null` tras copiarlo para romper el ciclo entre `SummaryView` e `IntervalsSync`. | `[SensorManager.mc:98-105]`, `[MeasureView.mc:92-97,243-247]`, `[IntervalsSync.mc:213-220]`, `[SummaryView.mc:11,34,43]` |
| **Sin asignaciones por latido en el filtro integrado** | El filtro heredado llamaba a `_recentWindow.slice(1, null)` y creaba `var sorted = []` en cada latido; el filtro integrado preasigna `_sortScratch` de longitud fija `11` y desplaza `_recentWindow` *in-place* en `pushRecentWindow`, evitando presión sobre el recolector de basura durante la adquisición. | `[main:HrvCalculator.mc:104,245]` vs `[HrvCalculator.mc:18,322-355]` |
| **Límites de argumentos y marco de pila de la VM** | El estado compuesto se encapsula en objetos ligeros (`HrvMeasurementResult`, `BaselineStatus`, `DailyRecord`, `TagInsight`, `ConsistencyStats`) en lugar de listas largas de argumentos; las funciones y callbacks (`isBeatArtifact`: 5 args; `onRestoreProgress`: 5 args; utilidades gráficas en `Theme.mc`: $\le 8$ args) se mantienen dentro de los límites de llamada de Monkey C. | `[HrvModels.mc:103-189]`, `[InsightsEngine.mc:13-37]`, `[HrvCalculator.mc:263-269]`, `[SettingsMenu.mc:227]`, `[Theme.mc:291-442]` |
| **Ausencia de operaciones estándar y peculiaridades de firmware** | Aproximación de $\exp(x)$ vía `Math.pow(2.718281828459045d, x.toDouble())` por ausencia de `Math.exp`; conmutación automática a objetos JSON por día ante fallo `-400` en arreglos JSON raíz; reinicio limpio del ciclo `_started` + `ensureSearching()` cada 12 s tras interrupciones de diálogo del sistema; guardado FIT inmediato al final de la medición ante el comportamiento observado de `Session.stop()`. | `[InsightsEngine.mc:89]`, `[IntervalsSync.mc:269-275]`, `[MeasureView.mc:59-75,199-203,265-268]` |


### 7.1 Memoria en relojes de la clase de 128 KB (medida en el simulador)

Las cifras de esta subsección proceden del simulador de Connect IQ, sobre todo con el `fr245`; el `enduro` se usó como segundo reloj de la misma clase al comprobar el borrado de lecturas. **No se midió en ningún reloj físico.** El procedimiento, las tablas y el alcance figuran en `docs/VALIDATION.md` §5.3-§5.6.

**Clases de memoria de aplicación.** `System.getSystemStats().totalMemory` medido con sondas en el simulador, y el valor de `maxRecords()` que se deduce de la regla del código `[HistoryStore.mc:15-24]`:

| Dispositivos | `totalMemory` (B) | `maxRecords()` |
|---|---:|---:|
| fr245, fenix6, fenix6s, enduro | 126784 | 7 |
| fr255 | 519872 | 75 |
| fenix7pro, instinct3amoled45mm, venu3, vivoactive5 | 781880 | 75 |
| fenix6pro, fr245m | 1306040 | 75 |

Solo la primera fila (la "clase de 128 KB") queda por debajo de `LOW_MEMORY_BYTES = 262144`.

**Fallo previo a la corrección.** La compilación beta privada 1.0.2 y `main` antes de la corrección ya agotaban la memoria (*Out Of Memory*) en el `fr245` a partir de 23 registros guardados (con 22 sobrevivía). Al pulsar START la app usaba unos 80.3 KB y quedaban unos 46.4 KB libres. `HistoryStore.loadAll()` materializa el arreglo completo de `Storage` y luego un `DailyRecord` por elemento (con dos `String`), con un coste transitorio de unos 580-640 B por registro en el pico (objetos más el arreglo crudo), y el flujo del cuestionario cargaba el historial dos veces a la vez `[HistoryStore.mc:170-188]`.

**Elección del tope.** Se midió la memoria libre mínima en la ruta más pesada (ortostática; la matutina se midió también) con la compilación de depuración y el *driver* de pruebas conectado, exigiendo al menos 6 KB libres. El tope elegido es el mayor probado que cumple el criterio:

| Tope probado (registros) | Libre mínimo, ruta matutina (B) | Libre mínimo, ruta ortostática (B) | ¿≥ 6 KB en la ortostática? |
|---:|---:|---:|---|
| 6 | 8040 | 6832 | sí |
| **7 (elegido)** | 7536 | 6320 | sí |
| 8 | 6904 | 5696 | no |
| 9 | 6328 | 5120 | no |
| 10 | 5728 | 4520 | no |

**Consecuencias en esos relojes.** La ventana de referencia de 60 días se construye con como máximo 7 días y es más ruidosa (Sección 4.2); `InsightsView` no puede llenarse porque necesita 13 registros y no se abre `[TrendsDelegate.mc:35-42]`; el indicador de constancia de `HomeView` muestra los días de los últimos 7 sobre 7 `[HomeView.mc:77-87]`; y el título de `TrendsView` indica el número de puntos dibujados (7 en esta clase, hasta 14 en las demás) `[TrendsView.mc:27-35]`.

**Regla de un historial a la vez.** Las acciones de uso habitual no mantienen dos copias del historial: el cuestionario, las tendencias y el historial cargan una vez; `saveRecordInto`, `recentOf` y `deleteRecordFrom` trabajan sobre el arreglo recibido, y `HistoryView.reloadData()` suelta el arreglo anterior antes de llamar a `loadAll()` `[HistoryView.mc:38-44]`. La suite estática (`tests/verify_project.py`) comprueba estas invariantes sobre el cuerpo de las funciones `[verify_project.py:792-867,914-1046]`. La restauración desde Intervals.icu en modo día a día no la cumple: conserva `_restoreExisting` (una copia cargada) mientras `mergeImportedRecords` carga otra `[IntervalsSync.mc:230]`, `[HistoryStore.mc:128]`; no consta una medida de memoria de la restauración en esta clase de relojes.

**Fuga de memoria por medición (probada por experimento).** Cada intento de medición retenía memoria hasta cerrar la app porque `MeasureView` y `SensorManager` se referencian mutuamente y el recuento de referencias de Monkey C no libera ciclos; un segundo ciclo unía `SummaryView` con el *callback* de `IntervalsSync`. La causa se demostró anulando cada referencia y volviendo a medir en el simulador. Memoria retenida por intento:

| Intento | Antes (B) | Después (B) |
|---|---:|---:|
| Cancelar buscando sensor | 1832 (el primero: 2496) | 0 |
| Cancelar grabando | 3128 | 0 |
| Señal pobre y "Repetir" | 3256 | 0 |
| Matutina completada | 3352 (la primera: 4064) | 0 |
| Subida a Intervals.icu (adicional) | +1936 | 0 |

Tras `SensorManager.dispose()` (llamado por `MeasureView` al terminar o cancelar; `onHide` no se toca para que la recuperación de la búsqueda siga funcionando) y `IntervalsSync._callback = null`, queda un residuo único de 888 B (el delegado de `BluetoothLowEnergy`, hasta el siguiente arranque). Una sesión de estrés de 4 arranques en el `fr245` con la compilación de depuración instrumentada agotaba la memoria antes de la corrección y termina después, con una memoria libre mínima de 12160 B (0 registros), 10592 B (2) y 9008 B (7); en la compilación de publicación con 7 registros, el mínimo libre pasó de 12136 B a 22984 B.

**Coste del borrado de lecturas.** En la compilación de publicación del `fr245`, el código y los datos de la función aumentaron 3411 B respecto a `main` sin ella; la puerta estática de 3000 B propuesta en la revisión **no se cumplió**, pero sí los criterios medidos (`docs/VALIDATION.md` §5.6).

**Alcance.** Estas cifras describen el simulador con un único modelo de la clase (más el `enduro` para el borrado). No hay medidas en hardware real, y el reparto real de memoria del reloj, el *watchdog* y la fragmentación pueden diferir.

---

## 8. Decisiones abiertas y limitaciones conocidas del método

Para mantener el rigor metodológico, se enumeran explícitamente las limitaciones actuales del diseño y del código:

1. **Ausencia de validación clínica y frente a ECG de referencia.** Ni el filtro integrado de 11 latidos (`HrvCalculator.mc`), ni las reglas de preparación de `BaselineEngine`, ni la escala relativa $5.0 + 2.5\,z$, ni los umbrales ortostáticos (`25`/`28 bpm`) cuentan con validación clínica o deportiva frente a ECG anotado (p. ej. MIT-BIH) o eventos de carga/enfermedad.
2. **Posible divergencia entre FIT provisional y evaluación final post-cuestionario.** Al ejecutarse `FitRecorder.finishAndSave()` en `MeasureView.finishMeasurement` antes del cuestionario (adoptado porque `Session.stop()` no detuvo el temporizador en un fēnix 7 Pro con firmware 26.09), los campos FIT `readiness` y `hrv_score` reflejan la evaluación provisional sin etiquetas ni respuestas subjetivas `[MeasureView.mc:265-268]`. Si el usuario añade después `TAG_SICK`, `TAG_INJURY` o fatiga alta con sueño pobre, `HistoryStore`, `SummaryView`, `HomeView`, `GlanceView` e Intervals.icu almacenan el consejo final reevaluado (y, en el día 4 con `priorValid.size() == 3` y `TAG_SICK`/`TAG_INJURY`, también cambia `score` de relativo a absoluto), mientras que el archivo FIT conserva el valor provisional `[QuestionnaireDelegate.mc:118-125]`.
3. **Pérdida de pares sin interpolación.** El rechazo con ruptura de pares descarta 2 pares por cada artefacto aislado. Hasta el límite del 10% de artefactos, esto puede reducir sensiblemente el número efectivo de pares $M$ y aumentar la varianza del estimador rMSSD (especialmente en sesiones de 60 s), sin corregir posibles sesgos si los rechazos se concentran en una fase respiratoria.
4. **Cobertura parcial de discontinuidades en BLE.** `SensorManager.onBleDisconnected()` emite `onSensorBeatGap()` cuando BLE es la fuente bloqueada `[SensorManager.mc:328-340]` (propagando `addGap()` y `Cloud.OP_GAP` ante caídas del enlace y silencios de 30 s `[BleHrmReceiver.mc:447-451,782-787]`). Asimismo, `BleHrmReceiver.parseHeartRateMeasurement()` evalúa los bits de contacto del sensor GATT (`flags & 0x06`): cuando `(flags & 0x06) == 0x04` (contacto soportado y perdido), suprime el conteo `_noRrPackets` y `onBleNoRrIntervals()`, descarta cualquier intervalo RR contenido en el paquete y notifica `SensorManager.onBleContactChanged()` `[BleHrmReceiver.mc:1034-1055]`; si BLE está bloqueado, `SensorManager` emite un único `onSensorBeatGap()` por episodio y reenvía el estado a `MeasureView.onSensorContactChanged()` sin cortar el enlace BLE ni descartar la sesión FIT, mostrando el aviso en ámbar (`MeasureCheckContact`) y `-- ms` hasta recuperar el contacto `[SensorManager.mc:358-371]`, `[MeasureView.mc:221-233,388-401,464-472,707-722]`. No obstante, los paquetes BLE individuales sin campo RR con contacto válido o no soportado (`(flags & 0x06) != 0x04`, normales a 1 Hz con FC < 60 bpm) no invocan `addGap()` y siguen activando `STATUS_ERROR_NO_RR` tras 15 paquetes consecutivos sin RR (sensores solo-BPM).
5. **Calidad `classifyQuality` independiente de `_pairCount`.** `classifyQuality` comprueba `validBeats < 20 || artPct > 10.0f`, pero no exige un mínimo de pares `_pairCount` `[HrvCalculator.mc:253-261]`. Ante huecos de radio frecuentes (`addGap`) sin artefactos rechazados, sería teóricamente posible obtener `validBeats >= 20` y `artPct <= 10%` con `_pairCount == 0` (`rmssd == 0.0`), eludiendo la puerta `PoorSignalView`.
6. **Dependencia del protocolo en SDNN y respiración guiada.** SDNN en 60 s no es comparable con referencias de 5 min; y mezclar sesiones con respiración guiada a 6 resp/min y respiración espontánea distorsiona la línea base porque `DailyRecord` no registra si la sesión fue guiada `[HrvModels.mc:163-189]`.
7. **Casos borde en ventanas de `BaselineEngine`.**
   - `daysCollected` cuenta todos los registros elegibles del historial (hasta `maxRecords()`: 75, o 7 en la clase de 128 KB, sin límite de antigüedad), mientras que `refWindow` filtra a los últimos 60 días `[BaselineEngine.mc:102,154-160]`: si existen $\ge 4$ registros elegibles pero todos tienen más de 60 días, `nRef == 0` y el sistema evalúa como calibrado frente a la propia lectura de hoy (`mean60d = todayLn`, $z = 0$, `GREEN`).
   - En el día 4 (`priorValid.size() == 3`, `allValid.size() == 4`), `refSource` incluye `todayRecord` en su propia media y SD de referencia, atenuando ligeramente su propio $z$-score; a partir del día 5 se excluye `[BaselineEngine.mc:152]`.
   - La ventana de 7 días (`rec.ts >= todayRecord.ts - 7*86400`) depende de la hora exacta de medición 7 días atrás y no impone una cota superior `rec.ts <= todayRecord.ts` `[BaselineEngine.mc:111-121]`.
   - Los umbrales ortostáticos (`25` y `28 bpm`) son absolutos y no emplean la referencia personal `orthoDhrMean60d` `[BaselineEngine.mc:179-181,307,325]`.
8. **Mezcla de fuentes en `peakStandHr`.** `MeasureView` actualiza `_peakStandHr` con la FC reportada por el sensor (`hrBpm`, sin filtrar por artefactos) durante los 15 s de transición y los primeros 30 s de pie, y luego `attachOrthostatic` toma el máximo con `standRes.maxHr` (basado en `round(60000/rrMs)` de toda la fase de pie de 90 o 120 s) `[MeasureView.mc:150-157,216]`, `[HrvCalculator.mc:232]`.
9. **Discontinuidad en `score` y desajuste visual en `TrendsView`.** La transición de `BUILDING` (fórmula absoluta) a calibrado (fórmula relativa), y la coexistencia con registros antiguos, produce saltos de escala en `score`/`readiness`. Por otro lado, la polilínea azul de 7 días en `TrendsView` promedia hasta 7 registros consecutivos de `recentOf(all, 14)` (los últimos 14 del historial ya cargado; 7 como máximo en la clase de 128 KB) con `rmssd > 0` sin filtrar por `isBaselineEligible` ni por ventana temporal de 7 días, por lo que puede discrepar del valor numérico `7d:` del pie (proveniente de `BaselineEngine`) `[TrendsView.mc:80-90,115]`.
10. **Limitaciones estadísticas de `InsightsEngine`.** Estimación puntual marginal sin covariables, sin intervalos de confianza, sin ajuste por multiplicidad, asumiendo independencia pese a la autocorrelación diaria y con muestra mínima $n_1 = 3$.
11. **Limitaciones de FIT e Intervals.icu.** El campo FIT `rr_interval` solo registra latidos aceptados con resolución temporal de 1 s (con pérdida potencial de latidos por encima de ~60 bpm, por lo que no es una serie RR bruta fiel), y `SPORT_GENERIC` se almacenó en reloj como `sport=training`/`sub_sport=generic` (mostrado en Garmin Connect como `"Strength Training"`); Intervals.icu redondea `rmssd`/`sdnn`/`rhr` a enteros y comprime con pérdida las escalas 1-5 en 1-4 (`cond` no se envía); la restauración no recupera métricas ortostáticas, `pNN50`, `artPct` ni `dur`, aplica el `timeZoneOffset` actual al reconstruir marcas temporales sin compensar DST histórico `[HistoryStore.mc:99-100]`, y puede sobrecontar `added` si registros restaurados antiguos son recortados al superar `maxRecords()` (75, o 7 en la clase de 128 KB, donde la restauración conserva solo los 7 más recientes) `[HistoryStore.mc:141-154,167]`.
12. **Borrado local, restauración y copias remotas.** Borrar una lectura (Sección 6.1) elimina solo la copia del reloj. La entrada de Intervals.icu y el FIT de Garmin Connect no se borran (la app no emite `DELETE`), y un día subido y luego borrado **vuelve** con "Restaurar desde Intervals", porque la restauración solo omite las fechas presentes localmente y la app no registra qué días se borraron `[HistoryStore.mc:136-139]`, `[IntervalsSync.mc:168,248,376]`. El borrado además cambia el historial sobre el que se evalúa: se recalculan `advice` y `score` del nuevo último registro y, si quedan menos de 4 registros elegibles, la evaluación vuelve a `BUILDING` y a la puntuación absoluta (Ec. (15a)) `[HistoryStore.mc:263-293]`, `[BaselineEngine.mc:287,294-298]`. El borrado exige una confirmación del sistema, pero en relojes con botones START abre el diálogo y a la vez lo confirma: se mitigó ignorando un "Sí" recibido en los primeros 700 ms (`MIN_DECISION_MS`), un umbral fijo comprobado en el simulador con clics reales (0.3 s y 0.5 s se ignoran; a 1.5-2 s se borra) `[HistoryDelegate.mc:85-107]`.
13. **Degradación en relojes de la clase de 128 KB.** Con `maxRecords() = 7`, la ventana de referencia de 60 días se construye con como máximo 7 días (más ruidosa), no hay `InsightsView`, la constancia es 7/7 y `TrendsView` dibuja como máximo 7 puntos (Secciones 4.2, 5.1, 5.2 y 7.1). No se ha cuantificado el efecto sobre la tasa de falsas alarmas: la calibración bajo $H_0$ se hizo con hasta 75 registros.
14. **Caso conocido de agotamiento de memoria, solo en depuración.** Una compilación de depuración (no la de publicación) con 75 registros guardados por una versión anterior sigue agotando la memoria dentro de `trimStoredToCap()` en esos relojes; esa función lee primero el arreglo crudo completo `[HistoryStore.mc:43-48]` (el detalle de la medida figura en `docs/ARCHITECTURE.md` §5). La compilación de publicación no falla, y la versión 1.0.2 no pudo almacenar más de 22 registros en ellos. El caso no se ha corregido.
15. **Evidencia solo de simulador y de un único dispositivo por medida.** Las cifras de memoria, fuga y recorte (Sección 7.1) proceden del simulador de Connect IQ, sobre todo del `fr245` (y del `enduro` para el borrado); la revisión visual cubrió `fr245`, `fenix7pro` y `venu3`. **No se probó en ningún reloj físico ni en pantallas táctiles**: la interacción por toque del historial (`onTap`) no se ejercitó. Las medidas de los relojes de la clase de 128 KB son, por tanto, estimaciones del simulador y no una garantía.
16. **Ajuste visual en pantallas pequeñas y de 454 px.** Los textos y filas se acortaron y se reubicaron para pasar un margen de 4 px frente a la cuerda circular; algunas filas del historial (con ortostático, etiquetas, sincronizado y tres cifras) y la insignia del sensor de la pantalla de medición pueden seguir tocando el anillo en el `venu3`. Es una limitación de presentación sin efecto sobre los algoritmos.

---

## 9. Tabla de trazabilidad

| Afirmación / Parámetro / Regla | Archivo y líneas |
|---|---|
| `minApiLevel="3.2.0"`, 94 modelos objetivo y permisos (sin `Sensor`/`SensorHistory`) | `manifest.xml:8,10-123` |
| Prohibición estática de `Toybox.Sensor` y `registerSensorDataListener` | `tests/verify_project.py:285-286` |
| Configuración ANT+ HRM (`deviceType=120`, `freq=57`, `period=8070`, RX pasivo, timeout `10`) | `source/sensors/AntHrmReceiver.mc:5-7,26-42` |
| Decodificación ANT+ (máscara `0x7F`/`0xFF`, rollover 16 bits, `1000/1024`, Página 4 para `beatDelta==2`, frescura `MAX_RX_GAP_MS`, `onAntBeatGap`) | `source/sensors/AntHrmReceiver.mc:11,129-199` |
| Eventos RF ANT+ (`RX_FAIL_GO_TO_SEARCH`, `RX_SEARCH_TIMEOUT`, reapertura en `CHANNEL_CLOSED`) | `source/sensors/AntHrmReceiver.mc:101-126` |
| BLE GATT HRS `0x180D` / `0x2A37` + CCCD `0x2902`, cerrojo `_gattBusy`, preferencia por nombre/RSSI | `source/sensors/BleHrmReceiver.mc:23-24,40-58,118-155,207-228` |
| Decodificación BLE flags (`0x01`, `0x08`, `0x10`), umbral de 15 paquetes sin RR y bucle multi-RR (`1000/1024`) | `source/sensors/BleHrmReceiver.mc:230-276` |
| Desconexión BLE con emisión de `onSensorBeatGap()` cuando BLE está bloqueado | `source/sensors/BleHrmReceiver.mc:267-272,526-531`, `source/sensors/SensorManager.mc:241-253` |
| Arbitraje `AUTO`/`ANT`/`BLE`, bloqueo en primer latido RR (`lockSource`), respaldo BLE-sin-RR y vigilancia cada 12 s | `source/sensors/SensorManager.mc:22-81,153-164,199-260`, `source/ui/MeasureView.mc:122-132,199-203` |
| Filtro heredado (rama `main`): cotas `[300, 2000] ms`, mediana de 5 latidos (`>=3`), salto adyacente `>25%`, *re-seed* a 4 rechazos, `.slice(1, null)` y `addGap()` | `main:source/hrv/HrvCalculator.mc:5-9,39-120,243-262` |
| Filtro integrado: constantes (`WINDOW_SIZE=11`, `MIN/MAX_RR_MS`, `MAX_RSA_DEV=0.55`, `MAX_SLOPE_JUMP=0.32`, `TREND_DAMP=0.65`, `HIGH_RSA_MAD_FRAC=0.08`, `MAD_WIDEN_MIN_FRAC=0.05`) y `_sortScratch[11]` | `source/hrv/HrvCalculator.mc:5-18` |
| Filtro integrado: `addBeat` (cotas, `_lastRejectedShort`, *re-seed* a 4 rechazos, `_prev2WasClean`, acumuladores) y `addGap()` | `source/hrv/HrvCalculator.mc:58-140` |
| Filtro integrado: `isBeatArtifact` (pausa compensatoria `0.5*tau`, predictor amortiguado, `jumpCap`/`predCap`, puerta MAD `winSize>=5 && madFrac>=0.05`, `smoothOverride`, `postRejectAnchor`, guarda adyacente) | `source/hrv/HrvCalculator.mc:263-320` |
| Filtro integrado: desplazamiento *in-place* `pushRecentWindow` y cálculo de `_winMed`/`_winMad` sin asignaciones en `updateWindowStats` | `source/hrv/HrvCalculator.mc:322-374` |
| Clasificación de calidad (`QUALITY_POOR`: `<20` latidos válidos o `>10%`; `FAIR`: `>=5%`; `GOOD`: `<5%`) | `source/hrv/HrvCalculator.mc:253-261`, `main:source/hrv/HrvCalculator.mc:233-241`, `source/models/HrvModels.mc:15-18` |
| Puerta de señal pobre: descarte de FIT y navegación a `PoorSignalView` sin guardar ni sincronizar | `source/ui/MeasureView.mc:257-261`, `source/ui/PoorSignalView.mc:32-47`, `source/ui/PoorSignalDelegate.mc:9-17` |
| Fórmulas de `meanRr`, `rhr`, `sdnn` ($N-1$), `rmssd`, `lnRmssd` (`>0.1`), `pnn50` (`>50 ms`), `minHr`/`maxHr`, `getLiveRmssd` (`>=5` pares) | `source/hrv/HrvCalculator.mc:107-131,165-221`, `main:source/hrv/HrvCalculator.mc:90-96,107-113,145-201` |
| Protocolo matutino (60/90/120/180 s), estabilización (0/10/15/30/45/60 s) y respiración guiada 6/min (4 s + 6 s solo en `STATE_RECORDING`) | `resources/settings/properties.xml:4-9`, `resources/settings/settings.xml:9-32,53-55`, `source/ui/SettingsMenu.mc:137-152`, `source/ui/MeasureView.mc:173-188,347-351,475-491` |
| Fases ortostáticas (`90`/`120 s` + `15 s` transición `STAND_TRANSITION_SEC`), captura de `_peakStandHr`, `markLap()` y `attachOrthostatic` | `source/ui/MeasureView.mc:16,150-161,211-238,251-255`, `source/hrv/HrvCalculator.mc:223-251` |
| Elegibilidad de línea base (`isBaselineEligible`: `rmssd > 0`, `artPct <= 10`, sin `TAG_SICK` ni `TAG_INJURY`; con la métrica normalizada, `rhr > 0`; `TAG_LOW_INTAKE` no excluye) | `source/hrv/BaselineEngine.mc:20-29`, `source/models/HrvModels.mc:33,37` |
| Ventana de 7 días (`cutoff7`, hasta 7 registros, `MIN_7D_SAMPLES=3`) y ventana de 60 días (`refSource`, hasta 60 registros, suelos SD `0.08` y `1.5 bpm`, SWC `±0.5 SD`, `severeLow -1.0 SD`, `rhrHigh +1.5 SD`) | `source/hrv/BaselineEngine.mc:5-6,102-129,151-209,248` |
| Confirmación a dos días (`MAX_CONFIRM_GAP_DAYS=3`, `prevLn`, `hasPrev`, `lowToday`, `severeToday`, `confirmedSevere`, `confirmedLow`) y orden exacto de reglas de decisión en `BaselineEngine.evaluateWith` (reglas 1-16, `BUILDING <4`, `confirmedSevere && >=7`, `severeToday \|\| confirmedLow`, orto `28`/`25 bpm`, fatiga/sueño) | `source/hrv/BaselineEngine.mc:9,12,248-337` |
| VFC alta con FC baja (`saturated`, regla 14: hoy, día previo y media de 7 días sobre `swcHigh`, `rhr7d < rhrMean60d - effRhrSd`, FC conocida en la ventana, `daysCollected >= 7`) y texto propio en `SummaryView` | `source/hrv/BaselineEngine.mc:12,109-119,268-276,328-330`, `source/ui/Theme.mc:235-248`, `source/ui/SummaryView.mc:139` |
| Métrica de preparación `readinessMetric` (`ln(rMSSD)` o `ln(rMSSD/RR)`), serie de decisión, re-puntuación del historial al cambiarla y envío a TrueHRV Cloud | `source/hrv/BaselineEngine.mc:32-80,211-266`, `source/storage/AppConfig.mc:21,101-104`, `source/storage/HistoryStore.mc:295-320`, `source/ui/SettingsMenu.mc:44-49,166-171`, `source/TrueHrvApp.mc:37,47`, `source/cloud/Cloud.mc:411`, `resources/settings/properties.xml:12`, `resources/settings/settings.xml:47-52` |
| Puntuación 1-10: `5.0 + 2.5*z` (calibrado `>=4`) vs `(ln - 1.5)*2` (fallback), guardado FIT provisional y evaluación final previa a `saveRecordInto` | `source/hrv/BaselineEngine.mc:231-246`, `source/hrv/HrvCalculator.mc:209-215`, `source/ui/MeasureView.mc:265-268`, `source/ui/QuestionnaireDelegate.mc:95-102` |
| Indicadores informativos: `rangePos`, `cv7` (`count7 >= 4`, $n-1$), `rMSSD/RR %` y `orthoDhrMean60d` (`orthoCount60d >= 5`) | `source/hrv/BaselineEngine.mc:7,10,131-149,166-181,234-246`, `source/ui/SummaryView.mc:115-118,211-221,244,274-281,314-315` |
| `InsightsEngine.computeTagInsights`: 7 etiquetas candidatas (incluida `Low Intake`), `>=3` etiquetados, `>=10` no etiquetados, `<6` muestra baja, `Math.pow(e, deltaLn)`, orden por magnitud | `source/hrv/InsightsEngine.mc:5-7,39-108` |
| `InsightsEngine.computeConsistency` (máscara 14 bits, umbral `<5` de 7 días; en la clase de 128 KB `HomeView` muestra `days7/7`) y `parseDateToDayNumber` (algoritmo de Hinnant) | `source/hrv/InsightsEngine.mc:9-11,112-201`, `source/ui/HomeView.mc:77-87` |
| Almacenamiento `HistoryStore`: claves `hrv_history_v1` y `hrv_glance_v1`, arreglo posicional de 24 campos (`toCompact`), `glance` reescrito en `saveAll`, `sortByTimestamp`, `dateKeyToTimestamp` | `source/storage/HistoryStore.mc:8-9,69-104,190-239,414-425`, `source/models/HrvModels.mc:215-284` |
| Tope de historial por memoria: `maxRecords()` (`MAX_RECORDS=75`, `LOW_MEMORY_MAX_RECORDS=7`, umbral `LOW_MEMORY_BYTES=262144`), recorte del arreglo crudo al arrancar (`trimStoredToCap`, `prepareAtStart`) y su llamada desde `getInitialView`, no desde `onStart` | `source/storage/HistoryStore.mc:11,15-52,212-221`, `source/TrueHrvApp.mc:23-38` |
| Un solo historial vivo por acción: `saveRecordInto` (sustituye a `saveRecord`), `recentOf` (sustituye a `getRecent`), carga única en `QuestionnaireDelegate`, `TrendsView` y `HistoryView` (`_loaded`) | `source/storage/HistoryStore.mc:241-261,341-356`, `source/ui/QuestionnaireDelegate.mc:95-102`, `source/ui/TrendsView.mc:23-25`, `source/ui/HistoryView.mc:9,29-44` |
| Borrado de lecturas: `deleteRecordFrom` (recalcula `advice` y `score` del último registro), `clearAll` (`STORAGE_KEY` y `GLANCE_KEY`), START/toque borra una y MENU todas tras confirmación del sistema, guarda `MIN_DECISION_MS = 700` | `source/storage/HistoryStore.mc:263-293,322-331`, `source/hrv/BaselineEngine.mc:342-348`, `source/ui/HistoryView.mc:46-58`, `source/ui/HistoryDelegate.mc:28-107`, `source/ui/Theme.mc:260-268` |
| Degradación en relojes de la clase de 128 KB: `InsightsView` no se abre (`maxRecords() < 13`), constancia `days7/7`, título de `TrendsView` con los puntos dibujados, referencia de 60 días con ≤ 7 días | `source/ui/TrendsDelegate.mc:35-42`, `source/ui/HomeView.mc:77-87`, `source/ui/TrendsView.mc:27-35`, `source/hrv/BaselineEngine.mc:151-160` |
| Ciclos de referencias: `SensorManager.dispose()` (llamado al terminar o cancelar, no en `onHide`) y `_callback = null` en `IntervalsSync.onWebResponse` | `source/sensors/SensorManager.mc:98-105`, `source/ui/MeasureView.mc:59-75,92-97,243-247`, `source/export/IntervalsSync.mc:213-220` |
| Invariantes estáticos de memoria, borrado y guarda de doble pulsación, y espejos Python del tope y del recorte | `tests/verify_project.py:792-867,870-911,914-1046,2070-2129,2149-2189` |
| Campos FIT `0..12`, `SPORT_GENERIC`, guardado provisional inmediato en `finishMeasurement` (`finishAndSave` antes del cuestionario, sin `FitRecorder` en `QuestionnaireDelegate`) y flujo `rr_interval` (`MESG_TYPE_RECORD`) | `source/export/FitRecorder.mc:29-189`, `resources/fitcontributions/fitcontributions.xml:3-15`, `source/ui/MeasureView.mc:147-149,158-160,247,265-271`, `source/ui/QuestionnaireDelegate.mc:5-23,82-107` |
| Subida Intervals.icu (`PUT /wellness/{date}`, Basic Auth, mapeos subjetivos 1-5 a 1-4, marcador `TrueHRV`, lotes `MAX_BATCH=15`, `markSynced(date, ts)` solo del registro subido, sin `DELETE`) | `source/export/IntervalsSync.mc:9,14,78-221,564-586`, `source/storage/HistoryStore.mc:358-401` |
| Restauración Intervals.icu (75 días, 5 bloques de 15 días, proyección `fields=`, fallback día-a-día ante `-400`/no-`Array`, mapeo inverso, fusión sin sobrescribir, recorte a `maxRecords()` y reevaluación solo de nuevos `SRC_RESTORED`; un día borrado localmente se restaura de nuevo) | `source/export/IntervalsSync.mc:10-15,60-76,223-550,573-594`, `source/storage/HistoryStore.mc:124-168` |
| Aislamiento `(:glance)` en `GlanceView.mc` y `TrueHrvApp.mc` | `source/ui/GlanceView.mc:6-7,27-35`, `source/TrueHrvApp.mc:23-43`, `source/storage/HistoryStore.mc:26-32`, `tests/verify_project.py:300-305` |
| Polilínea de 7 días en `TrendsView` (sobre `recentOf(all, 14)`) sin `isBaselineEligible` ni filtro de 7 días calendario | `source/ui/TrendsView.mc:80-90,115` |
