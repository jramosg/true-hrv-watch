import Toybox.Application;
import Toybox.Lang;
import Toybox.Time;

module HrvModels {
    // Test protocols
    const PROTOCOL_MORNING = 0;
    const PROTOCOL_ORTHO = 1;

    // Readiness advice levels
    const ADVICE_BUILDING = 0;
    const ADVICE_GREEN = 1;
    const ADVICE_AMBER = 2;
    const ADVICE_RED = 3;

    // Signal quality levels
    const QUALITY_GOOD = 0;
    const QUALITY_FAIR = 1;
    const QUALITY_POOR = 2;

    // Sensor protocol modes
    const SENSOR_AUTO = 0;
    const SENSOR_ANT = 1;
    const SENSOR_BLE = 2;
    const SENSOR_WATCH = 3;

    // Sensor source identifiers
    const SRC_ANT = "ANT+";
    const SRC_BLE = "BLE";
    const SRC_OPTICAL = "OPT";
    const SRC_WATCH = "WATCH";
    const SRC_RESTORED = "Intervals";

    const FIT_SRC_ANT = 1;
    const FIT_SRC_BLE = 2;
    const FIT_SRC_OPTICAL = 3;
    const FIT_SRC_WATCH = 4;

    // BLE models inferred from the current device name. IDs are used in FIT.
    const MODEL_UNKNOWN = 0;
    const MODEL_POLAR_H10 = 1;
    const MODEL_POLAR_VERITY_SENSE = 2;
    const CODE_POLAR_H10 = "polar_h10";
    const CODE_POLAR_VERITY_SENSE = "polar_verity_sense";

    function fitSensorModel(src as String, model as Number) as Number {
        if (src.equals(SRC_BLE)
                && (model == MODEL_POLAR_H10 || model == MODEL_POLAR_VERITY_SENSE)) {
            return model;
        }
        return MODEL_UNKNOWN;
    }

    function sensorModelCode(src as String, model as Number) as String? {
        var known = fitSensorModel(src, model);
        if (known == MODEL_POLAR_H10) { return CODE_POLAR_H10; }
        if (known == MODEL_POLAR_VERITY_SENSE) { return CODE_POLAR_VERITY_SENSE; }
        return null;
    }

    function sensorModelFromCode(src as String, code as Object?) as Number {
        if (src.equals(SRC_BLE) && code instanceof String) {
            if (code.equals(CODE_POLAR_H10)) { return MODEL_POLAR_H10; }
            if (code.equals(CODE_POLAR_VERITY_SENSE)) { return MODEL_POLAR_VERITY_SENSE; }
        }
        return MODEL_UNKNOWN;
    }

    function isWatchSensorSrc(src as String) as Boolean {
        return src.equals(SRC_OPTICAL) || src.equals(SRC_WATCH);
    }

    function sensorFamily(src as String) as Number {
        if (src.equals(SRC_WATCH)) { return FIT_SRC_WATCH; }
        if (src.equals(SRC_OPTICAL)) { return FIT_SRC_OPTICAL; }
        return 0; // Direct straps and legacy records with no source.
    }

    function fitSensorSourceCode(src as String) as Number {
        if (src.equals(SRC_ANT)) { return FIT_SRC_ANT; }
        if (src.equals(SRC_BLE)) { return FIT_SRC_BLE; }
        if (src.equals(SRC_OPTICAL)) { return FIT_SRC_OPTICAL; }
        if (src.equals(SRC_WATCH)) { return FIT_SRC_WATCH; }
        return 0;
    }

    // Lifestyle tag bitmasks
    const TAG_ALCOHOL = 1;
    const TAG_TRAVEL = 2;
    const TAG_SICK = 4;
    const TAG_HARD_TRAIN = 8;
    const TAG_LATE_MEAL = 16;
    const TAG_CAFFEINE = 32;
    const TAG_INJURY = 64;
    const TAG_CYCLE = 128;
    const TAG_LOW_INTAKE = 256;

    // Readiness metric: the series the advice is decided on
    const METRIC_LN_RMSSD = 0;
    // ln(rMSSD / mean RR): ln(rMSSD) with the heart-rate dependence taken out
    const METRIC_NORMALISED = 1;

    // Display order puts Sick before Travel, unlike their storage bits.
    function tagBits() as Array<Number> {
        return [TAG_ALCOHOL, TAG_SICK, TAG_TRAVEL, TAG_HARD_TRAIN,
            TAG_LATE_MEAL, TAG_CAFFEINE, TAG_INJURY, TAG_CYCLE, TAG_LOW_INTAKE];
    }

    function tagNames() as Array<String> {
        return ["Alcohol", "Sick", "Travel", "Hard Session", "Late Meal",
            "Late Caffeine", "Injury", "Cycle", "Low Intake"];
    }

    function formatTagsShort(tags as Number) as String {
        if (tags == 0) {
            return "";
        }
        var masks = tagBits();
        var rest = Application.loadResource(Rez.Strings.TagShortList) as String;
        var out = "";
        for (var i = 0; i < masks.size(); i++) {
            var sep = rest.find("|");
            var tok = (sep != null) ? (rest.substring(0, sep) as String) : rest;
            rest = (sep != null) ? (rest.substring(sep + 1, rest.length()) as String) : "";
            if ((tags & masks[i]) != 0 && tok.length() > 0) {
                if (out.length() > 0) { out += ","; }
                out += tok;
            }
        }
        return out;
    }

    // Canonical English wire format written to Intervals.icu wellness comments
    // and parsed back by IntervalsSync.mc and true-hrv-cloud.
    function formatTagsFull(tags as Number) as String {
        if (tags == 0) { return ""; }
        return joinTags(tags, tagNames(), ", ");
    }

    function joinTags(tags as Number, names as Array<String>, separator as String) as String {
        var bits = tagBits();
        var out = "";
        for (var i = 0; i < bits.size(); i++) {
            if ((tags & bits[i]) != 0) {
                if (out.length() > 0) { out += separator; }
                out += names[i];
            }
        }
        return out;
    }

    // Baseline reason codes
    const REASON_BUILDING = 0;
    const REASON_NORMAL = 1;
    const REASON_ACUTE_DROP = 2;
    const REASON_TREND_DROP = 3;
    const REASON_SEVERE_DROP = 4;
    const REASON_ELEVATED_RHR = 5;
    const REASON_SICK_FLAG = 6;
    const REASON_HIGH_FATIGUE = 7;
    const REASON_ORTHO_STRESS = 8;
    const REASON_INJURY_FLAG = 9;
    const REASON_HIGH_HRV_LOW_HR = 10;

    class HrvMeasurementResult {
        public var rmssd as Float = 0.0f;
        public var lnRmssd as Float = 0.0f;
        public var score as Float = 1.0f;
        public var rhr as Float = 0.0f;
        public var sdnn as Float = 0.0f;
        public var pnn50 as Float = 0.0f;
        public var meanRr as Float = 0.0f;
        public var minHr as Number = 0;
        public var maxHr as Number = 0;
        public var totalBeats as Number = 0;
        public var validBeats as Number = 0;
        public var artifactCount as Number = 0;
        public var artifactPct as Float = 0.0f;
        public var gapCount as Number = 0;
        public var shortLongCount as Number = 0;
        public var doubleCount as Number = 0;
        public var quality as Number = QUALITY_POOR;
        public var durationSec as Number = 60;
        public var sensorType as String = SRC_ANT;
        public var sensorName as String = "";
        public var sensorModel as Number = MODEL_UNKNOWN;

        // Orthostatic fields
        public var isOrthostatic as Boolean = false;
        public var standRmssd as Float = 0.0f;
        public var standLnRmssd as Float = 0.0f;
        public var standHr as Float = 0.0f;
        public var peakStandHr as Number = 0;
        public var orthoDeltaHr as Float = 0.0f;
        public var orthoRmssdRatio as Float = 0.0f;

        // Simultaneous wrist optical comparison (supine window only; never affects readiness)
        public var hasOptical as Boolean = false;
        public var opticalRmssd as Float? = null;
        public var opticalRhr as Float? = null;
        public var opticalArtPct as Float = 0.0f;
        public var opticalValidBeats as Number = 0;
        public var opticalTotalBeats as Number = 0;
        public var opticalSetup as Number = 0;
        public var opticalIssues as Number = 0;
        public var opticalCallbacks as Number = 0;
        public var opticalRr as String? = null;

        public function initialize() {
        }
    }

    class BaselineStatus {
        public var adviceCode as Number = ADVICE_BUILDING;
        public var daysCollected as Number = 0;
        public var count7 as Number = 0;
        public var baseline7d as Float = 0.0f;
        public var rhr7d as Float = 0.0f;
        public var mean60d as Float = 0.0f;
        public var sd60d as Float = 0.0f;
        public var swcLow as Float = 0.0f;
        public var swcHigh as Float = 0.0f;
        public var severeLow as Float = 0.0f;
        public var rhrMean60d as Float = 0.0f;
        public var rhrSd60d as Float = 0.0f;
        public var todayLn as Float = 0.0f;
        public var todayRhr as Float = 0.0f;
        public var deltaFromBaselinePct as Float = 0.0f;
        public var reasonCode as Number = REASON_BUILDING;
        public var score as Float = 1.0f;
        public var rangePos as Number = 0;
        public var cv7 as Float = 0.0f;
        public var cv7Valid as Boolean = false;
        public var orthoDhrMean60d as Float = 0.0f;
        public var orthoCount60d as Number = 0;
        // The series the advice was decided on (ln(rMSSD), or ln(rMSSD/RR) under the
        // normalised metric) and its 7-day mean, 60-day mean and normal range.
        public var metric as Number = METRIC_LN_RMSSD;
        public var decToday as Float = 0.0f;
        public var decBase7 as Float = 0.0f;
        public var decMean60d as Float = 0.0f;
        public var decSwcLow as Float = 0.0f;
        public var decSwcHigh as Float = 0.0f;

        public function initialize() {
        }
    }

    class DailyRecord {
        public var date as String = "";
        public var ts as Number = 0;
        public var rmssd as Float = 0.0f;
        public var lnRmssd as Float = 0.0f;
        public var score as Float = 1.0f;
        public var rhr as Float = 0.0f;
        public var sdnn as Float = 0.0f;
        public var pnn50 as Float = 0.0f;
        public var artPct as Float = 0.0f;
        public var dur as Number = 60;
        public var src as String = "";
        public var sensorModel as Number = MODEL_UNKNOWN;
        public var restored as Boolean = false;
        public var sleep as Number = 0;
        public var fatigue as Number = 0;
        public var soreness as Number = 0;
        public var stress as Number = 0;
        public var cond as Number = 0;
        public var tags as Number = 0;
        public var advice as Number = ADVICE_BUILDING;
        public var synced as Boolean = false;

        // Orthostatic fields
        public var ortho as Boolean = false;
        public var sRmssd as Float = 0.0f;
        public var sHr as Float = 0.0f;
        public var pHr as Number = 0;
        public var dHr as Float = 0.0f;
        public var customFields as Dictionary<String, Object>? = null;

        public function initialize() {
        }

        public static function fromResult(result as HrvMeasurementResult, now as Time.Moment) as DailyRecord {
            var r = new DailyRecord();
            r.date = HistoryStore.formatDateKey(now);
            r.ts = now.value();
            r.rmssd = result.rmssd;
            r.lnRmssd = result.lnRmssd;
            r.score = result.score;
            r.rhr = result.rhr;
            r.sdnn = result.sdnn;
            r.pnn50 = result.pnn50;
            r.artPct = result.artifactPct;
            r.dur = result.durationSec;
            r.src = result.sensorType;
            r.sensorModel = fitSensorModel(r.src, result.sensorModel);
            r.ortho = result.isOrthostatic;
            r.sRmssd = result.standRmssd;
            r.sHr = result.standHr;
            r.pHr = result.peakStandHr;
            r.dHr = result.orthoDeltaHr;
            return r;
        }

        public function toCompact() as Array {
            var a = [
                date, ts, rmssd, lnRmssd, score, rhr, sdnn, pnn50,
                artPct, dur, src, sleep, fatigue, soreness, stress, cond,
                tags, advice, synced, ortho, sRmssd, sHr, pHr, dHr
            ] as Array<Object?>;
            var model = fitSensorModel(src, sensorModel);
            if (model != MODEL_UNKNOWN || restored
                    || (customFields != null && customFields.size() > 0)) {
                a.add(customFields);
            }
            // Keep the sensor independent of the backfill exclusion. Older
            // records use SRC_RESTORED and need no extra storage slot.
            if (model != MODEL_UNKNOWN || restored) { a.add(restored); }
            if (model != MODEL_UNKNOWN) { a.add(model); }
            return a;
        }

        public static function fromCompact(a as Array<Object?>) as DailyRecord {
            var r = new DailyRecord();
            if (a.size() < 19) {
                return r;
            }
            r.date = asStr(a[0], "");
            r.ts = asNum(a[1], 0);
            r.rmssd = asFloat(a[2], 0.0f);
            r.lnRmssd = asFloat(a[3], 0.0f);
            r.score = asFloat(a[4], 1.0f);
            r.rhr = asFloat(a[5], 0.0f);
            r.sdnn = asFloat(a[6], 0.0f);
            r.pnn50 = asFloat(a[7], 0.0f);
            r.artPct = asFloat(a[8], 0.0f);
            r.dur = asNum(a[9], 60);
            r.src = asStr(a[10], "");
            r.sleep = asNum(a[11], 0);
            r.fatigue = asNum(a[12], 0);
            r.soreness = asNum(a[13], 0);
            r.stress = asNum(a[14], 0);
            r.cond = asNum(a[15], 0);
            r.tags = asNum(a[16], 0);
            r.advice = asNum(a[17], ADVICE_BUILDING);
            r.synced = asBool(a[18], false);
            if (a.size() >= 24) {
                r.ortho = asBool(a[19], false);
                r.sRmssd = asFloat(a[20], 0.0f);
                r.sHr = asFloat(a[21], 0.0f);
                r.pHr = asNum(a[22], 0);
                r.dHr = asFloat(a[23], 0.0f);
            }
            if (a.size() >= 25 && a[24] instanceof Dictionary) {
                r.customFields = a[24] as Dictionary<String, Object>;
            }
            if (a.size() >= 26) { r.restored = asBool(a[25], false); }
            if (a.size() >= 27 && a[26] instanceof Number) {
                r.sensorModel = fitSensorModel(r.src, a[26] as Number);
            }
            return r;
        }

        public function markRestored() as Void {
            if (HrvModels.fitSensorSourceCode(src) != 0) {
                restored = true;
            } else {
                src = SRC_RESTORED;
            }
            synced = true;
        }

        public static function fromDict(d as Dictionary<Object, Object?>) as DailyRecord {
            // Match the first 24 history slots and share their type checks.
            var keys = [
                "date", "ts", "rmssd", "lnRmssd", "score", "rhr", "sdnn", "pnn50",
                "artPct", "dur", "src", "sleep", "fatigue", "soreness", "stress",
                "cond", "tags", "advice", "synced", "ortho", "sRmssd", "sHr", "pHr", "dHr"
            ] as Array<Object?>;
            for (var j = 0; j < keys.size(); j++) {
                keys[j] = d.get(keys[j] as String);
            }
            var r = fromCompact(keys);
            r.sensorModel = sensorModelFromCode(r.src, d.get("sensorCode"));
            var rawCf = d.get("customFields");
            if (rawCf instanceof Dictionary) {
                var cfDict = rawCf as Dictionary;
                var cfKeys = cfDict.keys();
                var cleanCf = {} as Dictionary<String, Object>;
                for (var i = 0; i < cfKeys.size() && cleanCf.size() < 12; i++) {
                    var ck = cfKeys[i];
                    if (!(ck instanceof String) || !AppConfig.isValidCustomCode(ck as String)) {
                        continue;
                    }
                    var cv = cfDict.get(ck);
                    if (cv instanceof Number || cv instanceof Float || cv instanceof String) {
                        cleanCf.put(ck as String, cv as Object);
                    }
                }
                if (cleanCf.size() > 0) {
                    r.customFields = cleanCf;
                }
            }
            return r;
        }

        private static function asStr(v as Object?, def as String) as String {
            return (v instanceof String) ? (v as String) : def;
        }

        private static function asNum(v as Object?, def as Number) as Number {
            if (v instanceof Number) { return v as Number; }
            if (v instanceof Float) { return (v as Float).toNumber(); }
            return def;
        }

        private static function asFloat(v as Object?, def as Float) as Float {
            if (v instanceof Float) { return v as Float; }
            if (v instanceof Number) { return (v as Number).toFloat(); }
            return def;
        }

        private static function asBool(v as Object?, def as Boolean) as Boolean {
            return (v instanceof Boolean) ? (v as Boolean) : def;
        }
    }
}
