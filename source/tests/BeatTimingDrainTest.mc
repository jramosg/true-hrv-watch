import Toybox.Lang;
import Toybox.System;
import Toybox.Test;

// Unit tests for HrvCalculator v2 pending emission draining, idempotent flush,
// consecutive gaps, repeated pairs, and Cloud outbox prioritization.

(:test)
function pendingBeatEmittedOnTerminalFlushAndIdempotent(logger as Test.Logger) as Boolean {
    var calc = new HrvCalculator(20);
    var emitted = 0;
    // Establish 10-beat window at 1000 ms, then feed a mild short beat (880 ms) as terminal beat.
    for (var i = 0; i < 10; i++) {
        calc.addBeat(1000.0f);
        emitted += calc.getEmitCount();
        calc.clearEmitted();
    }
    calc.addBeat(880.0f);
    var pendingAfterShort = calc.hasPending();
    var countAfterShort = calc.getEmitCount();
    calc.clearEmitted();

    calc.flush();
    var countAfterFlush1 = calc.getEmitCount();
    var keptAfterFlush1 = calc.getEmitKept(0);
    var rrAfterFlush1 = calc.getEmitRr(0);
    calc.clearEmitted();

    // Second flush must be a no-op (idempotent).
    calc.flush();
    var countAfterFlush2 = calc.getEmitCount();
    calc.clearEmitted();

    var res = calc.computeResult(60, HrvModels.SRC_BLE, "");
    logger.debug("emitted=" + emitted + " pend=" + pendingAfterShort
        + " flush1=" + countAfterFlush1 + " flush2=" + countAfterFlush2
        + " total=" + res.totalBeats);
    return emitted == 10
        && pendingAfterShort
        && countAfterShort == 0
        && countAfterFlush1 == 1
        && keptAfterFlush1
        && rrAfterFlush1 == 880.0f
        && countAfterFlush2 == 0
        && res.totalBeats == 11;
}

(:test)
function consecutiveGapsFlushPendingOnceAndCountGapEpisodes(logger as Test.Logger) as Boolean {
    var calc = new HrvCalculator(20);
    for (var i = 0; i < 10; i++) {
        calc.addBeat(1000.0f);
        calc.clearEmitted();
    }
    calc.addBeat(880.0f);
    if (!calc.hasPending()) {
        return false;
    }
    // Consecutive gaps coalesce into 1 gap episode and drain the pending beat once.
    calc.addGap();
    var gapEmit1 = calc.getEmitCount();
    var gapKept1 = calc.getEmitKept(0);
    calc.clearEmitted();

    calc.addGap();
    var gapEmit2 = calc.getEmitCount();
    calc.clearEmitted();

    calc.addBeat(1000.0f);
    calc.clearEmitted();
    calc.flush();
    calc.clearEmitted();

    var res = calc.computeResult(60, HrvModels.SRC_BLE, "");
    logger.debug("gapEmit1=" + gapEmit1 + " gapEmit2=" + gapEmit2 + " gapCount=" + res.gapCount);
    return gapEmit1 == 1 && gapKept1 && gapEmit2 == 0 && res.gapCount == 1;
}

(:test)
module TimingFixtures {
    function alternatingMask(shortRr as Float, expected as String, valid as Number) as Boolean {
        var calc = new HrvCalculator(20);
        var mask = "";
        for (var i = 0; i < 28; i++) {
            var inRun = i >= 12 && i < 18;
            var rr = inRun ? ((i % 2 == 0) ? shortRr : 2000.0f - shortRr) : 1000.0f;
            calc.addBeat(rr);
            for (var j = 0; j < calc.getEmitCount(); j++) {
                mask += calc.getEmitKept(j) ? "1" : "0";
            }
            calc.clearEmitted();
        }
        var res = calc.computeResult(60, HrvModels.SRC_BLE, "");
        return mask.equals("111111111111" + expected + "1111111111")
            && res.shortLongCount == 3 && res.validBeats == valid;
    }
}

(:test)
function repeatedAlternatingPairsRespectCleanPredecessor(logger as Test.Logger) as Boolean {
    // Following a rejection the mild guard has no clean predecessor.
    // 880 -> 1120 exceeds the jump cap, whereas 900 -> 1100 does not.
    return TimingFixtures.alternatingMask(880.0f, "001010", 24)
        && TimingFixtures.alternatingMask(900.0f, "001100", 24)
        && TimingFixtures.alternatingMask(720.0f, "000000", 22);
}

(:test, :cloud)
function cloudOutboxPrioritizesValidReadingsOverPoorCaptures(logger as Test.Logger) as Boolean {
    var valid = { "summary" => { "quality" => HrvModels.QUALITY_GOOD }, "id" => "v" };
    var poor = { "summary" => { "quality" => HrvModels.QUALITY_POOR }, "id" => "p" };
    var box = [valid, poor, valid, valid] as Array;
    var trimmed = Cloud.trimOutbox(box);
    var keptValid = 0;
    var keptPoor = 0;
    for (var i = 0; i < trimmed.size(); i++) {
        if (Cloud.isPoorPayload(trimmed[i])) {
            keptPoor += 1;
        } else {
            keptValid += 1;
        }
    }
    logger.debug("trimmed size=" + trimmed.size() + " valid=" + keptValid + " poor=" + keptPoor);
    return trimmed.size() == 3 && keptValid == 3 && keptPoor == 0;
}

(:test)
function twoPhaseFilterMemoryAndTerminalDrain(logger as Test.Logger) as Boolean {
    var start = System.getSystemStats().freeMemory;
    var lowest = start;
    var phases = [new HrvCalculator(20), new HrvCalculator(20)];
    var emitted = 0;
    for (var p = 0; p < 2; p++) {
        var calc = phases[p];
        for (var i = 0; i < 400; i++) {
            calc.addBeat((i == 399) ? 875.0f : 1000.0f);
            emitted += calc.getEmitCount();
            calc.clearEmitted();
            var free = System.getSystemStats().freeMemory;
            if (free < lowest) { lowest = free; }
        }
        calc.flush();
        emitted += calc.getEmitCount();
        calc.clearEmitted();
        var result = calc.computeResult(120, HrvModels.SRC_BLE, "");
        var again = calc.computeResult(120, HrvModels.SRC_BLE, "");
        if (result.validBeats != 400 || again.rmssd != result.rmssd) { return false; }
    }
    logger.debug("Two 400-beat phases, sampled peak heap delta: " + (start - lowest));
    return emitted == 800;
}
