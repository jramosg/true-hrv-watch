import Toybox.Activity;
import Toybox.ActivityRecording;
import Toybox.FitContributor;
import Toybox.Lang;
import Toybox.Math;

class FitRecorder {
    private var _session as ActivityRecording.Session? = null;
    private var _isRecording as Boolean = false;

    private var _fRmssd as FitContributor.Field? = null;
    private var _fLnRmssd as FitContributor.Field? = null;
    private var _fScore as FitContributor.Field? = null;
    private var _fRhr as FitContributor.Field? = null;
    private var _fSdnn as FitContributor.Field? = null;
    private var _fPnn50 as FitContributor.Field? = null;
    private var _fArt as FitContributor.Field? = null;
    private var _fAdvice as FitContributor.Field? = null;
    private var _fRrStream as FitContributor.Field? = null;

    private var _fStandRmssd as FitContributor.Field? = null;
    private var _fStandHr as FitContributor.Field? = null;
    private var _fPeakHr as FitContributor.Field? = null;
    private var _fDeltaHr as FitContributor.Field? = null;

    private var _fOptRmssd as FitContributor.Field? = null;
    private var _fOptRhr as FitContributor.Field? = null;
    private var _fOptSetup as FitContributor.Field? = null;
    private var _fOptIssues as FitContributor.Field? = null;

    public function initialize() {
    }

    public function start(isOrthostatic as Boolean) as Boolean {
        if (!AppConfig.isSaveFitActivity() || !(Toybox has :ActivityRecording)) {
            return false;
        }
        if (_session != null) {
            return true;
        }
        try {
            _session = ActivityRecording.createSession({
                :name => isOrthostatic ? "Ortho HRV" : "Morning HRV",
                :sport => Activity.SPORT_GENERIC,
                :subSport => Activity.SUB_SPORT_GENERIC
            });

            var s = _session as ActivityRecording.Session;
            _fRmssd = s.createField("rmssd", 0, FitContributor.DATA_TYPE_FLOAT, {
                :mesgType => FitContributor.MESG_TYPE_SESSION,
                :units => "ms"
            });
            _fLnRmssd = s.createField("ln_rmssd", 1, FitContributor.DATA_TYPE_FLOAT, {
                :mesgType => FitContributor.MESG_TYPE_SESSION,
                :units => "ln"
            });
            _fScore = s.createField("hrv_score", 2, FitContributor.DATA_TYPE_FLOAT, {
                :mesgType => FitContributor.MESG_TYPE_SESSION,
                :units => "pts"
            });
            _fRhr = s.createField("resting_hr", 3, FitContributor.DATA_TYPE_UINT16, {
                :mesgType => FitContributor.MESG_TYPE_SESSION,
                :units => "bpm"
            });
            _fSdnn = s.createField("sdnn", 4, FitContributor.DATA_TYPE_FLOAT, {
                :mesgType => FitContributor.MESG_TYPE_SESSION,
                :units => "ms"
            });
            _fPnn50 = s.createField("pnn50", 5, FitContributor.DATA_TYPE_FLOAT, {
                :mesgType => FitContributor.MESG_TYPE_SESSION,
                :units => "%"
            });
            _fArt = s.createField("artifacts", 6, FitContributor.DATA_TYPE_FLOAT, {
                :mesgType => FitContributor.MESG_TYPE_SESSION,
                :units => "%"
            });
            _fAdvice = s.createField("readiness", 7, FitContributor.DATA_TYPE_UINT8, {
                :mesgType => FitContributor.MESG_TYPE_SESSION,
                :units => "lvl"
            });
            _fRrStream = s.createField("rr_interval", 8, FitContributor.DATA_TYPE_UINT16, {
                :mesgType => FitContributor.MESG_TYPE_RECORD,
                :units => "ms"
            });

            if (isOrthostatic) {
                _fStandRmssd = s.createField("stand_rmssd", 9, FitContributor.DATA_TYPE_FLOAT, {
                    :mesgType => FitContributor.MESG_TYPE_SESSION,
                    :units => "ms"
                });
                _fStandHr = s.createField("stand_hr", 10, FitContributor.DATA_TYPE_UINT16, {
                    :mesgType => FitContributor.MESG_TYPE_SESSION,
                    :units => "bpm"
                });
                _fPeakHr = s.createField("peak_hr", 11, FitContributor.DATA_TYPE_UINT16, {
                    :mesgType => FitContributor.MESG_TYPE_SESSION,
                    :units => "bpm"
                });
                _fDeltaHr = s.createField("delta_hr", 12, FitContributor.DATA_TYPE_SINT16, {
                    :mesgType => FitContributor.MESG_TYPE_SESSION,
                    :units => "bpm"
                });
            }

            if (AppConfig.isOpticalCompareEnabled()) {
                _fOptRmssd = s.createField("optical_rmssd", 13, FitContributor.DATA_TYPE_FLOAT, {
                    :mesgType => FitContributor.MESG_TYPE_SESSION,
                    :units => "ms"
                });
                _fOptRhr = s.createField("optical_rhr", 14, FitContributor.DATA_TYPE_UINT16, {
                    :mesgType => FitContributor.MESG_TYPE_SESSION,
                    :units => "bpm"
                });
                _fOptSetup = s.createField("optical_setup", 15, FitContributor.DATA_TYPE_UINT8, {
                    :mesgType => FitContributor.MESG_TYPE_SESSION
                });
                _fOptIssues = s.createField("optical_issues", 16, FitContributor.DATA_TYPE_UINT8, {
                    :mesgType => FitContributor.MESG_TYPE_SESSION
                });
            }

            s.start();
            _isRecording = true;
            return true;
        } catch (ex) {
            _session = null;
            _isRecording = false;
            return false;
        }
    }

    public function markLap() as Void {
        var s = _session;
        if (s != null && _isRecording) {
            try {
                s.addLap();
            } catch (ex) {
            }
        }
    }

    public function stopRecording() as Void {
        var s = _session;
        if (s != null && s.isRecording()) {
            try {
                s.stop();
            } catch (ex) {
            }
        }
        _isRecording = false;
    }

    public function recordBeat(rrMs as Float) as Void {
        var f = _fRrStream;
        if (f != null && _isRecording) {
            try {
                f.setData(Math.round(rrMs).toNumber());
            } catch (ex) {
            }
        }
    }

    public function finishAndSave(res as HrvModels.HrvMeasurementResult, adviceCode as Number) as Boolean {
        var s = _session;
        if (s == null) {
            return false;
        }
        try {
            var f0 = _fRmssd; if (f0 != null) { f0.setData(res.rmssd); }
            var f1 = _fLnRmssd; if (f1 != null) { f1.setData(res.lnRmssd); }
            var f2 = _fScore; if (f2 != null) { f2.setData(res.score); }
            var f3 = _fRhr; if (f3 != null) { f3.setData(Math.round(res.rhr).toNumber()); }
            var f4 = _fSdnn; if (f4 != null) { f4.setData(res.sdnn); }
            var f5 = _fPnn50; if (f5 != null) { f5.setData(res.pnn50); }
            var f6 = _fArt; if (f6 != null) { f6.setData(res.artifactPct); }
            var f7 = _fAdvice; if (f7 != null) { f7.setData(adviceCode); }

            if (res.isOrthostatic) {
                var f9 = _fStandRmssd; if (f9 != null) { f9.setData(res.standRmssd); }
                var f10 = _fStandHr; if (f10 != null) { f10.setData(Math.round(res.standHr).toNumber()); }
                var f11 = _fPeakHr; if (f11 != null) { f11.setData(res.peakStandHr); }
                var f12 = _fDeltaHr; if (f12 != null) { f12.setData(Math.round(res.orthoDeltaHr).toNumber()); }
            }

            if (res.hasOptical) {
                var f13 = _fOptRmssd;
                var optRmssd = res.opticalRmssd;
                if (f13 != null && optRmssd != null) { f13.setData(optRmssd); }
                var f14 = _fOptRhr;
                var optRhr = res.opticalRhr;
                if (f14 != null && optRhr != null) { f14.setData(Math.round(optRhr).toNumber()); }
                var f15 = _fOptSetup;
                if (f15 != null) { f15.setData(res.opticalSetup); }
                var f16 = _fOptIssues;
                if (f16 != null) { f16.setData(res.opticalIssues); }
            }

            if (s.isRecording()) {
                s.stop();
            }
            s.save();
            _session = null;
            _isRecording = false;
            return true;
        } catch (ex) {
            discard();
            return false;
        }
    }

    public function discard() as Void {
        var s = _session;
        if (s != null) {
            try {
                if (s.isRecording()) {
                    s.stop();
                }
                s.discard();
            } catch (ex) {
            }
            _session = null;
        }
        _isRecording = false;
    }

    public function isActive() as Boolean {
        return _isRecording;
    }
}
