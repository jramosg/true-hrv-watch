import Toybox.BluetoothLowEnergy;
import Toybox.Lang;
import Toybox.StringUtil;

// BLE Heart Rate Service (0x180D / 0x2A37) central.
//
// The receiver walks through the phases below. Every step that can fail or
// never answer (profile registration, scan start, pairing, connection, service
// lookup, CCCD write, a dropped link, a link that goes quiet) has a way out,
// and tick(), called once a second, is the watchdog that takes it. Before this,
// several of those failures returned silently and left the screen on
// "Searching Strap" with the radio idle.
const BLE_IDLE = 0;       // waiting for the HR profile registration
const BLE_SCAN = 1;       // scanning
const BLE_CONNECT = 2;    // pairDevice() issued, waiting for the connection
const BLE_ENABLE = 3;     // connected, turning HR notifications on
const BLE_STREAM = 4;     // notifications on
const BLE_RECONNECT = 5;  // link dropped, the system is reconnecting

// Result of comparing a scanned or GAP device name against _preferredName.
const BLE_COOLDOWN_S = 20;
const BLE_VERIFY_S = 20;
const BLE_GIVEUP_NONE = 0;
const BLE_GIVEUP_SKIP = 1;
const BLE_GIVEUP_COOLDOWN = 2;

function bleTickCooldown(seconds as Number) as Number {
    return seconds > 0 ? seconds - 1 : 0;
}

// Cooldown policy for giveUpDevice(): a proven strap (one that already
// streamed this session) is exempt from both skip and temporary cooldown.
function bleGiveUpAction(
    isProven as Boolean,
    skip as Boolean,
    byName as Boolean,
    profileReady as Boolean
) as Number {
    if (isProven) {
        return BLE_GIVEUP_NONE;
    }
    if (BleHrmReceiver.shouldSkipDevice(skip, byName, profileReady ? 2 : 0, true)) {
        return BLE_GIVEUP_SKIP;
    }
    return BLE_GIVEUP_COOLDOWN;
}

// Defer cooldown on the first pairDevice() == null stale-pairing refusal so
// unpairAll() + short pause can retry immediately; cool down on a second
// consecutive refusal for the same candidate.
function bleShouldCooldownOnPairFailure(alreadyRetried as Boolean) as Boolean {
    return alreadyRetried;
}

// Cooled-down candidates eligible for single-strap fallback: only devices that
// advertise the Heart Rate service or match _proven, and are not skipped.
function bleEligibleForCooldownFallback(
    sameProven as Boolean,
    advertisesHr as Boolean,
    isSkipped as Boolean
) as Boolean {
    return !isSkipped && (sameProven || advertisesHr);
}

// Grace-gated single-strap fallback: only pair a cooled-down candidate when no
// non-cooled preferred, HR, or name-matched candidate is present and the grace
// window has elapsed.
function bleCanUseCooldownFallback(
    hasPreferred as Boolean,
    hasHrBest as Boolean,
    hasNamed as Boolean,
    phaseSec as Number,
    graceSec as Number
) as Boolean {
    return !hasPreferred && !hasHrBest && !hasNamed && phaseSec >= graceSec;
}

const BLE_MATCH_NONE = 0;
const BLE_MATCH_PREFIX = 1;
const BLE_MATCH_EXACT = 2;

function bleShouldVerifyName(match as Number, searchSec as Number) as Boolean {
    return match == BLE_MATCH_PREFIX && searchSec < BLE_VERIFY_S;
}
// Last failure (getLastError(), for diagnostics).
const BLE_E_NONE = 0;
const BLE_E_PROFILE = 1;  // HR profile registration failed
const BLE_E_SCAN = 2;     // the scan did not start
const BLE_E_PAIR = 3;     // pairDevice() refused the device
const BLE_E_CONNECT = 4;  // no connection in time
const BLE_E_SERVICE = 5;  // no HR service, characteristic or CCCD
const BLE_E_WRITE = 6;    // the CCCD write failed
const BLE_E_DROP = 7;     // link lost and not back in time, or quiet

// True if raw advertising data lists the Heart Rate service: 16-bit UUID lists
// (AD types 0x02, 0x03), 16-bit service data (0x16) or 128-bit UUID lists
// (0x06, 0x07) holding 0x180D on the Bluetooth base UUID. AD structures are
// length-type-value; 16-bit UUIDs are little-endian (0x0D, 0x18).
function bleRawHasHrService(raw as ByteArray?) as Boolean {
    if (raw == null) {
        return false;
    }
    var n = raw.size();
    var i = 0;
    while (i + 1 < n) {
        var len = raw[i] & 0xFF;
        if (len == 0) {
            return false;
        }
        var end = i + 1 + len;
        if (end > n) {
            return false;
        }
        var type = raw[i + 1] & 0xFF;
        var p = i + 2;
        if (type == 0x02 || type == 0x03) {
            while (p + 1 < end) {
                if ((raw[p] & 0xFF) == 0x0D && (raw[p + 1] & 0xFF) == 0x18) {
                    return true;
                }
                p += 2;
            }
        } else if (type == 0x16) {
            if (p + 1 < end && (raw[p] & 0xFF) == 0x0D
                    && (raw[p + 1] & 0xFF) == 0x18) {
                return true;
            }
        } else if (type == 0x06 || type == 0x07) {
            // 0000180D-0000-1000-8000-00805F9B34FB, little-endian: the 16-bit
            // value sits at bytes 12-13, followed by two zero bytes.
            while (p + 15 < end) {
                if ((raw[p + 12] & 0xFF) == 0x0D && (raw[p + 13] & 0xFF) == 0x18
                        && raw[p + 14] == 0 && raw[p + 15] == 0
                        && (raw[p] & 0xFF) == 0xFB && (raw[p + 1] & 0xFF) == 0x34) {
                    return true;
                }
                p += 16;
            }
        }
        i = end;
    }
    return false;
}

// Strips embedded/trailing NUL bytes and leading/trailing ASCII whitespace.
// Returns null if empty.
function bleCleanName(name as String?) as String? {
    if (name == null) {
        return null;
    }
    var chars = name.toCharArray();
    var len = chars.size();
    var end = 0;
    while (end < len && chars[end].toNumber() != 0) {
        end += 1;
    }
    var start = 0;
    while (start < end && chars[start].toNumber() <= 0x20) {
        start += 1;
    }
    while (end > start && chars[end - 1].toNumber() <= 0x20) {
        end -= 1;
    }
    if (end <= start) {
        return null;
    }
    if (start == 0 && end == len) {
        return name;
    }
    return name.substring(start, end);
}

// Extracts the Complete (0x09) or Shortened (0x08) Local Name from raw
// advertising bytes, preferring 0x09 when both are present.
function bleRawLocalName(raw as ByteArray?) as String? {
    if (raw == null) {
        return null;
    }
    var n = raw.size();
    var i = 0;
    var bestStart = -1;
    var bestEnd = -1;
    var bestComplete = false;
    while (i + 1 < n) {
        var len = raw[i] & 0xFF;
        if (len == 0) {
            break;
        }
        var end = i + 1 + len;
        if (end > n) {
            break;
        }
        var type = raw[i + 1] & 0xFF;
        var p = i + 2;
        if (p < end && (type == 0x09 || (type == 0x08 && !bestComplete))) {
            bestStart = p;
            bestEnd = end;
            if (type == 0x09) {
                bestComplete = true;
            }
        }
        i = end;
    }
    if (bestStart < 0) {
        return null;
    }
    var stop = bestStart;
    while (stop < bestEnd && (raw[stop] & 0xFF) != 0) {
        stop += 1;
    }
    if (stop <= bestStart) {
        return null;
    }
    try {
        var slice = raw.slice(bestStart, stop);
        var decoded = StringUtil.convertEncodedString(slice, {
            :fromRepresentation => StringUtil.REPRESENTATION_BYTE_ARRAY,
            :toRepresentation => StringUtil.REPRESENTATION_STRING_PLAIN_TEXT,
            :encoding => StringUtil.CHAR_ENCODING_UTF8
        });
        if (decoded instanceof String) {
            return bleCleanName(decoded);
        }
    } catch (ex) {
    }
    return null;
}

// Compares a scanned/GAP name against a saved preferred name.
// Returns BLE_MATCH_EXACT, BLE_MATCH_PREFIX (shortened scan name matching
// the start of a longer saved name, needing GAP verification), or BLE_MATCH_NONE.
function bleNameMatches(devName as String?, preferred as String?) as Number {
    var a = bleCleanName(devName);
    var b = bleCleanName(preferred);
    if (a == null || b == null) {
        return BLE_MATCH_NONE;
    }
    if (a.equals(b)) {
        return BLE_MATCH_EXACT;
    }
    if (a.length() >= 3 && a.length() < b.length() && b.find(a) == 0) {
        return BLE_MATCH_PREFIX;
    }
    return BLE_MATCH_NONE;
}

// Names of heart rate sensors that may leave the HR service out of the packet
// that carries their name. A device picked by name is only kept if it turns
// out to have the HR service once connected.
const BLE_HR_NAMES = ["RHYTHM", "TICKR", "HRM", "HEART", "POLAR H", "POLAR VERITY SENSE"];

function bleLooksLikeHrName(name as String?) as Boolean {
    if (name == null) {
        return false;
    }
    var up = name.toUpper();
    for (var k = 0; k < BLE_HR_NAMES.size(); k++) {
        if (up.find(BLE_HR_NAMES[k]) != null) {
            return true;
        }
    }
    return false;
}

// A model name may be followed by the factory's eight-digit hexadecimal ID.
function bleHasPolarModel(name as String, model as String) as Boolean {
    if (name.equals(model)) {
        return true;
    }
    if (name.length() != model.length() + 9 || name.find(model + " ") != 0) {
        return false;
    }
    var chars = name.toCharArray();
    for (var i = model.length() + 1; i < chars.size(); i++) {
        var c = chars[i].toNumber();
        if ((c < 48 || c > 57) && (c < 65 || c > 70)) {
            return false;
        }
    }
    return true;
}

function bleModelFromName(name as String) as Number {
    var upper = name.toUpper();
    if (bleHasPolarModel(upper, "POLAR H10")) {
        return HrvModels.MODEL_POLAR_H10;
    }
    if (bleHasPolarModel(upper, "POLAR VERITY SENSE")) {
        return HrvModels.MODEL_POLAR_VERITY_SENSE;
    }
    return HrvModels.MODEL_UNKNOWN;
}

const BLE_MODEL_CONFLICT = -1;

function bleMergeModel(previous as Number, current as Number, sameDevice as Boolean) as Number {
    if (!sameDevice || (previous != HrvModels.MODEL_UNKNOWN
            && current != HrvModels.MODEL_UNKNOWN && current != previous)) {
        return BLE_MODEL_CONFLICT;
    }
    return previous == HrvModels.MODEL_UNKNOWN ? current : previous;
}

class BleHrmReceiver extends BluetoothLowEnergy.BleDelegate {
    // HR profile registration, once per app run: 0 not done, 1 pending, 2 done.
    private static var _profile as Number = 0;

    // Seconds before a phase is given up.
    private const CONNECT_S = 12;
    private const ENABLE_S = 6;
    private const RECONNECT_S = 8;
    // A streaming link with no notification: subscribe again at QUIET_RETRY_S
    // (optical sensors and dry chest straps can pause for a while), drop and
    // search again at QUIET_S.
    private const QUIET_RETRY_S = 12;
    private const QUIET_S = 30;
    // Drops while turning notifications on before the device is given up
    // (each drop restarts the reconnect window, so this ends a flapping link).
    private const ENABLE_DROPS_MAX = 3;
    // A device that only matches a heart-rate-sensor name waits this long
    // for a device that advertises the HR service.
    private const NAME_GRACE_S = 4;
    // A registration that has not answered is retried after this long, up
    // to PROFILE_TRIES times, then every PROFILE_RETRY_S.
    private const PROFILE_WAIT_S = 6;
    private const PROFILE_TRIES = 3;
    private const PROFILE_RETRY_S = 15;
    // Name-matched devices given up on this session (two attempts in a row
    // that failed to connect or showed no HR service). No address is exposed, so the
    // ScanResults are kept, in a fixed ring for the 128 KB watches. The saved
    // strap and devices that advertise the HR service are never permanently skipped.
    private const SKIP_MAX = 8;
    // Consecutive packets lacking RR intervals before aborting BLE.
    private const NO_RR_PACKETS_MAX = 15;
    // Bounded temporary retry cooldown after pairing refusal, timeouts, enable
    // drops, or GAP prefix verification mismatch so nearby straps are not starved.
    private const COOLDOWN_MAX = 8;
    // Grace window before falling back to a lone cooled-down HR/proven strap,
    // giving working nearby straps early scan batches to win first.
    private const COOLDOWN_FALLBACK_S = 2;
    // In-flight GATT operation (one at a time).
    const GATT_NONE = 0;
    const GATT_WRITE = 1;

    // Pure decision outcomes returned by static state-transition helpers.
    const BLE_ACT_NONE = 0;
    const BLE_ACT_SCAN = 1;
    const BLE_ACT_REGISTER = 2;
    const BLE_ACT_RETRY_ENABLE = 3;
    const BLE_ACT_GIVE_UP = 4;
    const BLE_ACT_GIVE_UP_SKIP = 5;
    const BLE_ACT_RESUBSCRIBE = 6;
    const BLE_ACT_DROP_QUIET = 7;
    const BLE_ACT_RECONNECT = 8;

    const BLE_PICK_NONE = 0;
    const BLE_PICK_HR = 1;
    const BLE_PICK_PREFERRED = 2;
    const BLE_PICK_NAMED = 3;

    // Pure stateless decision helpers (tested on-VM and mirrored in CI).
    public static function profileTickAction(
        profile as Number,
        profileTries as Number,
        profileThrew as Boolean,
        phaseT as Number
    ) as Number {
        if (profile == 2) {
            return BLE_ACT_SCAN;
        }
        var wait = (profile == 1) ? PROFILE_WAIT_S : 2;
        if (profileTries >= PROFILE_TRIES) {
            if (profileThrew) {
                return BLE_ACT_SCAN;
            }
            wait = PROFILE_RETRY_S;
        }
        if (phaseT >= wait) {
            return BLE_ACT_REGISTER;
        }
        return BLE_ACT_NONE;
    }

    public static function phaseTickAction(
        phase as Number,
        phaseT as Number,
        pauseT as Number,
        scanning as Boolean,
        gattBusy as Number,
        quietT as Number,
        resubscribed as Boolean,
        sawHrService as Boolean,
        nameFails as Number,
        enableDrops as Number
    ) as Number {
        if (phase == BLE_SCAN) {
            if (!scanning && pauseT == 0 && (phaseT % 2 == 0)) {
                return BLE_ACT_SCAN;
            }
        } else if (phase == BLE_CONNECT) {
            if (phaseT >= CONNECT_S) {
                return ((nameFails + 1) >= 2) ? BLE_ACT_GIVE_UP_SKIP : BLE_ACT_GIVE_UP;
            }
        } else if (phase == BLE_ENABLE) {
            if (phaseT >= ENABLE_S) {
                var fails = sawHrService ? nameFails : (nameFails + 1);
                return (!sawHrService && fails >= 2) ? BLE_ACT_GIVE_UP_SKIP : BLE_ACT_GIVE_UP;
            } else if (gattBusy == GATT_NONE) {
                return BLE_ACT_RETRY_ENABLE;
            }
        } else if (phase == BLE_STREAM) {
            if (quietT >= QUIET_S) {
                return BLE_ACT_DROP_QUIET;
            } else if (quietT >= QUIET_RETRY_S && !resubscribed) {
                return BLE_ACT_RESUBSCRIBE;
            }
        } else if (phase == BLE_RECONNECT) {
            if (phaseT >= RECONNECT_S) {
                var rFails = (!sawHrService && enableDrops > 0) ? (nameFails + 1) : nameFails;
                return (!sawHrService && rFails >= 2) ? BLE_ACT_GIVE_UP_SKIP : BLE_ACT_GIVE_UP;
            }
        }
        return BLE_ACT_NONE;
    }

    public static function enableDropAction(enableDrops as Number, sawHrService as Boolean) as Number {
        if (enableDrops >= ENABLE_DROPS_MAX) {
            return sawHrService ? BLE_ACT_GIVE_UP : BLE_ACT_GIVE_UP_SKIP;
        }
        return BLE_ACT_RECONNECT;
    }

    public static function shouldSkipDevice(
        skip as Boolean,
        byName as Boolean,
        profile as Number,
        hasCandidate as Boolean
    ) as Boolean {
        return skip && byName && profile == 2 && hasCandidate;
    }

    public static function nextSkipIndex(skipNext as Number) as Number {
        return (skipNext + 1) % SKIP_MAX;
    }

    public static function pickScanCandidate(
        hasHrBest as Boolean,
        hrRank as Number,
        hasPreferred as Boolean,
        prefRank as Number,
        hasNamed as Boolean,
        phaseT as Number
    ) as Number {
        if (hasPreferred && prefRank > hrRank) {
            return BLE_PICK_PREFERRED;
        }
        if (hasHrBest) {
            return BLE_PICK_HR;
        }
        if (hasNamed && phaseT >= NAME_GRACE_S) {
            return BLE_PICK_NAMED;
        }
        return BLE_PICK_NONE;
    }

    public static function shouldEmitNoRrError(noRrPackets as Number, alreadyEmitted as Boolean) as Boolean {
        return noRrPackets >= NO_RR_PACKETS_MAX && !alreadyEmitted;
    }

    private var _hrsServiceUuid as BluetoothLowEnergy.Uuid;
    private var _hrmCharUuid as BluetoothLowEnergy.Uuid;
    private var _listener as SensorManager;

    private var _running as Boolean = false;
    private var _scanning as Boolean = false;
    private var _gattBusy as Number = GATT_NONE;
    private var _device as BluetoothLowEnergy.Device? = null;
    private var _candidate as BluetoothLowEnergy.ScanResult? = null;
    // The last device that streamed this session: never treated as a name
    // candidate again, even after a full rescan.
    private var _proven as BluetoothLowEnergy.ScanResult? = null;
    // The current device was picked by a heart-rate-sensor name only.
    private var _byName as Boolean = false;
    // Candidate matched _preferredName only by shortened prefix and needs
    // GAP device.getName() verification after connecting.
    private var _verifyName as Boolean = false;
    // Failed attempts on the current candidate: connect timeouts, and
    // enable timeouts or reconnect timeouts without the HR service found.
    private var _nameFails as Number = 0;
    // True after one consecutive pairDevice() == null on the current candidate
    // so a stale pairing is cleared and retried before applying cooldown.
    private var _pairRetried as Boolean = false;
    private var _lastCooldownFallback as BluetoothLowEnergy.ScanResult? = null;
    // The HR characteristic's CCCD was found on the current device.
    private var _sawHrService as Boolean = false;
    // The quiet link was already re-subscribed once.
    private var _resubscribed as Boolean = false;
    private var _enableDrops as Number = 0;
    private var _skip as Array<BluetoothLowEnergy.ScanResult?> = new Array<BluetoothLowEnergy.ScanResult?>[SKIP_MAX];
    private var _skipNext as Number = 0;
    private var _cooldown as Array<BluetoothLowEnergy.ScanResult?> = new Array<BluetoothLowEnergy.ScanResult?>[COOLDOWN_MAX];
    private var _cooldownT as Array<Number> = [0, 0, 0, 0, 0, 0, 0, 0] as Array<Number>;
    private var _cooldownNext as Number = 0;
    private var _phase as Number = BLE_IDLE;
    private var _phaseT as Number = 0;
    private var _searchT as Number = 0;
    private var _quietT as Number = 0;
    private var _pauseT as Number = 0;
    private var _profileTries as Number = 0;
    // The last registration attempt threw at once (it may already exist)
    // rather than being refused in onProfileRegister.
    private var _profileThrew as Boolean = false;
    private var _preferredName as String = "";
    private var _deviceName as String = "BLE HRM";
    private var _candidateModel as Number = HrvModels.MODEL_UNKNOWN;
    private var _recordedCandidate as BluetoothLowEnergy.ScanResult? = null;
    private var _readingModel as Number = HrvModels.MODEL_UNKNOWN;
    private var _noRrPackets as Number = 0;
    private var _emittedNoRrError as Boolean = false;
    private var _contactLost as Boolean = false;
    private var _err as Number = BLE_E_NONE;

    public function initialize(listener as SensorManager) {
        BleDelegate.initialize();
        _listener = listener;
        _hrsServiceUuid = BluetoothLowEnergy.stringToUuid("0000180d-0000-1000-8000-00805f9b34fb");
        _hrmCharUuid = BluetoothLowEnergy.stringToUuid("00002a37-0000-1000-8000-00805f9b34fb");
    }

    public function start(preferredName as String) as Boolean {
        if (_running) {
            return true;
        }
        try {
            BluetoothLowEnergy.setDelegate(self);
        } catch (ex) {
            _err = BLE_E_SCAN;
            return false;
        }
        var cleanPref = bleCleanName(preferredName);
        _preferredName = (cleanPref != null) ? cleanPref : "";
        _deviceName = "BLE HRM";
        _candidateModel = HrvModels.MODEL_UNKNOWN;
        _readingModel = HrvModels.MODEL_UNKNOWN;
        _scanning = false;
        _gattBusy = GATT_NONE;
        _device = null;
        _candidate = null;
        _proven = null;
        _recordedCandidate = null;
        _byName = false;
        _verifyName = false;
        _nameFails = 0;
        _pairRetried = false;
        _sawHrService = false;
        _resubscribed = false;
        _enableDrops = 0;
        for (var i = 0; i < SKIP_MAX; i++) {
            _skip[i] = null;
        }
        _skipNext = 0;
        for (var i = 0; i < COOLDOWN_MAX; i++) {
            _cooldown[i] = null;
            _cooldownT[i] = 0;
        }
        _cooldownNext = 0;
        _searchT = 0;
        _quietT = 0;
        _pauseT = 0;
        _profileTries = 0;
        _profileThrew = false;
        _noRrPackets = 0;
        _emittedNoRrError = false;
        _contactLost = false;
        _err = BLE_E_NONE;
        _running = true;
        // Pairings left by an earlier receiver in this run would make
        // pairDevice() refuse the same strap.
        unpairAll();
        setPhase(BLE_IDLE);
        if (_profile == 2) {
            beginScan();
        } else if (_profile == 0) {
            registerHrProfile();
        }
        return true;
    }

    public function isRunning() as Boolean {
        return _running;
    }

    public function stop() as Void {
        _running = false;
        if (_scanning) {
            stopScan();
        }
        dropDevice();
        // Garmin retains the delegate. Release the receiver before loading
        // history, but keep handling late scan and pairing callbacks.
        if (_phase == BLE_STREAM) {
            try {
                BluetoothLowEnergy.setDelegate(new BluetoothLowEnergy.BleDelegate());
            } catch (ex) {}
        }
        _phase = BLE_IDLE;
        _searchT = 0;
        _verifyName = false;
        _pairRetried = false;
        _lastCooldownFallback = null;
        _contactLost = false;
        // Release the kept ScanResults (heap on the 128 KB watches).
        _candidate = null;
        _proven = null;
        _recordedCandidate = null;
        for (var i = 0; i < SKIP_MAX; i++) {
            _skip[i] = null;
        }
        for (var i = 0; i < COOLDOWN_MAX; i++) {
            _cooldown[i] = null;
            _cooldownT[i] = 0;
        }
        _cooldownNext = 0;
    }

    public function getDeviceLabel() as String {
        return _deviceName;
    }

    // Called only for a beat accepted into the primary reading.
    public function noteRecordedBeat() as Void {
        var candidate = _candidate;
        if (candidate == null || _readingModel == BLE_MODEL_CONFLICT) {
            return;
        }
        var recorded = _recordedCandidate;
        _readingModel = bleMergeModel(_readingModel, _candidateModel,
            recorded == null || recorded == candidate || recorded.isSameDevice(candidate));
        _recordedCandidate = candidate;
    }

    public function getReadingModel() as Number {
        return HrvModels.fitSensorModel(HrvModels.SRC_BLE, _readingModel);
    }

    public function getPhase() as Number {
        return _phase;
    }

    // The last failure, a BLE_E_* code.
    public function getLastError() as Number {
        return _err;
    }

    // Skips the current unproven non-RR device, clears a matching saved-name
    // filter, drops its pairing, and pauses scanning for pauseSec seconds
    // before resuming search.
    public function skipNoRrAndPause(pauseSec as Number) as Void {
        if (!_running) {
            return;
        }
        if (_scanning) {
            stopScan();
        }
        var c = _candidate;
        var proven = _proven;
        var isProven = (c != null && proven != null && proven.isSameDevice(c));
        if (c != null && !isProven) {
            addSkip(c);
        }
        if (!isProven && _preferredName.length() > 0) {
            var matchesPref = (bleNameMatches(_deviceName, _preferredName) != BLE_MATCH_NONE);
            if (!matchesPref && c != null) {
                matchesPref = (bleNameMatches(scanDeviceName(c), _preferredName) != BLE_MATCH_NONE);
            }
            if (matchesPref) {
                _preferredName = "";
            }
        }
        _contactLost = false;
        _noRrPackets = 0;
        _emittedNoRrError = false;
        _verifyName = false;
        dropDevice();
        _pauseT = (pauseSec > 0) ? pauseSec : 0;
        setPhase(BLE_SCAN);
    }

    // Once a second while a measurement runs.
    public function tick() as Void {
        if (!_running) {
            return;
        }
        _phaseT += 1;
        if (_phase != BLE_IDLE && _phase != BLE_STREAM) {
            _searchT = (_searchT < BLE_VERIFY_S) ? _searchT + 1 : BLE_VERIFY_S;
        }
        if (_pauseT > 0) {
            _pauseT -= 1;
        }
        tickCooldowns();
        if (_phase == BLE_IDLE) {
            tickProfile();
            return;
        }
        if (_phase == BLE_STREAM) {
            if ((_deviceName.equals("BLE HRM") || _candidateModel == HrvModels.MODEL_UNKNOWN)
                    && _phaseT <= 10) {
                var dev = _device;
                if (dev != null) {
                    updateDeviceName(bleCleanName(dev.getName()));
                }
            }
            _quietT += 1;
        }
        if (_phase == BLE_ENABLE) {
            if (_verifyName && _searchT >= BLE_VERIFY_S) {
                giveUpDevice(false);
                return;
            }
            if (_phaseT < ENABLE_S && _verifyName) {
                var dev = _device;
                if (dev != null) {
                    var v = checkVerifiedName(dev);
                    if (v < 0) {
                        giveUpDevice(false);
                        return;
                    }
                    if (v > 0) {
                        _phaseT = 0;
                        enableHrNotifications();
                    }
                }
                return;
            }
        }
        var act = phaseTickAction(
            _phase, _phaseT, _pauseT, _scanning, _gattBusy,
            _quietT, _resubscribed, _sawHrService, _nameFails, _enableDrops
        );
        if (act == BLE_ACT_SCAN) {
            requestScan();
        } else if (act == BLE_ACT_RETRY_ENABLE) {
            enableHrNotifications();
        } else if (act == BLE_ACT_GIVE_UP || act == BLE_ACT_GIVE_UP_SKIP) {
            if (_phase == BLE_CONNECT) {
                _err = BLE_E_CONNECT;
                _nameFails += 1;
            } else if (_phase == BLE_ENABLE) {
                if (_gattBusy != GATT_NONE) {
                    _err = BLE_E_WRITE;
                }
                if (!_sawHrService) {
                    _nameFails += 1;
                }
            } else if (_phase == BLE_RECONNECT) {
                _err = BLE_E_DROP;
                if (!_sawHrService && _enableDrops > 0) {
                    _nameFails += 1;
                }
            }
            giveUpDevice(act == BLE_ACT_GIVE_UP_SKIP);
        } else if (act == BLE_ACT_DROP_QUIET) {
            _err = BLE_E_DROP;
            dropDevice();
            _contactLost = false;
            _listener.onBleDisconnected();
            beginScan();
        } else if (act == BLE_ACT_RESUBSCRIBE) {
            // Subscribe again, once, in case the notification
            // subscription was lost; the link stays up.
            freeGattForResubscribe();
            if (_gattBusy == GATT_NONE) {
                _resubscribed = true;
                enableHrNotifications();
            }
        }
    }

    private function setPhase(phase as Number) as Void {
        _phase = phase;
        _phaseT = 0;
    }

    // BLE_IDLE: the HR profile is not registered yet. A pending registration
    // gets PROFILE_WAIT_S to answer. After PROFILE_TRIES, a registration that
    // threw at once may exist already (scan, as 1.1.1 did); one the system
    // refused does not, so it is retried every PROFILE_RETRY_S instead of
    // scanning for straps whose service could never be read.
    private function tickProfile() as Void {
        var act = profileTickAction(_profile, _profileTries, _profileThrew, _phaseT);
        if (act == BLE_ACT_SCAN) {
            beginScan();
        } else if (act == BLE_ACT_REGISTER) {
            registerHrProfile();
        }
    }

    private function registerHrProfile() as Void {
        _profileTries += 1;
        _phaseT = 0;
        try {
            BluetoothLowEnergy.registerProfile({
                :uuid => _hrsServiceUuid,
                :characteristics => [
                    {
                        :uuid => _hrmCharUuid,
                        :descriptors => [ BluetoothLowEnergy.cccdUuid() ]
                    }
                ]
            });
            _profile = 1;
            _profileThrew = false;
        } catch (ex) {
            _profile = 0;
            _profileThrew = true;
            _err = BLE_E_PROFILE;
        }
    }

    public function onProfileRegister(uuid as BluetoothLowEnergy.Uuid, status as BluetoothLowEnergy.Status) as Void {
        if (!uuid.equals(_hrsServiceUuid) || _profile == 2) {
            return;
        }
        if (status == BluetoothLowEnergy.STATUS_SUCCESS) {
            _profile = 2;
            if (_err == BLE_E_PROFILE) { _err = BLE_E_NONE; }
            if (_running && _phase == BLE_IDLE) {
                beginScan();
            }
        } else {
            _profile = 0;
            _profileThrew = false;
            _err = BLE_E_PROFILE;
            _phaseT = 0;
        }
    }

    private function beginScan() as Void {
        if (!_running) {
            return;
        }
        if (_phase != BLE_SCAN) {
            setPhase(BLE_SCAN);
        }
        if (_pauseT == 0) {
            requestScan();
        }
    }

    private function requestScan() as Void {
        if (_scanning) {
            return;
        }
        try {
            BluetoothLowEnergy.setScanState(BluetoothLowEnergy.SCAN_STATE_SCANNING);
            _scanning = true;
        } catch (ex) {
            _scanning = false;
            _err = BLE_E_SCAN;
        }
    }

    private function stopScan() as Void {
        _scanning = false;
        try {
            BluetoothLowEnergy.setScanState(BluetoothLowEnergy.SCAN_STATE_OFF);
        } catch (ex) {
        }
    }

    // The system's answer to setScanState(), and any scan it starts or stops
    // by itself. _scanning follows it; tick() asks again while in BLE_SCAN.
    public function onScanStateChange(scanState as BluetoothLowEnergy.ScanState, status as BluetoothLowEnergy.Status) as Void {
        if (!_running) {
            // A scan that started after stop(): end it.
            if (status == BluetoothLowEnergy.STATUS_SUCCESS
                    && scanState == BluetoothLowEnergy.SCAN_STATE_SCANNING) {
                stopScan();
            }
            return;
        }
        if (status == BluetoothLowEnergy.STATUS_SUCCESS) {
            _scanning = (scanState == BluetoothLowEnergy.SCAN_STATE_SCANNING);
            if (_scanning && _err == BLE_E_SCAN) { _err = BLE_E_NONE; }
            if (_scanning && _phase != BLE_SCAN) {
                stopScan();
            }
        } else if (_phase == BLE_SCAN) {
            _scanning = false;
            // During the pause after a refused pairing, keep that error.
            if (_pauseT == 0) {
                _err = BLE_E_SCAN;
            }
        }
    }

    public function onScanResults(scanResults as BluetoothLowEnergy.Iterator) as Void {
        if (!_running || _phase != BLE_SCAN || _pauseT > 0) {
            return;
        }

        // Prefer the saved strap even without a service advertisement.
        // Break equal ranks by HR service, then RSSI. Finally try the
        // strongest device with a heart-rate-sensor name not given up on.
        // Cooled-down candidates are ignored while non-cooled straps exist,
        // with a grace-gated fallback for a lone HR/proven strap.
        var hrBest = null as BluetoothLowEnergy.ScanResult?;
        var hrRank = -1;
        var hrRssi = -999;
        var hrVerify = false;
        var preferred = null as BluetoothLowEnergy.ScanResult?;
        var prefRank = -1;
        var prefRssi = -999;
        var prefVerify = false;
        var named = null as BluetoothLowEnergy.ScanResult?;
        var namedRssi = -999;
        var coolFallback = null as BluetoothLowEnergy.ScanResult?;
        var multipleCooledStraps = false;
        var lastFallback = _lastCooldownFallback;
        if (lastFallback != null && !isCooledDown(lastFallback)) {
            _lastCooldownFallback = null;
            lastFallback = null;
        }
        var coolVerify = false;
        var hasPreferred = _preferredName.length() > 0;
        var proven = _proven;

        var res = scanResults.next() as BluetoothLowEnergy.ScanResult?;
        while (res != null) {
            var sameProven = proven != null && proven.isSameDevice(res);
            var devName = scanDeviceName(res);
            var match = sameProven ? BLE_MATCH_EXACT : bleNameMatches(devName, _preferredName);
            if ((proven != null && !sameProven) || isSkipped(res)
                    || (hasPreferred && match != BLE_MATCH_EXACT
                        && !bleShouldVerifyName(match, _searchT))) {
                res = scanResults.next() as BluetoothLowEnergy.ScanResult?;
                continue;
            }
            var hasHr = advertisesHeartRate(res);
            var rssi = res.getRssi();
            if (isCooledDown(res)) {
                if (bleEligibleForCooldownFallback(sameProven, hasHr, false)) {
                    if (coolFallback == null) {
                        coolFallback = res;
                        coolVerify = bleShouldVerifyName(match, _searchT);
                    } else if (!coolFallback.isSameDevice(res)) {
                        multipleCooledStraps = true;
                    }
                }
            } else if (hasHr) {
                if (hrBest == null || match > hrRank || (match == hrRank && rssi > hrRssi)) {
                    hrBest = res;
                    hrRank = match;
                    hrRssi = rssi;
                    hrVerify = bleShouldVerifyName(match, _searchT);
                }
            } else if (match != BLE_MATCH_NONE) {
                if (preferred == null || match > prefRank || (match == prefRank && rssi > prefRssi)) {
                    preferred = res;
                    prefRank = match;
                    prefRssi = rssi;
                    prefVerify = bleShouldVerifyName(match, _searchT);
                }
            } else if (bleLooksLikeHrName(devName) && (named == null || rssi > namedRssi)) {
                named = res;
                namedRssi = rssi;
            }
            res = scanResults.next() as BluetoothLowEnergy.ScanResult?;
        }

        var pick = pickScanCandidate(hrBest != null, hrRank, preferred != null, prefRank, named != null, _phaseT);
        if (pick == BLE_PICK_PREFERRED && preferred != null) {
            pairWith(preferred, false, prefVerify);
        } else if (pick == BLE_PICK_HR && hrBest != null) {
            pairWith(hrBest, false, hrVerify);
        } else if (pick == BLE_PICK_NAMED && named != null) {
            pairWith(named, true, false);
        } else if (coolFallback != null && !multipleCooledStraps
                && lastFallback == null && bleCanUseCooldownFallback(
                preferred != null, hrBest != null, named != null,
                _phaseT, COOLDOWN_FALLBACK_S)) {
            _lastCooldownFallback = coolFallback;
            pairWith(coolFallback, false, coolVerify);
        }
    }

    private function scanDeviceName(res as BluetoothLowEnergy.ScanResult) as String? {
        var name = bleCleanName(res.getDeviceName());
        if (name != null) {
            return name;
        }
        return bleRawLocalName(res.getRawData());
    }

    private function updateDeviceName(name as String?) as Void {
        if (name != null) {
            _candidateModel = bleMergeModel(_candidateModel, bleModelFromName(name), true);
            if (_deviceName.equals("BLE HRM") || name.length() > _deviceName.length()) {
                _deviceName = name;
            }
        }
    }

    private function checkVerifiedName(device as BluetoothLowEnergy.Device) as Number {
        var dName = bleCleanName(device.getName());
        var match = bleNameMatches(dName, _preferredName);
        if (dName == null || match == BLE_MATCH_PREFIX) {
            return 0;
        }
        if (match == BLE_MATCH_EXACT) {
            _verifyName = false;
            updateDeviceName(dName);
            return 1;
        }
        return -1;
    }

    private function pairWith(res as BluetoothLowEnergy.ScanResult, byName as Boolean, verifyName as Boolean) as Void {
        stopScan();
        var c = _candidate;
        var sameCandidate = c != null && c.isSameDevice(res);
        if (!sameCandidate) {
            _nameFails = 0;
            _pairRetried = false;
        }
        _candidate = res;
        var proven = _proven;
        var isProven = proven != null && proven.isSameDevice(res);
        _byName = byName && !isProven;
        _verifyName = verifyName && !isProven;
        _enableDrops = 0;
        _sawHrService = false;
        _noRrPackets = 0;
        _emittedNoRrError = false;
        _candidateModel = HrvModels.MODEL_UNKNOWN;
        var name = scanDeviceName(res);
        if (name != null) {
            _deviceName = name;
            _candidateModel = bleModelFromName(name);
        } else if (!sameCandidate) {
            _deviceName = "BLE HRM";
        }
        var dev = null as BluetoothLowEnergy.Device?;
        try {
            dev = BluetoothLowEnergy.pairDevice(res);
        } catch (ex) {
            dev = null;
        }
        if (dev == null) {
            // pairDevice() returns null without throwing, most often for a
            // device still paired from a dropped link. On the first failure
            // for a candidate, clear the stale pairing and retry immediately
            // after the short pause; cool down only on a second consecutive
            // failure for the same candidate.
            if (bleShouldCooldownOnPairFailure(_pairRetried)) {
                addCooldown(res);
                _pairRetried = false;
            } else {
                _pairRetried = true;
            }
            _verifyName = false;
            _err = BLE_E_PAIR;
            unpairAll();
            _pauseT = 2;
            _phaseT = 0;
            return;
        }
        _pairRetried = false;
        _err = BLE_E_NONE;
        _device = dev;
        setPhase(BLE_CONNECT);
    }

    public function onConnectedStateChanged(device as BluetoothLowEnergy.Device, state as BluetoothLowEnergy.ConnectionState) as Void {
        if (!_running) {
            // A pairing that completed after stop(): release it so the strap
            // is not stranded on an orphaned handle.
            if (state == BluetoothLowEnergy.CONNECTION_STATE_CONNECTED) {
                try {
                    BluetoothLowEnergy.unpairDevice(device);
                } catch (ex) {
                }
            }
            return;
        }
        if (state == BluetoothLowEnergy.CONNECTION_STATE_CONNECTED) {
            // Compare the callback device, not the current link's state.
            var ours = device == _device;
            if ((_phase == BLE_CONNECT || _phase == BLE_RECONNECT) && ours) {
                _gattBusy = GATT_NONE;
                setPhase(BLE_ENABLE);
                if (_verifyName && _searchT >= BLE_VERIFY_S) {
                    giveUpDevice(false);
                    return;
                }
                if (_verifyName) {
                    var v = checkVerifiedName(device);
                    if (v < 0) {
                        giveUpDevice(false);
                        return;
                    }
                    if (v == 0) {
                        return;
                    }
                } else {
                    var gapName = bleCleanName(device.getName());
                    if (_proven == null && _preferredName.length() > 0 && gapName != null
                            && bleNameMatches(gapName, _preferredName) == BLE_MATCH_NONE) {
                        giveUpDevice(false);
                        return;
                    }
                    updateDeviceName(gapName);
                }
                enableHrNotifications();
            } else if (!ours) {
                // A late connection of a device we gave up on: release it.
                try {
                    BluetoothLowEnergy.unpairDevice(device);
                } catch (ex) {
                }
            }
            // A repeated CONNECTED while enabling or streaming changes nothing.
        } else if (state == BluetoothLowEnergy.CONNECTION_STATE_DISCONNECTED) {
            var cur = _device;
            // Not about a live link of ours: no device, or another device
            // (one unpaired on purpose) while ours is still connected.
            if (cur == null || (device != cur && cur.isConnected())) {
                return;
            }
            if (_phase == BLE_STREAM) {
                // The device stays paired: the system reconnects it by itself,
                // and tick() gives up after RECONNECT_S.
                _gattBusy = GATT_NONE;
                setPhase(BLE_RECONNECT);
                _contactLost = false;
                _listener.onBleDisconnected();
            } else if (_phase == BLE_ENABLE) {
                // Dropped before notifications were on: the listener was never
                // told it connected. Wait for the reconnection a few times,
                // then give the device up.
                _gattBusy = GATT_NONE;
                _enableDrops += 1;
                var dropAct = enableDropAction(_enableDrops, _sawHrService);
                if (dropAct == BLE_ACT_RECONNECT) {
                    setPhase(BLE_RECONNECT);
                } else {
                    _err = BLE_E_DROP;
                    giveUpDevice(dropAct == BLE_ACT_GIVE_UP_SKIP);
                }
            }
        }
    }

    private function enableHrNotifications() as Void {
        var dev = _device;
        if (dev == null || _gattBusy != GATT_NONE) {
            return;
        }
        var cccd = null as BluetoothLowEnergy.Descriptor?;
        try {
            var service = dev.getService(_hrsServiceUuid);
            if (service != null) {
                var hrChar = service.getCharacteristic(_hrmCharUuid);
                if (hrChar != null) {
                    cccd = hrChar.getDescriptor(BluetoothLowEnergy.cccdUuid());
                }
            }
        } catch (ex) {
            cccd = null;
        }
        if (cccd == null) {
            // tick() retries until ENABLE_S, then gives the device up.
            _err = BLE_E_SERVICE;
            return;
        }
        _sawHrService = true;
        // Failures must be consecutive to skip a device.
        _nameFails = 0;
        try {
            _gattBusy = GATT_WRITE;
            cccd.requestWrite([0x01, 0x00]b);
        } catch (ex) {
            _gattBusy = GATT_NONE;
            _err = BLE_E_WRITE;
        }
    }

    public function onDescriptorWrite(descriptor as BluetoothLowEnergy.Descriptor, status as BluetoothLowEnergy.Status) as Void {
        if (_gattBusy != GATT_WRITE
                || descriptor.getCharacteristic().getService().getDevice() != _device) {
            return;
        }
        _gattBusy = GATT_NONE;
        if (!_running || _phase != BLE_ENABLE) {
            return;
        }
        if (status == BluetoothLowEnergy.STATUS_SUCCESS) {
            setPhase(BLE_STREAM);
            _searchT = 0;
            _err = BLE_E_NONE;
            _quietT = 0;
            _nameFails = 0;
            _enableDrops = 0;
            _verifyName = false;
            _resubscribed = false;
            _noRrPackets = 0;
            _emittedNoRrError = false;
            var dev = _device;
            if (dev != null) {
                updateDeviceName(bleCleanName(dev.getName()));
            }
            _listener.onBleConnected(_deviceName);
        } else {
            // tick() writes again until ENABLE_S.
            _err = BLE_E_WRITE;
        }
    }

    public function onCharacteristicChanged(characteristic as BluetoothLowEnergy.Characteristic, value as Lang.ByteArray) as Void {
        if (!_running || _phase != BLE_STREAM) {
            return;
        }
        if (!characteristic.getUuid().equals(_hrmCharUuid) || value.size() < 2
                || characteristic.getService().getDevice() != _device) {
            return;
        }
        _quietT = 0;
        _resubscribed = false;
        parseHeartRateMeasurement(value);
    }

    // Drops the current device and scans again. `skip`: a device picked by a
    // heart-rate-sensor name that never streamed is not tried again this
    // session (only with the profile registered, so a missing service is the
    // device's fault). A proven strap (already streamed this session) is exempt
    // from skip and cooldown; all other given-up candidates enter a temporary
    // cooldown so nearby straps can connect before retrying.
    private function giveUpDevice(skip as Boolean) as Void {
        _contactLost = false;
        _noRrPackets = 0;
        _emittedNoRrError = false;
        var c = _candidate;
        if (c != null) {
            var proven = _proven;
            var isProven = proven != null && proven.isSameDevice(c);
            var action = bleGiveUpAction(isProven, skip, _byName, _profile == 2);
            if (isProven) {
                _pauseT = 2;
            }
            if (action == BLE_GIVEUP_SKIP) {
                addSkip(c);
            } else if (action == BLE_GIVEUP_COOLDOWN) {
                addCooldown(c);
            }
        }
        _verifyName = false;
        dropDevice();
        beginScan();
    }

    // Nothing but the CCCD write uses GATT here; kept for parity with
    // TrueAlpha1, where a stalled battery read is abandoned.
    private function freeGattForResubscribe() as Void {
    }

    private function dropDevice() as Void {
        var d = _device;
        _device = null;
        _gattBusy = GATT_NONE;
        _noRrPackets = 0;
        _emittedNoRrError = false;
        if (d != null) {
            try {
                BluetoothLowEnergy.unpairDevice(d);
            } catch (ex) {
            }
        }
    }

    private function unpairAll() as Void {
        // Collected first, then unpaired, so the iterator is not walked while
        // the list changes. An app has at most a few pairings; extra rounds
        // pick up any beyond the buffer.
        for (var round = 0; round < 3; round++) {
            var found = new Array<BluetoothLowEnergy.Device?>[4];
            var n = 0;
            try {
                var it = BluetoothLowEnergy.getPairedDevices();
                var d = it.next() as BluetoothLowEnergy.Device?;
                while (d != null && n < found.size()) {
                    found[n] = d;
                    n += 1;
                    d = it.next() as BluetoothLowEnergy.Device?;
                }
            } catch (ex) {
            }
            for (var i = 0; i < n; i++) {
                try {
                    BluetoothLowEnergy.unpairDevice(found[i] as BluetoothLowEnergy.Device);
                } catch (ex) {
                }
            }
            if (n < found.size()) {
                break;
            }
        }
        _device = null;
        _gattBusy = GATT_NONE;
    }

    private function isSkipped(res as BluetoothLowEnergy.ScanResult) as Boolean {
        for (var i = 0; i < SKIP_MAX; i++) {
            var s = _skip[i];
            if (s != null && s.isSameDevice(res)) {
                return true;
            }
        }
        return false;
    }

    private function addSkip(res as BluetoothLowEnergy.ScanResult) as Void {
        if (isSkipped(res)) {
            return;
        }
        // Ring buffer: the oldest entry goes first.
        _skip[_skipNext] = res;
        _skipNext = nextSkipIndex(_skipNext);
    }

    private function isCooledDown(res as BluetoothLowEnergy.ScanResult) as Boolean {
        for (var i = 0; i < COOLDOWN_MAX; i++) {
            var s = _cooldown[i];
            if (s != null && _cooldownT[i] > 0 && s.isSameDevice(res)) {
                return true;
            }
        }
        return false;
    }

    private function addCooldown(res as BluetoothLowEnergy.ScanResult) as Void {
        var empty = -1;
        for (var i = 0; i < COOLDOWN_MAX; i++) {
            var s = _cooldown[i];
            if (s != null && s.isSameDevice(res)) {
                _cooldownT[i] = BLE_COOLDOWN_S;
                return;
            }
            if (s == null && empty < 0) {
                empty = i;
            }
        }
        var slot = (empty >= 0) ? empty : _cooldownNext;
        _cooldown[slot] = res;
        _cooldownT[slot] = BLE_COOLDOWN_S;
        if (empty < 0) {
            _cooldownNext = (_cooldownNext + 1) % COOLDOWN_MAX;
        }
    }

    private function clearCooldown(res as BluetoothLowEnergy.ScanResult) as Void {
        for (var i = 0; i < COOLDOWN_MAX; i++) {
            var s = _cooldown[i];
            if (s != null && s.isSameDevice(res)) {
                _cooldown[i] = null;
                _cooldownT[i] = 0;
            }
        }
    }

    private function tickCooldowns() as Void {
        for (var i = 0; i < COOLDOWN_MAX; i++) {
            if (_cooldownT[i] > 0) {
                _cooldownT[i] = bleTickCooldown(_cooldownT[i]);
                if (_cooldownT[i] == 0) {
                    _cooldown[i] = null;
                }
            }
        }
    }

    private function advertisesHeartRate(res as BluetoothLowEnergy.ScanResult) as Boolean {
        var uuids = res.getServiceUuids();
        var u = uuids.next() as BluetoothLowEnergy.Uuid?;
        while (u != null) {
            if (u.equals(_hrsServiceUuid)) {
                return true;
            }
            u = uuids.next() as BluetoothLowEnergy.Uuid?;
        }
        return bleRawHasHrService(res.getRawData());
    }


    public function parseHeartRateMeasurement(bytes as Lang.ByteArray) as Void {
        if (bytes.size() < 2) {
            return;
        }
        var idx = 0;
        var flags = bytes[idx];
        idx += 1;

        var contactLost = (flags & 0x06) == 0x04;
        if (contactLost) {
            if (!_contactLost) {
                _contactLost = true;
                _listener.onBleContactChanged(true);
            }
            return;
        }
        var hr16 = (flags & 0x01) != 0;
        var energyPresent = (flags & 0x08) != 0;
        var rrPresent = (flags & 0x10) != 0;

        var hrBpm = 0;
        if (hr16) {
            if (idx + 1 >= bytes.size()) {
                return;
            }
            hrBpm = bytes[idx] | (bytes[idx + 1] << 8);
            idx += 2;
        } else {
            if (idx >= bytes.size()) {
                return;
            }
            hrBpm = bytes[idx];
            idx += 1;
        }

        if (energyPresent) {
            idx += 2;
        }

        if (idx > bytes.size()) {
            return;
        }
        if (_contactLost) {
            _contactLost = false;
            _listener.onBleContactChanged(false);
        }

        if (!rrPresent || idx + 1 >= bytes.size()) {
            var proven = _proven;
            var c = _candidate;
            if (proven != null && c != null && proven.isSameDevice(c)) {
                return;
            }
            _noRrPackets += 1;
            if (shouldEmitNoRrError(_noRrPackets, _emittedNoRrError)) {
                _emittedNoRrError = true;
                _listener.onBleNoRrIntervals(_deviceName);
            }
            return;
        }

        _noRrPackets = 0;
        _emittedNoRrError = false;

        while (idx + 1 < bytes.size()) {
            var rawRr = bytes[idx] | (bytes[idx + 1] << 8);
            idx += 2;
            var rrMs = (rawRr.toFloat() * 1000.0f) / 1024.0f;
            if (_proven == null && HrvCalculator.isValidRr(rrMs)) {
                var c = _candidate;
                if (c != null) {
                    _proven = c;
                    _byName = false;
                    clearCooldown(c);
                }
            }
            _listener.onBleBeat(hrBpm, rrMs);
        }
    }
}
