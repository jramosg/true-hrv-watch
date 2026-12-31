# TrueHRV architecture

## 1. High-level flow

```mermaid
flowchart LR
    S["External Strap\n(ANT+ 120 / BLE 0x180D)"] --> SM["SensorManager\n(Direct or Garmin)"]
    G["Garmin intervals (strap or wrist)"] -->|"WATCH, both protocols"| SM
    SM -->|"RR (ms) + Gaps"| MV["MeasureView\n(Morning or Orthostatic)"]
    MV -->|"Live RR + Save on End"| FIT["FitRecorder\n(Fields 0..18)"]
    MV -->|"Provisional Eval"| BE["BaselineEngine\n(7d vs 60d SWC)"]
    MV -->|"Result + fitSaved"| QV["QuestionnaireView\n(1-5 Scores + 8 Tags)"]
    QV -->|"Final DailyRecord"| BE
    BE -->|"Advice"| HS["HistoryStore\n(75d Storage, 7d on 128 KB watches)"]
    BE -->|"Summary"| SV["SummaryView\n(3 or 4 Pages)"]
    HS -->|"Tag Insights & 14d Consistency"| IE["InsightsEngine\n(Pure Functions)"]
    HS <-->|"PUT & GET /wellness"| IC["IntervalsSync\n(Intervals.icu API)"]
```

## 2. Measurement and orthostatic state machine

```mermaid
stateDiagram-v2
    [*] --> SEARCHING: Start direct sensor or Watch Sensor
    SEARCHING --> ERROR_NO_RR: Watch Sensor unavailable or no valid interval within 20 seconds
    SEARCHING --> ERROR_NO_RR: Unproven BLE device sends 15 packets without RR and ANT+ is unavailable
    ERROR_NO_RR --> SEARCHING: BLE cooldown expires
    SEARCHING --> WARMUP: First valid RR beat (warmup > 0)
    SEARCHING --> RECORDING: First valid RR beat (warmup = 0)
    WARMUP --> SEARCHING: Link drops before first RR
    RECORDING --> SEARCHING: Link drops before first RR
    WARMUP --> RECORDING: Warmup timer elapsed
    RECORDING --> STAND_UP: Ortho mode & supine complete (add FIT lap)
    RECORDING --> QUESTIONNAIRE: Morning complete (provisional eval & save FIT)
    STAND_UP --> STANDING: 15s stand transition elapsed (Peak HR captured)
    STANDING --> QUESTIONNAIRE: Standing complete (provisional eval & save FIT)
    QUESTIONNAIRE --> SUMMARY: Final eval with tags, save DailyRecord & sync Intervals.icu
```

## 3. Sensor protocol details

- **Watch Sensor (both protocols):** `WatchSensorReceiver.mc` subscribes to Garmin beat intervals without forcing the onboard sensor. Garmin can route a connected strap or wrist data. [HeartRateData](https://developer.garmin.com/connect-iq/api-docs/Toybox/Sensor/HeartRateData.html) does not identify the source per beat. `WATCH` can supply supine and standing phase measurements as well as a morning reading; the 15-second orthostatic transition is timed but excluded from HRV calculations. Keep its baseline separate from direct ANT+/BLE. A registered sensor alone cannot establish provenance. Never infer intervals from BPM.
- **Optical Compare:** secondary stream for direct measurements only. Matching streams can reflect the same strap. A comparison record alone does not establish independent wrist data.
- **ANT+ (`AntHrmReceiver.mc`):** Opens a passive receive-only `Ant.GenericChannel` on ANT+ network (`deviceType = 120`, `radioFrequency = 57`, `messagePeriod = 8070`). Beat interval ticks (`1/1024 s`) wrap at `65536`; Page `4` is used to recover single missed beats (`beatDelta == 2`), while larger drops emit `onAntBeatGap()` so successive-difference pairs are never fabricated. The channel searches for the saved strap's device number; if it has not answered after 30 s (`SensorManager.ANT_PIN_S`), `SensorManager` opens a new receiver with the wildcard device number `0`, so a new or replaced strap is found without "Forget Paired Sensor".
- **BLE (`BleHrmReceiver.mc`):** Registers GATT Heart Rate Service `0x180D` with `0x2A37` + CCCD `0x2902`, uses a single-flight GATT write guard (`_gattBusy`), and decodes 8/16-bit HR and `1/1024 s` RR arrays. After 15 packets without RR from an unproven device, the receiver skips it for the current search and pauses Bluetooth scanning for 15, 30, or 60 seconds. ANT+ can still acquire a strap in Auto mode. A locked Bluetooth strap stays connected through missing RR packets.
- **No strap found (`MeasureView.mc`):** after 20 s of searching the title reads "No strap yet" and the hint line cycles every 3 s through the usual hint and fixes: turn off the phone's Bluetooth (a strap held by a phone stops advertising), try ANT+ Only, wet the strap pads. ANT+ Only mode suggests Auto instead of the phone. A BLE device that is connecting keeps the line.

## 4. HRV4Training signal and baseline engine

1. **Artifact rejection (`HrvCalculator.mc`).**
   - Rejects non-physiological intervals outside `[300, 2000]` ms.
   - Tracks an 11-beat sliding window of accepted intervals, computing its local median and MAD so the deviation envelope adapts to smooth high-amplitude respiratory sinus arrhythmia (including 6 breaths/min guided breathing) up to a hard `55%` cap while remaining tight at low HRV around the configured threshold (`15% / 20% / 25%`).
   - Guards continuous beat pairs with an adjacent jump cap (`min(threshold + 5%, 25%)`) relaxed up to `32%` only along a smooth damped linear trend (`pred = prev + 0.65 * (prev - prev2)`), rejects compensatory-pause rebounds immediately following a rejected premature beat, and re-seeds the window after 4 consecutive physiological rejections; any rejected beat or radio gap breaks the adjacent pair chain for `rMSSD` and `pNN50`.
   - The tolerance is widened only if window MAD/median >= 5% (`MAD_WIDEN_MIN_FRAC`). Known trade-off (synthetic data and simulator, no recorded RR yet): with normal or high RSA the effective rejection boundary can lie a few percentage points above the configured threshold, and sustained level shifts can briefly alternate accept/reject (a few beats).
2. **Baseline classification (`BaselineEngine.mc`).**
   - Partitions history by sensor family before evaluation: `WATCH` records
     inform only the Garmin-source baseline, while direct ANT+/BLE records
     inform the direct-sensor baseline.
   - Filters baseline-eligible records via `isBaselineEligible(r, metric)`: excludes readings with `rmssd <= 0`, `artPct > 10%`, `TAG_SICK`, or `TAG_INJURY` (and, on the normalised metric, `rhr <= 0`; `TAG_LOW_INTAKE` never excludes a day) from the 7-day rolling mean, 60-day HRV/RHR mean/SD/SWC, and `daysCollected` (including today's record when ineligible).
   - Picks the decision series from the `readinessMetric` setting (`evaluate` delegates to `evaluateWith(today, history, metric)`): `ln(rMSSD)` (default) or `ln(rMSSD / mean RR)` = `lnRmssd + ln(rhr / 60000)`. Score, `rangePos` and the drop and trend rules use it; the stored `BaselineStatus` fields (`baseline7d`, `mean60d`, `swc*`, `todayLn`) stay `ln(rMSSD)`. Switching the setting re-scores the stored history (`HistoryStore.refreshForMetric`, from the menu, `onSettingsChanged` and app start), and the setting goes to TrueHRV Cloud as `config.readiness_metric`.
   - Computes 7-day rolling mean of `ln(rMSSD)` (`baseline7d`, tracking sample count in `BaselineStatus.count7`) and 60-day normal range (`mean60d +/- 0.5 * max(sd60d, 0.08)`).
   - Requires at least `MIN_7D_SAMPLES = 3` eligible records in the 7-day window (`status.count7 >= 3`) before 7-day downward trend rules (`RED`/`AMBER` `TREND_DROP`) can trigger; with fewer samples, evaluation falls through to acute drop, elevated RHR, orthostatic, fatigue, and green rules.
   - Applies a two-day confirmation to the single-day HRV rules: a drop on one day only raises the advice if the previous eligible measurement (at most `MAX_CONFIRM_GAP_DAYS = 3` days old) was low as well. `RED`/`SEVERE_DROP` needs today and the previous day below `severeLow` (`mean60d - 1.0 * effSd`) with `daysCollected >= 7`; `AMBER`/`ACUTE_DROP` needs either today below `severeLow` or today and the previous day below `swcLow`. A single mildly low day stays `GREEN`, and the summary still shows `Below normal range`. The 7-day trend rules, the orthostatic rules, the elevated-RHR rule and the Sick/Injury overrides are not affected.
   - Evaluates daily readiness (`BUILDING` < 4 eligible days, `GREEN`, `AMBER`, `RED`) incorporating acute drops, 7-day downward trends, elevated RHR (`> mean + 1.5*SD`), Orthostatic `ΔHR`, high HRV with low resting HR for several days (`REASON_HIGH_HRV_LOW_HR`: today, the previous eligible day and the 7-day mean above `swcHigh` on raw `ln(rMSSD)`, `rhr7d < rhrMean60d - effRhrSd`, resting HR known on every day of the window, `daysCollected >= 7`; Amber only, after every negative rule), high fatigue + poor sleep, and today's `TAG_SICK` / `TAG_INJURY` safety overrides (minimum `AMBER`, or `RED` for `TAG_SICK` with low HRV or elevated RHR once `daysCollected >= 4`).
   - Computes athlete-relative `BaselineStatus.score` once calibrated (`daysCollected >= 4`: `clamp(5.0 + 2.5 * (todayLn - mean60d) / effSd, 1.0, 10.0)`), falling back to the absolute `(lnRmssd - 1.5) * 2` formula while `BUILDING`. At the end of measurement (after the `QUALITY_POOR` discard gate, before opening `QuestionnaireView`), `MeasureView.finishMeasurement` builds a provisional `DailyRecord` via `HrvModels.DailyRecord.fromResult(result, now)` (tags = 0, no subjective scores), evaluates `BaselineEngine.evaluate`, sets `result.score = status.score`, and immediately closes and saves the FIT activity via `FitRecorder.finishAndSave(result, status.adviceCode)` so the FIT session duration and RR chart exclude check-in time. `QuestionnaireDelegate.finalizeAndOpenSummary` then builds the final `DailyRecord` via `HrvModels.DailyRecord.fromResult`, attaches the subjective check-in scores and tags, re-evaluates `BaselineEngine.evaluate`, assigns `status.score` to both `DailyRecord.score` and `HrvMeasurementResult.score`, saves to `HistoryStore`, and passes `fitSaved` to `SummaryView` (previously stored records keep their original absolute score). Because the FIT file is finalized before check-in, the FIT `readiness` field (field 7) stores the provisional (tag-less) advice, whereas the saved `DailyRecord`, `SummaryView`, glance, and Intervals.icu reflect the final advice including check-in scores and lifestyle tags.
   - Computes display-only interpretation fields on `BaselineStatus`: `rangePos` (`-1` below `swcLow`, `0` within or while `BUILDING`, `+1` above `swcHigh`), 7-day coefficient of variation `cv7` / `cv7Valid` (`100 * SD / mean` of eligible 7-day `ln(rMSSD)` when `count7 >= 4`), and the 60-day baseline-eligible orthostatic `dHr` mean (`orthoDhrMean60d` / `orthoCount60d`, displayed on the Orthostatic summary page when `>= 5`). These do not alter advice codes or thresholds.
   - `SummaryView` presents 3 pages for morning readings (Main with normal-range position label, Session Details, Context showing CV 7d, `rMSSD/RR %`, 7d/60d RHR, and baseline days) and a 4th Orthostatic page when applicable.

3. **Personal tag insights and consistency (`InsightsEngine.mc`).**
   - `computeTagInsights(history)` evaluates each lifestyle tag except `TAG_SICK` and `TAG_INJURY` across records passing `BaselineEngine.isBaselineEligible(r)` (valid signal, not Sick/Injury), splitting into tagged vs untagged days without per-record allocations. Requires `>= 3` tagged and `>= 10` untagged days, computes `effectPct = (exp(meanLnTagged - meanLnUntagged) - 1) * 100`, flags `lowSample` when `nTagged < 6`, and sorts descending by `|effectPct|`. Rendered in `InsightsView` / `InsightsDelegate` (opened via `SELECT`/tap on `TrendsView` on watches that keep at least 13 records, returning via `BACK`).
   - `computeConsistency(history, todayDateKey)` counts unique measured calendar days in the last 14 and 7 days from `DailyRecord.date` (`YYYY-MM-DD`) keys using integer civil-date arithmetic and a 14-bit bitmask (no extra storage or heap allocations), coloring the `HomeView` consistency line amber when `< 5` of the last 7 days have a reading.

## 5. Connect IQ memory and glance isolation

- `TrueHrvGlanceView` (`source/ui/GlanceView.mc`) and `TrueHrvApp.getGlanceView()` carry the `(:glance)` annotation.
- `GlanceView` reads `"hrv_history_v1"` directly from `Toybox.Application.Storage` and uses no foreground modules (`Theme`, `HistoryStore`, `BaselineEngine`, `InsightsEngine`) or foreground string resources, keeping Glance memory footprint minimal across all devices.
- **History size depends on the watch.** `HistoryStore.maxRecords()` returns `MAX_RECORDS = 75` when `System.getSystemStats().totalMemory >= 262144` and `LOW_MEMORY_MAX_RECORDS = 7` otherwise. `saveAll()` and `mergeImportedRecords()` trim with it; the storage key (`"hrv_history_v1"`) and the compact record format are the same on every device, so there is no migration. Total app heap measured in the simulator: fr245, fēnix 6, fēnix 6S and Enduro 126,784 B (the 128 KB class, capped at 7 days); fr255 519,872 B; fēnix 7 Pro, Instinct 3 AMOLED 45 mm, Venu 3 and vívoactive 5 781,880 B; fēnix 6 Pro and fr245m 1,306,040 B (all kept at 75 days, behaviour unchanged).
- **Original seven-record budget (historical measurements).** The earlier build used about 82 KB (release) / 96 KB (debug) of the 126,784 B at start on the fr245, leaving about 44 / 31 KB. `HistoryStore.loadAll()` turns every stored record into a `DailyRecord` (two Strings and about two dozen fields), which costs about 0.64 KB per record at its peak (raw Storage array plus objects alive together), so the history must stay small enough for the heaviest path to fit: finish measurement, check-in, summary and save, then Home, Trends, Insights, History and Settings, for both the morning and the orthostatic protocol. In the debug build (the worst case), with the simulator driver and probes included (about 7 KB of overhead), the lowest free memory was 7.5 KB (morning) and 6.3 KB (orthostatic) with 7 records, versus 6.9 / 5.7 KB with 8 and 5.7 / 4.5 KB with 10, so 7 is the largest cap that keeps 6 KB free in both. Insights needs at least 13 records, so `TrendsDelegate.openInsights()` does not open it on these watches (it returns early when `HistoryStore.maxRecords() < MIN_TAGGED + MIN_UNTAGGED`); Trends, History and Home work with any number of records (Home then shows the last 7 days out of 7, and the Trends title counts the plotted days).
- **Watch Sensor build.** Use `scripts/build.sh` for fr245, fenix6, fenix6s and enduro. The script optimizes Monkey C source for these products before SDK compilation. The unoptimized release ran out of memory on the fr245 simulator at Home. These products omit simultaneous comparison and history deletion, rescore seven days synchronously and keep the primary WATCH receiver. A 60-second synthetic fr245 run with alternating 980/1020 ms intervals, no warmup and no check-in reached Summary and saved 40 ms rMSSD with FIT source 4. This does not establish available memory with a full history or a live sensor.
- **Data stored by older versions.** `HistoryStore.trimStoredToCap()` runs once per launch, before anything loads the history, through `HistoryStore.prepareAtStart()` from `getInitialView()`. On small watches only, it reads the raw Storage array (no `DailyRecord` objects), keeps the last `maxRecords()` entries, releases the full array and writes the short one back. It leaves a missing or malformed value alone and never throws. It is not called from `onStart()` because `onStart()` also runs in the glance process, where `HistoryStore` does not exist. Reading a 75-entry array needs about 29 KB of free heap (measured on the fr245 by shrinking the free heap), which fits at launch in the release build (44 KB free) and, barely, in the plain debug build (31 KB), but not with the simulator driver attached (23 KB).
- **One loaded history per user action.** `QuestionnaireDelegate.finalizeAndOpenSummary()` loads the history once, evaluates, and saves with `HistoryStore.saveRecordInto(history, rec)` instead of calling `loadAll()` a second time; `TrendsView` loads once and derives the last 14 records with `HistoryStore.recentOf(all, 14)`. Before this, both held two full histories at once. `HistoryView` loads the history once, in its first `onShow()` (guarded by `_loaded`, after emptying `_records`), and keeps it while the view lives; returning from a confirmation dialog does not load it again, and the delete path works on that same array instead of building another one.
- **Deleting readings (History screen).** `UP`/`DOWN` move the selection (past either end they leave the screen as before), `START` or a tap on the selected row (or on the hint line) asks to delete that reading, and `MENU` asks to delete all of them. Both questions are `WatchUi.Confirmation` views pushed (not switched to) with a `ConfirmActionDelegate`, which clears its callback after the answer and calls the `HistoryDelegate.executeDeleteOne()` / `executeDeleteAll()` callback only on YES; nothing is deleted by default, and the texts say "from watch". `HistoryStore.deleteRecordFrom(all, dateStr)` removes every record with that date from the array the caller already loaded (it never calls `loadAll()`), recomputes `advice` and `score` of the new latest record with `BaselineEngine.computeLatestStatus` and saves with `saveAll()`, which rewrites `hrv_glance_v1` from that record. If nothing is left (and for delete-all), `HistoryStore.clearAll()` deletes both `hrv_history_v1` and `hrv_glance_v1` and the glance shows "Ready to measure". Deleting is local only: the app never sends an HTTP DELETE, so the Garmin Connect FIT activity and the Intervals.icu entry stay, and "Restore from Intervals" brings an uploaded day back because it only skips dates that exist locally (no list of deleted days is kept, to save memory). `IntervalsSync` keeps the uploaded record's `ts` and calls `HistoryStore.markSynced(date, ts)`, so a finished upload only marks that exact record and never a later re-measurement of the same date. Deleting days changes everything derived from the history; with fewer than 4 eligible days the baseline returns to BUILDING and the score to the absolute formula.
- **Cloud outbox (`Cloud.MAX_OUTBOX = 7`).** Readings that could not be uploaded wait in `"cloud_outbox_v1"`, up to 7 (a week offline); an 8th, or a write that Storage refuses, drops the oldest and sets `"cloud_outbox_overflow_v1"`, which turns the TrueHRV Cloud row into "Queue full - reading lost" until the outbox empties or the watch is unlinked. Every new reading and every upload loads the whole outbox: a full reading (640 beats, 1,708 base64 characters) costs about 2.8 KB of heap, so 7 cost 20.2 KB (measured on fr255, 519,872 B, the smallest watch with the cloud code; `cloudAWeekOfFullReadingsFitsTheOutbox` fails above 24 KB). The 128 KB watches build without the cloud code and are not affected.
- **Per-measurement leak (fixed).** Each measurement attempt used to keep 2 to 5 KB until the app exited, because `MeasureView` and `SensorManager` referenced each other and Monkey C's reference counting never frees such a cycle (a second cycle ran through the `SummaryView` upload callback). `SensorManager.dispose()` stops the radios and drops the delegate, `MeasureView` calls it when the measurement finishes or is cancelled (not in `onHide`, so the Searching recovery after the open-connection prompt keeps working), and `IntervalsSync` releases its callback after invoking it. In the simulator the retained memory per attempt is now 0 B after a one-time residual of about 0.9 KB held by the BLE delegate, so the 6 KB margin above also holds for several attempts in one session.

## Verifying sensor provenance on a physical watch

Use the same watch and firmware for each run. Record the watch model, firmware,
strap model, transport and pairing state separately from the reported source.
A saved pairing is not evidence that the strap supplied the measured beats.

| Setup | Expected result |
|---|---|
| Direct ANT+ or BLE, comparison off | The recorded source matches the direct connection. FIT field 17 is 1 or 2. |
| Direct strap, comparison on, Garmin also using the strap | An identical secondary sequence is flagged as a duplicate. Exclude it from wrist comparisons. |
| Strap already occupying its only Bluetooth connection to Garmin | Choose Watch Sensor before starting, or accept the shortcut after direct search. If Garmin supplies intervals, expect WATCH and FIT code 4. |
| No strap, wrist HR enabled | Confirm Watch Sensor and lie still. Expect WATCH if sufficient intervals arrive. A BPM reading alone must never start recording. |
| Decline the shortcut | Direct search resumes. No WATCH reading is created. |
| Watch Sensor selected or offered during either protocol | Confirm before the first recorded beat. Garmin may provide wrist or connected-strap intervals; the source remains `WATCH`. |
| Repeat a direct reading and a WATCH reading on the same day | Sync both to Cloud. Filter each route independently before selecting the latest reading of the day. The watch history itself retains one reading per date. |

For a study, check the exported sensor code and comparison quality flags before
selecting pairs. A linked comparison can be incomplete or duplicated. Do not
classify WATCH as wrist-only even when no strap is visible in the app.

### Checking the physical sensor classification

Run these cases with synthetic identifiers. Compare local history, a fresh
upload, a delayed upload after reconnecting, FIT import, Intervals.icu restore
and CSV export. Check the original payloads as well as the displayed labels.

| Input | Evidence to retain |
|---|---|
| Direct BLE, `Polar H10 A1B2C3D4` | [Polar H10](https://www.polar.com/en/sensors/h10-heart-rate-sensor/), ECG, chest. The model was inferred from the advertised name. The suffix must stay local. |
| Direct BLE, `Polar H100` or `My H10` | BLE only. A partial name match cannot establish a model. |
| Direct BLE, `Polar Verity Sense A1B2C3D4` | Optical PPG if the sensor delivers usable intervals. Leave exact placement unknown because [Polar supports both arm and temple](https://support.polar.com/e_manuals/verity-sense/polar-verity-sense-user-manual-english/introduction.htm). |
| ANT+ device number only | Direct ANT+. No manufacturer, model, body position or measurement technology inferred from the number. |
| Garmin native stream with a previously saved H10 | WATCH. The saved name must not carry over. |
| Old record without a model, received after a named reading | Preserve its original transport and unknown model. |
| Paired comparison with identical beat sequences | Preserve the duplicate flag even when the primary model is known. Exclude from independent comparisons. |

Change sensors between capture and upload to catch accidental use of the
current pairing for historical data. Search exported fields for the synthetic
suffix and for user-defined Bluetooth names. Neither belongs in a study export.
