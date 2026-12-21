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
}
