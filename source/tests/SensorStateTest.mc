import Toybox.Ant;
import Toybox.Lang;
import Toybox.Test;

// On-VM unit tests for pure sensor connection state-transition helpers in
// BleHrmReceiver, AntHrmReceiver, SensorManager, and MeasureView.
// Run with ./scripts/test-watch.sh (fenix7pro and fr245).

(:test)
function bleProfileTickBackoffRules(logger as Test.Logger) as Boolean {
    // Registered profile scans immediately regardless of phaseT.
    Test.assertMessage(
        BleHrmReceiver.profileTickAction(2, 0, false, 0) == BleHrmReceiver.BLE_ACT_SCAN,
        "profile=2 scans"
    );
    // Unregistered (profile=0) waits 2 s before retrying.
    Test.assertMessage(
        BleHrmReceiver.profileTickAction(0, 1, false, 1) == BleHrmReceiver.BLE_ACT_NONE,
        "profile=0 wait 1s"
    );
    Test.assertMessage(
        BleHrmReceiver.profileTickAction(0, 1, false, 2) == BleHrmReceiver.BLE_ACT_REGISTER,
        "profile=0 retry at 2s"
    );
    // Pending (profile=1) waits PROFILE_WAIT_S = 6 s.
    Test.assertMessage(
        BleHrmReceiver.profileTickAction(1, 1, false, 5) == BleHrmReceiver.BLE_ACT_NONE,
        "profile=1 wait 5s"
    );
    Test.assertMessage(
        BleHrmReceiver.profileTickAction(1, 1, false, 6) == BleHrmReceiver.BLE_ACT_REGISTER,
        "profile=1 retry at 6s"
    );
    // After PROFILE_TRIES = 3: threw -> scan; refused -> backoff PROFILE_RETRY_S = 15 s.
    Test.assertMessage(
        BleHrmReceiver.profileTickAction(0, 3, true, 0) == BleHrmReceiver.BLE_ACT_SCAN,
        "profile tries=3 threw scans"
    );
    Test.assertMessage(
        BleHrmReceiver.profileTickAction(0, 3, false, 14) == BleHrmReceiver.BLE_ACT_NONE,
        "profile tries=3 refused waits 14s"
    );
    Test.assertMessage(
        BleHrmReceiver.profileTickAction(0, 3, false, 15) == BleHrmReceiver.BLE_ACT_REGISTER,
        "profile tries=3 refused retries at 15s"
    );
    return true;
}

(:test)
function blePhaseWatchdogTimeouts(logger as Test.Logger) as Boolean {
    // BLE_SCAN: requests scan on even ticks only when not scanning and pauseT == 0.
    Test.assertMessage(
        BleHrmReceiver.phaseTickAction(BLE_SCAN, 1, 0, false, BleHrmReceiver.GATT_NONE, 0, false, false, 0, 0) == BleHrmReceiver.BLE_ACT_NONE,
        "scan odd tick"
    );
    Test.assertMessage(
        BleHrmReceiver.phaseTickAction(BLE_SCAN, 2, 0, false, BleHrmReceiver.GATT_NONE, 0, false, false, 0, 0) == BleHrmReceiver.BLE_ACT_SCAN,
        "scan even tick"
    );
    Test.assertMessage(
        BleHrmReceiver.phaseTickAction(BLE_SCAN, 2, 1, false, BleHrmReceiver.GATT_NONE, 0, false, false, 0, 0) == BleHrmReceiver.BLE_ACT_NONE,
        "scan paused"
    );
    Test.assertMessage(
        BleHrmReceiver.phaseTickAction(BLE_SCAN, 2, 0, true, BleHrmReceiver.GATT_NONE, 0, false, false, 0, 0) == BleHrmReceiver.BLE_ACT_NONE,
        "already scanning"
    );

    // BLE_CONNECT: CONNECT_S = 12; skip on 2nd consecutive fail.
    Test.assertMessage(
        BleHrmReceiver.phaseTickAction(BLE_CONNECT, 11, 0, false, BleHrmReceiver.GATT_NONE, 0, false, false, 0, 0) == BleHrmReceiver.BLE_ACT_NONE,
        "connect 11s"
    );
    Test.assertMessage(
        BleHrmReceiver.phaseTickAction(BLE_CONNECT, 12, 0, false, BleHrmReceiver.GATT_NONE, 0, false, false, 0, 0) == BleHrmReceiver.BLE_ACT_GIVE_UP,
        "connect 12s first fail"
    );
    Test.assertMessage(
        BleHrmReceiver.phaseTickAction(BLE_CONNECT, 12, 0, false, BleHrmReceiver.GATT_NONE, 0, false, false, 1, 0) == BleHrmReceiver.BLE_ACT_GIVE_UP_SKIP,
        "connect 12s second fail skips"
    );

    // BLE_ENABLE: retries while GATT_NONE before ENABLE_S = 6; never skips if sawHrService.
    Test.assertMessage(
        BleHrmReceiver.phaseTickAction(BLE_ENABLE, 5, 0, false, BleHrmReceiver.GATT_NONE, 0, false, false, 0, 0) == BleHrmReceiver.BLE_ACT_RETRY_ENABLE,
        "enable 5s gatt idle retries"
    );
    Test.assertMessage(
        BleHrmReceiver.phaseTickAction(BLE_ENABLE, 5, 0, false, BleHrmReceiver.GATT_WRITE, 0, false, false, 0, 0) == BleHrmReceiver.BLE_ACT_NONE,
        "enable 5s gatt busy waits"
    );
    Test.assertMessage(
        BleHrmReceiver.phaseTickAction(BLE_ENABLE, 6, 0, false, BleHrmReceiver.GATT_NONE, 0, false, false, 1, 0) == BleHrmReceiver.BLE_ACT_GIVE_UP_SKIP,
        "enable 6s second fail without HR skips"
    );
    Test.assertMessage(
        BleHrmReceiver.phaseTickAction(BLE_ENABLE, 6, 0, false, BleHrmReceiver.GATT_NONE, 0, false, true, 1, 0) == BleHrmReceiver.BLE_ACT_GIVE_UP,
        "enable 6s with HR service never skips"
    );

    // BLE_STREAM: QUIET_RETRY_S = 12 (once), QUIET_S = 30 (drop).
    Test.assertMessage(
        BleHrmReceiver.phaseTickAction(BLE_STREAM, 11, 0, false, BleHrmReceiver.GATT_NONE, 11, false, true, 0, 0) == BleHrmReceiver.BLE_ACT_NONE,
        "stream quiet 11s"
    );
    Test.assertMessage(
        BleHrmReceiver.phaseTickAction(BLE_STREAM, 12, 0, false, BleHrmReceiver.GATT_NONE, 12, false, true, 0, 0) == BleHrmReceiver.BLE_ACT_RESUBSCRIBE,
        "stream quiet 12s resubscribes"
    );
    Test.assertMessage(
        BleHrmReceiver.phaseTickAction(BLE_STREAM, 29, 0, false, BleHrmReceiver.GATT_NONE, 29, true, true, 0, 0) == BleHrmReceiver.BLE_ACT_NONE,
        "stream quiet 29s already resubscribed"
    );
    Test.assertMessage(
        BleHrmReceiver.phaseTickAction(BLE_STREAM, 30, 0, false, BleHrmReceiver.GATT_NONE, 30, true, true, 0, 0) == BleHrmReceiver.BLE_ACT_DROP_QUIET,
        "stream quiet 30s drops"
    );

    // BLE_RECONNECT: RECONNECT_S = 8; skip only if !sawHrService and fails >= 2.
    Test.assertMessage(
        BleHrmReceiver.phaseTickAction(BLE_RECONNECT, 7, 0, false, BleHrmReceiver.GATT_NONE, 0, false, false, 1, 1) == BleHrmReceiver.BLE_ACT_NONE,
        "reconnect 7s"
    );
    Test.assertMessage(
        BleHrmReceiver.phaseTickAction(BLE_RECONNECT, 8, 0, false, BleHrmReceiver.GATT_NONE, 0, false, false, 1, 1) == BleHrmReceiver.BLE_ACT_GIVE_UP_SKIP,
        "reconnect 8s after enable drop skips"
    );
    Test.assertMessage(
        BleHrmReceiver.phaseTickAction(BLE_RECONNECT, 8, 0, false, BleHrmReceiver.GATT_NONE, 0, false, true, 1, 1) == BleHrmReceiver.BLE_ACT_GIVE_UP,
        "reconnect 8s with HR service does not skip"
    );
    return true;
}

(:test)
function bleEnableFlappingAndSkipRing(logger as Test.Logger) as Boolean {
    // Flapping BLE_ENABLE drops: ENABLE_DROPS_MAX = 3.
    Test.assertMessage(
        BleHrmReceiver.enableDropAction(1, false) == BleHrmReceiver.BLE_ACT_RECONNECT,
        "enable drop 1 reconnects"
    );
    Test.assertMessage(
        BleHrmReceiver.enableDropAction(2, false) == BleHrmReceiver.BLE_ACT_RECONNECT,
        "enable drop 2 reconnects"
    );
    Test.assertMessage(
        BleHrmReceiver.enableDropAction(3, false) == BleHrmReceiver.BLE_ACT_GIVE_UP_SKIP,
        "enable drop 3 without HR skips"
    );
    Test.assertMessage(
        BleHrmReceiver.enableDropAction(3, true) == BleHrmReceiver.BLE_ACT_GIVE_UP,
        "enable drop 3 with HR does not skip"
    );

    // Skip eligibility requires skip && byName && profile == 2 && hasCandidate.
    Test.assertMessage(BleHrmReceiver.shouldSkipDevice(true, true, 2, true), "skip eligible");
    Test.assertMessage(!BleHrmReceiver.shouldSkipDevice(false, true, 2, true), "skip flag false");
    Test.assertMessage(!BleHrmReceiver.shouldSkipDevice(true, false, 2, true), "not byName");
    Test.assertMessage(!BleHrmReceiver.shouldSkipDevice(true, true, 1, true), "profile not registered");
    Test.assertMessage(!BleHrmReceiver.shouldSkipDevice(true, true, 2, false), "no candidate");

    // Skip-ring wraparound (SKIP_MAX = 8): 0..7 -> 0.
    var idx = 0;
    for (var i = 0; i < 7; i++) {
        idx = BleHrmReceiver.nextSkipIndex(idx);
        Test.assertMessage(idx == i + 1, "skip ring advance");
    }
    idx = BleHrmReceiver.nextSkipIndex(idx);
    Test.assertMessage(idx == 0, "skip ring wraps at 8");
    return true;
}

(:test)
function bleScanPriorityAndNoRrThreshold(logger as Test.Logger) as Boolean {
    // Candidate priority: higher-ranked preferred > HR service (wins ties) > named HR after NAME_GRACE_S = 4.
    Test.assertMessage(
        BleHrmReceiver.pickScanCandidate(true, 0, true, 2, true, 0) == BleHrmReceiver.BLE_PICK_PREFERRED,
        "higher-ranked preferred beats HR"
    );
    Test.assertMessage(
        BleHrmReceiver.pickScanCandidate(true, 2, true, 2, true, 0) == BleHrmReceiver.BLE_PICK_HR,
        "HR wins equal rank tie against preferred"
    );
    Test.assertMessage(
        BleHrmReceiver.pickScanCandidate(true, 0, false, -1, true, 0) == BleHrmReceiver.BLE_PICK_HR,
        "HR beats named"
    );
    Test.assertMessage(
        BleHrmReceiver.pickScanCandidate(false, -1, true, 1, true, 0) == BleHrmReceiver.BLE_PICK_PREFERRED,
        "preferred beats named"
    );
    Test.assertMessage(
        BleHrmReceiver.pickScanCandidate(false, -1, false, -1, true, 3) == BleHrmReceiver.BLE_PICK_NONE,
        "named waits during grace period (3s)"
    );
    Test.assertMessage(
        BleHrmReceiver.pickScanCandidate(false, -1, false, -1, true, 4) == BleHrmReceiver.BLE_PICK_NAMED,
        "named selected at NAME_GRACE_S (4s)"
    );
    Test.assertMessage(
        BleHrmReceiver.pickScanCandidate(false, -1, false, -1, false, 10) == BleHrmReceiver.BLE_PICK_NONE,
        "no candidates returns none"
    );

    // 15-packet no-RR abort detection and single-emit guard.
    Test.assertMessage(!BleHrmReceiver.shouldEmitNoRrError(14, false), "14 packets not enough");
    Test.assertMessage(BleHrmReceiver.shouldEmitNoRrError(15, false), "15 packets emits");
    Test.assertMessage(!BleHrmReceiver.shouldEmitNoRrError(15, true), "already emitted suppresses");
    Test.assertMessage(!BleHrmReceiver.shouldEmitNoRrError(20, true), "subsequent packets suppressed");
    return true;
}

(:test)
function antRfEventClassification(logger as Test.Logger) as Boolean {
    Test.assertMessage(
        AntHrmReceiver.classifyRfEvent(Ant.MSG_CODE_EVENT_RX_FAIL_GO_TO_SEARCH) == AntHrmReceiver.ANT_RF_LOST_SEARCH,
        "RX_FAIL_GO_TO_SEARCH"
    );
    Test.assertMessage(
        AntHrmReceiver.classifyRfEvent(Ant.MSG_CODE_EVENT_RX_SEARCH_TIMEOUT) == AntHrmReceiver.ANT_RF_LOST_SEARCH,
        "RX_SEARCH_TIMEOUT"
    );
    Test.assertMessage(
        AntHrmReceiver.classifyRfEvent(Ant.MSG_CODE_EVENT_CHANNEL_CLOSED) == AntHrmReceiver.ANT_RF_REOPEN,
        "CHANNEL_CLOSED"
    );
    Test.assertMessage(
        AntHrmReceiver.classifyRfEvent(Ant.MSG_CODE_EVENT_RX_FAIL) == AntHrmReceiver.ANT_RF_IGNORE,
        "RX_FAIL ignored"
    );
    return true;
}

(:test)
function sensorManagerLockingRecoveryAndWidening(logger as Test.Logger) as Boolean {
    // Mode selection.
    Test.assertMessage(SensorManager.modeUsesAnt(HrvModels.SENSOR_AUTO), "AUTO uses ANT");
    Test.assertMessage(SensorManager.modeUsesBle(HrvModels.SENSOR_AUTO), "AUTO uses BLE");
    Test.assertMessage(SensorManager.modeUsesAnt(HrvModels.SENSOR_ANT), "ANT uses ANT");
    Test.assertMessage(!SensorManager.modeUsesBle(HrvModels.SENSOR_ANT), "ANT skips BLE");
    Test.assertMessage(!SensorManager.modeUsesAnt(HrvModels.SENSOR_BLE), "BLE skips ANT");
    Test.assertMessage(SensorManager.modeUsesBle(HrvModels.SENSOR_BLE), "BLE uses BLE");

    // openReceivers() / ensureSearching() recovery (including locked receiver revival).
    Test.assertMessage(SensorManager.needsRadioRestart(true, "", HrvModels.SRC_ANT, true, false), "restarts stopped radio");
    Test.assertMessage(!SensorManager.needsRadioRestart(true, "", HrvModels.SRC_ANT, true, true), "running radio kept");
    Test.assertMessage(SensorManager.needsRadioRestart(true, HrvModels.SRC_ANT, HrvModels.SRC_ANT, true, false), "revives dead locked receiver");
    Test.assertMessage(!SensorManager.needsRadioRestart(true, HrvModels.SRC_ANT, HrvModels.SRC_BLE, true, false), "locked skips other radio");
    Test.assertMessage(!SensorManager.needsRadioRestart(false, "", HrvModels.SRC_ANT, true, false), "stopped mgr skips restart");
    Test.assertMessage(!SensorManager.needsRadioRestart(true, "", HrvModels.SRC_ANT, false, false), "disabled mode skips restart");

    // 30-second ANT+ wildcard widening (ANT_PIN_S = 30).
    Test.assertMessage(SensorManager.shouldCountAntPin(true, 12345, true, false, ""), "counts when pinned & searching");
    Test.assertMessage(!SensorManager.shouldCountAntPin(true, 0, true, false, ""), "wildcard does not count");
    Test.assertMessage(!SensorManager.shouldCountAntPin(true, 12345, true, true, ""), "connected does not count");
    Test.assertMessage(!SensorManager.shouldCountAntPin(true, 12345, true, false, HrvModels.SRC_BLE), "locked does not count");
    Test.assertMessage(!SensorManager.shouldCountAntPin(true, 12345, false, false, ""), "inactive ant does not count");
    Test.assertMessage(!SensorManager.shouldWidenAnt(29), "29s does not widen");
    Test.assertMessage(SensorManager.shouldWidenAnt(30), "30s widens");

    // Source locking & BLE no-RR fallback to ANT+.
    Test.assertMessage(SensorManager.acceptsSourceEvent(true, "", HrvModels.SRC_ANT), "unlocked accepts ANT");
    Test.assertMessage(SensorManager.acceptsSourceEvent(true, HrvModels.SRC_ANT, HrvModels.SRC_ANT), "locked accepts self");
    Test.assertMessage(!SensorManager.acceptsSourceEvent(true, HrvModels.SRC_ANT, HrvModels.SRC_BLE), "locked rejects other");
    Test.assertMessage(!SensorManager.acceptsSourceEvent(false, "", HrvModels.SRC_ANT), "stopped rejects all");

    Test.assertMessage(
        SensorManager.bleNoRrFallbackStatus(true, "") == SensorManager.STATUS_SEARCHING,
        "AUTO with active ANT+ falls back to searching"
    );
    Test.assertMessage(
        SensorManager.bleNoRrFallbackStatus(false, "") == SensorManager.STATUS_ERROR_NO_RR,
        "BLE-only emits STATUS_ERROR_NO_RR"
    );
    Test.assertMessage(
        SensorManager.bleNoRrFallbackStatus(true, HrvModels.SRC_BLE) == SensorManager.STATUS_ERROR_NO_RR,
        "locked BLE emits STATUS_ERROR_NO_RR"
    );
    return true;
}

(:test)
function measureViewSensorStatusTransitions(logger as Test.Logger) as Boolean {
    // STATUS_CONNECTED keeps STATE_SEARCHING until first valid RR beat arrives.
    Test.assertMessage(
        MeasureView.nextStatusAction(SensorManager.STATUS_CONNECTED, MeasureView.STATE_SEARCHING, false) == MeasureView.STATUS_ACT_NONE,
        "connected while searching waits for first valid RR beat"
    );
    Test.assertMessage(
        MeasureView.nextStatusAction(SensorManager.STATUS_CONNECTED, MeasureView.STATE_RECORDING, true) == MeasureView.STATUS_ACT_NONE,
        "connected while recording is no-op"
    );

    // Pre-beat drop reverts WARMUP / RECORDING back to SEARCHING; post-beat drop marks signal lost.
    Test.assertMessage(
        MeasureView.nextStatusAction(SensorManager.STATUS_SEARCHING, MeasureView.STATE_WARMUP, false) == MeasureView.STATUS_ACT_REVERT_SEARCH,
        "drop in warmup before beat reverts"
    );
    Test.assertMessage(
        MeasureView.nextStatusAction(SensorManager.STATUS_SEARCHING, MeasureView.STATE_RECORDING, false) == MeasureView.STATUS_ACT_REVERT_SEARCH,
        "drop in recording before beat reverts"
    );
    Test.assertMessage(
        MeasureView.nextStatusAction(SensorManager.STATUS_SEARCHING, MeasureView.STATE_WARMUP, true) == MeasureView.STATUS_ACT_SIGNAL_LOST,
        "drop in warmup after beat marks signal lost"
    );
    Test.assertMessage(
        MeasureView.nextStatusAction(SensorManager.STATUS_SEARCHING, MeasureView.STATE_RECORDING, true) == MeasureView.STATUS_ACT_SIGNAL_LOST,
        "drop in recording after beat marks signal lost"
    );
    Test.assertMessage(
        MeasureView.nextStatusAction(SensorManager.STATUS_SEARCHING, MeasureView.STATE_STAND_UP, true) == MeasureView.STATUS_ACT_SIGNAL_LOST,
        "drop in stand up marks signal lost"
    );
    Test.assertMessage(
        MeasureView.nextStatusAction(SensorManager.STATUS_SEARCHING, MeasureView.STATE_STANDING, true) == MeasureView.STATUS_ACT_SIGNAL_LOST,
        "drop in standing marks signal lost"
    );

    // STATUS_ERROR_NO_RR always transitions to error.
    Test.assertMessage(
        MeasureView.nextStatusAction(SensorManager.STATUS_ERROR_NO_RR, MeasureView.STATE_SEARCHING, false) == MeasureView.STATUS_ACT_ERROR_NO_RR,
        "no-RR error from searching"
    );
    Test.assertMessage(
        MeasureView.nextStatusAction(SensorManager.STATUS_ERROR_NO_RR, MeasureView.STATE_WARMUP, false) == MeasureView.STATUS_ACT_ERROR_NO_RR,
        "no-RR error from warmup"
    );
    return true;
}
