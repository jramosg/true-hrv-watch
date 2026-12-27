import Toybox.Activity;
import Toybox.ActivityRecording;
import Toybox.FitContributor;
import Toybox.Lang;

// This file belongs to the standalone test app. It has its own field IDs.
// The standard FIT heart_rate field is left to Garmin and is never read back
// as evidence of which sensor supplied the beat intervals.
class PairFit {
    static const ONBOARD = 1;
    static const LISTENER = 2;
    static const NATIVE_HRM = 4;
    static const UNKNOWN = 8;
    static const UNVERIFIED = 16;

    static const DUPLICATE = 32;

    private var _match as IntervalMatch = new IntervalMatch();
    var strap as PairStream;
    var garmin as PairStream;
    var callbacks as Number = 0;
    var setup as Number = 0;

    private var _replay as Boolean = false;
    private var _session as ActivityRecording.Session?;
    private var _fields as Array<FitContributor.Field> = [];

    function initialize() {
        strap = new PairStream(true, _match);
        garmin = new PairStream(false, _match);
    }

    function start(transport as Number) as Boolean {
        try {
            _replay = transport == 0;
            var s = ActivityRecording.createSession({
                :name => "HRV Pair Test",
                :sport => Activity.SPORT_GENERIC,
                :subSport => Activity.SUB_SPORT_GENERIC
            });
            _session = s;
            var frame = { :mesgType => FitContributor.MESG_TYPE_RECORD,
                          :count => PairStream.WIDTH };
            var tail = { :mesgType => FitContributor.MESG_TYPE_SESSION,
                         :count => PairStream.WIDTH };
            var bpm = { :mesgType => FitContributor.MESG_TYPE_RECORD,
                        :units => "bpm" };
            var ms = { :mesgType => FitContributor.MESG_TYPE_SESSION,
                       :units => "ms" };
            var meta = { :mesgType => FitContributor.MESG_TYPE_SESSION };
            var u16 = FitContributor.DATA_TYPE_UINT16;
            var u8 = FitContributor.DATA_TYPE_UINT8;
            var real = FitContributor.DATA_TYPE_FLOAT;
            _fields = [
                s.createField("strap_window", 0, u16, frame),
                s.createField("garmin_window", 1, u16, frame),
                s.createField("strap_bpm", 2, u8, bpm),
                s.createField("garmin_bpm", 3, u8, bpm),
                s.createField("strap_tail", 4, u16, tail),
                s.createField("garmin_tail", 5, u16, tail),
                s.createField("strap_rmssd", 6, real, ms),
                s.createField("garmin_rmssd", 7, real, ms),
                s.createField("strap_valid", 8, u16, meta),
                s.createField("garmin_valid", 9, u16, meta),
                s.createField("strap_transport", 10, u8, meta),
                s.createField("garmin_setup", 11, u8, meta),
                s.createField("garmin_callbacks", 12, u16, meta),
                s.createField("strap_issues", 13, u8, meta),
                s.createField("garmin_issues", 14, u8, meta)
            ];
            if (s.start()) {
                _fields[10].setData(transport);
                return record(null, null);
            }
        } catch (ex) {}
        discard();
        return false;
    }

    private function bpmValue(value as Number?) as Number {
        if (value != null && value > 0 && value < 255) { return value; }
        return 255; // FIT uint8 invalid, including when a stream goes quiet
    }

    function record(strapBpm as Number?, garminBpm as Number?) as Boolean {
        try {
            _fields[0].setData(strap.snapshot());
            _fields[1].setData(garmin.snapshot());
            _fields[2].setData(bpmValue(strapBpm));
            _fields[3].setData(bpmValue(garminBpm));
            return true;
        } catch (ex) {
            discard();
            return false;
        }
    }

    function garminIssues() as Number {
        var result = garmin.issues();
        if (!_replay && setup != (ONBOARD | LISTENER)) { result |= UNVERIFIED; }
        if (_match.identical(strap.count(), garmin.count())) { result |= DUPLICATE; }
        return result;
    }

    function garminSummary() as Float? {
        return garminIssues() == 0 ? garmin.rmssd() : null;
    }

    function save() as Boolean {
        var s = _session;
        if (s == null) { return false; }
        try {
            // No assumption that stop() flushes one more RECORD.
            _fields[4].setData(strap.snapshot());
            _fields[5].setData(garmin.snapshot());
            var a = strap.rmssd();
            var b = garminSummary();
            if (a != null) { _fields[6].setData(a); }
            if (b != null) { _fields[7].setData(b); }
            _fields[8].setData(strap.valid());
            _fields[9].setData(garmin.valid());
            _fields[11].setData(setup);
            _fields[12].setData(callbacks);
            _fields[13].setData(strap.issues());
            _fields[14].setData(garminIssues());
            if (s.stop() && s.save()) {
                _session = null;
                _fields = [];
                return true;
            }
        } catch (ex) {}
        discard();
        return false;
    }

    function discard() as Void {
        var s = _session;
        _session = null;
        _fields = [];
        if (s == null) { return; }
        try { if (s.isRecording()) { s.stop(); } } catch (ex) {}
        try { s.discard(); } catch (ex) {}
    }
}
