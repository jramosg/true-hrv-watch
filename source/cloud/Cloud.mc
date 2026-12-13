import Toybox.Application.Storage;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.Math;
import Toybox.StringUtil;
import Toybox.System;
import Toybox.Timer;
import Toybox.WatchUi;

// TrueHRV Cloud client (optional, off until the user sets a server URL and
// links the watch). The wire format of `rr` is documented in
// backend/src/truehrv_engine/rr_codec.py: one big-endian uint16 per beat,
// 0x0000 = gap, bit 15 = rejected by the filter, bits 0-14 = 1/1024 s ticks.
(:cloud)
module Cloud {
    const TOKEN_KEY = "cloud_token_v1";
    const OUTBOX_KEY = "cloud_outbox_v1";
    const MAX_EVENTS = 640;
    const MAX_OUTBOX = 2;
    const CLIENT_REV = "cloud1";
    const TICKS_MASK = 0x7FFF;
    const REJECTED_BIT = 0x8000;

    // Single entry point shared with CloudStub.mc (see the note there).
    const OP_BEGIN = 0;
    const OP_BEAT = 1;
    const OP_GAP = 2;
    const OP_PHASE = 3;
    const OP_FINISH = 4;
    const OP_DISCARD = 5;
    const OP_ENQUEUE = 6;
    const OP_FLUSH = 7;
    const OP_MENU_ADD = 8;
    const OP_MENU_SELECT = 9;

    var _buf as ByteArray? = null;
    var _n as Number = 0;
    var _overflow as Boolean = false;
    var _phases as Array<Number> = [0] as Array<Number>;
    var _phasesOut as Array<Number> = [0] as Array<Number>;
    var _rr as String? = null;
    var _sync as CloudSync? = null;

    function go(op as Number, a as Object?, b as Object?) as Void {
        if (op == OP_BEAT) {
            recordBeat(a as Float, b as Boolean);
        } else if (op == OP_GAP) {
            recordGap();
        } else if (op == OP_PHASE) {
            markPhase();
        } else if (op == OP_BEGIN) {
            beginRecording();
        } else if (op == OP_FINISH) {
            finishRecording();
        } else if (op == OP_DISCARD) {
            discardRecording();
        } else if (op == OP_ENQUEUE) {
            enqueue(a as HrvModels.DailyRecord, b as HrvModels.HrvMeasurementResult);
        } else if (op == OP_FLUSH) {
            flush();
        } else if (op == OP_MENU_ADD) {
            addMenuItem(a as WatchUi.Menu2);
        } else if (op == OP_MENU_SELECT) {
            onMenuSelect(a as WatchUi.MenuItem);
        }
    }

    function addMenuItem(menu as WatchUi.Menu2) as Void {
        menu.addItem(new WatchUi.MenuItem(
            WatchUi.loadResource(Rez.Strings.MenuCloud) as String,
            menuLabel(),
            :cloud,
            null
        ));
    }

    function baseUrl() as String {
        var url = AppConfig.getStringProp("cloudApiBase", "");
        var len = url.length();
        var last = (len > 0) ? url.substring(len - 1, len) : null;
        if (last != null && last.equals("/")) {
            var trimmed = url.substring(0, len - 1);
            return (trimmed != null) ? trimmed : url;
        }
        return url;
    }

    function getToken() as String {
        try {
            var v = Storage.getValue(TOKEN_KEY);
            if (v instanceof String) {
                return v as String;
            }
        } catch (ex) {
        }
        return "";
    }

    function saveToken(token as String) as Void {
        try {
            Storage.setValue(TOKEN_KEY, token);
        } catch (ex) {
        }
    }

    // Unlinking also drops anything not uploaded yet: a watch later paired to
    // another account must never send the previous owner's readings to it.
    function clearToken() as Void {
        try {
            Storage.deleteValue(TOKEN_KEY);
            Storage.deleteValue(OUTBOX_KEY);
        } catch (ex) {
        }
    }

    function isLinked() as Boolean {
        return baseUrl().length() > 0 && getToken().length() > 0;
    }

    // --- RR recording (allocated only for a linked watch) ---

    function beginRecording() as Void {
        _rr = null;
        _n = 0;
        _overflow = false;
        _phases = [0] as Array<Number>;
        _buf = isLinked() ? new [MAX_EVENTS * 2]b : null;
    }

    function recordBeat(rrMs as Float, accepted as Boolean) as Void {
        var buf = _buf;
        if (buf == null) {
            return;
        }
        if (_n >= MAX_EVENTS) {
            _overflow = true;
            return;
        }
        var ticks = Math.round((rrMs * 1024.0f) / 1000.0f).toNumber();
        if (ticks < 0) {
            ticks = 0;
        } else if (ticks > TICKS_MASK) {
            ticks = TICKS_MASK;
        }
        putWord(buf, accepted ? ticks : (ticks | REJECTED_BIT));
    }

    function recordGap() as Void {
        var buf = _buf;
        if (buf == null) {
            return;
        }
        if (_n >= MAX_EVENTS) {
            _overflow = true;
            return;
        }
        putWord(buf, 0);
    }

    function markPhase() as Void {
        if (_buf != null) {
            _phases.add(_n);
        }
    }

    function putWord(buf as ByteArray, word as Number) as Void {
        buf[_n * 2] = (word >> 8) & 0xFF;
        buf[_n * 2 + 1] = word & 0xFF;
        _n += 1;
    }

    // Keeps the encoded beats until `enqueue` (after the check-in) and frees
    // the raw buffer at once.
    function finishRecording() as Void {
        var buf = _buf;
        _buf = null;
        _rr = null;
        if (buf == null || _overflow || _n == 0) {
            return;
        }
        var bytes = buf.slice(0, _n * 2);
        _rr = StringUtil.convertEncodedString(bytes, {
            :fromRepresentation => StringUtil.REPRESENTATION_BYTE_ARRAY,
            :toRepresentation => StringUtil.REPRESENTATION_STRING_BASE64
        }) as String;
        _phasesOut = _phases;
    }

    function discardRecording() as Void {
        _buf = null;
        _rr = null;
    }

    // --- Outbox ---

    function enqueue(rec as HrvModels.DailyRecord, result as HrvModels.HrvMeasurementResult) as Void {
        var rr = _rr;
        _rr = null;
        if (!isLinked()) {
            return;
        }
        var box = readOutbox();
        box.add(buildPayload(rec, result, rr));
        while (box.size() > MAX_OUTBOX) {
            box = box.slice(1, null);
        }
        try {
            Storage.setValue(OUTBOX_KEY, box);
        } catch (ex) {
        }
    }

    function readOutbox() as Array {
        try {
            var v = Storage.getValue(OUTBOX_KEY);
            if (v instanceof Array) {
                return v as Array;
            }
        } catch (ex) {
        }
        return [] as Array;
    }

    function dropOldest() as Void {
        var box = readOutbox();
        if (box.size() == 0) {
            return;
        }
        try {
            if (box.size() == 1) {
                Storage.deleteValue(OUTBOX_KEY);
            } else {
                Storage.setValue(OUTBOX_KEY, box.slice(1, null));
            }
        } catch (ex) {
        }
    }

    function buildPayload(
        rec as HrvModels.DailyRecord,
        result as HrvModels.HrvMeasurementResult,
        rr as String?
    ) as Dictionary {
        var clock = System.getClockTime();

        var summary = {
            "rmssd" => rec.rmssd,
            "ln_rmssd" => rec.lnRmssd,
            "rhr" => rec.rhr,
            "sdnn" => rec.sdnn,
            "pnn50" => rec.pnn50,
            "art_pct" => rec.artPct,
            "score" => rec.score,
            "quality" => result.quality
        } as Dictionary<String, Object>;
        if (rec.ortho) {
            summary.put("stand_rmssd", rec.sRmssd);
            summary.put("stand_hr", rec.sHr);
            summary.put("peak_hr", rec.pHr);
            summary.put("delta_hr", rec.dHr);
        }

        var checkin = {} as Dictionary<String, Number>;
        if (rec.sleep > 0) { checkin.put("sleep", rec.sleep); }
        if (rec.fatigue > 0) { checkin.put("fatigue", rec.fatigue); }
        if (rec.soreness > 0) { checkin.put("soreness", rec.soreness); }
        if (rec.stress > 0) { checkin.put("stress", rec.stress); }
        if (rec.cond > 0) { checkin.put("cond", rec.cond); }

        var payload = {
            "started_at" => rec.ts,
            "local_date" => rec.date,
            "tz_offset_min" => (clock.timeZoneOffset + clock.dst) / 60,
            "protocol" => rec.ortho ? 1 : 0,
            "app_version" => CLIENT_REV,
            "config" => {
                "duration_sec" => AppConfig.getMeasureDurationSec(),
                "ortho_phase_sec" => AppConfig.getOrthoPhaseSec(),
                "warmup_sec" => AppConfig.getWarmupSec(),
                "artifact_threshold_pct" => AppConfig.getArtifactThresholdPct(),
                "guided_breathing" => AppConfig.isGuidedBreathing(),
                "sensor" => rec.src
            },
            "summary" => summary,
            "checkin" => checkin,
            "tags" => rec.tags,
            "advice" => rec.advice
        } as Dictionary<String, Object>;

        var wantPhases = rec.ortho ? 3 : 1;
        if (rr != null && _phasesOut.size() == wantPhases) {
            payload.put("rr", rr);
            payload.put("phases", _phasesOut);
            if (rec.ortho) {
                payload.put("peak_stand_hr", rec.pHr);
            }
        }
        return payload as Dictionary;
    }

    function flush() as Void {
        var s = _sync;
        if (s == null) {
            s = new CloudSync();
            _sync = s;
        }
        s.flush();
    }

    // --- Settings menu ---

    function menuLabel() as String {
        if (baseUrl().length() == 0) {
            return WatchUi.loadResource(Rez.Strings.CloudNoServer) as String;
        }
        return isLinked()
            ? (WatchUi.loadResource(Rez.Strings.CloudLinked) as String)
            : (WatchUi.loadResource(Rez.Strings.CloudNotLinked) as String);
    }

    function onMenuSelect(item as WatchUi.MenuItem) as Void {
        if (baseUrl().length() == 0) {
            return;
        }
        if (isLinked()) {
            clearToken();
            item.setSubLabel(menuLabel());
            WatchUi.requestUpdate();
            return;
        }
        WatchUi.pushView(new CloudLinkView(), new CloudLinkDelegate(item), WatchUi.SLIDE_LEFT);
    }
}

(:cloud)
class CloudSync {
    const RETRY_MS = 30000;
    const MAX_RETRIES = 3;

    private var _inFlight as Boolean = false;
    private var _retries as Number = 0;
    private var _timer as Timer.Timer? = null;

    // Entry point for the screens. The retry timer calls `send` instead, so
    // its attempts count against MAX_RETRIES and a fresh request starts over.
    public function flush() as Void {
        _retries = 0;
        send();
    }

    private function send() as Void {
        if (_inFlight || !Cloud.isLinked()) {
            return;
        }
        var box = Cloud.readOutbox();
        if (box.size() == 0) {
            return;
        }
        if (!System.getDeviceSettings().phoneConnected) {
            scheduleRetry();
            return;
        }
        var options = {
            :method => Communications.HTTP_REQUEST_METHOD_POST,
            :headers => {
                "Authorization" => "Bearer " + Cloud.getToken(),
                "Content-Type" => Communications.REQUEST_CONTENT_TYPE_JSON
            },
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        };
        _inFlight = true;
        try {
            Communications.makeWebRequest(
                Cloud.baseUrl() + "/v1/measurements", box[0] as Dictionary, options, method(:onUploadResponse)
            );
        } catch (ex) {
            _inFlight = false;
            scheduleRetry();
        }
    }

    // A failed attempt (no phone, no signal, a 5xx) used to wait for the next
    // summary screen. Try again while the app is open, a few times.
    private function scheduleRetry() as Void {
        if (_timer != null || _retries >= MAX_RETRIES) {
            return;
        }
        _retries += 1;
        var t = new Timer.Timer();
        _timer = t;
        t.start(method(:onRetry), RETRY_MS, false);
    }

    public function onRetry() as Void {
        _timer = null;
        send();
    }

    public function onUploadResponse(responseCode as Number, data as Dictionary or String or Null) as Void {
        _inFlight = false;
        if (responseCode == 200 || responseCode == 201 || responseCode == 422) {
            // 422 means the server will never accept this payload: drop it
            // rather than retry it forever and block the readings behind it.
            Cloud.dropOldest();
            flush();
        } else if (responseCode == 401) {
            Cloud.clearToken();
        } else {
            scheduleRetry();
        }
    }
}
