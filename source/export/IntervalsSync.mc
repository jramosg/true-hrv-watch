import Toybox.Application;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.Math;
import Toybox.StringUtil;
import Toybox.System;
import Toybox.Time;

// The Intervals.icu wellness notes (`comments`) are shared: TrueHRV writes
// one line there and the user writes the rest in Intervals.icu.
module IntervalsNotes {
    const COMMENT_MARKER = "TrueHRV";

    function sensorNote(src as String, model as Number) as String {
        if (HrvModels.fitSensorSourceCode(src) == 0) { return ""; }
        var note = " | Sensor: " + src;
        var code = HrvModels.sensorModelCode(src, model);
        return code == null ? note : note + " | Model: " + code;
    }

    function restoreSensor(own as String, rec as HrvModels.DailyRecord) as Void {
        // A later free-text note may itself contain a sensor label.
        rec.src = HrvModels.SRC_RESTORED;
        rec.sensorModel = HrvModels.MODEL_UNKNOWN;
        var rest = own;
        var sep = rest.find(" | ");
        while (sep != null && sep + 3 < rest.length()) {
            rest = rest.substring(sep + 3, rest.length()) as String;
            sep = rest.find(" | ");
            var part = lineOf(rest, sep);
            if (part.length() > 8 && part.find("Sensor: ") == 0) {
                var code = part.substring(8, part.length()) as String;
                if (HrvModels.fitSensorSourceCode(code) != 0) {
                    rec.src = code;
                    if (sep != null && sep + 3 < rest.length()) {
                        var next = rest.substring(sep + 3, rest.length()) as String;
                        if (next.find("Model:") == 0) {
                            var end = next.find(" | ");
                            var model = lineOf(next, end);
                            if (model.length() > 7 && model.find("Model: ") == 0) {
                                rec.sensorModel = HrvModels.sensorModelFromCode(code,
                                    model.substring(7, model.length()));
                            }
                            next = end == null || end + 3 >= next.length()
                                ? "" : next.substring(end + 3, next.length()) as String;
                        }
                        if (next.find("Sensor:") == 0) {
                            rec.src = HrvModels.SRC_RESTORED;
                            rec.sensorModel = HrvModels.MODEL_UNKNOWN;
                        } else if (next.find("Model:") == 0) {
                            rec.sensorModel = HrvModels.MODEL_UNKNOWN;
                        }
                    }
                }
                break;
            }
            if (!part.equals("Custom HRV") && part.find("Stand ") != 0
                    && part.find("Peak ") != 0 && part.find("dHR ") != 0) {
                break;
            }
        }
    }

    // TrueHRV's own line in the wellness notes: the marker alone, or the
    // marker followed by " |" or " Ortho:". The cloud matches the same lines
    // (_is_truehrv_comment_line in true-hrv-cloud intervals_sync.py), so a
    // note that only mentions TrueHRV is the user's. Returns the last such
    // line, trimmed, or null.
    function ownLine(comments as String) as String? {
        var found = null as String?;
        var rest = comments;
        while (rest.length() > 0) {
            var nl = rest.find("\n");
            var line = trimText(lineOf(rest, nl));
            rest = restOf(rest, nl);
            if (isOwnLine(line)) {
                found = line;
            }
        }
        return found;
    }

    // The notes to write: the user's lines in order, without trailing
    // blanks, then TrueHRV's line in place of any earlier one. Blank lines
    // go, as in the cloud's merge, so both writers produce the same text and
    // writing the same segment again changes nothing.
    function merge(existing as String?, segment as String) as String {
        var out = "";
        var rest = (existing == null) ? "" : existing;
        while (rest.length() > 0) {
            var nl = rest.find("\n");
            var line = lineOf(rest, nl);
            rest = restOf(rest, nl);
            var trimmed = trimText(line);
            if (trimmed.length() > 0 && !isOwnLine(trimmed)) {
                // Leading blanks are the user's indentation: kept.
                var lead = line.find(trimmed);
                out += ((lead == null || lead == 0) ? trimmed : line.substring(0, lead) + trimmed) + "\n";
            }
        }
        return out + segment;
    }

    function isOwnLine(trimmed as String) as Boolean {
        return trimmed.equals(COMMENT_MARKER) || trimmed.find(COMMENT_MARKER + " |") == 0
            || trimmed.find(COMMENT_MARKER + " Ortho:") == 0;
    }

    // The text before the first "\n" (at `nl`), or all of it.
    function lineOf(s as String, nl as Number?) as String {
        if (nl == null) {
            return s;
        }
        return (nl == 0) ? "" : s.substring(0, nl) as String;
    }

    function restOf(s as String, nl as Number?) as String {
        if (nl == null || nl + 1 >= s.length()) {
            return "";
        }
        return s.substring(nl + 1, s.length()) as String;
    }

    // Without leading and trailing spaces, tabs and carriage returns.
    function trimText(s as String) as String {
        var chars = s.toCharArray();
        var end = chars.size();
        while (end > 0 && isBlank(chars[end - 1])) {
            end--;
        }
        var start = 0;
        while (start < end && isBlank(chars[start])) {
            start++;
        }
        if (start == end) {
            return "";
        }
        return (start == 0 && end == chars.size()) ? s : s.substring(start, end) as String;
    }

    function isBlank(c as Char) as Boolean {
        return c == ' ' || c == '\t' || c == '\r' || c == '\n';
    }
}

class IntervalsSync {
    const COMMENT_MARKER = IntervalsNotes.COMMENT_MARKER;
    const RESTORE_DAYS = 75;
    const RESTORE_CHUNK_DAYS = 15;
    const RESTORE_CHUNKS = 5;

    const ERR_NONE = 0;
    const ERR_DISABLED = 1;
    const ERR_NO_KEY = 2;
    const ERR_OFFLINE = 3;
    const ERR_AUTH = 4;
    const ERR_RATE_LIMIT = 5;
    const ERR_NETWORK = 6;

    public var lastError as Number = ERR_NONE;

    private const MAX_BATCH = 15;
    private const WELLNESS_FIELDS = "id,TrueHrvRmssd,TrueHrvSdnn,TrueHrvRhr,hrv,hrvSDNN,restingHR,readiness,sleepQuality,fatigue,soreness,stress,comments";

    private var _pendingDate as String = "";
    private var _pendingTs as Number = 0;
    private var _callback as Method? = null;
    private var _batchMode as Boolean = false;
    private var _batchCount as Number = 0;
    private var _inFlight as Boolean = false;
    private var _sinceTs as Number = 0;
    private var _pendingRec as HrvModels.DailyRecord? = null;
    private var _dayCheck as Boolean = false;
    private var _retryRec as HrvModels.DailyRecord? = null;
    private var _retryExisting as String? = null;
    private var _batchQueue as Array<HrvModels.DailyRecord?> = [] as Array<HrvModels.DailyRecord?>;
    private var _batchIdx as Number = 0;
    private var _batchSynced as Array<Array<Object> > = [] as Array<Array<Object> >;
    // This instance's onStop hook, kept so that only it is removed again.
    private var _stopCb as Method? = null;

    private var _restoreCallback as Method? = null;
    private var _restoreChunkIdx as Number = 0;
    private var _restoredTotal as Number = 0;
    // Days of the last restore that carry the TrueHRV line or that the watch
    // already held (the per-day mode does not read those). 0 with nothing
    // restored: Intervals.icu has no TrueHRV day for the watch to take.
    public var restoreSeen as Number = 0;
    private var _restoreBaseTs as Number = 0;
    private var _restorePerDayMode as Boolean = false;
    private var _restoreDayIdx as Number = 0;
    private var _restoreChunkRecords as Array<HrvModels.DailyRecord> = [] as Array<HrvModels.DailyRecord>;
    private var _restoreExisting as Array<HrvModels.DailyRecord> = [] as Array<HrvModels.DailyRecord>;

    public function initialize() {
    }

    public static function errorLabel(err as Number) as String {
        if (err == ERR_DISABLED) { return Application.loadResource(Rez.Strings.SyncErrDisabled) as String; }
        if (err == ERR_NO_KEY) { return Application.loadResource(Rez.Strings.SyncErrNoKey) as String; }
        if (err == ERR_OFFLINE) { return Application.loadResource(Rez.Strings.SyncErrOffline) as String; }
        if (err == ERR_AUTH) { return Application.loadResource(Rez.Strings.SyncErrAuth) as String; }
        if (err == ERR_RATE_LIMIT) { return Application.loadResource(Rez.Strings.SyncErrRateLimit) as String; }
        if (err == ERR_NETWORK) { return Application.loadResource(Rez.Strings.SyncErrNetwork) as String; }
        return Application.loadResource(Rez.Strings.MenuSyncFail) as String;
    }

    public function syncRecord(rec as HrvModels.DailyRecord, callback as Method?) as Boolean {
        if (_inFlight) {
            return false;
        }
        lastError = ERR_NONE;
        _batchCount = 0;
        return startUpload(rec, callback, false);
    }

    // Sends the unsynced readings newest first, those taken at or after
    // `sinceTs` (0: all). Each day is read first (see startUpload): one that
    // already holds the reading, written by the cloud or an earlier try, is
    // only marked synced. Unsynced records are loaded once into a bounded
    // in-memory queue and synced flags are flushed once when the batch ends
    // (or the app stops). If the app dies without onStop, the flags of that
    // batch are lost: the next sync reads those days, finds the reading and
    // only marks it. A record deleted mid-batch is still sent.
    public function syncNextUnsynced(callback as Method?, sinceTs as Number) as Number {
        if (_inFlight) {
            return 1;
        }
        lastError = ERR_NONE;
        _sinceTs = sinceTs;
        var cap = batchCap();
        var pending = HistoryStore.getUnsynced();
        var queue = [] as Array<HrvModels.DailyRecord?>;
        for (var i = pending.size() - 1; i >= 0 && queue.size() < cap; i--) {
            var rec = pending[i];
            if (rec.ts >= _sinceTs) {
                queue.add(rec);
            }
        }
        pending = null;
        if (queue.size() == 0) {
            clearBatchState();
            return 0;
        }
        _batchQueue = queue;
        _batchIdx = 0;
        _batchCount = 0;
        _batchSynced = [] as Array<Array<Object> >;
        var target = dequeueNext();
        if (target == null) {
            clearBatchState();
            return 0;
        }
        setStopFlush(true);
        if (startUpload(target, callback, true)) {
            return 1;
        }
        clearBatchState();
        return -1;
    }

    private function batchCap() as Number {
        var storeCap = HistoryStore.maxRecords();
        return (storeCap < MAX_BATCH) ? storeCap : MAX_BATCH;
    }

    private function dequeueNext() as HrvModels.DailyRecord? {
        if (_batchIdx >= _batchQueue.size()) {
            return null;
        }
        var rec = _batchQueue[_batchIdx];
        _batchQueue[_batchIdx] = null;
        _batchIdx += 1;
        return rec;
    }

    public function flushBatch() as Boolean {
        if (_batchSynced.size() == 0) {
            return true;
        }
        var toFlush = _batchSynced;
        _batchSynced = [] as Array<Array<Object> >;
        return HistoryStore.markSyncedBatch(toFlush);
    }

    private function clearBatchState() as Void {
        _batchQueue = [] as Array<HrvModels.DailyRecord?>;
        _batchIdx = 0;
        _batchSynced = [] as Array<Array<Object> >;
        setStopFlush(false);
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
            _stopCb = method(:flushBatch);
            trueApp.addStopFlush(_stopCb as Method);
        }
    }

    public function restoreHistory(callback as Method?) as Boolean {
        if (_inFlight) {
            return false;
        }
        lastError = ERR_NONE;
        if (!checkPreconditions()) {
            return false;
        }
        _restoreCallback = callback;
        _restoreChunkIdx = 0;
        _restoredTotal = 0;
        restoreSeen = 0;
        _restoreBaseTs = Time.now().value();
        _restorePerDayMode = false;
        _restoreDayIdx = 0;
        _restoreChunkRecords = [] as Array<HrvModels.DailyRecord>;
        _restoreExisting = [] as Array<HrvModels.DailyRecord>;
        return fetchNextRestoreChunk();
    }

    private function checkPreconditions() as Boolean {
        if (!AppConfig.isIntervalsEnabled()) {
            lastError = ERR_DISABLED;
            return false;
        }
        var apiKey = AppConfig.getIntervalsApiKey();
        if (apiKey.length() == 0) {
            lastError = ERR_NO_KEY;
            return false;
        }
        var devSettings = System.getDeviceSettings();
        if (!devSettings.phoneConnected) {
            lastError = ERR_OFFLINE;
            return false;
        }
        lastError = ERR_NONE;
        return true;
    }

    private function classifyHttpError(responseCode as Number) as Number {
        if (responseCode == 401 || responseCode == 403) {
            return ERR_AUTH;
        }
        if (responseCode == 429) {
            return ERR_RATE_LIMIT;
        }
        return ERR_NETWORK;
    }

    private function buildBasicAuth(apiKey as String) as String {
        var rawCreds = "API_KEY:" + apiKey;
        return StringUtil.convertEncodedString(rawCreds, {
            :fromRepresentation => StringUtil.REPRESENTATION_STRING_PLAIN_TEXT,
            :toRepresentation => StringUtil.REPRESENTATION_STRING_BASE64
        }) as String;
    }

    private function sanitizeAthleteId(rawId as String) as String {
        var chars = rawId.toCharArray();
        var clean = "";
        for (var i = 0; i < chars.size(); i++) {
            var code = chars[i].toNumber();
            var ok = (code >= 48 && code <= 57) || (code >= 65 && code <= 90) || (code >= 97 && code <= 122);
            if (ok) {
                clean += chars[i].toString();
            }
        }
        return (clean.length() > 0) ? clean : "0";
    }

    private function wellnessUrl(date as String) as String {
        return "https://intervals.icu/api/v1/athlete/" +
            sanitizeAthleteId(AppConfig.getIntervalsAthleteId()) + "/wellness/" + date;
    }

    private function startUpload(rec as HrvModels.DailyRecord, callback as Method?, batchMode as Boolean) as Boolean {
        if (!checkPreconditions()) {
            return false;
        }
        _pendingDate = rec.date;
        _pendingTs = rec.ts;
        _callback = callback;
        _batchMode = batchMode;
        // Every upload reads the day first: the PUT must carry the user's
        // notes back. The list form takes `fields`, so the reply is a few
        // dozen bytes rather than the whole day.
        _pendingRec = rec;
        _dayCheck = false;
        clearCustomRetry();
        return readDay("https://intervals.icu/api/v1/athlete/" +
            sanitizeAthleteId(AppConfig.getIntervalsAthleteId()) +
            "/wellness?oldest=" + rec.date + "&newest=" + rec.date + "&fields=TrueHrvRmssd,comments")
            || abortUpload();
    }

    private function readDay(url as String) as Boolean {
        var options = {
            :method => Communications.HTTP_REQUEST_METHOD_GET,
            :headers => {
                "Authorization" => "Basic " + buildBasicAuth(AppConfig.getIntervalsApiKey())
            },
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        };
        _inFlight = true;
        try {
            Communications.makeWebRequest(url, null, options, method(:onCheckResponse));
            return true;
        } catch (ex) {
            _inFlight = false;
            lastError = ERR_NETWORK;
            return false;
        }
    }

    public function onCheckResponse(responseCode as Number, data as Dictionary or String or Null) as Void {
        _inFlight = false;
        var rec = _pendingRec;
        _pendingRec = null;
        if (rec == null) {
            return;
        }
        var obj = data as Object?;
        data = null;
        var days = null as Array?;
        if (responseCode == 200 && obj instanceof Array) {
            days = obj as Array;
        } else if (_dayCheck && responseCode == 200 && obj instanceof Dictionary) {
            days = [obj] as Array;
        } else if (_dayCheck && responseCode == 404) {
            days = [] as Array;
        }
        obj = null;
        if (days == null) {
            // Some watches cannot read a JSON list (-400, or a 200 that is
            // not one), as restore found: ask for the day itself, an object.
            if (!_dayCheck && (responseCode == -400 || responseCode == 200)) {
                _dayCheck = true;
                _pendingRec = rec;
                if (readDay(wellnessUrl(rec.date))) {
                    return;
                }
                _pendingRec = null;
            }
            // No write over a day that could not be read: its notes would be
            // lost. The reading stays unsynced and the next try picks it up.
            // Never the read's own code if 2xx: a 200 that is not a list is no
            // proof the day holds the reading.
            var failCode = (responseCode == 200 || responseCode == 201 || responseCode == 204) ? -1 : responseCode;
            onWebResponse(failCode, null);
            return;
        }
        var existing = null as String?;
        if (days.size() > 0 && days[0] instanceof Dictionary) {
            var c = (days[0] as Dictionary<Object, Object?>).get("comments");
            if (c instanceof String) {
                existing = c as String;
            }
        }
        // Only a retry can find its reading there already (written by the
        // cloud or an earlier try). A new measurement is always written: a
        // second one the same day may round to the same rMSSD.
        var held = _batchMode && holdsReading(days, rec);
        days = null;
        if (held) {
            onWebResponse(200, null);
            return;
        }
        var cb = _callback;
        if (!sendPut(rec, existing, true)) {
            _callback = cb;
            onWebResponse(-1, null);
        }
    }

    private function holdsReading(days as Array, rec as HrvModels.DailyRecord) as Boolean {
        if (days.size() == 0 || !(days[0] instanceof Dictionary)) {
            return false;
        }
        var d = days[0] as Dictionary<Object, Object?>;
        var comments = d.get("comments");
        return comments instanceof String && IntervalsNotes.ownLine(comments as String) != null
            && toIntVal(d.get("TrueHrvRmssd"), -1) == Math.round(rec.rmssd).toNumber();
    }

    private function clearCustomRetry() as Void {
        _retryRec = null;
        _retryExisting = null;
    }

    private function abortUpload() as Boolean {
        if (_batchMode || _batchSynced.size() > 0) {
            flushBatch();
            clearBatchState();
        }
        _inFlight = false;
        _batchMode = false;
        _pendingDate = "";
        _pendingTs = 0;
        _pendingRec = null;
        clearCustomRetry();
        _callback = null;
        return false;
    }

    private function sendPut(rec as HrvModels.DailyRecord, existing as String?, withCustom as Boolean) as Boolean {
        var b64 = buildBasicAuth(AppConfig.getIntervalsApiKey());

        var readiness = Math.round(rec.score * 10.0f).toNumber();
        if (readiness < 10) {
            readiness = 10;
        } else if (readiness > 100) {
            readiness = 100;
        }

        var payload = {
            "TrueHrvRmssd" => Math.round(rec.rmssd).toNumber(),
            "TrueHrvSdnn" => Math.round(rec.sdnn).toNumber(),
            "TrueHrvRhr" => Math.round(rec.rhr).toNumber(),
            "readiness" => readiness
        } as Dictionary<Object, Object>;

        if (rec.sleep > 0) {
            payload.put("sleepQuality", mapInverseTo4(rec.sleep));
        }
        if (rec.fatigue > 0) {
            payload.put("fatigue", mapDirectTo4(rec.fatigue));
        }
        if (rec.soreness > 0) {
            payload.put("soreness", mapDirectTo4(rec.soreness));
        }
        if (rec.stress > 0) {
            payload.put("stress", mapDirectTo4(rec.stress));
        }

        var comments = COMMENT_MARKER;
        if (rec.ortho) {
            comments = COMMENT_MARKER + " Ortho: Sup " + rec.rmssd.format("%.0f") + "ms/" + rec.rhr.format("%.0f") +
                "bpm | Stand " + rec.sRmssd.format("%.0f") + "ms/" + rec.sHr.format("%.0f") +
                "bpm | Peak " + rec.pHr.toString() + "bpm | dHR " + ((rec.dHr >= 0.0f) ? "+" : "") + rec.dHr.format("%.0f");
        }
        comments += " | Custom HRV";
        comments += IntervalsNotes.sensorNote(rec.src, rec.sensorModel);
        var tagsText = HrvModels.formatTagsFull(rec.tags);
        if (tagsText.length() > 0) {
            comments += " | Tags: " + tagsText;
        }
        payload.put("comments", IntervalsNotes.merge(existing, comments));

        _retryRec = null;
        _retryExisting = null;
        if (withCustom && rec.customFields != null) {
            var cf = rec.customFields as Dictionary<String, Object>;
            var keys = cf.keys();
            for (var i = 0; i < keys.size(); i++) {
                var k = keys[i];
                if (AppConfig.isValidCustomCode(k) && !AppConfig.isCustomCodeSkipped(k) && !payload.hasKey(k)) {
                    payload.put(k, cf.get(k) as Object);
                    _retryRec = rec;
                    _retryExisting = existing;
                }
            }
        }

        var options = {
            :method => Communications.HTTP_REQUEST_METHOD_PUT,
            :headers => {
                "Authorization" => "Basic " + b64,
                "Content-Type" => Communications.REQUEST_CONTENT_TYPE_JSON
            },
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        };

        _inFlight = true;
        try {
            Communications.makeWebRequest(wellnessUrl(rec.date), payload, options, method(:onWebResponse));
            return true;
        } catch (ex) {
            return abortUpload();
        }
    }

    public function onWebResponse(responseCode as Number, data as Dictionary or String or Null) as Void {
        var pendingDate = _pendingDate;
        var pendingTs = _pendingTs;
        _pendingDate = "";
        _pendingTs = 0;
        _inFlight = false;

        if ((responseCode == 400 || responseCode == 422) && _retryRec != null) {
            var retryRec = _retryRec as HrvModels.DailyRecord;
            var retryExisting = _retryExisting;
            var cb = _callback;
            _pendingDate = pendingDate;
            _pendingTs = pendingTs;
            if (sendPut(retryRec, retryExisting, false)) {
                return;
            }
            _callback = cb;
            _pendingDate = "";
            _pendingTs = 0;
        }
        clearCustomRetry();

        var ok = (responseCode == 200 || responseCode == 201 || responseCode == 204);
        if (ok) {
            lastError = ERR_NONE;
        } else {
            lastError = classifyHttpError(responseCode);
        }
        var marked = true;
        if (ok && pendingDate.length() > 0) {
            if (_batchMode) {
                _batchSynced.add([pendingDate, pendingTs] as Array<Object>);
            } else {
                marked = HistoryStore.markSynced(pendingDate, pendingTs);
            }
        }

        _batchCount += 1;
        if (ok && marked && _batchMode && _batchCount < MAX_BATCH) {
            var nextRec = dequeueNext();
            var next = _callback;
            if (nextRec != null) {
                if (startUpload(nextRec, next, true)) {
                    return;
                }
                // As before batching: `ok` reports the last upload, the
                // rest stays unsynced for the next try.
                _callback = next;
            }
        }

        if (_batchMode || _batchSynced.size() > 0) {
            if (!flushBatch()) {
                ok = false;
                if (lastError == ERR_NONE) {
                    lastError = ERR_NETWORK;
                }
            }
            clearBatchState();
        }

        _batchMode = false;
        var cb = _callback;
        // The caller (e.g. SummaryView) owns this object, so keeping its
        // method reference would form a cycle that is never freed.
        _callback = null;
        if (cb != null) {
            cb.invoke(ok);
        }
    }

    private function fetchNextRestoreChunk() as Boolean {
        if (!checkPreconditions()) {
            return false;
        }
        if (_restorePerDayMode) {
            _restoreDayIdx = 0;
            _restoreChunkRecords = [] as Array<HrvModels.DailyRecord>;
            _restoreExisting = HistoryStore.loadAll();
            return stepPerDayRestore();
        }

        var newestOffsetDays = (RESTORE_CHUNKS - 1 - _restoreChunkIdx) * RESTORE_CHUNK_DAYS;
        var oldestOffsetDays = newestOffsetDays + RESTORE_CHUNK_DAYS - 1;
        var oldestMoment = new Time.Moment(_restoreBaseTs - (oldestOffsetDays * 86400));
        var newestMoment = new Time.Moment(_restoreBaseTs - (newestOffsetDays * 86400));
        var oldestStr = HistoryStore.formatDateKey(oldestMoment);
        var newestStr = HistoryStore.formatDateKey(newestMoment);

        var athleteId = sanitizeAthleteId(AppConfig.getIntervalsAthleteId());
        var url = "https://intervals.icu/api/v1/athlete/" + athleteId +
            "/wellness?oldest=" + oldestStr + "&newest=" + newestStr +
            "&fields=" + WELLNESS_FIELDS;
        var b64 = buildBasicAuth(AppConfig.getIntervalsApiKey());

        var options = {
            :method => Communications.HTTP_REQUEST_METHOD_GET,
            :headers => {
                "Authorization" => "Basic " + b64
            },
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        };

        _inFlight = true;
        try {
            Communications.makeWebRequest(url, null, options, method(:onRestoreResponse));
            return true;
        } catch (ex) {
            _inFlight = false;
            lastError = ERR_NETWORK;
            return false;
        }
    }

    public function onRestoreResponse(responseCode as Number, data as Dictionary or String or Null) as Void {
        _inFlight = false;

        var rawObj = data as Object?;
        if (responseCode == -400 || (responseCode == 200 && !(rawObj instanceof Array))) {
            _restorePerDayMode = true;
            if (!fetchNextRestoreChunk()) {
                finishRestore(false);
            }
            return;
        }

        var ok = (responseCode == 200);
        if (ok) {
            lastError = ERR_NONE;
            var chunkRecords = parseWellnessChunk(rawObj);
            restoreSeen += chunkRecords.size();
            if (chunkRecords.size() > 0) {
                var added = HistoryStore.mergeImportedRecords(chunkRecords);
                if (added < 0) {
                    ok = false;
                    lastError = ERR_NETWORK;
                } else {
                    _restoredTotal += added;
                }
            }
        } else {
            lastError = classifyHttpError(responseCode);
        }

        if (ok) {
            _restoreChunkIdx += 1;
            if (_restoreChunkIdx < RESTORE_CHUNKS) {
                var cbProg = _restoreCallback;
                if (cbProg != null) {
                    cbProg.invoke(false, true, _restoredTotal, _restoreChunkIdx, RESTORE_CHUNKS);
                }
                if (fetchNextRestoreChunk()) {
                    return;
                }
                ok = false;
            }
        }

        finishRestore(ok);
    }

    private function stepPerDayRestore() as Boolean {
        while (_restoreChunkIdx < RESTORE_CHUNKS) {
            while (_restoreDayIdx < RESTORE_CHUNK_DAYS) {
                var dateStr = getChunkDayDateStr(_restoreChunkIdx, _restoreDayIdx);
                _restoreDayIdx += 1;
                if (dateStr.length() == 0) {
                    continue;
                }
                if (HistoryStore.hasDate(_restoreExisting, dateStr) ||
                    HistoryStore.hasDate(_restoreChunkRecords, dateStr)) {
                    restoreSeen += 1;
                    continue;
                }
                if (fetchRestoreDay(dateStr)) {
                    return true;
                }
                finishRestore(false);
                return false;
            }

            restoreSeen += _restoreChunkRecords.size();
            if (_restoreChunkRecords.size() > 0) {
                var added = HistoryStore.mergeImportedRecords(_restoreChunkRecords);
                _restoreChunkRecords = [] as Array<HrvModels.DailyRecord>;
                if (added < 0) {
                    finishRestore(false);
                    return false;
                }
                _restoredTotal += added;
            }

            _restoreChunkIdx += 1;
            if (_restoreChunkIdx < RESTORE_CHUNKS) {
                var cbProg = _restoreCallback;
                if (cbProg != null) {
                    cbProg.invoke(false, true, _restoredTotal, _restoreChunkIdx, RESTORE_CHUNKS);
                }
                _restoreDayIdx = 0;
                _restoreChunkRecords = [] as Array<HrvModels.DailyRecord>;
                _restoreExisting = HistoryStore.loadAll();
            }
        }

        finishRestore(true);
        return true;
    }

    private function getChunkDayDateStr(chunkIdx as Number, dayIdx as Number) as String {
        var newestOffsetDays = (RESTORE_CHUNKS - 1 - chunkIdx) * RESTORE_CHUNK_DAYS;
        var oldestOffsetDays = newestOffsetDays + RESTORE_CHUNK_DAYS - 1;
        var offsetDays = oldestOffsetDays - dayIdx;
        if (offsetDays < 0) {
            return "";
        }
        var dayTs = _restoreBaseTs - (offsetDays * 86400);
        if (dayTs > _restoreBaseTs) {
            return "";
        }
        return HistoryStore.formatDateKey(new Time.Moment(dayTs));
    }

    private function fetchRestoreDay(dateStr as String) as Boolean {
        if (!checkPreconditions()) {
            return false;
        }

        var athleteId = sanitizeAthleteId(AppConfig.getIntervalsAthleteId());
        var url = "https://intervals.icu/api/v1/athlete/" + athleteId + "/wellness/" + dateStr;
        var b64 = buildBasicAuth(AppConfig.getIntervalsApiKey());

        var options = {
            :method => Communications.HTTP_REQUEST_METHOD_GET,
            :headers => {
                "Authorization" => "Basic " + b64
            },
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        };

        _inFlight = true;
        try {
            Communications.makeWebRequest(url, null, options, method(:onRestoreDayResponse));
            return true;
        } catch (ex) {
            _inFlight = false;
            lastError = ERR_NETWORK;
            return false;
        }
    }

    public function onRestoreDayResponse(responseCode as Number, data as Dictionary or String or Null) as Void {
        _inFlight = false;

        if (responseCode == 200) {
            if (data instanceof Dictionary) {
                var rec = parseWellnessEntry(data as Dictionary<Object, Object?>);
                if (rec != null) {
                    _restoreChunkRecords.add(rec);
                }
            }
            stepPerDayRestore();
            return;
        }

        if (responseCode == 404) {
            stepPerDayRestore();
            return;
        }

        lastError = classifyHttpError(responseCode);
        finishRestore(false);
    }

    private function finishRestore(ok as Boolean) as Void {
        _restoreChunkRecords = [] as Array<HrvModels.DailyRecord>;
        _restoreExisting = [] as Array<HrvModels.DailyRecord>;
        var cbDone = _restoreCallback;
        _restoreCallback = null;
        if (cbDone != null) {
            cbDone.invoke(true, ok, _restoredTotal, _restoreChunkIdx, RESTORE_CHUNKS);
        }
    }

    private function parseWellnessChunk(raw as Object?) as Array<HrvModels.DailyRecord> {
        var out = [] as Array<HrvModels.DailyRecord>;
        if (raw instanceof Array) {
            var arr = raw as Array;
            for (var i = 0; i < arr.size(); i++) {
                var item = arr[i];
                if (item instanceof Dictionary) {
                    var rec = parseWellnessEntry(item as Dictionary<Object, Object?>);
                    if (rec != null) {
                        out.add(rec);
                    }
                }
            }
        }
        return out;
    }

    private function parseWellnessEntry(d as Dictionary<Object, Object?>) as HrvModels.DailyRecord? {
        var skip = AppConfig.intervalsSkip();
        var commentsObj = d.get("comments");
        if (!(commentsObj instanceof String)) {
            return null;
        }
        // Only a day with TrueHRV's own line: a note that just mentions
        // TrueHRV is the user's, and the tags come from that line.
        var own = IntervalsNotes.ownLine(commentsObj as String);
        if (own == null) {
            return null;
        }

        var idObj = d.get("id");
        if (!(idObj instanceof String)) {
            idObj = d.get("date");
        }
        if (!(idObj instanceof String)) {
            return null;
        }
        var dateStr = idObj as String;
        if (dateStr.length() < 10) {
            return null;
        }
        if (dateStr.length() > 10) {
            var subDate = dateStr.substring(0, 10);
            if (subDate == null) {
                return null;
            }
            dateStr = subDate;
        }
        var ts = HistoryStore.dateKeyToTimestamp(dateStr);
        if (ts <= 0) {
            return null;
        }

        var custom = own.find(" | Custom HRV") != null ||
            d.get("TrueHrvRmssd") != null || d.get("TrueHrvSdnn") != null ||
            d.get("TrueHrvRhr") != null;
        if (!custom && (skip & AppConfig.SKIP_HRV) != 0) {
            return null;
        }
        var hrv = toFloatVal(d.get(custom ? "TrueHrvRmssd" : "hrv"), 0.0f);
        if (hrv <= 0.0f) {
            return null;
        }

        var rec = new HrvModels.DailyRecord();
        rec.date = dateStr;
        rec.ts = ts;
        rec.rmssd = hrv;
        rec.lnRmssd = Math.ln(hrv).toFloat();

        var sdnn = toFloatVal(d.get(custom ? "TrueHrvSdnn" : "hrvSDNN"), 0.0f);
        if (sdnn > 0.0f && (custom || (skip & AppConfig.SKIP_SDNN) == 0)) {
            rec.sdnn = sdnn;
        }

        var rhr = toFloatVal(d.get(custom ? "TrueHrvRhr" : "restingHR"), 0.0f);
        if (rhr > 0.0f && (custom || (skip & AppConfig.SKIP_RHR) == 0)) {
            rec.rhr = rhr;
        }

        var readiness = toFloatVal(d.get("readiness"), 0.0f);
        var score = (readiness > 0.0f) ? (readiness / 10.0f) : ((rec.lnRmssd - 1.5f) * 2.0f);
        if (score < 1.0f) {
            score = 1.0f;
        } else if (score > 10.0f) {
            score = 10.0f;
        }
        rec.score = score;

        var sleep4 = toIntVal(d.get("sleepQuality"), 0);
        if (sleep4 > 0) {
            rec.sleep = mapInverseFrom4(sleep4);
        }
        var fatigue4 = toIntVal(d.get("fatigue"), 0);
        if (fatigue4 > 0) {
            rec.fatigue = mapDirectFrom4(fatigue4);
        }
        var soreness4 = toIntVal(d.get("soreness"), 0);
        if (soreness4 > 0) {
            rec.soreness = mapDirectFrom4(soreness4);
        }
        var stress4 = toIntVal(d.get("stress"), 0);
        if (stress4 > 0) {
            rec.stress = mapDirectFrom4(stress4);
        }

        rec.tags = parseTagsFromComments(own);
        rec.artPct = 0.0f;
        rec.dur = 60;
        IntervalsNotes.restoreSensor(own, rec);
        rec.advice = HrvModels.ADVICE_BUILDING;
        rec.markRestored();
        return rec;
    }

    private function parseTagsFromComments(comments as String) as Number {
        var tagIdx = comments.find("Tags:");
        if (tagIdx == null) {
            return 0;
        }
        var sub = comments.substring(tagIdx + 5, comments.length());
        if (sub == null) {
            return 0;
        }
        var mask = 0;
        var bits = HrvModels.tagBits();
        var names = HrvModels.tagNames();
        for (var i = 0; i < bits.size(); i++) {
            if (sub.find(names[i]) != null) { mask = mask | bits[i]; }
        }
        return mask;
    }

    private function toFloatVal(v as Object?, def as Float) as Float {
        if (v instanceof Float) { return v as Float; }
        if (v instanceof Number) { return (v as Number).toFloat(); }
        return def;
    }

    private function toIntVal(v as Object?, def as Number) as Number {
        if (v instanceof Number) { return v as Number; }
        if (v instanceof Float) { return Math.round(v as Float).toNumber(); }
        return def;
    }

    // Sleep: 5(Great)->1, 4(Good)->2, 3(Avg)->3, 1..2(Poor)->4
    private function mapInverseTo4(val5 as Number) as Number {
        if (val5 >= 5) { return 1; }
        if (val5 == 4) { return 2; }
        if (val5 == 3) { return 3; }
        return 4;
    }

    // Inverse of mapInverseTo4: 1->5(Great), 2->4(Good), 3->3(Avg), >=4->2(Poor)
    private function mapInverseFrom4(val4 as Number) as Number {
        if (val4 <= 1) { return 5; }
        if (val4 == 2) { return 4; }
        if (val4 == 3) { return 3; }
        return 2;
    }

    // Fatigue/Soreness/Stress: 1->1(Low), 2->2(Avg), 3->3(High), 4..5->4(Extreme)
    private function mapDirectTo4(val5 as Number) as Number {
        if (val5 <= 1) { return 1; }
        if (val5 == 2) { return 2; }
        if (val5 == 3) { return 3; }
        return 4;
    }

    // Inverse of mapDirectTo4: 1->1(Low), 2->2(Avg), 3->3(High), >=4->4(Extreme)
    private function mapDirectFrom4(val4 as Number) as Number {
        if (val4 <= 1) { return 1; }
        if (val4 == 2) { return 2; }
        if (val4 == 3) { return 3; }
        return 4;
    }
}
