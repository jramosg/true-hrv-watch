import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Sensor;
import Toybox.System;
import Toybox.Timer;
import Toybox.WatchUi;

// The name matches the delegate type in the production SensorManager.
// This app has a separate ID and storage. No readiness, check-in or sync.
class MeasureView extends WatchUi.View {
    private var _manager as SensorManager;
    private var _timer as Timer.Timer = new Timer.Timer();
    private var _fit as PairFit = new PairFit();
    private var _started as Boolean = false;
    private var _recording as Boolean = false;
    private var _closed as Boolean = false;
    private var _saved as Boolean = false;
    private var _start as Number = 0;
    private var _lastStrap as Number?;
    private var _strapBpm as Number?;
    private var _garminBpm as Number?;
    private var _strapPreview as Number = 0;
    private var _garminPreview as Number = 0;
    private var _lastGarminPreview as Number?;
    private var _lastCallback as Number = 0;

    function initialize() {
        View.initialize();
        _manager = new SensorManager(self);
    }

    // Enabled native HRMs are a confounder, not an identifier for the
    // unlabelled heartBeatIntervals callback. Never change pairing settings.
    private function checkPairing() as Void {
        try {
            var it = Sensor.getRegisteredSensors(Sensor.SENSOR_HEARTRATE);
            var hrm = it.next();
            while (hrm != null) {
                if (hrm.enabled && hrm.technology != Sensor.SENSOR_TECHNOLOGY_ONBOARD) {
                    _fit.setup |= PairFit.NATIVE_HRM;
                }
                hrm = it.next();
            }
        } catch (ex) { _fit.setup |= PairFit.UNKNOWN; }
    }

    function onShow() as Void {
        if (_started || _closed) { return; }
        _started = true;
        checkPairing();
        try {
            if (Sensor.enableSensorType(Sensor.SENSOR_ONBOARD_HEARTRATE)) {
                _fit.setup |= PairFit.ONBOARD;
                Sensor.registerSensorDataListener(method(:onGarmin), {
                    :period => 1,
                    :heartBeatIntervals => { :enabled => true }
                });
                _fit.setup |= PairFit.LISTENER;
            }
        } catch (ex) {
            // Keep the strap and diagnostic FIT available even without IBIs.
        }
        _manager.start(HrvModels.SENSOR_AUTO);
        _timer.start(method(:tick), 1000, true);
    }

    function onGarmin(data as Sensor.SensorData) as Void {
        if (_closed) { return; }
        var at = System.getTimer() - _start;
        if (_recording && (at < 0 || at >= PairStream.DURATION)) { return; }
        if (_recording) {
            if (at - _lastCallback > 2500) { _fit.garmin.gap(); }
            _lastCallback = at;
            _fit.callbacks++;
        }
        var hr = data.heartRateData;
        if (hr == null) { return; }
        var batch = hr.heartBeatIntervals;
        if (!_recording) {
            if (batch.size() > 0) { _lastGarminPreview = System.getTimer(); }
            _garminPreview += batch.size();
            return;
        }
        for (var i = 0; i < batch.size(); i++) {
            _fit.garmin.add(batch[i].toFloat(), at);
        }
    }

    function onSensorBeat(bpm as Number, ms as Float, source as String,
                          label as String) as Void {
        if (_closed) { return; }
        var now = System.getTimer();
        _lastStrap = now;
        _strapBpm = bpm;
        if (_recording) {
            _fit.strap.add(ms, now - _start);
        } else {
            _strapPreview++;
        }
    }

    function onSensorBeatGap() as Void {
        _lastStrap = null;
        if (_recording) { _fit.strap.gap(); }
    }

    function onSensorContactChanged(lost as Boolean) as Void {
        if (lost) { _lastStrap = null; }
    }

    function onSensorStatusChanged(status as Number, source as String,
                                   label as String) as Void {
        if (status == _manager.STATUS_ERROR_NO_RR) { onSensorBeatGap(); }
    }

    private function recentStrap() as Boolean {
        var last = _lastStrap;
        return last != null && System.getTimer() - last <= 3000;
    }

    function begin() as Void {
        if (_recording || _closed || !recentStrap()) { return; }
        var transport = _manager.getLockedSource();
        if (transport.length() == 0) { return; }
        var ant = transport.equals(HrvModels.SRC_ANT);
        checkPairing();
        if (_fit.start(ant ? HrvModels.SENSOR_ANT : HrvModels.SENSOR_BLE)) {
            _start = System.getTimer();
            _recording = true;
            _timer.stop();
            _timer.start(method(:tick), 1000, true);
        } else {
            close();
        }
        WatchUi.requestUpdate();
    }

    function tick() as Void {
        if (_closed) { return; }
        if (_recording && System.getTimer() - _start >= PairStream.DURATION) {
            _recording = false;
            if (PairStream.DURATION - _lastCallback > 2500) {
                _fit.garmin.gap();
            }
            checkPairing();
            _saved = _fit.save();
            close();
        } else {
            _manager.tick();
            _garminBpm = null;
            if ((_fit.setup & PairFit.ONBOARD) != 0) {
                try { _garminBpm = Sensor.getInfo().heartRate; } catch (ex) {}
            }
            if (_recording &&
                !_fit.record(recentStrap() ? _strapBpm : null, _garminBpm)) {
                close();
            }
        }
        WatchUi.requestUpdate();
    }

    function close() as Void {
        if (_closed) { return; }
        _closed = true;
        _recording = false;
        _timer.stop();
        _manager.dispose();
        if ((_fit.setup & PairFit.LISTENER) != 0) {
            try { Sensor.unregisterSensorDataListener(); } catch (ex) {}
        }
        if ((_fit.setup & PairFit.ONBOARD) != 0) {
            try {
                Sensor.disableSensorType(Sensor.SENSOR_ONBOARD_HEARTRATE);
            } catch (ex) {}
        }
        _fit.discard();
    }

    private function line(dc as Graphics.Dc, x as Number, y as Number,
                          text as String, color as Number, small as Boolean) as Void {
        var font = small ? Graphics.FONT_TINY : Graphics.FONT_SMALL;
        var limit = dc.getWidth() * (x == 50 ? 0.72f : 0.43f);
        if (dc.getTextWidthInPixels(text, font) > limit) {
            font = Graphics.FONT_XTINY;
        }
        // BLE device names can exceed the width of the round display.
        while (text.length() > 0 && dc.getTextWidthInPixels(text, font) > limit) {
            text = text.substring(0, text.length() - 1) as String;
        }
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        dc.drawText(dc.getWidth() * x / 100, dc.getHeight() * y / 100, font,
                    text, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    private function column(dc as Graphics.Dc, isStrap as Boolean) as Void {
        var x = isStrap ? 28 : 72;
        var color = isStrap ? 0x45DEBD : 0x72BAFF;
        var stream = isStrap ? _fit.strap : _fit.garmin;
        var count = isStrap ? _strapPreview : _garminPreview;
        if (_recording || _closed) { count = stream.count(); }
        var value = "--";
        if (_closed) {
            var r = isStrap ? stream.rmssd() : _fit.garminSummary();
            if (r != null) { value = r.format("%.1f"); }
        } else {
            var hr = isStrap ? _strapBpm : _garminBpm;
            if (hr != null && hr > 0 && hr < 255 && (!isStrap || recentStrap())) {
                value = hr.toString();
            }
        }
        line(dc, x, 32, isStrap ? "Strap" : "Garmin", color, true);
        line(dc, x, 45, value + (_closed ? " ms" : " bpm"), color, false);
        var beats = count.toString() + (count == 1 ? " beat" : " beats");
        line(dc, x, 57, beats, Graphics.COLOR_WHITE, true);
    }

    function onUpdate(dc as Graphics.Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_BLACK);
        dc.clear();
        var title = "HRV Pair Test";
        var strapReady = recentStrap();
        var hint = strapReady ? "Start 60 s" : "Find strap";
        var note = _manager.getSensorLabel();
        if (_closed) {
            title = _saved ? "FIT saved" : "FIT failed";
            note = "rMSSD";
            hint = "Back to exit";
        } else if (_recording) {
            var left = PairStream.DURATION - (System.getTimer() - _start);
            title = (left > 0 ? (left + 999) / 1000 : 0).toString() + " s";
            note = "Hold still";
            hint = "Back cancels";
        } else if (_manager.getStatus() == _manager.STATUS_ERROR_NO_RR) {
            hint = "No strap RR";
        }
        var warn = (_fit.setup & (PairFit.NATIVE_HRM | PairFit.UNKNOWN)) != 0;
        if (warn) { note = "Check native HRM"; }
        if (_closed && (_fit.garminIssues() & PairFit.DUPLICATE) != 0) {
            note = "Garmin = strap";
            warn = true;
        } else if ((_fit.setup & PairFit.LISTENER) == 0) {
            note = "No IBI listener";
            warn = true;
        } else if (_closed && !warn && _fit.garminIssues() != 0) {
            note = "No Garmin rMSSD";
            warn = true;
        } else if (!_closed && !_recording) {
            var last = _lastGarminPreview;
            if ((_fit.setup & PairFit.NATIVE_HRM) != 0) {
                hint = "Turn off pairing";
            } else if (!warn && strapReady &&
                       (last == null || System.getTimer() - last > 3000)) {
                note = "Wait for Garmin";
                hint = "Start anyway";
                warn = true;
            }
        }
        line(dc, 50, 18, title, Graphics.COLOR_WHITE, false);
        column(dc, true);
        column(dc, false);
        line(dc, 50, 70, note, warn ? Graphics.COLOR_YELLOW : Graphics.COLOR_LT_GRAY, true);
        line(dc, 50, 82, hint, Graphics.COLOR_WHITE, true);
    }
}
