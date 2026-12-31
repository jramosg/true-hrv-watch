# Validación y verificación de TrueHRV

Este documento recoge la evidencia técnica de verificación y validación preliminar de **TrueHRV** (aplicación nativa Garmin Connect IQ en Monkey C, versión `1.0.0` en `manifest.xml`, dirigida a `94` familias de relojes, para monitorización matutina de HRV y test ortostático con bandas externas `ANT+`/`BLE` o intervalos Garmin `WATCH`). El texto se redacta como soporte documental para una memoria de TFM/tesis y aplica una regla estricta de trazabilidad: cada cifra procede de los ficheros de código, registros de ejecución o resultados medidos del proyecto.

> **Advertencia sobre alcance de la evidencia.** La evidencia cuantitativa principal de este documento procede de pruebas estáticas, estudios sintéticos reproducibles y ejecución en el simulador de Connect IQ, complementados con un estudio piloto de sujeto único ($n = 1$, `4` grabaciones FIT del propio autor). **Los resultados sobre datos sintéticos no constituyen validación fisiológica ni clínica en el mundo real.**

---

## 1. Objetivo y enfoque

La validación de software biomédico y deportivo en dispositivos embebidos exige distinguir dos planos complementarios:

1. **Verificación técnica (*verification*):** comprobar que la implementación en Monkey C (`source/`) cumple exactamente las especificaciones algorítmicas y de integración, compila sin advertencias nuevas en la matriz de dispositivos objetivo, mantiene la equivalencia numérica en `float32` entre el código real ejecutado en simulador y los modelos de referencia, y resiste casos límite adversos.
2. **Validación empírica (*validation*):** comprobar que las métricas (`rMSSD`, `ln(rMSSD)`, `SDNN`, `pNN50`, porcentaje de artefactos) y las decisiones del motor de preparación (`BaselineEngine`) concuerdan con referencias fisiológicas externas (ECG de derivación estándar, corrección estilo Kubios, respuesta longitudinal a carga de entrenamiento y recuperación) en usuarios reales y relojes físicos.

El estado actual de TrueHRV cubre de forma exhaustiva la **verificación técnica** (capas 1 a 6 de la sección 2) y aporta una **comprobación piloto inicial en dispositivo real** (sección 5.2) que ya reveló defectos reales invisibles en el simulador. La validación empírica en cohortes reales permanece abierta y se estructura en [`docs/RESEARCH.md`](RESEARCH.md).

---

## 2. Estrategia de verificación en capas

Para evitar depender de una única técnica, y en particular del sesgo de circularidad cuando el mismo autor escribe código y pruebas, el proyecto aplica una estrategia de verificación en siete capas. La tabla siguiente resume qué garantiza cada capa y qué **no** puede demostrar.

| Capa | Artefacto / mecanismo | Qué demuestra | Qué **no** demuestra |
|---|---|---|---|
| **1. Higiene estática y recursos** | `tests/verify_project.py` (`57` comprobaciones `[ OK ]` sobre `32` ficheros `.mc`, XML y *assets*) | Paridad EN/ES (`193` claves por idioma), validez de `12` propiedades, correspondencia exacta de campos FIT `0..12`, aislamiento de `(:glance)`, ausencia de `Toybox.Sensor` (sin *fallback* óptico), invariantes estructurales de flujo e invariantes del tope de historial por memoria, de la carga única del historial y del borrado confirmado de lecturas. | Corrección matemática detallada en tiempo de ejecución, comportamiento en hardware real ni rendimiento de CPU/memoria. |
| **2. Espejos Python y pruebas unitarias** | `tests/verify_project.py` (`RefHrvCalc`, `ref_baseline_evaluate`, decodificadores `ANT+`/`BLE 0x2A37`, `IntervalsSync`, `HistoryStore`, `InsightsEngine`, `DailyRecord`) y estudio del autor `tests/hrv_filter_study.py` | Comportamiento exacto de los modelos numéricos en casos deterministas, reglas de negocio y barrido paramétrico inicial de respiración guiada a `6` resp/min. | Fidelidad del espejo Python respecto al `.mc` real, efectos de `float32` o ausencia de sesgo de diseño del propio generador. |
| **3. Matriz de compilación multi-dispositivo** | `scripts/build.sh` y compilación `-l 2` / `-l 3` con `-w` en `8` objetivos representativos más `-O0`/`-O2z`/`-O3p` | Compatibilidad sintáctica, tipado estricto y política de cero advertencias de código nuevas en familias diversas, incluida la de memoria reducida `fr245`. | Ausencia de desbordamiento de pila/*heap* o disparo de *watchdog* en ejecución física. |
| **4. Reimplementación independiente (`float32`)** | Traducción línea a línea de `HrvCalculator.mc` (`mc_port.py`, `mc_port_patched.py`, `test_patched.py`) por un segundo modelo sin acceso al generador del autor ni a `RefHrvCalc` | Independencia respecto al espejo del autor, reproducción explícita de redondeo IEEE-754 `float32` y del ordenamiento literal `sortFloatPrefix`. | Validez fisiológica de los datos sintéticos ni peculiaridades de la máquina virtual Monkey C. |
| **5. Ejecución real en simulador Connect IQ** | Ejecutor de pruebas Monkey C (`Tests.mc`, `Harness.mc`, `run_sim.sh`) con SDK `9.3.0` en `fenix7pro` y `fr245` (`12` secuencias × `3` umbrales × `3` variantes) | Equivalencia bit a bit (`float32` hex y veredictos latido a latido) entre el binario Monkey C real y el puerto independiente, además de identidad entre dos perfiles de dispositivo. | Tiempos reales de CPU del reloj, límite físico de memoria del hardware, aplicación del *watchdog* o comportamiento real de `ActivityRecording`/radio. |
| **6. Estudio sintético adversarial y *held-out*** | `84` escenarios principales × `100` ensayos (`8,400`), réplica re-semillada (`8,400`), `31` escenarios *held-out* × `200` ensayos (`6,200`), barrido `sweep2`, análisis *sawtooth* y contraste *fuzz* (`51,480` ejecuciones) | Comportamiento bajo regímenes adversos no previstos (baja HRV, ortostático, huecos, artefactos limítrofes `15-30%`), regresiones frente al filtro legado y sensibilidad a `float32`. | Validez frente a artefactos reales de banda pectoral o ECG clínico. |
| **7. Supervisión humana y piloto en reloj físico** | Revisión íntegra de cada *diff* integrado + `4` grabaciones FIT reales en `fenix 7 Pro Solar` (firmware `26.09`) | Detección de defectos de integración y de comportamiento real del firmware (`Session.stop()`, `sport=training`, cadencia real del campo `rr_interval`). | Generalización a otros atletas ($n = 1$), otros relojes o validación de las correcciones aún pendientes de prueba en muñeca. |

### 2.1 Cobertura de la matriz de compilación (`val-sim/warnings.txt`)

La matriz de compilación ejecutada sobre el código integrado (`-w`, modo *release*, niveles de comprobación de tipos `-l 2` y `-l 3`, además de optimizaciones `-O0`, `-O2z` y `-O3p` en `fenix7pro`) obtuvo **cero advertencias de código o tipos Monkey C** en todos los objetivos:

| Objetivo de compilación | Niveles / opciones | Resultado | Advertencias emitidas |
|---|---|---|---|
| `fenix7pro`, `fr245`, `fr955`, `fenix8solar47mm` | `-l 2 -w` y `-l 3 -w` | `BUILD SUCCESSFUL` | `0` |
| `vivoactive5`, `venu2`, `instinct3amoled45mm`, `fr165` | `-l 2 -w` y `-l 3 -w` | `BUILD SUCCESSFUL` | Solo escalado esperado del icono `40×40` al tamaño nativo (`56×56`, `70×70`, `60×60`, `54×54`); `0` de código |
| `fenix7pro` | `-O2z` y `-O3p` | `BUILD SUCCESSFUL` | `0` |
| `fenix7pro` | `-O0` | `BUILD SUCCESSFUL` | Solo aviso esperado de `Rez.Styles` al desactivar optimizaciones; `0` de código |

### 2.2 Cobertura de `tests/verify_project.py`

La ejecución de `python3 -B tests/verify_project.py` supera `57` comprobaciones (`ALL CHECKS PASSED`), agrupadas en:

- **Recursos, localización y *assets* (`23` comprobaciones):** paridad exacta de `193` claves EN/ES, integridad de `@Strings` y `@Properties` (`12` propiedades), correspondencia exacta de campos FIT `0..12` entre `fitcontributions.xml` y `FitRecorder.mc`, iconos PNG (`40×40` y `60×60` en `4` resoluciones AMOLED), imágenes de tienda/documentación (`13` ficheros), presencia de documentación/política de privacidad y coherencia de la versión `1.0.0` entre manifiesto, textos de tienda, privacidad, documentación, web y `CHANGELOG`.
- **Invariantes estáticos y paridad funcional sobre `32` ficheros `.mc` (`14` comprobaciones).** Ausencia de `Toybox.Sensor`, aislamiento de `(:glance)`, puerta `QUALITY_POOR` y descarte FIT, guardado FIT al finalizar medición, orden de evaluación en `QuestionnaireDelegate`, claves EN/ES de `PoorSignal` (`7`), `Interpretation` (`11`) e `Insights`/consistencia (`11`), invariantes de marcador/restauración de Intervals.icu y, para la versión `1.0.0`, tres comprobaciones sobre el cuerpo de las funciones: tope de historial por memoria (`maxRecords`, recorte del arreglo crudo, una sola carga por acción), reglas de interfaz que dependen del tope (Insights no se abre, constancia `7/7`, título de tendencias con los puntos dibujados) y borrado de lecturas (una sola carga, ejecución solo tras confirmación, ausencia de `DELETE`, guarda `MIN_DECISION_MS` contra la doble pulsación de START).
- **Pruebas unitarias sobre espejos Python (`20` comprobaciones).** `ANT+` (desbordamiento de `16` bits, recuperación de Página `4`, huecos y enmascarado `& 0xFF`), `BLE 0x2A37` multi-RR y detección de sensores sin RR, `HrvCalculator` (`rMSSD = 43.36 ms`, `pNN50`, re-semillado tras `4` rechazos, preservación RSA a `6` resp/min, rechazo de pausa compensatoria, guarda de rampa y reinicio tras hueco), `BaselineEngine` (estados, confirmación a dos días, exclusiones `Sick`/`Injury`/`>10%`, mínimo `count7 >= 3`, puntuación relativa, bordes de `rangePos`, `cv7`, media ortostática `60d`), `IntervalsSync`/`HistoryStore` (parseo, *fallback* `-400`/`200` no-`Array`, `404`, fusión incremental, `maxRecords`/`trimStoredToCap`, `saveRecordInto` y recorte de la fusión con `maxRecords()`), `InsightsEngine` (efecto %, exclusiones, consistencia `14d`/`7d` en fronteras de mes/año/bisiesto y reglas de interfaz de la clase de 128 KB) y `DailyRecord.fromResult`.

---

## 3. Validación del filtro de artefactos (`HrvCalculator`)

### 3.1 Algoritmo evaluado y diseño del estudio sintético

El filtro legado de TrueHRV (`LegacyHrvCalc`) utilizaba una mediana móvil de `5` latidos con tolerancia fija igual al umbral configurado (`15%`, `20%` o `25%`), una guarda de salto adyacente fija del `25%` y re-semillado tras `4` rechazos consecutivos. Bajo respiración guiada a `6` resp/min (`0.1 Hz`), la arritmia sinusal respiratoria (RSA) produce oscilaciones legítimas superiores al `15-20%` respecto a la mediana de `5` latidos, causando rechazos masivos de latidos limpios, sesgo en `rMSSD` y clasificaciones falsas de calidad pobre (`QUALITY_POOR`, definida como `validBeats < 20` o `artifactPct > 10%`).

El rediseño implementado en `source/hrv/HrvCalculator.mc` sustituye la ventana de `5` por una ventana deslizante de `11` latidos con búfer preasignado `_sortScratch` (sin asignaciones por latido), manteniendo los límites fisiológicos `[300, 2000]` ms y el re-semillado tras `4` rechazos fisiológicos consecutivos:

| Parámetro (`HrvCalculator.mc`) | Valor | Función en el filtro |
|---|---:|---|
| `WINDOW_SIZE` | `11` | Ventana deslizante de latidos aceptados para mediana y `MAD` (`_winMed` desde `n >= 3`, `_winMad` desde `n >= 5`). |
| `MIN_RR_MS` / `MAX_RR_MS` | `300.0f` / `2000.0f` | Límites fisiológicos duros (`30-200 bpm`). |
| `MAD_WIDEN_MIN_FRAC` | `0.05f` | Compuerta mínima de `madFrac = _winMad / med` para habilitar el ensanchamiento `medTol = min(thr + madScale * madFrac, 0.55)`. Añadida en la versión final (`PATCHED`) tras detectar regresión en baja HRV. |
| `MAX_RSA_DEV` | `0.55f` | Techo duro de desviación respecto a la mediana local en regímenes de RSA elevada. |
| `HIGH_RSA_MAD_FRAC` | `0.08f` | Umbral de `madFrac` que habilita la relajación de continuidad de pendiente (junto con el arranque `winSize < 8`). |
| `TREND_DAMP` / `MAX_SLOPE_JUMP` | `0.65f` / `0.32f` | Predicción lineal amortiguada `pred = prev + 0.65 * (prev - prev2)` y salto máximo permitido a lo largo de una pendiente suave (`jumpCap = min(thr + 0.05, 0.25)`, `predCap = min(thr + 0.05, 0.24)`). |
| Guarda de pausa compensatoria | `0.5 * thr` | Tras un rechazo por latido corto (`rrMs < med * (1 - 0.5 * thr)`), rechaza el rebote largo siguiente si supera `0.5 * thr` sobre `med` o `prev` (con `rrMs > med`). |
| Re-semillado fisiológico | `4` rechazos | Al 4.º rechazo consecutivo dentro de `[300, 2000]` ms vacía `_recentWindow` y acepta sin crear par con latidos previos. |

Se evaluaron dos bancos sintéticos independientes:

1. **Estudio del autor (`tests/hrv_filter_study.py`).** `26` escenarios × `20` ensayos (`120 s`, salvo `3` escenarios de estrés de `60 s` en dominio de frecuencia cardiaca con deriva LF y ruido de `15 ms`), cubriendo respiración guiada a `6` resp/min (`RR = 1000, 1200, 1400 ms`; amplitud RSA `5-30%`), respiración espontánea (`12-14` resp/min) y baja HRV, comparando `LegacyHrvCalc` frente a `RefHrvCalc` (versión final) en umbrales `15%`, `20%` y `25%`.
2. **Estudio adversarial independiente (`gen.py`, `run_study.py`, `mc_port_patched.py`).** Generador independiente con series de `180 s` cuantizadas al tick `1000/1024 ms` (`ANT+`/`BLE`), onda respiratoria asimétrica (`p_in` en `[0.30, 0.45]`), deriva LF de tres componentes (`0.008-0.05 Hz`), modulación lenta de frecuencia y amplitud, ruido gaussiano, transiciones ortostáticas (`6` perfiles de caída: *ease*, *linear*, *smooth*, *delayed*, *twostage*, *overshoot*), escalones/rampas, suspiros y `14` tipos/composiciones de artefactos (`pvc`, `pac`, `missed`, `extra`, `outlier`, `burst` 2-4, `burst4`, `burst6`, `bigeminy`, `gap`, `gap_span`, más variantes *held-out* `pvc_ho`, `pac_ho`, `outlier_ho` con desviaciones moderadas del `15-30%` y combinaciones a `0-2` latidos de un `gap`). Se ejecutaron:
   - **Conjunto principal (`main_groups.txt`).** `84` escenarios en `10` grupos × `100` ensayos = `8,400` ensayos por filtro y umbral.
   - **Réplica re-semillada (`salt_groups.txt`).** Los mismos `84` escenarios × `100` ensayos = `8,400` ensayos con semilla desplazada (`SEEDSALT`).
   - **Conjunto *held-out* (`ho_groups.txt`):** `31` escenarios nuevos en `4` grupos (`12` de prematuros/outliers `15-30%`, `3` de baja HRV con RSA `1-3%`, `5` formas ortostáticas y `11` de artefactos a `<= 2` latidos de un `gap`) × `200` ensayos (`100` base + `100` re-semillados) = `6,200` ensayos por filtro y umbral.

**Definición de *ground truth* y métricas (estudio adversarial):** `truth = rMSSD(clean)` en series limpias, y `truth_art` excluyendo pares que cruzan un `gap` en series contaminadas. Se miden: `clean wrong-rej %` (`fr`: % de latidos limpios rechazados), `clean POOR` (ensayos limpios clasificados `QUALITY_POOR`), `detection %` (`det_ev`: % de eventos artefactuales con todos sus latidos `'A'` rechazados; también `det_beat` por latido), `rMSSD > +10% trials` (`leak10`: ensayos contaminados con sesgo `bias_a > +10%`; `silent10` cuando además no se marcan `POOR`) y `mean |bias| %` (`|bias_a|`). En `report.py`, una diferencia se clasifica como regresión `MATERIAL` cuando supera `0.5 pp` en `fr_mean`/`frn_mean`, `5.0 pp` en `fr_max`/`biasa_max`, `2.0 pp` en `biasc_abs`/`biasa_abs`, `3.0 pp` en `det_ev_mean`/`det_beat_mean`, `1.5` ensayos en `poor_c`/`leak10`/`silent10`, `0.3` latidos en `first10_mean` o `0.5` latidos en `trans_rej_mean`. Por orden de prefijos en `summary3.py`, `LH_burst4` se agrega en `low HRV 10-25ms` (`12` escenarios, `1,200` ensayos), dejando `bursts>=4 (reseed)` con `K_burst4` y `K_burst6` (`2` escenarios, `200` ensayos).

### 3.2 Resultados del estudio del autor (`tests/hrv_filter_study.py`)

En el umbral por defecto (`20%`), la ejecución determinista de `tests/hrv_filter_study.py` confirma la eliminación del problema motivador en respiración guiada a `6` resp/min:

| Escenario (`thr = 20%`) | `GT_rMSSD` (ms) | `CleanRej%` (Legacy a Final) | `CleanBias%` (Legacy a Final) | `ArtTPR%` (Legacy a Final) | `ContamBias%` (Legacy a Final) |
|---|---:|---:|---:|---:|---:|
| `6/min RR=1000 amp=15%` | `66.7` | `27.99%` a `0.00%` | `-0.12%` a `-0.00%` | `80.0%` a `98.5%` | `+7.29%` a `+0.50%` |
| `6/min RR=1200 amp=20%` | `124.9` | `33.82%` a `0.00%` | `-1.25%` a `-0.00%` | `79.3%` a `96.1%` | `+2.32%` a `+0.71%` |
| `6/min RR=1400 amp=25%` | `208.1` | `38.99%` a `0.00%` | `-13.84%` a `-0.00%` | `76.2%` a `91.2%` | `-1.33%` a `+0.87%` |
| `6/min RR=1400 amp=30%` | `247.9` | `44.61%` a `1.06%` | `-19.60%` a `-0.40%` | `68.8%` a `81.9%` | `-13.45%` a `-3.36%` |
| `Spont 14/min RR=1050 amp=12%` | `124.4` | `0.30%` a `0.22%` | `-0.11%` a `-0.03%` | `97.9%` a `96.8%` | `-0.76%` a `+0.70%` |
| `LowHRV RR=800 amp=1.5%` | `12.3` | `0.00%` a `0.00%` | `+0.00%` a `+0.00%` | `99.8%` a `100.0%` | `+3.05%` a `+0.55%` |
| `60s HR-RSA 6/m RR=1350 25%` | `195.8` | `38.34%` a `0.00%` | `-9.75%` a `-0.00%` | `79.1%` a `91.9%` | `-6.84%` a `-0.62%` |

En el desglose por tipo de artefacto en `tests/hrv_filter_study.py` a `20%`, la sensibilidad (`TPR`) mejora en todas las clases: `missed` (`99.3% a 100.0%`), `burst2` (`91.0% a 99.3%`), `burst3` (`87.8% a 95.3%`), `ectopic_comp_full` (`80.5% a 96.7%`), `ectopic_comp_partial` (`72.9% a 92.9%`), `ectopic_premature` (`86.4% a 92.2%`) y `outlier` (`89.1% a 96.7%`). A `15%` y `25%` se observa el mismo patrón (en `6/min RR=1200 amp=20%`, `CleanRej%` pasa de `37.49%` a `0.00%` a `15%`, y de `31.23%` a `0.00%` a `25%`). Dado que este banco comparte autoría con el rediseño, la evaluación independiente se apoya en el estudio adversarial siguiente.

### 3.3 Resultados del estudio adversarial independiente (`legacy` / `previous-NEW` / `PATCHED`)

Cada celda muestra `legacy / previous-NEW / PATCHED` (en aritmética `float32`).

#### Conjunto principal (`84` escenarios × `100` ensayos = `8,400` ensayos, `main_groups.txt`)

**Umbral por defecto `20%`.**

| Grupo | Ensayos | `clean wrong-rej %` | `clean POOR` | `detection %` | `rMSSD > +10%` | `mean \|bias\| %` |
|---|---:|---:|---:|---:|---:|---:|
| `RSA plausible` | `1500` | `4.82 / 0.03 / 0.05` | `266 / 0 / 0` | `85.0 / 83.2 / 86.7` | `243 / 283 / 137` | `6.1 / 6.3 / 3.8` |
| `RSA extreme` | `900` | `37.26 / 18.40 / 18.86` | `825 / 489 / 496` | `69.8 / 71.0 / 71.1` | `11 / 0 / 0` | `29.6 / 19.5 / 19.8` |
| `artifact kinds (mixed)` | `1400` | `2.48 / 0.01 / 0.02` | `135 / 0 / 0` | `77.9 / 76.3 / 79.2` | `286 / 288 / 203` | `14.1 / 13.2 / 9.8` |
| `bursts>=4 (reseed)` | `200` | `2.18 / 0.01 / 0.02` | `15 / 0 / 0` | `7.3 / 5.7 / 5.8` | `87 / 89 / 88` | `50.6 / 51.8 / 51.1` |
| `first 10 beats` | `800` | `2.47 / 0.00 / 0.01` | `71 / 0 / 0` | `67.4 / 65.8 / 66.5` | `52 / 49 / 47` | `4.4 / 4.0 / 3.9` |
| `legit fast changes` | `400` | `2.44 / 0.96 / 1.35` | `0 / 0 / 0` | `88.5 / 83.7 / 87.2` | `2 / 7 / 1` | `4.7 / 3.9 / 4.1` |
| `low HRV 10-25ms` | `1200` | `0.00 / 0.00 / 0.00` | `0 / 0 / 0` | `78.5 / 78.4 / 82.3` | `451 / 478 / 325` | `20.1 / 20.3 / 13.9` |
| `orthostatic` | `700` | `1.95 / 0.07 / 0.22` | `44 / 0 / 0` | `84.8 / 82.1 / 87.0` | `55 / 74 / 38` | `4.3 / 4.4 / 2.9` |
| `post-gap` | `600` | `5.00 / 0.03 / 0.05` | `114 / 0 / 0` | `96.2 / 94.8 / 95.2` | `7 / 0 / 0` | `1.8 / 0.3 / 0.3` |
| `very low HRV 4-9ms` | `700` | `0.00 / 0.00 / 0.00` | `0 / 0 / 0` | `82.1 / 83.4 / 85.9` | `312 / 309 / 245` | `64.4 / 57.8 / 44.2` |

**Umbral estricto `15%`.**

| Grupo | Ensayos | `clean wrong-rej %` | `clean POOR` | `detection %` | `rMSSD > +10%` | `mean \|bias\| %` |
|---|---:|---:|---:|---:|---:|---:|
| `RSA plausible` | `1500` | `9.08 / 0.44 / 0.67` | `430 / 10 / 15` | `88.9 / 91.2 / 92.2` | `145 / 43 / 25` | `4.9 / 2.4 / 2.2` |
| `RSA extreme` | `900` | `47.71 / 29.20 / 30.03` | `900 / 696 / 702` | `69.3 / 75.2 / 75.1` | `13 / 0 / 0` | `35.2 / 29.2 / 29.7` |
| `artifact kinds (mixed)` | `1400` | `5.93 / 0.35 / 0.56` | `289 / 6 / 17` | `83.2 / 83.8 / 84.5` | `183 / 52 / 38` | `8.6 / 3.1 / 3.0` |
| `bursts>=4 (reseed)` | `200` | `5.24 / 0.15 / 0.33` | `40 / 0 / 2` | `6.6 / 7.2 / 7.2` | `90 / 51 / 51` | `50.7 / 18.0 / 18.0` |
| `first 10 beats` | `800` | `5.67 / 0.29 / 0.44` | `151 / 1 / 5` | `71.1 / 70.5 / 70.8` | `46 / 24 / 24` | `4.6 / 2.3 / 2.4` |
| `legit fast changes` | `400` | `5.72 / 1.97 / 2.59` | `72 / 1 / 6` | `93.5 / 92.3 / 93.1` | `1 / 0 / 0` | `6.5 / 5.2 / 5.8` |
| `low HRV 10-25ms` | `1200` | `0.00 / 0.00 / 0.00` | `0 / 0 / 0` | `85.5 / 85.2 / 85.8` | `273 / 90 / 61` | `11.2 / 3.8 / 3.0` |
| `orthostatic` | `700` | `4.89 / 0.37 / 0.73` | `95 / 1 / 1` | `89.1 / 90.6 / 91.9` | `26 / 13 / 8` | `4.6 / 2.4 / 2.5` |
| `post-gap` | `600` | `9.94 / 0.40 / 0.62` | `198 / 2 / 3` | `97.9 / 97.5 / 97.8` | `22 / 0 / 0` | `2.9 / 0.8 / 0.9` |
| `very low HRV 4-9ms` | `700` | `0.00 / 0.00 / 0.00` | `0 / 0 / 0` | `90.1 / 90.2 / 90.3` | `199 / 91 / 87` | `32.7 / 10.9 / 10.3` |

**Umbral relajado `25%`.**

| Grupo | Ensayos | `clean wrong-rej %` | `clean POOR` | `detection %` | `rMSSD > +10%` | `mean \|bias\| %` |
|---|---:|---:|---:|---:|---:|---:|
| `RSA plausible` | `1500` | `2.51 / 0.03 / 0.03` | `129 / 0 / 0` | `77.2 / 80.0 / 81.5` | `444 / 352 / 307` | `10.5 / 8.1 / 7.0` |
| `RSA extreme` | `900` | `30.29 / 17.15 / 17.23` | `722 / 466 / 468` | `67.0 / 68.3 / 68.4` | `13 / 0 / 0` | `25.7 / 19.4 / 19.4` |
| `artifact kinds (mixed)` | `1400` | `0.99 / 0.00 / 0.01` | `56 / 0 / 0` | `69.4 / 72.4 / 73.3` | `436 / 398 / 387` | `31.8 / 26.9 / 26.3` |
| `bursts>=4 (reseed)` | `200` | `0.82 / 0.00 / 0.00` | `6 / 0 / 0` | `6.7 / 4.8 / 4.8` | `85 / 92 / 87` | `48.9 / 51.1 / 50.2` |
| `first 10 beats` | `800` | `1.06 / 0.00 / 0.00` | `34 / 0 / 0` | `61.9 / 63.8 / 64.2` | `69 / 60 / 59` | `6.1 / 5.0 / 4.9` |
| `legit fast changes` | `400` | `1.51 / 0.62 / 0.86` | `0 / 0 / 0` | `80.6 / 81.2 / 83.0` | `9 / 10 / 6` | `4.4 / 3.8 / 3.8` |
| `low HRV 10-25ms` | `1200` | `0.00 / 0.00 / 0.00` | `0 / 0 / 0` | `67.5 / 73.0 / 74.0` | `647 / 605 / 579` | `37.9 / 30.4 / 28.5` |
| `orthostatic` | `700` | `0.66 / 0.03 / 0.09` | `2 / 0 / 0` | `76.2 / 79.2 / 81.2` | `122 / 90 / 75` | `6.5 / 5.1 / 4.6` |
| `post-gap` | `600` | `2.36 / 0.02 / 0.02` | `57 / 0 / 0` | `91.6 / 87.7 / 89.1` | `4 / 1 / 1` | `1.0 / 0.3 / 0.3` |
| `very low HRV 4-9ms` | `700` | `0.00 / 0.00 / 0.00` | `0 / 0 / 0` | `66.6 / 72.0 / 72.9` | `495 / 467 / 461` | `143.5 / 122.3 / 117.8` |

#### Réplica re-semillada a `20%` (`8,400` ensayos con `SEEDSALT`, `salt_groups.txt`)

| Grupo (`salt`, `thr = 20%`) | Ensayos | `clean wrong-rej %` | `clean POOR` | `detection %` | `rMSSD > +10%` | `mean \|bias\| %` |
|---|---:|---:|---:|---:|---:|---:|
| `RSA plausible` | `1500` | `4.82 / 0.04 / 0.06` | `261 / 0 / 0` | `84.8 / 83.5 / 86.7` | `249 / 268 / 147` | `6.1 / 5.9 / 3.7` |
| `artifact kinds (mixed)` | `1400` | `2.16 / 0.01 / 0.03` | `112 / 0 / 0` | `78.2 / 76.1 / 79.4` | `282 / 272 / 181` | `15.0 / 13.8 / 10.0` |
| `low HRV 10-25ms` | `1200` | `0.00 / 0.00 / 0.00` | `0 / 0 / 0` | `79.0 / 78.8 / 82.2` | `451 / 463 / 323` | `19.6 / 19.8 / 13.9` |
| `orthostatic` | `700` | `1.95 / 0.07 / 0.21` | `49 / 0 / 0` | `86.4 / 84.3 / 88.9` | `47 / 70 / 26` | `3.9 / 3.9 / 2.6` |
| `very low HRV 4-9ms` | `700` | `0.00 / 0.00 / 0.00` | `0 / 0 / 0` | `81.4 / 82.7 / 84.8` | `301 / 297 / 243` | `58.9 / 54.5 / 41.5` |

Los diez grupos del conjunto `salt` en los tres umbrales replican con fidelidad el conjunto principal, confirmando que las diferencias no son un artefacto de las semillas elegidas.

#### Conjunto *held-out* (`31` escenarios × `200` ensayos = `6,200` ensayos, `ho_groups.txt`)

| Umbral | Grupo *held-out* | Ensayos | `clean wrong-rej %` | `clean POOR` | `detection %` | `rMSSD > +10%` | `mean \|bias\| %` |
|---:|---|---:|---:|---:|---:|---:|---:|
| `15%` | `HO artifact within 2 beats of gap` | `2200` | `7.48 / 0.41 / 0.64` | `573 / 9 / 25` | `88.3 / 86.5 / 88.6` | `184 / 84 / 43` | `5.3 / 3.0 / 2.3` |
| `15%` | `HO low HRV, RSA 1-3%` | `600` | `0.00 / 0.00 / 0.00` | `0 / 0 / 0` | `95.1 / 86.3 / 95.5` | `254 / 278 / 97` | `15.3 / 16.9 / 6.0` |
| `15%` | `HO orthostatic fall shapes` | `1000` | `2.17 / 0.25 / 0.88` | `2 / 0 / 0` | `91.5 / 91.6 / 92.8` | `20 / 6 / 2` | `3.9 / 2.3 / 2.4` |
| `15%` | `HO premature/outlier 15-30%` | `2400` | `2.25 / 0.26 / 0.41` | `199 / 10 / 24` | `92.4 / 80.7 / 89.6` | `729 / 860 / 393` | `17.0 / 20.7 / 9.4` |
| `20%` | `HO artifact within 2 beats of gap` | `2200` | `3.40 / 0.01 / 0.03` | `286 / 0 / 0` | `77.9 / 72.0 / 75.7` | `275 / 249 / 194` | `9.6 / 8.8 / 7.2` |
| `20%` | `HO low HRV, RSA 1-3%` | `600` | `0.00 / 0.00 / 0.00` | `0 / 0 / 0` | `65.7 / 62.0 / 73.9` | `480 / 488 / 425` | `52.6 / 57.3 / 40.9` |
| `20%` | `HO orthostatic fall shapes` | `1000` | `0.40 / 0.01 / 0.18` | `0 / 0 / 0` | `86.1 / 84.3 / 88.5` | `48 / 64 / 35` | `3.3 / 3.5 / 2.7` |
| `20%` | `HO premature/outlier 15-30%` | `2400` | `0.68 / 0.00 / 0.02` | `50 / 0 / 0` | `60.9 / 49.4 / 61.6` | `1591 / 1769 / 1559` | `76.2 / 83.2 / 67.4` |
| `25%` | `HO artifact within 2 beats of gap` | `2200` | `1.43 / 0.01 / 0.01` | `127 / 0 / 0` | `63.7 / 63.7 / 65.6` | `364 / 307 / 288` | `15.7 / 13.3 / 12.7` |
| `25%` | `HO low HRV, RSA 1-3%` | `600` | `0.00 / 0.00 / 0.00` | `0 / 0 / 0` | `42.1 / 49.1 / 51.9` | `548 / 524 / 520` | `92.9 / 82.8 / 78.7` |
| `25%` | `HO orthostatic fall shapes` | `1000` | `0.05 / 0.00 / 0.03` | `0 / 0 / 0` | `77.7 / 81.6 / 83.2` | `119 / 86 / 70` | `4.7 / 3.9 / 3.6` |
| `25%` | `HO premature/outlier 15-30%` | `2400` | `0.27 / 0.00 / 0.00` | `29 / 0 / 0` | `33.8 / 35.8 / 38.9` | `1806 / 1825 / 1797` | `129.3 / 124.2 / 119.9` |

La evolución entre variantes explica la elección del parámetro `MAD_WIDEN_MIN_FRAC = 0.05`: a `20%`, `previous-NEW` regresionaba claramente respecto a `legacy` en `low HRV 10-25ms` (`rMSSD > +10%`: `451 a 478`), `orthostatic` (`55 a 74`), `RSA plausible` (`243 a 283`) y en *held-out* `HO premature/outlier 15-30%` (detección `60.9% a 49.4%`, fugas `>10%`: `1591 a 1769`) y `HO low HRV, RSA 1-3%` (`65.7% a 62.0%`, `mean |bias|`: `52.6% a 57.3%`). En el estudio exploratorio de variantes (`variants.py` / `summary_var.txt`), elevar la compuerta a `0.08` (`vA`) lograba la misma mejora en baja HRV (`325` fugas a `20%`), pero a `15%` disparaba `clean POOR` en `RSA plausible` de `10` a `132` (`clean wrong-rej %` `0.4% a 2.4%`). Fijar la compuerta en `0.05` (`PATCHED`) mantiene `clean POOR = 15` a `15%` (`0` a `20%`) y revierte por completo la regresión de `previous-NEW`.

### 3.4 Casos en los que el filtro final es peor que `legacy` (y compromiso frente a `previous-NEW`)

Aunque `PATCHED` domina en casi todos los agregados de grupo, el análisis por escenario revela regresiones locales reales:

- **Frente a `legacy` en el conjunto principal (`main_patched_worse_than_legacy.txt`).** `203` métricas por encima de epsilon, `56` de ellas `MATERIAL` en `35` celdas escenario×umbral (en `salt`: `229` filas, `83` materiales en `47` celdas).
- **Frente a `legacy` en *held-out* (`ho_patched_worse_than_legacy.txt`):** `97` métricas, `59` de ellas `MATERIAL` en `23` celdas.
- **Frente a `previous-NEW` (`main_patched_worse_than_new.txt` / `ho_patched_worse_than_new.txt`).** `323` filas (`75` materiales) en `main` y `123` (`32` materiales) en `ho`, casi todas debidas a un leve aumento del rechazo limpio a `15%` y en transiciones rápidas al cerrar el ensanchamiento por MAD cuando `madFrac < 0.05` (p. ej., `ortho_full` a `15%`: `fr_mean` `0.12% a 0.65%`; `legit_step2` a `20%`: `0.83% a 1.38%`), conservando `0` `clean POOR` a `20%` fuera de `RSA extreme`.

La tabla siguiente recoge las regresiones materiales más representativas de `PATCHED` frente a `legacy`:

| Escenario | `thr` | Métrica | `legacy` | `PATCHED` | Delta | Causa mecánica |
|---|---:|---|---:|---:|---:|---|
| `HO_outlier_ho_normal` | `20%` | `det_ev_mean` / `silent10` | `76.47%` / `48` | `63.35%` / `63` | `-13.12 pp` / `+15` | Ensanchamiento MAD activo (`44%` de ensayos en `normal`) acepta outliers `15-30%`. |
| `HO_outlier_ho_mix` | `20%` | `det_ev_mean` / `silent10` | `73.44%` / `80` | `61.80%` / `92` | `-11.64 pp` / `+12` | Mismo efecto de frontera desplazada en bases `normal`/`highrsa`. |
| `HO_pvc_ho_normal` | `15%` / `20%` | `det_ev_mean` | `88.33%` / `57.08%` | `79.17%` / `50.17%` | `-9.17` / `-6.92 pp` | Latidos prematuros `15-30%` bajo tolerancia ampliada. |
| `HO_near_gap_hirsa_pvc_ho` | `20%` | `det_ev_mean` / `silent10` | `49.33%` / `1` | `33.33%` / `7` | `-16.00 pp` / `+6` | Post-`gap` con RSA alta: frontera efectiva `+7.0 pp` sobre el ajuste. |
| `HO_near_gap+burst` | `20%` | `det_ev_mean` | `62.25%` | `55.25%` | `-7.00 pp` | Ráfaga inmediatamente tras hueco sin cadena previa `_prevWasClean`. |
| `HO_outlier_ho_verylow` | `15%` | `biasa_abs` / `silent10` | `13.13%` / `25` | `21.78%` / `37` | `+8.65 pp` / `+12` | Desviaciones limítrofes en arranque (`winSize < 8`) sobre HRV muy baja. |
| `rsa_br15_a15[extreme]` | `20%` | `det_ev_mean` | `84.50%` | `76.33%` | `-8.17 pp` | RSA rápida y amplia mantiene `madFrac >= 0.05` permanentemente. |
| `rsa_br09_a15[plaus]` | `20%` | `det_ev_mean` | `82.17%` | `76.50%` | `-5.67 pp` | RSA plausible fuerte amplía `medTol` y deja pasar parte de ectopias moderadas. |
| `start_pvc` | `20%` | `det_ev_mean` / `biasa_max` | `64.00%` / `30.85%` | `59.00%` / `81.99%` | `-5.00 pp` / `+51.14 pp` | Relajación de arranque (`winSize < 8`) en los primeros `10` latidos. |
| `LATE_K_burst` | `20%` / `25%` | `det_ev_mean` | `58.63%` / `47.07%` | `54.60%` / `42.23%` | `-4.03` / `-4.83 pp` | Ráfagas de `2-4` latidos parcialmente absorbidas por tolerancia ampliada. |

### 3.5 Frontera efectiva de rechazo (`sweep2_report.txt`)

`sweep2.py` inyecta un único latido prematuro (sin pausa compensatoria) con desviación relativa del `10%` al `50%` (paso `1%`, `80` ensayos por configuración) para estimar `d50` (desviación con `50%` de probabilidad de aceptación), `offset = d50 - thr` y `d05` (`5%` de aceptación):

| Posición | Régimen base | `thr` | `d50` (`legacy / prev / PATCHED`) | `offset` (`PATCHED`) | `d05` (`legacy / prev / PATCHED`) | `MAD >= 5%` (`thr=20`) |
|---|---|---:|---:|---:|---:|---:|
| `steady` | `normal` | `15%` | `15.7 / 19.7 / 17.0` | `+2.0 pp` | `22.5 / 25.0 / 25.0` | - |
| `steady` | `normal` | `20%` | `20.5 / 24.8 / 22.2` | `+2.2 pp` | `25.0 / 31.0 / 31.0` | `44%` |
| `steady` | `normal` | `25%` | `23.9 / 25.1 / 24.4` | `-0.6 pp` | `27.3 / 31.5 / 31.5` | - |
| `steady` | `lowhrv` | `15%` | `15.1 / 17.2 / 15.0` | `0.0 pp` | `16.8 / 19.9 / 17.7` | - |
| `steady` | `lowhrv` | `20%` | `20.1 / 22.2 / 20.0` | `0.0 pp` | `21.7 / 24.9 / 22.5` | `0%` |
| `steady` | `lowhrv` | `25%` | `24.6 / 24.9 / 24.6` | `-0.4 pp` | `25.9 / 26.6 / 26.0` | - |
| `steady` | `verylow` | `20%` | `20.0 / 20.9 / 20.0` | `0.0 pp` | `20.9 / 22.5 / 21.0` | `0%` |
| `steady` | `highrsa` | `15%` | `17.0 / 20.5 / 20.4` | `+5.4 pp` | `50.0 / 32.0 / 31.0` | - |
| `steady` | `highrsa` | `20%` | `20.6 / 25.5 / 25.5` | `+5.5 pp` | `37.0 / 34.7 / 34.7` | `99%` |
| `steady` | `highrsa` | `25%` | `23.3 / 25.6 / 25.6` | `+0.6 pp` | `27.5 / 34.7 / 34.7` | - |
| `start4` | `normal` | `20%` | `19.5 / 23.2 / 23.2` | `+3.2 pp` | `23.7 / 36.0 / 36.0` | `0%` |
| `start4` | `lowhrv` | `20%` | `19.8 / 24.5 / 24.5` | `+4.5 pp` | `21.5 / 27.8 / 27.8` | `0%` |
| `start7` | `normal` | `20%` | `20.2 / 24.8 / 24.0` | `+4.0 pp` | `24.5 / 36.2 / 36.2` | `46%` |
| `gap` | `normal` | `20%` | `20.6 / 24.8 / 23.2` | `+3.2 pp` | `26.7 / 31.0 / 30.7` | `44%` |
| `gap` | `lowhrv` | `20%` | `20.1 / 21.2 / 20.5` | `+0.5 pp` | `21.7 / 24.0 / 22.5` | `0%` |
| `gap` | `highrsa` | `20%` | `20.8 / 27.2 / 27.0` | `+7.0 pp` | `40.0 / 39.0 / 39.0` | `99%` |

En estado estacionario a `20%`, la compuerta `0.05` restituye exactamente la frontera nominal (`20.0%`) en `lowhrv` y `verylow` (`0%` con ensanchamiento activo), recorta el desplazamiento en `normal` de `+4.8` a `+2.2 pp` y preserva `+5.5 pp` en `highrsa`. Sin embargo, en arranque (`start4`/`start7`) y tras un `gap` en `highrsa`, la frontera sigue desplazada entre `+3.2` y `+7.0 pp`.

### 3.6 Oscilación de rechazo alterno (*sawtooth*)

En cambios de nivel sostenidos sobre entrada limpia, la interacción entre `postRejectAnchor` y la ventana de `11` latidos puede producir una alternancia `R-A-R-A-R` (*sawtooth*: tres rechazos separados por exactamente un latido aceptado). En `sawtooth.py` (`29` escenarios × `100` ensayos, `saw1_out.txt`), los totales de ensayos con *sawtooth* en `legacy / prev-NEW / PATCHED` son `13 / 43 / 135` a `15%`, `2 / 10 / 65` a `20%` y `1 / 2 / 19` a `25%`. Su magnitud medida en `saw2_out.txt` es acotada:

| Grupo limpio (`sawtooth2.py`) | `thr` | Filtro | Ensayos con *sawtooth* | Rechazos (media / máx) | `artifact%` (media / máx) | `FAIR` / `POOR` | Sesgo `rMSSD` (media / peor) |
|---|---:|---|---:|---:|---:|---:|---:|
| Escalón/rampa (`legit_step1/2`, `ramp4`) | `15%` | `PATCHED` | `19/300` (`6.3%`) | `4.5 / 12` | `2.7% / 7.9%` | `1 / 0` | `-2.5% / -8.7%` |
| Escalón/rampa (`legit_step1/2`, `ramp4`) | `20%` | `PATCHED` | `38/300` (`12.7%`) | `3.9 / 7` | `2.3% / 4.1%` | `0 / 0` | `-2.1% / -11.2%` |
| Escalón/rampa (`legit_step1/2`, `ramp4`) | `25%` | `PATCHED` | `15/300` (`5.0%`) | `3.7 / 6` | `2.2% / 3.4%` | `0 / 0` | `-3.4% / -10.8%` |
| Caída ortostática (`ortho_*`, `HO_ortho_*`) | `15%` | `PATCHED` | `109/1100` (`9.9%`) | `4.0 / 9` | `1.9% / 3.8%` | `0 / 0` | `+0.5% / -3.4%` |
| Caída ortostática (`ortho_*`, `HO_ortho_*`) | `20%` | `PATCHED` | `25/1100` (`2.3%`) | `3.3 / 5` | `1.6% / 2.3%` | `0 / 0` | `+0.3% / -2.0%` |
| Caída ortostática (`ortho_*`, `HO_ortho_*`) | `25%` | `PATCHED` | `3/1100` (`0.3%`) | `3.0 / 3` | `1.5% / 1.6%` | `0 / 0` | `+0.5% / +1.3%` |

En ningún ensayo de estos grupos con `PATCHED` se alcanza `QUALITY_POOR` (`0` casos) y en el umbral por defecto `20%` tampoco se llega a `FAIR` (`>= 5%` artefactos), frente a `0/1100` en ortostático y `0/300` en escalón/rampa con `legacy` a `20%`.

### 3.7 Fidelidad del espejo Python y paridad bit a bit en simulador

1. **Espejo del repositorio (`RefHrvCalc`) frente al puerto independiente (`compare_mirror2_output.txt`).** Sobre `51,480` ejecuciones stream×umbral (`11,861,064` latidos, integrando escenarios principales, *held-out* y `8,000` secuencias *fuzz*):
   - En `float64` (verificación lógica): **`0`** ejecuciones divergentes, **`0`** decisiones accept/reject distintas y **`0`** diferencias de `rMSSD > 1e-6` relativo (`max rel diff = 0`).
   - En `float32` frente a `RefHrvCalc` (`float64`): `20` ejecuciones divergentes (`0.039%`, todas en `fuzz`), `84` veredictos distintos sobre `11,861,064` latidos (`0.0007%`), `15` ejecuciones con diferencia relativa de `rMSSD > 1e-6` y diferencia relativa máxima de `0.0363` (`3.63%`) cuando un latido cae justo en la frontera de redondeo `float32`.
2. **Código Monkey C real en el simulador Connect IQ (`val-sim/compare_report.txt`).** Compilado con SDK `9.3.0` (`-l 2 -w`) para `fenix7pro` y `fr245`, ejecutando `12` secuencias (`120-400` latidos cada una) × `3` umbrales = `36` ejecuciones por variante y dispositivo:
   - En ambos dispositivos (`fenix7pro` y `fr245`) y para las tres variantes (`new`/final, `prev`, `legacy`): **`216/216`** campos enteros exactos, **`36/36`** cadenas de veredicto latido a latido idénticas, **`36/36`** `rMSSD` impresos idénticos y **`36/36`** representaciones hexadecimales IEEE-754 `float32` de `rMSSD` idénticas bit a bit (`max abs = 0.000e+00`, `rel = 0.000e+00`).
   - Identidad entre dispositivos: **`147/147`** líneas de salida idénticas entre `fenix7pro` y `fr245` en las tres variantes.
   - Contraste `float64` vs simulador (`fenix7pro / new`): `216/216` enteros y `36/36` veredictos coinciden, pero solo `14/36` coinciden bit a bit en `float32-hex` (`max rel = 3.067e-07`), confirmando que el binario Monkey C opera en `float32`.
   - Controles negativos y efecto directo de la compuerta en el simulador (`prev-sim` vs `new-sim` en `fenix7pro`): difieren exactamente `5` de `36` ejecuciones (`28` latidos cambiados en total), concentradas en las dos secuencias diseñadas para cruzar o permanecer bajo `madFrac = 0.05` (`new-port` vs `legacy-sim` difiere en `19/36`):

| Secuencia en simulador (`fenix7pro`) | `thr` | `prev` (válidos/art, `rMSSD`) | `PATCHED` (válidos/art, `rMSSD`) | Latidos cambiados | Cobertura `madFrac < 0.05` (`thr=20`) |
|---|---:|---:|---:|---:|---:|
| `lowhrv_ectopics` | `15%` | `283/17`, `26.290 ms` | `281/19`, `14.586 ms` | `4` | `292/292` llamadas (`min/max 0.003/0.015`) |
| `lowhrv_ectopics` | `20%` | `286/14`, `39.152 ms` | `285/15`, `32.742 ms` | `3` | `292/292` llamadas |
| `midhrv_gate` | `15%` | `376/24`, `56.162 ms` | `368/32`, `49.332 ms` | `10` | `319/393` llamadas (`min/max 0.011/0.084`) |
| `midhrv_gate` | `20%` | `382/18`, `64.896 ms` | `379/21`, `58.141 ms` | `9` | `319/393` llamadas |
| `midhrv_gate` | `25%` | `382/18`, `64.896 ms` | `382/18`, `64.113 ms` | `2` | `319/393` llamadas |

En las secuencias de alta RSA (`paced_clean`, `paced_artifacts`, `highrsa_ectopics`), `0` llamadas caen por debajo de `0.05` (`min/max` `0.053-0.192`), de modo que la compuerta permanece inactiva y no degrada la preservación de RSA. El espejo del repositorio (`RefHrvCalc`, `float64`) coincide con `sim-fenix7pro-new.txt` en `36/36` veredictos, `36/36` `artifactCount` y `36/36` `rMSSD` dentro de `1e-3 ms`.

### 3.8 Coste computacional, memoria y límites honestos

- **Coste por latido en simulador (`compare_report.txt`, `49,305` latidos).** En `fenix7pro`, `0.047 ms/latido` (`legacy`), `0.288 ms/latido` (`prev`) y `0.326 ms/latido` (`new`, `~6.9×` sobre `legacy`); en `fr245`, `0.049`, `0.316` y `0.330 ms/latido` (`~6.7×`). En el ensayo repetido `c_filter_x100` (`39,700` latidos), `7,854 ms` (`legacy`) frente a `46,800 ms` (`new`, `~6.0×`). **Estos tiempos dependen del ordenador anfitrión y no reflejan la CPU del reloj físico**; además, `c_busy_2e7` (`2×10^7` iteraciones) superó el test (`PASS`), demostrando que el simulador no impone el *watchdog* de ejecución real.
- **Huella de memoria en *heap* (`VALMEM` sobre `spont_artifacts`, `397` latidos):**

| Dispositivo y variante | `before` (B) | `afterNew` (B) | `afterFeed` (B) | `afterResult` (B) | Delta `afterNew - before` | Delta total (`afterResult - before`) |
|---|---:|---:|---:|---:|---:|---:|
| `fenix7pro` `legacy` (`375` válidos) | `35,248` | `35,544` | `37,496` | `37,976` | `+296 B` | `+2,728 B` |
| `fenix7pro` `prev` (`376` válidos) | `36,416` | `36,856` | `38,840` | `39,320` | `+440 B` | `+2,904 B` |
| `fenix7pro` `new` (`376` válidos) | `36,424` | `36,864` | `38,848` | `39,328` | `+440 B` | `+2,904 B` |
| `fr245` `legacy` (`375` válidos) | `65,400` | `65,696` | `67,648` | `68,128` | `+296 B` | `+2,728 B` |
| `fr245` `new` (`376` válidos) | `67,112` | `67,552` | `69,536` | `70,016` | `+440 B` | `+2,904 B` |

El coste adicional del filtro rediseñado en *heap* es reducido (`+144 B` al instanciar por `_sortScratch` y campos adicionales, `+176 B` en delta neto de sesión, y `+1,352 B` / `+1,888 B` en huella total del ejecutor de pruebas). El valor `totalMem = 8,383,928 B` reportado por el simulador corresponde al entorno de tests, no al límite físico real de un Forerunner 245 (en la aplicación completa el simulador informa `126784` B para el `fr245`, §5.3; tampoco se ha contrastado con el reloj).

- **Límites honestos del filtro.** (1) solo excluye latidos y rompe pares, sin interpolación; (2) ráfagas de `>= 4` latidos disparan el re-semillado y aceptan el 4.º latido (detección por evento de apenas `4.8-7.2%` en `bursts>=4`); (3) en bigeminia sostenida (`K_bigeminy`), la detección por evento completo es `0.0%`, aunque `100/100` ensayos quedan descartados como `QUALITY_POOR`; (4) en HRV muy baja (`4-9 ms`), un único artefacto no capturado provoca grandes sesgos relativos (`mean |bias| = 44.2%` a `20%`); y (5) **no existe validación aún sobre RR brutos reales frente a ECG/Kubios**.

---

## 4. Validación del motor de preparación (`BaselineEngine`)

`source/hrv/BaselineEngine.mc` excluye de la línea base (mediante `isBaselineEligible`) los registros con `rmssd <= 0`, `artPct > 10%`, `TAG_SICK` o `TAG_INJURY`. Una vez calibrado (`daysCollected >= 4`), aplica confirmación a dos días en las reglas agudas de HRV usando la última medición elegible previa (`priorValid`) siempre que no tenga más de `MAX_CONFIRM_GAP_DAYS = 3` días de antigüedad (`todayRecord.ts - lastPrior.ts <= 3 * 86400`, o `todayRecord.ts <= 0`). Con `effSd = max(sd60d, 0.08)`, `swcLow = mean60d - 0.5 * effSd`, `severeLow = mean60d - 1.0 * effSd`, `lowToday = (todayLn < swcLow)` y `severeToday = (todayLn < severeLow)`, evalúa en orden de prioridad: (1) `TAG_SICK` con `lowToday` o `RHR` alta a `RED`; (2) `confirmedSevere` (`severeToday` y día elegible previo `< severeLow`) con `daysCollected >= 7` (`SEVERE_DROP`) a `RED`; (3) `count7 >= 3` con `baseline7d < swcLow` y `lowToday` (`TREND_DROP`) a `RED`; (4) ortostático con `dHr >= 28` y `lowToday` a `RED`; (5) `TAG_SICK` o `TAG_INJURY` a `AMBER`; (6) `count7 >= 3` y `baseline7d < swcLow` (`TREND_DROP`) a `AMBER`; (7) `severeToday || confirmedLow` (hoy `< severeLow` en un solo día, o hoy y el día elegible previo `< swcLow`; `ACUTE_DROP`) a `AMBER`; (8) `todayRhr > rhrMean60d + 1.5 * max(rhrSd60d, 1.5)` (`ELEVATED_RHR`) a `AMBER`; (9) ortostático `dHr >= 25` a `AMBER`; (10) fatiga `>= 4`, sueño `1..2` y `todayLn < mean60d` a `AMBER`; en otro caso a `GREEN` (un único día moderadamente bajo permanece en `GREEN` con `BaselineStatus.rangePos = -1`, por lo que el resumen sigue indicando "Por debajo del rango normal").

### 4.1 Calibración bajo hipótesis nula ($H_0$: atleta estacionario)

Se ejecutó `research/engine-calibration/h0_false_alarms.py` usando `ref_baseline_evaluate` (`tests/verify_project.py`) sobre un atleta estacionario sin cambio fisiológico real: procesos AR(1) para `ln(rMSSD)` (`mean = 4.0`) y `RHR` (`mean = 52.0 bpm`, `sd_rhr = 1.8 bpm`), `200` días por ensayo, `200` ensayos por configuración, conservando un máximo de `75` registros (como el reloj) y contabilizando los días `31..200`, comparando el motor **antes** de la confirmación (`results/h0_output_before_confirmation.txt`) y **con confirmación a dos días** (`results/h0_output_with_confirmation.txt`):

**Motor previo (reglas agudas de un solo día, `h0_output_before_confirmation.txt`).**

| `sd_ln` | `phi` (AR1) | `skip` (días omitidos) | `GREEN %` | `AMBER %` | `RED %` | Principales motivos no verdes (% de todos los días) |
|---:|---:|---:|---:|---:|---:|---|
| `0.08` | `0.0` | `0.0` | `61.7%` | `21.4%` | `16.9%` | `SEVERE_DROP` `15.1%`, `ACUTE_DROP` `13.6%`, `ELEVATED_RHR` `4.9%`, `TREND_DROP` `4.8%` |
| `0.12` | `0.0` | `0.0` | `60.7%` | `21.1%` | `18.2%` | `SEVERE_DROP` `16.2%`, `ACUTE_DROP` `13.1%`, `TREND_DROP` `5.1%`, `ELEVATED_RHR` `4.8%` |
| `0.12` | `0.3` | `0.0` | `58.2%` | `22.2%` | `19.7%` | `SEVERE_DROP` `16.5%`, `ACUTE_DROP` `11.7%`, `TREND_DROP` `9.1%`, `ELEVATED_RHR` `4.5%` |
| `0.12` | `0.5` | `0.0` | `56.1%` | `22.8%` | `21.2%` | `SEVERE_DROP` `17.1%`, `TREND_DROP` `12.1%`, `ACUTE_DROP` `10.2%`, `ELEVATED_RHR` `4.5%` |
| `0.18` | `0.3` | `0.0` | `58.2%` | `22.2%` | `19.7%` | `SEVERE_DROP` `16.5%`, `ACUTE_DROP` `11.7%`, `TREND_DROP` `9.1%`, `ELEVATED_RHR` `4.5%` |
| `0.12` | `0.3` | `0.3` | `58.1%` | `21.8%` | `20.1%` | `SEVERE_DROP` `16.8%`, `ACUTE_DROP` `11.3%`, `TREND_DROP` `9.3%`, `ELEVATED_RHR` `4.5%` |

**Motor implementado (con confirmación a dos días, `h0_output_with_confirmation.txt`).**

| `sd_ln` | `phi` (AR1) | `skip` (días omitidos) | `GREEN %` | `AMBER %` | `RED %` | Principales motivos no verdes (% de todos los días) |
|---:|---:|---:|---:|---:|---:|---|
| `0.08` | `0.0` | `0.0` | `70.8%` | `23.2%` | `6.0%` | `ACUTE_DROP` `14.7%`, `TREND_DROP` `6.8%`, `ELEVATED_RHR` `5.6%`, `SEVERE_DROP` `2.1%` |
| `0.12` | `0.0` | `0.0` | `69.4%` | `23.9%` | `6.7%` | `ACUTE_DROP` `15.2%`, `TREND_DROP` `7.4%`, `ELEVATED_RHR` `5.5%`, `SEVERE_DROP` `2.4%` |
| `0.12` | `0.3` | `0.0` | `65.5%` | `23.7%` | `10.9%` | `ACUTE_DROP` `12.6%`, `TREND_DROP` `12.1%`, `ELEVATED_RHR` `5.2%`, `SEVERE_DROP` `4.7%` |
| `0.12` | `0.5` | `0.0` | `62.2%` | `23.6%` | `14.2%` | `TREND_DROP` `15.4%`, `ACUTE_DROP` `10.5%`, `SEVERE_DROP` `6.8%`, `ELEVATED_RHR` `5.1%` |
| `0.18` | `0.3` | `0.0` | `65.5%` | `23.7%` | `10.9%` | `ACUTE_DROP` `12.6%`, `TREND_DROP` `12.1%`, `ELEVATED_RHR` `5.2%`, `SEVERE_DROP` `4.7%` |
| `0.12` | `0.3` | `0.3` | `65.5%` | `23.4%` | `11.0%` | `TREND_DROP` `12.9%`, `ACUTE_DROP` `12.3%`, `ELEVATED_RHR` `5.2%`, `SEVERE_DROP` `4.1%` |

Antes de la confirmación, el motor emitía bajo $H_0$ entre **`38.3%` y `43.9%` de días no verdes** (con **`16.9%-21.2%`** de días rojos), dominados por `SEVERE_DROP` (`15.1%-17.1%`) al evaluarse un umbral unilateral de `-1.0 SD` en un solo día. Con la confirmación a dos días, la proporción de días `GREEN` asciende a **`62.2%-70.8%`** (`29.2%-37.8%` no verdes) y los días `RED` descienden a **`6.0%-14.2%`** (`SEVERE_DROP` baja a `2.1%-6.8%`). En el régimen de referencia con ruido de `RHR` (`sd_ln = 0.12, phi = 0.3, skip = 0.0`), se pasa de `58.2%` `GREEN` / `22.2%` `AMBER` / `19.7%` `RED` a **`65.5%` `GREEN` / `23.7%` `AMBER` / `10.9%` `RED`**, recortando casi a la mitad las falsas alertas rojas. Con un `30%` de días omitidos (`skip = 0.3`), el comportamiento permanece estable (`65.5%` `GREEN`, `23.4%` `AMBER`, `11.0%` `RED`), confirmando que el límite `MAX_CONFIRM_GAP_DAYS = 3` tolera huecos moderados sin degradar la calibración.

### 4.2 Compromiso entre falsas alarmas y sensibilidad (`tradeoff_output_*.txt`)

`research/engine-calibration/rule_tradeoff.py` compara el motor completo `V0`, antes en `results/tradeoff_output_before_confirmation.txt` y con confirmación a dos días en `results/tradeoff_output_with_confirmation.txt`, fijando `RHR = 52.0 bpm` para aislar las reglas de HRV y midiendo $H_0$ en días `31..69`, frente a tres alternativas simplificadas con la misma referencia de `60` días y suelo `effSd = 0.08`: `V1` (confirmación de `2` días: `RED` si dos días seguidos `< -1 SD`; `AMBER` si hoy `< -1 SD` o dos días seguidos `< -0.5 SD`), `V2` (media de `7` días frente a `-0.5 / -1.0 SD`) y `V3` (`1` día con umbrales `-1.0 / -1.5 SD`). Se simularon `150` ensayos por celda (`SD(ln) = 0.12`, `phi = 0.3`) con caídas reales de `5` días seguidas de `10` días de recuperación:

| Regla | $H_0$: no-verde (`RED`) | Detección $\le 2$ d (`-0.5 SD`) | Detección $\le 2$ d (`-1.0 SD`) | Detección $\le 2$ d (`-1.5 SD`) | Detección $\le 2$ d (`-2.0 SD`) | Latencia media (`-1.0 SD`) |
|---|---:|---:|---:|---:|---:|---:|
| `V0` previo (sin confirmación, `RHR` fija) | `35.7%` (`18.2%`) | `78.0%` | `91.3%` | `97.3%` | `98.7%` | `1.39 d` |
| **`V0` implementado (con confirmación `2` días, `RHR` fija)** | **`27.5%` (`9.3%`)** | **`62.7%`** | **`80.7%`** | **`93.3%`** | **`98.0%`** | **`1.73 d`** |
| `V1` confirmar `2` días (simplificada) | `21.1%` (`4.4%`) | `58.0%` | `76.7%` | `92.7%` | `98.0%` | `1.90 d` |
| `V2` media `7d` vs banda SWC | `12.7%` (`1.1%`) | `26.7%` | `38.0%` | `45.3%` | `56.7%` | `2.63 d` |
| `V3` umbrales `-1.0 / -1.5 SD`, `1` día | `15.7%` (`6.9%`) | `50.0%` | `73.3%` | `92.0%` | `97.3%` | `1.88 d` |

La diferencia en $H_0$ del motor implementado entre `34.5%` no-verde / `10.9%` `RED` (`h0_output_with_confirmation.txt`, `sd_ln = 0.12, phi = 0.3`) y `27.5%` / `9.3%` (`tradeoff_output_with_confirmation.txt`), al igual que `41.8%` frente a `35.7%` antes de la confirmación, se debe a que el primer experimento incluye variabilidad de `RHR` (`sd_rhr = 1.8 bpm`, que añade `5.2%` de `ELEVATED_RHR` tras la confirmación y `4.5%` antes) y contabiliza `170` días (`31..200`) frente a `39` (`31..69`).

### 4.3 Interpretación, decisión de diseño y fuentes remanentes de falsas alarmas

- **Decisión adoptada (opción B, 2026-11-27).** Tras comparar cuatro opciones (A-D) junto con el enfoque descrito para HRV4Training y Garmin, se eligió e implementó la **opción B (confirmación a dos días)** en `BaselineEngine.mc`. Esta elección reduce las falsas alertas en simulación (`35.7% a 27.5%` no verdes y `18.2% a 9.3%` `RED` sin ruido de `RHR`; `41.8% a 34.5%` y `19.7% a 10.9%` con ruido de `RHR`) manteniendo una sensibilidad en $\le 2$ días del `80.7%` ante caídas de `-1.0 SD` (`93.3%` a `-1.5 SD`, `98.0%` a `-2.0 SD`) a cambio de `+0.34 d` de latencia media (`1.39 d a 1.73 d`). Es una **decisión de diseño justificada por simulación**, no validada todavía sobre datos longitudinales reales.
- **Por qué el motor implementado (`27.5%` / `9.3%`) no alcanza las cifras de `V1` simplificada (`21.1%` / `4.4%`).** A diferencia de `V1`, `BaselineEngine.mc` mantiene activas reglas adicionales que disparan sobre un único punto o sobre una banda estrecha:
  1. **Regla de tendencia de 7 días (`TREND_DROP`).** Evalúa `baseline7d < mean60d - 0.5 * effSd` (pasando a `RED` si hoy también `< swcLow` y a `AMBER` en otro caso). En las simulaciones $H_0$ con confirmación aporta entre **`6.8%` y `15.4%`** (~`7-15%`) de todos los días (`12.1%` con `sd_ln = 0.12, phi = 0.3`). Al dejar de quedar absorbida por el antiguo `SEVERE_DROP` de un día, su peso relativo en las falsas alertas resulta ahora explícito.
  2. **Regla de RHR elevada en un solo día (`ELEVATED_RHR`).** Evalúa `todayRhr > rhrMean60d + 1.5 * effRhrSd` sin confirmación a dos días, aportando entre **`5.1%` y `5.6%`** (~`5%`) de los días en las ejecuciones $H_0$ con ruido de `RHR`.
  Ambas reglas se han conservado sin cambios de forma deliberada y quedan documentadas como las **principales fuentes remanentes de falsas alarmas** y como parámetros abiertos (ancho de banda de tendencia y criterio de `RHR`) para `RQ5`.
- **Contraste con referencias externas (consultadas el 2026-11-27; comportamiento descrito por sus autores, sin inspección de código).**
  - En la guía de usuario de **HRV4Training Pro** (`https://marcoaltini.substack.com/p/hrv4training-pro-user-guide`) y sus notas de cambios (`https://marcoaltini.substack.com/p/whats-new-in-hrv4training`), el consejo diario viene guiado por la línea base de `7` días frente al rango normal; las lecturas aisladas de un día se muestran pero no anulan ese consejo salvo si el usuario etiqueta enfermedad, y el rango normal se describe como la media de `60` días `± 1 SD` en la guía Pro actual (material más antiguo empleaba otra ventana).
  - **Garmin *HRV Status*** (`https://www.garmin.com/en-SG/blog/?p=1191`) compara asimismo una media de `7` días frente al rango típico del usuario.
  - **Diferencia deliberada en TrueHRV.** TrueHRV conserva una reacción en `AMBER` ante un único día muy bajo (`< -1.0 SD`) porque es una aplicación de medición matutina orientada a dar retroalimentación más temprana. La opción D (`V2`, media de `7` días frente a banda SWC, la más cercana al enfoque de HRV4Training) fue descartada para esta versión por su baja sensibilidad simulada en $\le 2$ días (`38.0%`) y su elevada latencia (`2.63 d`).
- **Requisitos para validación real.** La decisión B queda respaldada únicamente por simulación estacionaria AR(1). Validarla sobre datos reales exigirá series longitudinales multi-semana de múltiples atletas con cuantificación independiente de carga externa/interna (sRPE, volumen, intensidad), recuperación percibida y registro verificado de enfermedad, lesión o sobrecarga, evaluando conjuntamente tasa empírica de falsas alarmas en semanas estables, sensibilidad y curvas ROC/PR (véase [`docs/RESEARCH.md`](RESEARCH.md), RQ4-RQ5).

---

## 5. Verificación de integraciones, memoria e interfaz

### 5.1 Sincronización y restauración con Intervals.icu (`IntervalsSync`, `HistoryStore`)

Las pruebas estáticas y unitarias de `tests/verify_project.py` verifican el contrato completo de subida y restauración contra la API *Wellness* de Intervals.icu:

- **Aislamiento de origen y mapeo de campos.** Las subidas incluyen `COMMENT_MARKER = "TrueHRV"` en `comments`, sanean `athleteId` a caracteres alfanuméricos, limitan el lote a `MAX_BATCH = 15` registros y traducen escalas `1-5 <-> 1-4` (`sleepQuality` inversa; `fatigue`/`soreness`/`stress` directa). El importador rechaza entradas sin marcador `TrueHRV` (evitando mezclar HRV nocturna de Garmin), marca `src = "Intervals"` y nunca sobrescribe fechas ya almacenadas en local.
- **Degradación automática ante arrays JSON raíz.** La restauración solicita hasta `75` días en `5` bloques de `15` días (`GET /wellness?oldest=...&newest=...&fields=...`). Si el reloj devuelve `responseCode == -400` o `200` con cuerpo no-`Array` (fallo documentado en dispositivos Connect IQ ante respuestas JSON cuya raíz es un array), `IntervalsSync.onRestoreResponse` conmuta automáticamente al modo día a día (`GET /wellness/{yyyy-MM-dd}`, que devuelve un objeto JSON), omitiendo respuestas `404` y fechas ya presentes en el reloj.
- **Fusión incremental (`HistoryStore.mergeImportedRecords`).** Únicamente invoca `BaselineEngine.evaluate` sobre las fechas recién añadidas (`addedDates`) mientras construye el prefijo cronológico `prefix`, eliminando la re-evaluación cuadrática en cada bloque ($O(\mathrm{chunks} \times n^2)$) que generaba riesgo de *watchdog*.
- **Limitación.** Esta lógica está verificada mediante invariantes estáticos y pruebas unitarias en Python, pero **no ha sido probada todavía de extremo a extremo contra la API real de Intervals.icu desde un reloj físico en el camino `-400`**.

### 5.2 Comportamiento FIT en dispositivo real (piloto de sujeto único, $n = 1$)

Se decodificaron y analizaron `4` actividades FIT reales grabadas el `2026-11-27` con TrueHRV en el reloj Garmin `fenix 7 Pro Solar` (firmware `26.09`) del propio autor usando una banda pectoral externa (archivadas en `research/real-data/fit/`; ver `research/real-data/fit/README.md`).

> **Aviso de privacidad.** Estas `4` grabaciones FIT son **datos personales de salud** del autor y contienen metadatos identificativos del dispositivo (incluyendo su número de serie). El repositorio debe mantenerse **privado**; si alguna vez se publicara, es obligatorio eliminar `research/real-data/fit/` y reescribir el historial de git previamente. Cualquier uso en la memoria de tesis deberá anonimizarse.

| Grabación piloto (`fenix 7 Pro`, fw `26.09`) | Duración efectiva (~último cambio RR) | Duración FIT (`total_elapsed_time`) | `rMSSD` reportada (ms) | Artefactos reportados | `rMSSD` recalculada desde FIT (ms) | Diferencia |
|---|---:|---:|---:|---:|---:|---:|
| Sesión 1 (`25212234499`) | `~58 s` (`45` muestras válidas) | `137.1 s` (`137 s`) | `120.5` | `2.2%` | `121.3` | `+0.62%` |
| Sesión 2 (`25212259565`) | `~58 s` (`48` muestras válidas) | `100.2 s` (`100 s`) | `84.2` | `0.0%` | `82.5` | `-2.09%` |
| Sesión 3 (`25212288866`) | `~118 s` (`92` antes de cola; `105` válidas) | `233.7 s` (`234 s`) | `79.6` | `4.2%` | `80.7` | `+1.31%` |
| Sesión 4 (`25212337691`) | `~118 s` (`86` muestras válidas) | `244.3 s` (`244 s`) | `113.2` | `4.4%` | `115.3` | `+1.84%` |

Esta inspección en hardware real reveló tres hallazgos críticos que no aparecieron en el simulador:

1. **`Session.stop()` no detuvo el temporizador de sesión en el dispositivo.** Los cuatro archivos registran un único evento `timer` `start` (`event=0, event_type=0`) en `t = 0` y un único `stop_all` (`event=0, event_type=4`) al concluir el check-in (`137, 100, 234, 244 s`). El tiempo total quedó inflado por el cuestionario subjetivo, la gráfica de Garmin Connect presentó largos tramos planos y, en la Sesión 3 (`25212288866`, `106` registros totales con `1` valor ausente en `t = 0`), tras un hueco de `97 s` (`t = 118..215 s`), el reloj grabó una cola de `13` registros entre `t = 215` y `t = 231 s` (`16 s` de cola; `14` valores consecutivos idénticos incluyendo `t = 118 s`) repitiendo el último valor de `rr_interval`.
2. **Reescritura del tipo de deporte por el reloj.** Aunque `FitRecorder.mc` solicita `Activity.SPORT_GENERIC` y `Activity.SUB_SPORT_GENERIC`, el reloj escribió `sport = 10` (`training`) y `sub_sport = 0` (`generic`), que Garmin Connect muestra como *Strength Training*.
3. **Los intervalos RR brutos no pueden recuperarse del FIT.** Aunque el recálculo de `rMSSD` sobre el flujo almacenado antes de la congelación coincidió dentro de `~1-3%` (`-2.09%` a `+1.84%`) con la `rMSSD` reportada, **el archivo FIT no contiene RR brutos**. En `MeasureView.mc`, `_fitRecorder.recordBeat(rrMs)` solo se llama dentro de `if (_supineCalc.addBeat(rrMs))` (solo latidos aceptados), y el campo `8` (`rr_interval`, `MESG_TYPE_RECORD`) se persiste a cadencia de registro (~`1 Hz`), omitiendo todos los latidos rechazados y perdiendo resolución latido a latido cuando la frecuencia cardiaca supera `60 bpm`.

**Corrección adoptada y estado.** El commit integrado (`d83d6b2`) finaliza y guarda el archivo FIT en `MeasureView.finishMeasurement` justo al terminar la medición (tras el filtro `QUALITY_POOR` y antes de abrir `QuestionnaireView`), almacenando en el campo FIT `7` (`readiness`) la evaluación provisional sin etiquetas mientras el historial local, `SummaryView` e Intervals.icu guardan la evaluación final con cuestionario y etiquetas. **La confirmación en dispositivo real de esta corrección está pendiente.**


### 5.3 Memoria en relojes de la clase de 128 KB (simulador, `fr245`)

Esta subsección y las tres siguientes (§5.4-§5.6) documentan la verificación de la versión `1.0.0` en relojes de memoria reducida. **Alcance.** Toda la evidencia procede del simulador de Connect IQ (sobre todo con un `fr245`), de un único autor y de historiales sintéticos sembrados en el almacenamiento. **No se probó en ningún reloj físico ni en pantallas táctiles.** Las cifras describen el simulador, no garantizan el comportamiento del reloj.

**Hallazgo previo a la corrección.** La compilación beta privada `1.0.2` y `main` antes de la corrección ya agotaban la memoria (*Out Of Memory*) en el `fr245` cuando había `23` registros guardados (con `22` sobrevivía); el fallo ya existía y no lo introdujo el código de esta versión. Al pulsar START la app usaba unos `80.3 KB` y quedaban unos `46.4 KB` libres. `HistoryStore.loadAll()` materializa el arreglo completo de `Storage` y después un `DailyRecord` por elemento (con dos `String`), con un coste transitorio de unos `580-640 B` por registro en el pico (objetos más el arreglo crudo), y el flujo del cuestionario cargaba el historial dos veces a la vez.

**Clases de memoria de aplicación** (`System.getSystemStats().totalMemory`, sondas en el simulador). Solo la primera fila queda por debajo de `LOW_MEMORY_BYTES = 262144`:

| Dispositivos (simulador) | `totalMemory` (B) | `maxRecords()` resultante |
|---|---:|---:|
| `fr245`, `fenix6`, `fenix6s`, `enduro` | `126784` | `7` |
| `fr255` | `519872` | `75` |
| `fenix7pro`, `instinct3amoled45mm`, `venu3`, `vivoactive5` | `781880` | `75` |
| `fenix6pro`, `fr245m` | `1306040` | `75` |

**Diseño de la medición y selección del tope.** El tope de la clase de 128 KB se eligió midiendo la memoria libre mínima en la ruta más pesada (la ortostática; la matutina se midió también), con la compilación de depuración y el *driver* de pruebas conectado, y exigiendo al menos `6 KB` libres. El *driver* y las sondas consumen memoria propia, de modo que es el caso más desfavorable (véase `docs/ARCHITECTURE.md` §5). Memoria libre mínima por tope de historial probado:

| Tope (registros) | Libre mínimo, ruta matutina (B) | Libre mínimo, ruta ortostática (B) | ¿≥ 6 KB en la ortostática? |
|---:|---:|---:|---|
| `6` | `8040` | `6832` | sí |
| **`7` (elegido)** | `7536` | `6320` | sí |
| `8` | `6904` | `5696` | no |
| `9` | `6328` | `5120` | no |
| `10` | `5728` | `4520` | no |

`7` es el mayor tope probado que cumple el criterio. El recorte de los datos antiguos se hace con `HistoryStore.prepareAtStart()` desde `TrueHrvApp.getInitialView()` y no desde `onStart()`, porque `onStart()` también se ejecuta en el proceso del *glance*, donde `HistoryStore` no existe; la clave y el formato de almacenamiento no cambian, así que no hay migración.

**Matriz de verificación, tal como se midió** (simulador; `fr245` salvo indicación):

| Comprobación | Compilación | Resultado |
|---|---|---|
| Registros guardados que soporta la compilación beta `1.0.2` | beta privada | `22` sobreviven; con `23`, *Out Of Memory* |
| Memoria libre mínima con el tope `7`, ruta ortostática / matutina | depuración + *driver* | `6320 B` / `7536 B` (criterio ≥ 6 KB) |
| Sesión de estrés de `4` arranques | depuración instrumentada | antes de la corrección de fugas: *Out Of Memory*; después: completa, con libre mínimo `12160 B` (`0` registros), `10592 B` (`2`) y `9008 B` (`7`) |
| Libre mínimo con `7` registros, antes y después de la corrección de fugas (§5.4) | publicación | `12136 B` a `22984 B` |
| Memoria en uso al arrancar tras el ajuste de interfaz (§5.5) | depuración / publicación | `96392 B` a `96888 B` / `82592 B` a `83112 B` |
| Libre mínimo en la ruta más pesada con el borrado de lecturas (§5.6), matutina / ortostática | publicación (`fr245`) | `19856 B` / `18584 B` |
| Ídem | publicación (`enduro`) | `19824 B` / `18552 B` |
| Ídem, con *driver* | depuración (`fr245`) | `5304 B` / `4032 B` (criterio ≥ `2000 B`) |

**Consecuencias funcionales en esta clase de relojes** (por diseño, no son defectos): la ventana de referencia de `60` días se construye con como máximo `7` días y es más ruidosa (`docs/METHODS.md` §4.2); la pantalla de *Insights*, que necesita `13` registros, no puede llenarse y no se abre; la línea de constancia de la pantalla de inicio muestra los días de los últimos `7` sobre `7`; y el título de tendencias indica el número de puntos dibujados. **No se ha cuantificado** cómo cambia la tasa de falsas alarmas del motor de preparación con `7` días de referencia: la calibración bajo $H_0$ de §4 se ejecutó con hasta `75` registros.

**Caso conocido sin resolver.** Una compilación de **depuración** (no la de publicación) con `75` registros guardados por una versión anterior sigue agotando la memoria dentro de `trimStoredToCap` en esta clase de relojes; la compilación de publicación no falla, y la compilación beta `1.0.2` no pudo almacenar más de `22` registros en ellos.

### 5.4 Fuga de memoria por intento de medición

**Hallazgo.** Cada intento de medición dejaba memoria en uso hasta cerrar la app. `MeasureView` y `SensorManager` se referencian mutuamente y el recuento de referencias de Monkey C no libera un ciclo, de modo que permanecían vivos la vista, ambas `HrvCalculator`, el `FitRecorder` y los receptores; un segundo ciclo unía `SummaryView` con `IntervalsSync` a través del *callback* de subida. Una sesión de estrés de `4` arranques en el `fr245` (depuración instrumentada) agotaba la memoria.

**Método de prueba.** La causa se demostró por experimento de anulación de referencias: se rompió cada referencia por separado y se volvió a medir en el simulador la memoria retenida por intento; la retención desaparece al romper cada ciclo. Memoria retenida por intento:

| Intento | Antes (B) | Después (B) |
|---|---:|---:|
| Cancelar mientras busca sensor | `1832` (el primero: `2496`) | `0` |
| Cancelar mientras graba | `3128` | `0` |
| Señal pobre y "Repetir" | `3256` | `0` |
| Medición matutina completada | `3352` (la primera: `4064`) | `0` |
| Subida a Intervals.icu (adicional) | `+1936` | `0` |

**Corrección.** `SensorManager.dispose()` detiene las radios y suelta su delegado; `MeasureView` lo llama al terminar o cancelar la medición y no en `onHide`, para que la recuperación del estado de búsqueda tras el diálogo del sistema siga igual. `IntervalsSync` pone `_callback = null` tras copiarlo y antes de invocarlo. Queda un residuo único de `888 B` (el delegado de `BluetoothLowEnergy`, hasta el siguiente arranque). El resultado de la sesión de estrés y del libre mínimo en publicación figura en la matriz de §5.3.

**Límites.** Es una medición de simulador. No se ejerció la ruta en la que `Communications.makeWebRequest` lanza una excepción: en ella `startUpload` devuelve `false` sin soltar el *callback* (`source/export/IntervalsSync.mc`, bloque `catch` de `startUpload`).

### 5.5 Pasada de QA visual en tres tamaños de pantalla

**Alcance.** `331` capturas del simulador sobre `fr245` (`240 px`), `fenix7pro` (`260 px`) y `venu3` (`454 px`), en inglés y en español. Se renderizaron las clases de vista reales con almacenamiento sintético y se recorrieron los flujos de la app; los flujos completos se condujeron en inglés y el español se capturó con las cadenas de `resources-spa` en las vistas reales. Un detector sobre las capturas no halló ninguna pantalla blanca de fallo `IQ!`.

**Antes y después.** Antes del ajuste, `31` textos incumplían un margen de `4 px` frente a la cuerda del círculo, con `7` defectos de gravedad alta (la mayoría en `venu3`): textos recortados por el bisel o tocando el anillo. Tras acortar cadenas (EN/ES) y ajustar fracciones de maquetación, `28` de esos `31` textos cumplen el margen. En pantallas de `400 px` o más la cabecera de inicio muestra solo el protocolo, las filas de historial y ortostático usan todo el ancho, la línea de sincronización ocupa dos líneas y los puntos de página son mayores. El coste en memoria en el `fr245` es de unos `0.5 KB` al arrancar (`96392 B` a `96888 B` en depuración; `82592 B` a `83112 B` en publicación).

**Defectos que se dejaron.** Las filas del historial con ortostático, etiquetas, sincronizado y valores de tres cifras en ambos números pueden seguir tocándose en el `venu3`, y la insignia del sensor de la pantalla de medición toca el anillo allí; ambos se dejaron como estaban.

**No cubierto.** Otros tamaños de pantalla (`360`, `390`, `416 px`, `fr255`, etc.), los estados de la pantalla de medición en español (estabilización, guía respiratoria, error sin RR, aviso de cancelar), el *glance*, y el renderizado y suavizado en el reloj real. Faltan las capturas de `instinct3amoled45mm`. Las fixtures son sintéticas y algo más duras que los datos reales (p. ej. valores de tres cifras).

### 5.6 Revisión y verificación del borrado de lecturas

**Función.** El borrado solo existe en la pantalla de historial: START (o un toque sobre la fila seleccionada) borra una lectura y MENU las borra todas, cada vez tras una confirmación del sistema cuyo texto indica "del reloj" (`docs/METHODS.md` §6.1 y §6.3). Solo elimina la copia del reloj: la entrada de Intervals.icu y la actividad FIT de Garmin Connect permanecen, y "Restaurar desde Intervals" devuelve un día ya subido porque solo omite las fechas presentes localmente. `markSynced(date, ts)` marca únicamente el registro exacto subido.

**Revisión independiente.** Veredicto: **cambios requeridos**. Bloqueante: la función consumía el margen de memoria medido para la clase de 128 KB (código y datos añadidos al arrancar), y la ruta de borrado llegaba a mantener varias copias del historial a la vez. Hallazgos mayores: el historial se cargaba dos veces al abrir la vista, y un día subido y borrado reaparece con la restauración (comportamiento que debía documentarse). Menores: tras borrar solo se recalculaba el consejo y no la puntuación del último registro, y las pruebas copiaban la lógica en Python en lugar de comprobar el código real. Se corrigió: el borrado se limitó a la pantalla de historial, `deleteRecordFrom` trabaja sobre el historial ya cargado y recalcula consejo y puntuación del último registro, `HistoryView` carga una sola vez, y las pruebas comprueban el cuerpo de las funciones.

**Criterio de tamaño y criterios medidos.** El código y los datos añadidos por la función en la compilación de publicación del `fr245` son `+3411 B` respecto a `main` sin ella. **La puerta estática de `3000 B` propuesta en la revisión no se cumplió.** Sí se cumplieron los criterios medidos: memoria libre mínima en la ruta más pesada de `19856 B` (matutina) y `18584 B` (ortostática) en publicación en el `fr245` (`19824 B` / `18552 B` en el `enduro`), y de `5304 B` / `4032 B` en depuración con el *driver* frente a un criterio de `2000 B`. El uso de memoria al arrancar en publicación pasó de `83112 B` a `86584 B`. El margen en la ruta ortostática con *driver* es menor que en la selección del tope (`6320 B`, §5.3); son campañas de medida distintas y no estrictamente comparables.

**Hallazgo de la doble pulsación de START.** En los relojes con botones el diálogo de confirmación del sistema no tiene opción resaltada y START significa "Sí", pero START es también lo que abre el diálogo: dos pulsaciones de START separadas por unos `0.3-0.5 s` borraban la lectura sin que el usuario decidiera. `ConfirmActionDelegate` registra el instante de creación e ignora un "Sí" recibido antes de `MIN_DECISION_MS = 700` ms. Verificado en el simulador del `fr245` con clics reales: START a `0.3 s` y a `0.5 s` se ignora, un START deliberado a `1.5-2 s` borra, y BACK cancela. Una comprobación estática de `tests/verify_project.py` mantiene la guarda (`tests/verify_project.py:1024-1026`). El umbral de `700 ms` es una heurística: una segunda pulsación más lenta se interpreta como decisión, y no se probó en relojes físicos.

---

## 6. Proceso de desarrollo asistido por IA con verificación independiente

El desarrollo combinó implementación asistida por modelos de lenguaje con separación estricta de roles y puertas automáticas de integración:

- **Supervisión de implementación.** Cada cambio delegado se revisó íntegramente *diff* a *diff*, se compiló con política de cero advertencias nuevas (`-w`) y se validó con `tests/verify_project.py` antes de integrarlo.
- **Verificación independiente a ciegas.** Un segundo agente reimplementó `HrvCalculator.mc` línea a línea directamente desde el fuente Monkey C, sin ver el generador del autor ni `RefHrvCalc`, construyó el banco sintético adversarial (`84` escenarios + `31` *held-out*) y ejecutó el binario real en el simulador Connect IQ.

### Defectos y riesgos detectados por el proceso (incluyendo correcciones de errores propios)

| Hallazgo / defecto | Capa que lo detectó | Acción correctora aplicada |
|---|---|---|
| Rechazo elevado de latidos limpios y sesgo de `rMSSD` bajo respiración guiada a `6` resp/min en el filtro legado de `5` latidos | Estudio del filtro (`tests/hrv_filter_study.py`) y estudio adversarial | Rediseño a ventana de `11` latidos + MAD + tendencia amortiguada + guarda de pausa compensatoria |
| Regresión del primer rediseño (`previous-NEW`) a `20%` en baja HRV, ortostático y artefactos `15-30%` por ensanchar tolerancia cuando `MAD/mediana` era minúsculo | Estudio adversarial independiente (`main`, `sweep2`) | Incorporación de la compuerta `MAD_WIDEN_MIN_FRAC = 0.05` y revalidación en *held-out* (`6,200` ensayos) y simulador |
| Restauración de Intervals.icu suponía respuesta JSON de array raíz, poco fiable en dispositivos Connect IQ (errores `-400` documentados) | Revisión de integración y diseño defensivo | Adición de *fallback* automático día a día (`GET /wellness/{fecha}`) ante `-400` o `200` no-`Array` |
| `HistoryStore.mergeImportedRecords` re-evaluaba todos los registros restaurados en cada bloque ($O(\mathrm{chunks} \times n^2)$, riesgo de *watchdog*) | Revisión de código y análisis de complejidad | Reducción a evaluar únicamente las fechas nuevas (`addedDates`) preservando el prefijo cronológico |
| Refactorización efectuada por el propio supervisor introdujo advertencias de tipos del compilador y rompió una prueba estática | Compilador (`-l 2 -w`) y `tests/verify_project.py` | Reversión inmediata de la refactorización; demuestra aplicación simétrica de los controles automáticos |
| Afirmación errónea del propio supervisor de que los RR brutos "se guardaban en el FIT" | Auditoría de `MeasureView.mc`, `FitRecorder.mc` y decodificación de FIT reales | Corrección documental y constatación de que el FIT solo contiene latidos aceptados a cadencia de registro (~`1 Hz`) |
| *Out Of Memory* del `fr245` con `23` registros guardados, ya presente en la compilación beta privada `1.0.2` (§5.3) | Ejecución en simulador con el historial sembrado | Tope `maxRecords()` (`7` en la clase de 128 KB), recorte del arreglo crudo al arrancar y carga única del historial por acción |
| Fuga de memoria por intento de medición: ciclos entre `MeasureView` y `SensorManager` y entre `SummaryView` e `IntervalsSync` (§5.4) | Medición de memoria por intento y experimento de anulación de referencias en simulador | `SensorManager.dispose()` y `_callback = null` tras copiarlo |
| Borrado de lecturas: consumía el margen de memoria de la clase de 128 KB, cargaba el historial varias veces y un START repetido borraba sin decisión (§5.6) | Revisión independiente del *diff* y pruebas con clics reales en simulador | Borrado solo en el historial, `deleteRecordFrom` sobre el historial ya cargado y guarda `MIN_DECISION_MS = 700` |

### Qué **no** detectó el proceso antes de disponer de datos reales

Ninguna de las seis capas automatizadas (estática, espejos, compilación, puerto `float32`, simulador ni banco adversarial) detectó que el firmware `26.09` del `fenix 7 Pro` ignora `Session.stop()` mientras la sesión sigue abierta durante el check-in, genera una cola de registros repetidos en el FIT ni escribe `sport = 10` (`training`) al solicitar `SPORT_GENERIC`. La verificación automatizada elimina eficazmente errores algorítmicos y regresiones, pero **no sustituye la prueba en hardware real**.

---

## 7. Amenazas a la validez

- **Validez de constructo.** La `rMSSD` sobre series sintéticas valida el comportamiento del filtro, no la relación entre la señal medida y la actividad vagal real. Además, TrueHRV excluye latidos artefactuales sin interpolar, frente a referencias de laboratorio que suelen interpolar la serie RR. Por último, recalcular `rMSSD` desde el campo `rr_interval` del FIT no constituye una validación independiente de RR brutos al estar prefiltrado y muestreado a ~`1 Hz`.
- **Validez interna.** Los espejos Python de `BaselineEngine`, `IntervalsSync`, `HistoryStore` e `InsightsEngine` en `tests/verify_project.py` no han sido contrastados aún con reimplementación independiente ni ejecución bit a bit en simulador (a diferencia de `HrvCalculator`). En aritmética `float32`, `20` de `51,480` ejecuciones *fuzz* divergieron frente a `float64` (`max rel diff = 3.63%`) por cruces exactos de frontera. Asimismo, el simulador Connect IQ no reproduce tiempos reales de CPU, no aplica el *watchdog* de ejecución (confirmado con `c_busy_2e7`) y expone un `totalMem` artificial de `8,383,928 B` en modo pruebas. Las cifras de memoria, fuga y recorte de §5.3-§5.6 son del simulador, de un único autor y de historiales sintéticos; los ejecutores de pruebas que las produjeron no están empaquetados en `research/` (§9), de modo que solo las comprobaciones estáticas y los espejos de `tests/verify_project.py` son reproducibles desde el repositorio.
- **Validez externa.** Los generadores sintéticos no capturan toda la diversidad de artefactos reales (deslizamiento de banda, contacto seco, ruido electromagnético, arritmias complejas o respiración irregular). El piloto real corresponde a un único atleta ($n = 1$, `4` mañanas) en un único reloj y firmware (`fenix 7 Pro Solar`, `26.09`), no extrapolable a otros usuarios ni a las `94` familias de dispositivos de `manifest.xml`. La verificación de memoria de la clase de 128 KB se hizo sobre un modelo de esa clase en el simulador (el `fr245`, y el `enduro` para el borrado), no sobre relojes reales, y la revisión visual cubrió tres tamaños de pantalla. La calibración de `BaselineEngine` asume un proceso AR(1) gaussiano estacionario que simplifica la fisiología longitudinal real.
- **Validez de conclusión.** Los recuentos de regresiones dependen de los umbrales operativos definidos (`MATERIAL`, `leak10`) y de `100-200` ensayos por escenario (estables en promedios, como confirma la réplica `salt`, pero sensibles en máximos extremos). En `InsightsEngine`, evaluar `7` etiquetas desde `nTagged >= 3` conlleva alto riesgo de varianza muestral, confusión y falsos descubrimientos por multiplicidad.

---

## 8. Reproducibilidad

Las pruebas integradas en el repositorio se ejecutan desde la raíz del proyecto sin generar ficheros `.pyc`:

```bash
# 1. Verificación estática, paridad EN/ES, assets y pruebas unitarias (57 comprobaciones)
python3 -B tests/verify_project.py

# 2. Estudio empírico del filtro del autor (26 escenarios x 20 ensayos, Legacy vs Final)
python3 -B tests/hrv_filter_study.py

# 3. Compilación de verificación (requiere Connect IQ SDK y developer_key.der local)
./scripts/build.sh fenix7pro
./scripts/build.sh fr245
./scripts/build.sh --export
```

Los artefactos experimentales complementarios se organizan bajo el directorio `research/`: el estudio adversarial independiente del filtro (`84` escenarios + réplica `SEEDSALT` + `31` *held-out* + `sweep2` + *sawtooth* + contraste `float32`/`float64`), el ejecutor de pruebas del Monkey C real en el simulador Connect IQ (`SDK 9.3.0`, `fenix7pro` y `fr245`), la calibración $H_0$ y el compromiso de reglas de `BaselineEngine`, y las `4` grabaciones FIT piloto del autor (`research/real-data/fit/`). Para las rutas exactas, dependencias y comandos de ejecución de cada experimento de investigación, consúltese `research/README.md`.

---

## 9. Resultados pendientes y aspectos no verificados

| Elemento pendiente | Estado actual | Qué se requiere para cerrarlo |
|---|---|---|
| **Watch Sensor en ambos protocolos y todas las fases** | Implementado; las pruebas unitarias cubren adquisición, separación de fases, descarte de una fase sin suficientes latidos y el atajo de selección. **La verificación en relojes físicos sigue pendiente.** | En relojes representativos, probar Watch Sensor elegido en Ajustes y el atajo tras búsqueda directa, antes del primer latido grabado. Completar Morning HRV y las fases supino, transición de `15 s` y de pie; comprobar resultados válidos, rechazo de señal pobre, historial y baseline `WATCH` separado, FIT (campo 17 = 4 y campos ortostáticos 9-12) y sincronización Intervals.icu con nota `Sensor: WATCH`. Repetir en las familias de dispositivo admitidas. |
| **Guardado FIT al finalizar medición (`commit d83d6b2`)** | Implementado y verificado estáticamente (`tests/verify_project.py`); **la confirmación en dispositivo real está pendiente** (sin probar en reloj real) | Grabar nuevas sesiones matutinas y ortostáticas en reloj físico y verificar que `total_elapsed_time` coincide con la medición (~`60/120 s`), sin cola de RR repetidos. |
| **Perfil deportivo FIT (`SPORT_GENERIC` a `sport=10` *training*)** | Observado en `fenix 7 Pro` fw `26.09`; sin resolver | Comprobar el comportamiento en otros modelos/firmwares y evaluar alternativas de `sport`/`subSport` que eviten la etiqueta *Strength Training* en Garmin Connect. |
| **Validación del filtro sobre RR brutos reales** | No iniciada (el FIT actual no guarda RR brutos) | Captura simultánea con referencia ECG/Kubios o registro de RR brutos + banderas de rechazo (ver `docs/RESEARCH.md`, RQ1 y §4.3). |
| **Protocolo ortostático en dispositivo real** | Verificado solo en pruebas unitarias y código | Ejecución real en muñeca (supino, luego `15 s` de transición, luego bipedestación), comprobando `addLap()`, `peakStandHr`, `orthoDeltaHr` y campos FIT `9..12`. |
| **CPU, *watchdog* y *heap* en hardware de baja memoria (`fr245`)** | Solo medido en simulador (que no impone *watchdog* ni memoria real); no consta una medida de memoria de la restauración de `75` días en la clase de 128 KB | Pruebas de carga en un `fr245` (o equivalente `API 3.2`) físico durante sesiones de `180 s`, test ortostático y restauración completa de `75` días. |
| **Restauración real de Intervals.icu (incluido *fallback* `-400`)** | Verificada solo en pruebas unitarias/estáticas | Prueba de extremo a extremo contra la API real de Intervals.icu desde reloj físico (modo bloque de `15` días y degradación día a día). |
| **Memoria de la clase de 128 KB: tope de `7` registros, fuga por medición y borrado de lecturas (§5.3-§5.6)** | Medida **solo en el simulador** (`fr245`; `enduro` para el borrado), por un único autor y con historiales sintéticos. **Nada se probó en un reloj físico ni en pantallas táctiles.** | Repetir la matriz de §5.3 en relojes reales de la clase (`fr245`, `fenix6`/`fenix6s`, `enduro`) y repetir con la interacción táctil del historial en un reloj táctil real. |
| **Efecto del tope de `7` registros sobre las falsas alarmas** | No cuantificado: la calibración bajo $H_0$ (§4) usó hasta `75` registros | Repetir `research/engine-calibration/` con una referencia de `7` días. |
| **Caso de depuración en `trimStoredToCap`** | Conocido y sin resolver: la compilación de depuración con `75` registros guardados por una versión anterior agota la memoria en la clase de 128 KB (la de publicación no) | Decidir si se acepta el caso (la compilación de publicación no se ve afectada) o se reduce el coste de memoria del recorte. |
| **Capturas de `instinct3amoled45mm`** | Faltan: la pasada de QA visual (§5.5) cubrió `fr245`, `fenix7pro` y `venu3`, no este dispositivo | Capturar y revisar las pantallas del `instinct3amoled45mm` en el simulador (y, idealmente, en reloj). |
| **Ejecutores de pruebas de memoria, interfaz y fuga** | Los ejecutores de pruebas (sondas de memoria, *driver*, ejecutor de capturas, scripts de la prueba de anulación de referencias) están en el área de trabajo del autor y **todavía no están empaquetados bajo `research/`**; las cifras de §5.3-§5.6 no son reproducibles desde el repositorio salvo por `tests/verify_project.py` | Empaquetar los ejecutores de pruebas y sus salidas de referencia bajo `research/` con su `README`, como los de `research/simulator-harness/`. |
| **Validación empírica del motor de preparación (`BaselineEngine`, confirmación a 2 días)** | Opción B (confirmación a `2` días) implementada el `2026-11-27` como decisión de diseño justificada por simulación (`35.7% a 27.5%` no-verde y `18.2% a 9.3%` `RED` sin `RHR`; `41.8% a 34.5%` y `19.7% a 10.9%` con `RHR`); **sin validar en datos reales** | Estudio longitudinal real con carga de entrenamiento y recuperación percibida para validar las reglas actuales y resolver los parámetros abiertos (`TREND_DROP` `0.5` vs `1.0 SD`, regla `ELEVATED_RHR` y opción de media `7d`; ver `docs/RESEARCH.md`, RQ4-RQ5). |
| **Validación en campo de `InsightsEngine` y `PoorSignalView`** | Verificados en pruebas estáticas y unitarias | Evaluación en uso prolongado (`>= 30-60` días) y auditoría estadística de falsos descubrimientos (ver `docs/RESEARCH.md`, RQ6). |
