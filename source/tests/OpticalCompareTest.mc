import Toybox.Application.Properties;
import Toybox.Application.Storage;
import Toybox.Lang;
import Toybox.Test;

// Unit tests for opt-in simultaneous wrist optical comparison
// (OpticalCompareRecorder.mc and Cloud optical payload serialization).

(:test, :regular)
module OpticalCompareFixtures {
    function feedCleanIndependentPair(rec as OpticalCompareRecorder) as Void {
        rec.setSetup(OpticalCompareRecorder.ONBOARD | OpticalCompareRecorder.LISTENER);
        rec.beginWindow(60000, 1000);
        // 60 beats across 60 s: strap alternates 1000/1048 ticks (976.5625/1023.4375 ms),
        // optical alternates 990/1010 ms (rMSSD = 20.0 ms, meanRr = 1000.0 ms, RHR = 60.0 bpm).
        for (var i = 0; i < 30; i++) {
            var strapA = (1000.0f * 1000.0f) / 1024.0f;
            var strapB = (1048.0f * 1000.0f) / 1024.0f;
            rec.observeStrapBeat(strapA);
            rec.observeStrapBeat(strapB);
            rec.recordOpticalCallback([990, 1010] as Array<Number>, 1500 + i * 2000);
        }
        rec.endWindow();
    }

    function nearFloat(a as Float, b as Float, tol as Float) as Boolean {
        var d = a - b;
        return d >= -tol && d <= tol;
    }

    function lowHrRr(beatIdx as Number) as Number {
        return ((beatIdx % 2) == 0) ? 1250 : 1320;
    }
}

(:test, :regular)
function opticalCleanIndependentStreamsComputeMetricsWithoutIssues(logger as Test.Logger) as Boolean {
    var rec = new OpticalCompareRecorder(20);
    OpticalCompareFixtures.feedCleanIndependentPair(rec);

    var result = new HrvModels.HrvMeasurementResult();
    result.rmssd = 46.875f;
    result.rhr = 60.0f;
    result.score = 7.2f;
    result.quality = HrvModels.QUALITY_GOOD;
    rec.populateResult(result);

    var optRmssd = result.opticalRmssd;
    var optRhr = result.opticalRhr;
    logger.debug("issues=" + result.opticalIssues + " rmssd=" + optRmssd + " rhr=" + optRhr);

    return result.hasOptical
        && result.opticalIssues == 0
        && result.opticalSetup == (OpticalCompareRecorder.ONBOARD | OpticalCompareRecorder.LISTENER)
        && result.opticalCallbacks == 30
        && result.opticalTotalBeats == 60
        && result.opticalValidBeats == 60
        && OpticalCompareFixtures.nearFloat(result.opticalArtPct, 0.0f, 0.01f)
        && optRmssd != null && OpticalCompareFixtures.nearFloat(optRmssd as Float, 20.0f, 0.05f)
        && optRhr != null && OpticalCompareFixtures.nearFloat(optRhr as Float, 60.0f, 0.05f)
        // Chest-strap primary metrics must never be altered by optical recording.
        && OpticalCompareFixtures.nearFloat(result.rmssd, 46.875f, 0.001f)
        && OpticalCompareFixtures.nearFloat(result.score, 7.2f, 0.001f);
}

(:test, :regular)
function opticalExactDuplicateSetsDuplicateFlagAndNullsSummary(logger as Test.Logger) as Boolean {
    var rec = new OpticalCompareRecorder(20);
    rec.setSetup(OpticalCompareRecorder.ONBOARD | OpticalCompareRecorder.LISTENER);
    rec.beginWindow(60000, 0);

    // Strap sends 1000/1048 ticks -> rounded ms = 977 / 1023, plus one rejected short beat (240 ticks -> 234 ms).
    // Optical sends the exact rounded ms values, including the rejected beat.
    for (var i = 0; i < 60; i++) {
        var ticks = (i == 12) ? 240 : ((i % 2 == 0) ? 1000 : 1048);
        var strapMs = (ticks.toFloat() * 1000.0f) / 1024.0f;
        var roundedMs = (ticks * 1000 + 512) / 1024;
        rec.observeStrapBeat(strapMs);
        rec.recordOpticalCallback([roundedMs] as Array<Number>, 500 + i * 1000);
    }
    rec.endWindow();

    logger.debug("dup issues=" + rec.opticalIssues + " rmssd=" + rec.opticalRmssd);
    return (rec.opticalIssues & OpticalCompareRecorder.DUPLICATE) != 0
        && rec.opticalIssues == OpticalCompareRecorder.DUPLICATE
        && rec.opticalRmssd == null
        && rec.opticalRhr == null
        && rec.opticalTotalBeats == 60
        && rec.opticalValidBeats == 59;
}

(:test, :regular)
function opticalUnverifiedSetupNullsSummaryMetrics(logger as Test.Logger) as Boolean {
    // 1. NATIVE_HRM set alongside ONBOARD | LISTENER -> setup = 7 != 3 -> UNVERIFIED.
    var rec1 = new OpticalCompareRecorder(20);
    rec1.setSetup(OpticalCompareRecorder.ONBOARD | OpticalCompareRecorder.LISTENER | OpticalCompareRecorder.NATIVE_HRM);
    rec1.beginWindow(60000, 0);
    for (var i = 0; i < 30; i++) {
        rec1.observeStrapBeat(976.5625f);
        rec1.observeStrapBeat(1023.4375f);
        rec1.recordOpticalCallback([990, 1010] as Array<Number>, 1500 + i * 2000);
    }
    rec1.endWindow();

    // 2. UNKNOWN pairing check -> setup = 11 != 3 -> UNVERIFIED.
    var rec2 = new OpticalCompareRecorder(20);
    rec2.setSetup(OpticalCompareRecorder.ONBOARD | OpticalCompareRecorder.LISTENER | OpticalCompareRecorder.UNKNOWN);
    rec2.beginWindow(60000, 0);
    for (var j = 0; j < 30; j++) {
        rec2.observeStrapBeat(976.5625f);
        rec2.observeStrapBeat(1023.4375f);
        rec2.recordOpticalCallback([990, 1010] as Array<Number>, 1500 + j * 2000);
    }
    rec2.endWindow();

    logger.debug("unverified1=" + rec1.opticalIssues + " unverified2=" + rec2.opticalIssues);
    return rec1.opticalSetup == 7
        && rec1.opticalIssues == OpticalCompareRecorder.UNVERIFIED
        && rec1.opticalRmssd == null
        && rec1.opticalRhr == null
        && rec2.opticalSetup == 11
        && rec2.opticalIssues == OpticalCompareRecorder.UNVERIFIED
        && rec2.opticalRmssd == null
        && rec2.opticalRhr == null;
}

(:test, :regular)
function opticalPartialMatchOrSameRmssdDifferentBeatsIsNotDuplicate(logger as Test.Logger) as Boolean {
    // 1. Same rMSSD (20 ms) and same mean RR (1000 ms) but opposite phase (990/1010 vs 1010/990).
    var rec1 = new OpticalCompareRecorder(20);
    rec1.setSetup(OpticalCompareRecorder.ONBOARD | OpticalCompareRecorder.LISTENER);
    rec1.beginWindow(60000, 0);
    for (var i = 0; i < 30; i++) {
        rec1.observeStrapBeat(1010.0f);
        rec1.observeStrapBeat(990.0f);
        rec1.recordOpticalCallback([990, 1010] as Array<Number>, 1500 + i * 2000);
    }
    rec1.endWindow();

    // 2. 59 matching beats + 1 beat off by 1 ms -> NOT a 1-for-1 duplicate.
    var rec2 = new OpticalCompareRecorder(20);
    rec2.setSetup(OpticalCompareRecorder.ONBOARD | OpticalCompareRecorder.LISTENER);
    rec2.beginWindow(60000, 0);
    for (var j = 0; j < 60; j++) {
        var ticks = (j % 2 == 0) ? 1000 : 1048;
        var strapMs = (ticks.toFloat() * 1000.0f) / 1024.0f;
        var roundedMs = (ticks * 1000 + 512) / 1024;
        var optMs = (j == 59) ? (roundedMs + 1) : roundedMs;
        rec2.observeStrapBeat(strapMs);
        rec2.recordOpticalCallback([optMs] as Array<Number>, 500 + j * 1000);
    }
    rec2.endWindow();

    // 3. Equal prefix but different beat counts (60 strap vs 59 optical) -> NOT duplicate.
    var rec3 = new OpticalCompareRecorder(20);
    rec3.setSetup(OpticalCompareRecorder.ONBOARD | OpticalCompareRecorder.LISTENER);
    rec3.beginWindow(60000, 0);
    for (var k = 0; k < 60; k++) {
        var ticks3 = (k % 2 == 0) ? 1000 : 1048;
        var strapMs3 = (ticks3.toFloat() * 1000.0f) / 1024.0f;
        var roundedMs3 = (ticks3 * 1000 + 512) / 1024;
        rec3.observeStrapBeat(strapMs3);
        if (k < 59) {
            rec3.recordOpticalCallback([roundedMs3] as Array<Number>, 500 + k * 1000);
        }
    }
    rec3.endWindow();

    return rec1.opticalIssues == 0 && rec1.opticalRmssd != null
        && (rec2.opticalIssues & OpticalCompareRecorder.DUPLICATE) == 0 && rec2.opticalRmssd != null
        && (rec3.opticalIssues & OpticalCompareRecorder.DUPLICATE) == 0 && rec3.opticalRmssd != null;
}

(:test, :regular)
function opticalGapAndIncompleteCoverageFlagIssuesAndNullSummary(logger as Test.Logger) as Boolean {
    // 1. Callback gap > 3500 ms mid-window -> GAP = 1.
    var recGap = new OpticalCompareRecorder(20);
    recGap.setSetup(OpticalCompareRecorder.ONBOARD | OpticalCompareRecorder.LISTENER);
    recGap.beginWindow(60000, 0);
    for (var i = 0; i < 30; i++) {
        recGap.observeStrapBeat(976.5625f);
        recGap.observeStrapBeat(1023.4375f);
        var at = 1500 + i * 2000;
        if (i == 15) {
            // Skip callback 15 so gap between 14 (29500) and 16 (33500) is 4000 ms > 3500 ms.
            continue;
        }
        var batch = (i == 16)
            ? [990, 1010, 990, 1010] as Array<Number>
            : [990, 1010] as Array<Number>;
        recGap.recordOpticalCallback(batch, at);
    }
    recGap.endWindow();

    // 2. Late first beat (> 3000 ms from start) -> INCOMPLETE = 2 (and GAP from 0..4000).
    var recLate = new OpticalCompareRecorder(20);
    recLate.setSetup(OpticalCompareRecorder.ONBOARD | OpticalCompareRecorder.LISTENER);
    recLate.beginWindow(60000, 0);
    for (var j = 0; j < 28; j++) {
        recLate.observeStrapBeat(976.5625f);
        recLate.observeStrapBeat(1023.4375f);
        recLate.recordOpticalCallback([990, 1010] as Array<Number>, 4000 + j * 2000);
    }
    recLate.endWindow();

    // 3. Regular callbacks covering edges, but total raw duration too short (50 s < 54 s) -> INCOMPLETE = 2.
    var recShort = new OpticalCompareRecorder(20);
    recShort.setSetup(OpticalCompareRecorder.ONBOARD | OpticalCompareRecorder.LISTENER);
    recShort.beginWindow(60000, 0);
    for (var k = 0; k < 50; k++) {
        recShort.observeStrapBeat(976.5625f);
        recShort.recordOpticalCallback([1000] as Array<Number>, 1000 + k * 1160);
    }
    recShort.endWindow();

    // 4. Bad value (0 ms) -> BAD_VALUE = 8 and never triggers false duplicate.
    var recBad = new OpticalCompareRecorder(20);
    recBad.setSetup(OpticalCompareRecorder.ONBOARD | OpticalCompareRecorder.LISTENER);
    recBad.beginWindow(60000, 0);
    for (var m = 0; m < 60; m++) {
        var val = (m == 10) ? 0 : 1000;
        recBad.observeStrapBeat(val.toFloat());
        recBad.recordOpticalCallback([val] as Array<Number>, 500 + m * 1000);
    }
    recBad.endWindow();

    // 5. Poor signal (< 20 valid beats) -> POOR = 4.
    var recPoor = new OpticalCompareRecorder(20);
    recPoor.setSetup(OpticalCompareRecorder.ONBOARD | OpticalCompareRecorder.LISTENER);
    recPoor.beginWindow(60000, 0);
    for (var n = 0; n < 15; n++) {
        recPoor.recordOpticalCallback([1000] as Array<Number>, 500 + n * 1000);
    }
    recPoor.endWindow();

    logger.debug("gap=" + recGap.opticalIssues + " late=" + recLate.opticalIssues
        + " short=" + recShort.opticalIssues + " bad=" + recBad.opticalIssues
        + " poor=" + recPoor.opticalIssues);

    return (recGap.opticalIssues & OpticalCompareRecorder.GAP) != 0 && recGap.opticalRmssd == null
        && (recLate.opticalIssues & OpticalCompareRecorder.INCOMPLETE) != 0 && recLate.opticalRmssd == null
        && (recShort.opticalIssues & OpticalCompareRecorder.INCOMPLETE) != 0 && recShort.opticalRmssd == null
        && (recBad.opticalIssues & OpticalCompareRecorder.BAD_VALUE) != 0
        && (recBad.opticalIssues & OpticalCompareRecorder.DUPLICATE) == 0 && recBad.opticalRmssd == null
        && (recPoor.opticalIssues & OpticalCompareRecorder.POOR) != 0 && recPoor.opticalRmssd == null;
}

(:test, :regular)
function opticalLowHr120sCapturePassesWithoutIssues(logger as Test.Logger) as Boolean {
    // 90 beats of 1250/1320 ms cover 115650 ms (~4.35 s short of 120 s).
    // Old ±3000 ms duration gate would mark INCOMPLETE. Three delayed 1 Hz
    // batches after 1320 ms peaks exceed the old 3000 ms beat-silence gate.
    var rec = new OpticalCompareRecorder(20);
    rec.setSetup(OpticalCompareRecorder.ONBOARD | OpticalCompareRecorder.LISTENER);
    rec.beginWindow(120000, 0);

    var at = 1000;
    var delayedPeaks = 0;
    for (var i = 0; i < 90; i++) {
        var rr = OpticalCompareFixtures.lowHrRr(i);
        rec.observeStrapBeat((rr + 18).toFloat());
        rec.recordOpticalCallback([rr] as Array<Number>, at);
        var step = 1250;
        if (rr == 1320 && delayedPeaks < 3 && i > 8 && i < 80) {
            // 3200 ms after a 1320 ms peak: old beat-silence gate was 3000 ms.
            step = 3200;
            delayedPeaks += 1;
        }
        at += step;
    }
    rec.endWindow();

    logger.debug("lowHr120 issues=" + rec.opticalIssues
        + " beats=" + rec.opticalTotalBeats
        + " delayed=" + delayedPeaks
        + " lastAt=" + (at - 1250)
        + " rmssd=" + rec.opticalRmssd);
    return rec.opticalIssues == 0
        && rec.opticalTotalBeats == 90
        && rec.opticalValidBeats == 90
        && delayedPeaks == 3
        && rec.opticalRmssd != null
        && rec.opticalRhr != null;
}

(:test, :regular)
function optical120sDropoutAndShortfallStillFlagIssues(logger as Test.Logger) as Boolean {
    // Genuine 6 s mid-window dropout on a 120 s capture still sets GAP.
    var recGap = new OpticalCompareRecorder(20);
    recGap.setSetup(OpticalCompareRecorder.ONBOARD | OpticalCompareRecorder.LISTENER);
    recGap.beginWindow(120000, 0);
    var t = 1000;
    while (t < 119000) {
        if (t >= 40000 && t < 46000) {
            t += 1000;
            continue;
        }
        recGap.observeStrapBeat(1118.0f);
        recGap.recordOpticalCallback([1100] as Array<Number>, t);
        t += 1100;
    }
    recGap.endWindow();

    // Edges covered, but raw RR sum is only 94500 ms on a 120 s window.
    var recShort = new OpticalCompareRecorder(20);
    recShort.setSetup(OpticalCompareRecorder.ONBOARD | OpticalCompareRecorder.LISTENER);
    recShort.beginWindow(120000, 0);
    for (var i = 0; i < 105; i++) {
        recShort.observeStrapBeat(918.0f);
        recShort.recordOpticalCallback([900] as Array<Number>, 1000 + i * 1120);
    }
    recShort.endWindow();

    logger.debug("drop120 gap=" + recGap.opticalIssues
        + " short=" + recShort.opticalIssues
        + " lastShortBeats=" + recShort.opticalTotalBeats);
    return (recGap.opticalIssues & OpticalCompareRecorder.GAP) != 0
        && recGap.opticalRmssd == null
        && recGap.opticalRhr == null
        && (recShort.opticalIssues & OpticalCompareRecorder.INCOMPLETE) != 0
        && recShort.opticalRmssd == null
        && recShort.opticalRhr == null;
}

(:test, :cloudtest)
function cloudPayloadIncludesOpticalBlockWhenPresentAndOmitsNulls(logger as Test.Logger) as Boolean {
    Properties.setValue("cloudApiBase", "https://api.example.test");
    Storage.setValue(Cloud.TOKEN_KEY, "token");
    Storage.deleteValue(Cloud.OUTBOX_KEY);

    var rec = new HrvModels.DailyRecord();
    rec.date = "2026-04-01";
    rec.ts = 1775023200;
    rec.rmssd = 46.875f;
    rec.lnRmssd = 3.847f;
    rec.rhr = 60.0f;
    rec.score = 6.5f;
    rec.src = "ANT+";

    // 1. Clean optical reading with RR capture -> rmssd, rhr & rr included, and survives Storage outbox round-trip.
    var optRec = new OpticalCompareRecorder(20);
    optRec.setCaptureRr(true);
    OpticalCompareFixtures.feedCleanIndependentPair(optRec);
    var resClean = new HrvModels.HrvMeasurementResult();
    resClean.quality = HrvModels.QUALITY_GOOD;
    optRec.populateResult(resClean);

    Cloud._phasesOut = [0] as Array<Number>;
    Cloud._rr = null;
    Cloud.go(Cloud.OP_ENQUEUE, rec, resClean);
    var box = Cloud.readOutbox();
    var pClean = box[0] as Dictionary;
    var optClean = pClean["optical"] as Dictionary;
    var cleanOk = pClean.hasKey("optical")
        && optClean.hasKey("rmssd") && optClean["rmssd"] instanceof Float
        && optClean.hasKey("rhr") && optClean["rhr"] instanceof Float
        && optClean.hasKey("rr") && optClean["rr"] instanceof String && (optClean["rr"] as String).length() == 160
        && optClean["art_pct"] instanceof Float
        && optClean["valid_beats"] == 60
        && optClean["total_beats"] == 60
        && optClean["setup"] == 3
        && optClean["issues"] == 0
        && optClean["callbacks"] == 30;

    // 2. Flagged optical reading (issues != 0) -> rmssd & rhr omitted (null), metadata kept.
    var resFlagged = new HrvModels.HrvMeasurementResult();
    resFlagged.quality = HrvModels.QUALITY_GOOD;
    resFlagged.hasOptical = true;
    resFlagged.opticalRmssd = null;
    resFlagged.opticalRhr = null;
    resFlagged.opticalArtPct = 4.0f;
    resFlagged.opticalValidBeats = 58;
    resFlagged.opticalTotalBeats = 60;
    resFlagged.opticalSetup = 7;
    resFlagged.opticalIssues = OpticalCompareRecorder.UNVERIFIED | OpticalCompareRecorder.DUPLICATE;
    resFlagged.opticalCallbacks = 30;

    var pFlagged = Cloud.buildPayload(rec, resFlagged, null);
    var optFlagged = pFlagged["optical"] as Dictionary;
    var flaggedOk = pFlagged.hasKey("optical")
        && !optFlagged.hasKey("rmssd")
        && !optFlagged.hasKey("rhr")
        && optFlagged["setup"] == 7
        && optFlagged["issues"] == 48
        && optFlagged["valid_beats"] == 58
        && optFlagged["total_beats"] == 60
        && optFlagged["callbacks"] == 30;

    // 3. Disabled optical -> no "optical" key in payload.
    var resOff = new HrvModels.HrvMeasurementResult();
    resOff.quality = HrvModels.QUALITY_GOOD;
    var pOff = Cloud.buildPayload(rec, resOff, null);
    var offOk = !pOff.hasKey("optical");

    Storage.deleteValue(Cloud.OUTBOX_KEY);
    return cleanOk && flaggedOk && offOk;
}

(:test, :regular)
function opticalPreRecordTrackingAndWarmupRearmBehavior(logger as Test.Logger) as Boolean {
    var rec = new OpticalCompareRecorder(20);
    var startZero = !rec.hasOpticalBeat();

    // Empty/null/invalid batches are not valid beats.
    rec.recordPreRecordCallback(null);
    rec.recordPreRecordCallback([] as Array<Number>);
    rec.recordPreRecordCallback([0] as Array<Number>);
    var invalidIgnored = !rec.hasOpticalBeat();

    // 30 s warmup triggers once at 10 s, not at 9 s, 15 s, or 30 s.
    var noEarly30 = !rec.checkWarmupRearm(9, 30);
    var fireAt10 = rec.checkWarmupRearm(10, 30);
    var noRepeat15 = !rec.checkWarmupRearm(15, 30);
    var noAtEnd30 = !rec.checkWarmupRearm(30, 30);
    // Start re-arm still fires once without a real beat, then never repeats.
    var fireStart = rec.tryStartRearm();
    var noRepeatStart = !rec.tryStartRearm();

    // 15 s warmup triggers once at 5 s, not at 4 s or 15 s.
    var recMid = new OpticalCompareRecorder(20);
    var noEarly15 = !recMid.checkWarmupRearm(4, 15);
    var fireAt5For15 = recMid.checkWarmupRearm(5, 15);
    var noAtEnd15 = !recMid.checkWarmupRearm(15, 15);

    // 10 s warmup triggers once at 5 s, not at 4 s or 10 s.
    var recShort = new OpticalCompareRecorder(20);
    var noEarly10 = !recShort.checkWarmupRearm(4, 10);
    var fireAt5 = recShort.checkWarmupRearm(5, 10);
    var noAtEnd10 = !recShort.checkWarmupRearm(10, 10);

    // A valid pre-record beat suppresses warmup and start re-arm even when
    // later batches are empty.
    var recActive = new OpticalCompareRecorder(20);
    recActive.recordPreRecordCallback([0, 1000] as Array<Number>);
    var sawBeat = recActive.hasOpticalBeat();
    recActive.recordPreRecordCallback([] as Array<Number>);
    recActive.recordPreRecordCallback(null);
    var skipWhenFlowing = !recActive.checkWarmupRearm(10, 30);
    var skipStartWhenFlowing = !recActive.tryStartRearm();

    // 0 s warmup skips warmup re-arm but start re-arm fires once.
    var recZero = new OpticalCompareRecorder(20);
    var skipZeroWarmup = !recZero.checkWarmupRearm(0, 0);
    var zeroStartFire = recZero.tryStartRearm();
    var zeroStartNoRepeat = !recZero.tryStartRearm();

    // tryStartRearm() is a no-op while recording is active.
    var recRecording = new OpticalCompareRecorder(20);
    recRecording.beginWindow(60000, 0);
    var noStartWhileRecording = !recRecording.tryStartRearm();
    recRecording.endWindow();

    // resetWindow() clears pre-record beats and both tripped re-arm flags.
    recActive.resetWindow();
    var resetClears = !recActive.hasOpticalBeat();
    rec.resetWindow();
    var refiresWarmupAfterReset = rec.checkWarmupRearm(10, 30);
    var refiresStartAfterReset = rec.tryStartRearm();

    logger.debug("preRecord start=" + startZero + " fire10=" + fireAt10 + " fire5=" + fireAt5
        + " fire5For15=" + fireAt5For15 + " sawBeat=" + sawBeat + " resetClears=" + resetClears);
    return startZero && invalidIgnored
        && noEarly30 && fireAt10 && noRepeat15 && noAtEnd30
        && fireStart && noRepeatStart
        && noEarly15 && fireAt5For15 && noAtEnd15
        && noEarly10 && fireAt5 && noAtEnd10
        && sawBeat && skipWhenFlowing && skipStartWhenFlowing
        && skipZeroWarmup && zeroStartFire && zeroStartNoRepeat
        && noStartWhileRecording
        && resetClears && refiresWarmupAfterReset && refiresStartAfterReset;
}

(:test, :regular)
function opticalStartRearmAndStopSensorLifecycle(logger as Test.Logger) as Boolean {
    var rec = new OpticalCompareRecorder(20);
    rec.start();
    rec.beginWindow(60000, 0);
    var setupBefore = rec.opticalSetup;
    rec.endWindow();
    var setupStart = rec.opticalSetup;

    rec.resetWindow();
    rec.rearmListener();
    rec.beginWindow(60000, 0);
    rec.endWindow();
    var setupRearm = rec.opticalSetup;

    rec.stop();
    rec.stop();

    logger.debug("sensorLifecycle start=" + setupStart + " rearm=" + setupRearm + " before=" + setupBefore);
    var listenerPreserved = ((setupStart & OpticalCompareRecorder.ONBOARD) != 0)
        && ((setupStart & OpticalCompareRecorder.LISTENER) != 0)
        && ((setupRearm & OpticalCompareRecorder.ONBOARD) != 0)
        && ((setupRearm & OpticalCompareRecorder.LISTENER) != 0);
    return listenerPreserved && !rec.hasOpticalBeat();
}

(:test, :regular)
class DiagnosticMeasureProbe extends MeasureView {
    var finished as Boolean = false;

    function initialize() {
        MeasureView.initialize();
        enableDiagnostic();
    }

    protected function finishMeasurement() as Void {
        finished = true;
        onAppStop();
    }

    function checkStrapGate() as Void {
        onShow();
        onSensorBeat(60, 0.0f, HrvModels.SRC_BLE, "Strap");
        for (var i = 0; i < 70; i++) { onTick(); }
        Test.assertMessage(!finished, "A BPM-only strap must not start a diagnostic recording");

        onSensorStatusChanged(_sensorMgr.STATUS_ERROR_NO_RR, "", "BPM only");
        onSensorStatusChanged(_sensorMgr.STATUS_CONNECTED, HrvModels.SRC_BLE, "Strap");
        onSensorBeat(60, 1000.0f, HrvModels.SRC_BLE, "Strap");
        for (var t = 0; t < 69; t++) { onTick(); }
        var waitedForWindow = !finished;
        onTick();
        onAppStop();

        Test.assertMessage(waitedForWindow && finished, "A valid strap beat unlocks the full recording");
    }
}

(:test, :regular)
function diagnosticWaitsForUsableStrapRr(logger as Test.Logger) as Boolean {
    new DiagnosticMeasureProbe().checkStrapGate();
    return true;
}
