import Toybox.Application;
import Toybox.Application.Properties;
import Toybox.Application.Storage;
import Toybox.Lang;

module AppConfig {
    const KEY_PREF_ANT_ID = "pref_ant_id";
    const KEY_PREF_BLE_NAME = "pref_ble_name";

    // Built-in Intervals.icu fields the user keeps their own reading in (the
    // cloud's field mapping, true-hrv-cloud#14), saved by the cloud client as
    // these bits. IntervalsSync never writes them nor reads them back as
    // TrueHRV's; with SKIP_HRV it writes nothing at all, as the cloud does.
    const INTERVALS_SKIP_STORE = "intervals_skip_v1";
    const SKIP_HRV = 1;
    const SKIP_RHR = 2;
    const SKIP_SDNN = 4;

    // Built-in question bitmask & cloud-pushed check-in config (Issue #17).
    const CHECKIN_CONFIG_STORE = "checkin_cfg_v1";
    const CUSTOM_SKIP_STORE = "custom_skip_v1";
    const ASK_SLEEP = 1;
    const ASK_FATIGUE = 2;
    const ASK_SORENESS = 4;
    const ASK_STRESS = 8;
    const ASK_COND = 16;
    const ASK_ALL = 31;
    const RESERVED_CODES = "|id|date|created|updated|comments|locked|ctl|atl|ramprate|ctlload|atlload|sportinfo|weight|tempweight|temprestinghr|restinghr|hrv|hrvsdnn|truehrvrmssd|truehrvsdnn|truehrvrhr|readiness|sleepsecs|sleepscore|sleepquality|avgsleepinghr|soreness|fatigue|stress|mood|motivation|injury|spo2|systolic|diastolic|hydration|hydrationvolume|baevskysi|bloodglucose|lactate|bodyfat|abdomen|vo2max|steps|respiration|kcalconsumed|menstrualphase|menstrualphasepredicted|";

    // The readiness metric the stored advice was last scored with
    // (HistoryStore.refreshForMetric).
    const SCORED_METRIC_STORE = "scored_metric_v1";
    // Set while a metric re-score runs; still set at start-up means that run
    // died (see HistoryStore.refreshForMetric).
    const RESCORE_RUNNING_STORE = "rescore_running_v1";

    function intervalsSkip() as Number {
        try {
            var v = Storage.getValue(INTERVALS_SKIP_STORE);
            if (v instanceof Number) {
                return v as Number;
            }
        } catch (ex) {
        }
        return 0;
    }

    function getNumberProp(key as String, defaultVal as Number) as Number {
        try {
            var v = Properties.getValue(key);
            if (v instanceof Number) {
                return v as Number;
            }
            if (v instanceof Float) {
                return (v as Float).toNumber();
            }
        } catch (ex) {
        }
        return defaultVal;
    }

    function getBooleanProp(key as String, defaultVal as Boolean) as Boolean {
        try {
            var v = Properties.getValue(key);
            if (v instanceof Boolean) {
                return v as Boolean;
            }
        } catch (ex) {
        }
        return defaultVal;
    }

    function getStringProp(key as String, defaultVal as String) as String {
        try {
            var v = Properties.getValue(key);
            if (v instanceof String) {
                return v as String;
            }
        } catch (ex) {
        }
        return defaultVal;
    }

    function setProp(key as String, value as Properties.ValueType) as Void {
        try {
            Properties.setValue(key, value);
        } catch (ex) {
        }
    }

    function getProtocolType() as Number {
        return getNumberProp("protocolType", 0);
    }

    function getOrthoPhaseSec() as Number {
        return getNumberProp("orthoPhaseSec", 120);
    }

    function getMeasureDurationSec() as Number {
        return getNumberProp("measureDurationSec", 60);
    }

    function getWarmupSec() as Number {
        return getNumberProp("warmupSec", 10);
    }

    function getSensorMode() as Number {
        return getNumberProp("sensorMode", 0);
    }

    function getArtifactThresholdPct() as Number {
        return getNumberProp("artifactThresholdPct", 20);
    }

    function getReadinessMetric() as Number {
        var m = getNumberProp("readinessMetric", HrvModels.METRIC_LN_RMSSD);
        return (m == HrvModels.METRIC_NORMALISED) ? m : HrvModels.METRIC_LN_RMSSD;
    }

    function isGuidedBreathing() as Boolean {
        return getBooleanProp("guidedBreathing", false);
    }

    function isSaveFitActivity() as Boolean {
        return getBooleanProp("saveFitActivity", true);
    }

    function isOpticalCompareEnabled() as Boolean {
        return getBooleanProp("recordOpticalCompare", true);
    }

    function isWatchCheckinEnabled() as Boolean {
        return getBooleanProp("watchCheckin", true);
    }

    function isIntervalsEnabled() as Boolean {
        return getBooleanProp("intervalsEnabled", false);
    }

    function getIntervalsAthleteId() as String {
        var id = getStringProp("intervalsAthleteId", "0");
        return (id.length() == 0) ? "0" : id;
    }

    function getIntervalsApiKey() as String {
        return getStringProp("intervalsApiKey", "");
    }

    function getPreferredAntId() as Number {
        try {
            var v = Storage.getValue(KEY_PREF_ANT_ID);
            if (v instanceof Number) {
                return v as Number;
            }
        } catch (ex) {
        }
        return 0;
    }

    // The two setters write only when the value is valid and changed (Storage is flash).
    function setPreferredAntId(deviceId as Number) as Void {
        if (deviceId > 0 && deviceId != getPreferredAntId()) {
            try {
                Storage.setValue(KEY_PREF_ANT_ID, deviceId);
            } catch (ex) {
            }
        }
    }

    function getPreferredBleName() as String {
        try {
            var v = Storage.getValue(KEY_PREF_BLE_NAME);
            if (v instanceof String) {
                return v as String;
            }
        } catch (ex) {
        }
        return "";
    }

    function setPreferredBleName(name as String) as Void {
        if (name.length() > 0 && !name.equals("BLE HRM") && !name.equals(getPreferredBleName())) {
            try {
                Storage.setValue(KEY_PREF_BLE_NAME, name);
            } catch (ex) {
            }
        }
    }

    function clearPreferredBleName() as Void {
        try {
            Storage.deleteValue(KEY_PREF_BLE_NAME);
        } catch (ex) {
        }
    }

    function clearPreferredSensors() as Void {
        try {
            Storage.deleteValue(KEY_PREF_ANT_ID);
            Storage.deleteValue(KEY_PREF_BLE_NAME);
        } catch (ex) {
        }
    }

    function isValidCustomCode(code as String) as Boolean {
        var ch = code.toCharArray();
        var n = ch.size();
        if (n == 0 || n > 64) { return false; }
        for (var i = 0; i < n; i++) {
            var c = ch[i].toNumber();
            if (!((c >= 65 && c <= 90) || (c >= 97 && c <= 122)
                    || (i > 0 && ((c >= 48 && c <= 57) || c == 95)))) {
                return false;
            }
        }
        return RESERVED_CODES.find("|" + code.toLower() + "|") == null;
    }

    function addUniqueOption(out as Array, lbl as String, val as Object) as Void {
        if (lbl.length() > 24) { lbl = lbl.substring(0, 24) as String; }
        var low = lbl.toLower();
        for (var j = 0; j < out.size(); j++) {
            var o = out[j] as Array;
            if ((o[0] as String).toLower().equals(low) || o[1].equals(val)) { return; }
        }
        out.add([lbl, val] as Array<Object>);
    }

    function parseSlotOptions(raw as String) as Array {
        var out = [] as Array;
        var rest = raw + ",";
        while (rest.length() > 0 && out.size() < 8) {
            var c = rest.find(",") as Number;
            var tok = IntervalsNotes.trimText((c == 0) ? "" : (rest.substring(0, c) as String));
            rest = (c + 1 < rest.length()) ? (rest.substring(c + 1, rest.length()) as String) : "";
            if (tok.length() == 0) { continue; }
            var eq = tok.find("=");
            var lbl = (eq == null) ? tok : ((eq == 0) ? "" : IntervalsNotes.trimText(tok.substring(0, eq) as String));
            var valStr = (eq == null) ? tok : ((eq + 1 >= tok.length()) ? "" : IntervalsNotes.trimText(tok.substring(eq + 1, tok.length()) as String));
            if (lbl.length() == 0 || valStr.length() == 0) { continue; }
            var ch = valStr.toCharArray();
            var n = ch.size();
            var i = (ch[0] == '-') ? 1 : 0;
            var dots = 0;
            var digs = 0;
            while (i < n) {
                var cc = ch[i].toNumber();
                if (cc >= 48 && cc <= 57) { digs += 1; }
                else if (cc == 46 && dots == 0) { dots = 1; }
                else { digs = 0; break; }
                i += 1;
            }
            var val = ((n > 48) ? (valStr.substring(0, 48) as String) : valStr) as Object;
            if (digs > 0) {
                var pv = (dots == 0 && digs <= 7) ? (valStr.toNumber() as Object?) : ((dots == 1 && digs <= 12) ? (valStr.toFloat() as Object?) : null);
                if (pv != null && (pv as Numeric).toFloat().abs() <= 1000000.0f) { val = pv; }
            }
            addUniqueOption(out, lbl, val);
        }
        return (out.size() >= 2) ? out : ([] as Array);
    }

    (:cloud)
    function sanitizeOptionValue(ov as Object?) as Object? {
        if ((ov instanceof Number || ov instanceof Float) && (ov as Numeric).toFloat().abs() <= 1000000.0f) {
            return ov;
        }
        if (ov instanceof String) {
            var sv = IntervalsNotes.trimText(ov as String);
            if (sv.length() > 48) { sv = sv.substring(0, 48) as String; }
            if (sv.length() > 0) { return sv; }
        }
        return null;
    }

    (:cloud)
    function sanitizeCustomSlots(rawSlots as Object?) as Array {
        var out = [] as Array;
        if (!(rawSlots instanceof Array)) { return out; }
        var arr = rawSlots as Array;
        var seen = "|";
        for (var i = 0; i < arr.size() && out.size() < 3; i++) {
            var s = arr[i];
            if (!(s instanceof Array) || (s as Array).size() < 3) { continue; }
            var sa = s as Array;
            if (!(sa[0] instanceof String) || !(sa[2] instanceof Array)) { continue; }
            var code = IntervalsNotes.trimText(sa[0] as String);
            var tag = "|" + code.toLower() + "|";
            if (!isValidCustomCode(code) || seen.find(tag) != null) { continue; }
            var rawOpts = sa[2] as Array;
            var opts = [] as Array;
            for (var j = 0; j < rawOpts.size() && opts.size() < 8; j++) {
                var o = rawOpts[j];
                if (!(o instanceof Array) || (o as Array).size() < 2 || !((o as Array)[0] instanceof String)) { continue; }
                var oa = o as Array;
                var oLbl = IntervalsNotes.trimText(oa[0] as String);
                if (oLbl.length() == 0) { continue; }
                var cv = sanitizeOptionValue(oa[1]);
                if (cv != null) { addUniqueOption(opts, oLbl, cv); }
            }
            if (opts.size() < 2) { continue; }
            var label = (sa[1] instanceof String) ? IntervalsNotes.trimText(sa[1] as String) : "";
            if (label.length() == 0) { label = code; }
            if (label.length() > 24) { label = label.substring(0, 24) as String; }
            var offset = 0;
            if (sa.size() >= 4 && (sa[3] instanceof Number) && (sa[3] as Number) == 1) {
                offset = 1;
            }
            seen += tag;
            out.add([code, label, opts, offset] as Array<Object>);
        }
        return out;
    }

    (:cloud)
    function sanitizeCustomToggles(rawToggles as Object?, usedSlots as Array?) as Array {
        var out = [] as Array;
        if (!(rawToggles instanceof Array)) { return out; }
        var seen = "|";
        if (usedSlots != null) {
            for (var k = 0; k < usedSlots.size(); k++) {
                var us = usedSlots[k];
                if (us instanceof Array && (us as Array).size() > 0 && ((us as Array)[0] instanceof String)) {
                    seen += ((us as Array)[0] as String).toLower() + "|";
                }
            }
        }
        var arr = rawToggles as Array;
        for (var i = 0; i < arr.size() && out.size() < 6; i++) {
            var t = arr[i];
            if (!(t instanceof Array) || (t as Array).size() < 3) { continue; }
            var ta = t as Array;
            if (!(ta[0] instanceof String)) { continue; }
            var code = IntervalsNotes.trimText(ta[0] as String);
            var tag = "|" + code.toLower() + "|";
            if (!isValidCustomCode(code) || seen.find(tag) != null) { continue; }
            var onVal = sanitizeOptionValue(ta[2]);
            if (onVal == null) { continue; }
            var label = (ta[1] instanceof String) ? IntervalsNotes.trimText(ta[1] as String) : "";
            if (label.length() == 0) { label = code; }
            if (label.length() > 24) { label = label.substring(0, 24) as String; }
            var offset = 0;
            if (ta.size() >= 4 && (ta[3] instanceof Number) && (ta[3] as Number) == 1) {
                offset = 1;
            }
            seen += tag;
            out.add([code, label, onVal, offset] as Array<Object>);
        }
        return out;
    }

    (:cloud)
    function readCloudCheckinConfig() as Dictionary? {
        try {
            var v = Storage.getValue(CHECKIN_CONFIG_STORE);
            if (v instanceof Dictionary) { return v as Dictionary; }
        } catch (ex) {
        }
        return null;
    }

    function localAskMask() as Number {
        var keys = ["askSleep", "askFatigue", "askSoreness", "askStress", "askCondition"] as Array<String>;
        var mask = 0;
        for (var i = 0; i < 5; i++) {
            if (getBooleanProp(keys[i], true)) { mask |= (1 << i); }
        }
        return mask;
    }

    (:cloud)
    function isCustomCodeSkipped(code as String) as Boolean {
        try {
            var v = Storage.getValue(CUSTOM_SKIP_STORE);
            if (v instanceof String) {
                return (v as String).find("|" + code.toLower() + "|") != null;
            }
        } catch (ex) {
        }
        return false;
    }

    (:nocloud)
    function isCustomCodeSkipped(code as String) as Boolean {
        return false;
    }

    function localSlots() as Array {
        var out = [] as Array;
        var seen = "|";
        for (var i = 1; i <= 3; i++) {
            var pfx = "customSlot" + i.toString();
            var code = IntervalsNotes.trimText(getStringProp(pfx + "Code", ""));
            var tag = "|" + code.toLower() + "|";
            if (!isValidCustomCode(code) || isCustomCodeSkipped(code) || seen.find(tag) != null) { continue; }
            var opts = parseSlotOptions(getStringProp(pfx + "Options", ""));
            if (opts.size() < 2) { continue; }
            var label = IntervalsNotes.trimText(getStringProp(pfx + "Label", ""));
            if (label.length() == 0) { label = code; }
            if (label.length() > 24) { label = label.substring(0, 24) as String; }
            var offset = getBooleanProp(pfx + "PrevDay", false) ? 1 : 0;
            seen += tag;
            out.add([code, label, opts, offset] as Array<Object>);
        }
        return out;
    }

    (:cloud)
    function getCheckinAskMask() as Number {
        var cfg = readCloudCheckinConfig();
        if (cfg != null) {
            var a = cfg.get("ask");
            return (a instanceof Number) ? ((a as Number) & ASK_ALL) : ASK_ALL;
        }
        return localAskMask();
    }

    (:nocloud)
    function getCheckinAskMask() as Number {
        return localAskMask();
    }

    (:cloud)
    function getCustomSlots() as Array {
        var cfg = readCloudCheckinConfig();
        if (cfg != null) {
            return sanitizeCustomSlots(cfg.get("slots"));
        }
        return localSlots();
    }

    (:nocloud)
    function getCustomSlots() as Array {
        return localSlots();
    }

    (:cloud)
    function getCustomToggles() as Array {
        var cfg = readCloudCheckinConfig();
        if (cfg != null) {
            return sanitizeCustomToggles(cfg.get("toggles"), sanitizeCustomSlots(cfg.get("slots")));
        }
        return [] as Array;
    }

    (:nocloud)
    function getCustomToggles() as Array {
        return [] as Array;
    }
}
