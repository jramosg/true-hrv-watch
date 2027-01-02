import Toybox.Lang;
import Toybox.Math;
import Toybox.Sensor;
import Toybox.StringUtil;
import Toybox.System;

(:regular)
const HAS_OPTICAL_COMPARE = true;
(:lowmem)
const HAS_OPTICAL_COMPARE = false;

(:regular)
class OpticalIntervalMatch {
    private var _values as ByteArray? = new [0]b;

    public function initialize() {
    }

    public function reset() as Void {
        _values = new [0]b;
    }

    public function observe(index as Number, ms as Number) as Void {
        var values = _values;
        if (values == null) {
            return;
        }
        var offset = index * 2;
        if (ms <= 0 || ms >= 65535 || offset > values.size()) {
            _values = null;
        } else if (offset == values.size()) {
            values.add(ms & 0xFF);
            values.add((ms >> 8) & 0xFF);
        } else if (ms != (values[offset] | (values[offset + 1] << 8))) {
            _values = null;
        }
    }

    public function identical(a as Number, b as Number) as Boolean {
        return _values != null && a > 0 && a == b;
    }
}

(:regular)
class OpticalCompareRecorder {
    // Setup verification bitmask
    static const ONBOARD = 1;
    static const LISTENER = 2;
    static const NATIVE_HRM = 4;
    static const UNKNOWN = 8;

    // Recording quality / contamination bitmask
    static const GAP = 1;
    static const INCOMPLETE = 2;
    static const POOR = 4;
    static const BAD_VALUE = 8;
    static const UNVERIFIED = 16;
    static const DUPLICATE = 32;

    private const MAX_SILENCE_MS = 3000;
    // 1 Hz heartBeatIntervals plus one delayed/skipped tick can exceed 2500 ms
    // without a true optical dropout. 3500 ms still flags the 4000 ms holes
    // used by the 60 s gap tests.
    private const MAX_CALLBACK_GAP_MS = 3500;
    private const MAX_BEAT_SILENCE_MS = 5000;
    private const MAX_UNEXPLAINED_MS = 2500;
    private const MAX_COVER_RR_MS = 2000;
    private const MAX_RR_EVENTS = 320;
    private const RR_MS_MASK = 0x7FFF;
    private const RR_REJECTED_BIT = 0x8000;

    private var _calc as HrvCalculator;
    private var _match as OpticalIntervalMatch = new OpticalIntervalMatch();
    private var _setup as Number = 0;
    private var _hardwareActive as Boolean = false;
    private var _eventsActive as Boolean = false;
    private var _hrEnabled as Boolean = false;
    private var _onboardTypeEnabled as Boolean = false;
    private var _preRecordBeatSeen as Boolean = false;
    private var _warmupRearmed as Boolean = false;
    private var _startRearmed as Boolean = false;
    private var _recording as Boolean = false;
    private var _finalized as Boolean = false;
    private var _captureRr as Boolean = false;
    private var _rrBuf as ByteArray? = null;
    private var _rrCount as Number = 0;
    private var _rrOverflow as Boolean = false;
    private var _pendWord as Number = -1;

    private var _durationMs as Number = 60000;
    private var _windowStartMs as Number = 0;
    private var _lastCallbackAt as Number = 0;
    private var _callbacks as Number = 0;
    private var _break as Boolean = false;
    private var _firstBeatAt as Number = -1;
    private var _lastBeatAt as Number = -1;
    private var _problems as Number = 0;
    private var _coveredMs as Float = 0.0f;
    private var _strapCount as Number = 0;
    private var _opticalCount as Number = 0;

    public var opticalRmssd as Float? = null;
    public var opticalRhr as Float? = null;
    public var opticalArtPct as Float = 0.0f;
    public var opticalValidBeats as Number = 0;
    public var opticalTotalBeats as Number = 0;
    public var opticalSetup as Number = 0;
    public var opticalIssues as Number = 0;
    public var opticalCallbacks as Number = 0;
    public var opticalRr as String? = null;

    public function initialize(artifactThresholdPct as Number) {
        _calc = new HrvCalculator(artifactThresholdPct);
    }

    public function checkPairing() as Void {
        _setup &= ~(NATIVE_HRM | UNKNOWN);
        if (!(Sensor has :getRegisteredSensors) || !(Sensor has :SENSOR_HEARTRATE)) {
            _setup |= UNKNOWN;
            return;
        }
        try {
            var it = Sensor.getRegisteredSensors(Sensor.SENSOR_HEARTRATE);
            var hrm = it.next();
            while (hrm != null) {
                var isOnboard = (Sensor has :SENSOR_TECHNOLOGY_ONBOARD)
                    && (hrm.technology == Sensor.SENSOR_TECHNOLOGY_ONBOARD);
                var isHeartRate = !(hrm has :type)
                    || !(Sensor has :SENSOR_HEARTRATE)
                    || (hrm.type == Sensor.SENSOR_HEARTRATE);
                if (hrm.enabled && !isOnboard && isHeartRate) {
                    _setup |= NATIVE_HRM;
                }
                hrm = it.next();
            }
        } catch (ex) {
            _setup |= UNKNOWN;
        }
    }

    public function onSensorEvent(info as Sensor.Info) as Void {
    }

    private function bindListener() as Void {
        if (!_eventsActive && (Sensor has :enableSensorEvents)) {
            try {
                Sensor.enableSensorEvents(method(:onSensorEvent));
                _eventsActive = true;
            } catch (ex) {
                _eventsActive = false;
            }
        }
        if (Sensor has :registerSensorDataListener) {
            try {
                Sensor.registerSensorDataListener(method(:onOpticalData), {
                    :period => 1,
                    :heartBeatIntervals => { :enabled => true }
                });
                _setup |= LISTENER;
            } catch (ex) {
            }
        }
    }

    private function enableHeartRateHardware() as Boolean {
        var ready = false;
        if ((Sensor has :setEnabledSensors) && (Sensor has :SENSOR_HEARTRATE)) {
            try {
                var enabled = Sensor.setEnabledSensors([Sensor.SENSOR_HEARTRATE]);
                if (enabled != null && enabled.indexOf(Sensor.SENSOR_HEARTRATE) >= 0) {
                    _hrEnabled = true;
                    ready = true;
                }
            } catch (ex) {
            }
        }
        // EnableSensorType runs after setEnabledSensors so it is not cleared.
        if ((Sensor has :enableSensorType) && (Sensor has :SENSOR_ONBOARD_HEARTRATE)) {
            try {
                if (Sensor.enableSensorType(Sensor.SENSOR_ONBOARD_HEARTRATE)) {
                    _onboardTypeEnabled = true;
                    ready = true;
                }
            } catch (ex) {
            }
        }
        return ready;
    }

    private function disableHeartRateHardware() as Void {
        if (_onboardTypeEnabled && (Sensor has :disableSensorType)
                && (Sensor has :SENSOR_ONBOARD_HEARTRATE)) {
            try {
                Sensor.disableSensorType(Sensor.SENSOR_ONBOARD_HEARTRATE);
            } catch (ex) {
            }
            _onboardTypeEnabled = false;
        }
        if (_hrEnabled && (Sensor has :setEnabledSensors)) {
            try {
                Sensor.setEnabledSensors([]);
            } catch (ex) {
            }
            _hrEnabled = false;
        }
    }

    public function start() as Void {
        if (_hardwareActive) {
            return;
        }
        _hardwareActive = true;
        _eventsActive = false;
        _hrEnabled = false;
        _onboardTypeEnabled = false;
        _preRecordBeatSeen = false;
        _warmupRearmed = false;
        _startRearmed = false;
        _setup = 0;
        checkPairing();
        if (enableHeartRateHardware()) {
            _setup |= ONBOARD;
            bindListener();
        }
    }

    public function rearmListener() as Void {
        if (!_hardwareActive || (_setup & ONBOARD) == 0
                || !(Sensor has :registerSensorDataListener)) {
            return;
        }
        if ((_setup & LISTENER) != 0 && (Sensor has :unregisterSensorDataListener)) {
            try {
                Sensor.unregisterSensorDataListener();
                _setup &= ~LISTENER;
            } catch (ex) {
            }
        }
        if (_eventsActive && (Sensor has :enableSensorEvents)) {
            try {
                Sensor.enableSensorEvents(null);
                _eventsActive = false;
            } catch (ex) {
            }
        }
        disableHeartRateHardware();
        if (enableHeartRateHardware()) {
            _setup |= ONBOARD;
            bindListener();
        } else {
            _setup &= ~ONBOARD;
        }
    }

    public function stop() as Void {
        _recording = false;
        _rrBuf = null;
        _rrCount = 0;
        _preRecordBeatSeen = false;
        _warmupRearmed = false;
        _startRearmed = false;
        if (!_hardwareActive) {
            return;
        }
        _hardwareActive = false;
        if (_eventsActive && (Sensor has :enableSensorEvents)) {
            try {
                Sensor.enableSensorEvents(null);
            } catch (ex) {
            }
            _eventsActive = false;
        }
        if ((_setup & LISTENER) != 0 && (Sensor has :unregisterSensorDataListener)) {
            try {
                Sensor.unregisterSensorDataListener();
            } catch (ex) {
            }
        }
        disableHeartRateHardware();
    }

    public function hasOpticalBeat() as Boolean {
        return _recording ? (_calc.getValidBeats() > 0) : _preRecordBeatSeen;
    }

    public function recordPreRecordCallback(batch as Array<Number>?) as Void {
        if (_preRecordBeatSeen || batch == null) {
            return;
        }
        for (var i = 0; i < batch.size(); i++) {
            if (HrvCalculator.isValidRr(batch[i].toFloat())) {
                _preRecordBeatSeen = true;
                return;
            }
        }
    }

    public function checkWarmupRearm(elapsedSec as Number, warmupSec as Number) as Boolean {
        if (_recording || _warmupRearmed || _preRecordBeatSeen || warmupSec < 10) {
            return false;
        }
        var triggerSec = (warmupSec >= 20) ? 10 : 5;
        if (elapsedSec < triggerSec || elapsedSec >= warmupSec) {
            return false;
        }
        _warmupRearmed = true;
        rearmListener();
        return true;
    }

    public function tryStartRearm() as Boolean {
        if (_recording || _startRearmed || _preRecordBeatSeen) {
            return false;
        }
        _startRearmed = true;
        rearmListener();
        return true;
    }

    public function setSetup(setup as Number) as Void {
        _setup = setup;
    }

    public function setCaptureRr(enable as Boolean) as Void {
        _captureRr = enable;
    }

    public function beginRecording(durationSec as Number) as Void {
        checkPairing();
        beginWindow(durationSec * 1000, System.getTimer());
    }

    public function beginWindow(durationMs as Number, startMs as Number) as Void {
        _calc.reset();
        _match.reset();
        _rrBuf = null;
        _rrCount = 0;
        _rrOverflow = false;
        _pendWord = -1;
        if (_captureRr) {
            try {
                _rrBuf = new [MAX_RR_EVENTS * 2]b;
            } catch (ex) {
                _rrBuf = null;
            }
        }
        _durationMs = durationMs;
        _windowStartMs = startMs;
        _lastCallbackAt = 0;
        _callbacks = 0;
        _break = false;
        _firstBeatAt = -1;
        _lastBeatAt = -1;
        _problems = 0;
        _coveredMs = 0.0f;
        _strapCount = 0;
        _opticalCount = 0;
        _recording = true;
        _finalized = false;
        opticalRmssd = null;
        opticalRhr = null;
        opticalArtPct = 0.0f;
        opticalValidBeats = 0;
        opticalTotalBeats = 0;
        opticalSetup = 0;
        opticalIssues = 0;
        opticalCallbacks = 0;
        opticalRr = null;
    }

    public function resetWindow() as Void {
        _recording = false;
        _finalized = false;
        _preRecordBeatSeen = false;
        _warmupRearmed = false;
        _startRearmed = false;
        _calc.reset();
        _match.reset();
        _rrBuf = null;
        _rrCount = 0;
        _rrOverflow = false;
        _pendWord = -1;
        opticalRr = null;
        _callbacks = 0;
        _strapCount = 0;
        _opticalCount = 0;
    }

    public function onOpticalData(data as Sensor.SensorData) as Void {
        var hr = data.heartRateData;
        var batch = (hr != null) ? hr.heartBeatIntervals : null;
        if (!_recording) {
            recordPreRecordCallback(batch);
            return;
        }
        recordOpticalCallback(batch, System.getTimer() - _windowStartMs);
    }

    public function recordOpticalCallback(batch as Array<Number>?, atMs as Number) as Void {
        if (!_recording || atMs < 0 || atMs >= _durationMs) {
            return;
        }
        if (atMs - _lastCallbackAt > MAX_CALLBACK_GAP_MS) {
            _break = true;
            _problems |= GAP;
        }
        _lastCallbackAt = atMs;
        _callbacks += 1;
        if (batch == null) {
            return;
        }
        // All intervals in a 1 Hz batch share this callback's atMs. Judge
        // silence from elapsed callback time minus the batch RR coverage so a
        // long RSA beat plus one late tick is not treated as a dropout.
        if (_lastBeatAt >= 0 && batch.size() > 0) {
            var coverMs = 0;
            for (var j = 0; j < batch.size(); j++) {
                var interval = batch[j];
                if (interval > 0 && interval <= MAX_COVER_RR_MS) {
                    coverMs += interval;
                }
            }
            var elapsed = atMs - _lastBeatAt;
            if (elapsed > MAX_BEAT_SILENCE_MS
                    || (elapsed - coverMs) > MAX_UNEXPLAINED_MS) {
                _break = true;
                _problems |= GAP;
            }
        }
        for (var i = 0; i < batch.size(); i++) {
            addOpticalBeat(batch[i], atMs);
        }
    }

    private function durationTolMs() as Number {
        // 10% dropout tolerance: ±6 s at 60 s and ±12 s at 120 s.
        // MAX_SILENCE_MS remains the floor for windows under 30 s.
        var scaled = _durationMs / 10;
        return (scaled > MAX_SILENCE_MS) ? scaled : MAX_SILENCE_MS;
    }

    private function putRrWord(word as Number) as Void {
        var buf = _rrBuf;
        if (buf == null) {
            return;
        }
        if (_rrCount >= MAX_RR_EVENTS) {
            _rrOverflow = true;
            return;
        }
        buf[_rrCount * 2] = (word >> 8) & 0xFF;
        buf[_rrCount * 2 + 1] = word & 0xFF;
        _rrCount += 1;
    }

    private function emitOpticalWord(word as Number, kept as Boolean) as Void {
        if (word == 0) {
            putRrWord(RR_REJECTED_BIT);
        } else {
            putRrWord(kept ? word : (word | RR_REJECTED_BIT));
        }
    }

    private function drainOpticalPending() as Void {
        var n = _calc.getEmitCount();
        if (n > 0 && _pendWord >= 0) {
            emitOpticalWord(_pendWord, _calc.getEmitKept(0));
            _pendWord = -1;
        }
        _calc.clearEmitted();
    }

    private function addOpticalBeat(rawMs as Number, atMs as Number) as Void {
        if (_firstBeatAt < 0) {
            _firstBeatAt = atMs;
        }
        if (_break) {
            _calc.addGap();
            drainOpticalPending();
            putRrWord(0);
            _problems |= GAP;
        }
        _break = false;
        _lastBeatAt = atMs;
        var ms = rawMs.toFloat();
        var raw = rawMs;
        var curWord = 0;
        if (raw <= 0 || raw >= 65535) {
            raw = 0;
            _problems |= BAD_VALUE;
        } else {
            _coveredMs += ms;
            curWord = (raw > RR_MS_MASK) ? RR_MS_MASK : raw;
        }
        _match.observe(_opticalCount, raw);
        _opticalCount += 1;

        _calc.addBeat(ms);
        var n = _calc.getEmitCount();
        if (n == 0) {
            _pendWord = curWord;
        } else if (n == 1) {
            if (_calc.hasPending()) {
                if (_pendWord >= 0) {
                    emitOpticalWord(_pendWord, _calc.getEmitKept(0));
                }
                _pendWord = curWord;
            } else {
                emitOpticalWord(curWord, _calc.getEmitKept(0));
                _pendWord = -1;
            }
        } else {
            if (_pendWord >= 0) {
                emitOpticalWord(_pendWord, _calc.getEmitKept(0));
            }
            emitOpticalWord(curWord, _calc.getEmitKept(1));
            _pendWord = -1;
        }
        _calc.clearEmitted();
    }

    public function observeStrapBeat(rrMs as Float) as Void {
        if (!_recording) {
            return;
        }
        var raw1024 = Math.round(rrMs * 1.024f).toNumber();
        var roundedMs = 0;
        if (raw1024 > 0 && raw1024 < 65535) {
            roundedMs = (raw1024 * 1000 + 512) / 1024;
        }
        _match.observe(_strapCount, roundedMs);
        _strapCount += 1;
    }

    public function endRecording() as Void {
        if (!_recording) {
            return;
        }
        checkPairing();
        endWindow();
    }

    public function endWindow() as Void {
        if (!_recording) {
            return;
        }
        _recording = false;
        if (_durationMs - _lastCallbackAt > MAX_CALLBACK_GAP_MS) {
            _break = true;
            _problems |= GAP;
        }
        _calc.flush();
        drainOpticalPending();
        var res = _calc.computeResult(_durationMs / 1000, "", "");
        var iss = _problems;
        var durTol = durationTolMs();
        if (_firstBeatAt < 0 || _firstBeatAt > MAX_SILENCE_MS
                || (_durationMs - _lastBeatAt) > MAX_SILENCE_MS
                || _coveredMs < (_durationMs - durTol).toFloat()
                || _coveredMs > (_durationMs + durTol).toFloat()) {
            iss |= INCOMPLETE;
        }
        if (res.validBeats < 20 || res.artifactPct > 10.0f) {
            iss |= POOR;
        }
        if (_setup != (ONBOARD | LISTENER)) {
            iss |= UNVERIFIED;
        }
        if (_match.identical(_strapCount, _opticalCount)) {
            iss |= DUPLICATE;
        }

        opticalSetup = _setup;
        opticalIssues = iss;
        opticalCallbacks = _callbacks;
        opticalArtPct = res.artifactPct;
        opticalValidBeats = res.validBeats;
        opticalTotalBeats = res.totalBeats;
        if (iss == 0) {
            opticalRmssd = res.rmssd;
            opticalRhr = (res.meanRr > 0.0f) ? (60000.0f / res.meanRr) : null;
        } else {
            opticalRmssd = null;
            opticalRhr = null;
        }
        var rrBuf = _rrBuf;
        _rrBuf = null;
        opticalRr = null;
        if (rrBuf != null && !_rrOverflow && _rrCount > 0) {
            try {
                var slice = rrBuf.slice(0, _rrCount * 2);
                opticalRr = StringUtil.convertEncodedString(slice, {
                    :fromRepresentation => StringUtil.REPRESENTATION_BYTE_ARRAY,
                    :toRepresentation => StringUtil.REPRESENTATION_STRING_BASE64
                }) as String;
            } catch (ex) {
                opticalRr = null;
            }
        }
        _finalized = true;
    }

    public function populateResult(result as HrvModels.HrvMeasurementResult) as Void {
        if (!_finalized) {
            return;
        }
        result.hasOptical = true;
        result.opticalRmssd = opticalRmssd;
        result.opticalRhr = opticalRhr;
        result.opticalArtPct = opticalArtPct;
        result.opticalValidBeats = opticalValidBeats;
        result.opticalTotalBeats = opticalTotalBeats;
        result.opticalSetup = opticalSetup;
        result.opticalIssues = opticalIssues;
        result.opticalCallbacks = opticalCallbacks;
        result.opticalRr = opticalRr;
    }
}

// Type-compatible stand-in: on legacy devices the comparison is never started.
(:lowmem)
class OpticalCompareRecorder {
    public function initialize(artPct as Number) {}
    public function start() as Void {}
    public function stop() as Void {}
    public function resetWindow() as Void {}
    public function observeStrapBeat(rr as Float) as Void {}
    public function hasOpticalBeat() as Boolean { return false; }
    public function rearmListener() as Void {}
    public function tryStartRearm() as Boolean { return false; }
    public function setCaptureRr(enabled as Boolean) as Void {}
    public function beginRecording(seconds as Number) as Void {}
    public function endRecording() as Void {}
    public function checkWarmupRearm(elapsed as Number, warmup as Number) as Boolean { return false; }
    public function populateResult(res as HrvModels.HrvMeasurementResult) as Void {}
}
