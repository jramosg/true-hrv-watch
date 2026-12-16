import Toybox.Lang;
import Toybox.Test;

// The watch writes its line into the Intervals.icu wellness notes, which the
// user also writes in. IntervalsNotes.merge must replace only that
// line and keep the user's text (issue true-hrv-cloud#17).
// Run with ./scripts/test-watch.sh.

(:test)
function notesMergeWithNoNotes(logger as Test.Logger) as Boolean {
    return expectNotes(logger, IntervalsNotes.merge(null, "TrueHRV"), "TrueHRV")
        && expectNotes(logger, IntervalsNotes.merge("", "TrueHRV | Tags: Sick"),
            "TrueHRV | Tags: Sick");
}

(:test)
function notesMergeKeepsUserOnlyNotes(logger as Test.Logger) as Boolean {
    return expectNotes(logger,
        IntervalsNotes.merge("Slept badly\nLegs heavy", "TrueHRV"),
        "Slept badly\nLegs heavy\nTrueHRV");
}

(:test)
function notesMergeReplacesOwnLineAlone(logger as Test.Logger) as Boolean {
    return expectNotes(logger,
        IntervalsNotes.merge("TrueHRV | Tags: Alcohol",
            "TrueHRV Ortho: Sup 63ms/49bpm | Stand 42ms/60bpm | Peak 80bpm | dHR +11"),
        "TrueHRV Ortho: Sup 63ms/49bpm | Stand 42ms/60bpm | Peak 80bpm | dHR +11");
}

(:test)
function notesMergeKeepsUserTextAroundOwnLine(logger as Test.Logger) as Boolean {
    var existing = "Before run\r\n  TrueHRV | Tags: Travel  \r\n\r\nAfter: felt OK \r\n";
    return expectNotes(logger, IntervalsNotes.merge(existing, "TrueHRV | Tags: Sick"),
        "Before run\nAfter: felt OK\nTrueHRV | Tags: Sick");
}

(:test)
function notesMergeKeepsProseThatMentionsTrueHrv(logger as Test.Logger) as Boolean {
    var existing = "TrueHRV said rest\nTrueHRVx\nI like TrueHRV | a lot\nTrueHRV";
    return expectNotes(logger, IntervalsNotes.merge(existing, "TrueHRV"),
        "TrueHRV said rest\nTrueHRVx\nI like TrueHRV | a lot\nTrueHRV");
}

(:test)
function notesMergeIsIdempotent(logger as Test.Logger) as Boolean {
    var seg = "TrueHRV | Tags: Hard Session";
    var once = IntervalsNotes.merge("Note A\nTrueHRV\nNote B", seg);
    var twice = IntervalsNotes.merge(once, seg);
    return expectNotes(logger, once, "Note A\nNote B\n" + seg)
        && expectNotes(logger, twice, once);
}

(:test)
function notesMarkerLineFindsOwnLineOnly(logger as Test.Logger) as Boolean {
    var ok = IntervalsNotes.ownLine("Tags: none of yours\nTrueHRV | Tags: Sick") != null;
    ok = ok && "TrueHRV | Tags: Sick".equals(
        IntervalsNotes.ownLine("Tags: Alcohol\n TrueHRV | Tags: Sick\nlater"));
    ok = ok && IntervalsNotes.ownLine("TrueHRV said rest") == null;
    ok = ok && IntervalsNotes.ownLine("") == null;
    if (!ok) {
        logger.error("ownLine matched the wrong line");
    }
    return ok;
}

function expectNotes(logger as Test.Logger, got as String, want as String) as Boolean {
    if (!got.equals(want)) {
        logger.error("notes: got [" + got + "], want [" + want + "]");
        return false;
    }
    return true;
}
