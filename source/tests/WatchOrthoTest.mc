import Toybox.Lang;
import Toybox.Test;
import Toybox.Time;

// Exercise the real receiver and phase clock without saving a simulator activity.
(:test)
class OrthoFitSpy extends FitRecorder {
    var started as Boolean = false;
    var beats as Number = 0;
    var lapAt as Number = -1;

    function initialize() {
        FitRecorder.initialize();
    }

    function start(ortho as Boolean, compare as Boolean) as Boolean {
        started = ortho && !compare;
        return started;
    }

    function recordBeat(rr as Float) as Void {
        beats++;
    }

    function markLap() as Void {
        lapAt = beats;
    }
}

(:test)
class OrthoViewSpy extends MeasureView {
    var result as HrvModels.HrvMeasurementResult? = null;

    function initialize(mode as Number, fit as FitRecorder) {
        var oldMode = AppConfig.getSensorMode();
        var oldProtocol = AppConfig.getProtocolType();
        var oldWarmup = AppConfig.getWarmupSec();
        var oldPhase = AppConfig.getOrthoPhaseSec();
        AppConfig.setProp("sensorMode", mode);
        AppConfig.setProp("protocolType", HrvModels.PROTOCOL_ORTHO);
        AppConfig.setProp("warmupSec", 0);
        AppConfig.setProp("orthoPhaseSec", 90);
        MeasureView.initialize();
        AppConfig.setProp("sensorMode", oldMode);
        AppConfig.setProp("protocolType", oldProtocol);
        AppConfig.setProp("warmupSec", oldWarmup);
        AppConfig.setProp("orthoPhaseSec", oldPhase);
        _fitRecorder = fit;
    }

    function manager() as SensorManager {
        return _sensorMgr;
    }

    function orthoTestResult() as HrvModels.HrvMeasurementResult {
        return measurementResult();
    }

    protected function finishMeasurement() as Void {
        result = measurementResult();
        onAppStop();
    }
}

(:test)
function watchOrthoPhases(logger as Test.Logger) as Boolean {
    var fit = new OrthoFitSpy();
    var view = new OrthoViewSpy(HrvModels.SENSOR_WATCH, fit);
    var mgr = view.manager();
    view.onShow();
    Test.assertMessage(mgr.getWatchReceiver() == null, "wait for consent");
    Test.assertMessage(view.offerWatch(), "confirm Watch Sensor");
    var w = mgr.getWatchReceiver() as WatchSensorReceiver;
    w.processCallback([0, 299] as Array<Number>, 0);
    Test.assertMessage(!fit.started, "no recording before valid IBI");
    for (var i = 0; i < 90; i++) {
        w.processCallback([990 + 20 * (i % 2)] as Array<Number>, i * 1000);
        view.onTick();
    }
    Test.assertMessage(fit.started && fit.lapAt == 90, "supine lap");
    Test.assertMessage(!view.offerWatch(), "cannot switch mid-test");
    for (var j = 0; j < 15; j++) {
        w.processCallback([600] as Array<Number>, 90000 + j * 1000);
        view.onTick();
    }
    Test.assertMessage(fit.beats == 90, "transition excluded from RR stream");
    var short = view.orthoTestResult();
    Test.assertMessage(short.quality == HrvModels.QUALITY_POOR, "empty standing");
    for (var k = 0; k < 60; k++) {
        w.processCallback([740 + 20 * (k % 2)] as Array<Number>, 105000 + k * 750);
        if (k == 18) {
            Test.assertMessage(view.orthoTestResult().quality == HrvModels.QUALITY_POOR,
                "19 standing beats cannot borrow supine beats");
        }
    }
    // 200 bpm is in bounds, but the standing filter rejects this jump.
    w.processCallback([300] as Array<Number>, 150000);
    for (var t = 0; t < 90; t++) { view.onTick(); }
    var result = view.result as HrvModels.HrvMeasurementResult;
    Test.assertMessage(result.quality == HrvModels.QUALITY_GOOD && !result.hasOptical
        && result.validBeats == 150 && fit.beats == 150, "two clean phases");
    var rec = HrvModels.DailyRecord.fromResult(result, Time.now());
    var saved = HrvModels.DailyRecord.fromCompact(rec.toCompact());
    Test.assertMessage(saved.ortho && saved.src.equals("WATCH")
        && saved.rmssd == 20 && saved.sRmssd == 20 && saved.rhr == 60
        && saved.sHr == 80 && saved.dHr == 20 && saved.pHr == 100,
        "history retains WATCH, transition peak and separate metrics");
    return HrvModels.fitSensorSourceCode(result.sensorType) == 4
        && IntervalsNotes.sensorNote(saved.src, saved.sensorModel).equals(" | Sensor: WATCH");
}

(:test)
function watchOrthoFallbackTimesOut(logger as Test.Logger) as Boolean {
    var fit = new OrthoFitSpy();
    var view = new OrthoViewSpy(HrvModels.SENSOR_AUTO, fit);
    var mgr = view.manager();
    view.onSensorStatusChanged(mgr.STATUS_ERROR_NO_RR, "", "");
    Test.assertMessage(view.offerWatch() && mgr.getWatchReceiver() == null,
        "offer after direct sensor failure");
    Test.assertMessage(view.offerWatch(), "confirm fallback");
    for (var i = 0; i < WatchSensorReceiver.NO_IBI_TIMEOUT_S; i++) {
        view.onTick();
    }
    var ok = !fit.started && mgr.getStatus() == mgr.STATUS_ERROR_NO_RR
        && !mgr.isBleActive() && !mgr.isAntActive() && !view.offerWatch();
    view.onAppStop();
    return ok;
}

(:test)
function watchOrthoNeedsConsecutiveIntervals(logger as Test.Logger) as Boolean {
    var calc = new HrvCalculator(20);
    for (var i = 0; i < 30; i++) {
        calc.addBeat(1000.0f);
        calc.addGap();
    }
    var isolated = calc.computeResult(90, "WATCH", "WATCH");
    calc.reset();
    for (var j = 0; j < 30; j++) { calc.addBeat(1000.0f); }
    var steady = calc.computeResult(90, "WATCH", "WATCH");
    var combined = HrvCalculator.attachOrthostatic(isolated, steady, 0);
    return steady.quality == HrvModels.QUALITY_GOOD && steady.rmssd == 0
        && combined.quality == HrvModels.QUALITY_POOR;
}

(:test, :cloudtest)
function watchOrthoSync(logger as Test.Logger) as Boolean {
    var result = new HrvModels.HrvMeasurementResult();
    result.sensorType = HrvModels.SRC_WATCH;
    result.rmssd = 40.0f;
    result.rhr = 60.0f;
    result.isOrthostatic = true;
    result.standRmssd = 25.0f;
    result.standHr = 80.0f;
    result.peakStandHr = 100;
    result.orthoDeltaHr = 20.0f;
    var rec = HrvModels.DailyRecord.fromResult(result, Time.now());
    var live = Cloud.buildPayload(rec, result, null);
    var backfill = Cloud.buildSummaryPayload(rec);
    for (var i = 0; i < 2; i++) {
        var payload = (i == 0) ? live : backfill;
        var summary = payload["summary"] as Dictionary;
        Test.assertMessage(payload["protocol"] == 1 && !payload.hasKey("optical")
            && (payload["config"] as Dictionary)["sensor"].equals("WATCH")
            && summary["stand_rmssd"] == 25 && summary["stand_hr"] == 80
            && summary["peak_hr"] == 100 && summary["delta_hr"] == 20,
            "orthostatic live and backfill payloads");
    }
    return true;
}
