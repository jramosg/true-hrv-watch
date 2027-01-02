# Changelog

All notable changes to **TrueHRV** are documented in this file.

> **First public release: 1.0.0.** Earlier builds (`1.0.0` to `1.1.0` of the
> private beta on Garmin Connect IQ) were visible only to the developer, so
> this file describes the app as that first release and does not list changes
> against them. What changed between those builds is kept, unedited, in
> `BETA_HISTORY.md` in the private cloud repository.
> What has and has not been verified is in
> [`docs/VALIDATION.md`](docs/VALIDATION.md).

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Fixed

- Optical Compare enables the heart-rate sensor with `setEnabledSensors` and
  `enableSensorType`, re-arms both sensor and listener during warm-up and after
  recording starts when no valid pre-record beats arrive, and shows live `OHR`
  status on the warm-up and recording badge.

## [1.11.1] - 2026-12-30

### Fixed

- Check short and long beat interval pairs before using them to calculate HRV.
  Wait for consistent intervals before resetting the filter after repeated
  rejections (#85).
- Offer a retake when a reading is excluded. Cloud-linked watches can send a
  complete excluded recording to Lab without saving it in watch history (#85).

### Changed

- Group watch settings by task. The TrueHRV Cloud row shows link status, and
  Sync Cloud now shows pending uploads (#86).

## [1.11.0] - 2026-12-28

### Added

- Use Watch Sensor for the orthostatic test, including the option to switch
  before the first valid beat. Readings retain the separate `WATCH` baseline
  and source label in history, FIT and sync (#71, #78).
- Add Diagnostic recording on Cloud-linked watches that support Optical
  Compare. After usable strap RR, the watch warms up for 10 seconds, captures
  for 60 seconds, and sends the result to the Optical Lab. The capture does
  not save a morning reading, FIT activity, or Intervals.icu entry (#79).

### Fixed

- Resume Bluetooth strap search after skipping a device that sends only BPM.
  Keep an active reading when a connected strap temporarily stops sending RR
  intervals (#76).
- Keep a same-day retake when a readiness-metric rescoring pass is still
  running (#81).

### Changed

- Omit unused Glance code on Forerunner 245, fēnix 6, fēnix 6S and Enduro
  (#80).

## [1.10.0] - 2026-12-26

### Added

- Use Watch Sensor for Morning HRV on compatible Garmin watches, with a source
  label and its own readiness baseline. The orthostatic test uses a direct strap.
- Recognize Polar H10 and Verity Sense by direct Bluetooth name. Save the source
  and recognized model in history, FIT fields 17 and 18, and sync.
- Show TrueHRV Cloud custom check-in switches in Lifestyle Tags. Refresh check-in
  configuration when the watch app opens.

### Changed

- Keep history read-only and disable Optical Compare on Forerunner 245, fēnix 6,
  fēnix 6S and Enduro so morning measurements fit in memory.
- Update the English and Spanish store listings, privacy policy and user guide
  with sensor guidance and links to the web app.

## [1.9.0] - 2026-12-23

### Added
- Custom check-in slots can mark a previous-day answer. The watch shows yesterday on that question, and Garmin Connect settings include a Previous day toggle for each local slot.

## [1.8.1] - 2026-12-23

### Fixed
- Optical Compare keeps 120 s low-HR captures: a callback gap flags after 3500 ms, beat silence uses the batch RR coverage, and duration coverage allows 10% (90% min coverage).
- `checkPairing()` clears previous native-HRM and unknown bits before each scan, and counts only enabled non-onboard heart-rate sensors. A saved strap left at Status On still sets setup 7 when it is powered off, not worn, or not connected.
- If `enableSensorType()` returns false while re-arming, Optical Compare binds the listener again instead of leaving it off.

## [1.8.0] - 2026-12-22

### Added
- Configurable morning check-in questions: toggle built-in check-in sliders on or off and add up to 3 custom check-in fields synced from TrueHRV Cloud or configured in watch settings (#17).

### Fixed
- Optical Compare now keeps `Toybox.Sensor` 1 Hz events active while measuring, starts FIT recording before opening the optical window, and re-arms the optical listener only when no pre-record callbacks arrived without turning off onboard HR on teardown.

## [1.7.0] - 2026-12-21

### Added
- Optical Compare records wrist optical intervals during the supine window
  (on by default, can be turned off). Readiness, baseline and history stay
  strap-only. Duplicate streams that copy the strap are discarded. FIT
  fields 13–16 store the optical summary, and a Cloud-linked watch can
  upload raw optical intervals for Lab comparison (#61).

## [1.6.0] - 2026-12-21

### Added
- Manual TrueHRV Cloud sync menu item with pending queue counts (#49).
- Resumable, bounded, and account-isolated Cloud history backfill (up to 75 days, one eligible reading per day) on pairing, with 402/403 plan-limit handling (#51).

### Changed
- Send morning rMSSD, SDNN and resting HR to dedicated Intervals.icu fields set up by the Lab, keeping device overnight HRV and resting HR intact (#55).
- In the watch check-in, BACK now returns to the previous question (including from the tags menu); BACK on the first question or MENU on any step asks for confirmation before skipping.
- Updated watch privacy copy (`PRIVACY.md`, `docs/index.html`) for optional TrueHRV Cloud opt-in.

### Fixed
- Save BLE strap preferences only after valid RR intervals arrive (#45).
- Bound BLE prefix verification to 20 seconds (#44).
- Retry verified BLE straps safely after connection failures (#46).
- Cut BLE RR once per contact outage with live strap-contact feedback (#48).
- Release late BLE links during teardown on exit (#47).

## [1.5.3] - 2026-12-19

### Changed
- The search screen shows the saved sensor, connection progress and troubleshooting tips. Settings shows which sensor the watch remembers.
- During a recording, the watch shows when it is reconnecting and retries the active receiver.

### Fixed
- Warmup waits for the first valid RR interval. Connecting to a strap alone no longer starts the countdown.
- Bluetooth search checks shortened names against the connected strap and retries failed candidates after a 20-second pause.
- **Gaps in chest strap data.** After a Bluetooth disconnect, rMSSD and pNN50 no longer compare beats from opposite sides of the gap. After a long ANT+ interruption, the watch discards stale beat timing so a timer rollover cannot produce a false RR interval.

## [1.5.2] - 2026-12-17

### Fixed
- **Crash when switching to the Normalised readiness metric on a long history.** Reported on a Forerunner 955: selecting Normalised, on the watch or in Garmin Connect, closed the app, and it then would not open until the metric was set back to ln(rMSSD). Switching re-scored all 75 days in one call, each walking the whole history before it; the simulator enforces neither the watchdog nor the memory limit, so it did not show there. The re-score now runs in steps of 5 days from a timer once the first screen is up. If a re-score never finishes, the next start accepts the metric and re-scores only the latest day instead of retrying it, so a failed run can no longer lock the app. The cause is not confirmed by a device log.

## [1.5.1] - 2026-12-17

### Changed
- **The screens draw what the advice is decided on.** Under the Normalised readiness metric, the Home bar, the 7-day line on Home, the 14-day trend (dots, 7-day line and normal range) and the 7d / 60d rows of the Details page now use ln(rMSSD/RR) and the normal range the advice is compared with. They used to draw ln(rMSSD) whatever the setting, so a drop or rise that only followed resting HR showed on the screens but not in the advice, or the other way round. A dot's colour still also reflects the checks that do not depend on its position (two-day confirmation, resting HR, orthostatic, tags, the high-HRV/low-HR flag), and each day was judged against its own day's range. A day with no resting HR is decided on ln(rMSSD), so the chart is drawn on ln(rMSSD) that day.
- **No more logarithms on the screens.** The 7-day mean and the normal range read as rMSSD in ms (`7d: 86 ms`, `Range: 74-95 ms`), or as rMSSD/RR in % under the Normalised metric (`7d: 8.1%`, `Range: 7.7-8.6%`), the same rMSSD/RR as the Context page and Intervals.icu's HRV:HR. Under the Normalised metric the trend is titled "14d rMSSD/RR". The big rMSSD and resting HR on Home stay as measured. The first Details row shows today in the same units as the 7d and 60d rows (rMSSD, or rMSSD/RR) instead of ln(rMSSD).
- The trend footer says "Range" instead of "Norm", which read like "normalised".

## [1.5.0] - 2026-12-17

### Added
- **Amber when HRV stays high while resting HR stays low.** rMSSD above your normal range today, the day before and on the 7-day mean, with the 7-day resting HR below its own range, now gives REDUCE with "HRV up, HR low: check food & load" instead of a green day. A longer RR raises rMSSD without better recovery, so this is the parasympathetic saturation pattern (Plews 2012, Buchheit 2014): good adaptation, but also accumulated fatigue or low energy intake. It asks for a check, never a rest day, needs 7 days of history, and never hides a drop, sick, injury or resting-HR flag. Always on raw ln(rMSSD). (#23)
- **Readiness metric setting.** "Readiness Metric" in the settings menu and in Garmin Connect: `ln(rMSSD)` (default) or `Normalised ln(rMSSD/RR)`, which takes the heart-rate dependence out so a rise that only follows a lower HR no longer scores above range. Switching re-scores the whole history; the screens still draw ln(rMSSD). The setting goes to TrueHRV Cloud with each upload, so update the cloud before this build reaches watches. (#23)
- **Low Intake / Dieting tag.** A new check-in tag, written to Intervals.icu as "Low Intake" and read back by Restore. It shows in Tag Insights, and unlike Sick and Injury it keeps the day in the baseline, so the high-HRV/low-HR flag can see those days. (#23)

### Changed
- **Unlinking TrueHRV Cloud asks first.** Selecting "TrueHRV Cloud" in the settings menu of a linked watch used to unlink it straight away, losing any readings still waiting to upload. It now asks "Unlink TrueHRV Cloud?" and unlinks only on Yes. A double press on the row no longer answers Yes by accident, the same as when deleting readings from History. (#26)
- **The watch keeps a week of readings that TrueHRV Cloud has not received.** A linked watch that cannot reach the server used to keep only the last 2 readings and drop older ones without a word. It now keeps 7, and when one is dropped anyway (an 8th day offline, or the watch's storage is full) the TrueHRV Cloud row in the settings menu says "Queue full - reading lost" until every waiting reading is uploaded or the watch is unlinked. Not on the watches without Cloud sync. (#27)
- **Sending readings to Intervals.icu writes the watch's storage once per batch.** "Sync Intervals" and the retry when the app opens used to read and rewrite the whole history after every reading sent (30 reads and 30 writes for 15 readings); they now load the unsent readings once and save their synced marks once, when the batch ends, fails or the app closes (2 reads, 1 write). If the watch shuts down without closing the app, the next sync finds those readings on Intervals.icu and only marks them. (#24)

## [1.4.0] - 2026-12-17

### Added
- **Restore from Cloud.** A watch linked to TrueHRV Cloud gets "Restore from Cloud" in the settings menu, and runs it once right after linking. It downloads the last 75 days from the portal in pages of 15, the day's latest reading by the portal's rule, and adds the days the watch does not hold yet as synced readings. Readings imported in the portal (an Intervals.icu field mapping, HRV4Training) reach the watch this way too. Not on the watches without Cloud sync (Forerunner 245, fēnix 6 / 6S, Enduro, Instinct 3 Solar 45 mm). Needs TrueHRV Cloud 1.6.0. (true-hrv-cloud#16)

### Changed
- **TrueHRV never writes over an Intervals.icu field you mapped to your own reading.** When the portal maps a built-in field (`hrv`, `restingHR`, `hrvSDNN`) to your own readings, for example from Kubios, the watch learns it from TrueHRV Cloud (each upload and each restore) and leaves a mapped `restingHR` or `hrvSDNN` out of its write. With `hrv` mapped it writes nothing to Intervals.icu and counts the reading as synced: a `TrueHRV` line next to your own `hrv` would make that value read back as a TrueHRV reading. Restore from Intervals ignores mapped fields as well. Needs TrueHRV Cloud 1.6.0; without a Cloud link nothing changes. (true-hrv-cloud#19)
- **"Restore from Intervals" says when it finds no TrueHRV day.** It restores only days whose Intervals.icu notes carry the `TrueHRV` line, so readings kept there by another app (Kubios in `hrv`, or a custom field) never came in, and the item said only "0 restored". When Intervals.icu has no TrueHRV day in the 75 days, it now reads "0 TrueHRV days"; when they are all on the watch already it still says "0 restored". Those readings reach the watch through the portal: map the fields there, then "Restore from Cloud". "Restore from Cloud" still says "0 restored".

## [1.3.0] - 2026-12-16

### Added
- **Readings that did not reach Intervals.icu are sent again when the app opens.** A reading the watch could not write at the end of the measurement (phone away) stayed "Pend." until "Sync Intervals" in the settings menu. The Home screen now retries, once per launch and with the phone connected, the readings of the last two days. Older ones still go with "Sync Intervals".

### Changed
- **Every write to Intervals.icu reads the day first.** Before writing, the watch asks for that day's `hrv` and notes only, a few dozen bytes (the whole day on watches that cannot read JSON lists, as restore already does). A day it cannot read is not written: the reading stays pending for the next retry. This now covers the write at the end of a measurement and "Sync Intervals" too, not only the automatic retry. TrueHRV Cloud 1.5.0 also writes new readings to Intervals.icu, so on a retry (automatic or "Sync Intervals") the day may hold the reading already: when the TrueHRV line and the same rMSSD are there it marks the reading synced without writing. A new measurement is always written. (#18)

### Fixed
- **TrueHRV no longer overwrites your Intervals.icu notes.** The watch replaced the whole wellness Notes (`comments`) field with its own `TrueHRV` line, so notes written in Intervals.icu were lost when you measured again the same day or a reading was sent again. It now replaces only its own line (the one starting with `TrueHRV` followed by ` |` or ` Ortho:`, or the bare marker) and keeps your other lines in order, with the TrueHRV line last. Blank lines and trailing spaces are dropped. This is the same rule TrueHRV Cloud uses, so whichever writes last, the notes come out the same. Restore only takes days with that line and reads tags from it, so a note that mentions TrueHRV or says "Tags:" no longer counts. (true-hrv-cloud#17)

## [1.2.1] - 2026-12-15

### Added
- **The search screen now says what to try when no strap is found.** After 20 seconds without a strap the title reads "No strap yet" and the line below cycles through the usual fixes: turn off the phone's Bluetooth (a Bluetooth strap connected to a phone app such as Garmin Connect, Polar Beat or Zwift often stops advertising, so the watch cannot see it), try Sensor Protocol "ANT+ Only" (for straps that also send ANT+, such as the Garmin HRM 600 and HRM-Pro), and wet the strap pads. In "ANT+ Only" mode it suggests "Auto" instead, for Bluetooth-only straps such as the Polar H7. A Bluetooth sensor that is connecting still shows "Connecting" and its name.
- **Troubleshooting for a strap that is not found** in the README, the user guide and the store listing: TrueHRV runs its own ANT+ and Bluetooth search and never uses the sensors saved on the watch, so a strap that works in a watch activity can still be missing here.

### Fixed
- **A new or replaced ANT+ strap is found without "Forget Paired Sensor".** The ANT+ search only looked for the last ANT+ strap that had connected, so a different strap was never found. If the saved strap has not answered after 30 seconds, TrueHRV now searches for any ANT+ heart rate strap and saves the one that connects.

## [1.2.0] - 2026-12-15

### Added
- **Longer stabilization warm-up: 30, 45 and 60 s.** The warm-up before recording now offers 0, 10, 15, 30, 45 or 60 s (default still 10 s), in the Connect IQ settings and in the on-watch menu. If your previous protocol (with Kubios, for example) rested a minute before recording, you can keep it identical. Beats during the warm-up are still shown but not recorded or analysed.

### Fixed
- **Bluetooth straps no longer leave the app on "Searching Strap" for good.** Several failures in the BLE connection returned without trying again and left the radio idle: the watch refusing to pair (most often because the strap was still paired from a dropped link), a connection that never completed, a missing heart rate service, a failed request to turn on heart rate notifications, a scan that did not start, and a failed profile registration. Each step now has a time limit and a way back to scanning. A dropped strap gets 8 seconds to reconnect by itself. One that stays connected but goes silent is asked again for heart rate notifications after 12 seconds, and dropped and searched again after 30 (optical sensors and dry chest straps can pause for a while).
- **While a Bluetooth sensor connects, the search screen says so** ("Connecting" and the sensor name). Before, a sensor that connected and dropped left no trace.
- **Sensors that leave the heart rate service out of the packet with their name are found.** A device that sends the service only in its raw advertising data, or whose name is that of a heart rate sensor (Rhythm, TICKR, HRM, Polar H…), is tried after 4 seconds without one that advertises the service. A device tried by name that shows no heart rate service, or fails to connect, two times in a row is skipped for the rest of the measurement; your saved strap, any device that advertises the service and any device that has already streamed are never skipped.

## [1.1.1] - 2026-12-13

### Fixed
- **TrueHRV Cloud uploads no longer wait for the next summary screen.** A reading whose upload failed (phone away, no signal, a server error) stayed queued until you finished another measurement, so its beat data could arrive days late, or never if two newer readings pushed it out of the two-reading queue. The watch now retries every 30 seconds, up to three times, while the app is open, and sends anything still queued whenever the Home screen opens. Watches without the cloud client (fēnix 6/6S, FR245, Enduro) are unaffected.

## [1.1.0] - 2026-12-12

### Added
- **Optional watch check-in toggle (`watchCheckin`):** toggle in the on-watch Settings menu ("Watch check-in") or Garmin Connect IQ app settings (enabled by default). When turned off, measurements save immediately to History and Cloud/Summary via `QuestionnaireDelegate.finalizeDirect()` without allocating `QuestionnaireView`, letting athletes complete the 10-second morning check-in on the web app with pre-filled sleep and multi-sport training context.

## [1.0.3] - 2026-12-08

### Added
- Support for the Instinct 3 Solar and Solar Tactical (45 mm and 50 mm). Only the AMOLED Instinct 3 models were supported before. Its 176 px semi-octagon screen gets a compact layout (shorter texts, rows kept clear of the subscreen, black and white colors), and in the app the history is capped at 7 days, as on the Forerunner 245.

## [1.0.2] - 2026-12-08

### Added
- Support for the fēnix 5 Plus family: fēnix 5 Plus, 5S Plus and 5X Plus.

### Fixed
- On small round screens the Home header and the "Pair strap" and "Use H10/HRM chest strap" hints no longer run past the edge of the display. They switch to a shorter text when the full one does not fit.

## [1.0.1] - 2026-12-03

### Fixed
- The Cloud row in the settings menu now shows "Linked" right after pairing finishes. It used to keep saying "Not linked - select" until the menu was reopened, even though the watch was linked.

## [1.0.1] - 2026-12-03

First public release.

### Added
- **RR acquisition from an external chest strap (no wrist optical fallback):**
  - `AntHrmReceiver`: direct `Toybox.Ant.GenericChannel` HRM (`deviceType 120`) decoding 1/1024 s beat timestamps, 16-bit rollover, Page 4 missed-beat recovery and gap flagging. Payload bytes are masked with `& 0xFF`, `MSG_ID_RF_EVENT` is checked, beat pairs are cleared on search dropouts and the channel is reopened or released cleanly on `MSG_CODE_EVENT_CHANNEL_CLOSED` or a failed `open()`.
  - `BleHrmReceiver`: direct `Toybox.BluetoothLowEnergy` Heart Rate Service (`0x180D` / `0x2A37`) parser with single-flight CCCD writes, a retry if `registerProfile` is interrupted by `onHide()`, and an explicit warning for optical bands that omit RR intervals (for example the COROS HRM armband; after 15 packets without RR).
  - `SensorManager`: automatic dual-radio arbitration (`ANT+` and `BLE`) that locks onto the first sensor delivering valid RR, remembers the preferred sensor id/name, restarts the search every 12 s (`ensureSearching()`), does not show a terminal BLE error while ANT+ is still searching, and recovers after Garmin's "Uses an open connection?" system prompt. `dispose()` stops the radios and drops the view when a measurement ends or is cancelled.
- **Measurement protocols:**
  - **Morning HRV:** 0/10/15 s stabilization warm-up, then 60/90/120/180 s of recording, optional guided breathing at 6 breaths/min, configurable in the Connect IQ settings (`measureDurationSec`) and in the on-watch settings menu. Cancelling needs a double BACK inside a 3-second window.
  - **Guided orthostatic test:** supine 90/120 s, 15 s stand-up transition capturing peak HR, standing 90/120 s; supine vs standing rMSSD, Delta HR and stand/supine ratio.
- **HRV analytics (`HrvCalculator`):** physiological bounds (300-2000 ms), an 11-beat sliding-window artifact filter with a MAD-scaled median tolerance (selectable 15/20/25 %), a damped linear trend so steep smooth respiratory sinus arrhythmia (RSA) is kept, a compensatory-pause guard after premature beats, and a re-seed after 4 consecutive physiologically valid rejections so a fast sustained HR shift cannot lock the filter. The tolerance is only widened when the window MAD/median is at least 5 % (`MAD_WIDEN_MIN_FRAC`), so low-HRV recordings keep the configured threshold. Outputs `rMSSD`, `ln(rMSSD)`, `SDNN`, `pNN50`, resting HR and a signal-quality class. Validated on synthetic RR data and in the simulator, not yet on recorded exercise or paced-breathing RR: with normal or high RSA the effective rejection boundary can sit a few points above the setting.
- **Signal-quality gate:** a measurement with fewer than 20 valid beats or more than 10 % artifacts (`QUALITY_POOR`, in either phase of an orthostatic test) is discarded: the FIT session is dropped and `PoorSignalView` asks to repeat it instead of continuing to the check-in, the readiness evaluation, the history or the Intervals.icu upload.
- **Readiness (`BaselineEngine`):**
  - 7-day rolling `ln(rMSSD)` baseline against a 60-day normal range (mean ± 0.5 SD, the smallest worthwhile change), with Green / Amber / Red / Building advice from the rules on acute drop, 7-day trend, resting HR elevation, orthostatic stress, fatigue and the Sick/Injury tags.
  - `QUALITY_POOR` days and days tagged Sick or Injury never feed the baseline (`isBaselineEligible`), although today's Sick/Injury tag still sets Amber/Red. The 7-day trend rules need at least 3 eligible samples in the window (`MIN_7D_SAMPLES`), so gaps and illness do not raise false trend alerts.
  - **Two-day confirmation:** `RED`/`SEVERE_DROP` needs today and the previous eligible measurement (at most 3 days old) below mean - 1 SD, and `AMBER`/`ACUTE_DROP` needs today below mean - 1 SD or today and the previous day below the normal range. A single mildly low day stays Green and is still shown as "Below normal range". On simulated stationary data this lowers non-green days from 35.7 % to 27.5 % and red days from 18.2 % to 9.3 %, at the cost of detecting a real -1 SD drop within two days in 81 % of cases instead of 91 %.
  - **Athlete-relative 1-10 score:** once calibrated (`daysCollected >= 4`) it is `clamp(5.0 + 2.5 * z, 1.0, 10.0)` from today's `ln(rMSSD)` against the 60-day mean and a floored SD (an absolute formula is used while `BUILDING`). The same score is used in the summary ring, glance, history, FIT `hrv_score` and Intervals.icu `readiness`.
- **Morning interpretation (`SummaryView`, 3 pages, 4 for orthostatic tests):** the normal-range position (*Above / Within / Below normal range*) under the advice title; a **Context** page with the 7-day `ln(rMSSD)` coefficient of variation (needs 4 samples, otherwise `n/a (<4)`), `rMSSD/RR %`, 7-day vs 60-day resting HR and the baseline days collected; and, for orthostatic tests, today's Delta HR against your 60-day orthostatic average once 5 eligible readings exist. These are display-only and do not change the advice rules.
- **Morning check-in and 8 lifestyle tags:** sleep quality, fatigue, soreness, stress and physical readiness (1-5), plus *Alcohol*, *Sick*, *Travel*, *Hard Session*, *Late Meal*, *Late Caffeine*, *Injury* and *Cycle*. `InsightsEngine` + `InsightsView` (opened with `SELECT`/tap on the trend screen) show personal, non-causal rMSSD differences on tagged vs untagged eligible days (at least 3 tagged and 10 untagged days, sorted by effect size, flagged as low sample under 6 tagged days). A 14-day consistency line on the home screen turns amber below 5 of the last 7 days.
- **Delete readings:** on the History screen `START` (or a tap on the selected row or the hint line) deletes the selected reading and `MENU` deletes all of them, always after a confirmation that says "from watch" (EN/ES). The confirmation ignores a *Yes* that arrives within 700 ms, because `START` both opens it and confirms it. Deleting is local only: the FIT activity in Garmin Connect and the Intervals.icu entry stay, and "Restore from Intervals" can bring an uploaded day back. The advice and score of the new latest reading are recomputed and the glance is updated; deleting every reading clears the glance too.
- **Watch UI and glance:** responsive layouts for 94 Garmin watch families (146 hardware variants), English and Spanish, a 14-day trend chart, a scrollable history of up to 75 days, an on-watch `Menu2` settings menu, an isolated `(:glance)` view, and native `60x60` AMOLED launcher icons. Texts and rows were checked on 240 px, 260 px and 454 px round screens in both languages. History navigation: `UP` at the top returns to the trend screen and `DOWN` at the bottom wraps to Home.
- **Limited-memory watches:** the 128 KB-class watches (Forerunner 245, fēnix 6 / 6S, Enduro; 126,784 B of app heap) keep only the 7 most recent days (`HistoryStore.maxRecords()`; every other watch keeps 75). Insights is not offered there (it needs 13 records), the home consistency line counts the last 7 days out of 7 and the trend title counts the plotted days. The history is loaded once per user action (`saveRecordInto`, `recentOf`), the stored array is trimmed once at launch (`trimStoredToCap()`), and the measurement and upload paths release their references (`SensorManager.dispose()`, the `IntervalsSync` callback) so memory does not accumulate across attempts. Verified on simulators, not on hardware (see `docs/VALIDATION.md` §5).
- **FIT export (`FitRecorder`):** 13 `FitContributor` developer fields (`0..12`) including the live RR chart stream and the orthostatic summary metrics; the activity uses `SPORT_GENERIC` so Garmin Connect hides strength-training cards. The activity is closed and saved when the measurement ends (before the check-in), using a provisional record for the readiness field, so its duration is the measurement's. This last behaviour is implemented and statically verified, but confirming it on a real watch is pending.
- **Intervals.icu (optional, your own API key):**
  - Upload: `PUT /api/v1/athlete/{id}/wellness/{yyyy-MM-dd}` with Basic `API_KEY` auth, subjective scores, orthostatic summary, lifestyle tags and a comment that always starts with the `TrueHRV` marker. Unsynced days go in batches (at most 15 per pass, with `athleteId` sanitization and a loop guard) and each upload marks exactly the record it sent (`markSynced(date, ts)`).
  - Restore ("Restore from Intervals" / "Restaurar desde Intervals"): reads the last 75 days in five 15-day chunks (`GET .../wellness?oldest=...&newest=...&fields=...`), with a per-day `GET .../wellness/{yyyy-MM-dd}` fallback on watches that cannot read root JSON arrays. It imports only days whose comment carries the `TrueHRV` marker, never overwrites local records and never imports Garmin's overnight HRV.
- **TrueHRV Cloud & Web Cockpit (optional, Free Beta, TRUE LABS):**
  - Watch pairing & sync: optional `cloudApiBase` (defaults to `https://api.truehrv.jonramos.dev`, device-code pairing at `https://truehrv.jonramos.dev/link`).
  - Cloud analysis engine (`ALGO_VERSION = 2`, FastAPI + PostgreSQL): Poincaré SD1/SD2 ellipse area, Lomb-Scargle PSD spectral balance (`VLF`/`LF`/`HF`), PNS/SNS autonomic indices, Baevsky Stress Index & triangular index, SampEn, 15 s rolling stability windows, interactive Filter Sensitivity Replay (`10–35%`), and Beta Founder / `ENFORCE_PRO_PLAN` + `GRANDFATHER_BETA_FOUNDERS` plan controls.
  - Bilingual EN/ES Obsidian web dashboard (`https://truehrv.jonramos.dev`): 180-day recovery heatmap, Autonomic Quadrant, tag effect forest plot & Spearman check-in correlations, interactive 60-day offline Sample Lab, and GDPR JSON export & account deletion.
- **Tooling, documentation and store assets:** `scripts/build.sh` (device `.prg`, simulator launch, multi-device `.iq` export), `scripts/set_version.py` (sets the version in every file that declares it), `tests/verify_project.py` (automated validation suite), the algorithm and validation write-ups in `docs/` and `research/`, the Store texts and images in `store/`, a bilingual `PRIVACY.md`, the GitHub Pages site `docs/index.html` and the user guide `docs/USER_GUIDE.md`.
