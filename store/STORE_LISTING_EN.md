# TrueHRV Connect IQ Store listing (English)

Version: 1.11.0 · Type: Watch App · Languages: English, Spanish

---

## App name

TrueHRV: HRV, Readiness & Recovery

(Watch launcher label stays `TrueHRV` so it fits small watch screens.)

## Short tagline (80 chars max)

Morning HRV and recovery on Garmin with a chest strap or Watch Sensor.

## Description

**Check morning HRV (heart rate variability), readiness and recovery on your Garmin.** Use a chest strap or choose Watch Sensor for Morning HRV or the orthostatic test.

HRV measures the tiny timing changes between heartbeats. Higher readings relative to your normal range usually mean you are rested and ready to train. Lower readings can point to fatigue, poor sleep, or stress.

### Which sensor should I use?

Auto looks for a chest strap over ANT+ or Bluetooth. We recommend this for consistent timing. Watch Sensor can run Morning HRV and the orthostatic test.

Choose **Settings, Sensor Mode, Watch Sensor**. Garmin may use a strap already connected to the watch or the wrist sensor. Lie still on your back. Wrist readings can be less precise. If Garmin supplies only heart rate without beat intervals, the test cannot run. You can switch to Watch Sensor before the first valid beat.

TrueHRV keeps a separate baseline for Watch Sensor readings. The WATCH label identifies the Garmin connection. It cannot tell you which sensor supplied each beat. With a direct strap, Optical Compare can record a second stream for comparison only. Sometimes Garmin sends the same strap data twice.

On a Cloud-linked watch that supports Optical Compare, **Diagnostic recording** captures 60 seconds of strap and wrist intervals and sends them to the Optical Lab. It does not save a morning reading.

On Forerunner 245, fēnix 6, fēnix 6S and Enduro, history is read-only and Optical Compare is unavailable. Watch Sensor remains available for both protocols.

### Your daily readiness guide

| Result | Watch text | Meaning |
|---|---|---|
| Green | PROCEED | Train as planned |
| Amber | REDUCE | Keep it easy today |
| Red | REST | Focus on rest and recovery |

### Two simple tests

- **Morning HRV.** Lie down still for 60, 90, 120, or 180 seconds.
- **Orthostatic test (lie to stand).** Lie down (90 or 120 s), stand up when the watch vibrates (15 s), then stand still (90 or 120 s). This shows how your heart reacts to standing, including supine and standing rMSSD, heart rate, peak standing heart rate, and the heart-rate jump (ΔHR).

An optional 6 breaths-per-minute breathing guide and a 0, 10, 15, 30, 45, or 60 s calm-down wait are available in Settings.

### Compatible straps (ANT+ and BLE)

Connects straight to your strap, with no phone needed during the test:

- Polar H10, Polar H9, Polar Verity Sense
- Garmin HRM-Pro family, Garmin HRM-Dual
- Wahoo TICKR
- Other standard ANT+ or Bluetooth LE straps **that send RR intervals**

Choose Auto (ANT+ and BLE), ANT+ only, or BLE only. TrueHRV remembers your strap and can forget it from the menu.

**Strap already connected to Garmin?** Try Watch Sensor for Morning HRV. For a direct connection, close phone apps using the strap or try ANT+ if supported.

> **Warning for armbands that send BPM only.** Devices such as the COROS HRM armband send heart rate without RR intervals. HRV cannot be calculated from BPM alone. TrueHRV detects this and shows "No RR Intervals!" instead of making up a number.

### Clean signal and honest results

- Ignores beats outside 30 to 200 bpm, beats that jump far from a local median (Strict 15%, Normal 20%, Lenient 25%), and isolated ectopic jumps.
- Keeps the natural beat-to-beat swings of slow breathing, including the 6 breaths-per-minute guide, instead of flagging them as errors.
- Never bridges rejected beats or radio gaps, so fake beat-to-beat differences do not enter rMSSD.
- Reports rMSSD, ln(rMSSD), SDNN, pNN50, resting heart rate, artifact percentage, and a Good, Fair, or Poor signal rating.
- Discards poor-signal readings (over 10% bad beats or fewer than 20 valid beats) without saving or syncing, and asks you to check strap fit and repeat the test.

### Personal baseline, not population averages

- **60-day normal range (SWC).** Uses the mean plus or minus 0.5 SD of your own ln(rMSSD).
- **7-day rolling baseline.** Compares recent days against your normal range.
- **Personal 1 to 10 score.** Once calibrated, 5.0 is your own 60-day average.
- **Range position and Context page.** Shows whether today is Above, Within, or Below your normal range, plus 7-day variability (CV), rMSSD/RR, and 7-day vs 60-day resting heart rate.
- **Two-day confirmation.** A single mild dip stays Green, and a single-day drop alone does not turn advice Red. It takes a second low day, elevated resting heart rate, a 7-day downward trend, or high standing heart-rate jump.
- Needs 4+ valid days to leave the BUILDING stage. Days tagged Sick or Injury stay out of your baseline.
- Several days of high HRV with low resting heart rate show Amber with "check food & load" because that pattern can reflect adaptation, fatigue, or low energy intake. It is not a diagnosis.
- Readiness Metric setting lets you base advice on ln(rMSSD) (default) or on normalised ln(rMSSD/RR).

### Quick check-in and habit insights

After each test, rate sleep, fatigue, soreness, stress, and physical readiness (1 to 5), then add any of 9 lifestyle tags: Alcohol, Travel, Sick / Unwell, Hard Session Yesterday, Late Meal, Late Caffeine, Injury / Pain, Menstrual Cycle, Low Intake / Dieting. Sick and Injury make the advice more cautious.

The **Tag insights** screen (SELECT on the 14-day trend) compares your typical rMSSD on days with each tag versus days without it. It needs at least 3 tagged and 10 untagged valid days, and it leaves out Sick and Injury. These are associations in your own data, not causes. The home screen also shows a 14-day consistency line (for example, 11/14 days).

Or turn off **Watch check-in** in Settings to save instantly and finish in 10 seconds on the web app with sleep and workouts pre-filled.

### Your data, online or offline

- **FIT activity.** Saved optionally to Garmin Connect with up to 19 custom fields (0 to 18), including sensor source and recognized Bluetooth model, rMSSD, ln(rMSSD), HRV score, resting heart rate, SDNN, pNN50, artifacts, readiness, beat-to-beat RR stream, orthostatic metrics, and Optical Compare fields.
- **Direct Intervals.icu sync.** Sends HRV (rMSSD), SDNN, resting heart rate, readiness, sleep, fatigue, soreness, stress, and a comment with the TrueHRV marker using dedicated TrueHRV fields so overnight watch HRV and resting heart rate stay untouched. Failed uploads from the last two days retry automatically; older days send in batch from the menu.
- **Restore from Intervals.icu.** Brings back only days with the TrueHRV marker without overwriting days already on the watch.
- **Optional TrueHRV Cloud sync and free sign up (TRUE LABS).**
  - Sign up free: `https://truelabs.jonramos.dev/en/app/`
  - Overview: `https://truelabs.jonramos.dev/en/`
  - Pair your watch: `https://truelabs.jonramos.dev/link`
  - Includes 180+ day trends, Poincaré SD1/SD2 plots, Lomb-Scargle PSD spectral balance, filter replay (10 to 35%), resumable upload (up to 75 days), restore on a new watch, and Intervals.icu sport sync.
  - Companion Zone 2 workout lab (TrueAlpha1): `https://truelabs.jonramos.dev/alpha1/en/`
- **TRUE LABS suite: pair with TrueAlpha1.** Complete your recovery and training workflow with **TrueAlpha1**, our companion Garmin Connect IQ data field for live in-workout DFA α1 aerobic thresholds (VT1/VT2) and warm-up readiness, linked with TrueHRV in the unified TRUE LABS web suite (`https://truelabs.jonramos.dev/alpha1/en/`).
- Works 100% offline. No analytics, no ads.
- Glance shows your latest status on supported watches (not the fenix 5 Plus). History and trend screens live on the watch.

### Compatible watches

Many Garmin watches with Connect IQ 3.2.0 or newer, including Forerunner (70, 165, 170, 245, 255, 265, 570, 745, 945, 955, 965, 970), fenix 5 Plus / 6 / 7 / 8 / 9 / E, Epix 2, Enduro, MARQ, Descent, D2, Approach, Venu, Vivoactive 5 / 6, and Instinct AMOLED and Solar models. High-resolution AMOLED launcher icons are included. Check the device list on this page for your exact model.

### Disclaimer

TrueHRV is a wellness and training tool. It is not a medical device and does not diagnose, treat, or prevent any condition. Do not use it to make medical decisions. If you feel unwell, have chest pain, dizziness or fainting on standing, or an abnormal heart rhythm, stop and consult a healthcare professional. Stand up carefully if you are prone to dizziness.

TrueHRV is an independent app. It is not affiliated with, endorsed by, or sponsored by Garmin, Polar, Wahoo, COROS, or Intervals.icu. All product and company names are trademarks of their respective owners and are used only to describe compatibility.

---

## What's New in v1.11.0

Watch Sensor can run the orthostatic test as well as Morning HRV. You can switch before the first valid beat. WATCH readings keep their own baseline.

On a Cloud-linked watch that supports Optical Compare, Diagnostic recording captures 60 seconds and sends the result to the Optical Lab. It does not save a morning reading.

If a Bluetooth device sends only beats per minute, search continues with other straps. A locked strap stays in use if RR intervals pause.

A same-day retake keeps its own score if you change the readiness metric while the watch is still rescoring history.

## Keywords / tags

HRV, heart rate variability, readiness, recovery, morning HRV, stress,
resting heart rate, chest strap, orthostatic test, rMSSD, SDNN, pNN50,
Polar H10, Garmin HRM, Wahoo TICKR, ANT+, Bluetooth, Intervals.icu,
training load, baseline

## Support

Website: https://truelabs.jonramos.dev/en/
Free Cloud sign up: https://truelabs.jonramos.dev/en/app/
Pair watch: https://truelabs.jonramos.dev/link
TrueAlpha1 Zone 2 Lab: https://truelabs.jonramos.dev/alpha1/en/
Contact: jonurnieta@gmail.com
Privacy policy: https://truelabs.jonramos.dev/en/privacy/ (also `PRIVACY.md`)
Tips / Support development: https://buymeacoffee.com/jramosg

## Store images

| Portal Slot | File | Dimensions | File Size | Garmin Limit |
|---|---|---|---|---|
| **Cover Image (Web/Mobile)** | `store/cover_image_500x500.jpg` | `500 × 500` | `56 KB` | `< 300 KB` |
| **Hero Image (Optional)** | `store/hero_image_1440x720.jpg` | `1440 × 720` | `171 KB` | `< 2048 KB` |
| **Screen Image 1 (Readiness)** | `store/screenshots/screen_1_readiness.jpg` | `454 × 454` | `47 KB` | `< 150 KB` |
| **Screen Image 2 (Orthostatic)** | `store/screenshots/screen_2_orthostatic.jpg` | `454 × 454` | `45 KB` | `< 150 KB` |
| **Screen Image 3 (Trends)** | `store/screenshots/screen_3_trends.jpg` | `454 × 454` | `43 KB` | `< 150 KB` |
| **Screen Image 4 (Measuring)** | `store/screenshots/screen_4_measuring.jpg` | `454 × 454` | `46 KB` | `< 150 KB` |
| **Screen Image 5 (Check-in)** | `store/screenshots/screen_5_checkin.jpg` | `454 × 454` | `45 KB` | `< 150 KB` |
