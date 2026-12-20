import Toybox.Lang;
import Toybox.Test;

// Unit tests for BLE disconnect beat-gap forwarding (SensorManager.mc) and
// ANT+ wall-clock freshness checks across 64 s 16-bit wraps and 32-bit timer
// rollovers (AntHrmReceiver.mc). Run with ./scripts/test-watch.sh.

(:test)
class SensorGapSpyDelegate extends MeasureView {
    public var beats as Array<Float> = [] as Array<Float>;
    public var gaps as Number = 0;
    public var lastStatus as Number = -1;

    public function initialize() {
        MeasureView.initialize();
    }

    public function onSensorStatusChanged(status as Number, source as String, label as String) as Void {
        lastStatus = status;
    }

    public function onSensorBeat(hrBpm as Number, rrMs as Float, source as String, label as String) as Void {
        beats.add(rrMs);
    }

    public function onSensorBeatGap() as Void {
        gaps += 1;
    }
}

(:test)
module SensorGapFixtures {
    function mkAntBroadcast(page as Number, mid as Number, beatTime as Number,
                            beatCount as Number, hrBpm as Number) as Array<Number> {
        return [
            page & 0xFF,
            0,
            mid & 0xFF,
            (mid >> 8) & 0xFF,
            beatTime & 0xFF,
            (beatTime >> 8) & 0xFF,
            beatCount & 0xFF,
            hrBpm & 0xFF
        ] as Array<Number>;
    }
}

(:test)
function bleDisconnectForwardsGapOnlyWhenBleLocked(logger as Test.Logger) as Boolean {
    var spy = new SensorGapSpyDelegate();
    var mgr = new SensorManager(spy);
    // Mode -1 starts SensorManager in running state without opening real radios.
    mgr.start(-1);

    // 1. Disconnect before any source is locked -> searching status, no beat gap.
    mgr.onBleDisconnected();
    Test.assertMessage(spy.gaps == 0, "no gap before lock");
    Test.assertMessage(spy.lastStatus == mgr.STATUS_SEARCHING, "searching before lock");

    mgr.onBleConnected("BLE HRM");
    mgr.onBleBeat(60, 299.0f);
    mgr.onBleBeat(60, 2001.0f);
    Test.assertMessage(spy.beats.size() == 0, "ignore invalid first beats");
    Test.assertMessage(mgr.getLockedSource().length() == 0, "wait for valid RR");

    // 2. Lock to BLE on first beat, then disconnect -> emits beat gap + searching.
    mgr.onBleBeat(60, 1000.0f);
    Test.assertMessage(spy.beats.size() == 1, "ble beat forwarded");
    Test.assertMessage(mgr.getLockedSource().equals(HrvModels.SRC_BLE), "locked to BLE");

    mgr.onBleDisconnected();
    Test.assertMessage(spy.gaps == 1, "gap emitted on locked BLE disconnect");
    Test.assertMessage(spy.lastStatus == mgr.STATUS_SEARCHING, "searching on BLE disconnect");

    mgr.onAntBeat(65, 920.0f);
    Test.assertMessage(spy.beats.size() == 1, "ignore ANT while BLE is locked");
    mgr.onBleConnected("BLE HRM");
    mgr.onBleBeat(62, 970.0f);
    Test.assertMessage(spy.beats.size() == 2 && spy.gaps == 1, "BLE resumes once");
    Test.assertMessage(mgr.getLockedSource().equals(HrvModels.SRC_BLE), "keep BLE lock");

    // 3. Disconnect after stop() -> ignored.
    mgr.stop();
    mgr.onBleDisconnected();
    Test.assertMessage(spy.gaps == 1, "no gap when stopped");

    // 4. Restart and lock to ANT+ -> BLE disconnect must not emit a gap.
    mgr.start(-1);
    mgr.onAntBeat(58, 1034.0f);
    Test.assertMessage(mgr.getLockedSource().equals(HrvModels.SRC_ANT), "locked to ANT+");
    mgr.onBleDisconnected();
    Test.assertMessage(spy.gaps == 1, "no gap on BLE disconnect while ANT+ locked");

    mgr.dispose();
    return true;
}

(:test)
function antBroadcastFreshAndStaleAcross64sWrap(logger as Test.Logger) as Boolean {
    var spy = new SensorGapSpyDelegate();
    var mgr = new SensorManager(spy);
    mgr.start(-1);
    var rx = new AntHrmReceiver(mgr);

    // Seed packet: anchors count, 16-bit beat time, and wall-clock rx timestamp.
    rx.processBroadcast(SensorGapFixtures.mkAntBroadcast(0, 0, 65000, 10, 60), 1000);
    Test.assertMessage(spy.beats.size() == 0 && spy.gaps == 0, "seed emits nothing");

    // Duplicate 4 Hz frame (beatDelta == 0) must not advance _lastBeatRxMs or emit.
    rx.processBroadcast(SensorGapFixtures.mkAntBroadcast(0, 0, 65000, 10, 60), 1250);
    Test.assertMessage(spy.beats.size() == 0 && spy.gaps == 0, "duplicate ignored");

    // Fresh beat across 16-bit beat-time rollover (65000 + 1024 -> 488 = 1000 ms).
    var t1 = (65000 + 1024) & 0xFFFF;
    rx.processBroadcast(SensorGapFixtures.mkAntBroadcast(0, 0, t1, 11, 60), 2000);
    Test.assertMessage(spy.beats.size() == 1 && spy.gaps == 0, "fresh beat emitted");
    var diff1 = spy.beats[0] - 1000.0f;
    Test.assertMessage(diff1 > -0.1f && diff1 < 0.1f, "1000 ms RR");

    // Fresh Page 4 recovery (beatDelta == 2, rxElapsed == 4999 < 5000 ms).
    var tMid = (t1 + 1024) & 0xFFFF;
    var t2 = (tMid + 1024) & 0xFFFF;
    rx.processBroadcast(SensorGapFixtures.mkAntBroadcast(4, tMid, t2, 13, 60), 6999);
    Test.assertMessage(spy.beats.size() == 3 && spy.gaps == 0, "fresh page 4 emits 2 beats");

    // Simulated 64 s wrap: 16-bit beatTime advances by +1024 ticks (looks like
    // 1000 ms) and beatDelta == 1, but wall-clock rxElapsed == 65000 ms >= 5000.
    var t3 = (t2 + 1024) & 0xFFFF;
    rx.processBroadcast(SensorGapFixtures.mkAntBroadcast(0, 0, t3, 14, 60), 71999);
    Test.assertMessage(spy.beats.size() == 3 && spy.gaps == 1, "64 s wrap rejected as gap");

    // Exact boundary rxElapsed == 5000 ms on Page 4 -> also rejected as gap.
    var tMid2 = (t3 + 1024) & 0xFFFF;
    var t4 = (tMid2 + 1024) & 0xFFFF;
    rx.processBroadcast(SensorGapFixtures.mkAntBroadcast(4, tMid2, t4, 16, 60), 76999);
    Test.assertMessage(spy.beats.size() == 3 && spy.gaps == 2, "stale page 4 rejected as gap");

    // Subsequent fresh beat re-anchors cleanly.
    var t5 = (t4 + 1024) & 0xFFFF;
    rx.processBroadcast(SensorGapFixtures.mkAntBroadcast(0, 0, t5, 17, 60), 77999);
    Test.assertMessage(spy.beats.size() == 4 && spy.gaps == 2, "fresh beat after stale emits");

    mgr.dispose();
    return true;
}

(:test)
function antBroadcastHandles32BitTimerRollover(logger as Test.Logger) as Boolean {
    var spy = new SensorGapSpyDelegate();
    var mgr = new SensorManager(spy);
    mgr.start(-1);
    var rx = new AntHrmReceiver(mgr);

    // Seed near positive 32-bit limit and emit one normal beat to lock ANT+.
    rx.processBroadcast(SensorGapFixtures.mkAntBroadcast(0, 0, 1000, 1, 60), 2147482000);
    rx.processBroadcast(SensorGapFixtures.mkAntBroadcast(0, 0, 2024, 2, 60), 2147483000);
    Test.assertMessage(spy.beats.size() == 1 && spy.gaps == 0, "pre-rollover beat");

    // Timer rolls over so nowMs - _lastBeatRxMs < 0 -> emit one gap and re-anchor.
    rx.processBroadcast(SensorGapFixtures.mkAntBroadcast(0, 0, 3048, 3, 60), 500);
    Test.assertMessage(spy.beats.size() == 1 && spy.gaps == 1, "rollover emits gap");

    // Next beat after rollover succeeds cleanly without dropping the session.
    rx.processBroadcast(SensorGapFixtures.mkAntBroadcast(0, 0, 4072, 4, 60), 1500);
    Test.assertMessage(spy.beats.size() == 2 && spy.gaps == 1, "post-rollover beat succeeds");

    mgr.dispose();
    return true;
}

(:test)
function bleNoRrRejectsWithoutOverwritingAndClearsPoisonedName(logger as Test.Logger) as Boolean {
    AppConfig.clearPreferredSensors();
    AppConfig.setPreferredAntId(12345);
    AppConfig.setPreferredBleName("Polar H10 Saved");

    var spy = new SensorGapSpyDelegate();
    var mgr = new SensorManager(spy);
    mgr.start(-1);

    // Connecting a BPM-only strap must not overwrite the saved BLE strap.
    mgr.onBleConnected("BPM Only Strap");
    Test.assertMessage(
        AppConfig.getPreferredBleName().equals("Polar H10 Saved"),
        "onBleConnected must not overwrite saved BLE strap before RR lock"
    );

    // Rejecting a different BPM-only strap keeps both saved BLE and ANT+ straps.
    mgr.onBleNoRrIntervals("BPM Only Strap");
    Test.assertMessage(
        AppConfig.getPreferredBleName().equals("Polar H10 Saved"),
        "non-matching no-RR strap must keep saved BLE strap"
    );
    Test.assertMessage(
        AppConfig.getPreferredAntId() == 12345,
        "no-RR strap must keep saved ANT+ ID"
    );

    // If storage was previously poisoned with the BPM-only strap, no-RR clears
    // only KEY_PREF_BLE_NAME and preserves KEY_PREF_ANT_ID.
    AppConfig.setPreferredBleName("BPM Only Strap");
    mgr.start(-1);
    mgr.onBleConnected("BPM Only Strap");
    mgr.onBleNoRrIntervals("BPM Only Strap");
    Test.assertMessage(
        AppConfig.getPreferredBleName().equals(""),
        "matching poisoned BLE name cleared on no-RR"
    );
    Test.assertMessage(
        AppConfig.getPreferredAntId() == 12345,
        "clearing poisoned BLE name preserves ANT+ ID"
    );

    mgr.dispose();
    AppConfig.clearPreferredSensors();
    return true;
}

(:test)
function bleLockSavesImmediateAndLateNamesOncePerRun(logger as Test.Logger) as Boolean {
    AppConfig.clearPreferredSensors();

    var spy = new SensorGapSpyDelegate();
    var mgr = new SensorManager(spy);

    // 1. Immediate name: not saved on connect or invalid RR; saved once on valid RR lock.
    mgr.start(-1);
    mgr.onBleConnected("Polar H10 1A2B");
    Test.assertMessage(AppConfig.getPreferredBleName().equals(""), "not saved on connect");
    mgr.onBleBeat(60, 299.0f);
    Test.assertMessage(AppConfig.getPreferredBleName().equals(""), "not saved on invalid RR");
    mgr.onBleBeat(60, 1000.0f);
    Test.assertMessage(
        AppConfig.getPreferredBleName().equals("Polar H10 1A2B"),
        "saved on first valid BLE RR beat"
    );

    // Once saved this run, further label changes in the same run do not re-persist.
    mgr.onBleConnected("Polar H10 Renamed");
    mgr.onBleBeat(61, 980.0f);
    Test.assertMessage(
        AppConfig.getPreferredBleName().equals("Polar H10 1A2B"),
        "BLE name saved at most once per run"
    );

    // 2. Late-resolved name: placeholder "BLE HRM" is never saved; once resolved,
    // the next beat persists it once and updates _sensorLabel.
    AppConfig.clearPreferredSensors();
    mgr.start(-1);
    mgr.onBleConnected("BLE HRM");
    mgr.onBleBeat(60, 990.0f);
    Test.assertMessage(mgr.getLockedSource().equals(HrvModels.SRC_BLE), "locked with placeholder");
    Test.assertMessage(AppConfig.getPreferredBleName().equals(""), "placeholder BLE HRM not saved");

    mgr.onBleConnected("Polar H10 Late");
    Test.assertMessage(AppConfig.getPreferredBleName().equals(""), "late connect alone does not save");
    mgr.onBleBeat(62, 299.0f);
    Test.assertMessage(AppConfig.getPreferredBleName().equals(""), "late invalid RR does not save");
    mgr.onBleBeat(62, 970.0f);
    Test.assertMessage(
        AppConfig.getPreferredBleName().equals("Polar H10 Late"),
        "late-resolved name saved on beat after lock"
    );
    Test.assertMessage(
        mgr.getSensorLabel().equals("Polar H10 Late"),
        "sensor label reflects late-resolved name"
    );

    mgr.onBleConnected("Polar H10 Ignored");
    mgr.onBleBeat(63, 960.0f);
    Test.assertMessage(
        AppConfig.getPreferredBleName().equals("Polar H10 Late"),
        "late-resolved name saved at most once per run"
    );

    mgr.dispose();
    AppConfig.clearPreferredSensors();
    return true;
}

(:test)
function antIdPersistsOnlyAfterAntRrLock(logger as Test.Logger) as Boolean {
    AppConfig.clearPreferredSensors();

    var spy = new SensorGapSpyDelegate();
    var mgr = new SensorManager(spy);

    // 1. ANT+ connects first in AUTO, but BLE delivers the first valid RR beat:
    // KEY_PREF_ANT_ID must never be written.
    mgr.start(-1);
    mgr.onAntConnected("ANT+ #4242", 4242);
    Test.assertMessage(AppConfig.getPreferredAntId() == 0, "ANT+ not saved on connect");
    mgr.onBleConnected("Polar H10 Auto");
    mgr.onBleBeat(60, 950.0f);
    Test.assertMessage(mgr.getLockedSource().equals(HrvModels.SRC_BLE), "BLE wins AUTO race");
    Test.assertMessage(AppConfig.getPreferredAntId() == 0, "ANT+ not saved when BLE locks");
    Test.assertMessage(AppConfig.getPreferredBleName().equals("Polar H10 Auto"), "BLE saved on lock");

    // 2. ANT+ connects, receives invalid RR, then valid RR -> saved only on valid RR lock.
    AppConfig.clearPreferredSensors();
    mgr.start(-1);
    mgr.onAntConnected("ANT+ #5555", 5555);
    Test.assertMessage(AppConfig.getPreferredAntId() == 0, "ANT+ still deferred on connect");
    mgr.onAntBeat(60, 2001.0f);
    Test.assertMessage(AppConfig.getPreferredAntId() == 0, "ANT+ not saved on invalid RR");
    mgr.onAntBeat(60, 1000.0f);
    Test.assertMessage(mgr.getLockedSource().equals(HrvModels.SRC_ANT), "locked to ANT+");
    Test.assertMessage(AppConfig.getPreferredAntId() == 5555, "ANT+ ID persisted on ANT+ RR lock");

    mgr.dispose();
    AppConfig.clearPreferredSensors();
    return true;
}

(:test)
function appConfigSkipsInvalidAndUnchangedStrapWrites(logger as Test.Logger) as Boolean {
    AppConfig.clearPreferredSensors();

    // Invalid values are ignored.
    AppConfig.setPreferredAntId(0);
    AppConfig.setPreferredAntId(-7);
    Test.assertMessage(AppConfig.getPreferredAntId() == 0, "non-positive ANT+ ID ignored");

    AppConfig.setPreferredBleName("");
    AppConfig.setPreferredBleName("BLE HRM");
    Test.assertMessage(AppConfig.getPreferredBleName().equals(""), "empty/placeholder BLE name ignored");

    // Valid values are stored, and subsequent invalid or unchanged writes do not overwrite.
    AppConfig.setPreferredAntId(7777);
    AppConfig.setPreferredAntId(0);
    AppConfig.setPreferredAntId(7777);
    Test.assertMessage(AppConfig.getPreferredAntId() == 7777, "valid ANT+ ID retained");

    AppConfig.setPreferredBleName("Wahoo TICKR");
    AppConfig.setPreferredBleName("");
    AppConfig.setPreferredBleName("BLE HRM");
    AppConfig.setPreferredBleName("Wahoo TICKR");
    Test.assertMessage(AppConfig.getPreferredBleName().equals("Wahoo TICKR"), "valid BLE name retained");

    // clearPreferredBleName deletes only KEY_PREF_BLE_NAME.
    AppConfig.clearPreferredBleName();
    Test.assertMessage(AppConfig.getPreferredBleName().equals(""), "BLE name cleared");
    Test.assertMessage(AppConfig.getPreferredAntId() == 7777, "ANT+ ID preserved");

    AppConfig.clearPreferredSensors();
    return true;
}

(:test)
function measureViewOnAppStopIsIdempotent(logger as Test.Logger) as Boolean {
    var view = new MeasureView();
    // Repeated onAppStop() calls must be safe no-ops.
    view.onAppStop();
    view.onAppStop();
    // Once completed by app stop, onShow() must not restart hardware.
    view.onShow();
    view.onAppStop();
    return true;
}
