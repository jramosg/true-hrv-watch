import Toybox.Application.Storage;
import Toybox.Application;
import Toybox.Communications;
import Toybox.Lang;
import Toybox.Math;
import Toybox.StringUtil;
import Toybox.System;
import Toybox.Time;
import Toybox.Time.Gregorian;
import Toybox.Timer;
import Toybox.WatchUi;

// TrueHRV Cloud client (optional, off until the user sets a server URL and
// links the watch). The wire format of `rr` is documented in
// backend/src/truehrv_engine/rr_codec.py: one big-endian uint16 per beat,
// 0x0000 = gap, bit 15 = rejected by the filter, bits 0-14 = 1/1024 s ticks.
(:cloud)
module Cloud {
    const TOKEN_KEY = "cloud_token_v1";
    const TOKEN_BASE_KEY = "cloud_token_base_v1";
    const OUTBOX_KEY = "cloud_outbox_v1";
    const OUTBOX_OVERFLOW_KEY = "cloud_outbox_overflow_v1";
    const PLAN_LIMIT_KEY = "cloud_plan_limit_v1";
    const BACKFILL_KEY = "cloud_backfill_v1";
    const HISTORY_CUTOFF_KEY = "cloud_history_cutoff_v1";
    const MAX_EVENTS = 640;
    const MAX_OUTBOX = 7;
    const CLIENT_REV = "cloud2";
    const FILTER_VERSION = 2;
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
    const OP_RESTORE = 10;
    const OP_STATUS = 11;
    const OP_MANUAL_SYNC = 12;
    const OP_DIAGNOSTIC = 13;

    var _buf as ByteArray? = null;
    var _n as Number = 0;
    var _overflow as Boolean = false;
    var _phases as Array<Number> = [0] as Array<Number>;
    var _phasesOut as Array<Number> = [0] as Array<Number>;
    var _rr as String? = null;
    var _sync as CloudSync? = null;
    var _restore as CloudRestore? = null;
    var _backfill as CloudBackfill? = null;
    var _forbidden as Boolean = false;
    var _probed as Boolean = false;
    // The settings item whose label changes when the unlink is confirmed.
    var _unlinkItem as WatchUi.MenuItem? = null;
    // The settings item whose sublabel tracks a manual sync until completion.
    var _syncItem as WatchUi.MenuItem? = null;
    // The open Settings menu whose Cloud rows stay in sync with link state.
    var _settingsMenu as WatchUi.Menu2? = null;
    var _outboxOverflow as Boolean = false;
    var _planLimit as Boolean = false;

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
            if (a instanceof WatchUi.Menu2) {
                addMenuItem(a as WatchUi.Menu2);
            } else {
                detachSettingsMenu();
            }
        } else if (op == OP_MENU_SELECT) {
            onMenuSelect(a as WatchUi.MenuItem);
        } else if (op == OP_RESTORE) {
            restore(a as Method?, false);
        } else if (op == OP_STATUS) {
            writeStatus(a);
        } else if (op == OP_DIAGNOSTIC) {
            uploadDiagnostic(a as Array, b as Method);
        } else if (op == OP_MANUAL_SYNC) {
            manualSync((a instanceof WatchUi.MenuItem) ? (a as WatchUi.MenuItem) : null);
        }
    }

    function writeStatus(out as Object?) as Void {
        if (!(out instanceof Array)) {
            return;
        }
        var arr = out as Array;
        if (arr.size() < 1) {
            return;
        }
        var pending = isLinked() ? readOutbox().size() : 0;
        arr[0] = statusCode(pending);
        if (arr.size() >= 2) {
            arr[1] = pending;
        }
    }

    // 0=unavailable, 1=unlinked, 2=linked/ok, 3=linked/pending,
    // 4=linked/plan-limit, 5=linked/error, 6=linked/access denied,
    // 7=linked/backfill
    function statusCode(pending as Number) as Number {
        if (baseUrl().length() == 0) {
            return 0;
        }
        if (!isLinked()) {
            return 1;
        }
        if (hasPlanLimit()) {
            return 4;
        }
        if (_forbidden) {
            return 6;
        }
        var s = _sync;
        if (s != null && s.isInFlight()) {
            return 3;
        }
        if (pending > 0) {
            if (s != null && s.hasFailed()) {
                return 5;
            }
            return 3;
        }
        if (isBackfillActive()) {
            return 7;
        }
        return 2;
    }

    function isBackfillActive() as Boolean {
        var bf = _backfill;
        return bf != null && bf.isCurrent();
    }

    function addMenuItem(menu as WatchUi.Menu2) as Void {
        _settingsMenu = menu;
        menu.addItem(new WatchUi.MenuItem(
            "TrueHRV Cloud",
            menuLabel(),
            :cloud,
            null
        ));
        if (isLinked()) {
            menu.addItem(new WatchUi.MenuItem(
                Application.loadResource(Rez.Strings.MenuSyncCloud) as String,
                syncMenuLabel(),
                :cloud_sync,
                null
            ));
            menu.addItem(new WatchUi.MenuItem(
                Application.loadResource(Rez.Strings.MenuRestoreCloud) as String,
                null,
                :cloud_restore,
                null
            ));
            if (HAS_OPTICAL_COMPARE) {
                menu.addItem(new WatchUi.MenuItem(uiText(Rez.Strings.DiagnosticRecording),
                    uiText(Rez.Strings.DiagnosticLabOnly), :cloud_diagnostic, null));
            }
        }
    }

    function detachSettingsMenu() as Void {
        _settingsMenu = null;
        _syncItem = null;
        _unlinkItem = null;
    }

    function refreshCloudItem() as Void {
        var menu = _settingsMenu;
        if (menu == null) {
            return;
        }
        var idx = menu.findItemById(:cloud);
        if (idx >= 0) {
            var item = menu.getItem(idx);
            if (item != null) {
                item.setSubLabel(menuLabel());
            }
        }
    }

    function syncMenuRows() as Void {
        var menu = _settingsMenu;
        if (menu == null) {
            return;
        }
        refreshCloudItem();
        var syncIdx = menu.findItemById(:cloud_sync);
        var restoreIdx = menu.findItemById(:cloud_restore);
        var diagIdx = menu.findItemById(:cloud_diagnostic);
        if (isLinked()) {
            if (syncIdx >= 0) {
                var si = menu.getItem(syncIdx);
                if (si != null && _syncItem == null) {
                    si.setSubLabel(syncMenuLabel());
                }
            } else {
                menu.addItem(new WatchUi.MenuItem(
                    Application.loadResource(Rez.Strings.MenuSyncCloud) as String,
                    syncMenuLabel(),
                    :cloud_sync,
                    null
                ));
            }
            if (restoreIdx < 0) {
                menu.addItem(new WatchUi.MenuItem(
                    Application.loadResource(Rez.Strings.MenuRestoreCloud) as String,
                    null,
                    :cloud_restore,
                    null
                ));
            }
            if (HAS_OPTICAL_COMPARE && diagIdx < 0) {
                menu.addItem(new WatchUi.MenuItem(uiText(Rez.Strings.DiagnosticRecording),
                    uiText(Rez.Strings.DiagnosticLabOnly), :cloud_diagnostic, null));
            }
        } else {
            if (syncIdx >= 0) {
                menu.deleteItem(syncIdx);
                restoreIdx = menu.findItemById(:cloud_restore);
            }
            if (restoreIdx >= 0) {
                menu.deleteItem(restoreIdx);
            }
            diagIdx = menu.findItemById(:cloud_diagnostic);
            if (diagIdx >= 0) {
                menu.deleteItem(diagIdx);
            }
        }
    }

    // The built-in Intervals.icu fields the user maps as their own source
    // (`intervals_skip` in an upload reply or the history), kept as the
    // bits IntervalsSync reads. A reply without the list changes nothing.
    function saveSkip(data as Object?) as Void {
        if (!(data instanceof Dictionary)) {
            return;
        }
        var list = (data as Dictionary).get("intervals_skip");
        if (!(list instanceof Array)) {
            return;
        }
        var mask = 0;
        for (var i = 0; i < list.size(); i++) {
            var f = list[i];
            if (!(f instanceof String)) {
                continue;
            }
            if (f.equals("hrv")) {
                mask |= AppConfig.SKIP_HRV;
            } else if (f.equals("restingHR")) {
                mask |= AppConfig.SKIP_RHR;
            } else if (f.equals("hrvSDNN")) {
                mask |= AppConfig.SKIP_SDNN;
            }
        }
        try {
            if (mask != AppConfig.intervalsSkip()
                    || Storage.getValue(AppConfig.INTERVALS_SKIP_STORE) == null) {
                Storage.setValue(AppConfig.INTERVALS_SKIP_STORE, mask);
            }
        } catch (ex) {
        }
        var d = data as Dictionary;
        if (d.hasKey("intervals_skip_custom")) {
            var cl = d.get("intervals_skip_custom");
            if (cl instanceof Array) {
                var arr = cl as Array;
                var pipe = "|";
                var kept = 0;
                for (var j = 0; j < arr.size() && kept < 64; j++) {
                    var cf = arr[j];
                    if (cf instanceof String && AppConfig.isValidCustomCode(cf as String)) {
                        var tag = (cf as String).toLower() + "|";
                        if (pipe.find("|" + tag) == null) {
                            pipe += tag;
                            kept += 1;
                        }
                    }
                }
                try {
                    var prev = Storage.getValue(AppConfig.CUSTOM_SKIP_STORE);
                    if (!(prev instanceof String) || !(prev as String).equals(pipe)) {
                        Storage.setValue(AppConfig.CUSTOM_SKIP_STORE, pipe);
                    }
                } catch (ex) {
                }
            }
        }
    }

    function checkinConfigEquals(a as Object?, b as Dictionary<String, Object>) as Boolean {
        if (!(a instanceof Dictionary)) {
            return false;
        }
        var da = a as Dictionary;
        if (da.get("ask") != b.get("ask")) {
            return false;
        }
        var sa = da.get("slots");
        var sb = b.get("slots") as Array;
        if (!(sa instanceof Array) || (sa as Array).size() != sb.size()) {
            return false;
        }
        var arrA = sa as Array;
        for (var i = 0; i < arrA.size(); i++) {
            var ea = arrA[i];
            var eb = sb[i] as Array;
            if (!(ea instanceof Array) || (ea as Array).size() < 3) { return false; }
            var fa = ea as Array;
            if (!(fa[0] instanceof String) || !(fa[1] instanceof String) || !(fa[2] instanceof Array)) { return false; }
            if (!(fa[0] as String).equals(eb[0] as String) || !(fa[1] as String).equals(eb[1] as String)) { return false; }
            var offA = (fa.size() >= 4 && (fa[3] instanceof Number)) ? fa[3] : 0;
            var offB = (eb.size() >= 4 && (eb[3] instanceof Number)) ? eb[3] : 0;
            if (offA != offB) { return false; }
            var oa = fa[2] as Array;
            var ob = eb[2] as Array;
            if (oa.size() != ob.size()) { return false; }
            for (var j = 0; j < oa.size(); j++) {
                var pa = oa[j];
                var pb = ob[j] as Array;
                if (!(pa instanceof Array) || (pa as Array).size() < 2) { return false; }
                var qa = pa as Array;
                if (!(qa[0] instanceof String) || !(qa[0] as String).equals(pb[0] as String) || !qa[1].equals(pb[1])) {
                    return false;
                }
            }
        }
        var rawTa = da.get("toggles");
        var rawTb = b.get("toggles");
        var ta = (rawTa instanceof Array) ? (rawTa as Array) : ([] as Array);
        var tb = (rawTb instanceof Array) ? (rawTb as Array) : ([] as Array);
        if (ta.size() != tb.size()) {
            return false;
        }
        for (var k = 0; k < ta.size(); k++) {
            var ea2 = ta[k];
            var eb2 = tb[k] as Array;
            if (!(ea2 instanceof Array) || (ea2 as Array).size() < 3) { return false; }
            var ga = ea2 as Array;
            if (!(ga[0] instanceof String) || !(ga[1] instanceof String)) { return false; }
            if (!(ga[0] as String).equals(eb2[0] as String) || !(ga[1] as String).equals(eb2[1] as String)) { return false; }
            if (ga[2] == null || eb2[2] == null || !ga[2].equals(eb2[2])) { return false; }
            var tOffA = (ga.size() >= 4 && (ga[3] instanceof Number)) ? ga[3] : 0;
            var tOffB = (eb2.size() >= 4 && (eb2[3] instanceof Number)) ? eb2[3] : 0;
            if (tOffA != tOffB) { return false; }
        }
        return true;
    }

    function saveCheckinConfig(data as Object?) as Void {
        if (!(data instanceof Dictionary)) {
            return;
        }
        var d = data as Dictionary;
        if (!d.hasKey("checkin_config")) {
            return;
        }
        var raw = d.get("checkin_config");
        if (raw == null) {
            try {
                if (Storage.getValue(AppConfig.CHECKIN_CONFIG_STORE) != null) {
                    Storage.deleteValue(AppConfig.CHECKIN_CONFIG_STORE);
                }
            } catch (ex) {
            }
            return;
        }
        if (!(raw instanceof Dictionary)) {
            return;
        }
        var cfg = raw as Dictionary;
        var askObj = cfg.get("ask");
        var ask = (askObj instanceof Number) ? ((askObj as Number) & AppConfig.ASK_ALL) : AppConfig.ASK_ALL;
        var slots = AppConfig.sanitizeCustomSlots(cfg.get("slots"));
        var toggles = AppConfig.sanitizeCustomToggles(cfg.get("toggles"), slots);
        var clean = { "ask" => ask, "slots" => slots } as Dictionary<String, Object>;
        if (toggles.size() > 0) {
            clean.put("toggles", toggles);
        }
        try {
            if (!checkinConfigEquals(Storage.getValue(AppConfig.CHECKIN_CONFIG_STORE), clean)) {
                Storage.setValue(AppConfig.CHECKIN_CONFIG_STORE, clean);
            }
        } catch (ex) {
        }
    }

    // Restores the portal's history (`probe`: only today, to learn the
    // fields to skip on a watch linked before this version). One at a time;
    // `cb` gets the same calls as IntervalsSync.restoreHistory's. A request
    // while a full restore runs (the one after linking) follows that one.
    function restore(cb as Method?, probe as Boolean) as Void {
        var running = _restore;
        if (running != null && cb != null && running.follow(cb)) {
            return;
        }
        if (running != null || !isLinked()) {
            if (cb != null) {
                cb.invoke(true, false, 0, 0, 1);
            }
            return;
        }
        var r = new CloudRestore(cb, probe);
        _restore = r;
        r.start();
    }

    function completeLink(token as String) as Boolean {
        var base = baseUrl();
        if (base.length() == 0 || token.length() == 0 || isLinked()) {
            return false;
        }
        try {
            // A link to a different server must discard the previous account's queue.
            if (Storage.getValue(TOKEN_KEY) != null) {
                clearToken();
                if (Storage.getValue(TOKEN_KEY) != null) {
                    return false;
                }
            }
            // A linked token must never be saved without its pending import.
            Storage.setValue(BACKFILL_KEY, [token, base, Time.now().value(), 0]);
            Storage.setValue(TOKEN_BASE_KEY, base);
            Storage.setValue(TOKEN_KEY, token);
        } catch (ex) {
            return false;
        }
        startBackfill();
        return true;
    }

    function startBackfill() as Void {
        var current = _backfill;
        if (current != null) {
            if (current.isCurrent()) {
                return;
            }
            current.cancel();
            _backfill = null;
        }
        if (!isLinked()) {
            return;
        }
        var pending = Storage.getValue(BACKFILL_KEY);
        if (pending instanceof Array && pending.size() == 4
                && getToken().equals(pending[0]) && baseUrl().equals(pending[1])) {
            var bf = new CloudBackfill(pending);
            _backfill = bf;
            bf.resume();
        }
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
            if (v instanceof String && v.length() > 0) {
                var base = baseUrl();
                if (base.length() == 0) {
                    return "";
                }
                var owner = Storage.getValue(TOKEN_BASE_KEY);
                if (owner == null) {
                    // Migrate old links, using their saved server when still available.
                    var pending = Storage.getValue(BACKFILL_KEY);
                    owner = (pending instanceof Array && pending.size() == 4
                        && v.equals(pending[0])) ? pending[1] : base;
                    Storage.setValue(TOKEN_BASE_KEY, owner as String);
                }
                if (base.equals(owner)) {
                    return v as String;
                }
            }
        } catch (ex) {
        }
        return "";
    }

    // Unlinking also drops anything not uploaded yet: a watch later paired to
    // another account must never send the previous owner's readings to it.
    // The fields to skip belong to that account too.
    function clearToken() as Void {
        _probed = false;
        _outboxOverflow = false;
        _planLimit = false;
        _forbidden = false;
        var bf = _backfill;
        if (bf != null) {
            bf.cancel();
        }
        _backfill = null;
        var sync = _sync;
        if (sync != null) {
            sync.cancelRetry();
        }
        _sync = null;
        _restore = null;
        finishSyncItem(Rez.Strings.MenuSyncFail);
        discardRecording();
        try {
            Storage.setValue(HISTORY_CUTOFF_KEY, Time.now().value());
            Storage.deleteValue(BACKFILL_KEY);
            Storage.deleteValue(OUTBOX_KEY);
            Storage.deleteValue(TOKEN_KEY);
            Storage.deleteValue(TOKEN_BASE_KEY);
            Storage.deleteValue(OUTBOX_OVERFLOW_KEY);
            Storage.deleteValue(PLAN_LIMIT_KEY);
            Storage.deleteValue(AppConfig.INTERVALS_SKIP_STORE);
            Storage.deleteValue(AppConfig.CHECKIN_CONFIG_STORE);
            Storage.deleteValue(AppConfig.CUSTOM_SKIP_STORE);
        } catch (ex) {
        }
        syncMenuRows();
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

    function hasOutboxOverflow() as Boolean {
        if (_outboxOverflow) {
            return true;
        }
        try {
            var v = Storage.getValue(OUTBOX_OVERFLOW_KEY);
            if (v instanceof Boolean && (v as Boolean)) {
                _outboxOverflow = true;
                return true;
            }
        } catch (ex) {
        }
        return false;
    }

    function setOutboxOverflow(flag as Boolean) as Void {
        _outboxOverflow = flag;
        try {
            if (flag) {
                Storage.setValue(OUTBOX_OVERFLOW_KEY, true);
            } else {
                Storage.deleteValue(OUTBOX_OVERFLOW_KEY);
            }
        } catch (ex) {
        }
    }

    function hasPlanLimit() as Boolean {
        if (_planLimit) {
            return true;
        }
        try {
            var v = Storage.getValue(PLAN_LIMIT_KEY);
            if (v instanceof Boolean && (v as Boolean)) {
                _planLimit = true;
                return true;
            }
        } catch (ex) {
        }
        return false;
    }

    function setPlanLimit(flag as Boolean) as Void {
        _planLimit = flag;
        try {
            if (flag) {
                Storage.setValue(PLAN_LIMIT_KEY, true);
            } else {
                Storage.deleteValue(PLAN_LIMIT_KEY);
            }
        } catch (ex) {
        }
    }

    function isPoorPayload(item as Object?) as Boolean {
        if (!(item instanceof Dictionary)) {
            return false;
        }
        var sum = (item as Dictionary).get("summary");
        if (!(sum instanceof Dictionary)) {
            return false;
        }
        return (sum as Dictionary).get("quality") == HrvModels.QUALITY_POOR;
    }

    // Keep an in-flight head in place so its response cannot drop the next reading.
    // Always evict the oldest POOR capture before evicting any valid reading.
    function trimOutbox(box as Array) as Array {
        var sync = _sync;
        var start = (sync != null && sync.isInFlight()) ? 1 : 0;
        var dropIdx = -1;
        for (var i = start; i < box.size(); i++) {
            if (isPoorPayload(box[i])) {
                dropIdx = i;
                break;
            }
        }
        if (dropIdx >= 0) {
            var out = [] as Array;
            for (var j = 0; j < box.size(); j++) {
                if (j != dropIdx) {
                    out.add(box[j]);
                }
            }
            return out;
        }
        var trimmed = box.slice(1, null);
        if (start == 1) {
            trimmed[0] = box[0];
        }
        return trimmed;
    }

    function writeOutbox(box as Array) as Boolean {
        var dropped = false;
        while (box.size() > 0) {
            try {
                Storage.setValue(OUTBOX_KEY, box);
                return !dropped;
            } catch (ex) {
                dropped = true;
                if (box.size() <= 1) {
                    return false;
                }
                box = trimOutbox(box);
            }
        }
        return false;
    }

    function enqueue(rec as HrvModels.DailyRecord, result as HrvModels.HrvMeasurementResult) as Void {
        var rr = _rr;
        _rr = null;
        if (!isLinked()) {
            return;
        }
        var isPoor = (result.quality == HrvModels.QUALITY_POOR);
        var wantPhases = rec.ortho ? 3 : 1;
        if (isPoor && (rr == null || _phasesOut.size() != wantPhases)) {
            // Never fall back to a summary-only POOR diagnostic capture.
            return;
        }
        var box = readOutbox();
        if (isPoor && box.size() >= MAX_OUTBOX) {
            // Never evict a valid reading to make room for a POOR diagnostic capture.
            var sync = _sync;
            var start = (sync != null && sync.isInFlight()) ? 1 : 0;
            var hasPoorSlot = false;
            for (var i = start; i < box.size(); i++) {
                if (isPoorPayload(box[i])) {
                    hasPoorSlot = true;
                    break;
                }
            }
            if (!hasPoorSlot) {
                return;
            }
        }
        box.add(buildPayload(rec, result, rr));
        var trimmed = false;
        while (box.size() > MAX_OUTBOX) {
            box = trimOutbox(box);
            trimmed = true;
        }
        if (writeOutbox(box)) {
            if (trimmed && !isPoor && !hasPlanLimit()) {
                setOutboxOverflow(true);
            }
        } else if (!isPoor && !hasPlanLimit()) {
            setOutboxOverflow(true);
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

    function dropOldest() as Boolean {
        var box = readOutbox();
        if (box.size() == 0) {
            setOutboxOverflow(false);
            return true;
        }
        try {
            if (box.size() == 1) {
                Storage.deleteValue(OUTBOX_KEY);
                setOutboxOverflow(false);
            } else {
                Storage.setValue(OUTBOX_KEY, box.slice(1, null));
            }
            return true;
        } catch (ex) {
            return false;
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
                "readiness_metric" => AppConfig.getReadinessMetric(),
                "filter_version" => FILTER_VERSION,
                "sensor" => uploadSensor(rec.src)
            },
            "summary" => summary,
            "checkin" => checkin,
            "tags" => rec.tags,
            "advice" => rec.advice
        } as Dictionary<String, Object>;

        addSensorModel(payload, rec);
        if (rec.customFields != null && rec.customFields.size() > 0) {
            payload.put("custom_fields", rec.customFields as Object);
        }

        var wantPhases = rec.ortho ? 3 : 1;
        if (rr != null && _phasesOut.size() == wantPhases) {
            payload.put("rr", rr);
            payload.put("phases", _phasesOut);
            if (rec.ortho) {
                payload.put("peak_stand_hr", rec.pHr);
            }
        }
        if (result.hasOptical) {
            payload.put("optical", opticalPayload(result));
        }
        return payload;
    }

    function opticalPayload(result as HrvModels.HrvMeasurementResult) as Dictionary {
        var opt = {
            "art_pct" => result.opticalArtPct,
            "valid_beats" => result.opticalValidBeats,
            "total_beats" => result.opticalTotalBeats,
            "setup" => result.opticalSetup,
            "issues" => result.opticalIssues,
            "callbacks" => result.opticalCallbacks
        } as Dictionary<String, Object>;
        if (result.opticalRmssd != null) {
            opt.put("rmssd", result.opticalRmssd as Float);
        }
        if (result.opticalRhr != null) {
            opt.put("rhr", result.opticalRhr as Float);
        }
        if (result.opticalRr != null) {
            opt.put("rr", result.opticalRr as String);
        }
        return opt;
    }

    function uploadDiagnostic(capture as Array, callback as Method) as Void {
        if (!isLinked() || !System.getDeviceSettings().phoneConnected) {
            callback.invoke(-1, null);
            return;
        }
        var result = capture[0] as HrvModels.HrvMeasurementResult;
        var payload = {
            "started_at" => capture[1] as Number,
            "tz_offset_min" => capture[2] as Number,
            "artifact_threshold_pct" => capture[3] as Number,
            "duration_sec" => result.durationSec,
            "strap_transport" => result.sensorType,
            "filter_version" => FILTER_VERSION,
            "optical" => opticalPayload(result)
        } as Dictionary<String, Object>;
        if (_rr != null) {
            payload.put("rr", _rr as String);
        }
        try {
            Communications.makeWebRequest(baseUrl() + "/v1/device/optical/diagnostics",
                payload as Dictionary, {
                    :method => Communications.HTTP_REQUEST_METHOD_POST,
                    :headers => {
                        "Authorization" => "Bearer " + getToken(),
                        "Content-Type" => Communications.REQUEST_CONTENT_TYPE_JSON
                    },
                    :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
                }, callback);
        } catch (ex) {
            callback.invoke(-1, null);
        }
    }

    // Snapshots clock timezone offset and batch-invariant AppConfig settings
    // once per backfill batch so buildSummaryPayloadWithConfig avoids repeated
    // System.getClockTime() and Application.Properties lookups per record.
    function readSummaryConfig() as Dictionary<String, Object> {
        var clock = System.getClockTime();
        var dur = AppConfig.getMeasureDurationSec();
        if (dur < 20) { dur = 60; }
        if (dur > 900) { dur = 900; }
        return {
            "tz_offset_min" => (clock.timeZoneOffset + clock.dst) / 60,
            "default_duration_sec" => dur,
            "ortho_phase_sec" => AppConfig.getOrthoPhaseSec(),
            "warmup_sec" => AppConfig.getWarmupSec(),
            "artifact_threshold_pct" => AppConfig.getArtifactThresholdPct(),
            "guided_breathing" => AppConfig.isGuidedBreathing(),
            "readiness_metric" => AppConfig.getReadinessMetric()
        } as Dictionary<String, Object>;
    }

    // Builds a summary-only payload from a local HistoryStore DailyRecord for
    // POST /v1/device/history/backfill (no raw RR), reusing a hoisted config
    // snapshot from readSummaryConfig().
    function buildSummaryPayloadWithConfig(
        rec as HrvModels.DailyRecord,
        cfg as Dictionary<String, Object>
    ) as Dictionary {
        var lnVal = (rec.lnRmssd > 0.0f) ? rec.lnRmssd : Math.ln(rec.rmssd).toFloat();
        if (lnVal < 0.0f) { lnVal = 0.0f; }
        if (lnVal > 10.0f) { lnVal = 10.0f; }
        var dur = rec.dur;
        if (dur < 20 || dur > 900) {
            dur = cfg.get("default_duration_sec") as Number;
        }
        var sensor = uploadSensor(rec.src);
        var score = (rec.score >= 0.0f && rec.score <= 10.0f) ? rec.score : 1.0f;
        var art = (rec.artPct >= 0.0f && rec.artPct <= 100.0f) ? rec.artPct : 0.0f;
        var quality = (art > 5.0f) ? HrvModels.QUALITY_FAIR : HrvModels.QUALITY_GOOD;

        var summary = {
            "rmssd" => rec.rmssd,
            "ln_rmssd" => lnVal,
            "rhr" => (rec.rhr >= 0.0f && rec.rhr <= 250.0f) ? rec.rhr : 0.0f,
            "sdnn" => (rec.sdnn >= 0.0f && rec.sdnn <= 2000.0f) ? rec.sdnn : 0.0f,
            "pnn50" => (rec.pnn50 >= 0.0f && rec.pnn50 <= 100.0f) ? rec.pnn50 : 0.0f,
            "art_pct" => art,
            "score" => score,
            "quality" => quality
        } as Dictionary<String, Object>;
        if (rec.ortho) {
            if (rec.sRmssd >= 0.0f && rec.sRmssd <= 2000.0f) { summary.put("stand_rmssd", rec.sRmssd); }
            if (rec.sHr >= 0.0f && rec.sHr <= 250.0f) { summary.put("stand_hr", rec.sHr); }
            if (rec.pHr >= 0 && rec.pHr <= 250) { summary.put("peak_hr", rec.pHr); }
            if (rec.dHr >= -100.0f && rec.dHr <= 150.0f) { summary.put("delta_hr", rec.dHr); }
        }

        var checkin = {} as Dictionary<String, Number>;
        if (rec.sleep >= 1 && rec.sleep <= 5) { checkin.put("sleep", rec.sleep); }
        if (rec.fatigue >= 1 && rec.fatigue <= 5) { checkin.put("fatigue", rec.fatigue); }
        if (rec.soreness >= 1 && rec.soreness <= 5) { checkin.put("soreness", rec.soreness); }
        if (rec.stress >= 1 && rec.stress <= 5) { checkin.put("stress", rec.stress); }
        if (rec.cond >= 1 && rec.cond <= 5) { checkin.put("cond", rec.cond); }

        var tags = (rec.tags >= 0 && rec.tags <= 511) ? rec.tags : 0;
        var advice = (rec.advice >= 0 && rec.advice <= 3) ? rec.advice : 0;

        var payload = {
            "started_at" => rec.ts,
            "local_date" => rec.date,
            "tz_offset_min" => cfg.get("tz_offset_min") as Number,
            "protocol" => rec.ortho ? 1 : 0,
            "app_version" => CLIENT_REV,
            "config" => {
                "duration_sec" => dur,
                "ortho_phase_sec" => cfg.get("ortho_phase_sec") as Number,
                "warmup_sec" => cfg.get("warmup_sec") as Number,
                "artifact_threshold_pct" => cfg.get("artifact_threshold_pct") as Number,
                "guided_breathing" => cfg.get("guided_breathing") as Boolean,
                "readiness_metric" => cfg.get("readiness_metric") as Number,
                "sensor" => sensor
            },
            "summary" => summary,
            "checkin" => checkin,
            "tags" => tags,
            "advice" => advice
        } as Dictionary<String, Object>;
        addSensorModel(payload, rec);
        if (rec.customFields != null && rec.customFields.size() > 0) {
            payload.put("custom_fields", rec.customFields as Object);
        }
        return payload as Dictionary;
    }

    // Builds a summary-only payload from a local HistoryStore DailyRecord for
    // POST /v1/device/history/backfill (no raw RR).
    function buildSummaryPayload(rec as HrvModels.DailyRecord) as Dictionary {
        return buildSummaryPayloadWithConfig(rec, readSummaryConfig());
    }

    function uploadSensor(src as String) as String {
        // Old history may contain arbitrary text. Never send a device name.
        return HrvModels.fitSensorSourceCode(src) != 0
            || src.equals(HrvModels.SRC_RESTORED) ? src : "";
    }

    function addSensorModel(
        payload as Dictionary<String, Object>,
        rec as HrvModels.DailyRecord
    ) as Void {
        var code = HrvModels.sensorModelCode(rec.src, rec.sensorModel);
        if (code != null) {
            var config = payload["config"] as Dictionary;
            config.put("sensor_code", code);
        }
    }

    function flush() as Void {
        startBackfill();
        if (!isLinked()) {
            return;
        }
        var bf = _backfill;
        if (bf != null) {
            bf.resume();
        }
        // A probe that fails is tried again at the next flush (CloudRestore
        // resets `_probed`). Probe once per launch when the outbox is empty so
        // check-in config edits arrive before the next morning reading, or
        // immediately whenever either skip store has never been fetched.
        if (!_probed && _restore == null && _backfill == null && isLinked()) {
            var missingSkip = false;
            try {
                missingSkip = (Storage.getValue(AppConfig.INTERVALS_SKIP_STORE) == null
                    || Storage.getValue(AppConfig.CUSTOM_SKIP_STORE) == null);
            } catch (ex) {
            }
            if (readOutbox().size() == 0 || missingSkip) {
                _probed = true;
                restore(null, true);
            }
        }
        var s = _sync;
        if (s == null || !s.isCurrent()) {
            if (s != null) {
                s.cancelRetry();
            }
            s = new CloudSync();
            _sync = s;
        }
        s.flush();
    }

    function manualSync(item as WatchUi.MenuItem?) as Void {
        if (!isLinked()) {
            _syncItem = null;
            if (item != null) {
                item.setSubLabel(Application.loadResource(Rez.Strings.MenuSyncFail) as String);
                WatchUi.requestUpdate();
            }
            return;
        }
        _forbidden = false;
        setPlanLimit(false);
        startBackfill();
        var bf = _backfill;
        var s = _sync;
        if (s == null || !s.isCurrent()) {
            if (s != null) {
                s.cancelRetry();
            }
            s = new CloudSync();
            _sync = s;
        }
        if (s.isInFlight() || (bf != null && bf.isInFlight())) {
            if (item != null) {
                _syncItem = item;
                refreshSyncItem();
                WatchUi.requestUpdate();
            }
            return;
        }
        var hasOutbox = readOutbox().size() > 0;
        var hasBackfill = isBackfillActive();
        if (!hasOutbox && !hasBackfill) {
            _syncItem = null;
            flush();
            if (System.getDeviceSettings().phoneConnected && _restore == null) {
                restore(null, true);
            }
            if (item != null) {
                item.setSubLabel(Application.loadResource(Rez.Strings.MenuSyncNone) as String);
                WatchUi.requestUpdate();
            }
            return;
        }
        if (!System.getDeviceSettings().phoneConnected) {
            _syncItem = null;
            if (hasOutbox) {
                s.flush();
            }
            if (item != null) {
                item.setSubLabel(Application.loadResource(Rez.Strings.CloudPhoneOffline) as String);
                WatchUi.requestUpdate();
            }
            return;
        }
        _syncItem = item;
        if (hasBackfill && bf != null) {
            refreshSyncItem();
            bf.forceResume();
        }
        if (hasOutbox) {
            s.flush();
        }
        WatchUi.requestUpdate();
    }

    function finishSyncItem(resId as Lang.ResourceId) as Void {
        var item = _syncItem;
        _syncItem = null;
        if (item != null) {
            item.setSubLabel(Application.loadResource(resId) as String);
            WatchUi.requestUpdate();
        }
    }

    function refreshSyncItem() as Void {
        var item = _syncItem;
        if (item != null) {
            item.setSubLabel(syncMenuLabel());
        }
    }

    // --- Settings menu ---

    function syncMenuLabel() as String {
        var pending = readOutbox().size();
        if (hasOutboxOverflow()) {
            return uiText(Rez.Strings.CloudOutboxOverflow)
                + " (" + pending.toString() + "/" + MAX_OUTBOX.toString() + ")";
        }
        if (hasPlanLimit()) {
            return uiText(Rez.Strings.CloudPlanLimit);
        }
        if (_forbidden) {
            return uiText(Rez.Strings.MenuSyncFail);
        }
        if (pending > 0) {
            return pending.toString() + " " + uiText(Rez.Strings.CloudPending);
        }
        if (isBackfillActive()) {
            return uiText(Rez.Strings.CloudBackfill);
        }
        return uiText(Rez.Strings.MenuSyncNone);
    }

    function menuLabel() as String {
        if (baseUrl().length() == 0) {
            return uiText(Rez.Strings.CloudNoServer);
        }
        if (!isLinked()) {
            return uiText(Rez.Strings.CloudNotLinked);
        }
        return uiText(Rez.Strings.CloudLinked);
    }

    // "Yes" in the unlink confirmation (ConfirmActionDelegate ignores a "Yes"
    // that is the second half of the double press that opened it).
    function unlinkConfirmed() as Void {
        var item = _unlinkItem;
        _unlinkItem = null;
        clearToken();
        if (item != null) {
            item.setSubLabel(menuLabel());
        }
        syncMenuRows();
        WatchUi.requestUpdate();
    }

    function onMenuSelect(item as WatchUi.MenuItem) as Void {
        if (item.getId() == :cloud_diagnostic) {
            if (isLinked()) {
                var view = new MeasureView();
                view.enableDiagnostic();
                WatchUi.pushView(view, new MeasureDelegate(view), WatchUi.SLIDE_LEFT);
            }
            return;
        }
        if (baseUrl().length() == 0) {
            return;
        }
        if (isLinked()) {
            _unlinkItem = item;
            WatchUi.pushView(
                new WatchUi.Confirmation(
                    Application.loadResource(Rez.Strings.CloudUnlinkConfirm) as String
                ),
                new ConfirmActionDelegate(new Lang.Method(Cloud, :unlinkConfirmed)),
                WatchUi.SLIDE_LEFT
            );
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
    private var _failed as Boolean = false;
    private var _retries as Number = 0;
    private var _timer as Timer.Timer? = null;
    private var _token as String;
    private var _base as String;

    public function initialize() {
        _token = Cloud.getToken();
        _base = Cloud.baseUrl();
    }

    public function isCurrent() as Boolean {
        return Cloud._sync == self && _token.length() > 0
            && _token.equals(Cloud.getToken()) && _base.equals(Cloud.baseUrl());
    }

    public function isInFlight() as Boolean {
        return _inFlight;
    }

    public function hasFailed() as Boolean {
        return _failed;
    }

    public function cancelRetry() as Void {
        var t = _timer;
        if (t != null) {
            t.stop();
            _timer = null;
        }
    }

    // Entry point for the screens. The retry timer calls `send` instead, so
    // its attempts count against MAX_RETRIES and a fresh request starts over.
    public function flush() as Void {
        _retries = 0;
        _failed = false;
        cancelRetry();
        send();
    }

    protected function send() as Void {
        if (!isCurrent() || _inFlight) {
            return;
        }
        var box = Cloud.readOutbox();
        if (box.size() == 0) {
            return;
        }
        if (!System.getDeviceSettings().phoneConnected) {
            Cloud.finishSyncItem(Rez.Strings.CloudPhoneOffline);
            scheduleRetry();
            return;
        }
        var options = {
            :method => Communications.HTTP_REQUEST_METHOD_POST,
            :headers => {
                "Authorization" => "Bearer " + _token,
                "Content-Type" => Communications.REQUEST_CONTENT_TYPE_JSON
            },
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        };
        _inFlight = true;
        try {
            Communications.makeWebRequest(
                _base + "/v1/measurements", box[0] as Dictionary, options, method(:onUploadResponse)
            );
        } catch (ex) {
            _inFlight = false;
            Cloud.finishSyncItem(Rez.Strings.MenuSyncFail);
            scheduleRetry();
        }
    }

    // A failed attempt (no phone, no signal, a 5xx) used to wait for the next
    // summary screen. Try again while the app is open, a few times.
    private function scheduleRetry() as Void {
        if (_timer != null) {
            return;
        }
        if (_retries >= MAX_RETRIES) {
            _failed = true;
            Cloud.finishSyncItem(Rez.Strings.MenuSyncFail);
            WatchUi.requestUpdate();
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
        if (!isCurrent()) {
            return;
        }
        // A reply that lands after unlinking belongs to the old account.
        if ((responseCode == 200 || responseCode == 201) && Cloud.isLinked()) {
            Cloud._forbidden = false;
            Cloud.setPlanLimit(false);
            Cloud.saveSkip(data);
            Cloud.saveCheckinConfig(data);
            Cloud._probed = true;
        }
        if (responseCode == 422) {
            var box = Cloud.readOutbox();
            if (box.size() > 0 && box[0] instanceof Dictionary) {
                var head = box[0] as Dictionary;
                if (head.hasKey("custom_fields")) {
                    head.remove("custom_fields");
                    if (Cloud.writeOutbox(box)) {
                        _failed = false;
                        send();
                        return;
                    }
                    Cloud.finishSyncItem(Rez.Strings.MenuSyncFail);
                    scheduleRetry();
                    return;
                }
            }
        }
        if (responseCode == 200 || responseCode == 201 || responseCode == 422) {
            // 422 means the server will never accept this payload: drop it
            // rather than retry it forever and block the readings behind it.
            _failed = false;
            if (!Cloud.dropOldest()) {
                Cloud.finishSyncItem(Rez.Strings.MenuSyncFail);
                scheduleRetry();
                return;
            }
            if (responseCode == 422) {
                Cloud.finishSyncItem(Rez.Strings.MenuSyncFail);
            }
            if (Cloud.readOutbox().size() == 0) {
                if (Cloud.isBackfillActive()) {
                    Cloud.refreshSyncItem();
                } else {
                    Cloud.finishSyncItem(Rez.Strings.MenuSyncOk);
                }
                Cloud.refreshCloudItem();
                WatchUi.requestUpdate();
            } else {
                Cloud.refreshSyncItem();
                Cloud.refreshCloudItem();
                WatchUi.requestUpdate();
                flush();
            }
        } else if (responseCode == 401) {
            _failed = false;
            cancelRetry();
            Cloud.finishSyncItem(Rez.Strings.MenuSyncFail);
            Cloud.clearToken();
            WatchUi.requestUpdate();
        } else if (responseCode == 402) {
            _failed = false;
            cancelRetry();
            Cloud._forbidden = false;
            Cloud.setPlanLimit(true);
            Cloud.finishSyncItem(Rez.Strings.CloudPlanLimit);
            Cloud.refreshCloudItem();
            WatchUi.requestUpdate();
        } else if (responseCode == 403) {
            cancelRetry();
            Cloud.setPlanLimit(false);
            Cloud._forbidden = true;
            Cloud.finishSyncItem(Rez.Strings.MenuSyncFail);
            Cloud.refreshCloudItem();
            WatchUi.requestUpdate();
        } else {
            Cloud.finishSyncItem(Rez.Strings.MenuSyncFail);
            scheduleRetry();
        }
    }
}

// The portal's history for this watch (`GET /v1/device/history`): the latest
// reading of each day, imports included, in 15-day pages back to the 75 days
// the watch keeps. A day the watch already holds keeps its own reading
// (HistoryStore.mergeImportedRecords).
(:cloud)
class CloudRestore {
    const CHUNK_DAYS = 15;
    const CHUNKS = 5;

    private var _cb as Method?;
    private var _probe as Boolean;
    private var _chunks as Number;
    private var _days as Number;
    private var _idx as Number = 0;
    private var _added as Number = 0;
    private var _baseTs as Number;
    private var _token as String;
    private var _base as String;

    public function initialize(cb as Method?, probe as Boolean) {
        _token = Cloud.getToken();
        _base = Cloud.baseUrl();
        _cb = cb;
        _probe = probe;
        _chunks = probe ? 1 : CHUNKS;
        _days = probe ? 1 : CHUNK_DAYS;
        _baseTs = noonOf(Time.now());
    }

    // Local noon of the moment's day: pages step back in whole days of
    // 86400 s, and a DST change of an hour then never crosses midnight.
    static function noonOf(m as Time.Moment) as Number {
        var info = Gregorian.info(m, Time.FORMAT_SHORT);
        return m.value() + (12 - (info.hour as Number)) * 3600
            - (info.min as Number) * 60 - (info.sec as Number);
    }

    // Takes over reporting for a request made while this restore runs. A
    // probe reads only today, so it cannot stand in for a full restore.
    function follow(cb as Method) as Boolean {
        if (_probe) {
            return false;
        }
        _cb = cb;
        return true;
    }

    public function start() as Void {
        if (!fetch()) {
            finish(false);
        }
    }

    private function fetch() as Boolean {
        if (!isCurrent() || !System.getDeviceSettings().phoneConnected) {
            return false;
        }
        var until = HistoryStore.formatDateKey(new Time.Moment(_baseTs - _idx * _days * 86400));
        var options = {
            :method => Communications.HTTP_REQUEST_METHOD_GET,
            :headers => {
                "Authorization" => "Bearer " + _token
            },
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        };
        try {
            Communications.makeWebRequest(
                _base + "/v1/device/history?until=" + until + "&days=" + _days.toString(),
                null, options, method(:onResponse)
            );
            return true;
        } catch (ex) {
            return false;
        }
    }

    private function isCurrent() as Boolean {
        return Cloud._restore == self && _token.length() > 0
            && _token.equals(Cloud.getToken()) && _base.equals(Cloud.baseUrl());
    }

    public function onResponse(responseCode as Number, data as Dictionary or String or Null) as Void {
        if (Cloud._restore != self) {
            return;
        }
        if (!isCurrent()) {
            finish(false);
            return;
        }
        if (responseCode == 401) {
            var cb = _cb;
            _cb = null;
            Cloud.clearToken();
            if (cb != null) {
                cb.invoke(true, false, _added, _idx, _chunks);
            }
            return;
        }
        if (responseCode != 200 || !(data instanceof Dictionary) || !Cloud.isLinked()) {
            finish(false);
            return;
        }
        Cloud.saveSkip(data);
        Cloud.saveCheckinConfig(data);
        var days = (data as Dictionary).get("days");
        data = null;
        if (days instanceof Array) {
            var recs = parseDays(days as Array);
            days = null;
            if (recs.size() > 0) {
                var added = HistoryStore.mergeImportedRecords(recs);
                if (added < 0) {
                    finish(false);
                    return;
                }
                _added += added;
            }
        }
        _idx += 1;
        if (_idx >= _chunks) {
            finish(true);
            return;
        }
        var cb = _cb;
        if (cb != null) {
            cb.invoke(false, true, _added, _idx, _chunks);
        }
        if (Cloud._restore == self && !fetch()) {
            finish(false);
        }
    }

    // Restored days count as synced: the watch never sends them to
    // Intervals.icu, where an import would come back as a TrueHRV reading.
    function parseDays(days as Array) as Array<HrvModels.DailyRecord> {
        var out = [] as Array<HrvModels.DailyRecord>;
        for (var i = 0; i < days.size(); i++) {
            var d = days[i];
            if (d instanceof Dictionary) {
                var rec = HrvModels.DailyRecord.fromDict(d as Dictionary<Object, Object?>);
                if (rec.date.length() != 10 || rec.ts <= 0 || rec.rmssd <= 0.0f) {
                    continue;
                }
                if (rec.lnRmssd <= 0.0f) {
                    rec.lnRmssd = Math.ln(rec.rmssd).toFloat();
                }
                rec.markRestored();
                rec.advice = HrvModels.ADVICE_BUILDING;
                out.add(rec);
            }
        }
        return out;
    }

    private function finish(ok as Boolean) as Void {
        var cb = _cb;
        _cb = null;
        Cloud._restore = null;
        if (_probe && !ok) {
            Cloud._probed = false;
        }
        if (_added > 0) {
            WatchUi.requestUpdate();
        }
        if (cb != null) {
            cb.invoke(true, ok, _added, _idx, _chunks);
        }
    }
}

// The cursor is saved only after acknowledgement. If the reply is lost,
// the server skips dates already imported when the batch is retried.
(:cloud)
class CloudBackfill {
    const CHUNK_DAYS = 15;
    const MAX_DAYS = 75;
    const RETRY_MS = 60000;

    private var _pending as Array;
    private var _end as Number = 0;
    private var _inFlight as Boolean = false;
    private var _timer as Timer.Timer? = null;
    var _singleDay as Boolean = false;
    var _stripCustom as Boolean = false;
    var _sentCustom as Boolean = false;
    var _records as Array<HrvModels.DailyRecord>? = null;

    public function initialize(pending as Array) {
        _pending = pending;
    }

    public function isCurrent() as Boolean {
        return Cloud._backfill == self && Cloud.getToken().equals(_pending[0])
            && Cloud.baseUrl().equals(_pending[1]);
    }

    public function isInFlight() as Boolean {
        return _inFlight;
    }

    public function hasPendingRetry() as Boolean {
        return _timer != null;
    }

    public function forceResume() as Void {
        var t = _timer;
        if (t != null) {
            t.stop();
            _timer = null;
        }
        resume();
    }

    public function cancel() as Void {
        _records = null;
        _stripCustom = false;
        _sentCustom = false;
        var t = _timer;
        if (t != null) {
            t.stop();
            _timer = null;
        }
    }

    private function retry() as Void {
        _records = null;
        var t = new Timer.Timer();
        _timer = t;
        t.start(method(:onRetry), RETRY_MS, false);
    }

    public function onRetry() as Void {
        _timer = null;
        resume();
    }

    public function resume() as Void {
        if (!isCurrent()) {
            _records = null;
            return;
        }
        if (_inFlight || _timer != null || Cloud.hasPlanLimit() || Cloud._forbidden) {
            return;
        }
        if (!System.getDeviceSettings().phoneConnected) {
            Cloud.finishSyncItem(Rez.Strings.CloudPhoneOffline);
            retry();
            return;
        }
        var days = nextDays();
        if (days.size() == 0) {
            _records = null;
            try {
                Storage.deleteValue(Cloud.BACKFILL_KEY);
            } catch (ex) {
                Cloud.finishSyncItem(Rez.Strings.MenuSyncFail);
                retry();
                return;
            }
            Cloud._backfill = null;
            if (Cloud.readOutbox().size() == 0) {
                Cloud.finishSyncItem(Rez.Strings.MenuSyncOk);
            } else {
                Cloud.refreshSyncItem();
            }
            Cloud.refreshCloudItem();
            WatchUi.requestUpdate();
            Cloud.restore(null, false);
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
                Cloud.baseUrl() + "/v1/device/history/backfill",
                { "days" => days }, options, method(:onResponse)
            );
        } catch (ex) {
            _inFlight = false;
            Cloud.finishSyncItem(Rez.Strings.MenuSyncFail);
            retry();
        }
    }

    function nextDays() as Array<Dictionary> {
        var cursor = _pending[3] as Number;
        var eligible = _records;
        if (eligible == null) {
            var upper = _pending[2] as Number;
            var lower = upper - MAX_DAYS * 86400;
            var cutoff = Storage.getValue(Cloud.HISTORY_CUTOFF_KEY);
            if (cutoff instanceof Number && cutoff > lower) {
                lower = cutoff;
            }
            var records = HistoryStore.loadAll();
            HistoryStore.sortByTimestamp(records);
            eligible = [] as Array<HrvModels.DailyRecord>;
            var dates = {} as Dictionary<String, Boolean>;
            // Keep at most one reading per date, favoring the latest timestamp.
            for (var i = records.size() - 1; i >= 0 && eligible.size() < MAX_DAYS; i--) {
                var rec = records[i];
                if (rec.ts <= lower || rec.ts > upper || rec.ts <= cursor
                        || rec.restored || rec.src.equals(HrvModels.SRC_RESTORED)
                        || rec.date.length() != 10 || dates.hasKey(rec.date)
                        || rec.rmssd <= 0.0f || rec.rmssd > 2000.0f) {
                    continue;
                }
                eligible.add(rec);
                dates.put(rec.date, true);
            }
            _records = eligible;
        }
        var days = [] as Array<Dictionary>;
        var limit = _singleDay ? 1 : CHUNK_DAYS;
        var cfg = null as Dictionary<String, Object>?;
        _end = cursor;
        _sentCustom = false;
        for (var i = eligible.size() - 1; i >= 0 && days.size() < limit; i--) {
            var rec = eligible[i];
            if (rec.ts <= cursor) {
                continue;
            }
            if (cfg == null) {
                cfg = Cloud.readSummaryConfig();
            }
            var payload = Cloud.buildSummaryPayloadWithConfig(rec, cfg);
            if (payload.hasKey("custom_fields")) {
                if (_stripCustom) {
                    payload.remove("custom_fields");
                } else {
                    _sentCustom = true;
                }
            }
            days.add(payload);
            _end = rec.ts;
        }
        return days;
    }

    private function advance() as Void {
        var cursor = _pending[3];
        _pending[3] = _end;
        try {
            Storage.setValue(Cloud.BACKFILL_KEY, _pending);
        } catch (ex) {
            _pending[3] = cursor;
            Cloud.finishSyncItem(Rez.Strings.MenuSyncFail);
            retry();
            return;
        }
        var records = _records;
        if (records != null) {
            var keep = records.size();
            while (keep > 0 && records[keep - 1].ts <= _end) {
                keep -= 1;
            }
            _records = records.slice(0, keep);
        }
        _singleDay = false;
        _stripCustom = false;
        _sentCustom = false;
        Cloud.refreshSyncItem();
        resume();
    }

    public function onResponse(responseCode as Number, data as Dictionary or String or Null) as Void {
        _inFlight = false;
        if (!isCurrent()) {
            _records = null;
            return;
        }
        if (responseCode == 401) {
            _records = null;
            Cloud.finishSyncItem(Rez.Strings.MenuSyncFail);
            Cloud.clearToken();
        } else if (responseCode == 402) {
            _records = null;
            Cloud._forbidden = false;
            Cloud.setPlanLimit(true);
            Cloud.finishSyncItem(Rez.Strings.CloudPlanLimit);
        } else if (responseCode == 403) {
            _records = null;
            Cloud.setPlanLimit(false);
            Cloud._forbidden = true;
            Cloud.finishSyncItem(Rez.Strings.MenuSyncFail);
        } else if (responseCode == 200) {
            Cloud.setPlanLimit(false);
            Cloud._forbidden = false;
            Cloud.saveSkip(data);
            Cloud.saveCheckinConfig(data);
            Cloud._probed = true;
            advance();
        } else if (responseCode == 422) {
            if (_singleDay && _sentCustom && !_stripCustom) {
                _stripCustom = true;
                resume();
            } else if (_singleDay) {
                advance();
            } else {
                _singleDay = true;
                resume();
            }
        } else {
            // Connect IQ supplies no Retry-After header to this callback.
            // Wait out the backend's one-minute window, also when offline.
            Cloud.finishSyncItem(Rez.Strings.MenuSyncFail);
            retry();
        }
        Cloud.refreshCloudItem();
        WatchUi.requestUpdate();
    }
}
