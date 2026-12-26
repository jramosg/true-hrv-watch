import Toybox.Lang;
import Toybox.Math;
import Toybox.Sensor;
import Toybox.System;

// Garmin chooses the HRM. The interval stream cannot identify whether a
// connected strap or the wrist supplied a given beat.
class WatchSensorReceiver {
    static const NO_IBI_TIMEOUT_S = 20;
    private const MAX_CALLBACK_GAP_MS = 3500;
    private const MAX_BEAT_SILENCE_MS = 5000;
    private const MAX_UNEXPLAINED_MS = 2500;

    private var _listener as SensorManager;
    private var _running as Boolean = false;
    private var _ticks as Number = 0;
    private var _lastCallbackAt as Number? = null;
    private var _lastBeatAt as Number? = null;
    private var _gapOpen as Boolean = false;

    public function initialize(listener as SensorManager) {
        _listener = listener;
    }

    public function start() as Boolean {
        if (_running) { return true; }
        if (!(Sensor has :registerSensorDataListener)) { return false; }
        _running = true;
        try {
            Sensor.setEnabledSensors([Sensor.SENSOR_HEARTRATE]);
            Sensor.enableSensorEvents(method(:onSensorEvent));
            bindListener();
            return true;
        } catch (ex) {
            stop();
            return false;
        }
    }

    private function bindListener() as Void {
        Sensor.registerSensorDataListener(method(:onSensorData), {
            :period => 1,
            :heartBeatIntervals => { :enabled => true }
        });
    }

    public function stop() as Void {
        if (!_running) { return; }
        _running = false;
        try { Sensor.unregisterSensorDataListener(); } catch (ex) {}
        try { Sensor.enableSensorEvents(null); } catch (ex) {}
        try { Sensor.setEnabledSensors([]); } catch (ex) {}
    }

    public function onSensorEvent(info as Sensor.Info) as Void {
        // BPM alone cannot supply beat-to-beat intervals.
    }

    public function onSensorData(data as Sensor.SensorData) as Void {
        if (!_running) { return; }
        var hr = data.heartRateData;
        processCallback((hr != null) ? hr.heartBeatIntervals : null, System.getTimer());
    }

    public function processCallback(batch as Array<Number>?, now as Number) as Void {
        if (!_running) { return; }
        var prev = _lastCallbackAt;
        _lastCallbackAt = now;
        var last = _lastBeatAt;
        if (last != null && !_gapOpen) {
            var covered = 0;
            if (batch != null) {
                for (var j = 0; j < batch.size(); j++) {
                    if (HrvCalculator.isValidRr(batch[j].toFloat())) {
                        covered += batch[j];
                    }
                }
            }
            // A batch can account for a short delay. Never join successive
            // differences across a missing stretch of samples.
            if ((prev != null && now - prev > MAX_CALLBACK_GAP_MS)
                    || now - last > MAX_BEAT_SILENCE_MS
                    || now - last - covered > MAX_UNEXPLAINED_MS) {
                _gapOpen = true;
                _listener.onWatchBeatGap();
            }
        }
        if (batch == null) { return; }
        for (var i = 0; i < batch.size() && _running; i++) {
            var rr = batch[i].toFloat();
            var bpm = 0;
            if (HrvCalculator.isValidRr(rr)) {
                _lastBeatAt = now;
                _gapOpen = false;
                bpm = Math.round(60000.0f / rr).toNumber();
            }
            _listener.onWatchBeat(bpm, rr);
        }
    }

    public function tick() as Void {
        if (!_running || _lastBeatAt != null) { return; }
        _ticks += 1;
        if (_ticks == 5 && _lastCallbackAt == null) {
            try {
                Sensor.unregisterSensorDataListener();
                bindListener();
            } catch (ex) {}
        }
        if (_ticks >= NO_IBI_TIMEOUT_S) {
            stop();
            _listener.onWatchNoIbi();
        }
    }
}
