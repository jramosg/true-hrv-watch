import Toybox.Lang;
import Toybox.Math;

// One independent 60 s window per source. A published snapshot contains the
// ordinal of the newest beat and the last SLOTS (value, receipt ms, flags)
// triples. A repeated FIT record never creates a new beat. Receipt time is
// the callback time, including for batches, not a sensor event timestamp.
class PairStream {
    private var _match as IntervalMatch;
    static const SLOTS = 8;
    static const WIDTH = 1 + 3 * SLOTS;
    static const DURATION = 60000;
    static const KEPT = 1;
    static const GAP = 2;
    static const INVALID = 4;
    static const DISCONTINUOUS = 1;
    static const INCOMPLETE = 2;
    static const POOR = 4;
    static const BAD_VALUE = 8;
    private const MAX_SILENCE = 3000;

    private var _calc as HrvCalculator = new HrvCalculator(20);
    private var _frame as Array<Number> = new [WIDTH] as Array<Number>;
    private var _strap as Boolean;
    private var _break as Boolean = false;
    private var _first as Number = -1;
    private var _last as Number = -1;
    private var _problems as Number = 0;
    private var _covered as Float = 0.0f;

    function initialize(strap as Boolean, match as IntervalMatch) {
        _match = match;
        _strap = strap;
        for (var i = 0; i < WIDTH; i++) { _frame[i] = 0; }
    }

    function gap() as Void {
        _break = true;
        _problems |= DISCONTINUOUS;
    }

    function add(ms as Float, at as Number) as Void {
        if (at < 0 || at >= DURATION) { return; }
        var flags = 0;
        if (_first < 0) { _first = at; }
        if (_break || (_last >= 0 && at - _last > MAX_SILENCE)) {
            _calc.addGap();
            flags = GAP;
            _problems |= DISCONTINUOUS;
        }
        _break = false;
        _last = at;
        if (_calc.addBeat(ms)) { flags |= KEPT; }
        // Both external receivers report multiples of 1000/1024 ms.
        var raw = _strap ? Math.round(ms * 1.024f).toNumber() : ms.toNumber();
        if (raw <= 0 || raw >= 65535) {
            raw = 0;
            flags |= INVALID;
            _problems |= BAD_VALUE;
        } else {
            _covered += ms;
        }
        _match.observe(_frame[0], _strap ? (raw * 1000 + 512) / 1024 : raw);
        var offset = 1 + (_frame[0] % SLOTS) * 3;
        _frame[offset] = raw;
        _frame[offset + 1] = at;
        _frame[offset + 2] = flags;
        _frame[0]++;
    }

    function snapshot() as Array<Number> {
        return _frame.slice(0, WIDTH);
    }

    function count() as Number { return _frame[0]; }

    function valid() as Number { return _calc.getValidBeats(); }

    // A plausible number of intervals can still cover only part of the
    // minute. Allow three seconds for batching and the two window edges.
    function issues() as Number {
        var result = _problems;
        if (_first < 0 || _first > MAX_SILENCE || DURATION - _last > MAX_SILENCE ||
            _covered < DURATION - MAX_SILENCE || _covered > DURATION + MAX_SILENCE) {
            result |= INCOMPLETE;
        }
        if (valid() < 20 || _calc.getArtifactPct() > 10.0f) {
            result |= POOR;
        }
        return result;
    }

    function rmssd() as Float? {
        return issues() == 0 ? _calc.getLiveRmssd() : null;
    }
}

class IntervalMatch {
    private var _values as ByteArray? = new [0]b;

    function observe(index as Number, ms as Number) as Void {
        var values = _values;
        if (values == null) { return; }
        var offset = index * 2;
        if (ms == 0) {
            _values = null;
        } else if (offset == values.size()) {
            values.add(ms & 255);
            values.add(ms >> 8);
        } else if (ms != (values[offset] | (values[offset + 1] << 8))) {
            _values = null;
        }
    }

    function identical(a as Number, b as Number) as Boolean {
        return _values != null && a > 0 && a == b;
    }
}
