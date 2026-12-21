# TrueHRV — Connect IQ Store Listing (English)

Version: 1.6.0 · Type: Watch App · Languages: English, Spanish

---

## App name

TrueHRV

## Short tagline (≤ 80 chars)

Morning HRV & orthostatic test from your chest strap. No wrist guesswork.

## Description

**TrueHRV turns your Garmin watch and a chest strap into a daily HRV check.**
Wear the strap, press START, and get a clear Green / Amber / Red readiness
call in about a minute.

Readiness uses only real beat-to-beat (RR) intervals sent by an external
ANT+ or Bluetooth LE strap. If no strap is found, the app waits for one. It
does not fall back to wrist data. Optical Compare is on by default and can
record the wrist sensor during the same minute for comparison; those
readings never change readiness. Turn it off in Settings to skip the wrist
sensor.

### Two test protocols

- **Morning HRV** — a single supine reading of 60, 90, 120 or 180 seconds.
- **Guided Orthostatic Test** — Supine → 15 s Stand-up → Standing. The watch
  vibrates at each phase change. Each phase is 90 s or 120 s. It records
  supine and standing rMSSD, heart rate, peak heart rate after standing and
  the heart-rate change (ΔHR).

An optional 6-breaths-per-minute guide and a 0 / 10 / 15 / 30 / 45 / 60 s
stabilization warm-up are available in settings.

### Direct strap support (ANT+ and BLE)

Connects straight to the strap, with no phone needed during the test:

- Polar H10, Polar H9, Polar Verity Sense
- Garmin HRM-Pro family, Garmin HRM-Dual
- Wahoo TICKR
- Other straps that broadcast standard ANT+ Heart Rate or the Bluetooth LE
  Heart Rate Service **and include RR intervals**

Choose Auto (ANT+ and BLE), ANT+ only, or BLE only. TrueHRV remembers your
strap and can forget it from the menu.

**Strap not found?** TrueHRV runs its own ANT+ and Bluetooth search and does
not use the sensors saved on the watch. A Bluetooth strap connected to a
phone app (Garmin Connect, Polar Beat, Zwift) cannot be seen: close that app
or turn off the phone's Bluetooth, or choose ANT+ only if the strap also
sends ANT+ (Garmin HRM 600, HRM-Pro, Polar H10). The watch shows these tips
after 20 s without a strap.

> **Warning — armbands that send BPM only.** Some devices, such as the COROS
> HRM armband, send heart rate without RR intervals. HRV cannot be computed
> from BPM alone. TrueHRV detects this and shows "No RR Intervals!" instead
> of a made-up number. Use a strap that transmits RR.

### Clean signal, honest numbers

- Rejects beats outside 30–200 bpm, beats that deviate from a local median
  (Strict 15% / Normal 20% / Lenient 25%) and isolated ectopic-style jumps.
- Improved filter: it keeps the large beat-to-beat swings of strong
  respiratory sinus arrhythmia, including 6 breaths/min guided breathing,
  instead of flagging them as artifacts.
- Rejected beats and radio gaps are never bridged, so no fake beat-to-beat
  differences enter rMSSD.
- Reports rMSSD, ln(rMSSD), SDNN, pNN50, resting HR, artifact percentage and
  a Good / Fair / Poor signal-quality rating.
- A poor-signal reading (over 10% artifacts or fewer than 20 valid beats)
  is discarded: nothing is saved or synced, and the watch asks you to
  check the strap and repeat the measurement.

### Personal baseline, not a population average

- **60-day normal range (SWC):** mean ± 0.5 SD of your own ln(rMSSD).
- **7-day rolling baseline** compared against that range.
- **Athlete-relative 1–10 score:** once calibrated, 5.0 is your own
  60-day average.
- **Range position:** the summary shows whether today is Above, Within or
  Below your normal range. A **Context** page adds 7-day variability (CV),
  rMSSD/RR and resting HR context (7-day vs 60-day).
- **Two-day confirmation:** a single mildly low day stays Green, and a
  single-day HRV drop alone does not turn the advice Red. It takes a
  second low day.
- Needs 4+ valid days to leave the BUILDING stage. Days tagged Sick or
  Injury are excluded from your baseline.
- Elevated resting HR, 7-day downward trends and orthostatic ΔHR feed
  into the advice.
- Several days of high HRV with a low resting HR give Amber with "check
  food & load": it can be adaptation, but also fatigue or low energy
  intake. It is not a diagnosis.
- Readiness Metric setting: decide the advice on ln(rMSSD) (default) or on
  normalised ln(rMSSD/RR), which removes the heart-rate dependence.

| Result | Watch text | Meaning |
|---|---|---|
| Green | PROCEED | Train as planned |
| Amber | REDUCE | Opt for low intensity |
| Red | REST | Prioritize rest and recovery |

### 60-second check-in

After each test, rate sleep, fatigue, soreness, stress and physical
readiness (1–5), then add any of **9 lifestyle tags**: Alcohol, Travel,
Sick / Unwell, Hard Session Yesterday, Late Meal, Late Caffeine,
Injury / Pain, Menstrual Cycle, Low Intake / Dieting. The Sick and Injury tags make the advice
more cautious.

The **Tag insights** screen (SELECT on the 14-day trend) shows the typical
rMSSD change on days with each tag compared with days without it. It needs
at least 3 tagged and 10 untagged valid days, and Sick and Injury are not
listed. These are associations in your own data, not causes. The home
screen adds a 14-day consistency line, for example 11/14 days.

### Your data, your files

- **FIT activity** saved to Garmin Connect (can be switched off), with
  **up to 17 custom fields (0–16)**: rMSSD, ln(rMSSD), HRV score, resting HR,
  SDNN, pNN50, artifacts, readiness, beat-to-beat RR stream, and for the
  orthostatic test stand rMSSD, stand HR, peak HR and ΔHR. Optical Compare
  adds optical rMSSD, optical resting HR, setup and issue flags.
- **Direct Intervals.icu Wellness sync** from the watch: HRV (rMSSD), SDNN,
  resting HR, readiness, sleep, fatigue, soreness, stress and a comment.
  The comment always starts with the TrueHRV marker, followed by the
  orthostatic summary and your tags. Uses your own API key. A reading from
  the last two days that could not be sent (phone away) is retried
  automatically the next time you open the app; older unsynced days are
  sent in batch from the menu.
- **Restore from Intervals.icu** from the watch menu, for example after a
  reinstall or on a new watch. Only days uploaded by TrueHRV carry the TrueHRV marker and are restored; entries written by hand or by other apps are ignored. Days
  already on the watch are never overwritten.
- **Optional TrueHRV Cloud sync (Free Beta — TRUE LABS)**: pair your watch in
  seconds at `https://truehrv.jonramos.dev/link` (dashboard at
  `https://truehrv.jonramos.dev`) to unlock 180-day recovery trends, Poincaré
  SD1/SD2 plots, Lomb-Scargle PSD spectral balance, and Filter Sensitivity
  Replay (`10–35%`). Works 100% offline on the watch too if you prefer not
  to connect.
- No analytics, no ads.
- Glance shows your latest status on watches that support glances (not the
  fēnix 5 Plus). History and trend screens on the watch.

### Compatible watches

Many Garmin watches with Connect IQ 3.2.0 or newer, including Forerunner
(70, 165, 170, 245, 255, 265, 570, 745, 945, 955, 965, 970), fēnix 5 Plus / 6 / 7
/ 8 / 9 / E, Epix 2, Enduro, MARQ, Descent, D2, Approach, Venu, Vivoactive 5 / 6
and Instinct AMOLED and Solar models. High-resolution AMOLED launcher icons are
included. Check the device list on this page for your exact model.

### Disclaimer

TrueHRV is a wellness and training tool. It is **not a medical device** and
does not diagnose, treat or prevent any condition. Do not use it to make
medical decisions. If you feel unwell, have chest pain, dizziness or fainting
on standing, or an abnormal heart rhythm, stop and consult a healthcare
professional. Be careful standing up fast if you are prone to dizziness.

TrueHRV is an independent app. It is not affiliated with, endorsed by or
sponsored by Garmin, Polar, Wahoo, COROS or Intervals.icu. All product and
company names are trademarks of their respective owners and are used only to
describe compatibility.

---

## What's New in v1.6.0

• Intervals.icu sync now sends morning rMSSD, SDNN and resting HR to dedicated TrueHRV fields set up by the Lab, keeping your device's overnight HRV and resting HR intact.
• Added a manual TrueHRV Cloud sync menu item with pending queue counts, plus resumable, account-isolated history backfill (up to 75 days) when pairing a watch.
• In the watch check-in, BACK steps to the previous question (including from the tags menu). BACK on the first question or MENU asks for confirmation before skipping.
• Improved Bluetooth strap reliability: strap preferences are saved only after valid RR intervals arrive, prefix checks time out cleanly at 20 s, verified straps retry safely, contact loss shows live feedback and cuts RR once per outage, and late links release on exit.
• Updated privacy text to cover optional TrueHRV Cloud pairing.

## Keywords / tags

HRV, rMSSD, heart rate variability, readiness, recovery, orthostatic test,
morning HRV, chest strap, Polar H10, ANT+, Bluetooth, Intervals.icu,
training load, baseline

## Support

Website & Cloud App: https://truehrv.jonramos.dev
Contact: jonurnieta@gmail.com
Privacy policy: https://truehrv.jonramos.dev/en/privacy/ (also `PRIVACY.md`)
Tips / Support development: https://buymeacoffee.com/jramosg

## Store Images

| Portal Slot | File | Dimensions | File Size | Garmin Limit |
|---|---|---|---|---|
| **Cover Image (Web/Mobile)** | `store/cover_image_500x500.jpg` | `500 × 500` | `56 KB` | `< 300 KB` |
| **Hero Image (Optional)** | `store/hero_image_1440x720.jpg` | `1440 × 720` | `171 KB` | `< 2048 KB` |
| **Screen Image 1 (Readiness)** | `store/screenshots/screen_1_readiness.jpg` | `454 × 454` | `47 KB` | `< 150 KB` |
| **Screen Image 2 (Orthostatic)** | `store/screenshots/screen_2_orthostatic.jpg` | `454 × 454` | `45 KB` | `< 150 KB` |
| **Screen Image 3 (Trends)** | `store/screenshots/screen_3_trends.jpg` | `454 × 454` | `43 KB` | `< 150 KB` |
| **Screen Image 4 (Measuring)** | `store/screenshots/screen_4_measuring.jpg` | `454 × 454` | `46 KB` | `< 150 KB` |
| **Screen Image 5 (Check-in)** | `store/screenshots/screen_5_checkin.jpg` | `454 × 454` | `45 KB` | `< 150 KB` |
