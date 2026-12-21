# TrueHRV — Ficha de Connect IQ Store (Español)

Versión: 1.6.0 · Tipo: Watch App · Idiomas: inglés, español

---

## Nombre

TrueHRV

## Lema corto (≤ 80 caracteres)

HRV matutina y test ortostático con banda pectoral. Sin estimaciones de muñeca.

## Descripción

**TrueHRV convierte tu reloj Garmin y una banda pectoral en un control diario
de HRV.** Colócate la banda, pulsa START y obtén una recomendación clara
Verde / Ámbar / Rojo en aproximadamente un minuto.

La disposición usa solo intervalos RR reales (latido a latido) enviados por
una banda externa ANT+ o Bluetooth LE. Si no encuentra banda, la app espera
a que conectes una. No recurre a datos de muñeca. Comparar óptico está
activado por defecto y puede registrar el sensor de muñeca en el mismo
minuto para compararlo; esas lecturas nunca cambian la disposición.
Desactívalo en Ajustes para no usar el sensor de muñeca.

### Dos protocolos de test

- **HRV matutina**: una lectura en decúbito supino de 60, 90, 120 o 180 segundos.
- **Test ortostático guiado**: Supino → 15 s de levantarse → De pie. El reloj
  vibra en cada cambio de fase. Cada fase dura 90 s o 120 s. Registra rMSSD
  y frecuencia cardiaca en supino y de pie, la FC máxima al incorporarte y
  la variación de FC (ΔFC).

En ajustes hay una guía opcional de respiración a 6 respiraciones por minuto
y una espera de estabilización de 0 / 10 / 15 / 30 / 45 / 60 s.

### Bandas compatibles (ANT+ y BLE directos)

Se conecta directamente a la banda, sin necesidad del móvil durante el test:

- Polar H10, Polar H9, Polar Verity Sense
- Garmin HRM-Pro, Garmin HRM-Dual
- Wahoo TICKR
- Otras bandas con ANT+ Heart Rate estándar o servicio Bluetooth LE Heart
  Rate **que envíen intervalos RR**

Elige Auto (ANT+ y BLE), solo ANT+ o solo BLE. TrueHRV recuerda tu banda y
puedes olvidarla desde el menú.

**¿No encuentra la banda?** TrueHRV hace su propia búsqueda ANT+ y Bluetooth
y no usa los sensores guardados en el reloj. Una banda Bluetooth conectada a
una app del móvil (Garmin Connect, Polar Beat, Zwift) no se ve: cierra esa app
o apaga el Bluetooth del móvil, o elige solo ANT+ si la banda también emite
ANT+ (Garmin HRM 600, HRM-Pro, Polar H10). El reloj muestra estos consejos
tras 20 s sin banda.

> **Aviso: brazaletes que solo envían BPM.** Algunos dispositivos, como el
> brazalete COROS HRM, envían la frecuencia cardiaca sin intervalos RR. La
> HRV no se puede calcular solo con BPM. TrueHRV lo detecta y muestra
> "¡Sin datos RR!" en lugar de inventar un número. Usa una banda que
> transmita RR.

### Señal limpia, números honestos

- Descarta latidos fuera de 30–200 lpm, latidos que se desvían de la mediana
  local (Estricto 15% / Normal 20% / Permisivo 25%) y saltos aislados tipo
  extrasístole.
- Filtro mejorado: conserva las grandes oscilaciones latido a latido de una
  arritmia sinusal respiratoria marcada, incluida la respiración guiada a
  6 respiraciones por minuto, en lugar de marcarlas como artefactos.
- Los latidos rechazados y los huecos de radio no se "puentean", así que no
  entran diferencias falsas en el rMSSD.
- Muestra rMSSD, ln(rMSSD), SDNN, pNN50, FC en reposo, porcentaje de
  artefactos y calidad de señal (Buena / Aceptable / Pobre).
- Una lectura con señal pobre (más del 10% de artefactos o menos de 20
  latidos válidos) se descarta: no se guarda ni se sincroniza nada, y el
  reloj te pide revisar la banda y repetir la medición.

### Tu propia línea base, no una media poblacional

- **Rango normal de 60 días (SWC)**: media ± 0,5 DE de tu propio ln(rMSSD).
- **Línea base móvil de 7 días** comparada con ese rango.
- **Puntuación 1–10 relativa al atleta:** una vez calibrada, 5,0 es tu propia
  media de 60 días.
- **Posición en el rango:** el resumen indica si hoy estás sobre, en o bajo tu
  rango normal. Una página de **Contexto** añade la variabilidad de 7 días
  (CV), rMSSD/RR y el contexto de FC en reposo (7 días frente a 60 días).
- **Confirmación a dos días:** un día aislado algo bajo sigue en Verde, y una
  caída de HRV de un solo día no basta para el Rojo. Hace falta un segundo
  día bajo.
- Necesita 4 o más días válidos para salir de la fase CALIBRANDO. Los días
  con etiqueta de enfermedad o lesión se excluyen de tu línea base.
- La FC en reposo elevada, las tendencias a la baja de 7 días y la ΔFC
  ortostática influyen en la recomendación.
- Varios días de HRV alta con FC en reposo baja dan Ámbar con "revisa
  comida y carga": puede ser adaptación, pero también fatiga o poca energía.
  No es un diagnóstico.
- Ajuste Métrica de disposición: decide la recomendación sobre ln(rMSSD)
  (por defecto) o sobre ln(rMSSD/RR) normalizada, sin la dependencia de la FC.

| Resultado | Texto en el reloj | Significado |
|---|---|---|
| Verde | PROCEED | Entrena según lo planificado |
| Ámbar | REDUCE | Opta por baja intensidad |
| Rojo | REST | Prioriza descanso y recuperación |

### Check-in de 1 minuto

Tras cada test, valora sueño, fatiga, agujetas, estrés y disposición física
(1–5) y añade **9 etiquetas de estilo de vida**: Alcohol, Viaje,
Enfermo / Malestar, Sesión dura ayer, Cena tardía, Cafeína tardía,
Lesión / Dolor, Ciclo menstrual, Ingesta baja / Dieta. Las etiquetas de enfermedad y lesión hacen
la recomendación más prudente.

La pantalla **Tus etiquetas** (SELECT en la tendencia de 14 días) muestra el
cambio típico de rMSSD en los días con cada etiqueta frente a los días sin
ella. Necesita al menos 3 días con la etiqueta y 10 sin ella, y no incluye
enfermedad ni lesión. Son asociaciones en tus propios datos, no causas. La
pantalla principal añade una línea de consistencia de 14 días, por ejemplo
11/14 días.

### Tus datos, tus archivos

- **Actividad FIT** guardada en Garmin Connect (se puede desactivar), con
  **hasta 17 campos personalizados (0–16)**: rMSSD, ln(rMSSD), puntuación HRV, FC
  en reposo, SDNN, pNN50, artefactos, preparación, flujo RR latido a latido
  y, en el test ortostático, rMSSD de pie, FC de pie, FC máxima y ΔFC.
  Comparar óptico añade rMSSD óptico, FC óptica en reposo, setup y avisos.
- **Sincronización directa con Intervals.icu (Wellness)** desde el reloj:
  HRV (rMSSD), SDNN, FC en reposo, readiness, sueño, fatiga, agujetas, estrés
  y un comentario. El comentario siempre empieza con la marca TrueHRV,
  seguida del resumen ortostático y tus etiquetas. Usa tu propia API key.
  Una medición de los dos últimos días que no se pudo enviar (móvil lejos)
  se reintenta automáticamente la próxima vez que abras la app; los días más
  antiguos sin sincronizar se envían por lotes desde el menú.
- **Restaurar desde Intervals.icu** desde el menú del reloj, por ejemplo tras
  reinstalar o en un reloj nuevo. Solo los días subidos por TrueHRV llevan la marca TrueHRV y se restauran; las entradas escritas a mano o por otras apps se ignoran. Los días que ya están en el reloj nunca se sobrescriben.
- **Sincronización opcional con TrueHRV Cloud (Beta gratuita — TRUE LABS)**:
  empareja el reloj en segundos en `https://truehrv.jonramos.dev/link` (panel web
  en `https://truehrv.jonramos.dev`) para acceder a tendencias de 180 días,
  diagramas de Poincaré SD1/SD2, espectro Lomb-Scargle LF/HF y laboratorio de
  sensibilidad de filtro (`10–35%`). También funciona 100% offline en el reloj si
  prefieres no conectar ninguna cuenta.
- Sin analítica, sin anuncios.
- Glance con tu último estado en los relojes que la admiten (no en la fēnix 5
  Plus). Historial y tendencias en el reloj.

### Relojes compatibles

Muchos relojes Garmin con Connect IQ 3.2.0 o superior, entre ellos Forerunner
(70, 165, 170, 245, 255, 265, 570, 745, 945, 955, 965, 970), fēnix 5 Plus / 6 / 7
/ 8 / 9 / E, Epix 2, Enduro, MARQ, Descent, D2, Approach, Venu, Vivoactive 5 / 6
e Instinct AMOLED y Solar. Incluye iconos de alta resolución para pantallas AMOLED.
Consulta la lista de dispositivos de esta página para tu modelo exacto.

### Aviso legal

TrueHRV es una herramienta de bienestar y entrenamiento. **No es un producto
sanitario**, y no diagnostica, trata ni previene ninguna enfermedad. No la
uses para tomar decisiones médicas. Si te encuentras mal, notas dolor
torácico, mareo o desmayo al ponerte de pie, o un ritmo cardiaco anormal,
detén la prueba y consulta a un profesional sanitario. Levántate con cuidado
si eres propenso a los mareos.

TrueHRV es una app independiente. No está afiliada, respaldada ni
patrocinada por Garmin, Polar, Wahoo, COROS ni Intervals.icu. Todos los
nombres de productos y empresas son marcas de sus respectivos propietarios y
se usan solo para indicar compatibilidad.

---

## Novedades de la v1.6.0

• La sincronización con Intervals.icu ahora envía rMSSD, SDNN y FC en reposo matutinas a campos propios de TrueHRV creados por el Lab, conservando intactas la HRV y la FC en reposo de tu dispositivo.
• Nuevo acceso de sincronización manual con TrueHRV Cloud con contador de lecturas pendientes, y envío reanudable del historial (hasta 75 días) aislado por cuenta al emparejar el reloj.
• En el check-in del reloj, BACK vuelve a la pregunta anterior (también desde el menú de etiquetas). BACK en la primera pregunta o MENU pide confirmación antes de saltar.
• Mayor fiabilidad con bandas Bluetooth: la banda se guarda solo tras recibir intervalos RR válidos, la verificación de prefijo vence a los 20 s, las bandas verificadas se reintentan con seguridad, la pérdida de contacto avisa en vivo y corta el RR una sola vez por corte, y las conexiones tardías se liberan al salir.
• Política de privacidad actualizada para el emparejamiento opcional con TrueHRV Cloud.

## Palabras clave

HRV, rMSSD, variabilidad de la frecuencia cardiaca, recuperación, test
ortostático, HRV matutina, banda pectoral, Polar H10, ANT+, Bluetooth,
Intervals.icu, carga de entrenamiento, línea base

## Soporte

Web y Cloud App: https://truehrv.jonramos.dev
Contacto: jonurnieta@gmail.com
Política de privacidad: https://truehrv.jonramos.dev/es/privacy/ (también en `PRIVACY.md`)
Propinas / Apoya el desarrollo: https://buymeacoffee.com/jramosg

## Imágenes de la ficha

| Campo del portal | Archivo | Dimensiones | Tamaño | Límite Garmin |
|---|---|---|---|---|
| **Cover Image (Web/Mobile)** | `store/cover_image_500x500.jpg` | `500 × 500` | `56 KB` | `< 300 KB` |
| **Hero Image (Opcional)** | `store/hero_image_1440x720.jpg` | `1440 × 720` | `171 KB` | `< 2048 KB` |
| **Screen Image 1 (Preparación)** | `store/screenshots/screen_1_readiness.jpg` | `454 × 454` | `47 KB` | `< 150 KB` |
| **Screen Image 2 (Ortostático)** | `store/screenshots/screen_2_orthostatic.jpg` | `454 × 454` | `45 KB` | `< 150 KB` |
| **Screen Image 3 (Tendencias)** | `store/screenshots/screen_3_trends.jpg` | `454 × 454` | `43 KB` | `< 150 KB` |
| **Screen Image 4 (Midiendo)** | `store/screenshots/screen_4_measuring.jpg` | `454 × 454` | `46 KB` | `< 150 KB` |
| **Screen Image 5 (Check-in)** | `store/screenshots/screen_5_checkin.jpg` | `454 × 454` | `45 KB` | `< 150 KB` |
