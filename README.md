# TrueHRV

Morning HRV and a guided orthostatic test on your Garmin watch, using a direct chest strap or Garmin Watch Sensor.

[![CI](https://github.com/jramosg/true-hrv-watch/actions/workflows/ci.yml/badge.svg)](https://github.com/jramosg/true-hrv-watch/actions/workflows/ci.yml)
[![License: PolyForm Noncommercial](https://img.shields.io/badge/license-PolyForm%20Noncommercial%201.0.0-blue)](LICENSE)
[![Connect IQ Store](https://img.shields.io/badge/Connect%20IQ-TrueHRV-007CC3?logo=garmin&logoColor=white)](https://apps.garmin.com/apps/b790225f-3cf1-43fa-ad95-859e65c1fbe1)

![TrueHRV hero](store/hero_image_1440x720.jpg)

TrueHRV is a native Connect IQ app written in Monkey C. You choose a sensor, press START, and about a minute later the watch tells you to proceed, reduce or rest. It runs on 98 watch families: fēnix 5 Plus/6/7/8/9/E, Epix 2, Enduro, Forerunner, MARQ, Venu, Vivoactive, Instinct AMOLED and Solar, Descent, D2 and Approach.

Auto connects directly over ANT+ or Bluetooth LE. For either protocol, choose
**Settings, Sensor Mode, Watch Sensor** to use Garmin's beat intervals.
Garmin can supply intervals from the wrist or a connected strap without
identifying the physical sensor. TrueHRV labels these readings `WATCH` and
keeps their baseline separate from direct strap readings.

If direct search takes 20 seconds or the strap supplies no RR intervals,
press START to open the Watch Sensor prompt. Press START again to confirm
or BACK to resume direct search. You can switch only before the first valid
beat. A heart rate in BPM alone cannot start a measurement.

<p align="center">
  <img src="store/screenshots/screen_1_readiness.jpg" width="160" alt="Readiness" />
  <img src="store/screenshots/screen_4_measuring.jpg" width="160" alt="Live measurement" />
  <img src="store/screenshots/screen_2_orthostatic.jpg" width="160" alt="Orthostatic test" />
  <img src="store/screenshots/screen_5_checkin.jpg" width="160" alt="Morning check-in" />
  <img src="store/screenshots/screen_3_trends.jpg" width="160" alt="14-day trend" />
</p>

## Features

**Two protocols**
- Morning HRV: one supine reading of 60, 90, 120 or 180 s, with an optional 0/10/15/30/45/60 s warm-up and a 6 breaths/min pacer.
- Orthostatic test: supine, a 15 s stand-up, then standing. The watch vibrates at each phase change and reports supine and standing rMSSD, peak HR, ΔHR and the stand/supine ratio.

**Signal handling**
- Rejects beats outside 300-2000 ms and beats that stray from a local median (15 / 20 / 25 % tolerance).
- Keeps the large swings of strong respiratory sinus arrhythmia, including paced breathing, instead of flagging them as artifacts.
- Never bridges rejected beats or radio gaps, so they add no fake differences to rMSSD.
- Discards poor-signal readings (more than 10 % artifacts or fewer than 20 valid beats) and asks you to repeat.
- Reports rMSSD, ln(rMSSD), SDNN, pNN50, resting HR and a signal-quality rating.

**Personal baseline**
- A 60-day normal range of your own ln(rMSSD), mean ± 0.5 SD, compared with a 7-day rolling average.
- A 1-10 score where 5.0 is your own 60-day mean.
- Green / Amber / Red advice. A single low day stays Green. A second low day confirms the drop.
- Days tagged Sick or Injury stay out of the baseline. The app needs 4 valid days to leave the building stage.
- Several days of high HRV with a low resting HR give Amber with "check food & load": it can be adaptation, fatigue or low energy intake.
- Readiness can be decided on ln(rMSSD) (default) or on ln(rMSSD/RR), which takes out the heart-rate dependence.

**Check-in and insights**
- Rate sleep, fatigue, soreness, stress and readiness from 1 to 5, then add up to 9 tags (alcohol, travel, illness, hard session, late meal, late caffeine, injury, menstrual cycle, low intake / dieting).
- Tag insights show the typical rMSSD change on tagged days. They are associations in your own data, not causes.

**Your data**
- A FIT activity in Garmin Connect with up to 13 custom fields.
- Direct upload to the Intervals.icu Wellness API with your own key, in batches, plus restore from Intervals.icu on a new watch.
- Optional TrueHRV Cloud sync (free beta) for 180-day trends, Poincaré plots, spectral balance and filter replay. The app works fully offline without it.
- No analytics and no ads.

## Supported sensors

| Sensor | Protocol | RR intervals | Works |
|---|---|---|---|
| Polar H10 (recommended) | ANT+, BLE | Yes | Yes |
| Polar H9 | ANT+, BLE | Yes | Yes |
| Polar Verity Sense | ANT+, BLE | Yes | Yes |
| Garmin HRM-Pro / Pro Plus / Dual | ANT+, BLE | Yes | Yes |
| Wahoo TICKR | ANT+, BLE | Yes | Yes |
| COROS Heart Rate Monitor | BLE | No (BPM only) | No |

Any strap that broadcasts standard ANT+ Heart Rate or the BLE Heart Rate Service and includes RR intervals should work. Choose Auto, ANT+ only or BLE only in settings.

### Strap not found?

In direct mode TrueHRV opens its own ANT+ channel and its own Bluetooth scan. A strap that shows up in a watch activity can still be missing here. After 20 s without a strap the watch shows "No strap yet" and cycles through what to try:

1. **Wet the strap pads.** Many straps (Garmin HRM 600, HRM-Pro, Polar H9/H10) only transmit once they detect a heartbeat.
2. **Free the strap from the phone.** A Bluetooth strap connected to a phone app (Garmin Connect, Polar Beat/Flow, Zwift, Strava…) often stops advertising and the watch cannot see it. Close that app or turn off the phone's Bluetooth while measuring.
3. **Set Sensor Protocol to ANT+ Only** for straps that also broadcast ANT+ (Garmin HRM 600, HRM-Pro, HRM-Dual, Polar H9/H10 with ANT+ on, Wahoo TICKR). ANT+ works even while the phone holds the Bluetooth link.
4. A **Bluetooth-only strap** (Polar H7, for example) needs Auto or BLE Only and must not be connected to a phone.
5. If you **changed straps**, TrueHRV looks for any ANT+ strap once the saved one has not answered for 30 s. "Forget Paired Sensor" in the menu does it at once.

More in the [user guide](docs/USER_GUIDE.md#banda-no-encontrada) (Spanish, with an English summary).

## Install

Get TrueHRV from the [Connect IQ Store](https://apps.garmin.com/apps/b790225f-3cf1-43fa-ad95-859e65c1fbe1). The [user guide](docs/USER_GUIDE.md) covers strap setup, pairing, protocols and troubleshooting.

## Build from source

You need the [Connect IQ SDK](https://developer.garmin.com/connect-iq/sdk/) (installed through SDK Manager, with device files) and Python 3.

For Store exports and individual builds of Forerunner 245, fēnix 6, fēnix 6S and Enduro, use Node.js 22+ and pnpm 12. The build script installs the locked source optimizer on first use and generates source overrides for these four devices under `bin/low-memory`. Garmin's compiler handles signing. Building these models directly from `monkey.jungle` alone can exhaust memory at startup.

These four devices retain Watch Sensor and direct strap recording. History is read-only and Optical Compare is unavailable.

```bash
# One-time: create a local signing key (git-ignored, never commit it)
openssl genrsa -out developer_key.pem 4096
openssl pkcs8 -topk8 -inform PEM -outform DER \
  -in developer_key.pem -out developer_key.der -nocrypt
rm developer_key.pem

./scripts/build.sh fenix7pro        # bin/TrueHRV-fenix7pro.prg
./scripts/build.sh --sim fenix7pro  # open in the simulator
./scripts/build.sh --export         # bin/TrueHRV.iq for all targets
```

Run the verification suite (static checks, asset checks, and numeric tests against a Python mirror of the algorithms):

```bash
python3 tests/verify_project.py
```

CI runs the same suite on every push and pull request.

## Repository layout

```text
source/            Monkey C code
  sensors/         ANT+ and BLE receivers, radio arbitration
  hrv/             HrvCalculator, BaselineEngine, InsightsEngine
  export/          FIT recorder, Intervals.icu sync
  storage/         Settings and history
  cloud/           Optional TrueHRV Cloud pairing and sync
  ui/              Views and delegates
  tests/           On-device parity tests
resources*/        Strings (EN/ES), icons, FIT fields, settings
store/             Connect IQ listing text, screenshots, images
docs/              Guides, methods, validation (see below)
research/          Reproducible validation and calibration studies
scripts/           build.sh, set_version.py, watch test helpers
tests/             verify_project.py
```

## Documentation

Most long-form documents are written in Spanish.

| Document | Contents |
|---|---|
| [User guide](docs/USER_GUIDE.md) | Setup, protocols, settings, Intervals.icu, troubleshooting (ES, with an English summary) |
| [Architecture](docs/ARCHITECTURE.md) | State machine, ANT+/BLE handling, algorithms |
| [Methods](docs/METHODS.md) | Algorithms with `file:line` trace tags into the source |
| [Validation](docs/VALIDATION.md) | What has been verified, and what has not |
| [Research agenda](docs/RESEARCH.md) | Research questions and the path to real-world validation |
| [Research suite](research/README.md) | Filter validation, simulator test runner, engine calibration, FIT analysis |
| [Store listing (EN)](store/STORE_LISTING_EN.md) · [(ES)](store/STORE_LISTING_ES.md) | Connect IQ Store copy |
| [Changelog](CHANGELOG.md) | Release history |
| [Privacy policy](PRIVACY.md) | EN/ES |

## Validation status

The filter and the readiness engine have been verified with unit tests, a float32 Python port, a synthetic RR study and bit-exact runs in the Connect IQ simulator. A single-subject pilot (four FIT recordings from the author) found defects the simulator missed. TrueHRV has not been validated against ECG-grade references in a real cohort. [`docs/VALIDATION.md`](docs/VALIDATION.md) lists each claim and its evidence.

## Disclaimer

TrueHRV is a wellness and training tool, not a medical device. It does not diagnose or treat any condition. Stop and see a professional if you feel chest pain, dizziness or an abnormal heart rhythm. Stand up slowly during the orthostatic test if you are prone to dizziness.

TrueHRV is independent and has no affiliation with Garmin, Polar, Wahoo, COROS or Intervals.icu. Those names appear only to describe compatibility.

## License

[PolyForm Noncommercial 1.0.0](LICENSE). You can read, use, modify and share the code for non-commercial purposes: personal use, study, research and teaching. Commercial use, including redistributing the watch app or derivatives through paid stores or services, needs written permission. The code is source-available, not open source by the OSI definition. The TrueHRV name and logo fall outside the license.

The TrueHRV Cloud web app and backend live in private repositories. Their tests use `tests/verify_project.py` from this repo as the reference implementation.
