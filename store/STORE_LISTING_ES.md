# TrueHRV. Ficha de Connect IQ Store (Español)

Versión: 1.11.0 · Tipo: Watch App · Idiomas: inglés, español

---

## Nombre

TrueHRV: HRV, VFC y Recuperación

(La etiqueta en el reloj sigue siendo `TrueHRV` para que quepa en pantallas pequeñas.)

## Lema corto (80 caracteres como máximo)

HRV (VFC) y recuperación en Garmin con banda o con el sensor del reloj.

## Descripción

**Mide tu HRV (VFC, variabilidad de la frecuencia cardiaca) y comprueba tu recuperación en Garmin.** Usa una banda pectoral o elige Sensor del reloj para la HRV matutina o el test ortostático.

La HRV o VFC mide los pequeños cambios de tiempo entre cada latido. Valores altos frente a tu rango normal suelen indicar descanso y buena disposición para entrenar. Valores bajos pueden señalar fatiga, mal sueño o estrés.

### ¿Qué sensor elijo?

El modo Auto busca una banda pectoral por ANT+ o Bluetooth. Recomendamos la conexión directa a la banda para mantener la precisión entre latidos. Sensor del reloj puede hacer la HRV matutina y el test ortostático.

Elige **Ajustes, Modo de sensor, Sensor del reloj**. Garmin puede usar una banda ya conectada al reloj o el sensor de muñeca. Túmbate boca arriba y quédate quieto. La muñeca puede ser menos precisa. Si Garmin solo envía pulsaciones sin intervalos entre latidos, no se puede hacer el test. Puedes cambiar a Sensor del reloj antes del primer latido válido.

Las mediciones con Sensor del reloj tienen su propia línea base. La etiqueta WATCH identifica la conexión a través de Garmin, que no indica qué sensor aportó cada latido. Con banda directa, Comparar óptico permite registrar una segunda señal solo para comparar. A veces Garmin entrega dos veces la señal de la misma banda.

En un reloj vinculado a Cloud que admite Comparar óptico, **Grabación de diagnóstico** captura 60 segundos de intervalos de banda y muñeca y los envía al Lab óptico. No guarda una lectura matutina.

En Forerunner 245, fēnix 6, fēnix 6S y Enduro, el historial es de solo lectura y no está disponible Comparar óptico. Puedes usar Sensor del reloj para ambos protocolos.

### Tu guía diaria

| Resultado | Texto en el reloj | Significado |
|---|---|---|
| Verde | PROCEED | Entrena según lo planeado |
| Ámbar | REDUCE | Opta por baja intensidad |
| Rojo | REST | Prioriza descanso y recuperación |

### Dos tests sencillos

- **HRV matutina.** Túmbate quieto 60, 90, 120 o 180 segundos.
- **Test ortostático (tumbado y de pie).** Túmbate (90 o 120 s), ponte de pie cuando el reloj vibre (15 s) y quédate quieto de pie (90 o 120 s). Esto muestra cómo responde tu corazón al incorporarte, incluidos rMSSD y FC en supino y de pie, FC máxima y la variación de FC (ΔFC).

En Ajustes hay una guía opcional de respiración a 6 respiraciones por minuto y una espera previa de 0, 10, 15, 30, 45 o 60 s.

### Bandas compatibles (ANT+ y BLE)

Se conecta directo a tu banda, sin necesidad de móvil durante el test:

- Polar H10, Polar H9, Polar Verity Sense
- Garmin HRM-Pro, Garmin HRM-Dual
- Wahoo TICKR
- Otras bandas ANT+ o Bluetooth LE **que envíen intervalos RR**

Elige Auto (ANT+ y BLE), solo ANT+ o solo BLE. TrueHRV recuerda tu banda y puedes olvidarla desde el menú.

**¿Ya tienes la banda conectada a Garmin?** Prueba Sensor del reloj para la HRV matutina. Para conectar directamente, cierra las apps del móvil que usen la banda o prueba ANT+ si es compatible.

> **Aviso para brazaletes que solo envían BPM.** Dispositivos como el brazalete COROS HRM envían la frecuencia cardiaca sin intervalos RR. La HRV no se puede calcular solo con BPM. TrueHRV lo detecta y muestra "¡Sin datos RR!" en vez de inventar un número.

### Señal limpia y honesta

- Descarta latidos fuera de 30 a 200 lpm, latidos que se desvían de la mediana local (Estricto 15%, Normal 20%, Permisivo 25%) y saltos aislados tipo extrasístole.
- Conserva las oscilaciones naturales al respirar despacio, incluida la guía de 6 respiraciones por minuto, en vez de marcarlas como error.
- Nunca puentea latidos rechazados ni huecos de radio, así que no entran diferencias falsas en el rMSSD.
- Muestra rMSSD, ln(rMSSD), SDNN, pNN50, FC en reposo, porcentaje de artefactos y calidad de señal (Buena, Aceptable o Pobre).
- Descarta lecturas con señal pobre (más del 10% de artefactos o menos de 20 latidos válidos) sin guardar ni sincronizar, y te pide revisar la banda y repetir.

### Tu propia línea base, no promedios generales

- **Rango normal de 60 días (SWC).** Usa la media más o menos 0,5 DE de tu propio ln(rMSSD).
- **Línea base móvil de 7 días.** Compara tus últimos días con tu rango normal.
- **Puntuación personal del 1 al 10.** Una vez calibrada, 5,0 es tu media de 60 días.
- **Posición en el rango y página Contexto.** Indica si hoy estás sobre, en o bajo tu rango normal, junto a la variabilidad de 7 días (CV), rMSSD/RR y FC en reposo de 7 frente a 60 días.
- **Confirmación a dos días.** Un día aislado algo bajo sigue en Verde, y una sola caída no basta para el Rojo. Hace falta un segundo día bajo, FC en reposo elevada, tendencia a la baja de 7 días o una subida alta al ponerse de pie.
- Necesita 4 o más días válidos para salir de CALIBRANDO. Los días con enfermedad o lesión quedan fuera de tu línea base.
- Varios días de HRV alta con FC baja dan Ámbar con "revisa comida y carga": puede ser adaptación, pero también fatiga o poca ingesta. No es un diagnóstico.
- El ajuste Métrica de disposición permite usar ln(rMSSD) (por defecto) o ln(rMSSD/RR) normalizada.

### Check-in rápido e impacto de hábitos

Tras cada test, valora sueño, fatiga, agujetas, estrés y disposición física (1 a 5) y añade cualquiera de las 9 etiquetas: Alcohol, Viaje, Enfermo / Malestar, Sesión dura ayer, Cena tardía, Cafeína tardía, Lesión / Dolor, Ciclo menstrual, Ingesta baja / Dieta. Enfermedad y lesión hacen la recomendación más prudente.

La pantalla **Tus etiquetas** (SELECT en la tendencia de 14 días) compara tu rMSSD típico en días con cada etiqueta frente a días sin ella. Necesita al menos 3 días con y 10 sin ella, y excluye enfermedad y lesión. Son asociaciones en tus propios datos, no causas. La pantalla principal muestra tu consistencia de 14 días (por ejemplo, 11/14 días).

O desactiva **Check-in en reloj** en Ajustes para guardar al instante y terminar en 10 segundos en la web con sueño y entrenos pre-rellenados.

### Tus datos, con o sin internet

- **Actividad FIT.** Guardada opcionalmente en Garmin Connect con hasta 19 campos personalizados (0 a 18), entre ellos el origen de la señal y el modelo Bluetooth reconocido, rMSSD, ln(rMSSD), puntuación HRV, FC en reposo, SDNN, pNN50, artefactos, disposición, flujo RR latido a latido, datos ortostáticos y campos de Comparar óptico.
- **Sincronización directa con Intervals.icu.** Envía HRV (rMSSD), SDNN, FC en reposo, disposición, sueño, fatiga, agujetas, estrés y un comentario con la marca TrueHRV en campos propios para respetar la HRV y FC de tu reloj. Los fallos de los dos últimos días se reintentan solos; los más antiguos se envían desde el menú.
- **Restaurar desde Intervals.icu.** Solo restaura días con la marca TrueHRV y nunca sobrescribe días ya guardados en el reloj.
- **TrueHRV Cloud opcional y registro gratuito (TRUE LABS).**
  - Crea tu cuenta gratis: `https://truelabs.jonramos.dev/es/app/`
  - Más información: `https://truelabs.jonramos.dev/es/`
  - Vincula tu reloj: `https://truelabs.jonramos.dev/link`
  - Incluye tendencias de 180+ días, diagramas de Poincaré SD1/SD2, espectro Lomb-Scargle LF/HF, replay de filtro (10 a 35%), subida reanudable (75 días), restaurar en un reloj nuevo e Intervals.icu por deporte.
  - Lab compañero de Zona 2 en entreno (TrueAlpha1): `https://truelabs.jonramos.dev/alpha1/es/`
- **Suite TRUE LABS: combínalo con TrueAlpha1.** Completa tu flujo de recuperación y entrenamiento con **TrueAlpha1**, nuestro campo de datos complementario de Garmin Connect IQ para DFA α1 en vivo (umbrales VT1/VT2) y preparación en calentamiento, integrado con TrueHRV en la suite web unificada TRUE LABS (`https://truelabs.jonramos.dev/alpha1/es/`).
- Funciona 100% offline. Sin analítica ni anuncios.
- Glance con tu último estado en los relojes compatibles (no en la fēnix 5 Plus). Historial y tendencias en el reloj.

### Relojes compatibles

Muchos relojes Garmin con Connect IQ 3.2.0 o superior, entre ellos Forerunner (70, 165, 170, 245, 255, 265, 570, 745, 945, 955, 965, 970), fēnix 5 Plus / 6 / 7 / 8 / 9 / E, Epix 2, Enduro, MARQ, Descent, D2, Approach, Venu, Vivoactive 5 / 6 e Instinct AMOLED y Solar. Incluye iconos de alta resolución para pantallas AMOLED. Consulta la lista de dispositivos de esta página para tu modelo exacto.

### Aviso legal

TrueHRV es una herramienta de bienestar y entrenamiento. No es un producto sanitario, y no diagnostica, trata ni previene ninguna enfermedad. No la uses para tomar decisiones médicas. Si te encuentras mal, notas dolor torácico, mareo o desmayo al ponerte de pie, o un ritmo cardiaco anormal, detén la prueba y consulta a un profesional sanitario. Levántate con cuidado si eres propenso a los mareos.

TrueHRV es una app independiente. No está afiliada, respaldada ni patrocinada por Garmin, Polar, Wahoo, COROS ni Intervals.icu. Todos los nombres de productos y empresas son marcas de sus respectivos propietarios y se usan solo para indicar compatibilidad.

---

## Novedades de la v1.11.0

Sensor del reloj puede hacer el test ortostático y la HRV matutina. Puedes cambiar antes del primer latido válido. Las lecturas WATCH mantienen su propia línea base.

En un reloj vinculado a Cloud que admite Comparar óptico, Grabación de diagnóstico captura 60 segundos y envía el resultado al Lab óptico. No guarda una lectura matutina.

Si un dispositivo Bluetooth solo envía pulsaciones por minuto, la búsqueda sigue con otras bandas. Una banda ya fijada se mantiene si pausan los intervalos RR.

Una repetición del mismo día conserva su propia puntuación si cambias la métrica de disposición mientras el reloj aún recalcula el historial.

## Palabras clave

HRV, VFC, variabilidad de la frecuencia cardiaca, recuperación, disposición,
test ortostático, HRV matutina, estrés, FC en reposo, banda pectoral, rMSSD,
SDNN, pNN50, Polar H10, Garmin HRM, Wahoo TICKR, ANT+, Bluetooth,
Intervals.icu, carga de entrenamiento, línea base

## Soporte

Web: https://truelabs.jonramos.dev/es/
Registro gratis Cloud: https://truelabs.jonramos.dev/es/app/
Vincular reloj: https://truelabs.jonramos.dev/link
Lab de Zona 2 TrueAlpha1: https://truelabs.jonramos.dev/alpha1/es/
Contacto: jonurnieta@gmail.com
Política de privacidad: https://truelabs.jonramos.dev/es/privacy/ (también en `PRIVACY.md`)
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
