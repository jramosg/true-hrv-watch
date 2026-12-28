import Toybox.Lang;
import Toybox.Test;
import Toybox.Time;

(:test)
function watchOnlyLocksToIbiAndDoesNotBridgeGaps(logger as Test.Logger) as Boolean {
    var spy = new SensorGapSpyDelegate();
    var mgr = new SensorManager(spy);
    mgr.start(HrvModels.SENSOR_WATCH);
    var w = mgr.getWatchReceiver();
    if (w == null) {
        logger.error("Native interval listener could not start");
        return false;
    }
    mgr.onBleBeat(60, 1000.0f);
    mgr.onAntBeat(60, 1000.0f);
    w.processCallback([0, 299, 2001] as Array<Number>, 100);
    Test.assertMessage(!mgr.isBleActive() && !mgr.isAntActive(), "direct radios off");
    Test.assertMessage(spy.beats.size() == 0 && mgr.getLockedSource().length() == 0, "invalid prelock");
    w.processCallback([950, 1000] as Array<Number>, 2100);
    Test.assertMessage(mgr.getLockedSource().equals("WATCH"), "native source never inferred");
    Test.assertMessage(spy.beats.size() == 2 && spy.beats[0] == 950.0f && spy.gaps == 0, "batch");
    w.processCallback(null, 6100);
    w.processCallback(null, 7100);
    w.processCallback([980] as Array<Number>, 8100);
    Test.assertMessage(spy.gaps == 1 && spy.beats.size() == 3, "one gap for one outage");
    for (var i = 0; i < 21; i++) { mgr.tick(); }
    Test.assertMessage(mgr.getStatus() == mgr.STATUS_CONNECTED, "no startup timeout after lock");
    mgr.dispose();
    w.processCallback([990] as Array<Number>, 9100);
    Test.assertMessage(spy.beats.size() == 3, "ignore stale callbacks");
    spy.onAppStop();
    return true;
}

(:test)
function watchNoIntervalsTimesOutWithoutRadioFallback(logger as Test.Logger) as Boolean {
    var spy = new SensorGapSpyDelegate();
    var mgr = new SensorManager(spy);
    mgr.start(HrvModels.SENSOR_WATCH);
    for (var i = 0; i < WatchSensorReceiver.NO_IBI_TIMEOUT_S; i++) { mgr.tick(); }
    mgr.ensureSearching(HrvModels.SENSOR_AUTO);
    var ok = mgr.getStatus() == mgr.STATUS_ERROR_NO_RR && mgr.getWatchReceiver() == null
        && !mgr.isBleActive() && !mgr.isAntActive() && spy.beats.size() == 0;
    mgr.dispose();
    spy.onAppStop();
    return ok;
}

(:test)
function watchSourcesSurviveHistoryAndIntervalsRestore(logger as Test.Logger) as Boolean {
    var sources = ["ANT+", "BLE", "OPT", "WATCH"] as Array<String>;
    for (var i = 0; i < sources.size(); i++) {
        var src = sources[i];
        var result = new HrvModels.HrvMeasurementResult();
        result.sensorType = src;
        var local = HrvModels.DailyRecord.fromResult(result, Time.now());
        var saved = HrvModels.DailyRecord.fromCompact(local.toCompact());
        Test.assertMessage(saved.src.equals(src) && !saved.restored, "local " + src);
        Test.assertMessage(HrvModels.fitSensorSourceCode(src) == i + 1, "FIT " + src);
        var note = "TrueHRV | Custom HRV" + IntervalsNotes.sensorNote(src, 0);
        Test.assertMessage(note.equals("TrueHRV | Custom HRV | Sensor: " + src), "write " + src);
        var merged = "My note | Sensor: BLE\n" + note + " | Tags: Travel";
        var own = IntervalsNotes.ownLine(merged);
        Test.assertMessage(own != null, "find the TrueHRV line");
        IntervalsNotes.restoreSensor(own as String, saved);
        saved.markRestored();
        var restored = HrvModels.DailyRecord.fromCompact(saved.toCompact());
        Test.assertMessage(restored.src.equals(src) && restored.restored && restored.synced, "restore " + src);
    }
    var unrelated = new HrvModels.DailyRecord();
    IntervalsNotes.restoreSensor("TrueHRV | Tags: Travel | Sensor: BLE", unrelated);
    Test.assertMessage(unrelated.src.equals(HrvModels.SRC_RESTORED),
        "sensor text in user tags is ignored");
    IntervalsNotes.restoreSensor("TrueHRV | Custom HRV | Sensor: WATCHX", unrelated);
    return HrvModels.fitSensorSourceCode("") == 0
        && unrelated.src.equals(HrvModels.SRC_RESTORED);
}

(:test)
function watchRestoredRecordKeepsCustomFieldsAndLegacyLayout(
        logger as Test.Logger) as Boolean {
    var legacy = new HrvModels.DailyRecord();
    IntervalsNotes.restoreSensor("TrueHRV | Custom HRV", legacy);
    legacy.markRestored();
    var old = legacy.toCompact();
    var legacyRead = HrvModels.DailyRecord.fromCompact(old);
    Test.assertMessage(old.size() == 24 && legacyRead.synced
        && legacyRead.src.equals(HrvModels.SRC_RESTORED), "unlabelled restore");
    Test.assertMessage(IntervalsNotes.sensorNote(legacyRead.src, 0).length() == 0,
        "unlabelled notes omit the source field");

    var watch = new HrvModels.DailyRecord();
    watch.src = HrvModels.SRC_WATCH;
    watch.customFields = { "sleep" => 2 } as Dictionary<String, Object>;
    watch.markRestored();
    var compact = watch.toCompact();
    var restored = HrvModels.DailyRecord.fromCompact(compact);
    var fields = restored.customFields;
    Test.assertMessage(compact.size() == 26 && restored.restored
        && restored.synced && restored.src.equals(HrvModels.SRC_WATCH),
        "labelled restore");
    return fields != null && fields["sleep"] == 2;
}

(:test)
function watchAndOpticalHaveSeparateBaselines(logger as Test.Logger) as Boolean {
    var sources = ["ANT+", "WATCH", "OPT", "BLE", "", "WATCH"] as Array<String>;
    var all = [] as Array<HrvModels.DailyRecord>;
    for (var i = 0; i < sources.size(); i++) {
        var rec = new HrvModels.DailyRecord();
        rec.src = sources[i];
        rec.date = "2026-01-0" + (i + 1).toString();
        rec.ts = 1767225600 + i * 86400;
        rec.rhr = 60.0f;
        rec.rmssd = rec.src.equals("WATCH") ? 54.6f : 20.1f;
        rec.lnRmssd = rec.src.equals("WATCH") ? 4.0f : 3.0f;
        all.add(rec);
    }
    var watch = BaselineEngine.evaluateWith(all[5], all, HrvModels.METRIC_LN_RMSSD);
    Test.assertMessage(watch.daysCollected == 2 && watch.baseline7d == 4.0f, "WATCH only");
    var opt = BaselineEngine.evaluateWith(all[2], all, HrvModels.METRIC_LN_RMSSD);
    Test.assertMessage(opt.daysCollected == 1, "OPT only");
    var direct = BaselineEngine.evaluateWith(all[4], all, HrvModels.METRIC_NORMALISED);
    Test.assertMessage(direct.daysCollected == 3, "ANT+/BLE/legacy");
    var recent = HistoryStore.recentOf(all, 14);
    return recent.size() == 2 && recent[0] == all[1] && recent[1] == all[5];
}

(:test, :cloudtest)
function watchCloudPayloadAndRestoreKeepSensor(logger as Test.Logger) as Boolean {
    var result = new HrvModels.HrvMeasurementResult();
    result.sensorType = HrvModels.SRC_WATCH;
    result.rmssd = 55.0f;
    result.isOrthostatic = true;
    result.standRmssd = 25.0f;
    result.standHr = 80.0f;
    result.peakStandHr = 100;
    result.orthoDeltaHr = 20.0f;
    var rec = HrvModels.DailyRecord.fromResult(result, Time.now());
    var live = Cloud.buildPayload(rec, result, null);
    var backfill = Cloud.buildSummaryPayload(rec);
    for (var i = 0; i < 2; i++) {
        var payload = (i == 0) ? live : backfill;
        var summary = payload["summary"] as Dictionary;
        Test.assertMessage(payload["protocol"] == 1
            && summary["stand_rmssd"] == 25 && summary["stand_hr"] == 80
            && summary["peak_hr"] == 100 && summary["delta_hr"] == 20,
            "orthostatic live and backfill payloads");
    }
    var days = new CloudRestore(null, false).parseDays([
        { "src" => "WATCH", "date" => rec.date, "ts" => rec.ts, "rmssd" => rec.rmssd }
    ]);
    return (live["config"] as Dictionary)["sensor"].equals("WATCH")
        && (backfill["config"] as Dictionary)["sensor"].equals("WATCH")
        && !live.hasKey("optical") && days.size() == 1
        && days[0].restored && days[0].synced && days[0].src.equals("WATCH");
}
