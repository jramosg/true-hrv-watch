# Agenda de investigación y marco de tesis para TrueHRV

Este documento define el posicionamiento académico, las preguntas de investigación verificables (`RQ1-RQ6`), el marco ético-legal y de instrumentación de datos, y una propuesta de estructura de Trabajo de Fin de Máster (TFM) o tesis doctoral en torno a **TrueHRV**. El proyecto dispone ya de una aplicación funcional en Garmin Connect IQ (Monkey C) y de una verificación técnica exhaustiva en simulador y datos sintéticos ([`docs/VALIDATION.md`](VALIDATION.md)); el presente documento traza la transición metodológica hacia la validación empírica con participantes y registros fisiológicos reales.

---

## 1. Motivación y posicionamiento

### 1.1 Monitorización guiada por HRV matutina

La variabilidad de la frecuencia cardiaca (HRV) medida en reposo matutino es uno de los marcadores no invasivos más empleados para estimar la modulación parasimpática cardiaca y monitorizar la adaptación longitudinal al entrenamiento (Task Force of the ESC and NASPE, 1996; Shaffer & Ginsberg, 2017; Plews et al., 2013; Buchheit, 2014). En el ámbito deportivo aplicado, el índice temporal `rMSSD` (*root mean square of successive differences*) se prefiere habitualmente a las razones espectrales (como LF/HF) por tres propiedades documentadas en la literatura:

- Refleja de manera predominante la actividad vagal de alta frecuencia sin exigir estacionariedad espectral estricta (Task Force of the ESC and NASPE, 1996; Shaffer & Ginsberg, 2017).
- Presenta menor sensibilidad a variaciones espontáneas de la frecuencia respiratoria que las métricas frecuenciales, si bien la respiración profunda y lenta continúa influyendo de forma relevante sobre la amplitud de las oscilaciones RR (Penttilä et al., 2001; Lehrer & Gevirtz, 2014).
- Mantiene concordancia aceptable con registros estándar de `5` minutos incluso en ventanas ultracortas de `60 s` tras un breve periodo de estabilización (Esco & Flatt, 2014; Nakamura et al., 2015).

Para reducir la asimetría positiva de `rMSSD` y permitir comparaciones paramétricas intra-sujeto, las guías prácticas trabajan sobre el logaritmo natural `ln(rMSSD)` y evalúan promedios móviles cortos (habitualmente `7` días) junto a una banda individual de cambio mínimo relevante (*Smallest Worthwhile Change*, SWC, típicamente `±0.5 SD` respecto a la línea base propia) (Plews et al., 2012, 2013; Buchheit, 2014; Hopkins et al., 2009). De forma complementaria, el test ortostático activo añade una provocación autonómica estandarizada (transición de decúbito supino a bipedestación) capaz de revelar alteraciones simpático-vagales que no siempre emergen en reposo supino (Hynynen et al., 2006).

### 1.2 Brechas prácticas que motivan el proyecto

La traslación de estos protocolos a *wearables* de uso diario presenta cuatro brechas relevantes para la investigación aplicada:

1. **Compromiso entre calidad de señal RR y fricción matutina.** Muchas utilidades nativas de reloj dependen de la fotopletismografía (PPG) óptica de muñeca, más vulnerable a artefactos de movimiento y con menor fidelidad latido a latido que el ECG de banda pectoral (Gilgen-Ammann et al., 2019; Plews et al., 2017); inversamente, las aplicaciones de teléfono móvil con banda pectoral o cámara PPG requieren manipular el móvil nada más despertar.
2. **Opacidad algorítmica.** La mayoría de aplicaciones comerciales no documentan públicamente las fórmulas exactas de detección de artefactos, gestión de huecos de radio, exclusión de días anómalos ni umbrales de alerta, dificultando la reproducibilidad científica.
3. **Interacción entre filtrado causal y respiración guiada.** La respiración lenta guiada (`~6` resp/min) maximiza la arritmia sinusal respiratoria (RSA) (Lehrer & Gevirtz, 2014). Como se comprobó en [`docs/VALIDATION.md`](VALIDATION.md), un filtro simple de ventana corta (`5` latidos) rechaza fracciones elevadas de latidos limpios y sesga `rMSSD`, reflejando la dificultad histórica de separar artefactos reales de variabilidad vagal extrema (Malik et al., 1989; Lipponen & Tarvainen, 2019).
4. **Calibración no validada empíricamente de alertas y análisis contextual.** En simulación estacionaria bajo $H_0$, el motor de preparación original emitía `41.8%` de días no verdes (`19.7%` rojos) con ruido de `RHR` (`35.7%` / `18.2%` sin `RHR`); tras implementar la confirmación a dos días (`2026-11-27`), la tasa simulada baja a `34.5%` (`10.9%` rojos) con `RHR` (`27.5%` / `9.3%` sin `RHR`), pero sigue pendiente de validación en atletas reales, y los estimadores simples de efecto de etiquetas sobre ventanas locales de `<= 75` días son vulnerables a confusión y comparaciones múltiples.

### 1.3 Posicionamiento cualitativo frente a otras categorías de herramientas

Sin establecer afirmaciones cuantitativas no verificables sobre competidores comerciales concretos, TrueHRV se caracteriza cualitativamente a lo largo de seis dimensiones:

| Dimensión | Apps móviles de HRV (PPG / banda vía móvil) | Apps nativas de reloj convencionales | Software científico offline (p. ej. Kubios) | **TrueHRV (sistema base)** |
|---|---|---|---|---|
| **Autonomía matutina** | Requieren teléfono al despertar | Ejecución directa en muñeca | Análisis diferido en ordenador | Ejecución íntegra en reloj Connect IQ sin teléfono |
| **Fuente de señal RR** | Cámara PPG o banda BLE conectada al móvil | Frecuentemente usan sensor óptico de muñeca | Ficheros ECG / RR importados | Exclusivamente banda externa `ANT+`/`BLE`; sin `Toybox.Sensor` |
| **Protocolos integrados** | Matutino; ortostático poco frecuente | Variable; a menudo solo lectura puntual | Análisis flexible sin guía en vivo | Matutino (`60-180 s`, respiración `6`/min opcional) y ortostático guiado |
| **Motor longitudinal y contexto** | Suelen incluir SWC y cuestionario | A menudo solo métrica instantánea | Enfocado en análisis por sesión | SWC `7d` vs `60d`, cuestionario `1-5`, `8` etiquetas e `InsightsEngine` |
| **Transparencia algorítmica** | Generalmente caja negra | Generalmente caja negra | Métodos publicados (Tarvainen et al., 2014) | Código Monkey C, pruebas y estudios sintéticos inspeccionables |
| **Privacidad y arquitectura** | Suelen exigir cuenta y nube propia | Local o ecosistema Garmin | Local / institucional | Sin servidores ni telemetría; FIT local y sync opcional a Intervals.icu |

### 1.4 Cadena de procesamiento de TrueHRV y foco de investigación

Cada etapa de la cadena de procesamiento implementada en `source/` da origen directo a una o más preguntas de investigación:

- **Adquisición externa (`AntHrmReceiver`, `BleHrmReceiver`).** Intervalos RR a resolución `1/1024 s` y detección de huecos (`addGap()`), base de la instrumentación de RR brutos (§4.3).
- **Filtrado causal y cálculo en `float32` (`HrvCalculator`).** Ventana de `11` latidos, MAD con compuerta `0.05`, tendencia amortiguada y guarda de pausa compensatoria. Evaluado empíricamente en **`RQ1`**, **`RQ2`** y **`RQ3`**.
- **Motor longitudinal de preparación (`BaselineEngine`).** Media móvil `7d` (`count7 >= 3`) frente a referencia `60d` (`SWC = ±0.5 SD`, `effSd = 0.08`) y reglas de aviso verde/ámbar/rojo con confirmación a dos días (`MAX_CONFIRM_GAP_DAYS = 3`) en caídas agudas de HRV. Evaluado en **`RQ4`** y **`RQ5`**.
- **Estimación personal de etiquetas (`InsightsEngine`).** Diferencia porcentual de `rMSSD` sobre `6` etiquetas de estilo de vida (`MIN_TAGGED = 3`, `MIN_UNTAGGED = 10`, aviso `< 6`). Evaluado en **`RQ6`**.

---

## 2. Contribuciones potenciales

Una formulación académica honesta exige distinguir la base técnica ya construida de las contribuciones científicas que dependen de la fase experimental futura:

| Ámbito | Base ya disponible en el repositorio | Contribución científica potencial tras el trabajo empírico |
|---|---|---|
| **Ingeniería biomédica embebida** | Aplicación completa en Connect IQ (`float32`, `94` familias en `manifest.xml`) con `ANT+`/`BLE`, filtrado causal `11` latidos + MAD, protocolo ortostático, SWC y exportación FIT/Intervals.icu. | Diseño y validación de un registro auditable de RR brutos y banderas de estado en el archivo FIT dentro de los límites de memoria de relojes deportivos. |
| **Verificación de software fisiológico** | Proceso reproducible en `7` capas: higiene estática (`48` comprobaciones), reimplementación ciega `float32`, paridad bit a bit en simulador (`36/36` ejecuciones) y banco adversarial (`84` + `31` *held-out*). | Plantilla metodológica transferible para auditar algoritmos embebidos en *wearables* antes de estudios humanos, explicitando el límite entre simulador y hardware físico. |
| **Procesado de señal RR** | Caracterización sintética del compromiso entre preservar RSA (`6` resp/min) y detectar artefactos `15-30%` (frontera `d50`, efecto *sawtooth*). | Evidencia empírica frente a ECG/Kubios en RR reales (`RQ1`), concordancia de ventanas `60-180 s` (`RQ2`) y fiabilidad *test-retest* matutina y ortostática (`RQ3`). |
| **Ciencia del deporte y soporte a decisiones** | Cuantificación bajo $H_0$ del motor previo y tras confirmación a `2` días (`35.7% a 27.5%` no-verde sin `RHR`; `41.8% a 34.5%` con `RHR`) y mapa de compromisos frente a `V1-V3`. | Validación empírica de la confirmación a `2` días, ajuste de parámetros abiertos (`TREND_DROP`, `ELEVATED_RHR`, media `7d`) frente a carga/recuperación (`RQ4-RQ5`) y auditoría estadística de etiquetas (`RQ6`). |

### Alcance y límites explícitos de las contribuciones

- TrueHRV **no** es ni pretende validarse como producto sanitario de diagnóstico clínico (`PRIVACY.md` §9).
- Los resultados sintéticos actuales no prueban superioridad frente a aplicaciones comerciales; constituyen únicamente una verificación interna previa al trabajo de campo.
- El módulo `InsightsEngine` estima asociaciones descriptivas intra-sujeto y **no** permite inferencia causal sin diseño experimental controlado.

---

## 3. Preguntas de investigación (`RQ1-RQ6`)

### 3.1 Resumen comparativo

| RQ | Objeto de estudio | Diseño principal | Métricas clave | Encaje académico |
|---|---|---|---|---|
| **RQ1** | Sesgo y detección de `HrvCalculator` vs ECG / Kubios | Transversal simultáneo (banda + ECG de referencia) | Bland-Altman, `ICC(2,1)`, `MAE`/`MAPE`, `TPR`, `FPR` limpia | TFM o cap. inicial de tesis |
| **RQ2** | Concordancia `60-180 s` vs estándar `5` min | Subventanas anidadas en reposo espontáneo y guiado (`6`/min) | Bland-Altman, `ICC`, `TEM` vs `SD`, `CV%` | TFM o cap. inicial de tesis |
| **RQ3** | Fiabilidad *test-retest* y duración (matutino y ortostático) | Medidas repetidas intra-mañana e inter-día en fase estable | `CV` *test-retest*, `ICC`, `SEM`, `MDC` | TFM ampliado o tesis |
| **RQ4** | Validez empírica del motor con confirmación `2d` vs previo y `V1-V3` | Cohorte longitudinal observacional (`10-16` semanas) | Falsas alarmas en semanas estables, sensibilidad, latencia, `ROC`/`PR` | Tesis (o piloto en TFM) |
| **RQ5** | Parámetros abiertos del motor (`TREND_DROP` `0.5` vs `1 SD`, `RHR`, media `7d`, ventanas) | Monte Carlo no estacionario + reanálisis longitudinal | Reclasificación, varianza `mean`/`SD`, falsas alarmas vs sensibilidad | TFM (simulación) + tesis (datos) |
| **RQ6** | Validez estadística de `InsightsEngine` (etiquetas) | Simulación bajo efecto nulo + contraste multivariable real | `FWER`/`FDR`, cobertura IC, sesgo, inversión de signo, potencia | TFM (simulación) + tesis (datos) |

---

### 3.2 RQ1. Sesgo y precisión del filtro de artefactos frente a referencia ECG / Kubios

**Contexto.** En el estudio sintético ([`docs/VALIDATION.md`](VALIDATION.md) §3), el filtro final elimina casi por completo el rechazo de latidos limpios en RSA plausible (`0.05%` y `0` `clean POOR` a `20%`), pero desplaza la frontera efectiva `d50` en `+2.2 pp` en régimen normal y `+5.5 pp` en RSA alta, pierde sensibilidad frente a `legacy` en outliers `15-30%` bajo RSA normal/alta y puede producir breves oscilaciones *sawtooth* en transiciones.

- **Hipótesis ($H_1$).** Sobre intervalos RR reales registrados con banda pectoral, el filtro final de `HrvCalculator` reduce sustancialmente los falsos rechazos y el sesgo en `rMSSD` durante respiración guiada a `6` resp/min respecto al filtro legado de `5` latidos, logrando alta concordancia con la referencia derivada de ECG y corregida con metodología tipo Kubios (Tarvainen et al., 2014; Lipponen & Tarvainen, 2019), sin degradar de forma relevante la detección de ectopias reales en baja HRV.
- **Experimento propuesto.**
  1. Registro simultáneo de una banda pectoral validada (Gilgen-Ammann et al., 2019) y un ECG de derivación estándar (`>= 500 Hz`) sincronizados temporalmente.
  2. Tres condiciones aleatorizadas por participante: (a) reposo supino con respiración espontánea (`5` min), (b) reposo supino con respiración guiada a `6` resp/min (`4 s` inhalación / `6 s` exhalación, idéntica a `MeasureView.mc`), y (c) sesiones con ectopias naturales verificadas en ECG y perturbaciones controladas de contacto de banda.
  3. Ejecución *offline* en `float32` exacto de las tres variantes (`legacy`, `previous-NEW`, versión final) en umbrales `15%`, `20%` y `25%`, contrastándolas contra los RR del ECG revisados manualmente y corregidos al estilo Kubios (Lipponen & Tarvainen, 2019; Malik et al., 1989).
- **Muestra y datos necesarios.**
  - `25-40` adultos sanos y deportistas estratificados por rango de HRV (`rMSSD < 20 ms`, `20-80 ms` y `> 80 ms`).
  - Submuestra adicional con extrasístoles benignas frecuentes si el reclutamiento lo permite; mínimo `2` sesiones por condición y participante.
- **Métricas y plan de análisis.**
  - Concordancia de `rMSSD` y `ln(rMSSD)` mediante Bland-Altman (sesgo medio y límites de acuerdo del `95%`), `ICC(2,1)`, `MAE` y `MAPE`.
  - Rendimiento de clasificación de artefactos: tasa de falsos rechazos sobre latidos sinusales verificados, sensibilidad (`TPR`) y precisión por latido y por evento ectópico.
  - Impacto operativo: proporción de lecturas falsamente descartadas como `QUALITY_POOR` e incidencia real de patrones *sawtooth* en transiciones.
- **Criterio de falsación.** $H_1$ queda falsada si, en el umbral por defecto (`20%`):
  - el sesgo sistemático en `rMSSD` bajo respiración guiada a `6` resp/min supera `±5%` o los límites de acuerdo exceden `±10%`;
  - los falsos rechazos en registros limpios superan el `2%`; o
  - en el estrato de baja HRV, la sensibilidad ante ectopias reales cae por debajo del `85%` generando errores `> 10%` en `rMSSD` en más del `15%` de los registros contaminados.

---

### 3.3 RQ2. Concordancia de ventanas ultracortas (`60-180 s`) frente al estándar de `5` minutos

**Contexto.** TrueHRV fija por defecto `60 s` tras `10 s` de estabilización (`AppConfig.mc`) y permite `90`, `120` y `180 s` (con calentamiento `0`, `10` o `15 s`). Aunque `60 s` muestra alta concordancia en respiración espontánea (Esco & Flatt, 2014; Nakamura et al., 2015), a `6` resp/min una ventana de `60 s` abarca solo `6` ciclos respiratorios, incrementando la sensibilidad a la fase inicial (Penttilä et al., 2001).

- **Hipótesis ($H_2$).** En respiración espontánea, `60 s` tras `10-15 s` de calentamiento concuerda estrechamente con la referencia de `5` minutos (Task Force of the ESC and NASPE, 1996); en respiración guiada a `6` resp/min, las ventanas de `120-180 s` presentan límites de acuerdo significativamente más estrechos que `60 s`.
- **Experimento propuesto.**
  1. Grabación matutina continua de `6` minutos en decúbito supino bajo protocolo estandarizado al despertar (tras vaciado vesical, antes de cafeína o ejercicio), en orden aleatorizado entre respiración espontánea y guiada (`6` resp/min).
  2. Extracción anidada de la referencia de `5` minutos (`t = 60..360 s`) y comparación frente a subventanas de `60`, `90`, `120` y `180 s` combinadas con retardos de estabilización de `0`, `10` y `15 s`.
- **Muestra y datos necesarios.** `30-50` deportistas evaluados en `2` mañanas por condición respiratoria (`>= 120` grabaciones completas de `6` minutos).
- **Métricas y plan de análisis.**
  - Bland-Altman (sesgo y límites de acuerdo del `95%`) en `rMSSD` y `ln(rMSSD)` para cada par `(calentamiento, duración)` frente a los `5` minutos estándar.
  - `ICC(2,1)`, `CV%` entre subventanas y error típico de medida (`TEM`) expresado en múltiplos de la `SD` intraindividual (Hopkins et al., 2009).
- **Criterio de falsación.** $H_2$ queda falsada si:
  - `60 s` (con `10 s` de estabilización) obtiene `ICC < 0.90` o límites de acuerdo en `ln(rMSSD)` superiores a `±0.5 SD` intraindividual en respiración espontánea (invalidando `60 s` frente a la banda SWC); o
  - bajo respiración guiada a `6` resp/min, `120-180 s` no reduce de forma relevante los límites de acuerdo respecto a `60 s`.

---

### 3.4 RQ3. Fiabilidad *test-retest* y efecto de la duración en protocolos matutino y ortostático

**Contexto.** La interpretación de cambios diarios frente a `±0.5 SD` y la aplicación de los umbrales ortostáticos actuales (`dHr >= 25` para `AMBER`, `>= 28 bpm` con HRV bajo para `RED`, referencia de `60` días desde `MIN_ORTHO_REF_SAMPLES = 5`) dependen de la magnitud del error de medida respecto al tamaño del efecto fisiológico (Plews et al., 2012, 2013; Hynynen et al., 2006).

- **Hipótesis ($H_3$).** Aumentar la medición supina de `60 s` a `120 s` reduce el `CV` *test-retest* intra-mañana con rendimientos decrecientes a `180 s`; en el test ortostático (`90/120 s` supino, luego `15 s` de transición, luego `90/120 s` de pie), `orthoDeltaHr` exhibe mayor variabilidad relativa que `ln(rMSSD)` supino y requiere más de `5` pruebas para estabilizar su media individual.
- **Experimento propuesto.**
  1. **Fiabilidad intra-mañana.** Mediciones duplicadas consecutivas separadas `2-3` minutos bajo idéntica postura, aleatorizando duraciones (`60`, `120`, `180 s`) y condición respiratoria.
  2. **Fiabilidad inter-día y ortostática.** Registro diario durante `2` semanas de carga de entrenamiento estable (sin enfermedad, lesión ni viajes), intercalando al menos `6-8` tests ortostáticos completos por participante.
- **Muestra y datos necesarios.** `20-30` atletas en fase estable (`>= 10` mañanas válidas y `>= 6` sesiones ortostáticas por participante).
- **Métricas y plan de análisis.**
  - `CV` *test-retest* intraindividual (Plews et al., 2012), `ICC`, error estándar de medida (`SEM`) y mínima diferencia detectable (`MDC`) para `ln(rMSSD)` supino, `standRmssd`, `peakStandHr` y `orthoDeltaHr`.
  - Curva de convergencia de la media ortostática `orthoDhrMean60d` evaluada secuencialmente para `n = 3..15` pruebas.
- **Criterio de falsación.** $H_3$ queda falsada si:
  - el `CV` *test-retest* a `60 s` y a `120-180 s` difiere en `< 0.5` puntos porcentuales; o
  - el `SEM` de `orthoDeltaHr` excede los `3 bpm` que separan los umbrales fijos `25` y `28 bpm`, lo cual refutaría la pertinencia de dichos cortes absolutos en favor de bandas individualizadas.

---

### 3.5 RQ4. Validez empírica de la confirmación a dos días frente a reglas alternativas, carga y recuperación

**Contexto.** Bajo $H_0$ en simulación estacionaria ([`docs/VALIDATION.md`](VALIDATION.md) §4), el motor original de un solo día producía `38.3%-43.9%` de días no verdes (`16.9%-21.2%` rojos) con variabilidad de `RHR`, y `35.7%` (`18.2%` rojos) aislando HRV. El `2026-11-27` se adoptó e implementó en `BaselineEngine.mc` la **opción B (confirmación a dos días)** con límite de antigüedad `MAX_CONFIRM_GAP_DAYS = 3` (`RED` / `SEVERE_DROP` exige hoy y el día elegible previo `< -1.0 SD`; `AMBER` / `ACUTE_DROP` exige hoy `< -1.0 SD` o dos días elegibles `< -0.5 SD`; un único día entre `-1.0` y `-0.5 SD` permanece en `GREEN` con `rangePos = -1`). En la misma simulación, el motor implementado reduce $H_0$ a `65.5%` `GREEN` / `23.7%` `AMBER` / `10.9%` `RED` con ruido de `RHR` (`sd_ln = 0.12, phi = 0.3`) y a `27.5%` no-verde (`9.3%` `RED`) sin `RHR`, frente a las alternativas simplificadas evaluadas:

| Regla candidata | Descripción operativa | $H_0$ simulado sin `RHR`: no-verde (`RED`) | Detección simulada $\le 2$ d a `-1.0 SD` (latencia) |
|---|---|---:|---:|
| `V0` previo (antes de B) | Motor anterior con reglas agudas de `1` día (`SEVERE_DROP` a `-1.0 SD`) | `35.7%` (`18.2%`) | `91.3%` (`1.39 d`) |
| **`V0` implementado (opción B)** | `BaselineEngine.mc` actual (confirmación `2` días + `TREND_DROP` + `RHR` + orto) | **`27.5%` (`9.3%`)** | **`80.7%` (`1.73 d`)** |
| `V1` (simplificada) | Solo confirmación de `2` días (`< -1 SD` a `RED`; hoy `< -1 SD` o `2` días `< -0.5 SD` a `AMBER`) | `21.1%` (`4.4%`) | `76.7%` (`1.90 d`) |
| `V2` (opción D, descartada en esta versión) | Solo media móvil `7d` frente a banda SWC (`-0.5 / -1.0 SD`) | `12.7%` (`1.1%`) | `38.0%` (`2.63 d`) |
| `V3` (simplificada) | Regla de `1` día con umbrales ampliados (`-1.0 / -1.5 SD`) | `15.7%` (`6.9%`) | `73.3%` (`1.88 d`) |

La opción D (`V2`, media de `7` días frente a banda, la más cercana al enfoque descrito en la guía Pro de HRV4Training y en *HRV Status* de Garmin, consultados el `2026-11-27` sin inspección de código) se descartó para esta versión por su baja sensibilidad simulada en $\le 2$ días (`38.0%`) y su latencia (`2.63 d`), manteniendo deliberadamente en TrueHRV un aviso `AMBER` ante un único día muy bajo (`< -1.0 SD`). Sin embargo, el motor implementado sigue por encima de `V1` en falsas alarmas (`27.5%` / `9.3%` frente a `21.1%` / `4.4%`) porque conserva sin cambios la regla de tendencia `TREND_DROP` (banda `-0.5 SD`, ~`7-15%` de los días bajo $H_0$) y la regla de `ELEVATED_RHR` en un solo día (~`5%` bajo $H_0$).

- **Hipótesis ($H_4$).** En atletas reales durante semanas estables, la confirmación a dos días implementada (`V0` actual) reduce de forma relevante las falsas alertas rojas y no verdes respecto al motor previo de un solo día sin pérdida sustancial de sensibilidad ante bloques de sobrecarga o enfermedad incipiente; además, comparar `V0` actual frente a `V1`, `V2` (media de `7` días, Plews et al., 2013; Buchheit, 2014) y `V3` sobre episodios reales permite cuantificar si reaccionar a un único día `< -1.0 SD` aporta detección temprana genuina o principalmente ruido.
- **Experimento propuesto.**
  1. Estudio observacional longitudinal de `10-16` semanas con medición matutina diaria mediante TrueHRV, procurando que la recomendación diaria no altere el plan de entrenamiento (o registrando explícitamente toda modificación) para evitar confusión por intervención.
  2. Registro paralelo diario de carga interna/externa (sRPE, duración, potencia/ritmo), recuperación percibida estandarizada y diario verificado de episodios de enfermedad, lesión o sobrecarga planificada.
  3. Evaluación *offline* emparejada del motor previo (`V0` previo), el motor implementado (`V0` con confirmación `2` días), `V1`, `V2` (media `7d` con banda `±0.5 SD` y `±1.0 SD`) y `V3` sobre exactamente las mismas series reales.
- **Muestra y datos necesarios.** `25-40` atletas de resistencia con adherencia `>= 5` días/semana durante `10-16` semanas (`>= 1,500-3,000` atleta-días, esperando `20-40` episodios confirmados de sobrecarga o enfermedad).
- **Métricas.** Tasa empírica de días `AMBER`/`RED` en semanas estables (desglosada por `reasonCode`), sensibilidad, especificidad, latencia de detección en días, áreas bajo curvas `ROC` y Precisión-Sensibilidad (`AUC-ROC`, `AUC-PR`), y modelos mixtos lineales entre clasificación diaria y variación en recuperación percibida.
- **Criterio de falsación.** $H_4$ queda falsada si:
  - en semanas estables reales, el motor implementado (`V0` con confirmación `2` días) no reduce las falsas alertas `RED` en al menos un tercio respecto a `V0` previo, o mantiene `> 35%` de días no verdes en semanas estables;
  - la confirmación a `2` días reduce la sensibilidad ante episodios confirmados de sobrecarga/enfermedad por debajo de `60%` (o eleva la latencia por encima de `3-4` días); o
  - ninguna regla evaluada supera al azar (`AUC-ROC <= 0.55`) frente a la recuperación percibida.

---

### 3.6 RQ5. Sensibilidad a los parámetros abiertos del motor (`TREND_DROP`, regla `RHR`, media `7d` y ventanas SWC)

**Contexto.** Con la opción B ya implementada para las caídas agudas de HRV (`MAX_CONFIRM_GAP_DAYS = 3`), las simulaciones $H_0$ ([`docs/VALIDATION.md`](VALIDATION.md) §4) muestran que las dos principales fuentes remanentes de falsas alarmas en `BaselineEngine.mc` son las reglas dejadas sin cambios a propósito: (1) la regla de tendencia de `7` días (`TREND_DROP`), que compara `baseline7d` contra `mean60d - 0.5 * effSd` (mitad de ancho que el rango normal de `60` días `± 1 SD` descrito en la guía Pro actual de HRV4Training, consultada el `2026-11-27`) y explica entre `6.8%` y `15.4%` (~`7-15%`) de los días bajo $H_0$; y (2) la regla de un solo día `ELEVATED_RHR` (`todayRhr > rhrMean60d + 1.5 * effRhrSd`), que explica `5.1%-5.6%` (~`5%`) de los días bajo $H_0$. A ello se suman los hiperparámetros estructurales del motor: referencia de `60` días (sobre un máximo de `75` registros), ventana corta de `7` días (`MIN_7D_SAMPLES = 3`), suelo `effSd = 0.08` (Hopkins et al., 2009; Plews et al., 2013; Buchheit, 2014) y la posibilidad de migrar hacia una regla guiada únicamente por la media de `7` días (`V2`).

- **Hipótesis ($H_5$).** Ensanchar la banda de la regla de tendencia `TREND_DROP` (p. ej. de `0.5 SD` hacia `0.75-1.0 SD`) o exigir confirmación/mayor umbral en `ELEVATED_RHR` reduce sustancialmente las falsas alarmas residuales en semanas estables de atletas reales respecto al motor actual con confirmación `2` días, mientras que una ventana de referencia de `60` días introduce inercia ante cambios estacionales rápidos frente a `30-45` días y sensibilidad a ausencias estructuradas cuando `count7` oscila entre `3` y `4`.
- **Experimento propuesto.**
  1. **Fase de simulación.** Extensión del simulador Monte Carlo de `BaselineEngine` (`research/engine-calibration/`) a regímenes no estacionarios (`>= 500` trayectorias anuales por régimen: deriva estacional de `ln(rMSSD)`, mesociclos de carga/descarga `3+1` semanas, caídas graduales frente a escalones abruptos de `5` días, y tasas de omisión aleatoria o estructurada del `0-40%`), evaluando el efecto marginal de: (a) ancho de banda de `TREND_DROP` (`0.5` vs `0.75` vs `1.0 SD`), (b) regla `ELEVATED_RHR` (`1` día a `+1.5 SD` frente a confirmación `2` días o `+2.0 SD`), y (c) variante basada en media de `7` días (`V2`) frente a confirmación `2` días + tendencia.
  2. **Fase empírica.** Reanálisis retrospectivo emparejado sobre la cohorte longitudinal de `RQ4` barriendo los parámetros de la tabla siguiente y comparando tasa de falsas alarmas en semanas estables frente a sensibilidad y latencia en episodios verificados de sobrecarga y enfermedad.
- **Muestra y datos necesarios.** Trayectorias Monte Carlo no estacionarias (`>= 500` por régimen) y el conjunto longitudinal real de `RQ4` (`>= 1,500-3,000` atleta-días).

| Parámetro (`BaselineEngine.mc`) | Valor actual | Rango / variantes a explorar | Compromiso esperado |
|---|---:|---|---|
| Ancho de banda de `TREND_DROP` (y SWC) | `0.5 SD` | `0.3`, `0.5`, `0.75`, `1.0 SD` | Principal palanca sobre las falsas alarmas remanentes (`~7-15%` bajo $H_0$) frente a sensibilidad en fatiga gradual. |
| Regla `ELEVATED_RHR` | `1` día, `+1.5 SD` (`effRhrSd >= 1.5`) | `1` día `+1.5 SD` vs `+2.0 SD` vs confirmación `2` días | Reducción del ~`5%` de falsas alarmas `AMBER` por ruido diario de `RHR` frente a alerta temprana de infección. |
| Arquitectura de regla (aguda vs media `7d`) | Confirmación `2d` (`MAX_CONFIRM_GAP_DAYS = 3`) + `TREND_DROP` | Ventana de confirmación `1-3` días; comparación con solo media `7d` (`V2`) | Reacción rápida ante caídas agudas frente a estabilidad semanal (estilo HRV4Training / Garmin). |
| Ventana de referencia larga | `60` días (máx. `75` en reloj) | `30`, `45`, `60`, `90` días | Adaptación a deriva estacional frente a estabilidad de `mean`/`SD`. |
| Ventana móvil corta (`baseline7d`) | `7` días | `3`, `5`, `7` días | Rapidez de respuesta frente a suavizado del ruido diario. |
| Mínimo de muestras en `7d` (`MIN_7D_SAMPLES`) | `3` | `2`, `3`, `4`, `5` | Disponibilidad de la regla de tendencia frente a varianza muestral. |
| Suelo de desviación (`effSd`) | `0.08` | `0.05`, `0.08`, `0.10`, `0.12` | Protección frente a bandas artificialmente estrechas en baja varianza. |

- **Métricas.** Tasa de reclasificación (`GREEN`/`AMBER`/`RED`) entre parametrizaciones, contribución desglosada por `reasonCode` (`TREND_DROP`, `ELEVATED_RHR`, `ACUTE_DROP`, `SEVERE_DROP`), sesgo y varianza de `mean60d`/`sd60d` bajo datos faltantes, tasa de falsas alarmas en semanas estables, y sensibilidad/latencia/`AUC-PR` en bloques de carga y enfermedad.
- **Criterio de falsación.** $H_5$ queda falsada si:
  - ensanchar la banda de `TREND_DROP` (`0.5 a 1.0 SD`) o modificar `ELEVATED_RHR` reduce las falsas alarmas en semanas estables reales en menos de `3 pp` o degrada la sensibilidad ante episodios verificados de sobrecarga/enfermedad en más de `15 pp` (o añade `> 1.5 d` de latencia);
  - las clasificaciones resultan prácticamente invariantes a los hiperparámetros de ventana (reclasificación `< 3%` y variaciones `< 1 pp` en falsas alarmas/sensibilidad en todo el rango); o
  - la configuración actual (`60 d / 7 d / 0.5 SD` + `ELEVATED_RHR` a `1` día) domina estrictamente en `AUC-PR` y tasa de falsas alarmas a todas las variantes (incluida `V2`) tanto bajo deriva estacional rápida como en los datos longitudinales reales.

---

### 3.7 RQ6. Validez estadística del estimador personal de efectos de etiquetas (`InsightsEngine`)

**Contexto.** `source/hrv/InsightsEngine.mc` evalúa `6` etiquetas candidatas (excluyendo `TAG_SICK`, `TAG_INJURY` y lecturas con `> 10%` artefactos mediante `isBaselineEligible`) con `effectPct = (exp(meanLnTagged - meanLnUntagged) - 1) * 100` desde `MIN_TAGGED = 3` y `MIN_UNTAGGED = 10` dentro de `<= 75` días, marcando `lowSample` si `nTagged < 6` y ordenando descendentemente por `|effectPct|`. Este esquema afronta tres amenazas estadísticas: alta varianza en muestras pequeñas (`n = 3..5`), confusión temporal/co-ocurrencia y multiplicidad al contrastar `6` hipótesis sobre una serie autocorrelacionada.

| Etiqueta candidata (`HrvModels.mc`) | Máscara de bits | Fuente principal de confusión esperada en uso real |
|---|---:|---|
| `TAG_ALCOHOL` (*Alcohol*) | `1` | Co-ocurrencia frecuente con *Late Meal*, fin de semana y restricción de sueño. |
| `TAG_TRAVEL` (*Travel*) | `2` | Episodios agrupados en días consecutivos (autocorrelación alta), desfase horario y fatiga. |
| `TAG_HARD_TRAIN` (*Hard Session*) | `8` | Efecto retardado dependiente del momento del día y acumulación en microciclos intensos. |
| `TAG_LATE_MEAL` (*Late Meal*) | `16` | Co-ocurrencia con *Alcohol*, entrenamientos vespertinos y hora tardía de acostarse. |
| `TAG_CAFFEINE` (*Late Caffeine*) | `32` | Asociación inversa con fatiga previa (consumo compensatorio en días cansados). |
| `TAG_CYCLE` (*Cycle*) | `128` | Variación fisiológica periódica correlacionada con la fase completa del ciclo menstrual. |

- **Hipótesis ($H_6$).** Con `MIN_TAGGED = 3` sin ajuste temporal ni control de multiplicidad, `InsightsEngine` produce una tasa elevada de falsos descubrimientos bajo efecto nulo real y frecuentes discrepancias de magnitud o signo frente a un modelo intra-sujeto multivariable ajustado por tendencia temporal y co-ocurrencia de etiquetas.
- **Experimento propuesto.**
  1. **Simulación bajo nulo.** Generar `>= 1,000` series AR(1) de `75` días con deriva lenta y co-ocurrencia realista de `6` etiquetas sin efecto real sobre `ln(rMSSD)`, midiendo la proporción de series que muestran al menos una etiqueta con `|effectPct| >= 5%` o `>= 10%`.
  2. **Contraste empírico.** Comparar sobre los registros etiquetados de `RQ4` el estimador simple de `InsightsEngine` frente a una regresión intra-sujeto con ajuste temporal y co-etiquetas, intervalos de confianza mediante *bootstrap* de bloques y corrección de tasa de falsos descubrimientos (`FDR`).
- **Muestra y datos necesarios.** Simulaciones bajo nulo y los historiales etiquetados de `RQ4` (`>= 1,500` atleta-días con cumplimentación regular de etiquetas).
- **Métricas.** Tasa de error tipo I individual y por familia (`FWER`/`FDR`) para `|effectPct| >= 5%` y `>= 10%`, cobertura de intervalos de confianza, sesgo respecto al modelo ajustado, proporción de inversiones de signo y tamaño muestral mínimo `nTagged` para lograr potencia `>= 80%` ante efectos reales de `-5%`, `-10%` y `-15%`.
- **Criterio de falsación.** $H_6$ queda falsada si, incluso con `nTagged >= 3`, la tasa empírica de falsos descubrimientos permanece `<= 10%` y la concordancia de signo frente al modelo ajustado supera el `90%` en datos reales, demostrando que la advertencia actual `lowSample` (`< 6`) resulta suficiente sin endurecer los umbrales ni añadir estimación de incertidumbre.

---

## 4. Datos, ética, privacidad e instrumentación

### 4.1 Marco ético y protección de datos (RGPD / LOPDGDD)

Los valores de `rMSSD`, `RHR` y respuesta ortostática, las puntuaciones subjetivas y las etiquetas (*Sick*, *Injury*, *Cycle*) son **datos relativos a la salud** (categoría especial del art. 9 del Reglamento General de Protección de Datos, RGPD, y de la LOPDGDD española). El cumplimiento mínimo para cualquier estudio con terceros se resume en la tabla siguiente:

| Requisito | Marco aplicable | Implementación propuesta en el estudio |
|---|---|---|
| **Aprobación ética previa** | Normativa universitaria / CEI | Dictamen favorable del Comité de Ética de la Investigación antes del reclutamiento. |
| **Base jurídica y consentimiento** | Arts. 6.1.a y 9.2.a RGPD | Hoja de información y consentimiento explícito, específico y revocable por escrito. |
| **Seudonimización y minimización** | Art. 5.1.c y art. 89 RGPD | Códigos de estudio disociados de identidad civil, cuentas Garmin/Intervals y número de serie del reloj. |
| **Derechos del participante** | Arts. 15-21 RGPD | Procedimiento claro de acceso, exportación, rectificación y supresión sin perjuicio alguno. |
| **Seguridad y retención** | Art. 32 RGPD | Almacenamiento en repositorio institucional cifrado con plazo de conservación acotado a la memoria/publicación. |

### 4.2 Ausencia de telemetría por diseño y canal de recogida consentido

Tal como recoge `PRIVACY.md`, TrueHRV **no opera servidores, cuentas, analítica ni telemetría**: el desarrollador no recibe ni puede observar dato alguno de los usuarios. Esta arquitectura de privacidad por diseño debe preservarse intacta. En consecuencia, toda recogida de datos con participantes deberá canalizarse mediante una vía separada y voluntaria, en la que cada participante consiente y exporta sus propios archivos FIT desde Garmin Connect o sus datos de bienestar desde Intervals.icu hacia el repositorio cifrado del estudio.

> **Advertencia sobre el piloto del autor (`research/real-data/fit/`).** Las `4` grabaciones FIT reales del autor archivadas en el repositorio constituyen datos personales de salud e incluyen el número de serie del dispositivo. El repositorio debe permanecer **privado** (o eliminar dicho directorio y reescribir el historial de git antes de cualquier publicación pública) y cualquier referencia en la memoria de tesis debe presentarse anonimizada.

### 4.3 Brecha de registro de RR brutos y propuesta técnica en FIT

Como se verificó en [`docs/VALIDATION.md`](VALIDATION.md) (§5.2), el archivo FIT actual de TrueHRV **no permite auditar ni validar el filtro de artefactos sobre grabaciones reales**, porque el campo `8` (`rr_interval`, `MESG_TYPE_RECORD`) recibe únicamente latidos aceptados por `HrvCalculator` y se persiste a cadencia de registro (~`1 Hz`), omitiendo todos los latidos rechazados y perdiendo resolución latido a latido por encima de `60 bpm`.

Para cerrar esta brecha en `RQ1` se proponen dos mecanismos complementarios (el primero **pendiente de diseño detallado, implementación y prueba**):

| Propuesta de instrumentación | Contenido registrado | Estimación de tamaño / alcance | Aspectos a verificar antes de su uso |
|---|---|---|---|
| **Extensión FIT de modo investigación (propuesta en reloj)** | Dos campos *developer* de tipo *array* en el mensaje `SESSION` del FIT: serie completa de intervalos RR brutos (`UINT16`, ms o ticks `1/1024 s`, incluidos latidos rechazados) y vector paralelo de banderas (`UINT8`: aceptado, fuera de rango, salto, pausa compensatoria, re-semillado, precedido de `gap`). | Para `60-180 s` a `50-100 bpm`: ~`50-300` latidos por fase (~`150-900 B` de carga útil). | Límites máximos de longitud de campo *array* en `FitContributor` (Connect IQ), impacto en *heap* en `fr245` y compatibilidad de decodificación en Garmin Connect / Python. |
| **Adquisición paralela de referencia (`RQ1-RQ2`)** | Registro simultáneo de ECG de derivación estándar o sensor pectoral con memoria interna de ECG/RR brutos sincronizado al inicio de la sesión en el reloj. | Señal continua `5-6` min por sesión con referencia independiente del reloj. | Protocolo preciso de sincronización temporal entre reloj y registrador de referencia. |

**Esquema de banderas propuesto para `raw_rr_flags` (`UINT8`, propuesta no implementada).**
- `bit 0` (`0x01`): latido aceptado (`1`) o rechazado (`0`) por `HrvCalculator.addBeat()`.
- `bit 1` (`0x02`): rechazo por límite fisiológico fuera de `[300, 2000]` ms.
- `bit 2` (`0x04`): rechazo por guarda de pausa compensatoria tras latido prematuro.
- `bit 3` (`0x08`): rechazo por desviación respecto a mediana/MAD (`devMed > medTol`).
- `bit 4` (`0x10`): rechazo por guarda de salto adyacente / continuidad de pendiente (`!smoothStep`).
- `bit 5` (`0x20`): evento de re-semillado fisiológico (4.º rechazo consecutivo).
- `bit 6` (`0x40`): latido inmediatamente posterior a `addGap()` de radio `ANT+`/`BLE`.

Con este par de campos *array* en el mensaje `SESSION` se podría reconstruir con exactitud cualquier sesión real sin modificar el flujo normal de uso para usuarios no participantes en estudios.

### 4.4 Licencia del repositorio y compartición académica

El fichero `LICENSE` aplica la **PolyForm Noncommercial License 1.0.0**: el código se puede leer, ejecutar, modificar y compartir para fines no comerciales (incluidos el estudio personal, la investigación y la docencia), conservando el aviso de licencia (*Required Notice*), pero cualquier uso comercial queda reservado al titular y requiere su permiso por escrito. Por tanto, incorporar código fuente en los anexos de un TFM/tesis o facilitar el repositorio al tribunal encaja, en principio, con fines académicos; un paquete de replicación que admita reutilización comercial requeriría acuerdo previo con el titular. Es una licencia *source-available*, no una licencia abierta en el sentido de la OSI.

---

## 5. Esquema propuesto de TFM / tesis

### 5.1 Correspondencia entre capítulos y documentación del repositorio

| Capítulo propuesto | Contenido principal | Trazabilidad a documentación del repositorio |
|---|---|---|
| **1. Introducción** | Motivación, problema de monitorización matutina en *wearables*, objetivos, alcance y contribuciones esperadas. | `docs/RESEARCH.md` (§1-2), `README.md` |
| **2. Estado del arte y fundamentos fisiológicos** | HRV matutina (`rMSSD`, `ln(rMSSD)`), RSA y respiración guiada (`6`/min), filtrado de artefactos, ventanas ultracortas, SWC y test ortostático. | `docs/RESEARCH.md` (§1, §7), `docs/METHODS.md` |
| **3. Arquitectura e implementación de TrueHRV** | Plataforma Connect IQ (Monkey C, `float32`, aislamiento `(:glance)`), protocolos `ANT+`/`BLE 0x2A37`, `HrvCalculator`, `BaselineEngine`, `InsightsEngine`, FIT e Intervals.icu. | `docs/ARCHITECTURE.md`, `docs/METHODS.md`, `source/` |
| **4. Verificación técnica y estudios sintéticos** | Verificación en `7` capas, estudio adversarial del filtro (`84` + `31` *held-out*), frontera `d50`, *sawtooth*, paridad bit a bit en simulador, calibración $H_0$ del motor de preparación y proceso asistido por IA auditado. | `docs/VALIDATION.md` (§1-6), `tests/`, `research/` |
| **5. Validación experimental con datos reales** | Aprobación ética e instrumentación de RR brutos, piloto inicial en `fenix 7 Pro`, ejecución y resultados empíricos de `RQ1-RQ6`. | `docs/RESEARCH.md` (§3-4), `docs/VALIDATION.md` (§5.2, §9), `research/real-data/fit/` |
| **6. Discusión, amenazas a la validez y marco ético-legal** | Interpretación de los compromisos del filtro y de las reglas `V0-V3`, amenazas a la validez, cumplimiento RGPD/LOPDGDD y gestión de licencia. | `docs/VALIDATION.md` (§6-7), `docs/RESEARCH.md` (§4), `PRIVACY.md`, `LICENSE` |
| **7. Conclusiones y trabajo futuro** | Contraste con objetivos e hipótesis (`H1-H6`), limitaciones abiertas y hoja de ruta técnica y experimental. | `docs/VALIDATION.md` (§9), `docs/RESEARCH.md` (§6) |

### 5.2 Ajuste de alcance según titulación y entregables verificables

- **Opción TFM (alcance acotado, 6-9 meses).** Aprovechar los capítulos 1-4 ya sustentados por el repositorio y centrar la fase experimental en sesiones agudas controladas (`RQ1` y `RQ2`, más la fase de simulación de `RQ5` y `RQ6`), evitando depender de un reclutamiento longitudinal de varios meses.
  - *Entregables clave:* memoria completa con marco teórico y arquitectura, protocolo CEI aprobado, base de datos seudonimizada banda + ECG de referencia (`RQ1-RQ2`), análisis estadístico reproducible y propuesta de mejora algorítmica.
- **Opción tesis doctoral (programa completo).** Ejecutar íntegramente `RQ1-RQ6`, incluyendo la cohorte longitudinal de `10-16` semanas (`RQ3`, `RQ4`, validación empírica de `RQ5` y `RQ6`) y una segunda iteración prospectiva del motor de preparación.
  - *Entregables clave:* validación instrumental de la extensión de RR brutos en FIT, al menos dos estudios empíricos publicables (estudio agudo de señal y ventanas `RQ1-RQ3`; estudio longitudinal de preparación y etiquetas `RQ4-RQ6`) y paquete de replicación anonimizado sujeto a acuerdo de licencia.

---

## 6. Trabajo futuro

1. **Cierre inmediato en hardware real.** Verificar en dispositivo físico el guardado FIT al finalizar medición (`commit d83d6b2`), investigar la reescritura de `SPORT_GENERIC` a `sport=10` (`training`), perfilar CPU, *watchdog* y *heap* en un `fr245` real, y probar en vivo la restauración de Intervals.icu incluyendo el *fallback* día a día ante `-400`.
2. **Instrumentación de RR brutos para investigación.** Implementar y validar el modo opcional de registro de RR brutos + banderas de rechazo en campos *array* del mensaje `SESSION` FIT, resolviendo la limitación actual de auditoría *offline*.
3. **Validación experimental escalonada.** Abordar primero los estudios transversales con referencia ECG/Kubios (`RQ1-RQ3`) y posteriormente la cohorte observacional longitudinal con carga y recuperación (`RQ4-RQ6`).
4. **Evolución algorítmica respaldada por datos reales.** Tras la adopción por simulación de la confirmación a `2` días (opción B), contrastar con evidencia longitudinal los parámetros aún abiertos de `BaselineEngine` (ancho de banda `0.5` vs `1.0 SD` en `TREND_DROP`, regla de un día `ELEVATED_RHR` y opción de solo media de `7` días `V2`), explorar clasificadores ligeros basados en diferencias sucesivas normalizadas (Lipponen & Tarvainen, 2019) viables en `float32` embebido, e incorporar cuantificación de incertidumbre o control de falsos descubrimientos en `InsightsEngine`.

---

## 7. Referencias

Las referencias siguientes se compilaron de memoria durante la redacción de este marco y deben verificarse bibliográficamente antes de su citación definitiva en la memoria.

1. Buchheit, M. (2014). *Front Physiol*, 5:73. (verificar DOI/página antes de citar)
2. Esco, M. R., & Flatt, A. A. (2014). *J Sports Sci Med*, 13:535-541. (verificar DOI/página antes de citar)
3. Gilgen-Ammann, R., Schweizer, T., & Wyss, T. (2019). *Eur J Appl Physiol*, 119:1525-1532. (verificar DOI/página antes de citar)
4. Hopkins, W. G., Marshall, S. W., Batterham, A. M., & Hanin, J. (2009). *Med Sci Sports Exerc*, 41:3-13. (verificar DOI/página antes de citar)
5. Hynynen, E., et al. (2006). *Med Sci Sports Exerc*, 38:313-317. (verificar DOI/página antes de citar)
6. Lehrer, P. M., & Gevirtz, R. (2014). *Front Psychol*, 5:756. (verificar DOI/página antes de citar)
7. Lipponen, J. A., & Tarvainen, M. P. (2019). *J Med Eng Technol*, 43:173-181. (verificar DOI/página antes de citar)
8. Malik, M., Cripps, T., Farrell, T., & Camm, A. J. (1989). *Med Biol Eng Comput*, 27:603-606. (verificar DOI/página antes de citar)
9. Nakamura, F. Y., et al. (2015). *J Sports Sci Med*, 14:602-605. (verificar DOI/página antes de citar)
10. Penttilä, J., et al. (2001). *Clin Physiol*, 21:365-376. (verificar DOI/página antes de citar)
11. Plews, D. J., Laursen, P. B., Kilding, A. E., & Buchheit, M. (2012). *Eur J Appl Physiol*, 112:3729-3741. (verificar DOI/página antes de citar)
12. Plews, D. J., Laursen, P. B., Stanley, J., Kilding, A. E., & Buchheit, M. (2013). *Sports Med*, 43:773-781. (verificar DOI/página antes de citar)
13. Plews, D. J., et al. (2017). *Int J Sports Physiol Perform*, 12:1324-1328. (verificar DOI/página antes de citar)
14. Shaffer, F., & Ginsberg, J. P. (2017). *Front Public Health*, 5:258. (verificar DOI/página antes de citar)
15. Tarvainen, M. P., et al. (2014). *Comput Methods Programs Biomed*, 113:210-220 (Kubios). (verificar DOI/página antes de citar)
16. Task Force of the ESC and NASPE (1996). *Circulation*, 93:1043-1065. (verificar DOI/página antes de citar)

**Referencias técnicas externas (comportamiento descrito por sus autores, sin inspección de código; consultadas el `2026-11-27`).**

17. Altini, M. *HRV4Training Pro User Guide*. Disponible en: `https://marcoaltini.substack.com/p/hrv4training-pro-user-guide` (consultado el `2026-11-27`).
18. Altini, M. *What's new in HRV4Training*. Disponible en: `https://marcoaltini.substack.com/p/whats-new-in-hrv4training` (consultado el `2026-11-27`).
19. Garmin. *HRV Status* (blog oficial de Garmin). Disponible en: `https://www.garmin.com/en-SG/blog/?p=1191` (consultado el `2026-11-27`).
