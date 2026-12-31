# TrueHRV v1.11.1 · Guía de usuario

Español primero · [English summary at the bottom](#english-summary)

TrueHRV es una herramienta de bienestar y entrenamiento, **no un producto
sanitario**. No diagnostica ni trata ninguna condición. No está afiliada a
Garmin, Polar, Wahoo, COROS ni Intervals.icu.

## Índice

1. [Qué necesitas](#1-qué-necesitas)
2. [Configurar la Polar H10](#2-configurar-la-polar-h10)
3. [Primer emparejamiento con el reloj](#3-primer-emparejamiento-con-el-reloj)
4. [Protocolo matutino](#4-protocolo-matutino)
5. [Test ortostático](#5-test-ortostático)
6. [Check-in y etiquetas](#6-check-in-y-etiquetas)
7. [Interpretar Verde / Ámbar / Rojo](#7-interpretar-verde--ámbar--rojo)
8. [Ajustes](#8-ajustes)
9. [Intervals.icu](#9-intervalsicu)
10. [Campos FIT](#10-campos-fit)
11. [Solución de problemas](#11-solución-de-problemas)
12. [English summary](#english-summary)

---

## 1. Qué necesitas

- Un reloj Garmin compatible (Connect IQ 3.2.0 o superior).
- La app **TrueHRV** instalada desde [Garmin Connect IQ Store](https://apps.garmin.com/apps/b790225f-3cf1-43fa-ad95-859e65c1fbe1).
- En modo Auto, usa una **banda con intervalos RR** por ANT+ o Bluetooth LE,
  como Polar H10, Garmin HRM-Pro o Wahoo TICKR.
- Para ambos protocolos puedes elegir **Ajustes, Modo de sensor, Sensor
  del reloj**. Garmin puede aportar intervalos de una banda conectada o de
  la muñeca, que puede ser menos precisa. No identifica el sensor de cada
  latido. TrueHRV guarda estas lecturas como `WATCH` y mantiene una línea
  base independiente de la banda directa.
- Si la búsqueda directa tarda 20 segundos o la banda no envía intervalos,
  pulsa **START** para abrir el aviso de Sensor del reloj. Pulsa **START**
  de nuevo para confirmar o **BACK** para seguir buscando la banda.
  Solo puedes cambiar antes del primer latido válido.
- Brazaletes que solo envían BPM (por ejemplo COROS HRM) **no sirven**: sin RR
  no hay HRV. El reloj mostrará "¡Sin datos RR!".

### Qué modelo se guarda

En una conexión Bluetooth directa, TrueHRV reconoce la Polar H10 y el Polar
Verity Sense por el nombre que anuncian. Guarda un código de modelo, sin el
identificador del dispositivo. La H10 es una banda pectoral de ECG. El Verity
Sense es óptico y puede llevarse en el brazo o en la sien, así que su posición
queda sin especificar. El reconocimiento del modelo no garantiza que envíe RR.

Si solo se conoce el número ANT+ o Garmin selecciona el sensor, el modelo queda
sin identificar. En Auto, una H10 que conecte por ANT+ aparecerá como sensor
externo sin modelo. Si quieres identificarla, elige Solo BLE antes de medir.

## 2. Configurar la Polar H10

La H10 puede hablar con el reloj por **ANT+** o por **Bluetooth LE**. Elige
una de estas dos rutas. Los nombres exactos de los menús de Polar Beat
pueden variar según la versión de la app y del firmware.

Antes de empezar:

1. Actualiza el firmware de la H10 desde Polar Beat (o Polar Flow).
2. Humedece los electrodos de la banda y colócala bien ajustada bajo el
   pecho. Una mala piel-contacto produce artefactos.

### Opción A. ANT+ (recomendada para el reloj)

ANT+ no se "empareja" y no compite con el móvil.

1. En Polar Beat, abre **Dispositivos**, luego **H10**, luego **Ajustes**.
2. Activa la transmisión **ANT+** si aparece (en algunos firmwares ya viene
   activa).
3. Cierra Polar Beat o desconecta la H10 del móvil si quieres probar sin
   interferencias.
4. En TrueHRV pon **Modo de sensor externo = ANT+ Only** (o Auto).

### Opción B. Bluetooth LE con Dual-BLE

Una H10 normal acepta una sola conexión BLE. Si el móvil (Polar Beat u otra
app) ya está conectado, el reloj no podrá conectarse.

1. En Polar Beat, abre **Dispositivos**, luego **H10**, luego **Ajustes** y activa
   **Bluetooth dual** (Dual Bluetooth), si tu firmware lo ofrece. Así la H10
   admite dos conexiones BLE a la vez: móvil y reloj.
2. Si no tienes esa opción, cierra Polar Beat por completo y desactiva el
   Bluetooth de otros dispositivos cercanos que puedan estar conectados a la
   banda.
3. En TrueHRV pon **Modo de sensor externo = BLE Only** (o Auto).

> **Consejo.** Si Polar Beat tiene la H10 conectada para grabar, el reloj puede
> quedarse en "Buscando banda". Cierra la app del móvil y vuelve a intentarlo.

## 3. Primer emparejamiento con el reloj

1. Colócate la banda. Humedece los electrodos.
2. Abre TrueHRV en el reloj y pulsa **START**.
3. La pantalla muestra "Buscando banda". En modo Auto el reloj busca ANT+ y BLE
   a la vez y se conecta al primer sensor válido.
4. Al recibir el primer RR comienza la estabilización (por defecto 10 s) y
   después la medición.
5. TrueHRV recuerda el sensor. Si la banda ANT+ guardada no responde en 30 s,
   el reloj busca cualquier banda ANT+ y guarda la que conecte. Para cambiar
   de banda al instante usa en el menú **Olvidar sensor**.
6. Si tras 20 s no encuentra ninguna banda, el título pasa a "Aún sin banda" y
   la línea inferior va mostrando qué probar (ver
   [Solución de problemas](#banda-no-encontrada)).

En Ajustes puedes ver la banda guardada junto a la opción para olvidarla.
Si falla el enlace Bluetooth, el reloj espera 20 s antes de volver a probar
esa banda. Durante la medición, un aviso indica si intenta reconectar.

## 4. Protocolo matutino

Lo mejor es medir **cada día en las mismas condiciones**.

1. Mide justo al despertar, tras ir al baño si lo necesitas, antes del café y
   antes de mirar el móvil.
2. Túmbate boca arriba y quédate quieto. Respira con normalidad, sin hablar.
3. Elige la duración en ajustes: **60 s** (por defecto), 90 s, 120 s o 180 s. Mantén
   siempre la misma.
4. Pulsa START. Tras la estabilización (0, 10, 15, 30, 45 o 60 s) empieza la
   medición. Si tu protocolo anterior incluía un minuto de reposo antes de
   grabar, elige 60 s y mantenlo. El reloj vibra al comenzar y al terminar.
5. Responde el check-in (sueño, fatiga, agujetas, estrés, disposición) y marca
   las etiquetas que apliquen. `BACK` vuelve a la pregunta anterior (también
   desde el menú de etiquetas); en la primera pregunta, `BACK` (o `MENU` en
   cualquier pregunta) pide confirmación para omitir el check-in (o desactiva
   **Check-in en reloj** en Ajustes si prefieres hacerlo más rápido en la web).
6. Revisa el resumen (3 páginas, o 4 en test ortostático): pantalla principal
   con rMSSD, puntuación 1-10, posición respecto a tu rango normal, calidad y
   recomendación; **Detalles** (ln(rMSSD), baseline 7d, rango 60d, SDNN,
   pNN50); y **Contexto** (CV 7d, rMSSD/RR en %, FC en reposo 7d vs 60d ± DE y
   días de baseline).

Si activas **Respiración guiada (6/min)**, el reloj marca "Inhalar / Exhalar".
Usa esa opción siempre o nunca, no a veces.

**Calidad de la señal.**

| Calidad | Criterio |
|---|---|
| Buena | menos del 5% de artefactos |
| Regular | 5% a 10% de artefactos |
| Pobre | más del 10% de artefactos, o menos de 20 latidos válidos |

Las lecturas con más del 10% de artefactos, o marcadas como **Enfermo** o
**Lesión**, **no cuentan** para tu línea base (media de 7 días, rango de 60
días ni días de calibración).

Si una medición termina con calidad **Pobre** (en cualquiera de las fases si es
ortostática), TrueHRV **la descarta**: no pasa al check-in, no muestra cifra de
HRV ni recomendación Verde/Ámbar/Rojo, no guarda el registro diario ni la
actividad FIT y no sincroniza con Intervals.icu. En su lugar muestra la pantalla
**Señal pobre** con el motivo para que revises el ajuste del reloj o la banda y repitas la medición.

**Calibración.** Necesitas **4 días válidos** para obtener recomendación. Hasta
entonces verás CALIBRANDO (BUILDING). Con 7 o más días el sistema detecta
caídas severas. Un rango de 60 días sólido llega con las semanas.

## 5. Test ortostático

Mide cómo responde tu sistema nervioso autónomo al ponerte de pie. Úsalo
unas veces por semana o cuando quieras más información. Activa el protocolo
en ajustes: **Protocolo de test = Test ortostático**.

Fases:

1. **Supino** (90 s o 120 s, por defecto 120 s): túmbate, quieto, respiración
   normal.
2. **Levántate ahora (15 s)**: cuando el reloj vibre dos veces, ponte de pie
   con calma. La cuenta atrás de 15 s deja que la frecuencia cardiaca se
   asiente. El reloj anota la FC máxima.
3. **De pie** (90 s o 120 s): quieto, de pie, sin hablar ni caminar.

El reloj vibra al comenzar cada fase. Se guarda un lap en el FIT al pasar de
supino a la transición.

Sensor del reloj permanece activo en las tres fases. Los intervalos de la
transición cuentan para la FC máxima y se excluyen del cálculo de HRV.
Para calcular la HRV hacen falta al menos 20 latidos válidos en cada fase
de reposo y al menos un par consecutivo sin interrupciones en cada una.

**Resultados que verás.**

- rMSSD y FC en supino y de pie.
- **FC máxima** al levantarte.
- **ΔFC** = FC de pie − FC en supino. Cuando acumulas **5 o más** tests
  ortostáticos válidos en los últimos 60 días, la pantalla muestra también
  cuánto se desvía el ΔFC de hoy frente a tu media (`+X vs tu media`, solo
  informativo; no cambia los umbrales de aviso).

**Cómo interpretarlos.**

| Señal | Lectura habitual |
|---|---|
| ΔFC por debajo de 25 lpm | Respuesta dentro de lo habitual en el algoritmo |
| ΔFC de 25 lpm o más | Respuesta marcada. TrueHRV sube a **Ámbar** |
| ΔFC de 28 lpm o más **y** ln(rMSSD) bajo tu rango | Estrés ortostático. TrueHRV marca **Rojo** |
| rMSSD de pie mucho menor que en supino | Normal en parte. Compáralo con tus propios días |

Lo importante es la **tendencia contra tus propios valores**, no comparar con
otras personas. Un ΔFC alto un solo día tras dormir mal o beber alcohol no es
alarmante. Si se repite varios días, tómalo como señal de fatiga acumulada.

> **Seguridad.** Si sientes mareo, visión borrosa, dolor torácico o
> palpitaciones al ponerte de pie, siéntate o túmbate y detén la prueba.
> Consulta a un profesional sanitario si ocurre con frecuencia.

## 6. Check-in y etiquetas

Puntuaciones 1 a 5: **sueño, fatiga, agujetas, estrés y disposición física**.

Si has vinculado TrueHRV Cloud, sus interruptores personalizados aparecen
en **Etiquetas de hábitos**. Marca los que se apliquen ese día. El reloj
actualiza la configuración del check-in al abrir la app.

**9 etiquetas.**

| Etiqueta | Uso |
|---|---|
| Alcohol | Bebiste ayer |
| Viaje | Viaje o cambio de huso horario |
| Enfermo / Malestar | Resfriado, fiebre, malestar |
| Sesión dura ayer | Entrenamiento muy exigente ayer |
| Cena tardía | Comida pesada o tardía |
| Cafeína tardía | Cafeína por la tarde o noche |
| Lesión / Dolor | Lesión o dolor |
| Ciclo menstrual | Fase del ciclo que quieras registrar |
| Ingesta baja / Dieta | Comiste poco o estás en déficit |

**Enfermo** y **Lesión** cambian la recomendación: con Enfermo y una caída de
HRV o FC en reposo elevada, el resultado es **Rojo**. Si no, es **Ámbar**.
Lesión da **Ámbar**. Además, los días marcados como Enfermo o Lesión se excluyen
del cálculo de tu línea base de 7 y 60 días para no distorsionar tu rango normal.
**Ingesta baja** no cambia la recomendación ni sale de la línea base: sirve para
ver en **Tus etiquetas** y en el Lab cómo se mueve tu HRV esos días.

**Tus etiquetas (Tag Insights) y consistencia.**

- **Tus etiquetas.** Desde la pantalla **Tendencia** (pulsa `DOWN` desde la
  pantalla principal; su título cuenta los días dibujados, hasta `14d`), pulsa
  **SELECT (START)** o toca la pantalla para abrir
  **Tus etiquetas**; pulsa **BACK** para volver a Tendencia (y `UP`/`DOWN`
  para desplazarte si hay más de 4 etiquetas). Muestra el **cambio típico** de
  rMSSD en los días con cada etiqueta (excepto Enfermo y Lesión; Ingesta baja sí aparece) frente a tus
  días válidos sin esa etiqueta, ordenadas por magnitud (p. ej.
  `Alcohol -14% (n=5)*`). Solo utiliza lecturas aptas para la línea base (buena
  calidad, sin Enfermo ni Lesión) y exige al menos **3 días con la etiqueta** y
  **10 días sin ella**; marca con `*` cuando la muestra es baja (`< 6` días).
  Estos porcentajes describen **asociaciones observadas en tus propios datos**,
  no relaciones de causa y efecto.
- **Indicador de consistencia (14 días).** La pantalla principal muestra cuántos
  días naturales has medido en los últimos 14 días (p. ej. `11/14 días`; en los
  relojes que guardan 7 días, los últimos 7: `6/7 días`), y se
  colorea en **ámbar** si has registrado menos de 5 de los últimos 7 días.

## 7. Interpretar Verde / Ámbar / Rojo

TrueHRV usa tu **ln(rMSSD)**. Tu **rango normal (SWC)** es la media de los
últimos 60 días ± 0,5 desviaciones estándar (con una DE mínima de 0,08 para
evitar rangos demasiado estrechos).

**Puntuación 1-10 relativa al atleta y posición en el rango.**

- Una vez calibrado (**4+ días válidos**), la puntuación 1-10 es relativa a tu
  propio baseline de 60 días: `5,0 + 2,5 × z` (acotada entre 1,0 y 10,0), donde
  `z = (ln(rMSSD) hoy − media 60d) / DE efectiva`. Así, `5,0/10` coincide con
  tu media habitual, `7,5/10` es +1 DE y `2,5/10` es −1 DE. Esta misma
  puntuación se muestra en el anillo, el glance, el historial, el campo FIT
  `hrv_score` y se envía a Intervals.icu como `readiness` (escala 10-100).
- Mientras estás en **CALIBRANDO** (< 4 días válidos), la puntuación usa la
  fórmula absoluta anterior `(ln(rMSSD) − 1,5) × 2` (1,0-10,0). Los registros
  antiguos ya guardados conservan su puntuación absoluta original.
- Cuando estás calibrado, la pantalla principal del resumen indica también si
  hoy estás **Sobre tu rango normal**, **En tu rango normal** o **Bajo tu rango
  normal** (solo informativo; no altera el color ni el código de recomendación).
- La página **Contexto** del resumen añade estabilidad semanal (**CV 7d**,
  coeficiente de variación de tu ln(rMSSD) con 4+ días válidos en los últimos
  7 días, o `n/d (<4)`), **rMSSD/RR (%)** (rMSSD normalizado por el intervalo RR
  medio), **FC 7d** frente a **FC 60d** (`media +/- DE`) y el total de **días
  baseline**.

| Color | Texto en el reloj | Qué hacer |
|---|---|---|
| Verde | PROCEED | Entrena según lo planificado |
| Ámbar | REDUCE | Baja la intensidad: rodaje suave, técnica, movilidad |
| Rojo | REST | Descanso o recuperación activa muy ligera |
| Azul | BUILDING | Aún no hay suficientes días. Sigue midiendo |

**Qué activa cada color (resumen).**

- **Rojo**: ln(rMSSD) más de 1 DE por debajo de tu media **dos días seguidos**
  (con 7+ días); o
  línea base de 7 días (con al menos 3 días válidos en los últimos 7) y hoy
  ambos bajo tu rango; o ΔFC ortostática de 28+ con HRV baja; o etiqueta
  Enfermo con HRV baja o FC en reposo elevada.
- **Ámbar**: hoy más de 1 DE por debajo de tu media, o hoy y el día anterior
  bajo el rango (un solo día algo bajo no cambia el color; la pantalla sigue
  indicando "Bajo el rango normal"); tendencia de 7 días baja (con al menos 3 días
  válidos en los últimos 7); FC en reposo por encima de media + 1,5 DE; ΔFC
  ortostática de 25+; etiqueta Enfermo o Lesión; **HRV alta con FC en reposo
  baja varios días** (hoy, el día anterior y la media de 7 días por encima de
  tu rango, y la FC de 7 días más de 1 DE por debajo de tu media, con 7+
  días): el reloj muestra "HRV alta, FC baja: revisa comida y carga"; fatiga
  alta con sueño pobre y HRV bajo la media.
- **Verde**: nada de lo anterior.

**Reglas prácticas.**

- Una sola lectura no decide: un día algo bajo no cambia el color, hace falta
  que el día anterior también lo estuviera (como máximo 3 días antes). Mira la
  tendencia de varios días.
- Ámbar con una causa clara (alcohol, mal sueño, viaje) suele ser puntual.
- Ámbar por **HRV alta con FC baja** no es una alerta de enfermedad ni un
  diagnóstico. Puede ser buena adaptación (por ejemplo en una descarga), pero
  también fatiga acumulada o comer menos de lo que gastas: con un RR más largo
  el rMSSD sube aunque no estés más recuperado. Revisa cuánto comes y cómo te
  sienta la carga.
- Rojo dos o más días seguidos: prioriza sueño y descanso. Si además hay
  síntomas, consulta a un profesional sanitario.
- Verde no es permiso para ignorar cómo te sientes.

## 8. Ajustes

Se cambian desde la configuración de la app en Garmin Connect (o Garmin
Express) y algunos desde el menú del reloj.

| Ajuste | Opciones | Por defecto |
|---|---|---|
| Protocolo de test | HRV matutina / Test ortostático | Matutina |
| Duración de la medición | 60 / 90 / 120 / 180 s | 60 s |
| Longitud de fase ortostática | 90 + 90 s / 120 + 120 s | 120 s |
| Estabilización | 0 / 10 / 15 / 30 / 45 / 60 s | 10 s |
| Modo de sensor | Auto / ANT+ / BLE / Sensor del reloj | Auto |
| Filtro de artefactos | Estricto 15% / Normal 20% / Permisivo 25% | Normal |
| Respiración guiada | Sí / No | No |
| Guardar actividad FIT | Sí / No | Sí |
| Comparar óptico | Sí / No | Sí |
| Grabación de diagnóstico | Menú Cloud, si el reloj está vinculado | No aplica |
| Check-in en reloj | Sí / No | Sí |
| Métrica de disposición | ln(rMSSD) / Normalizada ln(rMSSD/RR) | ln(rMSSD) |
| Sincronizar con Intervals.icu | Sí / No | No |

**Relojes con poca memoria.** En el Forerunner 245, fēnix 6 / 6S y Enduro
(la clase de 128 KB) TrueHRV guarda solo los **últimos 7 días**; en el resto
de relojes se guardan 75. Con 7 días Insights no tiene datos suficientes, así
que en esos relojes no se abre (**SELECT** en Tendencia no hace nada), y el
rango normal se calcula con esos 7 días. Si ya
tenías más días guardados, al abrir la app se conservan los 7 más recientes.

**Métrica de disposición.** Con **ln(rMSSD)** el color y la puntuación se
deciden sobre tu HRV tal cual. Con **Normalizada ln(rMSSD/RR)** se decide sobre
el rMSSD dividido por el intervalo RR medio, que quita la parte de la subida
de HRV que solo se debe a una FC más baja (y la bajada que solo se debe a una
FC más alta; la regla de FC en reposo elevada sigue avisando). Las pantallas y
gráficos siguen mostrando ln(rMSSD). Al cambiarla se vuelve a puntuar todo el
historial del reloj y de TrueHRV Cloud; los días ya enviados a Intervals.icu
conservan el valor con el que se subieron. En Lab (Mis datos, luego Métrica de
readiness) puedes seguir al reloj o elegir otra métrica solo para Lab; el
reloj mantiene su ajuste, así que ese día los dos pueden dar consejos
distintos. La alerta de HRV alta con FC baja
usa siempre ln(rMSSD).

### Grabación de diagnóstico

En un reloj vinculado a Cloud que admite Comparar óptico, el menú Cloud ofrece
**Grabación de diagnóstico**. Tras RR válidos de la banda, el reloj espera
10 segundos, captura 60 segundos y envía el resultado al Lab óptico. Esa
captura no guarda una lectura matutina, ni actividad FIT, ni entrada en
Intervals.icu.

### Comparación óptica simultánea

En Forerunner 245, fēnix 6, fēnix 6S y Enduro, el historial es de solo lectura y no está disponible Comparar óptico. Sensor del reloj está disponible para ambos protocolos.

El ajuste **Comparar óptico** (`recordOpticalCompare`, activado por defecto y desactivable en Ajustes)
registra una segunda señal de Garmin durante la fase tumbada de una medición
con banda directa. Si vinculas TrueHRV Cloud, también se envían los intervalos
crudos en `optical.rr`. Esta comparación se desactiva al medir con Sensor del
reloj. Los pasos siguientes solo son necesarios para comparar banda y muñeca.

- **Requisito en el reloj Garmin.** Antes de medir, abre **Sensores y
  accesorios** y pon cada banda pectoral guardada (ANT+ y Bluetooth) en
  Estado Desactivado. Una banda en Estado Activado sigue contando aunque
  esté apagada, no se lleve puesta o no esté conectada. Mantén la banda
  puesta en el pecho. TrueHRV conecta con la banda directamente por su
  propio canal ANT+/BLE. Si la banda sigue en Estado Activado, Garmin
  puede reenviar los intervalos de la banda por el callback óptico del
  sistema en lugar de los de la muñeca.
- **Exclusión de duplicados y calidad.** TrueHRV comprueba los sensores nativos
  activos y compara 1 a 1 toda la secuencia bruta de intervalos ópticos frente
  a la banda en supino (incluidos los latidos rechazados). Si ambas secuencias
  son idénticas (`issues & 32`), o si el emparejamiento no se puede verificar o
  muestra una banda nativa activa (`setup != 3`, `issues & 16`), o si hay
  huecos o cobertura incompleta, los resúmenes `optical_rmssd` y `optical_rhr`
  se descartan (`null`) para no contaminar la comparativa.
- **Con banda directa.** Los datos de comparación nunca modifican
  `rmssd`, `rhr`, la puntuación, el baseline de 7/60 días, la recomendación
  Verde/Ámbar/Rojo ni el historial guardado en el reloj.

### Historial: eliminar lecturas

En los modelos con borrado disponible, en la pantalla **Historial** (`UP` desde la pantalla principal, o `DOWN` desde
**Tendencia 14d**) la lectura seleccionada aparece resaltada.

- **START** o un toque sobre la lectura seleccionada (o sobre la línea de ayuda)
  elimina esa lectura; un toque en otra fila la selecciona primero. **MENU**
  elimina todas. Siempre pide confirmación y no se borra nada si respondes que
  no o pulsas BACK.
- Eliminar solo la quita **del reloj**: la actividad FIT en Garmin Connect y la
  entrada de Intervals.icu permanecen.
- **Restaurar desde Intervals** vuelve a traer los días que ya se habían
  subido, aunque los hayas eliminado del reloj.
- Eliminar días cambia tu línea base, el rango normal de 60 días y la línea de
  constancia de 14 días; con menos de 4 días válidos la línea base vuelve a
  **CALIBRANDO**. El consejo y la puntuación de la última lectura que queda se
  recalculan.

## 9. Intervals.icu

La sincronización se hace **directamente desde el reloj**, a la API de
Intervals.icu, con tu propia clave. No pasa por ningún servidor del
desarrollador. Necesitas el móvil conectado al reloj por Bluetooth.

1. En Intervals.icu abre **Settings**, luego **Developer Settings**, y pulsa
   **Generate API Key**. Cópiala.
2. En ese mismo lugar verás tu **Athlete ID** (empieza por "i", por ejemplo
   `i12345`). Con `0` TrueHRV usa tu propio usuario.
3. En Garmin Connect, ajustes de TrueHRV:
   - Activa **Sync to Intervals.icu**.
   - Pega la **API Key**.
   - Deja **Athlete ID = 0** o escribe el tuyo.
4. Guarda. Tras la siguiente medición, el resumen mostrará
   "Sync: OK". Si el envío falla (por ejemplo, el móvil no estaba cerca),
   quedará "Pend." y se reintentará automáticamente al abrir la app con el
   móvil conectado, para las mediciones de los dos últimos días.
   Para días más antiguos usa **Sincronizar Intervals** en el menú del
   reloj, que envía por lotes todos los días pendientes.

Antes de escribir una medición, el reloj consulta su día en Intervals.icu y
reemplaza solo su propia línea `TrueHRV` en las notas del día: lo que hayas
escrito tú en Intervals.icu se queda. En un reintento, si el día ya tiene la
línea `TrueHRV` con el mismo rMSSD (porque la escribió TrueHRV Cloud, por
ejemplo), la da por enviada y no vuelve a escribir ese día. Si no consigue leer
el día, no lo escribe: la medición queda "Pend." y se reintenta más tarde.

**Con TrueHRV Cloud.** Si el reloj está vinculado y en la web tienes
Intervals.icu conectado con la opción **Enviar mediciones nuevas, check-in y
etiquetas a Intervals.icu** activada, el servidor también envía a
Intervals.icu las mediciones nuevas de los dos últimos días al recibirlas.
Espera un minuto para dar prioridad al reloj y no escribe un día que ya
tenga esa medición, así que el día se escribe una sola vez.

**Qué se envía (Wellness del día).** HRV (rMSSD), SDNN, FC en reposo,
readiness, y si respondiste el check-in: sueño, fatiga, agujetas y estrés.
En las notas (`comments`) TrueHRV escribe una sola línea, que empieza con la
marca `TrueHRV` seguida de las etiquetas y, en el test ortostático, un
resumen supino / de pie / FC máxima / ΔFC. Tus propias notas se conservan;
la línea de TrueHRV va al final.

**Conservar las mediciones del dispositivo.** Antes del primer envío,
conecta Intervals.icu en el Lab y sincroniza. El Lab crea automáticamente
`TrueHrvRmssd`, `TrueHrvSdnn` y `TrueHrvRhr`. Deja activados los campos
de HRV y FC en reposo de Garmin Connect o de tu dispositivo para comparar
ambas fuentes en el Lab.

**Restaurar historial desde Intervals.icu.** Si cambias de reloj o reinstalas
la app, abre el menú de TrueHRV en el reloj y pulsa **Restaurar desde
Intervals**. El reloj descarga los últimos 75 días en bloques de 15 días (o
día a día automáticamente en relojes que no pueden leer listas JSON, en cuyo
caso puede tardar unos minutos) e importa **únicamente los días cuyo comentario
lleva la marca `TrueHRV`** con rMSSD positivo, sin sobrescribir días guardados.
Las nuevas lecturas usan los campos de TrueHRV. Solo las lecturas antiguas
con marca de TrueHRV se restauran desde los campos integrados.
Si ningún día lleva la marca, el menú muestra **0 días TrueHRV**: las
lecturas que guardas en Intervals.icu desde otra app (Kubios en `hrv` o en un
campo personalizado) no se restauran así. Para esas, usa **Restaurar de la
nube** (abajo).

Al restaurar lecturas antiguas, el reloj omite los campos integrados
que hayas asignado a otra fuente en la web.

**Restaurar historial desde TrueHRV Cloud.** Con el reloj vinculado, el menú
de TrueHRV tiene **Restaurar de la nube**, que se ejecuta además una vez nada
más vincular el reloj. Descarga del portal los últimos 75 días en bloques de
15, la última medición de cada día (la misma que muestra la web), y añade los
días que el reloj no tiene todavía, ya marcados como enviados. Así llegan al
reloj también las lecturas importadas en la web (mapeo de campos de
Intervals.icu, HRV4Training). No está en los relojes sin sincronización con
TrueHRV Cloud: Forerunner 245, fēnix 6 / 6S, Enduro e Instinct 3 Solar 45 mm.

La clave API es privada. No la compartas ni la publiques.

## 10. Campos FIT

Con "Guardar actividad FIT" activo, cada test se guarda como actividad
genérica en Garmin Connect con hasta 19 campos (0 a 18):

| # | Campo | Unidad |
|---|---|---|
| 0 | rmssd | ms |
| 1 | ln_rmssd | ln |
| 2 | hrv_score | pts |
| 3 | resting_hr | bpm |
| 4 | sdnn | ms |
| 5 | pnn50 | % |
| 6 | artifacts | % |
| 7 | readiness (0 construyendo, 1 verde, 2 ámbar, 3 rojo) | nivel |
| 8 | rr_interval (flujo latido a latido) | ms |
| 9 | stand_rmssd (solo ortostático) | ms |
| 10 | stand_hr (solo ortostático) | bpm |
| 11 | peak_hr (solo ortostático) | bpm |
| 12 | delta_hr (solo ortostático) | bpm |
| 13 | optical_rmssd (solo con Comparar óptico y sin avisos) | ms |
| 14 | optical_rhr (solo con Comparar óptico y sin avisos) | bpm |
| 15 | optical_setup (máscara de bits, solo con Comparar óptico) | nivel |
| 16 | optical_issues (máscara de bits, solo con Comparar óptico) | nivel |
| 17 | sensor_source | 0 desconocido, 1 ANT+, 2 BLE, 3 OPT, 4 WATCH |
| 18 | sensor_model | 0 desconocido, 1 Polar H10, 2 Polar Verity Sense |

La actividad FIT se cierra y guarda en cuanto termina la medición (antes del check-in), de modo que el tiempo total y la gráfica de intervalos RR en Garmin Connect reflejen solo la medición y no el tiempo del check-in. Por ello, el campo `readiness` (campo 7) del archivo FIT guarda la evaluación provisional previa a las etiquetas y puntuaciones subjetivas, mientras que el resumen del reloj, el historial y Intervals.icu sí incluyen tu check-in y tus etiquetas.

**Comprobación manual de Sensor del reloj.** Elige Sensor del reloj en
Ajustes o confirma el atajo durante la búsqueda de banda. Prueba ambos
protocolos. Tras cada lectura válida, comprueba el historial antes de hacer
otra el mismo día. Debe indicar `WATCH` o `W` si falta espacio. En el resumen
ortostático comprueba las dos fases y la FC máxima. Con **Guardar actividad
FIT** activo, verifica `sensor_source = 4` (campo 17) y los campos 9-12 en
el test ortostático. Sincroniza con Intervals.icu y comprueba la nota
`Sensor: WATCH`. Repite con banda directa y comprueba que las líneas base
se mantienen separadas. Una medición descartada por señal pobre no debe
aparecer en el historial, FIT ni Intervals.icu.

## 11. Solución de problemas

| Problema | Causa probable | Solución |
|---|---|---|
| Se queda en "Buscando banda" o "Aún sin banda" | Banda seca, sin batería o ya conectada al móvil | Ver [Banda no encontrada](#banda-no-encontrada) |
| Polar H10 no aparece por BLE | Solo admite una conexión BLE | Activa Bluetooth dual en Polar Beat o usa ANT+ |
| Polar H10 no aparece por ANT+ | ANT+ desactivado, o el reloj no tiene ANT+ | Activa ANT+ en Beat. Prueba modo BLE Only |
| "¡Sin datos RR!" | El sensor solo envía BPM (p. ej. COROS HRM) | Usa una banda que transmita RR |
| Señal pobre o muchos artefactos | Contacto malo, movimiento, hablar, piel seca | Humedece, ajusta la banda, quédate quieto y pulsa Repite la medición. Prueba filtro Estricto |
| Conecta a otra banda cercana | Modo Auto elige el primer sensor | Usa Olvidar sensor, aleja otras bandas y elige ANT+ o BLE |
| Sigue en CALIBRANDO | Menos de 4 días válidos | Mide a diario. Las mediciones con señal pobre (>10% de artefactos o <20 latidos válidos) se descartan y las lecturas con etiqueta Enfermo/Lesión no cuentan |
| Sync: Pend. | Sin móvil conectado, API key mal o sin internet | Conecta el móvil, revisa la clave y usa Sincronizar Intervals |
| Números distintos a otra app | Otro algoritmo, duración o filtro | Compara solo con tus propias lecturas de TrueHRV, mismas condiciones |
| No veo la actividad en Garmin Connect | FIT desactivado o falta sincronizar el reloj | Activa "Guardar actividad FIT" y sincroniza el reloj |

### Banda no encontrada

Si Garmin ya tiene conectada la banda, o la búsqueda directa no encuentra RR,
tras 20 segundos puedes pulsar START y confirmar el uso del Sensor del reloj
en cualquiera de los dos protocolos. BACK mantiene la búsqueda directa por
ANT+ o Bluetooth. Prueba estos pasos para conectar la banda directamente.

1. **Humedece los electrodos** y colócate la banda. Muchas bandas (Garmin HRM
   600, HRM-Pro, Polar H9/H10) no transmiten hasta detectar el pulso.
2. **Libera la banda del móvil.** Una banda Bluetooth conectada a una app del
   móvil (Garmin Connect, Polar Beat/Flow, Zwift, Strava…) suele dejar de anunciarse y
   TrueHRV no la ve. Cierra esa app o apaga el Bluetooth del móvil durante la
   medición. Si Garmin Connect muestra la banda como "Conectada", es que la
   tiene el móvil.
3. **Prueba Protocolo sensor: Solo ANT+.** Las bandas que también emiten ANT+
   (Garmin HRM 600, HRM-Pro, HRM-Dual, Polar H9/H10 con ANT+ activado, Wahoo
   TICKR) funcionan por ANT+ aunque el móvil tenga su conexión Bluetooth. En
   Solo ANT+ el reloj tampoco busca por Bluetooth a la vez.
4. **Una banda solo Bluetooth (p. ej. Polar H7)** necesita el modo Auto o Solo
   BLE, y no puede estar conectada al móvil.
5. **Olvidar sensor** en el menú, si cambiaste de banda y quieres que la busque
   ya (sin esperar los 30 s).

Si algo no se resuelve, contacta en jonurnieta@gmail.com indicando modelo de
reloj, banda, versión de TrueHRV y el protocolo de sensor elegido.

---

# English summary

**TrueHRV** uses a direct chest strap by default. For either protocol, select
**Settings, Sensor Mode, Watch Sensor** to use an already connected strap
or the wrist through Garmin. Lie still on your back. Wrist timing may be less
precise. Garmin does not identify the sensor per beat. Readings labeled
`WATCH` use a separate baseline. Watch Sensor also works for all orthostatic
phases: supine, the 15-second transition and standing.
If direct search has no RR intervals, choose Watch Sensor before the first
recorded beat with **START**, or press **BACK** to keep searching for a strap.
Valid Watch Sensor and direct-strap readings are saved and counted only in
their own baselines.
Optical Compare can record a secondary stream during direct strap measurements.
It is a wellness tool, not a
medical device, and is not affiliated with Garmin, Polar, Wahoo, COROS or
Intervals.icu.

**Install.** [Garmin Connect IQ Store](https://apps.garmin.com/apps/b790225f-3cf1-43fa-ad95-859e65c1fbe1).

**Straps.** Polar H10 / H9 / Verity Sense, Garmin HRM-Pro / HRM-Dual, Wahoo
TICKR. The strap must send RR intervals. BPM-only armbands (e.g. COROS HRM)
show "No RR Intervals!".

**Polar H10 setup (Polar Beat).**

- *ANT+:* enable ANT+ transmission in the H10 settings, set TrueHRV sensor
  mode to ANT+ Only (or Auto).
- *BLE:* a H10 accepts one BLE connection by default. Enable Dual Bluetooth
  in Polar Beat, or close Polar Beat, then set sensor mode to BLE Only (or
  Auto). Menu names may vary by Beat version.

**Strap connection.** Warmup starts with the first valid RR interval. Settings
shows the saved strap next to the option to forget it. After a failed Bluetooth
pairing, the watch waits 20 s before retrying that strap. During a measurement,
a banner shows when the watch is reconnecting.

**Morning protocol.** Measure on waking, supine, same conditions daily.
Duration 60 s (default), 90 s, 120 s or 180 s. Answer the check-in and add any of
the 9 tags (Low Intake / Dieting keeps the day in the baseline and only feeds
Tag Insights). You need 4 valid days before advice appears. The Home screen also
shows your 14-day measurement consistency (e.g. `11/14 days`; `6/7 days` on the
watches that keep 7 days), highlighted in amber when you have fewer than 5
readings in the last 7 days.

**Custom check-in switches.** Switches configured in TrueHRV Cloud appear
in **Lifestyle Tags**. Select the ones that apply that day. The watch
refreshes the check-in configuration when you open the app.

**Tag Insights.** On the **HRV Trend** screen (`DOWN` from Home; its title counts
the plotted days, up to `14d`), press
**SELECT (START)** or tap the screen to open **Tag Insights** (`BACK` returns to
Trends; `UP`/`DOWN` scrolls if more than 4 tags qualify). For each lifestyle tag
except Sick and Injury, TrueHRV shows the typical rMSSD percentage difference on
tagged days compared with untagged baseline-eligible days (requiring ≥ 3 tagged
and ≥ 10 untagged days, with a `*` low-sample marker below 6 tagged days). These
values reflect associations in your own historical data, not causal claims.

**Orthostatic test.** Supine (90 or 120 s), then 15 s stand-up, then Standing (90 or
120 s). TrueHRV records supine and standing rMSSD and HR, peak HR and ΔHR.
ΔHR ≥ 25 bpm gives Amber. ΔHR ≥ 28 bpm with low ln(rMSSD) gives Red. Stop if
you feel dizzy or faint.

**Green / Amber / Red.** Your 60-day normal range is the mean ± 0.5 SD of
ln(rMSSD). A low day on its own does not change the colour: Red needs two
days in a row below mean − 1 SD, and Amber needs today below mean − 1 SD or two
days in a row below the range (the summary still shows "Below normal range").
Green = PROCEED (train as planned). Amber = REDUCE (low
intensity). Red = REST. BUILDING = not enough days yet. Once calibrated (4+
valid days), the 1-10 score is athlete-relative (`clamp(5.0 + 2.5 * z, 1, 10)`,
so 5.0 = your 60-day mean) and is shared across the ring, glance, history, FIT
`hrv_score`, and Intervals.icu `readiness`; while BUILDING it falls back to the
absolute `(ln(rMSSD) - 1.5) * 2` formula, and previously saved records keep
their old absolute score. The Summary also shows your normal-range position
(Above / Within / Below normal range), a **Context** page (7-day CV when 4+
valid days exist in the last 7 days, rMSSD/RR %, 7d vs 60d RHR ± SD, baseline
days), and on Orthostatic tests with 5+ eligible 60-day tests, how today's ΔHR
compares to your average (`+X vs your avg`). Judge trends over several days, not
a single reading. Readings tagged Sick / Injury are excluded from baselines
(while today's Sick / Injury safety overrides still apply), and 7-day trend
alerts require at least 3 valid readings in the last 7 days. Several days of
high HRV with a low resting HR (today, the day before and the 7-day mean above
your range, 7-day resting HR more than 1 SD below your mean, 7+ days) give
Amber with "HRV up, HR low: check food & load": it can be adaptation, but also
fatigue or low energy intake, and it is not a diagnosis. The **Readiness
Metric** setting decides the advice on ln(rMSSD) (default) or on normalised
ln(rMSSD/RR). The Home bar, the HRV Trend and the Details page follow it:
the 7-day mean and the normal range read in ms under ln(rMSSD), or as
rMSSD/RR in % under the normalised metric (the same value as Intervals.icu's
HRV:HR). Switching re-scores the history on the watch and in TrueHRV Cloud. In Lab (My data, then Readiness
metric) you can follow the watch or pick a metric for Lab only. Poor-signal
readings (>10% artifacts or <20 valid beats) are discarded without advice,
FIT save, or sync so you can check the strap and repeat the measurement.

**Intervals.icu.** In Intervals.icu go to Settings, then Developer Settings, and
create an API key. In the TrueHRV settings (Garmin Connect) enable Sync to
Intervals.icu, paste the key and keep Athlete ID at 0 (or enter yours). Your
phone must be connected to the watch. Unsynced days are sent in batch from
the "Sync Intervals.icu" menu item. Every upload writes one line starting
with the `TrueHRV` marker in the wellness `comments` field: the watch reads
the day first and replaces only that line, so notes you write in
Intervals.icu are kept, and a day it cannot read is left for a later retry.
Before uploading, sync Intervals.icu in the Lab once. It sets up
`TrueHrvRmssd`, `TrueHrvSdnn` and `TrueHrvRhr` automatically. Keep your
device's HRV and resting HR enabled for comparison in the Lab.
After a reinstall or
on a new watch, use **Restore from Intervals** in the watch menu to fetch the
last 75 days (in 15-day chunks, or automatically day-by-day on watches that
cannot read lists, where restore may take a few minutes): only days marked with
`TrueHRV` are restored, so existing local days are never overwritten and
new readings use only the TrueHRV fields. Older marked days still use the
original built-in fields, which may have changed since the measurement.
When no day carries the marker, the item reads **0 TrueHRV days**: readings
you keep in Intervals.icu from another app (Kubios in `hrv`, or a custom field)
are not restored this way. Map those fields in TrueHRV Cloud and import them
there, then use **Restore from Cloud**: on a watch linked to TrueHRV Cloud it
fetches the last 75 days from the portal, imported readings included, and runs
once right after linking. Not on the Forerunner 245, fēnix 6 / 6S, Enduro or
Instinct 3 Solar 45 mm.

**History and deleting readings.** On Forerunner 245, fēnix 6, fēnix 6S and Enduro, history is read-only and Optical Compare is unavailable. Watch Sensor remains available for both protocols.
On other models, the History screen (`UP` from Home, or
`DOWN` from Trends) highlights the selected reading. `START` or a tap on the
selected row (or on the hint line) deletes that reading (a tap on another row
selects it first) and `MENU` deletes all readings, always after a
confirmation (nothing is deleted if you answer no or press `BACK`). This
removes them **from the watch only**: the FIT activity in Garmin Connect and
the Intervals.icu entry stay, and **Restore from Intervals** brings uploaded
days back. Deleting days changes the baseline, the 60-day normal range and
the consistency line, and with fewer than 4 valid days the baseline returns
to BUILDING.

**Low-memory watches.** On the Forerunner 245, fēnix 6 / 6S and Enduro (the
128 KB class) TrueHRV keeps only the **last 7 days** of readings; all other
watches keep 75. With 7 days Insights does not have enough data, so it does not
open on these watches (**SELECT** on the Trend screen does nothing), and the
normal range is built from those 7 days. If more days
were already stored, the 7 most recent are kept when the app starts.

**Diagnostic recording.** On a Cloud-linked watch that supports Optical Compare,
the Cloud menu offers Diagnostic recording. After usable strap RR, the watch
warms up for 10 seconds, captures for 60 seconds, and sends the result to the
Optical Lab. The capture does not save a morning reading, FIT activity, or
Intervals.icu entry.

**Optical Compare.** Enabled by default and toggleable off in Settings, it records
wrist optical intervals during the exact same supine window as your chest strap
for benchmarking in FIT files and TrueHRV Cloud (including raw optical intervals `optical.rr` when linked to Cloud). Before measuring, open Garmin
**Sensors & Accessories** and set every saved chest strap (ANT+ and Bluetooth)
to Status Off. A saved strap left at Status On still counts when it is powered
off, not worn, or not connected. Keep the strap worn: TrueHRV connects directly
to the strap, and a native Status On entry can route strap intervals into
Garmin's optical callback. TrueHRV verifies native pairing (`setup`) and
compares the complete raw beat sequence 1-for-1 against the supine chest strap,
including rejected beats. If the streams match identically (`issues & 32`),
pairing is unverified (`setup != 3`, `issues & 16`), or coverage has gaps,
optical rMSSD and RHR are excluded (`null`). Readiness, baseline, score, and
watch history use only the primary stream.

**FIT.** Up to 19 fields (0 to 18) are saved per test as a generic-sport activity.
Field 17 (`sensor_source`) identifies the capture route (0 unknown, 1 ANT+,
2 BLE, 3 OPT, 4 WATCH). Field 18 (`sensor_model`) records a model inferred from
the direct BLE name (1 Polar H10, 2 Polar Verity Sense). Missing or zero means
unknown. An ANT+ number or a saved Garmin pairing alone cannot identify the model.
Fields 13 to 16 (`optical_rmssd`, `optical_rhr`, `optical_setup`, `optical_issues`)
are added only when Optical Compare is enabled, and `optical_rmssd` /
`optical_rhr` are written only when `optical_issues == 0`.
The FIT session is closed and saved immediately when the measurement ends (before
the check-in) so Garmin Connect's duration and beat-to-beat RR chart exclude
check-in time. As a result, the FIT `readiness` field (field 7) reflects the
provisional pre-check-in advice, while the watch summary, history, and
Intervals.icu include your check-in scores and tags. Turn it off with "Save FIT
Activity".

**Manual Watch Sensor check.** Select Watch Sensor in Settings or confirm
the shortcut during direct search. Try both protocols. After each valid
reading, check History before taking another reading that day. Look for
`WATCH` or `W` on narrow screens. Check both phases and peak HR in the
orthostatic summary. With **Save FIT Activity** enabled, verify
`sensor_source = 4` (field 17) and fields 9-12 for the orthostatic test.
Sync to Intervals.icu and check for `Sensor: WATCH` in the note. Repeat
with a direct strap and confirm separate baselines. A poor-signal run
should leave no History entry, FIT activity or Intervals.icu reading.

**Troubleshooting.** If Garmin already holds the strap connection, press
START after 20 seconds of searching in either protocol and confirm Watch Sensor.
For a direct connection, wet the strap pads; free
the strap from the phone (a Bluetooth strap connected to an app such as Garmin
Connect, Polar Beat or Zwift often stops advertising, so close that app or turn off
the phone's Bluetooth while measuring); set Sensor Protocol to ANT+ Only for
straps that also send ANT+ (Garmin HRM 600, HRM-Pro, HRM-Dual, Polar H9/H10
with ANT+ on, Wahoo TICKR). A Bluetooth-only strap such as the Polar H7 needs
Auto or BLE Only and must not be connected to the phone. If the saved ANT+
strap does not answer within 30 s, TrueHRV searches for any ANT+ strap;
"Forget Paired Sensor" does it at once. For high artifacts, tighten
the strap, stay still, and try the Strict filter. For pending Intervals, check the
phone connection and the API key.
