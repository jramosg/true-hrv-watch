import Toybox.BluetoothLowEnergy;
import Toybox.Lang;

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

// Names of heart rate sensors that may leave the HR service out of the packet
// that carries their name. A device picked by name is only kept if it turns
// out to have the HR service once connected.
const BLE_HR_NAMES = ["RHYTHM", "TICKR", "HRM", "HEART", "POLAR H"];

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
    // strap and devices that advertise the HR service are never skipped.
    private const SKIP_MAX = 8;
    // Consecutive packets lacking RR intervals before aborting BLE.
    private const NO_RR_PACKETS_MAX = 15;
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
        hasPreferred as Boolean,
        hasNamed as Boolean,
        phaseT as Number
    ) as Number {
        if (hasHrBest) {
            return BLE_PICK_HR;
        }
        if (hasPreferred) {
            return BLE_PICK_PREFERRED;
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
    // Failed attempts on the current candidate: connect timeouts, and
    // enable timeouts or reconnect timeouts without the HR service found.
    private var _nameFails as Number = 0;
    // The HR characteristic's CCCD was found on the current device.
    private var _sawHrService as Boolean = false;
    // The quiet link was already re-subscribed once.
    private var _resubscribed as Boolean = false;
    private var _enableDrops as Number = 0;
    private var _skip as Array<BluetoothLowEnergy.ScanResult?> = new Array<BluetoothLowEnergy.ScanResult?>[SKIP_MAX];
    private var _skipNext as Number = 0;
    private var _phase as Number = BLE_IDLE;
    private var _phaseT as Number = 0;
    private var _quietT as Number = 0;
    private var _pauseT as Number = 0;
    private var _profileTries as Number = 0;
    // The last registration attempt threw at once (it may already exist)
    // rather than being refused in onProfileRegister.
    private var _profileThrew as Boolean = false;
    private var _preferredName as String = "";
    private var _deviceName as String = "BLE HRM";
    private var _noRrPackets as Number = 0;
    private var _emittedNoRrError as Boolean = false;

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
            return false;
        }
        _preferredName = preferredName;
        _deviceName = "BLE HRM";
        _scanning = false;
        _gattBusy = GATT_NONE;
        _device = null;
        _candidate = null;
        _proven = null;
        _byName = false;
        _nameFails = 0;
        _sawHrService = false;
        _resubscribed = false;
        _enableDrops = 0;
        for (var i = 0; i < SKIP_MAX; i++) {
            _skip[i] = null;
        }
        _skipNext = 0;
        _quietT = 0;
        _pauseT = 0;
        _profileTries = 0;
        _profileThrew = false;
        _noRrPackets = 0;
        _emittedNoRrError = false;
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
        _phase = BLE_IDLE;
        // Release the kept ScanResults (heap on the 128 KB watches).
        _candidate = null;
        _proven = null;
        for (var i = 0; i < SKIP_MAX; i++) {
            _skip[i] = null;
        }
    }

    public function getDeviceLabel() as String {
        return _deviceName;
    }

    public function getPhase() as Number {
        return _phase;
    }

    // Once a second while a measurement runs.
    public function tick() as Void {
        if (!_running) {
            return;
        }
        _phaseT += 1;
        if (_pauseT > 0) {
            _pauseT -= 1;
        }
        if (_phase == BLE_IDLE) {
            tickProfile();
            return;
        }
        if (_phase == BLE_STREAM) {
            _quietT += 1;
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
                _nameFails += 1;
            } else if (_phase == BLE_ENABLE && !_sawHrService) {
                _nameFails += 1;
            } else if (_phase == BLE_RECONNECT && !_sawHrService && _enableDrops > 0) {
                _nameFails += 1;
            }
            giveUpDevice(act == BLE_ACT_GIVE_UP_SKIP);
        } else if (act == BLE_ACT_DROP_QUIET) {
            dropDevice();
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
        }
    }

    public function onProfileRegister(uuid as BluetoothLowEnergy.Uuid, status as BluetoothLowEnergy.Status) as Void {
        if (!uuid.equals(_hrsServiceUuid) || _profile == 2) {
            return;
        }
        if (status == BluetoothLowEnergy.STATUS_SUCCESS) {
            _profile = 2;
            if (_running && _phase == BLE_IDLE) {
                beginScan();
            }
        } else {
            _profile = 0;
            _profileThrew = false;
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
            if (_scanning && _phase != BLE_SCAN) {
                stopScan();
            }
        } else if (_phase == BLE_SCAN) {
            _scanning = false;
        }
    }

    public function onScanResults(scanResults as BluetoothLowEnergy.Iterator) as Void {
        if (!_running || _phase != BLE_SCAN || _pauseT > 0) {
            return;
        }

        // Best device that advertises the HR service (the saved strap wins),
        // else the saved strap by name, else, after a grace period, the
        // strongest device with a heart-rate-sensor name not given up on.
        var hrBest = null as BluetoothLowEnergy.ScanResult?;
        var hrRssi = -999;
        var preferred = null as BluetoothLowEnergy.ScanResult?;
        var named = null as BluetoothLowEnergy.ScanResult?;
        var namedRssi = -999;
        var hasPreferred = _preferredName.length() > 0;

        var res = scanResults.next() as BluetoothLowEnergy.ScanResult?;
        while (res != null) {
            var devName = res.getDeviceName();
            var isPreferred = hasPreferred && devName != null && devName.equals(_preferredName);
            var rssi = res.getRssi();
            if (advertisesHeartRate(res)) {
                if (isPreferred) {
                    hrBest = res;
                    hrRssi = 999;
                } else if (hrBest == null || rssi > hrRssi) {
                    hrBest = res;
                    hrRssi = rssi;
                }
            } else if (isPreferred) {
                preferred = res;
            } else if (bleLooksLikeHrName(devName) && (named == null || rssi > namedRssi)
                    && !isSkipped(res)) {
                named = res;
                namedRssi = rssi;
            }
            res = scanResults.next() as BluetoothLowEnergy.ScanResult?;
        }

        var pick = pickScanCandidate(hrBest != null, preferred != null, named != null, _phaseT);
        if (pick == BLE_PICK_HR && hrBest != null) {
            pairWith(hrBest, false);
        } else if (pick == BLE_PICK_PREFERRED && preferred != null) {
            pairWith(preferred, false);
        } else if (pick == BLE_PICK_NAMED && named != null) {
            pairWith(named, true);
        }
    }

    private function pairWith(res as BluetoothLowEnergy.ScanResult, byName as Boolean) as Void {
        stopScan();
        var c = _candidate;
        if (c == null || !c.isSameDevice(res)) {
            _nameFails = 0;
        }
        _candidate = res;
        var proven = _proven;
        _byName = byName && (proven == null || !proven.isSameDevice(res));
        _enableDrops = 0;
        _sawHrService = false;
        var name = res.getDeviceName();
        _deviceName = (name != null && name.length() > 0) ? name : "BLE HRM";
        var dev = null as BluetoothLowEnergy.Device?;
        try {
            dev = BluetoothLowEnergy.pairDevice(res);
        } catch (ex) {
            dev = null;
        }
        if (dev == null) {
            // pairDevice() returns null without throwing, most often for a
            // device still paired from a dropped link. Clear the pairings;
            // tick() scans again after two seconds.
            unpairAll();
            _pauseT = 2;
            _phaseT = 0;
            return;
        }
        _device = dev;
        setPhase(BLE_CONNECT);
    }

    public function onConnectedStateChanged(device as BluetoothLowEnergy.Device, state as BluetoothLowEnergy.ConnectionState) as Void {
        if (!_running) {
            return;
        }
        if (state == BluetoothLowEnergy.CONNECTION_STATE_CONNECTED) {
            // Only the device we paired, while we wait for it. A different
            // handle counts as ours only if our device now reports itself
            // connected (the same strap under a new object); otherwise it is
            // a late connection of a device we gave up on.
            var cur = _device;
            var ours = cur != null && (device == cur || cur.isConnected());
            if ((_phase == BLE_CONNECT || _phase == BLE_RECONNECT) && ours) {
                _device = device;
                _gattBusy = GATT_NONE;
                var dName = device.getName();
                if (dName != null && dName.length() > 0) {
                    _deviceName = dName;
                }
                setPhase(BLE_ENABLE);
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
        }
    }

    public function onDescriptorWrite(descriptor as BluetoothLowEnergy.Descriptor, status as BluetoothLowEnergy.Status) as Void {
        if (_gattBusy != GATT_WRITE) {
            return;
        }
        _gattBusy = GATT_NONE;
        if (!_running || _phase != BLE_ENABLE) {
            return;
        }
        if (status == BluetoothLowEnergy.STATUS_SUCCESS) {
            setPhase(BLE_STREAM);
            _quietT = 0;
            _nameFails = 0;
            _enableDrops = 0;
            // Proven: never skipped from now on.
            _byName = false;
            _proven = _candidate;
            _resubscribed = false;
            _listener.onBleConnected(_deviceName);
        }
        // Otherwise tick() writes again until ENABLE_S.
    }

    public function onCharacteristicChanged(characteristic as BluetoothLowEnergy.Characteristic, value as Lang.ByteArray) as Void {
        if (!_running || _phase != BLE_STREAM) {
            return;
        }
        if (!characteristic.getUuid().equals(_hrmCharUuid) || value.size() < 2) {
            return;
        }
        _quietT = 0;
        _resubscribed = false;
        parseHeartRateMeasurement(value);
    }

    // Drops the current device and scans again. `skip`: a device picked by a
    // heart-rate-sensor name that never streamed is not tried again this
    // session (only with the profile registered, so a missing service is the
    // device's fault).
    private function giveUpDevice(skip as Boolean) as Void {
        var c = _candidate;
        if (shouldSkipDevice(skip, _byName, _profile, c != null) && c != null) {
            addSkip(c);
        }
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


    private function parseHeartRateMeasurement(bytes as Lang.ByteArray) as Void {
        var idx = 0;
        var flags = bytes[idx];
        idx += 1;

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

        if (!rrPresent || idx + 1 >= bytes.size()) {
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
            _listener.onBleBeat(hrBpm, rrMs);
        }
    }
}
