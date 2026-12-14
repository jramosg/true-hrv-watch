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

// Last failure, for the test build's status line.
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

// Names of heart rate sensors that may leave the HR service out of the packet
// that carries their name. A device picked by name is only kept if it turns
// out to have the HR service once connected.
function bleLooksLikeHrName(name as String?) as Boolean {
    if (name == null) {
        return false;
    }
    var up = name.toUpper();
    var keys = ["RHYTHM", "TICKR", "HRM", "HEART", "POLAR H"];
    for (var k = 0; k < keys.size(); k++) {
        if (up.find(keys[k]) != null) {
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
    private const QUIET_S = 10;
    // A device that only matches by name waits this long for a device that
    // advertises the HR service.
    private const NAME_GRACE_S = 4;
    private const PROFILE_TRIES = 3;
    // Devices given up on this session (no HR service, never connected). No
    // address is exposed, so ScanResults are kept; capped for the 128 KB
    // watches.
    private const SKIP_MAX = 8;

    private var _hrsServiceUuid as BluetoothLowEnergy.Uuid;
    private var _hrmCharUuid as BluetoothLowEnergy.Uuid;
    private var _listener as SensorManager;

    private var _running as Boolean = false;
    private var _scanning as Boolean = false;
    private var _gattBusy as Boolean = false;
    private var _device as BluetoothLowEnergy.Device? = null;
    private var _candidate as BluetoothLowEnergy.ScanResult? = null;
    private var _byName as Boolean = false;
    // A connected device was unpaired on purpose: its DISCONNECTED may still
    // arrive and must not tear down the next one.
    private var _ignoreDrop as Boolean = false;
    private var _skip as Array<BluetoothLowEnergy.ScanResult?> = new Array<BluetoothLowEnergy.ScanResult?>[SKIP_MAX];
    private var _skipNext as Number = 0;
    private var _phase as Number = BLE_IDLE;
    private var _phaseT as Number = 0;
    private var _quietT as Number = 0;
    private var _pauseT as Number = 0;
    private var _profileTries as Number = 0;
    private var _preferredName as String = "";
    private var _deviceName as String = "BLE HRM";
    private var _noRrPackets as Number = 0;
    private var _emittedNoRrError as Boolean = false;
    // For the test build's status line.
    private var _seen as Number = 0;
    private var _seenHr as Number = 0;
    private var _drops as Number = 0;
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
            return false;
        }
        _preferredName = preferredName;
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
        stopScan();
        dropDevice();
        _phase = BLE_IDLE;
    }

    public function getDeviceLabel() as String {
        return _deviceName;
    }

    public function getPhase() as Number {
        return _phase;
    }

    (:bletest)
    public function getDiag() as String {
        return "P" + _phase + " adv" + _seen + " hr" + _seenHr + " drop" + _drops
            + " e" + _err + ((_profile == 2) ? "" : (" reg" + _profile));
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
            if (_profile == 2) {
                beginScan();
            } else if (_phaseT >= 3) {
                if (_profileTries < PROFILE_TRIES) {
                    registerHrProfile();
                } else {
                    // Last resort, what 1.1.1 did: scan anyway.
                    beginScan();
                }
            }
        } else if (_phase == BLE_SCAN) {
            if (!_scanning && _phaseT % 2 == 0) {
                requestScan();
            }
        } else if (_phase == BLE_CONNECT) {
            if (_phaseT >= CONNECT_S) {
                _err = BLE_E_CONNECT;
                giveUpDevice();
            }
        } else if (_phase == BLE_ENABLE) {
            if (_phaseT >= ENABLE_S) {
                giveUpDevice();
            } else if (!_gattBusy) {
                enableHrNotifications();
            }
        } else if (_phase == BLE_STREAM) {
            _quietT += 1;
            if (_quietT >= QUIET_S) {
                _err = BLE_E_DROP;
                _drops += 1;
                dropDevice();
                beginScan();
                _listener.onBleDisconnected();
            }
        } else if (_phase == BLE_RECONNECT) {
            if (_phaseT >= RECONNECT_S) {
                _err = BLE_E_DROP;
                dropDevice();
                beginScan();
            }
        }
    }

    private function setPhase(phase as Number) as Void {
        _phase = phase;
        _phaseT = 0;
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
        } catch (ex) {
            // Not registered: tick() tries again, then scans anyway.
            _profile = 0;
            _err = BLE_E_PROFILE;
        }
    }

    public function onProfileRegister(uuid as BluetoothLowEnergy.Uuid, status as BluetoothLowEnergy.Status) as Void {
        if (!uuid.equals(_hrsServiceUuid)) {
            return;
        }
        if (status == BluetoothLowEnergy.STATUS_SUCCESS) {
            _profile = 2;
            if (_running && _phase == BLE_IDLE) {
                beginScan();
            }
        } else {
            _profile = 0;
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
        requestScan();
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

    // setScanState() answers here. A refused or stopped scan clears _scanning,
    // so tick() asks again while the phase is still BLE_SCAN.
    public function onScanStateChange(scanState as BluetoothLowEnergy.ScanState, status as BluetoothLowEnergy.Status) as Void {
        if (status != BluetoothLowEnergy.STATUS_SUCCESS) {
            _scanning = false;
            _err = BLE_E_SCAN;
        } else if (scanState == BluetoothLowEnergy.SCAN_STATE_OFF) {
            _scanning = false;
        }
    }

    public function onScanResults(scanResults as BluetoothLowEnergy.Iterator) as Void {
        if (!_running || _phase != BLE_SCAN || _pauseT > 0) {
            return;
        }

        // Best device that advertises the HR service (the saved strap wins),
        // else the saved strap by name, else, after a grace period, the
        // strongest device with a heart-rate-sensor name.
        var hrBest = null as BluetoothLowEnergy.ScanResult?;
        var hrRssi = -999;
        var preferred = null as BluetoothLowEnergy.ScanResult?;
        var named = null as BluetoothLowEnergy.ScanResult?;
        var namedRssi = -999;
        var hasPreferred = _preferredName.length() > 0;

        var res = scanResults.next() as BluetoothLowEnergy.ScanResult?;
        while (res != null) {
            _seen += 1;
            if (!isSkipped(res)) {
                var devName = res.getDeviceName();
                var isPreferred = hasPreferred && devName != null && devName.equals(_preferredName);
                var rssi = res.getRssi();
                if (advertisesHeartRate(res)) {
                    _seenHr += 1;
                    if (isPreferred) {
                        hrBest = res;
                        hrRssi = 999;
                    } else if (hrBest == null || rssi > hrRssi) {
                        hrBest = res;
                        hrRssi = rssi;
                    }
                } else if (isPreferred) {
                    preferred = res;
                } else if (bleLooksLikeHrName(devName) && (named == null || rssi > namedRssi)) {
                    named = res;
                    namedRssi = rssi;
                }
            }
            res = scanResults.next() as BluetoothLowEnergy.ScanResult?;
        }

        if (hrBest != null) {
            pairWith(hrBest, false);
        } else if (preferred != null) {
            pairWith(preferred, true);
        } else if (named != null && _phaseT >= NAME_GRACE_S) {
            pairWith(named, true);
        }
    }

    private function pairWith(res as BluetoothLowEnergy.ScanResult, byName as Boolean) as Void {
        stopScan();
        _candidate = res;
        _byName = byName;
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
            // device still paired from a dropped link. Clear the pairings,
            // wait two seconds and scan again.
            _err = BLE_E_PAIR;
            unpairAll();
            _pauseT = 2;
            requestScan();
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
            if (_phase == BLE_SCAN) {
                stopScan();
            }
            _device = device;
            _gattBusy = false;
            var dName = device.getName();
            if (dName != null && dName.length() > 0) {
                _deviceName = dName;
            }
            setPhase(BLE_ENABLE);
            enableHrNotifications();
        } else if (state == BluetoothLowEnergy.CONNECTION_STATE_DISCONNECTED) {
            if (_ignoreDrop && device != _device) {
                _ignoreDrop = false;
                return;
            }
            _ignoreDrop = false;
            // Only a live link of ours needs handling. The device stays paired:
            // the system reconnects it by itself, and tick() gives up after
            // RECONNECT_S.
            if (_phase != BLE_ENABLE && _phase != BLE_STREAM) {
                return;
            }
            _gattBusy = false;
            _drops += 1;
            setPhase(BLE_RECONNECT);
            _listener.onBleDisconnected();
        }
    }

    private function enableHrNotifications() as Void {
        var dev = _device;
        if (dev == null || _gattBusy) {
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
        try {
            _gattBusy = true;
            cccd.requestWrite([0x01, 0x00]b);
        } catch (ex) {
            _gattBusy = false;
            _err = BLE_E_WRITE;
        }
    }

    public function onDescriptorWrite(descriptor as BluetoothLowEnergy.Descriptor, status as BluetoothLowEnergy.Status) as Void {
        _gattBusy = false;
        if (!_running || _phase != BLE_ENABLE) {
            return;
        }
        if (status == BluetoothLowEnergy.STATUS_SUCCESS) {
            setPhase(BLE_STREAM);
            _quietT = 0;
            _listener.onBleConnected(_deviceName);
        } else {
            // tick() writes again until ENABLE_S.
            _err = BLE_E_WRITE;
        }
    }

    public function onCharacteristicChanged(characteristic as BluetoothLowEnergy.Characteristic, value as Lang.ByteArray) as Void {
        if (!_running) {
            return;
        }
        if (!characteristic.getUuid().equals(_hrmCharUuid) || value.size() < 2) {
            return;
        }
        _quietT = 0;
        parseHeartRateMeasurement(value);
    }

    // Drops the current device and scans again. A device that was picked by
    // name and has no HR service, or never connected, is skipped for the rest
    // of the session; one that advertises the HR service never is.
    private function giveUpDevice() as Void {
        var c = _candidate;
        if (_byName && c != null && (_err == BLE_E_SERVICE || _err == BLE_E_CONNECT)) {
            addSkip(c);
        }
        dropDevice();
        beginScan();
    }

    private function dropDevice() as Void {
        var d = _device;
        if (d != null) {
            try {
                if (d.isConnected()) {
                    _ignoreDrop = true;
                }
                BluetoothLowEnergy.unpairDevice(d);
            } catch (ex) {
            }
        }
        _device = null;
        _gattBusy = false;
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
                for (var i = 0; i < n; i++) {
                    var f = found[i] as BluetoothLowEnergy.Device;
                    if (f.isConnected()) {
                        _ignoreDrop = true;
                    }
                    BluetoothLowEnergy.unpairDevice(f);
                }
            } catch (ex) {
                n = 0;
            }
            if (n < found.size()) {
                break;
            }
        }
        _device = null;
        _gattBusy = false;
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
        _skipNext = (_skipNext + 1) % SKIP_MAX;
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
            if (_noRrPackets >= 15 && !_emittedNoRrError) {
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
