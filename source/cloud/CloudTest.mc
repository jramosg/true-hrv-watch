import Toybox.Application;
import Toybox.Application.Properties;
import Toybox.Application.Storage;
import Toybox.Lang;
import Toybox.System;
import Toybox.Test;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.WatchUi;

// Runs on the Connect IQ virtual machine, not on a watch:
//   monkeyc -t -d fenix7pro -f monkey.jungle -o test.prg -y developer_key.der
//   monkeydo test.prg fenix7pro -t        (with the simulator running)
// `(:test)` code is left out of every normal build. The expected strings are
// computed with backend/src/truehrv_engine/rr_codec.py, so the watch encoder
// and the server decoder are held to the same bytes.
//
// Compiled for devices that carry the cloud code only (not fr245, fenix6,
// fenix6s, enduro, which build with the empty facade).

(:test, :cloudtest)
function cloudEncodesBeatsTheWayTheServerDecodesThem(logger as Test.Logger) as Boolean {
    Properties.setValue("cloudApiBase", "https://api.example.test");
    Storage.setValue("cloud_token_v1", "token");
    Cloud.go(Cloud.OP_BEGIN, null, null);
    Cloud.go(Cloud.OP_BEAT, 1000.0f, true);   // 1024 ticks, kept
    Cloud.go(Cloud.OP_BEAT, 937.5f, true);    // 960 ticks, kept
    Cloud.go(Cloud.OP_BEAT, 1000.0f, false);  // 1024 ticks, rejected
    Cloud.go(Cloud.OP_GAP, null, null);       // sensor dropout
    Cloud.go(Cloud.OP_BEAT, 40000.0f, false); // saturates at 32767 ticks
    Cloud.go(Cloud.OP_BEAT, 800.0f, true);    // 819 ticks
    Cloud.go(Cloud.OP_FINISH, null, null);

    var rr = Cloud._rr;
    logger.debug("rr = " + rr);
    // 0400 03c0 8400 0000 ffff 0333
    return rr != null && rr.equals("BAADwIQAAAD//wMz")
        && Cloud._phasesOut.size() == 1 && Cloud._phasesOut[0] == 0;
}

(:test, :cloudtest)
function cloudMarksTheOrthostaticPhaseBoundaries(logger as Test.Logger) as Boolean {
    Properties.setValue("cloudApiBase", "https://api.example.test");
    Storage.setValue("cloud_token_v1", "token");
    Cloud.go(Cloud.OP_BEGIN, null, null);
    for (var i = 0; i < 3; i++) { Cloud.go(Cloud.OP_BEAT, 1000.0f, true); }
    Cloud.go(Cloud.OP_PHASE, null, null);                       // standing up
    for (var i = 0; i < 2; i++) { Cloud.go(Cloud.OP_BEAT, 878.90625f, true); }
    Cloud.go(Cloud.OP_PHASE, null, null);                       // standing
    for (var i = 0; i < 2; i++) { Cloud.go(Cloud.OP_BEAT, 683.59375f, true); }
    Cloud.go(Cloud.OP_FINISH, null, null);

    var p = Cloud._phasesOut;
    logger.debug("rr = " + Cloud._rr + " phases = " + p);
    return Cloud._rr != null && Cloud._rr.equals("BAAEAAQAA4QDhAK8Arw=")
        && p.size() == 3 && p[0] == 0 && p[1] == 3 && p[2] == 5;
}

(:test, :cloudtest)
function cloudRecordsNothingWhenTheWatchIsNotLinked(logger as Test.Logger) as Boolean {
    Properties.setValue("cloudApiBase", "https://api.example.test");
    Storage.deleteValue("cloud_token_v1");
    Cloud.go(Cloud.OP_BEGIN, null, null);
    for (var i = 0; i < 30; i++) { Cloud.go(Cloud.OP_BEAT, 1000.0f, true); }
    Cloud.go(Cloud.OP_FINISH, null, null);
    return Cloud._rr == null && !Cloud.isLinked();
}

(:test, :cloudtest)
function cloudUploadsAFullBufferButDropsOneThatOverflows(logger as Test.Logger) as Boolean {
    Properties.setValue("cloudApiBase", "https://api.example.test");
    Storage.setValue("cloud_token_v1", "token");

    Cloud.go(Cloud.OP_BEGIN, null, null);
    for (var i = 0; i < Cloud.MAX_EVENTS; i++) { Cloud.go(Cloud.OP_BEAT, 1000.0f, true); }
    Cloud.go(Cloud.OP_FINISH, null, null);
    var full = Cloud._rr;
    // 640 events * 2 bytes = 1280 bytes -> 1708 base64 characters, the most the
    // server's `rr` field accepts is 24000.
    var fits = full != null && full.length() == 1708;

    Cloud.go(Cloud.OP_BEGIN, null, null);
    for (var i = 0; i < Cloud.MAX_EVENTS + 1; i++) { Cloud.go(Cloud.OP_BEAT, 1000.0f, true); }
    Cloud.go(Cloud.OP_FINISH, null, null);
    logger.debug("full length = " + (full != null ? full.length() : -1));
    return fits && Cloud._rr == null;
}

(:test, :cloudtest)
function cloudTrimsTheTrailingSlashOfTheServerUrl(logger as Test.Logger) as Boolean {
    Properties.setValue("cloudApiBase", "https://api.example.test/");
    var trimmed = Cloud.baseUrl().equals("https://api.example.test");
    Properties.setValue("cloudApiBase", "https://api.example.test");
    var plain = Cloud.baseUrl().equals("https://api.example.test");
    Properties.setValue("cloudApiBase", "");
    Storage.setValue("cloud_token_v1", "token");
    var off = !Cloud.isLinked();   // no server URL means the cloud is off
    return trimmed && plain && off;
}

// Helpers live in a `(:test)` module so that, like the tests, they are left out of
// every normal build (a bare helper would be compiled everywhere and fail on the
// watches that have no cloud code).
(:test, :cloudtest)
module CloudTestHelpers {
    function samplePayload(ortho as Boolean) as Dictionary {
        var rec = new HrvModels.DailyRecord();
        rec.date = "2026-03-05";
        rec.ts = 1772688000;
        rec.rmssd = 45.5f;
        rec.lnRmssd = 3.8f;
        rec.rhr = 52.0f;
        rec.sdnn = 40.0f;
        rec.pnn50 = 20.0f;
        rec.artPct = 2.0f;
        rec.score = 6.5f;
        rec.src = "BLE";
        rec.sleep = 4;
        rec.fatigue = 2;
        rec.tags = 1;
        rec.advice = 1;
        rec.ortho = ortho;
        if (ortho) {
            rec.sRmssd = 30.0f;
            rec.sHr = 70.0f;
            rec.pHr = 90;
            rec.dHr = 18.0f;
        }
        var result = new HrvModels.HrvMeasurementResult();
        result.quality = HrvModels.QUALITY_GOOD;
        return Cloud.buildPayload(rec, result, "AAAA");
    }

    function hasExactly(d as Dictionary, keys as Array<String>) as Boolean {
        if (d.size() != keys.size()) {
            return false;
        }
        for (var i = 0; i < keys.size(); i++) {
            if (!d.hasKey(keys[i])) {
                return false;
            }
        }
        return true;
    }
}

(:test, :cloudtest)
function cloudMorningPayloadHasExactlyTheKeysTheServerAccepts(logger as Test.Logger) as Boolean {
    Properties.setValue("cloudApiBase", "https://api.example.test");
    Storage.setValue("cloud_token_v1", "token");
    Cloud._phasesOut = [0] as Array<Number>;
    var p = CloudTestHelpers.samplePayload(false);
    logger.debug("keys = " + p.keys());

    var top = ["started_at", "local_date", "tz_offset_min", "protocol", "app_version",
        "config", "summary", "checkin", "tags", "advice", "rr", "phases"] as Array<String>;
    var config = ["duration_sec", "ortho_phase_sec", "warmup_sec", "artifact_threshold_pct",
        "guided_breathing", "readiness_metric", "sensor"] as Array<String>;
    var summary = ["rmssd", "ln_rmssd", "rhr", "sdnn", "pnn50", "art_pct", "score",
        "quality"] as Array<String>;
    // Only the answers that were given are sent.
    var checkin = ["sleep", "fatigue"] as Array<String>;

    var cfg = p["config"] as Dictionary;
    return CloudTestHelpers.hasExactly(p, top)
        && CloudTestHelpers.hasExactly(cfg, config)
        && CloudTestHelpers.hasExactly(p["summary"] as Dictionary, summary)
        && CloudTestHelpers.hasExactly(p["checkin"] as Dictionary, checkin)
        && p["started_at"] instanceof Number
        && p["tz_offset_min"] instanceof Number
        && p["protocol"] == 0
        && p["local_date"].equals("2026-03-05")
        && cfg["guided_breathing"] instanceof Boolean
        && cfg["readiness_metric"] instanceof Number
        && (p["summary"] as Dictionary)["rmssd"] instanceof Float
        && (p["phases"] as Array).size() == 1;
}

(:test, :cloudtest)
function cloudOrthostaticPayloadAddsTheStandingFieldsAndPeakHr(logger as Test.Logger) as Boolean {
    Properties.setValue("cloudApiBase", "https://api.example.test");
    Storage.setValue("cloud_token_v1", "token");
    Cloud._phasesOut = [0, 3, 5] as Array<Number>;
    var p = CloudTestHelpers.samplePayload(true);

    var summary = ["rmssd", "ln_rmssd", "rhr", "sdnn", "pnn50", "art_pct", "score", "quality",
        "stand_rmssd", "stand_hr", "peak_hr", "delta_hr"] as Array<String>;
    return p["protocol"] == 1
        && CloudTestHelpers.hasExactly(p["summary"] as Dictionary, summary)
        && p.hasKey("peak_stand_hr") && p["peak_stand_hr"] == 90
        && (p["phases"] as Array).size() == 3;
}

(:test, :cloudtest)
function cloudDropsTheBeatsWhenTheOrthostaticPhasesDoNotAddUp(logger as Test.Logger) as Boolean {
    Properties.setValue("cloudApiBase", "https://api.example.test");
    Storage.setValue("cloud_token_v1", "token");
    Cloud._phasesOut = [0] as Array<Number>;   // one phase recorded for a two-phase test
    var p = CloudTestHelpers.samplePayload(true);
    // The server would answer 422, so the watch sends the summary alone.
    return !p.hasKey("rr") && !p.hasKey("phases") && !p.hasKey("peak_stand_hr")
        && p.hasKey("summary");
}

(:test, :cloudtest)
function cloudKeepsTheNewestSevenPendingReadingsAndUploadsOldestFirst(logger as Test.Logger) as Boolean {
    Properties.setValue("cloudApiBase", "https://api.example.test");
    Storage.setValue("cloud_token_v1", "token");
    Storage.deleteValue(Cloud.OUTBOX_KEY);
    Cloud.setOutboxOverflow(false);
    var rec = new HrvModels.DailyRecord();
    var result = new HrvModels.HrvMeasurementResult();
    var dates = [
        "2026-03-01", "2026-03-02", "2026-03-03", "2026-03-04",
        "2026-03-05", "2026-03-06", "2026-03-07", "2026-03-08"
    ] as Array<String>;
    for (var i = 0; i < 7; i++) {
        rec.date = dates[i];
        rec.rmssd = 40.0f + i;
        Cloud._rr = null;
        Cloud.go(Cloud.OP_ENQUEUE, rec, result);
    }
    var full = Cloud.readOutbox();
    var fitsSeven = full.size() == 7
        && (full[0] as Dictionary)["local_date"].equals("2026-03-01")
        && (full[6] as Dictionary)["local_date"].equals("2026-03-07")
        && !Cloud.hasOutboxOverflow();

    // An 8th reading drops the oldest and activates the overflow warning.
    rec.date = dates[7];
    rec.rmssd = 47.0f;
    Cloud._rr = null;
    Cloud.go(Cloud.OP_ENQUEUE, rec, result);
    var box = Cloud.readOutbox();
    var capped = box.size() == 7
        && (box[0] as Dictionary)["local_date"].equals("2026-03-02")
        && (box[6] as Dictionary)["local_date"].equals("2026-03-08")
        && Cloud.hasOutboxOverflow();

    // Successful uploads drain oldest-first; overflow clears once empty.
    var orderOk = true;
    for (var i = 2; i <= 7; i++) {
        Cloud.dropOldest();
        var cur = Cloud.readOutbox();
        if (cur.size() != (8 - i)
                || !(cur[0] as Dictionary)["local_date"].equals(dates[i])
                || !Cloud.hasOutboxOverflow()) {
            orderOk = false;
            break;
        }
    }

    Cloud.dropOldest();
    var none = Cloud.readOutbox().size() == 0
        && Storage.getValue(Cloud.OUTBOX_KEY) == null
        && !Cloud.hasOutboxOverflow();
    return fitsSeven && capped && orderOk && none;
}

(:test, :cloudtest)
function cloudUnlinkingAlsoForgetsReadingsThatWereNotUploaded(logger as Test.Logger) as Boolean {
    Properties.setValue("cloudApiBase", "https://api.example.test");
    Storage.setValue("cloud_token_v1", "token");
    var rec = new HrvModels.DailyRecord();
    rec.date = "2026-03-04";
    Cloud._rr = null;
    Cloud.go(Cloud.OP_ENQUEUE, rec, new HrvModels.HrvMeasurementResult());
    var queued = Cloud.readOutbox().size() == 1;

    Cloud.clearToken();   // unlinking, or the server revoking the device
    return queued && Cloud.readOutbox().size() == 0 && !Cloud.isLinked();
}

// The settings item asks first: a "No", or the "Yes" that is the second half
// of the double press that opened the dialog, keeps the link.
(:test, :cloudtest)
function cloudUnlinksOnlyAfterTheConfirmation(logger as Test.Logger) as Boolean {
    Properties.setValue("cloudApiBase", "https://api.example.test");
    Storage.setValue("cloud_token_v1", "token");
    var item = new WatchUi.MenuItem("TrueHRV Cloud", Cloud.menuLabel(), :cloud, null);
    var unlink = new Lang.Method(Cloud, :unlinkConfirmed);
    Cloud._unlinkItem = item;

    new ConfirmActionDelegate(unlink).onResponse(WatchUi.CONFIRM_NO);
    var keptOnNo = Cloud.isLinked();
    new ConfirmActionDelegate(unlink).onResponse(WatchUi.CONFIRM_YES);
    var keptOnDoublePress = Cloud.isLinked();

    Cloud.unlinkConfirmed();   // what a deliberate "Yes" runs
    var notLinked = WatchUi.loadResource(Rez.Strings.CloudNotLinked) as String;
    return keptOnNo && keptOnDoublePress && !Cloud.isLinked()
        && notLinked.equals(item.getSubLabel()) && Cloud._unlinkItem == null;
}

(:test, :cloudtest)
function cloudIgnoresAnUnknownOperation(logger as Test.Logger) as Boolean {
    Cloud.go(99, null, null);
    return true;
}

// The fields the user maps as their own source (true-hrv-cloud#14): an
// upload reply or the history saves them as the bits IntervalsSync reads.
(:test, :cloudtest)
function cloudSavesTheIntervalsFieldsToSkip(logger as Test.Logger) as Boolean {
    Storage.deleteValue(AppConfig.INTERVALS_SKIP_STORE);
    Cloud.saveSkip({ "intervals_pushed" => "queued" });
    var untouched = Storage.getValue(AppConfig.INTERVALS_SKIP_STORE) == null;
    Cloud.saveSkip({ "intervals_skip" => ["hrv", "restingHR", "other", 3] });
    var both = AppConfig.intervalsSkip() == (AppConfig.SKIP_HRV | AppConfig.SKIP_RHR);
    Cloud.saveSkip({ "intervals_skip" => ["hrvSDNN"] });
    var sdnn = AppConfig.intervalsSkip() == AppConfig.SKIP_SDNN;
    Cloud.saveSkip({ "intervals_skip" => [] });
    var none = AppConfig.intervalsSkip() == 0 && Storage.getValue(AppConfig.INTERVALS_SKIP_STORE) != null;
    Storage.deleteValue(AppConfig.INTERVALS_SKIP_STORE);
    logger.debug("untouched=" + untouched + " both=" + both + " sdnn=" + sdnn + " none=" + none);
    return untouched && both && sdnn && none;
}

// A day of `GET /v1/device/history` (keys of DailyRecord.fromDict) becomes a
// restored record that never goes to Intervals.icu.
(:test, :cloudtest)
function cloudRestoredDaysAreSyncedRecords(logger as Test.Logger) as Boolean {
    var r = new CloudRestore(null, false);
    var recs = r.parseDays([
        {
            "date" => "2026-01-14", "ts" => 1768366800, "rmssd" => 54.0,
            "lnRmssd" => 3.989, "score" => 4.98, "rhr" => 60.0, "sdnn" => 0.0,
            "pnn50" => 0.0, "artPct" => 0.0, "dur" => 60, "tags" => 0,
            "source" => "intervals_custom"
        },
        {
            "date" => "2026-01-15", "ts" => 1768458900, "rmssd" => 70.0,
            "lnRmssd" => 4.248, "score" => 7.5, "rhr" => 51.0, "sdnn" => 55.0,
            "pnn50" => 24.0, "artPct" => 1.0, "dur" => 60, "tags" => 4,
            "sleep" => 4, "ortho" => true, "sRmssd" => 30.0, "sHr" => 75.0,
            "pHr" => 88, "dHr" => 24.0, "source" => "watch"
        },
        "not a day"
    ]);
    if (recs.size() != 2) {
        return false;
    }
    var a = recs[0];
    var b = recs[1];
    logger.debug("a=" + a.date + "/" + a.rmssd + " b=" + b.date + "/" + b.pHr);
    return a.date.equals("2026-01-14") && a.rmssd == 54.0f && a.rhr == 60.0f
        && a.synced && a.src.equals(HrvModels.SRC_RESTORED)
        && a.advice == HrvModels.ADVICE_BUILDING && !a.ortho
        && b.ortho && b.pHr == 88 && b.sleep == 4 && b.tags == 4 && b.synced;
}

// Unlinking forgets the previous account's fields to skip: the watch writes
// to Intervals.icu as before.
(:test, :cloudtest)
function cloudUnlinkForgetsTheFieldsToSkip(logger as Test.Logger) as Boolean {
    var token = Storage.getValue(Cloud.TOKEN_KEY);
    var outbox = Storage.getValue(Cloud.OUTBOX_KEY);
    Storage.setValue(AppConfig.INTERVALS_SKIP_STORE, AppConfig.SKIP_HRV);
    Cloud.clearToken();
    var gone = Storage.getValue(AppConfig.INTERVALS_SKIP_STORE) == null
        && AppConfig.intervalsSkip() == 0;
    if (token != null) {
        Storage.setValue(Cloud.TOKEN_KEY, token as Application.PropertyValueType);
    }
    if (outbox != null) {
        Storage.setValue(Cloud.OUTBOX_KEY, outbox as Application.PropertyValueType);
    }
    return gone;
}

// A day without a date, a time or a reading is no day; a missing ln(rMSSD)
// is computed.
(:test, :cloudtest)
function cloudRestoreDropsIncompleteDays(logger as Test.Logger) as Boolean {
    var r = new CloudRestore(null, false);
    var recs = r.parseDays([
        {},
        { "date" => "2026-01-14", "ts" => 1768366800, "rmssd" => 0 },
        { "date" => "2026-1-14", "ts" => 1768366800, "rmssd" => 50 },
        { "date" => "2026-01-14", "rmssd" => 50 },
        { "date" => "2026-01-16", "ts" => 1768539600, "rmssd" => 50 }
    ]);
    if (recs.size() != 1) {
        logger.debug("kept=" + recs.size());
        return false;
    }
    var a = recs[0];
    logger.debug("a=" + a.date + " ln=" + a.lnRmssd);
    return a.date.equals("2026-01-16") && a.rmssd == 50.0f
        && a.lnRmssd > 3.91f && a.lnRmssd < 3.92f;
}

// Pages step back from local noon, so a DST hour never moves a page's
// date by a day. On a DST-change day noon may read 11:00 or 13:00.
(:test, :cloudtest)
function cloudRestorePagesFromLocalNoon(logger as Test.Logger) as Boolean {
    var now = Time.now();
    var noon = CloudRestore.noonOf(now);
    var info = Gregorian.info(new Time.Moment(noon), Time.FORMAT_SHORT);
    var day = Gregorian.info(now, Time.FORMAT_SHORT);
    var hour = info.hour as Number;
    logger.debug("h=" + hour + " m=" + info.min);
    return hour >= 11 && hour <= 13 && info.min == 0 && info.sec == 0
        && info.day == day.day;
}

// A week of full readings (640 beats each, distinct so nothing is shared)
// must fit in Storage and stay small in the heap: every new reading and every
// upload loads the whole outbox. Measured on fr255, the smallest watch with
// the cloud code (512 KB): about 2.8 KB per reading, 20.2 KB for 7.
(:test, :cloudtest)
function cloudAWeekOfFullReadingsFitsTheOutbox(logger as Test.Logger) as Boolean {
    Properties.setValue("cloudApiBase", "https://api.example.test");
    Storage.setValue("cloud_token_v1", "token");
    Storage.deleteValue(Cloud.OUTBOX_KEY);
    Cloud.setOutboxOverflow(false);
    var rec = new HrvModels.DailyRecord();
    var result = new HrvModels.HrvMeasurementResult();
    for (var d = 0; d < Cloud.MAX_OUTBOX; d++) {
        Cloud.go(Cloud.OP_BEGIN, null, null);
        for (var i = 0; i < Cloud.MAX_EVENTS; i++) {
            var ms = 700 + (i * 37 + d * 101) % 600;
            Cloud.go(Cloud.OP_BEAT, ms.toFloat(), true);
        }
        Cloud.go(Cloud.OP_FINISH, null, null);
        rec.date = "2026-03-0" + (d + 1);
        Cloud.go(Cloud.OP_ENQUEUE, rec, result);
    }
    var before = System.getSystemStats().usedMemory;
    var box = Cloud.readOutbox();
    var loaded = System.getSystemStats().usedMemory - before;
    logger.debug("outbox of " + box.size() + " loads " + loaded + " B");
    var full = box.size() == Cloud.MAX_OUTBOX
        && ((box[0] as Dictionary)["rr"] as String).length() == 1708;
    box = null;
    var ok = full && loaded < 24576 && !Cloud.hasOutboxOverflow();
    Storage.deleteValue(Cloud.OUTBOX_KEY);
    return ok;
}

(:test, :cloudtest)
function cloudStatusAndPlanLimitHandle402And403Cleanly(logger as Test.Logger) as Boolean {
    Properties.setValue("cloudApiBase", "https://api.example.test");
    Storage.setValue("cloud_token_v1", "token");
    Storage.deleteValue(Cloud.OUTBOX_KEY);
    Cloud.setOutboxOverflow(false);
    Cloud.setPlanLimit(false);

    var st = [0] as Array<Number>;
    Cloud.go(Cloud.OP_STATUS, st, null);
    var idleOk = (st[0] == 2);

    var rec = new HrvModels.DailyRecord();
    rec.date = "2026-03-05";
    rec.ts = 1772688000;
    rec.rmssd = 45.0f;
    rec.lnRmssd = 3.8f;
    rec.rhr = 52.0f;
    var res = new HrvModels.HrvMeasurementResult();
    Cloud.go(Cloud.OP_ENQUEUE, rec, res);

    var sync = new CloudSync();
    Cloud._sync = sync;
    sync.onUploadResponse(402, null);
    Cloud.go(Cloud.OP_STATUS, st, null);
    var on402 = Cloud.isLinked() && Cloud.hasPlanLimit() && !Cloud.hasOutboxOverflow()
        && st[0] == 4
        && (WatchUi.loadResource(Rez.Strings.CloudPlanLimit) as String).equals(Cloud.menuLabel());

    // Enqueueing beyond MAX_OUTBOX while plan-limited must not set OUTBOX_OVERFLOW_KEY.
    for (var i = 0; i < Cloud.MAX_OUTBOX + 2; i++) {
        Cloud.go(Cloud.OP_ENQUEUE, rec, res);
    }
    var noOverflow = !Cloud.hasOutboxOverflow();

    sync.onUploadResponse(403, null);
    Cloud.go(Cloud.OP_STATUS, st, null);
    var on403 = Cloud.isLinked() && !Cloud.hasPlanLimit() && st[0] == 6
        && Cloud.readOutbox().size() > 0;

    sync.onUploadResponse(402, null);
    Storage.deleteValue(Cloud.OUTBOX_KEY);
    sync.onUploadResponse(200, {});
    var clearedOn200 = !Cloud.hasPlanLimit() && !Cloud._forbidden;

    Cloud.clearToken();
    // A stale callback cannot invalidate a new link.
    Storage.setValue(Cloud.TOKEN_KEY, "new-token");
    sync.onUploadResponse(401, null);
    var keptNewLink = Cloud.getToken().equals("new-token");
    Storage.deleteValue(Cloud.TOKEN_KEY);
    Storage.deleteValue(Cloud.HISTORY_CUTOFF_KEY);
    var clearedOnUnlink = !Cloud.isLinked() && !Cloud.hasPlanLimit();

    Storage.deleteValue(Cloud.OUTBOX_KEY);
    return idleOk && on402 && noOverflow && clearedOn200 && on403 && clearedOnUnlink && keptNewLink;
}

(:test, :cloudtest)
function cloudSummaryBackfillPayloadHasNoRrAndValidFields(logger as Test.Logger) as Boolean {
    var rec = new HrvModels.DailyRecord();
    rec.date = "2026-03-05";
    rec.ts = 1772688000;
    rec.rmssd = 50.0f;
    rec.lnRmssd = 0.0f; // computed from rmssd
    rec.rhr = 54.0f;
    rec.sdnn = 41.0f;
    rec.pnn50 = 19.0f;
    rec.artPct = 2.0f;
    rec.score = 7.0f;
    rec.dur = 60;
    rec.src = "BLE";
    rec.sleep = 4;
    var p = Cloud.buildSummaryPayload(rec);
    return !p.hasKey("rr") && !p.hasKey("phases")
        && p["protocol"] == 0
        && (p["local_date"] as String).equals("2026-03-05")
        && ((p["summary"] as Dictionary)["ln_rmssd"] as Float) > 3.9f;
}

(:test, :cloudtest)
function cloudBackfillKeepsCursorOn429AndRejectsLateReply(logger as Test.Logger) as Boolean {
    Properties.setValue("cloudApiBase", "https://api.example.test");
    Storage.setValue(Cloud.TOKEN_KEY, "old-token");
    var pending = ["old-token", Cloud.baseUrl(), 1772688000, 1772601600];
    Storage.setValue(Cloud.BACKFILL_KEY, pending);
    var worker = new CloudBackfill(pending);
    Cloud._backfill = worker;

    worker.onResponse(429, null);
    var saved = Storage.getValue(Cloud.BACKFILL_KEY) as Array;
    var keptCursor = saved[3] == 1772601600 && Cloud._backfill == worker;
    Cloud.clearToken();

    Storage.setValue(Cloud.TOKEN_KEY, "new-token");
    worker.onResponse(401, null);
    var isolated = Cloud.getToken().equals("new-token")
        && Storage.getValue(Cloud.BACKFILL_KEY) == null
        && Cloud._backfill == null;
    Storage.deleteValue(Cloud.TOKEN_KEY);
    Storage.deleteValue(Cloud.HISTORY_CUTOFF_KEY);
    return keptCursor && isolated;
}

(:test, :cloudtest)
function cloudMenuLabelsAndStatusReportPendingAndOverflowCounts(logger as Test.Logger) as Boolean {
    Properties.setValue("cloudApiBase", "https://api.example.test");
    Storage.setValue(Cloud.TOKEN_KEY, "token");
    Storage.deleteValue(Cloud.OUTBOX_KEY);
    Cloud.setOutboxOverflow(false);
    Cloud.setPlanLimit(false);
    Cloud._forbidden = false;
    Cloud._sync = null;

    var st1 = [0] as Array<Number>;
    var st2 = [0, 99] as Array<Number>;
    Cloud.go(Cloud.OP_STATUS, st1, null);
    Cloud.go(Cloud.OP_STATUS, st2, null);
    var emptyOk = st1[0] == 2 && st2[0] == 2 && st2[1] == 0
        && (WatchUi.loadResource(Rez.Strings.CloudLinked) as String).equals(Cloud.menuLabel())
        && (WatchUi.loadResource(Rez.Strings.MenuSyncNone) as String).equals(Cloud.syncMenuLabel());

    var rec = new HrvModels.DailyRecord();
    rec.date = "2026-03-05";
    rec.ts = 1772688000;
    rec.rmssd = 45.0f;
    rec.lnRmssd = 3.8f;
    rec.rhr = 52.0f;
    var res = new HrvModels.HrvMeasurementResult();
    Cloud.go(Cloud.OP_ENQUEUE, rec, res);
    rec.date = "2026-03-06";
    Cloud.go(Cloud.OP_ENQUEUE, rec, res);

    Cloud.go(Cloud.OP_STATUS, st2, null);
    var wantPending = "2 " + (WatchUi.loadResource(Rez.Strings.CloudPending) as String);
    var pendingOk = st2[0] == 3 && st2[1] == 2
        && wantPending.equals(Cloud.menuLabel())
        && wantPending.equals(Cloud.syncMenuLabel());

    for (var i = 0; i < Cloud.MAX_OUTBOX; i++) {
        rec.date = "2026-03-1" + i.toString();
        Cloud.go(Cloud.OP_ENQUEUE, rec, res);
    }
    Cloud.go(Cloud.OP_STATUS, st2, null);
    var wantMenuOver = (WatchUi.loadResource(Rez.Strings.CloudOutboxOverflow) as String) + " (7/7)";
    var wantSyncOver = (WatchUi.loadResource(Rez.Strings.CloudOutboxFull) as String) + " (7/7)";
    var overflowOk = Cloud.hasOutboxOverflow() && st2[1] == Cloud.MAX_OUTBOX
        && wantMenuOver.equals(Cloud.menuLabel())
        && wantSyncOver.equals(Cloud.syncMenuLabel());

    Cloud.clearToken();
    Storage.deleteValue(Cloud.HISTORY_CUTOFF_KEY);
    return emptyOk && pendingOk && overflowOk;
}

(:test, :cloudtest)
class CloudSyncWithScriptedResponses extends CloudSync {
    public function initialize() {
        CloudSync.initialize();
    }

    protected function send() as Void {
        // The test supplies HTTP responses explicitly.
    }
}

(:test, :cloudtest)
function cloudManualSyncResetsFailedStateAndUpdatesMenuItem(logger as Test.Logger) as Boolean {
    Properties.setValue("cloudApiBase", "https://api.example.test");
    Storage.setValue(Cloud.TOKEN_KEY, "token");
    Storage.deleteValue(Cloud.OUTBOX_KEY);
    Cloud.setOutboxOverflow(false);
    Cloud.setPlanLimit(false);
    Cloud._forbidden = false;
    Cloud._sync = null;

    var item = new WatchUi.MenuItem("Sync Cloud", "...", :cloud_sync, null);
    Cloud.go(Cloud.OP_MANUAL_SYNC, item, null);
    var emptySub = (WatchUi.loadResource(Rez.Strings.MenuSyncNone) as String).equals(item.getSubLabel())
        && Cloud._syncItem == null;

    var rec = new HrvModels.DailyRecord();
    rec.date = "2026-03-05";
    rec.ts = 1772688000;
    rec.rmssd = 45.0f;
    rec.lnRmssd = 3.8f;
    rec.rhr = 52.0f;
    var res = new HrvModels.HrvMeasurementResult();
    Cloud.go(Cloud.OP_ENQUEUE, rec, res);
    rec.date = "2026-03-06";
    Cloud.go(Cloud.OP_ENQUEUE, rec, res);

    var sync = new CloudSyncWithScriptedResponses();
    Cloud._sync = sync;
    // Exhaust MAX_RETRIES = 3 to enter _failed state.
    for (var i = 0; i < 4; i++) {
        sync.onUploadResponse(500, null);
        sync.cancelRetry();
    }
    var st = [0, 0] as Array<Number>;
    Cloud.go(Cloud.OP_STATUS, st, null);
    var failedBefore = sync.hasFailed() && st[0] == 5 && st[1] == 2;

    Cloud.go(Cloud.OP_MANUAL_SYNC, item, null);
    var resetFailed = !sync.hasFailed();

    // 402 plan limit and 403 forbidden are cleared by manual sync.
    Cloud._syncItem = item;
    sync.onUploadResponse(402, null);
    var on402 = Cloud.hasPlanLimit() && Cloud._syncItem == null
        && (WatchUi.loadResource(Rez.Strings.CloudPlanLimit) as String).equals(item.getSubLabel());
    Cloud.go(Cloud.OP_MANUAL_SYNC, item, null);
    var cleared402 = !Cloud.hasPlanLimit();

    Cloud._syncItem = item;
    sync.onUploadResponse(403, null);
    var on403 = Cloud._forbidden && Cloud._syncItem == null
        && (WatchUi.loadResource(Rez.Strings.MenuSyncFail) as String).equals(item.getSubLabel());
    Cloud.go(Cloud.OP_MANUAL_SYNC, item, null);
    var cleared403 = !Cloud._forbidden;

    // Draining updates sublabel with remaining count and clears _syncItem on completion.
    Cloud._syncItem = item;
    sync.onUploadResponse(200, {});
    var midDrain = ("1 " + (WatchUi.loadResource(Rez.Strings.CloudPending) as String)).equals(item.getSubLabel())
        && Cloud._syncItem == item;
    sync.onUploadResponse(200, {});
    var doneDrain = (WatchUi.loadResource(Rez.Strings.MenuSyncOk) as String).equals(item.getSubLabel())
        && Cloud._syncItem == null;

    // Unlink clears any stored menu item reference.
    Cloud._syncItem = item;
    Cloud.clearToken();
    var clearedUnlink = Cloud._syncItem == null;
    Storage.deleteValue(Cloud.HISTORY_CUTOFF_KEY);

    return emptySub && failedBefore && resetFailed
        && on402 && cleared402 && on403 && cleared403
        && midDrain && doneDrain && clearedUnlink;
}

(:test, :cloudtest)
function historySortByTimestampHandlesSortedAndUnsortedInputs(logger as Test.Logger) as Boolean {
    var empty = [] as Array<HrvModels.DailyRecord>;
    HistoryStore.sortByTimestamp(empty);

    var one = new HrvModels.DailyRecord();
    one.ts = 100;
    var single = [one] as Array<HrvModels.DailyRecord>;
    HistoryStore.sortByTimestamp(single);

    var sorted = [] as Array<HrvModels.DailyRecord>;
    for (var i = 0; i < 10; i++) {
        var r = new HrvModels.DailyRecord();
        r.ts = 1772000000 + i * 86400;
        r.date = "2026-03-0" + (i + 1);
        sorted.add(r);
    }
    HistoryStore.sortByTimestamp(sorted);
    var sortedOk = true;
    for (var i = 0; i < 10; i++) {
        if (sorted[i].ts != 1772000000 + i * 86400) {
            sortedOk = false;
        }
    }

    var unsorted = [] as Array<HrvModels.DailyRecord>;
    var order = [5, 2, 4, 2, 1, 3] as Array<Number>;
    for (var i = 0; i < order.size(); i++) {
        var r = new HrvModels.DailyRecord();
        r.ts = order[i];
        r.date = "d" + i;
        unsorted.add(r);
    }
    HistoryStore.sortByTimestamp(unsorted);
    var unsortedOk = unsorted[0].ts == 1
        && unsorted[1].ts == 2 && unsorted[1].date.equals("d1")
        && unsorted[2].ts == 2 && unsorted[2].date.equals("d3")
        && unsorted[3].ts == 3
        && unsorted[4].ts == 4
        && unsorted[5].ts == 5;

    return empty.size() == 0 && single.size() == 1 && sortedOk && unsortedOk;
}

(:test, :cloudtest)
function cloudSummaryPayloadWithConfigMatchesBuildSummaryPayload(logger as Test.Logger) as Boolean {
    var cfg = Cloud.readSummaryConfig();

    var morning = new HrvModels.DailyRecord();
    morning.date = "2026-03-05";
    morning.ts = 1772688000;
    morning.rmssd = 50.0f;
    morning.lnRmssd = 0.0f;
    morning.rhr = 54.0f;
    morning.sdnn = 41.0f;
    morning.pnn50 = 19.0f;
    morning.artPct = 2.0f;
    morning.score = 7.0f;
    morning.dur = 60;
    morning.src = "BLE";
    morning.sleep = 4;
    morning.tags = 5;
    morning.advice = 1;

    var p1 = Cloud.buildSummaryPayload(morning);
    var p2 = Cloud.buildSummaryPayloadWithConfig(morning, cfg);
    var c1 = p1["config"] as Dictionary;
    var c2 = p2["config"] as Dictionary;
    var s1 = p1["summary"] as Dictionary;
    var s2 = p2["summary"] as Dictionary;
    var morningOk = p1["started_at"] == p2["started_at"]
        && (p1["local_date"] as String).equals(p2["local_date"] as String)
        && p1["tz_offset_min"] == p2["tz_offset_min"]
        && p1["protocol"] == p2["protocol"]
        && (p1["app_version"] as String).equals(p2["app_version"] as String)
        && p1["tags"] == p2["tags"]
        && p1["advice"] == p2["advice"]
        && c1["duration_sec"] == c2["duration_sec"]
        && c1["ortho_phase_sec"] == c2["ortho_phase_sec"]
        && c1["warmup_sec"] == c2["warmup_sec"]
        && c1["artifact_threshold_pct"] == c2["artifact_threshold_pct"]
        && c1["guided_breathing"] == c2["guided_breathing"]
        && c1["readiness_metric"] == c2["readiness_metric"]
        && (c1["sensor"] as String).equals(c2["sensor"] as String)
        && s1["rmssd"] == s2["rmssd"]
        && s1["ln_rmssd"] == s2["ln_rmssd"]
        && s1["quality"] == s2["quality"];

    var ortho = new HrvModels.DailyRecord();
    ortho.date = "2026-03-06";
    ortho.ts = 1772774400;
    ortho.rmssd = 62.0f;
    ortho.lnRmssd = 4.127f;
    ortho.rhr = 50.0f;
    ortho.dur = 0; // out of range -> falls back to default_duration_sec
    ortho.ortho = true;
    ortho.sRmssd = 28.0f;
    ortho.sHr = 74.0f;
    ortho.pHr = 89;
    ortho.dHr = 24.0f;
    ortho.src = "ANT+";

    var o1 = Cloud.buildSummaryPayload(ortho);
    var o2 = Cloud.buildSummaryPayloadWithConfig(ortho, cfg);
    var oc1 = o1["config"] as Dictionary;
    var oc2 = o2["config"] as Dictionary;
    var os1 = o1["summary"] as Dictionary;
    var os2 = o2["summary"] as Dictionary;
    var orthoOk = o1["protocol"] == 1 && o2["protocol"] == 1
        && oc1["duration_sec"] == oc2["duration_sec"]
        && (oc1["duration_sec"] as Number) >= 20
        && os1["stand_rmssd"] == os2["stand_rmssd"]
        && os1["peak_hr"] == os2["peak_hr"];

    return morningOk && orthoOk;
}

(:test, :cloudtest)
function cloudBackfillCachesEligibleRecordsAcrossBatchesAndSingleDayRetry(logger as Test.Logger) as Boolean {
    Properties.setValue("cloudApiBase", "https://api.example.test");
    Storage.setValue(Cloud.TOKEN_KEY, "cache-token");
    Storage.deleteValue(Cloud.HISTORY_CUTOFF_KEY);

    var baseTs = 1770000000;
    var all = [] as Array<HrvModels.DailyRecord>;
    for (var i = 0; i < 18; i++) {
        var r = new HrvModels.DailyRecord();
        var day = i + 1;
        r.date = "2026-02-" + (day < 10 ? "0" + day : "" + day);
        r.ts = baseTs + i * 86400;
        r.rmssd = 50.0f + i;
        r.lnRmssd = 3.9f;
        r.rhr = 52.0f;
        r.dur = 60;
        r.src = "BLE";
        all.add(r);
    }
    var restored = new HrvModels.DailyRecord();
    restored.date = "2026-02-20";
    restored.ts = baseTs + 19 * 86400;
    restored.rmssd = 55.0f;
    restored.src = HrvModels.SRC_RESTORED;
    all.add(restored);

    var badDate = new HrvModels.DailyRecord();
    badDate.date = "bad";
    badDate.ts = baseTs + 20 * 86400;
    badDate.rmssd = 55.0f;
    badDate.src = "BLE";
    all.add(badDate);

    var badRmssd = new HrvModels.DailyRecord();
    badRmssd.date = "2026-02-22";
    badRmssd.ts = baseTs + 21 * 86400;
    badRmssd.rmssd = 0.0f;
    badRmssd.src = "BLE";
    all.add(badRmssd);

    HistoryStore.saveHistoryOnly(all);

    var upper = baseTs + 25 * 86400;
    var pending = ["cache-token", Cloud.baseUrl(), upper, 0];
    Storage.setValue(Cloud.BACKFILL_KEY, pending);
    var worker = new CloudBackfill(pending);
    Cloud._backfill = worker;

    var batch1 = worker.nextDays();
    var cached = worker._records;
    var batch1Ok = batch1.size() == 15
        && cached != null && cached.size() == 18;

    // Clear flash storage to prove subsequent batches & 422 retries use _records.
    Storage.deleteValue(HistoryStore.STORAGE_KEY);

    worker._singleDay = true;
    var retryOne = worker.nextDays();
    var retryOk = retryOne.size() == 1
        && retryOne[0]["started_at"] == batch1[0]["started_at"]
        && worker._records != null;

    worker._singleDay = false;
    pending[3] = batch1[14]["started_at"] as Number;
    var batch2 = worker.nextDays();
    var batch2Ok = batch2.size() == 3
        && batch2[0]["started_at"] == baseTs + 15 * 86400
        && batch2[2]["started_at"] == baseTs + 17 * 86400;

    pending[3] = batch2[2]["started_at"] as Number;
    var batch3 = worker.nextDays();
    var batch3Ok = batch3.size() == 0;

    worker.cancel();
    Cloud._backfill = null;
    Storage.deleteValue(Cloud.BACKFILL_KEY);
    Storage.deleteValue(Cloud.TOKEN_KEY);
    Storage.deleteValue(Cloud.HISTORY_CUTOFF_KEY);
    Storage.deleteValue(HistoryStore.STORAGE_KEY);
    return batch1Ok && retryOk && batch2Ok && batch3Ok;
}

(:test, :cloudtest)
function cloudBackfillClearsCacheOnErrorsAndCancel(logger as Test.Logger) as Boolean {
    Properties.setValue("cloudApiBase", "https://api.example.test");
    Storage.setValue(Cloud.TOKEN_KEY, "err-token");
    Storage.deleteValue(Cloud.HISTORY_CUTOFF_KEY);

    var rec = new HrvModels.DailyRecord();
    rec.date = "2026-03-05";
    rec.ts = 1772688000;
    rec.rmssd = 52.0f;
    rec.lnRmssd = 3.95f;
    rec.dur = 60;
    rec.src = "BLE";
    HistoryStore.saveHistoryOnly([rec] as Array<HrvModels.DailyRecord>);

    var pending = ["err-token", Cloud.baseUrl(), 1772774400, 0];
    Storage.setValue(Cloud.BACKFILL_KEY, pending);
    var worker = new CloudBackfill(pending);
    Cloud._backfill = worker;

    // 1. cancel() clears _records
    worker.nextDays();
    var loaded1 = worker._records != null;
    worker.cancel();
    var clearedOnCancel = worker._records == null;

    // 2. 429 triggers retry() and clears _records
    worker.nextDays();
    worker.onResponse(429, null);
    var clearedOn429 = worker._records == null;
    worker.cancel();

    // 3. 402 and 403 clear _records
    worker.nextDays();
    worker.onResponse(402, null);
    var clearedOn402 = worker._records == null && Cloud.hasPlanLimit();
    Cloud.setPlanLimit(false);

    worker.nextDays();
    worker.onResponse(403, null);
    var clearedOn403 = worker._records == null && Cloud._forbidden;
    Cloud._forbidden = false;

    // 4. 422 on final day advances to empty batch and clears _records
    worker.nextDays();
    worker._singleDay = true;
    worker.onResponse(422, null);
    var clearedOn422 = worker._records == null;
    worker.cancel();

    // 5. 401 clears _records and unlinks
    Cloud._backfill = worker;
    pending[3] = 0;
    Storage.setValue(Cloud.BACKFILL_KEY, pending);
    worker.nextDays();
    worker.onResponse(401, null);
    var clearedOn401 = worker._records == null && !Cloud.isLinked();

    Cloud._backfill = null;
    Storage.deleteValue(Cloud.BACKFILL_KEY);
    Storage.deleteValue(Cloud.TOKEN_KEY);
    Storage.deleteValue(Cloud.HISTORY_CUTOFF_KEY);
    Storage.deleteValue(Cloud.PLAN_LIMIT_KEY);
    Storage.deleteValue(HistoryStore.STORAGE_KEY);
    return loaded1 && clearedOnCancel && clearedOn429 && clearedOn402
        && clearedOn403 && clearedOn422 && clearedOn401;
}

(:test, :cloudtest)
function cloudBackfillBoundsMemoryAndDeduplicatesDates(logger as Test.Logger) as Boolean {
    Storage.deleteValue(Cloud.HISTORY_CUTOFF_KEY);
    var base = new Time.Moment(1770000000);
    var history = [] as Array<HrvModels.DailyRecord>;
    for (var i = 0; i < 75; i++) {
        var rec = new HrvModels.DailyRecord();
        rec.ts = base.value() + i * 86400;
        rec.date = HistoryStore.formatDateKey(new Time.Moment(rec.ts));
        rec.rmssd = 50.0f;
        rec.src = "BLE";
        history.add(rec);
    }
    // Legacy storage can contain two readings for one date. Keep the newer.
    history[0].date = history[1].date;
    var saved = HistoryStore.saveHistoryOnly(history);
    history = [] as Array<HrvModels.DailyRecord>;

    var pending = ["token", "https://api.example.test", base.value() + 74 * 86400, 0];
    var worker = new CloudBackfill(pending);
    var before = System.getSystemStats().usedMemory;
    var peak = 0;
    var count = 0;
    var expected = base.value() + 86400;
    var valid = true;
    for (var batch = 0; batch < 5; batch++) {
        var days = worker.nextDays();
        var usage = System.getSystemStats().usedMemory - before;
        if (usage > peak) { peak = usage; }
        for (var j = 0; j < days.size(); j++) {
            var ts = days[j]["started_at"] as Number;
            valid = valid && ts == expected;
            expected += 86400;
            pending[3] = ts;
            count += 1;
        }
    }
    var empty = worker.nextDays().size() == 0;
    worker.cancel();
    Storage.deleteValue(HistoryStore.STORAGE_KEY);
    logger.debug("75-day backfill: largest cache and batch sample " + peak + " B");
    return saved && valid && count == 74 && empty && peak < 65536 && worker._records == null;
}

(:test, :cloudtest)
function cloudServerChangeIgnoresOldCallbacksAndQueue(logger as Test.Logger) as Boolean {
    var previous = "https://api.example.test";
    var next = "https://next.example.test";
    Properties.setValue("cloudApiBase", previous);
    Cloud.clearToken();
    Storage.setValue(Cloud.TOKEN_KEY, "previous-token");
    Storage.setValue(Cloud.TOKEN_BASE_KEY, previous);
    var oldSync = new CloudSync();
    Cloud._sync = oldSync;
    var oldRestore = new CloudRestore(null, false);
    Cloud._restore = oldRestore;
    var rec = new HrvModels.DailyRecord();
    rec.date = "2026-03-05";
    Cloud.go(Cloud.OP_ENQUEUE, rec, new HrvModels.HrvMeasurementResult());
    var queued = Cloud.readOutbox().size() == 1;

    Properties.setValue("cloudApiBase", next);
    var invalidated = !Cloud.isLinked();
    oldRestore.onResponse(200, {"intervals_skip" => ["hrv"]});
    oldSync.onUploadResponse(200, {});
    var ignored = AppConfig.intervalsSkip() == 0 && Cloud.readOutbox().size() == 1;
    var relinked = Cloud.completeLink("next-token");
    oldSync.onUploadResponse(401, null);
    var isolated = Cloud.getToken().equals("next-token") && Cloud.readOutbox().size() == 0;

    Cloud.clearToken();
    Properties.setValue("cloudApiBase", previous);
    Storage.deleteValue(Cloud.HISTORY_CUTOFF_KEY);
    return queued && invalidated && ignored && relinked && isolated;
}

(:test, :cloudtest)
function cloudBackfillStatusAndLabelsStayUnifiedWithSettingsAndSummary(logger as Test.Logger) as Boolean {
    Properties.setValue("cloudApiBase", "https://api.example.test");
    Cloud.clearToken();
    Storage.setValue(Cloud.TOKEN_KEY, "bf-token");
    Storage.setValue(Cloud.TOKEN_BASE_KEY, Cloud.baseUrl());
    Storage.deleteValue(Cloud.OUTBOX_KEY);

    var pending = ["bf-token", Cloud.baseUrl(), 1772774400, 0];
    Storage.setValue(Cloud.BACKFILL_KEY, pending);
    var worker = new CloudBackfill(pending);
    Cloud._backfill = worker;

    var st = [0, 99] as Array<Number>;
    Cloud.go(Cloud.OP_STATUS, st, null);
    var bfStr = WatchUi.loadResource(Rez.Strings.CloudBackfill) as String;
    var backfillOk = st[0] == 7 && st[1] == 0
        && bfStr.equals(Cloud.menuLabel())
        && bfStr.equals(Cloud.syncMenuLabel());

    // Plan limit and access errors override backfill in both menu labels.
    Cloud.setPlanLimit(true);
    var planStr = WatchUi.loadResource(Rez.Strings.CloudPlanLimit) as String;
    var planOk = planStr.equals(Cloud.menuLabel()) && planStr.equals(Cloud.syncMenuLabel());
    Cloud.setPlanLimit(false);

    Cloud._forbidden = true;
    var failStr = WatchUi.loadResource(Rez.Strings.MenuSyncFail) as String;
    var forbOk = failStr.equals(Cloud.menuLabel()) && failStr.equals(Cloud.syncMenuLabel());
    Cloud._forbidden = false;

    // Non-empty outbox takes precedence over backfill.
    var rec = new HrvModels.DailyRecord();
    rec.date = "2026-03-05";
    rec.ts = 1772688000;
    rec.rmssd = 50.0f;
    Cloud.go(Cloud.OP_ENQUEUE, rec, new HrvModels.HrvMeasurementResult());
    Cloud.go(Cloud.OP_STATUS, st, null);
    var wantPend = "1 " + (WatchUi.loadResource(Rez.Strings.CloudPending) as String);
    var outboxOk = st[0] == 3 && st[1] == 1
        && wantPend.equals(Cloud.menuLabel())
        && wantPend.equals(Cloud.syncMenuLabel());

    Cloud.clearToken();
    Storage.deleteValue(Cloud.HISTORY_CUTOFF_KEY);
    return backfillOk && planOk && forbOk && outboxOk;
}

(:test, :cloudtest)
function cloudManualSyncForceResumesBackfillAndTracksProgress(logger as Test.Logger) as Boolean {
    Properties.setValue("cloudApiBase", "https://api.example.test");
    Cloud.clearToken();
    Storage.setValue(Cloud.TOKEN_KEY, "resume-token");
    Storage.setValue(Cloud.TOKEN_BASE_KEY, Cloud.baseUrl());
    Storage.deleteValue(Cloud.OUTBOX_KEY);
    Storage.deleteValue(Cloud.HISTORY_CUTOFF_KEY);

    var rec = new HrvModels.DailyRecord();
    rec.date = "2026-03-05";
    rec.ts = 1772688000;
    rec.rmssd = 52.0f;
    rec.lnRmssd = 3.95f;
    rec.dur = 60;
    rec.src = "BLE";
    HistoryStore.saveHistoryOnly([rec] as Array<HrvModels.DailyRecord>);

    var pending = ["resume-token", Cloud.baseUrl(), 1772774400, 0];
    Storage.setValue(Cloud.BACKFILL_KEY, pending);
    var worker = new CloudBackfill(pending);
    Cloud._backfill = worker;

    // Enter paused retry timer via 429.
    worker.onResponse(429, null);
    var hadTimer = worker.hasPendingRetry();

    var item = new WatchUi.MenuItem("Sync Cloud", "...", :cloud_sync, null);
    if (System.getDeviceSettings().phoneConnected) {
        Cloud.go(Cloud.OP_MANUAL_SYNC, item, null);
    } else {
        Cloud._syncItem = item;
        worker.forceResume();
    }
    var timerCleared = !worker.hasPendingRetry();

    // Error callbacks update _syncItem and clear it.
    Cloud._syncItem = item;
    worker.onResponse(402, null);
    var on402 = Cloud._syncItem == null
        && (WatchUi.loadResource(Rez.Strings.CloudPlanLimit) as String).equals(item.getSubLabel());
    Cloud.setPlanLimit(false);

    Cloud._syncItem = item;
    worker.onResponse(403, null);
    var on403 = Cloud._syncItem == null
        && (WatchUi.loadResource(Rez.Strings.MenuSyncFail) as String).equals(item.getSubLabel());
    Cloud._forbidden = false;

    // Final batch 200 completes backfill and updates _syncItem to MenuSyncOk.
    worker.nextDays();
    Cloud._syncItem = item;
    worker.onResponse(200, {});
    var doneOk = Cloud._backfill == null && Cloud._syncItem == null
        && (WatchUi.loadResource(Rez.Strings.MenuSyncOk) as String).equals(item.getSubLabel());

    Cloud.clearToken();
    Storage.deleteValue(Cloud.HISTORY_CUTOFF_KEY);
    Storage.deleteValue(HistoryStore.STORAGE_KEY);
    return hadTimer && timerCleared && on402 && on403 && doneOk;
}

(:test, :cloudtest)
function cloudSettingsMenuRowsSyncOnLinkAndUnlink(logger as Test.Logger) as Boolean {
    Properties.setValue("cloudApiBase", "https://api.example.test");
    Cloud.clearToken();
    Storage.deleteValue(Cloud.HISTORY_CUTOFF_KEY);

    var menu = SettingsMenu.createMenu();
    var unlinkedOk = menu.findItemById(:cloud) >= 0
        && menu.findItemById(:cloud_sync) < 0
        && menu.findItemById(:cloud_restore) < 0
        && menu.findItemById(:forget_sensor) >= 0;

    // Simulate completing link and returning from CloudLinkView.
    Storage.setValue(Cloud.TOKEN_BASE_KEY, Cloud.baseUrl());
    Storage.setValue(Cloud.TOKEN_KEY, "menu-token");
    Cloud.syncMenuRows();
    var syncIdx = menu.findItemById(:cloud_sync);
    var restoreIdx = menu.findItemById(:cloud_restore);
    var forgetIdx = menu.findItemById(:forget_sensor);
    var linkedOk = syncIdx >= 0 && restoreIdx >= 0 && forgetIdx > restoreIdx;

    // Confirming unlink removes :cloud_sync and :cloud_restore and updates :cloud.
    var cloudIdx = menu.findItemById(:cloud);
    Cloud._unlinkItem = (cloudIdx >= 0) ? menu.getItem(cloudIdx) : null;
    Cloud.unlinkConfirmed();
    var cloudItem = (cloudIdx >= 0) ? menu.getItem(cloudIdx) : null;
    var notLinked = WatchUi.loadResource(Rez.Strings.CloudNotLinked) as String;
    var unlinkedAfterOk = menu.findItemById(:cloud_sync) < 0
        && menu.findItemById(:cloud_restore) < 0
        && menu.findItemById(:forget_sensor) >= 0
        && cloudItem != null && notLinked.equals(cloudItem.getSubLabel());

    Cloud.go(Cloud.OP_MENU_ADD, null, null);
    var detachedOk = Cloud._settingsMenu == null;

    Storage.deleteValue(Cloud.HISTORY_CUTOFF_KEY);
    return unlinkedOk && linkedOk && unlinkedAfterOk && detachedOk;
}
