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
