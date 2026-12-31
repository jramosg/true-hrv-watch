import Toybox.Application.Storage;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.Timer;
import Toybox.WatchUi;
import Toybox.Time.Gregorian;

module HistoryStore {
    const STORAGE_KEY = "hrv_history_v1";
    const GLANCE_KEY = "hrv_glance_v1";
    // The four lowmem builds exclude the glance view in monkey.jungle.
    (:lowmem)
    const HAS_GLANCE = false;
    (:regular)
    const HAS_GLANCE = true;
    // Records kept on devices with enough memory; behaviour unchanged.
    const MAX_RECORDS = 75;
    // The 128 KB-class watches (fr245, fenix6, fenix6s, enduro: totalMemory
    // 126,784 B) cannot hold a full history as objects next to the UI, so
    // they keep only the most recent LOW_MEMORY_MAX_RECORDS days.
    const LOW_MEMORY_BYTES = 262144;
    const LOW_MEMORY_MAX_RECORDS = 7;

    var _version as Number = 0;

    function version() as Number {
        return _version;
    }

    // Maximum number of daily records this device keeps in Storage.
    function maxRecords() as Number {
        if (System.getSystemStats().totalMemory >= LOW_MEMORY_BYTES) {
            return MAX_RECORDS;
        }
        return LOW_MEMORY_MAX_RECORDS;
    }

    // Start-up housekeeping, called once from TrueHrvApp.getInitialView before
    // any view reads the history. It is not in onStart() because onStart() also
    // runs in the glance process, where HistoryStore does not exist.
    function prepareAtStart() as Void {
        trimStoredToCap();
        if (HAS_GLANCE) {
            ensureGlanceSeeded();
        }
    }

    // One-time trim of data stored by older versions: on low-memory devices
    // cut the raw Storage array to the last maxRecords() entries without ever
    // building DailyRecord objects. Same key and format; never throws.
    function trimStoredToCap() as Void {
        try {
            var cap = maxRecords();
            if (cap >= MAX_RECORDS) {
                return;
            }
            var raw = Storage.getValue(STORAGE_KEY);
            var n = (raw instanceof Array) ? (raw as Array).size() : 0;
            if (n > cap) {
                var kept = (raw as Array<Storage.ValueType>).slice(n - cap, n);
                raw = null; // free the dropped entries before writing back
                Storage.setValue(STORAGE_KEY, kept);
                _version += 1;
            }
        } catch (ex) {
        }
    }

    function formatDateKey(moment as Time.Moment) as String {
        var info = Gregorian.info(moment, Time.FORMAT_SHORT);
        return (info.year as Number).format("%04d") + "-" + (info.month as Number).format("%02d") + "-" + (info.day as Number).format("%02d");
    }

    function formatShortDate(dateStr as String) as String {
        if (dateStr.length() >= 10) {
            var sub = dateStr.substring(5, 10);
            if (sub != null) {
                return sub;
            }
        }
        return dateStr;
    }

    function dateKeyToTimestamp(dateStr as String) as Number {
        if (dateStr.length() < 10) {
            return 0;
        }
        var dash1 = dateStr.substring(4, 5);
        var dash2 = dateStr.substring(7, 8);
        if (dash1 == null || dash2 == null || !dash1.equals("-") || !dash2.equals("-")) {
            return 0;
        }
        var ySub = dateStr.substring(0, 4);
        var mSub = dateStr.substring(5, 7);
        var dSub = dateStr.substring(8, 10);
        if (ySub == null || mSub == null || dSub == null) {
            return 0;
        }
        var y = ySub.toNumber();
        var m = mSub.toNumber();
        var d = dSub.toNumber();
        if (y == null || m == null || d == null || y < 1970 || m < 1 || m > 12 || d < 1 || d > 31) {
            return 0;
        }
        try {
            var utc7 = Gregorian.moment({
                :year => y,
                :month => m,
                :day => d,
                :hour => 7,
                :minute => 0,
                :second => 0
            });
            var tzOffset = System.getClockTime().timeZoneOffset;
            return utc7.value() - tzOffset;
        } catch (ex) {
            return 0;
        }
    }

    function hasDate(records as Array<HrvModels.DailyRecord>, dateStr as String) as Boolean {
        for (var i = 0; i < records.size(); i++) {
            if (records[i].date.equals(dateStr)) {
                return true;
            }
        }
        return false;
    }

    function hasDateKey(dates as Array<String>, dateStr as String) as Boolean {
        for (var i = 0; i < dates.size(); i++) {
            if (dates[i].equals(dateStr)) {
                return true;
            }
        }
        return false;
    }

    function mergeImportedRecords(imported as Array<HrvModels.DailyRecord>) as Number {
        if (imported.size() == 0) {
            return 0;
        }
        var existing = loadAll();
        var merged = [] as Array<HrvModels.DailyRecord>;
        for (var i = 0; i < existing.size(); i++) {
            merged.add(existing[i]);
        }
        var addedDates = [] as Array<String>;
        for (var i = 0; i < imported.size(); i++) {
            var rec = imported[i];
            if (rec.date.length() >= 10 && rec.rmssd > 0.0f && !hasDate(merged, rec.date)) {
                merged.add(rec);
                addedDates.add(rec.date);
            }
        }
        var added = addedDates.size();
        if (added == 0) {
            return 0;
        }
        sortByTimestamp(merged);
        var cap = maxRecords();
        if (merged.size() > cap) {
            var trimmed = [] as Array<HrvModels.DailyRecord>;
            var startIdx = merged.size() - cap;
            for (var i = startIdx; i < merged.size(); i++) {
                trimmed.add(merged[i]);
            }
            merged = trimmed;
        }
        var prefix = [] as Array<HrvModels.DailyRecord>;
        for (var i = 0; i < merged.size(); i++) {
            var cur = merged[i];
            if ((cur.restored || cur.src.equals(HrvModels.SRC_RESTORED)) && hasDateKey(addedDates, cur.date)) {
                var status = BaselineEngine.evaluate(cur, prefix);
                cur.advice = status.adviceCode;
            }
            prefix.add(cur);
        }
        if (!saveAll(merged)) {
            return -1;
        }
        return added;
    }

    function loadAll() as Array<HrvModels.DailyRecord> {
        var result = [] as Array<HrvModels.DailyRecord>;
        try {
            var raw = Storage.getValue(STORAGE_KEY);
            if (raw instanceof Array) {
                var arr = raw as Array;
                for (var i = 0; i < arr.size(); i++) {
                    var item = arr[i];
                    // Release each stored row as its DailyRecord takes its place.
                    arr[i] = null;
                    if (item instanceof Array) {
                        result.add(HrvModels.DailyRecord.fromCompact(item as Array<Object?>));
                    } else if (item instanceof Dictionary) {
                        result.add(HrvModels.DailyRecord.fromDict(item as Dictionary<Object, Object?>));
                    }
                }
            }
        } catch (ex) {
        }
        return result;
    }

    function writeGlanceSummary(rec as HrvModels.DailyRecord) as Void {
        try {
            var glance = {
                "rmssd" => rec.rmssd,
                "score" => rec.score,
                "advice" => rec.advice
            } as Dictionary<String, Storage.ValueType>;
            Storage.setValue(GLANCE_KEY, glance);
        } catch (ex) {
        }
    }

    function ensureGlanceSeeded() as Void {
        if (Storage.getValue(GLANCE_KEY) != null) {
            return;
        }
        var latest = getLatest();
        if (latest != null) {
            writeGlanceSummary(latest);
        }
    }

    (:lowmem)
    const RELEASE_PACKED_ROWS = true;
    (:regular)
    const RELEASE_PACKED_ROWS = false;

    // On small watches this consumes the input while packing it. Callers
    // must release the history after saving and reload it for another use.
    function saveHistoryOnly(records as Array<HrvModels.DailyRecord>) as Boolean {
        var raw = [] as Array<Storage.ValueType>;
        var startIdx = 0;
        var cap = maxRecords();
        if (records.size() > cap) {
            startIdx = records.size() - cap;
        }
        for (var i = 0; i < records.size(); i++) {
            if (i >= startIdx) {
                raw.add(records[i].toCompact() as Storage.ValueType);
            }
            if (RELEASE_PACKED_ROWS) {
                // Release packed rows without allocating a placeholder.
                records[i] = records[records.size() - 1];
            }
        }
        try {
            Storage.setValue(STORAGE_KEY, raw);
            _version += 1;
            return true;
        } catch (ex) {
            return false;
        }
    }

    // Saves the history (trimmed to the cap) and the glance summary.
    function saveAll(records as Array<HrvModels.DailyRecord>) as Boolean {
        if (!saveHistoryOnly(records)) {
            return false;
        }
        if (HAS_GLANCE && records.size() > 0) {
            writeGlanceSummary(records[records.size() - 1]);
        }
        return true;
    }

    // Adds or replaces (same date) `rec` in `all`, the history the caller
    // already loaded, and saves it. Reusing it avoids a second full loadAll()
    // while the first copy is still alive.
    function saveRecordInto(
        all as Array<HrvModels.DailyRecord>,
        rec as HrvModels.DailyRecord
    ) as Boolean {
        var replaced = false;
        for (var i = 0; i < all.size(); i++) {
            if (all[i].date.equals(rec.date)) {
                all[i] = rec;
                replaced = true;
                break;
            }
        }
        if (!replaced) {
            all.add(rec);
        }
        sortByTimestamp(all);
        return saveAll(all);
    }

    // Removes the day `dateStr` from `all`, the history the caller already
    // loaded (it never calls loadAll(), so no second copy is built), then
    // saves it. The newest remaining record gets its advice and score
    // recomputed so HomeView and GlanceView agree; older records keep what
    // was recorded on their day. An empty result clears the stored keys.
    (:regular)
    function deleteRecordFrom(
        all as Array<HrvModels.DailyRecord>,
        dateStr as String
    ) as Boolean {
        var removed = false;
        for (var i = all.size() - 1; i >= 0; i--) {
            if (all[i].date.equals(dateStr)) {
                all.remove(all[i]);
                removed = true;
            }
        }
        if (!removed) {
            return false;
        }
        if (all.size() == 0) {
            clearAll();
            return true;
        }
        var st = BaselineEngine.computeLatestStatus(all);
        if (st != null) {
            var latest = all[all.size() - 1];
            latest.advice = st.adviceCode;
            latest.score = st.score;
        }
        return saveAll(all);
    }

    // Days re-scored per timer tick. One evaluateWith() walks the whole prior
    // history, so scoring all 75 days in one go is quadratic work in a single
    // call; on a real watch that can trip the watchdog (the simulator does not
    // enforce it) and the app dies on start-up or when the metric is switched.
    const RESCORE_CHUNK = 5;
    const RESCORE_TICK_MS = 60;
    (:regular)
    var _rescorer as MetricRescorer? = null;

    // Re-scores every stored day when the readiness metric changed since the
    // stored advice was computed, so History, Home and the glance agree with
    // the new setting. Cheap when nothing changed: one Storage read. The work
    // runs in small timer steps; until it ends the old advice stays shown.
    (:regular)
    function refreshForMetric() as Void {
        var metric = AppConfig.getReadinessMetric();
        var last = Storage.getValue(AppConfig.SCORED_METRIC_STORE);
        var prev = (last instanceof Number) ? (last as Number) : HrvModels.METRIC_LN_RMSSD;
        var interrupted = _rescorer != null; // our own run, replaced by this call
        if (_rescorer != null) {
            _rescorer.cancel();
            _rescorer = null;
        }
        if (prev == metric) {
            Storage.deleteValue(AppConfig.RESCORE_RUNNING_STORE);
            return;
        }
        if (!interrupted && Storage.getValue(AppConfig.RESCORE_RUNNING_STORE) != null) {
            // The last re-score never finished: the app died in it. Do not
            // retry on every launch (that locks the user out); accept the
            // metric and re-score only the latest day, which Home, the glance
            // and the score ring show. Older History dots keep their advice.
            Storage.deleteValue(AppConfig.RESCORE_RUNNING_STORE);
            Storage.setValue(AppConfig.SCORED_METRIC_STORE, metric);
            rescoreLatest(metric);
            return;
        }
        Storage.setValue(AppConfig.RESCORE_RUNNING_STORE, 1);
        _rescorer = new MetricRescorer(loadAll(), metric);
        _rescorer.start();
    }

    // A seven-day history is bounded to 28 record visits. Avoid the
    // long-history timer, cancellation and merge path on legacy watches.
    (:lowmem)
    function refreshForMetric() as Void {
        var metric = AppConfig.getReadinessMetric();
        var last = Storage.getValue(AppConfig.SCORED_METRIC_STORE);
        if (last == metric || (last == null && metric == HrvModels.METRIC_LN_RMSSD)) {
            return;
        }
        var all = loadAll();
        var prefix = [] as Array<HrvModels.DailyRecord>;
        for (var i = 0; i < all.size(); i++) {
            var cur = all[i];
            var st = BaselineEngine.evaluateWith(cur, prefix, metric);
            cur.advice = st.adviceCode;
            cur.score = st.score;
            prefix.add(cur);
        }
        if (all.size() == 0 || saveAll(all)) {
            Storage.setValue(AppConfig.SCORED_METRIC_STORE, metric);
        }
        Storage.deleteValue(AppConfig.RESCORE_RUNNING_STORE);
    }

    (:regular)
    function rescoreLatest(metric as Number) as Void {
        var all = loadAll();
        if (all.size() == 0) {
            return;
        }
        var cur = all[all.size() - 1];
        var st = BaselineEngine.evaluateWith(cur, all.slice(0, all.size() - 1), metric);
        cur.advice = st.adviceCode;
        cur.score = st.score;
        saveAll(all);
    }

    (:regular)
    class MetricRescorer {
        private var _all as Array<HrvModels.DailyRecord>;
        private var _metric as Number;
        private var _next as Number = 0;
        private var _prefix as Array<HrvModels.DailyRecord> = [] as Array<HrvModels.DailyRecord>;
        private var _timer as Timer.Timer? = null;

        function initialize(all as Array<HrvModels.DailyRecord>, metric as Number) {
            _all = all;
            _metric = metric;
        }

        function start() as Void {
            _timer = new Timer.Timer();
            (_timer as Timer.Timer).start(method(:step), RESCORE_TICK_MS, true);
        }

        function cancel() as Void {
            if (_timer != null) {
                (_timer as Timer.Timer).stop();
                _timer = null;
            }
        }

        function step() as Void {
            var end = _next + RESCORE_CHUNK;
            if (end > _all.size()) {
                end = _all.size();
            }
            while (_next < end) {
                var cur = _all[_next];
                var st = BaselineEngine.evaluateWith(cur, _prefix, _metric);
                cur.advice = st.adviceCode;
                cur.score = st.score;
                _prefix.add(cur);
                _next += 1;
            }
            if (_next >= _all.size()) {
                cancel();
                finish();
            }
        }

        // A same-day retake can replace a reading between timer ticks.
        private function finish() as Void {
            if (_rescorer != self) {
                return;
            }
            _rescorer = null; // Release the snapshot when this callback returns.
            var fresh = loadAll();
            for (var i = 0; i < fresh.size() && i < _all.size(); i++) {
                if (fresh[i].ts == _all[i].ts && fresh[i].date.equals(_all[i].date)) {
                    fresh[i].advice = _all[i].advice;
                    fresh[i].score = _all[i].score;
                }
            }
            if (fresh.size() == 0 || saveAll(fresh)) {
                try {
                    Storage.setValue(AppConfig.SCORED_METRIC_STORE, _metric);
                } catch (ex) {
                }
            }
            Storage.deleteValue(AppConfig.RESCORE_RUNNING_STORE);
            WatchUi.requestUpdate();
        }
    }

    (:regular)
    function clearAll() as Void {
        try {
            Storage.deleteValue(STORAGE_KEY);
            _version += 1;
        } catch (ex) {
        }
        try {
            Storage.deleteValue(GLANCE_KEY);
        } catch (ex) {
        }
    }

    function getLatest() as HrvModels.DailyRecord? {
        var all = loadAll();
        if (all.size() == 0) {
            return null;
        }
        return all[all.size() - 1];
    }

    // Last `days` readings comparable to the latest, for the trend chart.
    function recentOf(
        all as Array<HrvModels.DailyRecord>,
        days as Number
    ) as Array<HrvModels.DailyRecord> {
        var count = all.size();
        if (count == 0) { return all; }
        var family = HrvModels.sensorFamily(all[count - 1].src);
        var slice = [] as Array<HrvModels.DailyRecord>;
        for (var i = 0; i < count; i++) {
            if (HrvModels.sensorFamily(all[i].src) == family) {
                slice.add(all[i]);
            }
        }
        if (slice.size() > days) {
            return slice.slice(slice.size() - days, slice.size());
        }
        return slice;
    }

    function markSynced(dateStr as String, ts as Number) as Boolean {
        var all = loadAll();
        var changed = false;
        for (var i = 0; i < all.size(); i++) {
            if (all[i].date.equals(dateStr) && (ts <= 0 || all[i].ts == ts)) {
                if (!all[i].synced) {
                    all[i].synced = true;
                    changed = true;
                }
            }
        }
        if (changed) {
            return saveHistoryOnly(all);
        }
        return true;
    }

    function markSyncedBatch(entries as Array<Array<Object> >) as Boolean {
        if (entries.size() == 0) {
            return true;
        }
        var all = loadAll();
        var changed = false;
        for (var j = 0; j < entries.size(); j++) {
            var entry = entries[j];
            if (entry.size() < 2 || !(entry[0] instanceof String) || !(entry[1] instanceof Number)) {
                continue;
            }
            var dateStr = entry[0] as String;
            var ts = entry[1] as Number;
            for (var i = 0; i < all.size(); i++) {
                if (all[i].date.equals(dateStr) && (ts <= 0 || all[i].ts == ts)) {
                    if (!all[i].synced) {
                        all[i].synced = true;
                        changed = true;
                    }
                }
            }
        }
        if (changed) {
            return saveHistoryOnly(all);
        }
        return true;
    }

    function getUnsynced() as Array<HrvModels.DailyRecord> {
        var all = loadAll();
        var pending = [] as Array<HrvModels.DailyRecord>;
        for (var i = 0; i < all.size(); i++) {
            if (!all[i].synced) {
                pending.add(all[i]);
            }
        }
        return pending;
    }

    function sortByTimestamp(records as Array<HrvModels.DailyRecord>) as Void {
        var n = records.size();
        for (var i = 0; i < n - 1; i++) {
            var swapped = false;
            for (var j = 0; j < n - i - 1; j++) {
                if (records[j].ts > records[j + 1].ts) {
                    var tmp = records[j];
                    records[j] = records[j + 1];
                    records[j + 1] = tmp;
                    swapped = true;
                }
            }
            if (!swapped) {
                break;
            }
        }
    }
}
