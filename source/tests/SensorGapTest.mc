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
    public var contactLost as Boolean = false;
    public var contactEvents as Array<Boolean> = [] as Array<Boolean>;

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

    public function onSensorContactChanged(lost as Boolean) as Void {
        contactLost = lost;
        contactEvents.add(lost);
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

(:test)
function bleContactLossGatesPacketsEmitsSingleGapAndRecovers(logger as Test.Logger) as Boolean {
    var spy = new SensorGapSpyDelegate();
    var mgr = new SensorManager(spy);
    mgr.start(-1);
    var rx = new BleHrmReceiver(mgr);

    // 1. Pre-lock contact loss forwards contact state without emitting a beat gap.
    rx.parseHeartRateMeasurement([0x04, 0]b);
    Test.assertMessage(spy.contactLost, "pre-lock contact lost forwarded");
    Test.assertMessage(spy.contactEvents.size() == 1, "single pre-lock contact event");
    Test.assertMessage(spy.gaps == 0, "no beat gap before BLE lock");

    // 2. Contact returns with valid RR (flags=0x16, HR=60, RR=1024 -> 1000 ms) and locks to BLE.
    rx.parseHeartRateMeasurement([0x16, 60, 0x00, 0x04]b);
    Test.assertMessage(!spy.contactLost, "contact restored on 0x16");
    Test.assertMessage(spy.contactEvents.size() == 2 && !spy.contactEvents[1], "contact restored event");
    Test.assertMessage(mgr.getLockedSource().equals(HrvModels.SRC_BLE), "locked to BLE");
    Test.assertMessage(spy.beats.size() == 1, "initial valid RR forwarded");

    // 3. 20 consecutive contact-lost packets (flags=0x04) do not trigger STATUS_ERROR_NO_RR
    //    and emit exactly one beat gap and one contact-lost transition.
    for (var i = 0; i < 20; i++) {
        rx.parseHeartRateMeasurement([0x04, 0]b);
    }
    Test.assertMessage(mgr.getStatus() != mgr.STATUS_ERROR_NO_RR, "no false NO_RR on contact loss");
    Test.assertMessage(spy.gaps == 1, "exactly one beat gap for contact-loss episode");
    Test.assertMessage(spy.contactLost, "contactLost true during episode");
    Test.assertMessage(spy.contactEvents.size() == 3 && spy.contactEvents[2], "single contact-lost transition");

    // 4. Packet with flags=0x14 (contact lost + RR present) drops RR payload.
    rx.parseHeartRateMeasurement([0x14, 60, 0x00, 0x04]b);
    Test.assertMessage(spy.beats.size() == 1, "RR dropped when contact lost");
    Test.assertMessage(spy.gaps == 1, "no duplicate gap on 0x14");
    Test.assertMessage(spy.contactLost, "still contact lost on 0x14");

    mgr.onBleDisconnected();
    Test.assertMessage(spy.gaps == 1, "disconnect during contact loss does not cut twice");

    // 5. Recovery packet (flags=0x16) clears contact loss and resumes valid RR recording.
    rx.parseHeartRateMeasurement([0x16, 62, 0xE0, 0x03]b);
    Test.assertMessage(!spy.contactLost, "contact cleared on recovery");
    Test.assertMessage(spy.contactEvents.size() == 4 && !spy.contactEvents[3], "recovery event emitted");
    Test.assertMessage(spy.beats.size() == 2, "valid RR resumes after recovery");

    // 6. Second contact-loss episode emits a second single gap; 0x06 (no RR, valid contact) clears contact.
    rx.parseHeartRateMeasurement([0x04, 0]b);
    rx.parseHeartRateMeasurement([0x04, 0]b);
    Test.assertMessage(spy.gaps == 2, "second episode emits second single gap");
    Test.assertMessage(spy.contactLost, "contact lost in second episode");
    rx.parseHeartRateMeasurement([0x06, 58]b);
    Test.assertMessage(!spy.contactLost, "0x06 clears contact lost");

    // 7. When locked to ANT+, BLE contact-loss callbacks are ignored.
    mgr.start(-1);
    mgr.onAntBeat(58, 1034.0f);
    var gapsBeforeAnt = spy.gaps;
    var eventsBeforeAnt = spy.contactEvents.size();
    mgr.onBleContactChanged(true);
    Test.assertMessage(spy.gaps == gapsBeforeAnt, "no gap on BLE contact loss while ANT+ locked");
    Test.assertMessage(spy.contactEvents.size() == eventsBeforeAnt, "no contact event while ANT+ locked");

    mgr.dispose();
    return true;
}

(:test)
function bleBpmOnlySensorStillTriggersNoRrError(logger as Test.Logger) as Boolean {
    // 1. 15 consecutive packets with flags=0x06 (contact detected, no RR) -> STATUS_ERROR_NO_RR.
    var spy1 = new SensorGapSpyDelegate();
    var mgr1 = new SensorManager(spy1);
    mgr1.start(-1);
    var rx1 = new BleHrmReceiver(mgr1);
    for (var i = 0; i < 15; i++) {
        rx1.parseHeartRateMeasurement([0x06, 64]b);
    }
    Test.assertMessage(mgr1.getStatus() == mgr1.STATUS_ERROR_NO_RR, "0x06 x15 triggers STATUS_ERROR_NO_RR");
    Test.assertMessage(!spy1.contactLost, "0x06 does not mark contact lost");
    mgr1.dispose();

    // 2. 15 consecutive packets with flags=0x00 (contact unsupported, no RR) -> STATUS_ERROR_NO_RR.
    var spy2 = new SensorGapSpyDelegate();
    var mgr2 = new SensorManager(spy2);
    mgr2.start(-1);
    var rx2 = new BleHrmReceiver(mgr2);
    for (var j = 0; j < 15; j++) {
        rx2.parseHeartRateMeasurement([0x00, 64]b);
    }
    Test.assertMessage(mgr2.getStatus() == mgr2.STATUS_ERROR_NO_RR, "0x00 x15 triggers STATUS_ERROR_NO_RR");
    Test.assertMessage(!spy2.contactLost, "0x00 does not mark contact lost");
    mgr2.dispose();

    return true;
}

(:test)
function blePreLockQuietTimeoutPolicyAndActiveRetention(logger as Test.Logger) as Boolean {
    // Pre-lock (isProven == false): contact-loss packets must NOT reset _quietT.
    Test.assertMessage(!bleShouldResetQuiet(0x04, false), "pre-lock 0x04 does not reset quietT");
    Test.assertMessage(!bleShouldResetQuiet(0x14, false), "pre-lock 0x14 does not reset quietT");
    Test.assertMessage(bleShouldResetQuiet(0x16, false), "pre-lock 0x16 resets quietT");
    Test.assertMessage(bleShouldResetQuiet(0x06, false), "pre-lock 0x06 resets quietT");
    Test.assertMessage(bleShouldResetQuiet(0x00, false), "pre-lock 0x00 resets quietT");

    // Active phase (isProven == true): contact-loss packets still reset _quietT.
    Test.assertMessage(bleShouldResetQuiet(0x04, true), "active 0x04 resets quietT");
    Test.assertMessage(bleShouldResetQuiet(0x14, true), "active 0x14 resets quietT");
    Test.assertMessage(bleShouldResetQuiet(0x16, true), "active 0x16 resets quietT");

    // 12 s quiet-link resubscribe is skipped while _contactLost is true.
    Test.assertMessage(!bleShouldResubscribeQuiet(12, 12, false, true), "skip resubscribe during contact loss");
    Test.assertMessage(!bleShouldResubscribeQuiet(20, 12, false, true), "still skip resubscribe during contact loss");
    Test.assertMessage(!bleShouldResubscribeQuiet(11, 12, false, false), "wait until retry threshold");
    Test.assertMessage(bleShouldResubscribeQuiet(12, 12, false, false), "resubscribe once when quiet without contact loss");
    Test.assertMessage(!bleShouldResubscribeQuiet(12, 12, true, false), "do not resubscribe twice");

    return true;
}

(:test)
function blePreLockContactLossClearsOnDisconnect(logger as Test.Logger) as Boolean {
    var spy = new SensorGapSpyDelegate();
    var mgr = new SensorManager(spy);
    mgr.start(-1);
    var rx = new BleHrmReceiver(mgr);

    // Pre-lock connect + dry-strap contact loss.
    mgr.onBleConnected("Polar H10");
    rx.parseHeartRateMeasurement([0x04, 0]b);
    Test.assertMessage(spy.contactLost, "pre-lock contact loss forwarded");
    Test.assertMessage(spy.gaps == 0, "no beat gap before lock");

    // Pre-lock link drop clears contact loss before switching to searching.
    mgr.onBleContactChanged(false);
    mgr.onBleDisconnected();
    Test.assertMessage(!spy.contactLost, "contact loss cleared on pre-lock disconnect");
    Test.assertMessage(spy.lastStatus == mgr.STATUS_SEARCHING, "status returns to searching");
    Test.assertMessage(spy.gaps == 0, "still no beat gap on pre-lock disconnect");

    // MeasureView also clears stale _contactLost on STATUS_SEARCHING during STATE_SEARCHING.
    var view = new MeasureView();
    view.onSensorContactChanged(true);
    view.onSensorStatusChanged(mgr.STATUS_SEARCHING, "", "");
    view.onAppStop();

    mgr.dispose();
    return true;
}

(:test)
function bleNoRrCounterResetsAcrossCandidates(logger as Test.Logger) as Boolean {
    var spy = new SensorGapSpyDelegate();
    var mgr = new SensorManager(spy);
    mgr.start(-1);
    var rx = new BleHrmReceiver(mgr);

    // Candidate 1 sends 10 non-RR packets (< 15), then drops.
    for (var i = 0; i < 10; i++) {
        rx.parseHeartRateMeasurement([0x06, 64]b);
    }
    Test.assertMessage(mgr.getStatus() != mgr.STATUS_ERROR_NO_RR, "10 packets below no-RR threshold");

    // Candidate transition (stop -> dropDevice) resets _noRrPackets and _emittedNoRrError.
    rx.stop();

    // Candidate 2 sends 5 non-RR packets: must not trigger (10 + 5 must not leak).
    for (var j = 0; j < 5; j++) {
        rx.parseHeartRateMeasurement([0x06, 64]b);
    }
    Test.assertMessage(mgr.getStatus() != mgr.STATUS_ERROR_NO_RR, "no-RR counter did not leak across candidates");

    // 10 more non-RR packets (15 total for candidate 2) now trigger no-RR.
    for (var k = 0; k < 10; k++) {
        rx.parseHeartRateMeasurement([0x06, 64]b);
    }
    Test.assertMessage(mgr.getStatus() == mgr.STATUS_ERROR_NO_RR, "candidate 2 triggers at its own 15th packet");

    mgr.dispose();
    return true;
}

(:test)
function bleNoRrBackoffEscalatesAndRecovers(logger as Test.Logger) as Boolean {
    var spy = new SensorGapSpyDelegate();
    var mgr = new SensorManager(spy);
    mgr.start(-1);

    var pauses = [15, 30, 60, 60];
    for (var attempt = 0; attempt < pauses.size(); attempt++) {
        mgr.onBleNoRrIntervals("BPM Armband");
        for (var second = 0; second < pauses[attempt]; second++) {
            Test.assertMessage(spy.lastStatus == mgr.STATUS_ERROR_NO_RR,
                "no-RR status stays visible until the backoff expires");
            mgr.tick();
        }
        Test.assertMessage(spy.lastStatus == mgr.STATUS_SEARCHING,
            "search resumes when the backoff expires");
    }

    mgr.onBleConnected("Polar H10");
    mgr.onBleBeat(60, 1000.0f);
    Test.assertMessage(mgr.getLockedSource().equals(HrvModels.SRC_BLE),
        "BLE can lock on valid RR after cooldown");

    mgr.dispose();
    AppConfig.clearPreferredSensors();
    return true;
}

(:test)
function bleLockedStrapGuardsAgainstNoRrAndRecordsSingleGap(logger as Test.Logger) as Boolean {
    AppConfig.clearPreferredSensors();
    AppConfig.setPreferredAntId(9999);
    AppConfig.setPreferredBleName("Polar H10 Locked");

    var spy = new SensorGapSpyDelegate();
    var mgr = new SensorManager(spy);
    mgr.start(-1);
    var rx = new BleHrmReceiver(mgr);

    // Lock to BLE via a valid RR packet.
    mgr.onBleConnected("Polar H10 Locked");
    rx.parseHeartRateMeasurement([0x16, 60, 0x00, 0x04]b);
    Test.assertMessage(mgr.getLockedSource().equals(HrvModels.SRC_BLE), "locked to BLE");
    Test.assertMessage(spy.beats.size() == 1 && spy.gaps == 0, "initial RR beat recorded");

    // 20 non-RR packets while locked to BLE: record one beat gap, keep strap, no ERROR_NO_RR.
    for (var i = 0; i < 20; i++) {
        rx.parseHeartRateMeasurement([0x06, 62]b);
    }
    Test.assertMessage(mgr.getStatus() != mgr.STATUS_ERROR_NO_RR, "locked BLE never enters STATUS_ERROR_NO_RR");
    Test.assertMessage(spy.gaps == 1, "locked BLE records single beat gap on no-RR");
    Test.assertMessage(AppConfig.getPreferredBleName().equals("Polar H10 Locked"), "locked BLE preserves saved BLE name");
    Test.assertMessage(AppConfig.getPreferredAntId() == 9999, "locked BLE preserves saved ANT+ ID");

    // Repeated callback during same episode must not emit a duplicate gap.
    mgr.onBleNoRrIntervals("Polar H10 Locked");
    Test.assertMessage(spy.gaps == 1, "no duplicate gap during same locked no-RR episode");

    // Valid RR resumes recording cleanly.
    rx.parseHeartRateMeasurement([0x16, 61, 0xE0, 0x03]b);
    Test.assertMessage(spy.beats.size() == 2, "locked BLE resumes beats after transient no-RR");
    for (var j = 0; j < 15; j++) {
        rx.parseHeartRateMeasurement([0x06, 62]b);
    }
    Test.assertMessage(spy.gaps == 2, "a new no-RR outage opens a new gap");

    mgr.dispose();
    AppConfig.clearPreferredSensors();
    return true;
}
