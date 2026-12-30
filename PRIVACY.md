# TrueHRV privacy policy / Política de privacidad

Effective / Vigente desde: 2026-11-27 · **App version / Versión:** 1.11.0
Publisher / Editor: Jon ("TrueHRV") · Contact / Contacto: jonurnieta@gmail.com

English first · Español más abajo ([ir a la versión en español](#política-de-privacidad-español))

---

# Privacy policy (English)

## 1. Summary

- The TrueHRV Garmin watch app works **100% offline by default**, with **no
  analytics, no advertising and no tracking**. Watch-only users need no account,
  and the watch never contacts developer servers unless you explicitly opt in to
  TrueHRV Cloud.
- Your readings are stored **on your Garmin watch**.
- Your watch can create an activity file (FIT) that syncs to **Garmin Connect**
  through Garmin's normal sync. You can switch this off.
- **Optional (Intervals.icu).** If you turn on Intervals.icu sync and enter your
  own API key, your watch sends your readings **directly to Intervals.icu**
  without passing through any developer server.
- **Optional (TrueHRV Cloud).** If you create a TrueHRV Cloud account and link
  your watch, synced readings and account data are stored on TrueHRV Cloud so
  you can view analytics on the web. You can export or delete your Cloud data
  and account at any time.
- Watch Sensor uses beat intervals from Garmin for morning HRV and the
  orthostatic test. Both use a separate WATCH baseline for readiness.
  Garmin may use a connected strap or your wrist.
  The WATCH label records the capture mode. With a direct strap, Optical
  Compare can save a second stream in FIT and linked Cloud for comparison
  only. This second stream does not affect readiness. On a Cloud-linked
  watch that supports Optical Compare, Diagnostic recording can upload a
  60-second strap and wrist capture to the Optical Lab. That capture does
  not save a morning reading.

## 2. Who is responsible

TrueHRV is a Garmin Connect IQ watch app with an optional **TrueHRV Cloud** web
companion. If you use the watch app without linking TrueHRV Cloud, the
developer does not receive or process your personal data. If you opt in to
TrueHRV Cloud, the developer acts as data controller for your Cloud account and
synced HRV records. The other parties below act independently under their own
policies:

- **Developer (TrueHRV Cloud).** Only if you create a TrueHRV Cloud account or
  link your watch.
- **Garmin** (watch, Garmin Connect, Connect IQ Store, app settings sync).
- **Intervals.icu**, only if you enable Intervals.icu sync.

TrueHRV Cloud is optional. To create an account, request a verification email
and confirm the address before completing registration. Resend delivers that
email on the developer's behalf. Linking a watch at
https://truehrv.jonramos.dev/link also uploads up to 75 days of local
summaries, without raw RR intervals.
Open TrueHRV Cloud at https://truehrv.jonramos.dev. The Cloud API uses POST
/v1/auth/register/request and POST /v1/auth/register for verified
registration, GET /v1/export for export, and DELETE /v1/me for account
deletion.

## 3. Data the app handles

### 3.1 Stored on your watch (Connect IQ app storage)

For up to the **last 75 daily records**, TrueHRV stores:

| Data | Details |
|---|---|
| Date and timestamp | Local date of the reading |
| HRV results | rMSSD, ln(rMSSD), HRV score (1-10), resting heart rate, SDNN, pNN50, artifact %, duration |
| Sensor source | `ANT+`, `BLE`, `WATCH`, `OPT` |
| Orthostatic results | Standing rMSSD, standing HR, peak HR, ΔHR (only for Orthostatic Test) |
| Check-in answers | Sleep quality, fatigue, soreness, life stress, physical readiness (1-5), only if you answer |
| Lifestyle tags | Up to 8 you choose: Alcohol, Travel, Sick, Hard Session, Late Meal, Late Caffeine, Injury, Cycle |
| Readiness result | Green / Amber / Red / Building |
| Sync flag | Whether the record was uploaded to Intervals.icu |

For a recognized direct Bluetooth sensor, TrueHRV saves a model code with the reading. FIT, Intervals.icu and Cloud can receive this code. The Bluetooth name and device number used for reconnection stay on the watch.

Also stored locally: the **ANT+ device number** and **Bluetooth name** of the
last strap you used (to reconnect faster; "Forget Paired Sensor" in the menu
clears them), and the date you first opened the app.

Some of these entries (sickness, injury, menstrual cycle, subjective health
scores) can be **health data**. They are optional, entered by you, and stay on
your watch unless you enable the sync in section 3.3.

### 3.2 Garmin Connect (FIT activity)

If **Save FIT Activity** is on (default), each measurement is saved as a short
"Morning HRV" or "Ortho HRV" activity. It includes the HRV metrics above as
custom fields numbered 0 to 18 (fields 0-8 always; fields 9-12, the standing
metrics, only for the Orthostatic Test; fields 13-16, the optical comparison,
only when Optical Compare is on, field 17 for sensor mode and 18 for model) and RR-interval samples. Your watch uploads it
to **Garmin Connect** with the rest of your activities, under
[Garmin's privacy policy](https://www.garmin.com/privacy/). Garmin may add its
own device data to the file; TrueHRV does not control that. You can turn the
option off in the app menu or in Garmin Connect settings, and delete the
activity in Garmin Connect.

### 3.3 Intervals.icu sync (optional, off by default)

Only if **you** enable "Sync to Intervals.icu" and enter your Intervals.icu
API key (and athlete ID, `0` = yourself), the watch sends, over HTTPS and
through your phone's Garmin Connect app internet connection, one request per
unsynced daily record to `intervals.icu`:

- The date (in the URL) and your athlete ID.
- HRV (rMSSD), SDNN, resting HR and an HRV-derived readiness value.
- Check-in scores, if you answered them (mapped to Intervals' 1-4 scales).
- A comment that always starts with the marker text "TrueHRV", followed by
  the Orthostatic summary, if any, and the **text of any lifestyle tags you
  selected** (for example "Sick" or "Cycle").
- Your API key, as HTTP Basic authentication.

**Restore from Intervals.icu.** When you tap "Restore from Intervals" in the
watch menu, the watch reads your wellness records from Intervals.icu using
your own API key and imports only the entries carrying the TrueHRV marker.
Nothing else changed: there is still no developer-side data collection and
no telemetry.

Data sent to Intervals.icu is governed by
[Intervals.icu's terms and privacy policy](https://intervals.icu). Turn the
sync off at any time; delete data on Intervals.icu from your account there.

**API key storage.** The key is an app setting you enter in the Garmin Connect
app. Garmin stores app settings with your Garmin account so they sync to your
watch. Use an Intervals.icu key you can revoke, and revoke it there if you
stop using the sync.

### 3.4 What TrueHRV does not do

- No access to your location, contacts, photos, microphone or camera.
- To avoid wrist data, choose a direct strap mode and turn off Optical
  Compare in Settings. Optical Compare is enabled by default where supported.
- No analytics, crash reporting, advertising IDs or third-party SDKs.
- No sale or sharing of data. No profiling or automated decisions with legal
  effect. The Green/Amber/Red hint is a simple calculation shown only to you.
- No connection to any server operated by the developer unless you explicitly
  opt in to TrueHRV Cloud.

## 4. Permissions

| Connect IQ permission | Why |
|---|---|
| ANT (`Ant`) | Receive heart-rate-strap data from ANT+ HRM sensors |
| Bluetooth LE (`BluetoothLowEnergy`) | Receive RR intervals from BLE Heart Rate sensors (service 0x180D) |
| Communications | Optional Intervals.icu upload/restore and optional TrueHRV Cloud sync |
| FIT (`Fit`) and FIT Contributor | Save the optional activity file to Garmin Connect |
| Sensor | Read beat intervals for Watch Sensor or Optical Compare |

## 5. Legal basis and your rights (GDPR / UK GDPR / LOPDGDD)

If you use only the watch app without TrueHRV Cloud, the developer receives no
data and holds no database to access, correct or erase. If you opt in to
TrueHRV Cloud, processing is based on your explicit consent and you can access,
export, correct or permanently delete your Cloud account and synced readings at
any time. You control your data directly:

- **Access / portability.** Your readings are in the app, in Garmin Connect
  (FIT), in Intervals.icu if enabled, and in TrueHRV Cloud (with export) if you
  opted in.
- **Erasure.** On watches with editable history, delete one reading or all readings (History
  screen: START or tap deletes the selected reading, MENU deletes all, always
  after a confirmation), or uninstall TrueHRV (removes all local app data);
  delete activities in Garmin Connect; delete wellness entries in
  Intervals.icu; clear the API key in the app settings; and delete individual
  sessions or your entire TrueHRV Cloud account in the Cloud web app. Deleting
  on the watch removes the reading from the watch only: Garmin Connect,
  Intervals.icu and TrueHRV Cloud copies stay until deleted there, and
  "Restore from Intervals" can bring an uploaded day back.
- **Withdraw consent.** Every optional feature (FIT saving, Intervals.icu
  sync, TrueHRV Cloud linking, check-in and tags) is opt-in or skippable and
  can be turned off anytime.
- Where data is processed (watch, Garmin, Intervals.icu, or optional TrueHRV
  Cloud), the basis is your action and consent to use these features. For
  requests to Garmin or Intervals.icu, contact them directly; for TrueHRV Cloud
  requests, use your Cloud account settings or contact the developer. You may
  also complain to your data protection authority (in Spain:
  [AEPD](https://www.aepd.es)).

## 6. Retention

On the watch, at most 75 daily records are kept; older ones are overwritten.
Data stays until you uninstall the app. Copies in Garmin Connect,
Intervals.icu or optional TrueHRV Cloud stay until you delete them or delete
your Cloud account.

## 7. Security

Watch-only data stays on your device. Optional Intervals.icu and TrueHRV Cloud
transfers use HTTPS. If you do not opt in to TrueHRV Cloud, the developer holds
no copy of your data or keys. Keep your watch, Garmin account and optional
Cloud credentials secured.

## 8. Children

TrueHRV is not directed to children under 16.

## 9. Not a medical device

TrueHRV provides general fitness information. It does not diagnose, treat or
prevent any condition and does not replace medical advice. If you feel unwell
or have symptoms, consult a health professional.

## 10. Changes and contact

If this policy changes, the new version will be published at the same
location with a new effective date, and material changes will be noted in the
app's Store "What's New". Questions: **jonurnieta@gmail.com**.

---

# Política de privacidad (Español)

## 1. Resumen

- La app de reloj TrueHRV para Garmin funciona **100 % sin conexión por
  defecto**, **sin analítica, sin publicidad y sin rastreo**. No necesitas
  cuenta para usar el reloj, y el reloj nunca contacta con servidores del
  desarrollador salvo que actives explícitamente TrueHRV Cloud.
- Tus mediciones se guardan **en tu reloj Garmin**.
- Tu reloj puede crear una actividad FIT que se sincroniza con **Garmin
  Connect** mediante la sincronización normal de Garmin. Puedes desactivarlo.
- **Opcional (Intervals.icu).** Si activas la sincronización con Intervals.icu
  e introduces tu propia clave API, el reloj envía tus mediciones
  **directamente a Intervals.icu** sin pasar por servidores del desarrollador.
- **Opcional (TrueHRV Cloud).** Si creas una cuenta en TrueHRV Cloud y vinculas
  tu reloj, las lecturas sincronizadas y los datos de tu cuenta se guardan en
  TrueHRV Cloud para el análisis web. Puedes exportar o eliminar tus datos y tu
  cuenta Cloud en cualquier momento.
- Sensor del reloj utiliza los intervalos de Garmin para la HRV matutina
  y el test ortostático. Ambos usan una línea base WATCH independiente.
  Garmin puede usar una banda conectada o la muñeca. La etiqueta WATCH identifica el modo usado.
  Con banda directa, Comparar óptico puede guardar una segunda señal en el
  FIT y en Cloud si lo vinculas. Solo sirve para comparar y no influye en
  la disposición. En un reloj vinculado a Cloud que admite Comparar óptico,
  Grabación de diagnóstico puede subir una captura de 60 segundos de banda
  y muñeca al Lab óptico. Esa captura no guarda una lectura matutina.

## 2. Responsable

TrueHRV es una app de reloj Garmin Connect IQ con un complemento web opcional
(**TrueHRV Cloud**). Si usas solo el reloj sin vincular TrueHRV Cloud, el
desarrollador no recibe ni trata tus datos personales. Si decides activar
TrueHRV Cloud, el desarrollador actúa como responsable del tratamiento de tu
cuenta Cloud y tus lecturas sincronizadas. Estos terceros actúan de forma
independiente con sus propias políticas:

- **Desarrollador (TrueHRV Cloud).** Solo si creas una cuenta en TrueHRV Cloud
  o vinculas tu reloj.
- **Garmin** (reloj, Garmin Connect, tienda Connect IQ, sincronización de
  ajustes de la app).
- **Intervals.icu**, solo si activas la sincronización con Intervals.icu.

TrueHRV Cloud es opcional. Para crear una cuenta, solicita un correo de
verificación y confirma la dirección antes de completar el alta. Resend
entrega ese correo por cuenta del desarrollador. Al vincular el reloj en
https://truehrv.jonramos.dev/link se suben también hasta 75 días de resúmenes
locales, sin intervalos RR en bruto. Abre TrueHRV Cloud en
https://truehrv.jonramos.dev. La API
de Cloud usa POST /v1/auth/register/request y POST /v1/auth/register para el
alta verificada, GET /v1/export para exportar y DELETE /v1/me para eliminar la
cuenta.

## 3. Datos que maneja la app

### 3.1 Guardados en tu reloj (almacenamiento de la app Connect IQ)

Hasta los **últimos 75 registros diarios**:

| Dato | Detalle |
|---|---|
| Fecha y marca de tiempo | Fecha local de la medición |
| Resultados HRV | rMSSD, ln(rMSSD), puntuación HRV (1-10), FC en reposo, SDNN, pNN50, % artefactos, duración |
| Origen del sensor | `ANT+`, `BLE`, `WATCH`, `OPT` |
| Resultados ortostáticos | rMSSD de pie, FC de pie, FC pico, ΔFC (solo en Test Ortostático) |
| Cuestionario | Calidad del sueño, fatiga, dolor muscular, estrés, estado físico (1-5), solo si respondes |
| Etiquetas de estilo de vida | Hasta 8 a tu elección: Alcohol, Viaje, Enfermo, Entreno duro, Cena tardía, Cafeína tarde, Lesión, Ciclo |
| Resultado de disposición | Verde / Ámbar / Rojo / Calibrando |
| Marca de sincronización | Si el registro se subió a Intervals.icu |

Cuando reconoce un sensor Bluetooth directo, TrueHRV guarda un código de modelo con la lectura. El FIT, Intervals.icu y Cloud pueden recibir ese código. El nombre Bluetooth y el número de dispositivo usados para reconectar se quedan en el reloj.

También se guarda localmente el **número de dispositivo ANT+** y el **nombre
Bluetooth** de la última banda usada (para reconectar más rápido; "Olvidar
Sensor" en el menú los borra) y la fecha de la primera apertura de la app.

Algunos de estos datos (enfermedad, lesión, ciclo menstrual, valoraciones
subjetivas) pueden ser **datos de salud**. Son opcionales, los introduces tú y
permanecen en el reloj salvo que actives la sincronización del apartado 3.3.

### 3.2 Garmin Connect (actividad FIT)

Si **Guardar actividad FIT** está activado (por defecto), cada medición se
guarda como una breve actividad "Morning HRV" u "Ortho HRV" con las métricas
HRV anteriores como campos personalizados numerados del 0 al 18 (los campos
0-8 siempre; los campos 9-12, de pie, solo en el Test Ortostático; los campos
13-16, de comparación óptica, solo con Comparar óptico activado, el 17 para el modo de sensor y el 18 para el modelo) y muestras
del intervalo RR. El reloj la sube a **Garmin Connect** junto con tus demás
actividades, bajo la
[política de privacidad de Garmin](https://www.garmin.com/privacy/). Garmin
puede añadir sus propios datos de dispositivo al archivo; TrueHRV no lo
controla. Puedes desactivar la opción en el menú de la app o en los ajustes de
Garmin Connect, y borrar la actividad en Garmin Connect.

### 3.3 Sincronización con Intervals.icu (opcional, desactivada por defecto)

Solo si **tú** activas "Sincronizar Intervals.icu" e introduces tu clave API de
Intervals.icu (y el ID de atleta, `0` = tú), el reloj envía por HTTPS, usando
la conexión a internet de la app Garmin Connect de tu móvil, una petición por
cada registro diario sin sincronizar a `intervals.icu`:

- La fecha (en la URL) y tu ID de atleta.
- HRV (rMSSD), SDNN, FC en reposo y un valor de disposición derivado del HRV.
- Las valoraciones del cuestionario, si las respondiste (en escalas 1-4 de
  Intervals).
- Un comentario que siempre empieza con el texto de marca "TrueHRV", seguido
  del resumen ortostático, si lo hay, y del **texto de las etiquetas de
  estilo de vida que marcaste** (por ejemplo "Sick" o "Cycle").
- Tu clave API, como autenticación HTTP Basic.

**Restaurar desde Intervals.icu.** Cuando pulsas "Restaurar desde Intervals"
en el menú del reloj, el reloj lee tus registros de bienestar de
Intervals.icu con tu propia clave API e importa solo las entradas que llevan
la marca TrueHRV. No cambia nada más: sigue sin haber recopilación de datos
por parte del desarrollador ni telemetría.

Los datos enviados a Intervals.icu se rigen por sus
[términos y política de privacidad](https://intervals.icu). Puedes desactivar
la sincronización cuando quieras y borrar los datos desde tu cuenta de
Intervals.icu.

**Almacenamiento de la clave API.** Es un ajuste de la app que introduces en
Garmin Connect. Garmin guarda los ajustes de las apps con tu cuenta para
sincronizarlos con el reloj. Usa una clave de Intervals.icu que puedas
revocar y revócala allí si dejas de usar la sincronización.

### 3.4 Lo que TrueHRV no hace

- No accede a tu ubicación, contactos, fotos, micrófono ni cámara.
- Para evitar datos de muñeca, elige la conexión directa a la banda y
  desactiva Comparar óptico en Ajustes. Está activado por defecto en modelos compatibles.
- Sin analítica, informes de errores, identificadores publicitarios ni SDK de
  terceros.
- No vende ni comparte datos. No elabora perfiles ni toma decisiones
  automatizadas con efectos legales. El aviso Verde/Ámbar/Rojo es un cálculo
  sencillo que solo ves tú.
- No se conecta a servidores del desarrollador salvo que actives
  explícitamente TrueHRV Cloud.

## 4. Permisos

| Permiso Connect IQ | Motivo |
|---|---|
| ANT (`Ant`) | Recibir datos de bandas de FC ANT+ |
| Bluetooth LE (`BluetoothLowEnergy`) | Recibir intervalos RR de sensores BLE de FC (servicio 0x180D) |
| Communications | Subida y restauración opcionales con Intervals.icu y sincronización opcional con TrueHRV Cloud |
| FIT (`Fit`) y FIT Contributor | Guardar la actividad opcional en Garmin Connect |
| Sensor | Leer intervalos entre latidos para Sensor del reloj o Comparar óptico |

## 5. Base jurídica y tus derechos (RGPD / LOPDGDD)

Si usas solo la app del reloj sin TrueHRV Cloud, el desarrollador no recibe
datos ni dispone de ninguna base de datos propia a la que acceder, rectificar o
suprimir. Si activas TrueHRV Cloud, el tratamiento se basa en tu consentimiento
explícito y puedes acceder, exportar, rectificar o eliminar permanentemente tu
cuenta Cloud y tus lecturas sincronizadas en cualquier momento. Controlas tus
datos directamente:

- **Acceso / portabilidad.** Tus mediciones están en la app, en Garmin Connect
  (FIT), en Intervals.icu si lo activas y en TrueHRV Cloud (con exportación) si
  decidiste vincularlo.
- **Supresión.** Si el historial es editable, elimina una lectura o todas (pantalla
  Historial: START o tocar elimina la lectura seleccionada, MENU las elimina
  todas, siempre tras una confirmación), o desinstala TrueHRV (borra todos los
  datos locales de la app); elimina las actividades en Garmin Connect; elimina
  las entradas de bienestar en Intervals.icu; borra la clave API en los ajustes
  de la app; y elimina sesiones concretas o tu cuenta completa de TrueHRV Cloud
  desde la web. Eliminar en el reloj solo borra la lectura del reloj: las copias
  en Garmin Connect, Intervals.icu y TrueHRV Cloud permanecen hasta borrarlas
  allí, y «Restaurar desde Intervals» puede recuperar un día ya subido.
- **Retirar el consentimiento.** Todas las funciones opcionales (guardado FIT,
  sincronización con Intervals.icu, vinculación con TrueHRV Cloud, cuestionario
  y etiquetas) son voluntarias o se pueden omitir y desactivar en cualquier
  momento.
- Donde se tratan los datos (reloj, Garmin, Intervals.icu o TrueHRV Cloud
  opcional), la base es tu acción y tu consentimiento al usar estas funciones.
  Para solicitudes a Garmin o Intervals.icu, contacta directamente con ellos;
  para TrueHRV Cloud, usa los ajustes de tu cuenta o escribe al desarrollador.
  También puedes reclamar ante tu autoridad de protección de datos (en España:
  [AEPD](https://www.aepd.es)).

## 6. Conservación

En el reloj se conservan como máximo 75 registros diarios; los más antiguos se
sobrescriben. Los datos permanecen hasta que desinstalas la app. Las copias en
Garmin Connect, Intervals.icu o TrueHRV Cloud opcional permanecen hasta que las
borres o elimines tu cuenta Cloud.

## 7. Seguridad

Si solo usas el reloj, los datos permanecen en tu dispositivo. Las
transferencias opcionales a Intervals.icu y TrueHRV Cloud usan HTTPS. Si no
activas TrueHRV Cloud, el desarrollador no conserva copia de tus datos ni de
tus claves. Protege tu reloj, tu cuenta de Garmin y tus credenciales Cloud
opcionales.

## 8. Menores

TrueHRV no está dirigida a menores de 16 años.

## 9. No es un producto sanitario

TrueHRV ofrece información general sobre forma física. No diagnostica, trata ni
previene ninguna enfermedad y no sustituye el consejo médico. Si te encuentras
mal o tienes síntomas, consulta a un profesional sanitario.

## 10. Cambios y contacto

Si esta política cambia, se publicará la nueva versión en la misma ubicación
con una nueva fecha de vigencia y los cambios relevantes se indicarán en las
novedades de la tienda. Consultas: **jonurnieta@gmail.com**.
