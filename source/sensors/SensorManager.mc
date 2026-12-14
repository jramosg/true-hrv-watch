import Toybox.Lang;

class SensorManager {
    const STATUS_IDLE = 0;
    const STATUS_SEARCHING = 1;
    const STATUS_CONNECTED = 2;
    const STATUS_ERROR_NO_RR = 3;

    private var _ant as AntHrmReceiver?;
    private var _ble as BleHrmReceiver?;
    private var _delegate as MeasureView?;

    private var _lockedSource as String = "";
    private var _sensorLabel as String = "";
    private var _status as Number = STATUS_IDLE;
    private var _running as Boolean = false;

    public function initialize(delegate as MeasureView) {
        _delegate = delegate;
    }

    public function start(mode as Number) as Void {
        stop();
        _lockedSource = "";
        _sensorLabel = "";
        _status = STATUS_SEARCHING;
        _running = true;

        var useAnt = (mode == HrvModels.SENSOR_AUTO || mode == HrvModels.SENSOR_ANT);
        var useBle = (mode == HrvModels.SENSOR_AUTO || mode == HrvModels.SENSOR_BLE);

        if (useAnt) {
            var ant = new AntHrmReceiver(self);
            if (ant.start(AppConfig.getPreferredAntId())) {
                _ant = ant;
            }
        }
        if (useBle) {
            var ble = new BleHrmReceiver(self);
            if (ble.start(AppConfig.getPreferredBleName())) {
                _ble = ble;
            }
        }

        notifyStatus();
    }

    public function ensureSearching(mode as Number) as Void {
        if (!_running || _lockedSource.length() > 0) {
            return;
        }
        var useAnt = (mode == HrvModels.SENSOR_AUTO || mode == HrvModels.SENSOR_ANT);
        var useBle = (mode == HrvModels.SENSOR_AUTO || mode == HrvModels.SENSOR_BLE);

        if (useAnt) {
            var a = _ant;
            if (a == null || !a.isRunning()) {
                if (a != null) {
                    a.stop();
                    _ant = null;
                }
                var ant = new AntHrmReceiver(self);
                if (ant.start(AppConfig.getPreferredAntId())) {
                    _ant = ant;
                }
            }
        }
        if (useBle) {
            var b = _ble;
            if (b == null || !b.isRunning()) {
                if (b != null) {
                    b.stop();
                    _ble = null;
                }
                var ble = new BleHrmReceiver(self);
                if (ble.start(AppConfig.getPreferredBleName())) {
                    _ble = ble;
                }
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
        return _ant != null;
    }

    public function isBleActive() as Boolean {
        return _ble != null;
    }

    // Once a second while measuring: the BLE receiver's watchdog.
    public function tick() as Void {
        var b = _ble;
        if (b != null) {
            b.tick();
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

    (:bletest)
    public function getBleDiag() as String {
        var b = _ble;
        return (b != null) ? b.getDiag() : "BLE off";
    }

    // --- Callbacks from AntHrmReceiver ---

    public function onAntConnected(label as String, deviceId as Number) as Void {
        if (!_running) {
            return;
        }
        if (_lockedSource.length() == 0 || _lockedSource.equals(HrvModels.SRC_ANT)) {
            _sensorLabel = label;
            _status = STATUS_CONNECTED;
            if (deviceId > 0) {
                AppConfig.setPreferredAntId(deviceId);
            }
            notifyStatus();
        }
    }

    public function onAntSearchState() as Void {
        if (!_running) {
            return;
        }
        if (_lockedSource.equals(HrvModels.SRC_ANT) || _lockedSource.length() == 0) {
            _status = STATUS_SEARCHING;
            notifyStatus();
        }
    }

    public function onAntBeat(hrBpm as Number, rrMs as Float) as Void {
        if (!_running) {
            return;
        }
        if (_lockedSource.length() == 0) {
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
        if (!_running) {
            return;
        }
        if (_lockedSource.length() == 0 || _lockedSource.equals(HrvModels.SRC_BLE)) {
            _sensorLabel = label;
            _status = STATUS_CONNECTED;
            if (label.length() > 0 && !label.equals("BLE HRM")) {
                AppConfig.setPreferredBleName(label);
            }
            notifyStatus();
        }
    }

    public function onBleDisconnected() as Void {
        if (!_running) {
            return;
        }
        if (_lockedSource.equals(HrvModels.SRC_BLE) || _lockedSource.length() == 0) {
            _status = STATUS_SEARCHING;
            notifyStatus();
        }
    }

    public function onBleBeat(hrBpm as Number, rrMs as Float) as Void {
        if (!_running) {
            return;
        }
        if (_lockedSource.length() == 0) {
            lockSource(HrvModels.SRC_BLE);
        }
        var d = _delegate;
        if (_lockedSource.equals(HrvModels.SRC_BLE) && d != null) {
            d.onSensorBeat(hrBpm, rrMs, HrvModels.SRC_BLE, _sensorLabel);
        }
    }

    public function onBleNoRrIntervals(label as String) as Void {
        if (!_running) {
            return;
        }
        if (_lockedSource.length() == 0 || _lockedSource.equals(HrvModels.SRC_BLE)) {
            var b = _ble;
            if (b != null) {
                b.stop();
                _ble = null;
            }
            // In AUTO mode, revert to searching if ANT+ is still active
            if (_ant != null && _lockedSource.length() == 0) {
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

    private function lockSource(source as String) as Void {
        _lockedSource = source;
        _status = STATUS_CONNECTED;
        if (source.equals(HrvModels.SRC_ANT)) {
            var a = _ant;
            if (a != null) {
                _sensorLabel = a.getDeviceLabel();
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
