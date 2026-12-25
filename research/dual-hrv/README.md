# HRV Pair Test

Can one watch record chest R–R intervals and wrist pulse intervals during the
same minute? **One FIT can hold both sequences. We still need to establish
which sensor supplies Garmin's intervals on a physical watch.**

This is a standalone 60-second Connect IQ test app. It has its own app ID
and storage. It reuses TrueHRV's direct ANT+ and Bluetooth LE receivers and
runs the same interval filter independently on each stream. It does not update
TrueHRV history, readiness or Intervals.icu wellness data. It requires a strap
to start and does not provide wrist-only fallback.

## Why the second column says Garmin

A heart-rate graph loses the beat-to-beat differences needed for rMSSD.
The app reads the strap directly, requests Garmin's
[onboard heart-rate sensor](https://developer.garmin.com/connect-iq/api-docs/Toybox/Sensor.html)
and subscribes to one-second batches of
[beat intervals](https://developer.garmin.com/connect-iq/api-docs/Toybox/Sensor/HeartRateData.html).
The documented array contains milliseconds without a source ID or individual
beat timestamps. Garmin also supports
[heart-rate source switching](https://support.garmin.com/en-US/?faq=Nf8r6ApX4d9lX0G0flEsVA)
on some watches. The normal FIT heart-rate field cannot establish the source.

## Record on a watch

1. From the kit, open `dual-hrv/bin`. Choose **one** `PairTest-<device>.prg`
   matching your exact watch. Follow Garmin's
   [side-loading instructions](https://developer.garmin.com/connect-iq/connect-iq-basics/your-first-app/)
   to copy it to `GARMIN/APPS`, safely eject and disconnect. In a source
   checkout, build the PRG first using the instructions below.
2. **Before opening the app**, go to Garmin **Sensors** or **Sensors &
   Accessories**. Select each saved chest strap and set **Status** to **Off** for
   both ANT+ and Bluetooth entries. An enabled strap can supply both the
   direct strap and Garmin columns. Keep wearing it for the direct connection.
   Leave wrist HR on and select **Every Second** recording if available.
   Note the watch model, firmware, strap model and settings. Restore your
   settings after testing.
3. Wear one known R–R-capable chest strap and keep other transmitters away.
   Open **HRV Pair Test**. The first direct transport providing a valid
   interval wins. Check the strap label where shown. Look for both **beat
   counts** to rise, even if both BPM values already look right.
4. When **Start 60 s** appears, press Start/Select or tap. Stay still through
   the countdown. Back during the test discards the activity. On completion,
   look for **FIT saved** and press Back to exit. The two values on the last
   screen are rMSSD in ms. A dash means that stream failed a check.
   **Garmin = strap** means the intervals matched throughout. Keep the strap
   result, discard Garmin from the comparison and recheck Sensors before retrying.
5. Copy the original FIT from the watch's activity folder or use
   [Export File in Garmin Connect](https://support.garmin.com/en-US/?faq=W1TvTPW8JZ6LfJSfK512Q8)
   and unzip it. Keep the original file. GPX and TCX can omit the custom fields.

**Privacy.** Completing the test saves a real activity. The watch may sync it
to Garmin Connect and linked services under your existing settings. Original
FITs may contain profile, time and device information. The local CSV contains
relative times and intervals, which are still personal health data.

| PRG suffix | Watch |
|---|---|
| `fenix7`, `fenix7pro` | fēnix 7, fēnix 7 Pro |
| `fenix847mm` | fēnix 8 AMOLED 47 or 51 mm |
| `epix2pro47mm` | epix Pro (Gen 2) 47 mm |
| `fr245`, `fr255`, `fr265`, `fr965`, `fr970` | Corresponding Forerunner model |
| `venu3` | Venu 3 |

These are compiler targets. Hardware and firmware behavior may vary.

### If you see "Check native HRM"

On a fēnix 7, exit the app and hold **MENU**, then **Sensors & Accessories**. Select
the [external monitor](https://forums.garmin.com/developer/connect-iq/f/showcase/314512/ant-hrm-heart-rate-monitor-data-field/1596992)
and set **Status** to **Off** for each saved strap entry, including Bluetooth
and ANT+ duplicates. Leave
[Wrist Heart Rate, then Status](https://www8.garmin.com/manuals/webhelp/GUID-C001C335-A8EC-4A41-AB0E-BAC434259F92/EN-AU/GUID-AB9A0CB2-FA4B-4AD0-894B-B4B6808642A7.html)
on **Auto**. Keep the strap on. Reopen the app so it checks the settings
again and connects directly. Changing only **Source Switching** leaves the
external monitor paired and enabled.

In the reader, setup 7 means the onboard request and listener succeeded,
but the watch had an enabled external HR monitor during at least one check.
Aim for setup 3, then use the controls below to check the source. Slightly
different BPM readings or callback times can occur with the very same
interval sequence.

## Check that the sensors are independent

Make three separate recordings. Note the approximate time of each intervention
using the countdown. Allow for buffering and a delay before signal loss.

1. **Both on.** Record a quiet minute with both sensors in place.
2. **Wrist off.** Start normally. After about 15 seconds, lift the watch
   clear of the skin for about 30 seconds, then put it back. Look for Garmin
   intervals to stop while direct strap intervals continue.
3. **Strap off.** Start normally. Interrupt the strap signal for the middle
   of the minute while keeping the watch still against the wrist. Look for
   the opposite result. Check the CSV as well as the counters.

A missing Garmin stream, both streams following the strap, or an ambiguous
result means the source remains unresolved. Repeat the controls after changing
device or firmware. The app permits a strap-only diagnostic recording if
Garmin provides BPM without intervals. **Check native HRM** means the app
saw an enabled external pairing or could not inspect pairing state. **No IBI
listener** means the onboard request or subscription failed.

Use only uninterrupted, quality-checked minutes for comparison after the
controls support independent sources. Repeat across days under similar
conditions. Keep the accepted counts and missing sessions alongside the paired
rMSSD values. The test measures agreement with the chosen strap. It cannot
establish clinical accuracy or that wrist and chest readings are interchangeable.

## Read the FIT locally

Run these commands from `dual-hrv` with Python 3.9+ and keep the sibling
`real-data/fitdec.py` in place. No additional Python packages are needed.

```sh
python3 -B read_pair.py /path/to/recording.fit --csv /path/to/new.csv
```

Omit `--csv` for the summary alone. The reader refuses to overwrite a file.
It checks the FIT checksum, recovers each source in order, and checks accepted
counts and available rMSSD values against the SESSION. A jump exceeding eight
new intervals between stored snapshots means data was lost. Retry with
Every Second recording. The reader also checks older files. If both raw sequences
are nonempty, equal in length and identical to the nearest millisecond,
it withholds Garmin rMSSD and omits Garmin rows from the CSV. The original
FIT retains both streams. Strap half milliseconds round up. Rejected beats
count, and invalid intervals break a match. A partial run of 20 or more
matching intervals triggers a warning only. A difference does not prove
independence.

CSV rows are grouped by source, with one-based ordinals within each source.
`received_ms` is the callback time relative to Start. Several intervals can
share it. The capture window is 0 through 59,999 ms by receipt time. The
first batch can straddle Start and the last batch can fall outside the window.
Do not pair rows by index or interpret receipt time as a precise beat time.

## FIT format and screening rules

Garmin's [field documentation](https://developer.garmin.com/connect-iq/api-docs/Toybox/FitContributor/Field.html)
explains why a single value can lose beats between FIT writes. This test uses
[array fields](https://developer.garmin.com/connect-iq/api-docs/Toybox/ActivityRecording/Session.html)
and repeats the last snapshot in SESSION so the final beats survive even
without a final RECORD. It leaves the standard heart-rate field alone.

| Message | Fields | Meaning |
|---|---|---|
| RECORD | `strap_window`, `garmin_window` | Rolling snapshots of the most recent eight intervals |
| RECORD | `strap_bpm`, `garmin_bpm` | Diagnostic BPM only, 255 indicates missing |
| SESSION | `strap_tail`, `garmin_tail` | Final snapshots in the same format |
| SESSION | `strap_rmssd`, `garmin_rmssd` | Independent filtered rMSSD in ms, absent on a failed check |
| SESSION | `strap_valid`, `garmin_valid` | Accepted interval counts |
| SESSION | `strap_issues`, `garmin_issues` | Screening flags below |
| SESSION | `strap_transport` | 0 synthetic replay, 1 ANT+, 2 Bluetooth LE |
| SESSION | `garmin_setup`, `garmin_callbacks` | Setup flags and in-window callback count, including empty callbacks |

Each snapshot holds 25 unsigned 16-bit integers. Index 0 is the cumulative
count. For zero-based interval `i`, the triple at `1 + 3 * (i % 8)` holds
raw duration, receipt time in ms and flags. Strap units are 1/1024 s and
Garmin units are ms. Beat flag bits are 1 accepted, 2 break before this beat,
4 unrepresentable duration stored as zero. Rejected intervals remain available.

Both streams use TrueHRV's adaptive filter with an initial 20% threshold.
rMSSD uses adjacent accepted intervals and never bridges a rejection or gap.
These additional screening thresholds are experimental.

| Issue bit | Reason to withhold a summary |
|---|---|
| 1 | Signalled break, more than 3 s between intervals, or more than 2.5 s without a Garmin callback including window edges |
| 2 | First or last receipt more than 3 s from its window edge, or raw durations outside 57–63 s in total |
| 4 | Fewer than 20 accepted intervals or more than 10% rejected |
| 8 | Unrepresentable raw value |
| 16 | Live Garmin setup differs from 3 |
| 32 | Garmin duplicates the full strap sequence |

Setup bits are 1 onboard request succeeded, 2 listener registered,
4 enabled external HRM detected, 8 pairing check failed. The app checks
pairings at launch, Start and finish. A value of 3 only confirms setup.

## Reproduce the checks

From the source checkout, set `CONNECTIQ_SDK` to the Garmin Connect IQ SDK
directory and `CONNECTIQ_KEY` to a DER developer key. The build script also
recognizes the active macOS SDK and a local repository developer key.
Install the matching device profile in SDK Manager.

```sh
./build.sh fenix7pro
./build.sh fenix7pro replay
./build.sh fenix7pro gap
./build.sh fenix7pro duplicate
```

The live build is `bin/PairTest-fenix7pro.prg`. With the simulator running,
run the clean, gap and duplicate builds separately and save the generated
activity FITs as `bin/replay.fit`, `bin/gap.fit` and `bin/duplicate.fit`.

```sh
"$CONNECTIQ_SDK/bin/monkeydo" bin/PairSim-fenix7pro.prg fenix7pro
"$CONNECTIQ_SDK/bin/monkeydo" bin/PairGap-fenix7pro.prg fenix7pro
"$CONNECTIQ_SDK/bin/monkeydo" bin/PairDuplicate-fenix7pro.prg fenix7pro
```

The kit includes all three synthetic FITs. Check them with the same commands
used for the source checkout.

```sh
python3 -B test_pair.py
python3 -B test_pair.py bin/replay.fit bin/gap.fit bin/duplicate.fit
python3 -B read_pair.py bin/duplicate.fit --csv strap-only.csv
```

The accelerated replays deliver a synthetic minute in ten updates. All three
recover 60 intervals per source, including six per source from SESSION.
The clean fixture yields 46.875 ms and 20.000 ms. The gap fixture injects
one rejection and a gap in the Garmin stream, withholding its summary while
the strap result stays intact. The duplicate fixture repeats the strap
intervals rounded to milliseconds, setting Garmin issue 32, keeping the
46.875 ms strap rMSSD and writing only strap rows to the CSV.

We also exercised Garmin's simulated listener with an injected strap. With
playback off it supplied no intervals. With playback on it returned 240
intervals totaling 120.357 seconds in one minute. The duration check correctly
withheld the Garmin summary. The [Garmin FIT Python SDK](https://github.com/garmin/fit-python-sdk)
decoded all 15 custom fields consistently with the local reader in all four
simulator files. These checks cover storage and screening. Physical source
identity and wrist accuracy remain untested.
