import Toybox.Lang;

class SensorManager {
    const STATUS_IDLE = 0;
    const STATUS_SEARCHING = 1;
    const STATUS_CONNECTED = 2;
    const STATUS_ERROR_NO_RR = 3;
    const STATUS_ERROR_RADIO = 4;

    // Seconds an ANT+ search for the saved strap runs before it is widened to
    // any ANT+ heart rate strap: a little over one low-priority search (25 s).
    private const ANT_PIN_S = 30;
    private const BLE_PIN_S = 30;
    private const MAINTAIN_EVERY_S = 10;
    private const BLE_NO_RR_COOLDOWN_S = 15;
    private const BLE_NO_RR_MAX_COOLDOWN_S = 60;

    private var _ant as AntHrmReceiver?;
    private var _ble as BleHrmReceiver?;
    private var _watch as WatchSensorReceiver?;
    private var _delegate as MeasureView?;

    private var _lockedSource as String = "";
    private var _sensorLabel as String = "";
    private var _status as Number = STATUS_IDLE;
    private var _running as Boolean = false;
    private var _mode as Number = HrvModels.SENSOR_AUTO;
    private var _ticks as Number = 0;
    private var _bleNoRrCooldownS as Number = 0;
    private var _bleNoRrCount as Number = 0;
    private var _bleGapOpen as Boolean = false;
    private var _savedBleName as String = "";
    private var _rememberSensor as Boolean = true;
    // ANT+ device number searched for: the saved strap, or 0 for any strap.
    private var _antId as Number = 0;
    private var _antPinT as Number = 0;
    private var _antPinReady as Boolean = false;
    // BLE strap name searched for: the saved strap, or "" for any strap.
    private var _bleName as String = "";
    private var _blePinT as Number = 0;
    private var _blePinReady as Boolean = false;
    private var _lastAntErr as Number = ANT_E_NONE;
    private var _lastBleErr as Number = BLE_E_NONE;

    public function initialize(delegate as MeasureView) {
        _delegate = delegate;
    }

    public function disableRememberingSensor() as Void {
        _rememberSensor = false;
    }

    public function start(mode as Number) as Void {
        stop();
        _lockedSource = "";
        _sensorLabel = "";
        _status = STATUS_SEARCHING;
        _running = true;
        _mode = mode;
        _ticks = 0;
        _bleNoRrCooldownS = 0;
        _bleNoRrCount = 0;
        _bleGapOpen = false;
        _savedBleName = "";
        _lastAntErr = ANT_E_NONE;
        _lastBleErr = BLE_E_NONE;
        if (mode != HrvModels.SENSOR_WATCH && !_antPinReady) {
            _antId = AppConfig.getPreferredAntId();
            _antPinT = 0;
            _antPinReady = true;
        }
        if (mode != HrvModels.SENSOR_WATCH && !_blePinReady) {
            _bleName = AppConfig.getPreferredBleName();
            _blePinT = 0;
            _blePinReady = true;
        }

        if (mode == HrvModels.SENSOR_WATCH) {
            _sensorLabel = HrvModels.SRC_WATCH;
            var w = new WatchSensorReceiver(self);
            _watch = w;
            if (!w.start()) {
                _watch = null;
                _status = STATUS_ERROR_NO_RR;
            }
        } else {
            openReceivers();
        }
        notifyStatus();
    }

    public function getWatchReceiver() as WatchSensorReceiver? {
        return _watch;
    }

    public function ensureSearching(mode as Number) as Void {
        if (!_running || _mode == HrvModels.SENSOR_WATCH || _lockedSource.length() > 0) {
            return;
        }
        _mode = mode;
        openReceivers();
    }

    // Starts the receivers that should run and are not running. Once locked,
    // only the locked receiver is revived.
    private function openReceivers() as Void {
        if (!_running) {
            return;
        }
        var useAnt = (_mode == HrvModels.SENSOR_AUTO || _mode == HrvModels.SENSOR_ANT);
        var useBle = (_mode == HrvModels.SENSOR_AUTO || _mode == HrvModels.SENSOR_BLE);

        if (useAnt && (_lockedSource.length() == 0 || _lockedSource.equals(HrvModels.SRC_ANT))) {
            var a = _ant;
            if (a == null || !a.isRunning()) {
                if (a != null) {
                    var aErr = a.getLastError();
                    if (aErr != ANT_E_NONE) {
                        _lastAntErr = aErr;
                    }
                    a.stop();
                    _ant = null;
                }
                startAnt();
            }
        }
        if (useBle && _bleNoRrCooldownS <= 0 && (_lockedSource.length() == 0 || _lockedSource.equals(HrvModels.SRC_BLE))) {
            var b = _ble;
            if (b == null || !b.isRunning()) {
                if (b != null) {
                    var bErr = b.getLastError();
                    if (bErr != BLE_E_NONE) {
                        _lastBleErr = bErr;
                    }
                    b.stop();
                    _ble = null;
                }
                startBle();
            }
        }

        if (_lockedSource.length() == 0 && _status != STATUS_ERROR_NO_RR) {
            if (!isAntActive() && !isBleActive()) {
                if (_status != STATUS_ERROR_RADIO) {
                    _status = STATUS_ERROR_RADIO;
                    notifyStatus();
                }
            } else if (_status == STATUS_ERROR_RADIO) {
                _status = STATUS_SEARCHING;
                notifyStatus();
            }
        }
    }

    public function stop() as Void {
        _running = false;
        _status = STATUS_IDLE;
        var a = _ant;
        if (a != null) {
            a.stop();
            _ant = null;
        }
        var b = _ble;
        if (b != null) {
            b.stop();
            _ble = null;
        }
        var w = _watch;
        if (w != null) {
            w.stop();
            _watch = null;
        }
    }

    // Ends this manager for good: stops the radios and drops the view.
    // MeasureView and SensorManager reference each other, and Monkey C's
    // reference counting never frees such a cycle, so the owner must break
    // it when the measurement ends or is cancelled.
    public function dispose() as Void {
        stop();
        _delegate = null;
    }

    public function getStatus() as Number {
        return _status;
    }

    public function getLockedSource() as String {
        return _lockedSource;
    }

    public function getSensorLabel() as String {
        return _sensorLabel;
    }

    public function isAntActive() as Boolean {
        var a = _ant;
        return a != null && a.isRunning();
    }

    public function isBleActive() as Boolean {
        var b = _ble;
        return b != null && b.isRunning();
    }

    public function getLastBleError() as Number {
        var b = _ble;
        if (b != null) {
            return b.getLastError();
        }
        return _lastBleErr;
    }

    public function getLastAntError() as Number {
        var a = _ant;
        if (a != null) {
            return a.getLastError();
        }
        return _lastAntErr;
    }

    public function getPinnedAntId() as Number {
        return _antId;
    }

    public function getAntPinRemainingSec() as Number {
        if (_antId <= 0 || !isAntActive() || _antPinT >= ANT_PIN_S) {
            return 0;
        }
        return ANT_PIN_S - _antPinT;
    }

    public function getPinnedBleName() as String {
        return _bleName;
    }

    public function getBlePinRemainingSec() as Number {
        if (_bleName.length() == 0 || !isBleActive() || _blePinT >= BLE_PIN_S) {
            return 0;
        }
        return BLE_PIN_S - _blePinT;
    }

    // Once a second while measuring: the BLE receiver's watchdog, periodic
    // revival of dead receivers (including after lock), and the time limits
    // of ANT+ and BLE searches pinned to saved straps.
    public function tick() as Void {
        if (!_running) {
            return;
        }
        if (_mode == HrvModels.SENSOR_WATCH) {
            var w = _watch;
            if (w != null) { w.tick(); }
            return;
        }
        _ticks += 1;
        if (_bleNoRrCooldownS > 0) {
            _bleNoRrCooldownS -= 1;
            if (_bleNoRrCooldownS == 0 && _status == STATUS_ERROR_NO_RR) {
                _status = STATUS_SEARCHING;
                _sensorLabel = "";
                notifyStatus();
            }
        }
        var b = _ble;
        if (b != null) {
            b.tick();
        }
        if (_ticks % MAINTAIN_EVERY_S == 0) {
            openReceivers();
        }
        widenAntSearch();
        widenBleSearch();
    }

    // A saved ANT+ device number pins the search to that one strap, so a new
    // or replaced strap was never found until the user chose "Forget Paired
    // Sensor". When the saved strap has not answered for ANT_PIN_S seconds,
    // search for any ANT+ heart rate strap instead; the one that connects
    // becomes the saved strap. A new receiver is opened rather than changing
    // the device number of the open channel.
    private function widenAntSearch() as Void {
        var a = _ant;
        if (!_running || _antId == 0 || a == null || a.isConnected()
                || _lockedSource.length() > 0) {
            return;
        }
        _antPinT += 1;
        if (_antPinT < ANT_PIN_S) {
            return;
        }
        _antId = 0;
        a.stop();
        _ant = null;
        startAnt();
    }

    // A saved BLE strap name pins scanning to that strap, so a replaced strap
    // would stall on Searching Strap until the user chose "Forget Paired
    // Sensor". When the saved strap has not streamed for BLE_PIN_S seconds,
    // widen BLE scanning to any HR-advertising strap without clearing AppConfig
    // until a new strap delivers valid RR intervals.
    private function widenBleSearch() as Void {
        var b = _ble;
        if (!_running || _bleName.length() == 0 || b == null || !b.isRunning()
                || b.getPhase() == BLE_STREAM || _lockedSource.length() > 0) {
            return;
        }
        _blePinT += 1;
        if (_blePinT < BLE_PIN_S) {
            return;
        }
        _bleName = "";
        b.widenSearch();
    }

    private function startAnt() as Void {
        var ant = new AntHrmReceiver(self);
        if (ant.start(_antId)) {
            _ant = ant;
        } else {
            _lastAntErr = ant.getLastError();
        }
    }

    private function startBle() as Void {
        var ble = new BleHrmReceiver(self);
        if (ble.start(_bleName)) {
            _ble = ble;
        } else {
            var err = ble.getLastError();
            _lastBleErr = (err != BLE_E_NONE) ? err : BLE_E_SCAN;
        }
    }

    public function getBlePhase() as Number {
        var b = _ble;
        return (b != null) ? b.getPhase() : BLE_IDLE;
    }

    public function getBleName() as String {
        var b = _ble;
        return (b != null) ? b.getDeviceLabel() : "";
    }

    public function noteRecordedBleBeat() as Void {
        var b = _ble;
        if (b != null) {
            b.noteRecordedBeat();
        }
    }

    public function getReadingModel() as Number {
        var b = _ble;
        return b != null && _lockedSource.equals(HrvModels.SRC_BLE)
            ? b.getReadingModel() : HrvModels.MODEL_UNKNOWN;
    }

    // --- Callbacks from AntHrmReceiver ---

    public function onAntConnected(label as String, deviceId as Number) as Void {
        if (!_running || _mode == HrvModels.SENSOR_WATCH) {
            return;
        }
        if (_lockedSource.length() == 0 || _lockedSource.equals(HrvModels.SRC_ANT)) {
            _sensorLabel = label;
            _status = STATUS_CONNECTED;
            _lastAntErr = ANT_E_NONE;
            if (deviceId > 0) {
                _antId = deviceId;
            }
            notifyStatus();
        }
    }

    public function onAntSearchState() as Void {
        if (!_running || _mode == HrvModels.SENSOR_WATCH) {
            return;
        }
        if (_lockedSource.equals(HrvModels.SRC_ANT) || _lockedSource.length() == 0) {
            _status = STATUS_SEARCHING;
            notifyStatus();
        }
    }

    public function onAntBeat(hrBpm as Number, rrMs as Float) as Void {
        if (!_running || _mode == HrvModels.SENSOR_WATCH) {
            return;
        }
        if (_lockedSource.length() == 0) {
            if (!HrvCalculator.isValidRr(rrMs)) {
                return;
            }
            lockSource(HrvModels.SRC_ANT);
        }
        var d = _delegate;
        if (_lockedSource.equals(HrvModels.SRC_ANT) && d != null) {
            d.onSensorBeat(hrBpm, rrMs, HrvModels.SRC_ANT, _sensorLabel);
        }
    }

    public function onAntBeatGap() as Void {
        var d = _delegate;
        if (_running && _lockedSource.equals(HrvModels.SRC_ANT) && d != null) {
            d.onSensorBeatGap();
        }
    }

    // --- Callbacks from BleHrmReceiver ---

    public function onBleConnected(label as String) as Void {
        if (!_running || _mode == HrvModels.SENSOR_WATCH) {
            return;
        }
        if (_lockedSource.length() == 0 || _lockedSource.equals(HrvModels.SRC_BLE)) {
            _sensorLabel = label;
            _status = STATUS_CONNECTED;
            _lastBleErr = BLE_E_NONE;
            notifyStatus();
        }
    }

    public function onBleDisconnected() as Void {
        if (!_running || _mode == HrvModels.SENSOR_WATCH) {
            return;
        }
        if (_lockedSource.equals(HrvModels.SRC_BLE) || _lockedSource.length() == 0) {
            var d = _delegate;
            if (_lockedSource.equals(HrvModels.SRC_BLE) && d != null && !_bleGapOpen) {
                _bleGapOpen = true;
                d.onSensorBeatGap();
            }
            _status = STATUS_SEARCHING;
            notifyStatus();
        }
    }

    public function onBleBeat(hrBpm as Number, rrMs as Float) as Void {
        if (!_running || _mode == HrvModels.SENSOR_WATCH) {
            return;
        }
        if (_lockedSource.length() == 0) {
            if (!HrvCalculator.isValidRr(rrMs)) {
                return;
            }
            lockSource(HrvModels.SRC_BLE);
        }
        if (_lockedSource.equals(HrvModels.SRC_BLE)) {
            var validRr = HrvCalculator.isValidRr(rrMs);
            if (validRr) {
                _bleGapOpen = false;
                _bleNoRrCount = 0;
                _bleNoRrCooldownS = 0;
                var b = _ble;
                var label = (b != null) ? b.getDeviceLabel() : _sensorLabel;
                _sensorLabel = label;
                if (label.length() > 0 && !label.equals("BLE HRM")) {
                    var canSave = (_savedBleName.length() == 0)
                        || (label.length() > _savedBleName.length()
                            && label.find(_savedBleName) == 0);
                    if (canSave) {
                        _bleName = label;
                        if (_rememberSensor) {
                            AppConfig.setPreferredBleName(label);
                        }
                        _savedBleName = label;
                    }
                }
            }
            var d = _delegate;
            if (d != null) {
                d.onSensorBeat(hrBpm, rrMs, HrvModels.SRC_BLE, _sensorLabel);
            }
        }
    }

    public function onBleContactChanged(contactLost as Boolean) as Void {
        if (!_running || _mode == HrvModels.SENSOR_WATCH) {
            return;
        }
        if (_lockedSource.equals(HrvModels.SRC_BLE) || _lockedSource.length() == 0) {
            var d = _delegate;
            if (d != null) {
                if (contactLost && _lockedSource.equals(HrvModels.SRC_BLE) && !_bleGapOpen) {
                    _bleGapOpen = true;
                    d.onSensorBeatGap();
                }
                d.onSensorContactChanged(contactLost);
            }
        }
    }

    public function onBleNoRrIntervals(label as String) as Void {
        if (!_running || _mode == HrvModels.SENSOR_WATCH) {
            return;
        }
        if (_lockedSource.equals(HrvModels.SRC_BLE)) {
            var d = _delegate;
            if (d != null && !_bleGapOpen) {
                _bleGapOpen = true;
                d.onSensorBeatGap();
            }
            return;
        }
        if (_lockedSource.length() == 0) {
            _bleNoRrCount += 1;
            var cd = BLE_NO_RR_COOLDOWN_S;
            if (_bleNoRrCount == 2) {
                cd = 30;
            } else if (_bleNoRrCount >= 3) {
                cd = BLE_NO_RR_MAX_COOLDOWN_S;
            }
            _bleNoRrCooldownS = cd;
            var b = _ble;
            var wasPreferred = (b != null) ? b.skipNoRrAndPause(cd)
                : bleNameMatches(label, AppConfig.getPreferredBleName()) == BLE_MATCH_EXACT;
            if (wasPreferred) {
                AppConfig.clearPreferredBleName();
                _bleName = "";
            }
            // In AUTO mode, revert to searching if ANT+ is still active
            if (_ant != null) {
                _status = STATUS_SEARCHING;
                _sensorLabel = "";
                notifyStatus();
                return;
            }
            _status = STATUS_ERROR_NO_RR;
            _sensorLabel = label;
            notifyStatus();
        }
    }

    // --- Callbacks from WatchSensorReceiver ---

    public function onWatchBeat(hrBpm as Number, rrMs as Float) as Void {
        if (!_running || _watch == null) { return; }
        if (_lockedSource.length() == 0) {
            if (!HrvCalculator.isValidRr(rrMs)) { return; }
            lockSource(HrvModels.SRC_WATCH);
        }
        var d = _delegate;
        if (d != null) {
            d.onSensorBeat(hrBpm, rrMs, _lockedSource, _sensorLabel);
        }
    }

    public function onWatchBeatGap() as Void {
        var d = _delegate;
        if (_running && _lockedSource.equals(HrvModels.SRC_WATCH) && d != null) {
            d.onSensorBeatGap();
        }
    }

    public function onWatchNoIbi() as Void {
        if (!_running || _watch == null) { return; }
        _watch = null;
        _status = STATUS_ERROR_NO_RR;
        notifyStatus();
    }

    private function lockSource(source as String) as Void {
        _lockedSource = source;
        _status = STATUS_CONNECTED;
        if (source.equals(HrvModels.SRC_ANT)) {
            var a = _ant;
            if (a != null) {
                _sensorLabel = a.getDeviceLabel();
            }
            if (_rememberSensor && _antId > 0) {
                AppConfig.setPreferredAntId(_antId);
            }
            var b = _ble;
            if (b != null) {
                b.stop();
                _ble = null;
            }
        } else if (source.equals(HrvModels.SRC_BLE)) {
            var b = _ble;
            if (b != null) {
                _sensorLabel = b.getDeviceLabel();
            }
            var a = _ant;
            if (a != null) {
                a.stop();
                _ant = null;
            }
        }
        notifyStatus();
    }

    private function notifyStatus() as Void {
        var d = _delegate;
        if (d != null) {
            d.onSensorStatusChanged(_status, _lockedSource, _sensorLabel);
        }
    }
}
