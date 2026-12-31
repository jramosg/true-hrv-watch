import Toybox.Application;
import Toybox.Attention;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.Timer;
import Toybox.WatchUi;

class MeasureView extends WatchUi.View {
    const STATE_SEARCHING = 0;
    const STATE_WARMUP = 1;
    const STATE_RECORDING = 2;
    const STATE_STAND_UP = 3;
    const STATE_STANDING = 4;
    const STATE_ERROR_NO_RR = 5;

    private const STAND_TRANSITION_SEC = 15;
    private const SIGNAL_STALE_S = 5;
    // With no strap after HELP_AFTER_S seconds of searching, the search screen
    // says so and its hint line cycles through what usually fixes it,
    // HELP_STEP_S seconds per tip.
    private const HELP_AFTER_S = 20;
    private const HELP_STEP_S = 3;

    protected var _sensorMgr as SensorManager;
    private var _supineCalc as HrvCalculator?;
    private var _standCalc as HrvCalculator? = null;
    protected var _fitRecorder as FitRecorder?;
    private var _optical as OpticalCompareRecorder? = null;
    private var _timer as Timer.Timer? = null;

    private var _state as Number = STATE_SEARCHING;
    private var _isOrtho as Boolean = false;
    private var _artPct as Number = 20;
    private var _warmupSec as Number = 10;
    private var _recordSec as Number = 60;
    private var _orthoPhaseSec as Number = 120;
    private var _guidedBreathing as Boolean = false;
    private var _sensorMode as Number = HrvModels.SENSOR_AUTO;

    private var _askingWatch as Boolean = false;
    private var _watchConfirmed as Boolean = false;

    private var _phaseElapsed as Number = 0;
    private var _searchTicks as Number = 0;
    private var _liveHr as Number = 0;
    private var _liveRr as Float = 0.0f;
    private var _peakStandHr as Number = 0;
    private var _sensorSource as String = "";
    private var _sensorLabel as String = "";
    private var _beatFlash as Boolean = false;
    private var _signalLost as Boolean = false;
    private var _contactLost as Boolean = false;
    private var _noBeatSec as Number = 0;
    private var _dropAlerted as Boolean = false;
    private var _hadBeat as Boolean = false;
    private var _cancelArmed as Boolean = false;
    private var _cancelTicks as Number = 0;
    private var _completed as Boolean = false;
    private var _started as Boolean = false;
    private var _diagnostic as Boolean = false;
    private var _diagnosticStart as Number = 0;
    private var _diagnosticOffset as Number = 0;
    private var _diagnosticResult as HrvModels.HrvMeasurementResult? = null;
    private var _diagnosticStatus as ResourceId = Rez.Strings.DiagnosticSending;
    private var _stopCb as Method? = null;

    // Cached localized strings loaded once in initialize()
    private var _strSearching as String;
    private var _strSearchingShort as String;
    private var _strSearchingHint as String;
    private var _strSearchingHintShort as String;
    private var _strConnected as String;
    private var _strConnectedShort as String;
    private var _strWaitingBeat as String;
    private var _strWaitingBeatShort as String;
    private var _strConnecting as String;
    private var _strReconnecting as String;
    private var _strReconnectingShort as String;
    private var _strCheckContact as String;
    private var _strCheckContactShort as String;
    private var _strBeats as String;
    private var _strCancelConfirm as String;
    private var _strPhaseTitle as String;
    private var _strWarmup as String = "";
    private var _strHoldStill as String = "";
    private var _strStandUp as String = "";
    private var _strStandPrompt as String = "";
    private var _strStanding as String = "";
    private var _strInhale as String = "";
    private var _strExhale as String = "";

    // Lazily cached rare error and help strings (zero heap cost during normal sessions)
    private var _strNoStrap as String? = null;
    private var _strNoStrapShort as String? = null;
    private var _strErrRadioTitle as String? = null;
    private var _strErrRadioPill as String? = null;
    private var _strErrRadioHint as String? = null;
    private var _strErrNoRrTitle as String? = null;
    private var _strErrNoRrDesc as String? = null;
    private var _cachedErrRes as ResourceId? = null;
    private var _cachedErrStr as String? = null;
    private var _cachedTipRes as ResourceId? = null;
    private var _cachedTipText as String? = null;
    private var _cachedTipShort as String? = null;
    private var _strTipUseWatch as String? = null;
    private var _strWatchMode as String? = null;
    private var _strWatchNoIbi as String? = null;

    public function initialize() {
        View.initialize();
        var artPct = AppConfig.getArtifactThresholdPct();
        _artPct = artPct;
        _sensorMode = AppConfig.getSensorMode();
        _isOrtho = (AppConfig.getProtocolType() == HrvModels.PROTOCOL_ORTHO);
        _warmupSec = AppConfig.getWarmupSec();
        _recordSec = AppConfig.getMeasureDurationSec();
        _orthoPhaseSec = AppConfig.getOrthoPhaseSec();
        _guidedBreathing = AppConfig.isGuidedBreathing();

        _strSearching = uiText(Rez.Strings.MeasureSearching);
        _strSearchingShort = uiText(Rez.Strings.MeasureSearchingShort);
        _strSearchingHint = uiText(Rez.Strings.MeasureSearchingHint);
        _strSearchingHintShort = uiText(Rez.Strings.MeasureSearchingHintShort);
        _strConnected = uiText(Rez.Strings.MeasureConnected);
        _strConnectedShort = uiText(Rez.Strings.MeasureConnectedShort);
        _strWaitingBeat = uiText(Rez.Strings.MeasureWaitingBeat);
        _strWaitingBeatShort = uiText(Rez.Strings.MeasureWaitingBeatShort);
        _strConnecting = uiText(Rez.Strings.MeasureConnecting);
        _strReconnecting = uiText(Rez.Strings.MeasureReconnecting);
        _strReconnectingShort = uiText(Rez.Strings.MeasureReconnectingShort);
        _strCheckContact = uiText(Rez.Strings.MeasureCheckContact);
        _strCheckContactShort = uiText(Rez.Strings.MeasureCheckContactShort);
        _strBeats = uiText(Rez.Strings.MeasureBeats);
        _strCancelConfirm = uiText(Rez.Strings.MeasureCancelConfirm);
        if (_warmupSec > 0) {
            _strWarmup = uiText(Rez.Strings.MeasureWarmup);
            _strHoldStill = uiText(Rez.Strings.MeasureHoldStill);
        }
        if (_isOrtho) {
            _strPhaseTitle = uiText(Rez.Strings.MeasureSupine);
            _strStandUp = uiText(Rez.Strings.MeasureStandUp);
            _strStandPrompt = uiText(Rez.Strings.MeasureStandPrompt);
            _strStanding = uiText(Rez.Strings.MeasureStanding);
        } else {
            _strPhaseTitle = uiText(Rez.Strings.MeasureRecording);
        }
        if (_guidedBreathing) {
            _strInhale = uiText(Rez.Strings.MeasureInhale);
            _strExhale = uiText(Rez.Strings.MeasureExhale);
        }

        _supineCalc = new HrvCalculator(artPct);
        _fitRecorder = new FitRecorder();
        _sensorMgr = new SensorManager(self);
    }

    public function enableDiagnostic() as Void {
        _diagnostic = true;
        _isOrtho = false;
        _guidedBreathing = false;
        _warmupSec = 10;
        _recordSec = 60;
        _fitRecorder = null;
        _sensorMgr.disableRememberingSensor();
        if (_sensorMode == HrvModels.SENSOR_WATCH) {
            _sensorMode = HrvModels.SENSOR_AUTO;
        }
        _strPhaseTitle = uiText(HAS_OPTICAL_COMPARE
            ? Rez.Strings.DiagnosticRecording : Rez.Strings.MeasureRecording);
        if (_strWarmup.length() == 0) {
            _strWarmup = uiText(Rez.Strings.MeasureWarmup);
            _strHoldStill = uiText(Rez.Strings.MeasureHoldStill);
        }
    }

    private function canOfferWatch() as Boolean {
        if ((HAS_OPTICAL_COMPARE && _diagnostic) || _hadBeat || _completed || _askingWatch
                || _sensorMode == HrvModels.SENSOR_WATCH) {
            return false;
        }
        return _state == STATE_ERROR_NO_RR || (_state == STATE_SEARCHING &&
            (_searchTicks >= HELP_AFTER_S || _sensorMgr.getStatus() == _sensorMgr.STATUS_ERROR_RADIO));
    }

    public function offerWatch() as Boolean {
        if (HAS_OPTICAL_COMPARE && _diagnostic && _completed) {
            if (_diagnosticStatus == Rez.Strings.MenuSyncFail) {
                uploadDiagnostic();
            }
            return true;
        }
        if (_askingWatch) {
            _askingWatch = false;
            _watchConfirmed = true;
            _sensorMode = HrvModels.SENSOR_WATCH;
            _searchTicks = 0;
            onShow();
            WatchUi.requestUpdate();
            return true;
        }
        if (!canOfferWatch()) { return false; }
        // Release both direct receivers and any optical comparison listener
        // before opening Garmin's single interval stream.
        stopHardware(true);
        _state = STATE_SEARCHING;
        confirmWatch();
        return true;
    }

    private function confirmWatch() as Void {
        _askingWatch = true;
        WatchUi.requestUpdate();
    }

    // Stock confirmation dialogs truncate the warning on small watches.
    private function drawWatchWarning(dc as Graphics.Dc, h as Number) as Void {
        var lines = uiText(Rez.Strings.WatchWarnConfirm);
        var compact = Theme.compact(dc);
        dc.setColor(Theme.TEXT, Graphics.COLOR_TRANSPARENT);
        for (var i = 0; i < 3; i++) {
            var sep = lines.find("|");
            var y = compact ? Theme.slot(dc, 3 + i) : (h * (0.25f + 0.15f * i)).toNumber();
            Theme.drawFitted(dc, y, Graphics.FONT_XTINY,
                sep == null ? lines : lines.substring(0, sep) as String, null);
            if (sep == null) { break; }
            lines = lines.substring(sep + 1, lines.length()) as String;
        }
        dc.setColor(Theme.CYAN, Graphics.COLOR_TRANSPARENT);
        Theme.drawFitted(dc, compact ? Theme.slot(dc, 6) : (h * 0.75f).toNumber(),
            Graphics.FONT_XTINY, uiText(Rez.Strings.HomeStartCue), "START");
    }

    public function onShow() as Void {
        if (_askingWatch || _completed) { return; }
        if (_sensorMode == HrvModels.SENSOR_WATCH && !_watchConfirmed) {
            confirmWatch();
            return;
        }
        if (!_started && !_completed) {
            _started = true;
            _signalLost = false;
            _contactLost = false;
            _noBeatSec = 0;
            _dropAlerted = false;
            _hadBeat = false;
            if (HAS_OPTICAL_COMPARE && _sensorMode != HrvModels.SENSOR_WATCH && (_diagnostic || AppConfig.isOpticalCompareEnabled())) {
                try {
                    var opt = new OpticalCompareRecorder(_artPct);
                    _optical = opt;
                    opt.start();
                } catch (ex) {
                    _optical = null;
                }
            }
            _sensorMgr.start(_sensorMode);
            var t = new Timer.Timer();
            _timer = t;
            t.start(method(:onTick), 1000, true);
            setStopFlush(true);
        }
    }

    public function onHide() as Void {
        if (!_started) { return; }
        if (!_completed && (_state == STATE_SEARCHING || _state == STATE_ERROR_NO_RR || (_state == STATE_WARMUP && !_hadBeat))) {
            if (_state != STATE_SEARCHING) {
                _searchTicks = 0;
            }
            _state = STATE_SEARCHING;
            _phaseElapsed = 0;
            _signalLost = false;
            _contactLost = false;
            _noBeatSec = 0;
            _dropAlerted = false;
            stopHardware(true);
        }
    }

    public function onBackPressed() as Boolean {
        if (HAS_OPTICAL_COMPARE && _diagnostic && _completed) {
            _diagnosticResult = null;
            cancelAndExit();
            return true;
        }
        if (_askingWatch && _sensorMode != HrvModels.SENSOR_WATCH) {
            _askingWatch = false;
            onShow();
            WatchUi.requestUpdate();
            return true;
        }
        if (_state == STATE_SEARCHING || _state == STATE_ERROR_NO_RR) {
            cancelAndExit();
            return true;
        }
        if (_cancelArmed) {
            cancelAndExit();
        } else {
            _cancelArmed = true;
            _cancelTicks = 0;
            WatchUi.requestUpdate();
        }
        return true;
    }

    public function cancelAndExit() as Void {
        _completed = true;
        stopHardware(true);
        _sensorMgr.dispose();
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
    }

    public function onAppStop() as Void {
        if (_completed) {
            _stopCb = null;
            return;
        }
        _completed = true;
        stopHardware(true);
        _stopCb = null;
        _sensorMgr.dispose();
    }

    private function setStopFlush(on as Boolean) as Void {
        var app = Application.getApp();
        if (!(app has :addStopFlush)) {
            return;
        }
        var trueApp = app as TrueHrvApp;
        if (_stopCb != null) {
            trueApp.removeStopFlush(_stopCb as Method);
            _stopCb = null;
        }
        if (on) {
            _stopCb = method(:onAppStop);
            trueApp.addStopFlush(_stopCb as Method);
        }
    }

    private function stopHardware(discardFit as Boolean) as Void {
        setStopFlush(false);
        _started = false;
        var t = _timer;
        if (t != null) {
            t.stop();
            _timer = null;
        }
        _sensorMgr.stop();
        var opt = _optical;
        if (HAS_OPTICAL_COMPARE && opt != null) {
            opt.stop();
            if (discardFit) {
                _optical = null;
            }
        }
        if (discardFit) {
            var fit = _fitRecorder;
            if (fit != null) {
                fit.discard();
            }
            Cloud.go(Cloud.OP_DISCARD, null, null);
        }
    }

    // --- SensorManager callbacks ---

    public function onSensorStatusChanged(status as Number, source as String, label as String) as Void {
        _sensorSource = source;
        _sensorLabel = label;

        if (status == _sensorMgr.STATUS_ERROR_NO_RR) {
            if (!isActivePhase()) {
                var wasErr = (_state == STATE_ERROR_NO_RR);
                _state = STATE_ERROR_NO_RR;
                _signalLost = false;
                _contactLost = false;
                _noBeatSec = 0;
                _dropAlerted = false;
                if (!wasErr) {
                    vibratePulse(80, 250);
                }
            }
        } else if (_state == STATE_ERROR_NO_RR && (status == _sensorMgr.STATUS_SEARCHING || status == _sensorMgr.STATUS_CONNECTED)) {
            _state = STATE_SEARCHING;
            _searchTicks = 0;
            _signalLost = false;
            _contactLost = false;
            _noBeatSec = 0;
            _dropAlerted = false;
        } else if (status == _sensorMgr.STATUS_SEARCHING && (_state == STATE_WARMUP || _state == STATE_RECORDING) && !_hadBeat) {
            var fit = _fitRecorder;
            if (fit != null) {
                fit.discard();
            }
            Cloud.go(Cloud.OP_DISCARD, null, null);
            (_supineCalc as HrvCalculator).reset();
            var optReset = _optical;
            if (HAS_OPTICAL_COMPARE && optReset != null) {
                optReset.resetWindow();
            }
            _state = STATE_SEARCHING;
            _searchTicks = 0;
            _phaseElapsed = 0;
            _liveHr = 0;
            _liveRr = 0.0f;
            _beatFlash = false;
            _signalLost = false;
            _contactLost = false;
            _noBeatSec = 0;
            _dropAlerted = false;
        } else if (status == _sensorMgr.STATUS_SEARCHING && isActivePhase()) {
            markSignalLost();
        }
        WatchUi.requestUpdate();
    }

    public function onSensorBeat(hrBpm as Number, rrMs as Float, source as String, label as String) as Void {
        if (_state == STATE_SEARCHING) {
            if (!HrvCalculator.isValidRr(rrMs)) {
                return;
            }
            if (_warmupSec > 0) {
                vibratePulse(60, 120);
            }
            enterWarmupOrRecording();
            // With zero warmup this beat enters the normal recording path.
        }

        // Rejected watch intervals count as artifacts, not signal recovery.
        var liveBeat = _sensorMode != HrvModels.SENSOR_WATCH
            || HrvCalculator.isValidRr(rrMs);
        if (liveBeat) {
            _liveHr = hrBpm;
            _liveRr = rrMs;
            _sensorSource = source;
            _sensorLabel = label;
            _beatFlash = !_beatFlash;
            _hadBeat = true;
            _noBeatSec = 0;
            _signalLost = false;
            _contactLost = false;
            _dropAlerted = false;
        }

        if (_state == STATE_RECORDING) {
            (_supineCalc as HrvCalculator).addBeat(rrMs);
            var optBeat = _optical;
            if (HAS_OPTICAL_COMPARE && optBeat != null) {
                optBeat.observeStrapBeat(rrMs);
            }
            drainCalc(_supineCalc as HrvCalculator, source, !(HAS_OPTICAL_COMPARE && _diagnostic));
        } else if (_state == STATE_STAND_UP) {
            if (liveBeat && hrBpm > _peakStandHr) {
                _peakStandHr = hrBpm;
            }
            Cloud.go(Cloud.OP_BEAT, rrMs, liveBeat);
        } else if (_state == STATE_STANDING) {
            // WATCH derives BPM from the interval itself. Only accepted
            // standing intervals may contribute to its peak (standRes.maxHr).
            if (_sensorMode != HrvModels.SENSOR_WATCH &&
                    _phaseElapsed <= 30 && hrBpm > _peakStandHr) {
                _peakStandHr = hrBpm;
            }
            (_standCalc as HrvCalculator).addBeat(rrMs);
            drainCalc(_standCalc as HrvCalculator, source, true);
        }
        WatchUi.requestUpdate();
    }

    private function drainCalc(calc as HrvCalculator, source as String, writeFit as Boolean) as Void {
        var n = calc.getEmitCount();
        for (var i = 0; i < n; i++) {
            var rr = calc.getEmitRr(i);
            var kept = calc.getEmitKept(i);
            Cloud.go(Cloud.OP_BEAT, rr, kept);
            if (kept && writeFit) {
                recordAcceptedBeat(rr, source);
            }
        }
        calc.clearEmitted();
    }

    private function recordAcceptedBeat(rrMs as Float, source as String) as Void {
        if (source.equals(HrvModels.SRC_BLE)) {
            _sensorMgr.noteRecordedBleBeat();
        }
        (_fitRecorder as FitRecorder).recordBeat(rrMs);
    }

    public function onSensorBeatGap() as Void {
        if (_state == STATE_RECORDING) {
            var sc = _supineCalc as HrvCalculator;
            sc.addGap();
            drainCalc(sc, _sensorSource, !(HAS_OPTICAL_COMPARE && _diagnostic));
            Cloud.go(Cloud.OP_GAP, null, null);
        } else if (_state == STATE_STANDING) {
            var stc = _standCalc as HrvCalculator;
            stc.addGap();
            drainCalc(stc, _sensorSource, true);
            Cloud.go(Cloud.OP_GAP, null, null);
        }
    }

    public function onSensorContactChanged(contactLost as Boolean) as Void {
        var wasLost = _contactLost;
        _contactLost = contactLost;
        if (contactLost) {
            _signalLost = false;
            _liveHr = 0;
            _liveRr = 0.0f;
            _beatFlash = false;
            if (!wasLost && isActivePhase()) {
                vibratePulse(50, 120);
            }
        } else if (wasLost) {
            _noBeatSec = 0;
        }
        WatchUi.requestUpdate();
    }

    private function enterWarmupOrRecording() as Void {
        _phaseElapsed = 0;
        if (_warmupSec > 0) {
            _state = STATE_WARMUP;
        } else {
            startSupineRecording();
        }
    }

    private function startSupineRecording() as Void {
        _state = STATE_RECORDING;
        _phaseElapsed = 0;
        (_supineCalc as HrvCalculator).reset();
        Cloud.go(Cloud.OP_BEGIN, null, null);
        if (HAS_OPTICAL_COMPARE && _diagnostic) {
            _diagnosticStart = Time.now().value();
            var clock = System.getClockTime();
            _diagnosticOffset = (clock.timeZoneOffset + clock.dst) / 60;
        } else {
            (_fitRecorder as FitRecorder).start(_isOrtho, _optical != null);
        }
        var opt = _optical;
        if (HAS_OPTICAL_COMPARE && opt != null) {
            if (!opt.hasPreRecordCallbacks()) {
                opt.rearmListener();
            }
            var cloudState = [0] as Array<Number>;
            Cloud.go(Cloud.OP_STATUS, cloudState, null);
            opt.setCaptureRr(_diagnostic || cloudState[0] >= 2);
            opt.beginRecording(_isOrtho ? _orthoPhaseSec : _recordSec);
        }
        vibratePulse(70, 150);
    }

    private function isActivePhase() as Boolean {
        return (_state == STATE_WARMUP || _state == STATE_RECORDING
            || _state == STATE_STAND_UP || _state == STATE_STANDING);
    }

    public function signalLost() as Boolean {
        return _signalLost;
    }

    private function markSignalLost() as Void {
        _signalLost = true;
        _contactLost = false;
        _liveHr = 0;
        _liveRr = 0.0f;
        _beatFlash = false;
        if (!_dropAlerted) {
            _dropAlerted = true;
            vibratePulse(50, 120);
        }
    }

    public function onTick() as Void {
        _sensorMgr.tick();
        if (_cancelArmed) {
            _cancelTicks += 1;
            if (_cancelTicks >= 3) {
                _cancelArmed = false;
                _cancelTicks = 0;
            }
        }
        if (isActivePhase()) {
            _noBeatSec += 1;
            if (_noBeatSec >= SIGNAL_STALE_S && !_signalLost && !_contactLost) {
                markSignalLost();
            }
        }

        if (_state == STATE_SEARCHING) {
            _searchTicks += 1;
            if (_searchTicks % 12 == 0) {
                _sensorMgr.ensureSearching(_sensorMode);
            }
        } else if (_state == STATE_WARMUP) {
            _phaseElapsed += 1;
            var optWarm = _optical;
            if (HAS_OPTICAL_COMPARE && optWarm != null) {
                optWarm.checkWarmupRearm(_phaseElapsed, _warmupSec);
            }
            if (_phaseElapsed >= _warmupSec) {
                startSupineRecording();
            }
        } else if (_state == STATE_RECORDING) {
            _phaseElapsed += 1;
            var target = _isOrtho ? _orthoPhaseSec : _recordSec;
            if (_phaseElapsed >= target) {
                if (_isOrtho) {
                    var optSup = _optical;
                    if (HAS_OPTICAL_COMPARE && optSup != null) {
                        optSup.endRecording();
                        optSup.stop();
                    }
                    _state = STATE_STAND_UP;
                    _phaseElapsed = 0;
                    // The last supine HR is not a standing peak. In Watch
                    // mode, wait for a beat after the stand-up cue.
                    _peakStandHr = (_sensorMode == HrvModels.SENSOR_WATCH)
                        ? 0 : _liveHr;
                    var scPhase = _supineCalc as HrvCalculator;
                    scPhase.flush();
                    drainCalc(scPhase, _sensorSource, true);
                    (_fitRecorder as FitRecorder).markLap();
                    Cloud.go(Cloud.OP_PHASE, null, null);
                    vibrateDouble();
                } else {
                    finishMeasurement();
                    return;
                }
            }
        } else if (_state == STATE_STAND_UP) {
            _phaseElapsed += 1;
            if (_phaseElapsed >= STAND_TRANSITION_SEC) {
                _state = STATE_STANDING;
                _phaseElapsed = 0;
                _standCalc = new HrvCalculator(_artPct);
                Cloud.go(Cloud.OP_PHASE, null, null);
                vibratePulse(70, 160);
            }
        } else if (_state == STATE_STANDING) {
            _phaseElapsed += 1;
            if (_phaseElapsed >= _orthoPhaseSec) {
                finishMeasurement();
                return;
            }
        }

        WatchUi.requestUpdate();
    }

    protected function measurementResult() as HrvModels.HrvMeasurementResult {
        var dur = _isOrtho ? _orthoPhaseSec : _recordSec;
        var result = (_supineCalc as HrvCalculator).computeResult(dur, _sensorSource, _sensorLabel);
        if (_isOrtho) {
            var standRes = (_standCalc as HrvCalculator).computeResult(
                _orthoPhaseSec, _sensorSource, _sensorLabel);
            result = HrvCalculator.attachOrthostatic(result, standRes, _peakStandHr);
        }
        return result;
    }

    private function finishDiagnostic() as Void {
        _completed = true;
        var opt = _optical;
        if (opt != null) {
            opt.endRecording();
        }
        stopHardware(false);
        _sensorMgr.dispose();
        vibrateDouble();
        var scDiag = _supineCalc;
        if (scDiag != null) {
            scDiag.flush();
            drainCalc(scDiag, _sensorSource, false);
        }
        _supineCalc = null;

        var result = new HrvModels.HrvMeasurementResult();
        result.durationSec = _recordSec;
        result.sensorType = _sensorSource;
        if (opt != null) {
            opt.populateResult(result);
        }
        _optical = null;
        if (!result.hasOptical) {
            Cloud.go(Cloud.OP_DISCARD, null, null);
            _diagnosticStatus = Rez.Strings.DiagnosticUnavailable;
            WatchUi.requestUpdate();
            return;
        }
        Cloud.go(Cloud.OP_FINISH, null, null);
        _diagnosticResult = result;
        uploadDiagnostic();
    }

    private function uploadDiagnostic() as Void {
        _diagnosticStatus = Rez.Strings.DiagnosticSending;
        Cloud.go(Cloud.OP_DIAGNOSTIC,
            [_diagnosticResult, _diagnosticStart, _diagnosticOffset, _artPct],
            method(:onDiagnosticUpload));
        WatchUi.requestUpdate();
    }

    public function onDiagnosticUpload(
        code as Number, data as Dictionary or String or Null
    ) as Void {
        if (_diagnosticResult == null) { return; }
        var sent = code == 200;
        _diagnosticStatus = sent ? Rez.Strings.DiagnosticSent : Rez.Strings.MenuSyncFail;
        if (sent) {
            _diagnosticResult = null;
            Cloud.go(Cloud.OP_DISCARD, null, null);
        }
        WatchUi.requestUpdate();
    }

    protected function finishMeasurement() as Void {
        if (HAS_OPTICAL_COMPARE && _diagnostic) {
            finishDiagnostic();
            return;
        }
        _completed = true;
        var sensorModel = _sensorMgr.getReadingModel();
        var opt = _optical;
        if (HAS_OPTICAL_COMPARE && opt != null) {
            opt.endRecording();
        }
        stopHardware(false);
        _sensorMgr.dispose();
        if (_isOrtho && _standCalc != null) {
            var stcEnd = _standCalc as HrvCalculator;
            stcEnd.flush();
            drainCalc(stcEnd, _sensorSource, true);
        } else if (_supineCalc != null) {
            var scEnd = _supineCalc as HrvCalculator;
            scEnd.flush();
            drainCalc(scEnd, _sensorSource, true);
        }
        (_fitRecorder as FitRecorder).stopRecording();
        vibrateDouble();

        var result = measurementResult();
        result.sensorModel = sensorModel;
        // The beat buffers are no longer needed while loading the baseline.
        _supineCalc = null;
        _standCalc = null;
        if (HAS_OPTICAL_COMPARE && opt != null) {
            opt.populateResult(result);
            _optical = null;
        }

        if (result.quality == HrvModels.QUALITY_POOR) {
            (_fitRecorder as FitRecorder).discard();
            _fitRecorder = null;
            // Linked watches upload complete POOR captures (>=20 beats) for Lab
            // beat-timing inspection only; the server never includes them in baselines.
            var cloudState = [0] as Array<Number>;
            Cloud.go(Cloud.OP_STATUS, cloudState, null);
            if (cloudState[0] >= 2 && result.totalBeats >= 20) {
                Cloud.go(Cloud.OP_FINISH, null, null);
                var poorRec = HrvModels.DailyRecord.fromResult(result, Time.now());
                poorRec.advice = HrvModels.ADVICE_BUILDING;
                poorRec.score = 1.0f;
                Cloud.go(Cloud.OP_ENQUEUE, poorRec, result);
                Cloud.go(Cloud.OP_FLUSH, null, null);
            } else {
                Cloud.go(Cloud.OP_DISCARD, null, null);
            }
            WatchUi.switchToView(new PoorSignalView(result), new PoorSignalDelegate(), WatchUi.SLIDE_LEFT);
            return;
        }

        // Save FIT immediately at measurement end so session duration and RR chart exclude check-in time.
        // FIT readiness uses provisional (tag-less) advice; history/SummaryView re-evaluate with tags.
        var provisional = HrvModels.DailyRecord.fromResult(result, Time.now());
        var history = HistoryStore.loadAll();
        var status = BaselineEngine.evaluate(provisional, history);
        result.score = status.score;
        Cloud.go(Cloud.OP_FINISH, null, null);
        var fitSaved = (_fitRecorder as FitRecorder).finishAndSave(result, status.adviceCode);
        // Release the session fields before serializing seven days on 128 KB devices.
        _fitRecorder = null;

        if (!AppConfig.isWatchCheckinEnabled()) {
            QuestionnaireDelegate.finalizeDirect(result, fitSaved, provisional, status, history);
            return;
        }
        var qView = new QuestionnaireView(result);
        var qDelegate = new QuestionnaireDelegate(qView, result, fitSaved);
        WatchUi.switchToView(qView, qDelegate, WatchUi.SLIDE_LEFT);
        if (!qDelegate.hasSteps()) {
            qDelegate.openTagsMenu();
        }
    }

    private function drawDiagnosticStatus(dc as Graphics.Dc) as Void {
        var h = dc.getHeight();
        dc.setColor(Theme.BG, Theme.BG);
        dc.clear();
        Theme.drawLabel(dc, (h * 0.30f).toNumber(), Theme.CYAN,
            _strPhaseTitle, null);
        Theme.drawLabel(dc, (h * 0.45f).toNumber(), Theme.TEXT,
            uiText(_diagnosticStatus), null);
        if (_diagnosticStatus == Rez.Strings.MenuSyncFail) {
            Theme.drawLabel(dc, (h * 0.62f).toNumber(), Theme.MUTED,
                uiText(Rez.Strings.DiagnosticRetry), null);
        }
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        if (_completed) {
            if (HAS_OPTICAL_COMPARE && _diagnostic) {
                drawDiagnosticStatus(dc);
            }
            return;
        }
        Theme.enableAA(dc);

        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var cy = h / 2;
        var minDim = (w < h) ? w : h;
        var penW = (minDim * 0.032f).toNumber();
        if (penW < 6) { penW = 6; }

        dc.setColor(Theme.BG, Theme.BG);
        dc.clear();

        if (_askingWatch) {
            drawWatchWarning(dc, h);
            return;
        }
        if (_sensorMode == HrvModels.SENSOR_WATCH &&
                (_state == STATE_SEARCHING || _state == STATE_ERROR_NO_RR)) {
            drawWatchSearching(dc, h);
            return;
        }
        if (_state == STATE_ERROR_NO_RR) {
            drawNoRrError(dc, cx, cy, h, minDim, penW);
            if (canOfferWatch()) { drawWatchShortcut(dc, h); }
            return;
        }

        if (_state == STATE_SEARCHING) {
            drawSearching(dc, cx, cy, w, h, minDim);
            return;
        }

        if (_state == STATE_WARMUP) {
            var prog = (_warmupSec > 0) ? (_phaseElapsed.toFloat() / _warmupSec.toFloat()) : 1.0f;
            Theme.drawProgressRing(dc, cx, cy, (minDim / 2) - penW, penW, prog, Theme.BLUE);
            drawSensorBadge(dc, cx, h);

            Theme.drawLabel(dc, Theme.compact(dc) ? Theme.slot(dc, 0) : (h * 0.25f).toNumber(), Theme.BLUE, _strWarmup, null);

            var rem = _warmupSec - _phaseElapsed;
            Theme.drawHeroMetric(dc, cx, Theme.compact(dc) ? (Theme.slot(dc, 3) - 6) : (h * 0.40f).toNumber(), rem.toString(), "s", Theme.TEXT, Theme.MUTED, minDim);

            drawLiveHrRr(dc, cx, h);
            var warmFootY = Theme.compact(dc) ? Theme.slot(dc, 5) : (h * ((Theme.isWide(minDim)) ? 0.76f : 0.80f)).toNumber();
            if (_cancelArmed) {
                Theme.drawLabel(dc, warmFootY, Theme.RED, _strCancelConfirm, null);
            } else if (_contactLost) {
                Theme.drawLabel(dc, warmFootY, Theme.AMBER, _strCheckContact, _strCheckContactShort);
            } else {
                Theme.drawLabel(dc, warmFootY, Theme.MUTED, _strHoldStill, null);
            }
            return;
        }

        if (_state == STATE_STAND_UP) {
            var progStand = _phaseElapsed.toFloat() / STAND_TRANSITION_SEC.toFloat();
            Theme.drawProgressRing(dc, cx, cy, (minDim / 2) - penW, penW + 1, progStand, Theme.AMBER);
            if (_signalLost) {
                drawReconnectingBanner(dc, h);
            }

            dc.setColor(Theme.AMBER, Graphics.COLOR_TRANSPARENT);
            Theme.drawFitted(dc, Theme.compact(dc) ? Theme.slot(dc, 0) : (h * 0.24f).toNumber(), Graphics.FONT_SMALL, _strStandUp, null);

            var remStand = STAND_TRANSITION_SEC - _phaseElapsed;
            Theme.drawHeroMetric(dc, cx, Theme.compact(dc) ? (Theme.slot(dc, 3) - 6) : (h * 0.41f).toNumber(), remStand.toString(), "s", Theme.TEXT, Theme.AMBER, minDim);

            var standPromptY = Theme.compact(dc) ? (Theme.slot(dc, 4) - 3) : (h * 0.61f).toNumber();
            if (_signalLost) {
                drawLiveHrRr(dc, cx, h);
            } else if (_cancelArmed) {
                Theme.drawLabel(dc, standPromptY, Theme.RED, _strCancelConfirm, null);
            } else if (_contactLost) {
                Theme.drawLabel(dc, standPromptY, Theme.AMBER, _strCheckContact, _strCheckContactShort);
            } else {
                Theme.drawLabel(dc, standPromptY, Theme.MUTED, _strStandPrompt, null);
            }

            var standHrStr = (!_signalLost && _liveHr > 0) ? _liveHr.toString() : "--";
            var peakHrStr = (_peakStandHr > 0) ? _peakStandHr.toString() : "--";
            Theme.drawPillBadge(
                dc, cx, Theme.compact(dc) ? (Theme.slot(dc, 5) + 3) : (h * 0.77f).toNumber(),
                "HR " + standHrStr + "  •  Peak " + peakHrStr,
                Theme.SURFACE, Theme.AMBER, Theme.CYAN, Graphics.FONT_XTINY
            );
            return;
        }

        // STATE_RECORDING or STATE_STANDING
        var targetSec = (_state == STATE_STANDING || _isOrtho) ? _orthoPhaseSec : _recordSec;
        var progRec = (_phaseElapsed.toFloat() / targetSec.toFloat());
        var ringClr = (_state == STATE_STANDING) ? Theme.CYAN : Theme.GREEN;
        Theme.drawProgressRing(dc, cx, cy, (minDim / 2) - penW, penW, progRec, ringClr);

        if (_guidedBreathing && _state == STATE_RECORDING) {
            drawBreathingCue(dc, cx, cy, h, minDim, penW);
        } else {
            drawSensorBadge(dc, cx, h);
        }

        var phaseTitle = (_state == STATE_STANDING) ? _strStanding : _strPhaseTitle;
        Theme.drawLabel(dc, Theme.compact(dc) ? Theme.slot(dc, 0) : (h * 0.24f).toNumber(), ringClr, phaseTitle, null);

        var remSec = targetSec - _phaseElapsed;
        if (remSec < 0) { remSec = 0; }
        var mins = remSec / 60;
        var secs = remSec % 60;
        var timeStr = mins.toString() + ":" + secs.format("%02d");

        Theme.drawHeroMetric(dc, cx, Theme.compact(dc) ? (Theme.slot(dc, 3) - 6) : (h * 0.39f).toNumber(), timeStr, "", Theme.TEXT, Theme.TEXT, minDim);

        drawLiveHrRr(dc, cx, h);

        var activeCalc = ((_state == STATE_STANDING) ? _standCalc : _supineCalc) as HrvCalculator;
        var liveRmssd = activeCalc.getLiveRmssd();
        var rmssdTxt = (liveRmssd > 0.0f) ? ("rMSSD " + liveRmssd.format("%.0f") + " ms") : "rMSSD --";
        Theme.drawPillBadge(
            dc, cx, Theme.compact(dc) ? (Theme.slot(dc, 5) - 2) : (h * 0.69f).toNumber(),
            rmssdTxt, Theme.SURFACE, Theme.BORDER, Theme.CYAN, Graphics.FONT_XTINY
        );

        var footY = Theme.compact(dc) ? Theme.slot(dc, 6) : (h * ((Theme.isWide(minDim)) ? 0.80f : 0.83f)).toNumber();
        if (_cancelArmed) {
            Theme.drawLabel(dc, footY, Theme.RED, _strCancelConfirm, null);
        } else if (_contactLost) {
            Theme.drawLabel(dc, footY, Theme.AMBER, _strCheckContact, _strCheckContactShort);
        } else {
            var statsTxt = activeCalc.getValidBeats().toString() + " " +
                _strBeats + " • " +
                activeCalc.getArtifactCount().toString() + " art";
            Theme.drawLabel(dc, footY, Theme.MUTED, statsTxt, null);
        }
    }

    private function drawWatchSearching(dc as Graphics.Dc, h as Number) as Void {
        var err = _state == STATE_ERROR_NO_RR;
        if (_strWatchMode == null) {
            _strWatchMode = uiText(Rez.Strings.SetModeWatch);
        }
        var hintStr = _strWaitingBeat;
        if (err) {
            if (_strWatchNoIbi == null) {
                _strWatchNoIbi = uiText(Rez.Strings.MeasureWatchNoIbi);
            }
            hintStr = _strWatchNoIbi as String;
        }
        dc.setColor(err ? Theme.RED : Theme.CYAN, Graphics.COLOR_TRANSPARENT);
        Theme.drawFitted(dc, Theme.compact(dc) ? Theme.slot(dc, 3) : (h * 0.39f).toNumber(),
            Graphics.FONT_SMALL, _strWatchMode as String, HrvModels.SRC_WATCH);
        Theme.drawLabel(dc, Theme.compact(dc) ? Theme.slot(dc, 4) : (h * 0.55f).toNumber(),
            Theme.TEXT, hintStr, null);
    }

    private function drawSearching(dc as Graphics.Dc, cx as Number, cy as Number, w as Number, h as Number, minDim as Number) as Void {
        var compact = Theme.compact(dc);
        var connected = (_sensorMgr.getStatus() == _sensorMgr.STATUS_CONNECTED);
        var accent = connected ? Theme.GREEN : Theme.CYAN;
        var antOn = _sensorMgr.isAntActive();
        var bleOn = _sensorMgr.isBleActive();
        var noRadio = (!antOn && !bleOn) || (_sensorMgr.getStatus() == _sensorMgr.STATUS_ERROR_RADIO);

        if (noRadio) {
            if (_strErrRadioTitle == null) {
                _strErrRadioTitle = uiText(Rez.Strings.MeasureErrRadioTitle);
                _strErrRadioPill = uiText(Rez.Strings.MeasureErrRadioPill);
                _strErrRadioHint = uiText(Rez.Strings.MeasureErrRadioHint);
            }
            if (!compact) {
                dc.setPenWidth(2);
                dc.setColor(Theme.RED, Graphics.COLOR_TRANSPARENT);
                dc.drawCircle(cx, cy, (minDim * 0.45f).toNumber());
            }
            dc.setColor(Theme.RED, Graphics.COLOR_TRANSPARENT);
            Theme.drawFitted(dc, compact ? Theme.slot(dc, 0) : (h * 0.24f).toNumber(), Graphics.FONT_SMALL,
                _strErrRadioTitle as String, null);

            Theme.drawPillBadge(
                dc, cx, compact ? Theme.slot(dc, 3) : (h * 0.54f).toNumber(),
                _strErrRadioPill as String,
                Theme.SURFACE, Theme.RED, Theme.TEXT, Graphics.FONT_XTINY
            );

            Theme.drawLabel(dc, compact ? Theme.slot(dc, 5) : (h * 0.74f).toNumber(), Theme.MUTED, _strErrRadioHint as String, null);

            if (canOfferWatch()) {
                drawWatchShortcut(dc, h);
            } else {
                var radioErrTxt = connected ? null : lastSearchError();
                if (radioErrTxt != null) {
                    Theme.drawLabel(dc, compact ? Theme.slot(dc, 6) : (h * 0.86f).toNumber(), Theme.AMBER, radioErrTxt, null);
                }
            }
            return;
        }

        var step = _searchTicks % 3;
        dc.setPenWidth(2);
        if (!compact) {
            dc.setColor((step == 0) ? accent : Theme.SUBTLE_RING, Graphics.COLOR_TRANSPARENT);
            dc.drawCircle(cx, cy, (minDim * 0.24f).toNumber());
            dc.setColor((step == 1) ? accent : Theme.SUBTLE_RING, Graphics.COLOR_TRANSPARENT);
            dc.drawCircle(cx, cy, (minDim * 0.35f).toNumber());
            dc.setColor((step == 2) ? accent : Theme.SUBTLE_RING, Graphics.COLOR_TRANSPARENT);
            dc.drawCircle(cx, cy, (minDim * 0.45f).toNumber());
        }

        var blePhase = _sensorMgr.getBlePhase();
        var bleBusy = (blePhase == BLE_CONNECT || blePhase == BLE_ENABLE
            || blePhase == BLE_RECONNECT);
        var help = (_searchTicks >= HELP_AFTER_S) && !connected;
        var title = _strSearching;
        var titleShort = _strSearchingShort;
        if (connected) {
            title = _strConnected;
            titleShort = _strConnectedShort;
        } else if (help) {
            if (_strNoStrap == null) {
                _strNoStrap = uiText(Rez.Strings.MeasureNoStrap);
                _strNoStrapShort = uiText(Rez.Strings.MeasureNoStrapShort);
            }
            title = _strNoStrap as String;
            titleShort = _strNoStrapShort as String;
        }
        dc.setColor(Theme.TEXT, Graphics.COLOR_TRANSPARENT);
        Theme.drawFitted(dc, compact ? Theme.slot(dc, 0) : (h * 0.24f).toNumber(), Graphics.FONT_SMALL,
            title, titleShort);

        if (!compact) {
            Theme.drawEcgPulse(dc, cx, (h * 0.44f).toNumber(), (w * 0.48f).toNumber(), (h * 0.08f).toNumber(), accent);
        }

        var radios = "";
        if (antOn) {
            var pinId = _sensorMgr.getPinnedAntId();
            var pinRem = _sensorMgr.getAntPinRemainingSec();
            if (pinId > 0 && pinRem > 0) {
                if (compact) {
                    radios = "#" + pinId.toString() + (bleOn ? "" : (" " + pinRem.toString() + "s"));
                } else {
                    radios = "ANT+ #" + pinId.toString() + (bleOn ? "" : (" (" + pinRem.toString() + "s)"));
                }
            } else {
                radios = "ANT+";
            }
        }
        if (bleOn) {
            if (radios.length() > 0) {
                radios += compact ? "•" : "  •  ";
            }
            radios += "BLE";
        }
        var badge = radios;
        if (connected && _sensorLabel.length() > 0) {
            badge = _sensorLabel;
            if (badge.length() > 18) {
                var sub = badge.substring(0, 18);
                if (sub != null) { badge = sub; }
            }
        }
        // Reserve both 14 px pill paddings and space for the outer ring.
        var maxBadge = (w * 0.86f).toNumber() - 28;
        if (dc.getTextWidthInPixels(badge, Graphics.FONT_XTINY) > maxBadge) {
            if (!connected) {
                badge = antOn ? (bleOn ? "ANT+ / BLE" : "ANT+") : "BLE";
            } else {
                while (badge.length() > 1 &&
                        dc.getTextWidthInPixels(badge, Graphics.FONT_XTINY) > maxBadge) {
                    var shorter = badge.substring(0, badge.length() - 1);
                    if (shorter == null) { break; }
                    badge = shorter;
                }
            }
        }
        Theme.drawPillBadge(
            dc, cx, compact ? Theme.slot(dc, 3) : (h * 0.61f).toNumber(),
            badge, Theme.SURFACE, accent, accent, Graphics.FONT_XTINY
        );

        // While connected without a beat yet, or while a BLE device is
        // connecting, show that state instead of the generic search hint.
        var hint = "";
        var hintShort = null as String?;
        if (connected) {
            hint = _strWaitingBeat;
            hintShort = _strWaitingBeatShort;
        } else if (help) {
            var tip = searchTip((_searchTicks - HELP_AFTER_S) / HELP_STEP_S);
            if (tip != null) {
                if (_cachedTipRes != tip[0]) {
                    _cachedTipRes = tip[0];
                    _cachedTipText = uiText(tip[0]);
                    _cachedTipShort = uiText(tip[1]);
                }
                hint = _cachedTipText as String;
                hintShort = _cachedTipShort;
            } else {
                hint = _strSearchingHint;
                hintShort = _strSearchingHintShort;
            }
        } else if (bleBusy) {
            hintShort = _strConnecting;
            hint = _strConnecting + " " + _sensorMgr.getBleName();
        } else {
            hint = _strSearchingHint;
            hintShort = _strSearchingHintShort;
        }
        Theme.drawLabel(dc, compact ? Theme.slot(dc, 5) : (h * 0.76f).toNumber(), Theme.MUTED, hint, hintShort);

        if (canOfferWatch()) {
            drawWatchShortcut(dc, h);
        } else if (!bleBusy) {
            var errTxt = connected ? null : lastSearchError();
            if (errTxt != null) {
                Theme.drawLabel(dc, compact ? Theme.slot(dc, 6) : (h * 0.87f).toNumber(), Theme.AMBER, errTxt, null);
            }
        } else if (help) {
            Theme.drawLabel(dc, compact ? Theme.slot(dc, 6) : (h * 0.87f).toNumber(), Theme.MUTED, _strConnecting + " " + _sensorMgr.getBleName(), _strConnecting);
        }
    }

    private function drawWatchShortcut(dc as Graphics.Dc, h as Number) as Void {
        if (_strTipUseWatch == null) {
            _strTipUseWatch = uiText(Rez.Strings.TipUseWatch);
        }
        Theme.drawLabel(dc, Theme.compact(dc) ? Theme.slot(dc, 6) : (h * 0.86f).toNumber(),
            Theme.CYAN, _strTipUseWatch as String, "START: WATCH");
    }

    private function lastSearchError() as String? {
        var resId = null as ResourceId?;
        var bleErr = _sensorMgr.getLastBleError();
        if (_sensorMode != HrvModels.SENSOR_ANT && bleErr != BLE_E_NONE) {
            if (bleErr == BLE_E_PROFILE) { resId = Rez.Strings.ErrBleProfile; }
            else if (bleErr == BLE_E_SCAN) { resId = Rez.Strings.ErrBleScan; }
            else if (bleErr == BLE_E_PAIR) { resId = Rez.Strings.ErrBlePair; }
            else if (bleErr == BLE_E_CONNECT) { resId = Rez.Strings.ErrBleConnect; }
            else if (bleErr == BLE_E_SERVICE) { resId = Rez.Strings.ErrBleService; }
            else if (bleErr == BLE_E_WRITE) { resId = Rez.Strings.ErrBleWrite; }
            else if (bleErr == BLE_E_DROP) { resId = Rez.Strings.ErrBleDrop; }
        }
        if (resId == null && _sensorMode != HrvModels.SENSOR_BLE) {
            var antErr = _sensorMgr.getLastAntError();
            if (antErr == ANT_E_OPEN) { resId = Rez.Strings.ErrAntOpen; }
            else if (antErr == ANT_E_REOPEN) { resId = Rez.Strings.ErrAntReopen; }
        }
        if (resId != null) {
            if (_cachedErrRes != resId) {
                _cachedErrRes = resId;
                _cachedErrStr = uiText(resId);
            }
            return _cachedErrStr;
        }
        return null;
    }

    // Tip `step` of the no-strap help as [text, short text], or null for the
    // usual hint (never returned while the help cycle runs). A strap held by the phone over Bluetooth does not advertise,
    // and an HRM-Pro/HRM 600 class strap also sends ANT+, so Auto and BLE Only
    // suggest the phone and ANT+ Only. ANT+ Only, which no phone can block,
    // suggests Auto for a Bluetooth-only strap (Polar H7) instead.
    private function searchTip(step as Number) as Array<ResourceId>? {
        var antOnly = (_sensorMode == HrvModels.SENSOR_ANT);
        var i = 1 + step % (antOnly ? 2 : 3);
        if (i == 1) {
            return antOnly
                ? [Rez.Strings.TipModeAuto, Rez.Strings.SetModeAuto]
                : [Rez.Strings.TipPhoneBt, Rez.Strings.TipPhoneBtShort];
        }
        if (i == 2 && !antOnly) {
            return [Rez.Strings.TipModeAnt, Rez.Strings.SetModeAnt];
        }
        if (i >= 2) {
            return [Rez.Strings.TipWetPads, Rez.Strings.TipWetPadsShort];
        }
        return null;
    }

    private function drawNoRrError(dc as Graphics.Dc, cx as Number, cy as Number, h as Number, minDim as Number, penW as Number) as Void {
        if (_strErrNoRrTitle == null) {
            _strErrNoRrTitle = uiText(Rez.Strings.MeasureErrNoRrTitle);
            _strErrNoRrDesc = uiText(Rez.Strings.MeasureErrNoRrDesc);
        }
        Theme.drawProgressRing(dc, cx, cy, (minDim / 2) - penW, penW, 1.0f, Theme.RED);
        dc.setColor(Theme.RED, Graphics.COLOR_TRANSPARENT);
        Theme.drawFitted(dc, Theme.compact(dc) ? Theme.slot(dc, 0) : (h * 0.29f).toNumber(), Graphics.FONT_SMALL, _strErrNoRrTitle as String, null);

        Theme.drawPillBadge(
            dc, cx, Theme.compact(dc) ? Theme.slot(dc, 3) : (h * 0.47f).toNumber(),
            _sensorLabel, Theme.SURFACE, Theme.RED, Theme.TEXT, Graphics.FONT_XTINY
        );

        Theme.drawLabel(dc, Theme.compact(dc) ? Theme.slot(dc, 5) : (h * 0.64f).toNumber(), Theme.MUTED, _strErrNoRrDesc as String, null);
    }

    private function drawReconnectingBanner(dc as Graphics.Dc, h as Number) as Void {
        Theme.drawLabel(
            dc,
            Theme.compact(dc) ? Theme.slot(dc, 1) : (h * 0.14f).toNumber(),
            Theme.AMBER,
            _strReconnecting,
            _strReconnectingShort
        );
    }

    private function drawSensorBadge(dc as Graphics.Dc, cx as Number, h as Number) as Void {
        if (_signalLost) {
            drawReconnectingBanner(dc, h);
            return;
        }
        if (Theme.compact(dc)) { return; }
        var badge = (_sensorLabel.length() > 0) ? _sensorLabel : _sensorSource;
        if (badge.length() > 18) {
            var sub = badge.substring(0, 18);
            if (sub != null) { badge = sub; }
        }
        Theme.drawLabel(dc, (h * 0.14f).toNumber(), Theme.MUTED, badge, null);
    }

    private function drawLiveHrRr(dc as Graphics.Dc, cx as Number, h as Number) as Void {
        var y = Theme.compact(dc) ? (Theme.slot(dc, 4) - 3) : (h * 0.56f).toNumber();
        var hrStr = (!_signalLost && _liveHr > 0) ? (_liveHr.toString() + " bpm") : "-- bpm";
        var rrStr = (!_signalLost && !_contactLost && _liveRr > 0.0f) ? (_liveRr.format("%.0f") + " ms") : "-- ms";
        var line = hrStr + "  •  " + rrStr;

        var tw = dc.getTextWidthInPixels(line, Graphics.FONT_XTINY);
        var dotX = cx - (tw / 2) - 10;

        if (_signalLost || _contactLost) {
            dc.setColor(Theme.TRACK, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(dotX, y, 7);
            dc.setColor(_contactLost ? Theme.AMBER : Theme.BORDER, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(dotX, y, 4);
        } else {
            dc.setColor(_beatFlash ? 0x551414 : 0x260909, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(dotX, y, 7);
            dc.setColor(_beatFlash ? Theme.RED : 0x7A1C1C, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(dotX, y, 4);
        }

        dc.setColor(_signalLost ? Theme.MUTED : Theme.TEXT, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx + 6, y, Graphics.FONT_XTINY, line,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    private function drawBreathingCue(dc as Graphics.Dc, cx as Number, cy as Number, h as Number, minDim as Number, penW as Number) as Void {
        var cycle = _phaseElapsed % 10; // 4s inhale, 6s exhale (6 breaths/min)
        var isInhale = (cycle < 4);
        var breathFrac = isInhale ? ((cycle + 1).toFloat() / 4.0f) : ((10 - cycle).toFloat() / 6.0f);
        var innerR = ((minDim / 2) - penW - 10) - ((1.0f - breathFrac) * 14.0f).toNumber();

        dc.setPenWidth(2);
        dc.setColor(isInhale ? 0x0B3D4D : 0x09243A, Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(cx, cy, innerR);

        if (_signalLost) {
            drawReconnectingBanner(dc, h);
            return;
        }

        var label = isInhale ? _strInhale : _strExhale;
        Theme.drawLabel(dc, Theme.compact(dc) ? Theme.slot(dc, 1) : (h * 0.14f).toNumber(), isInhale ? Theme.CYAN : Theme.BLUE, label, null);
    }

    private function vibratePulse(duty as Number, ms as Number) as Void {
        if (Attention has :vibrate) {
            try {
                Attention.vibrate([new Attention.VibeProfile(duty, ms)]);
            } catch (ex) {
            }
        }
    }

    private function vibrateDouble() as Void {
        if (Attention has :vibrate) {
            try {
                Attention.vibrate([
                    new Attention.VibeProfile(80, 180),
                    new Attention.VibeProfile(0, 120),
                    new Attention.VibeProfile(100, 250)
                ]);
            } catch (ex) {
            }
        }
    }
}
