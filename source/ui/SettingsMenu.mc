import Toybox.Lang;
import Toybox.WatchUi;

module SettingsMenu {
    function createMenu() as WatchUi.Menu2 {
        var menu = new WatchUi.Menu2({ :title => WatchUi.loadResource(Rez.Strings.MenuTitle) as String });

        var proto = AppConfig.getProtocolType();
        menu.addItem(new WatchUi.MenuItem(
            WatchUi.loadResource(Rez.Strings.MenuProtocol) as String,
            protocolLabel(proto),
            :protocol,
            null
        ));
        menu.addItem(protocolTimerItem(proto));
        menu.addItem(new WatchUi.MenuItem(
            WatchUi.loadResource(Rez.Strings.MenuWarmup) as String,
            AppConfig.getWarmupSec().toString() + " s",
            :warmup,
            null
        ));
        menu.addItem(new WatchUi.MenuItem(
            WatchUi.loadResource(Rez.Strings.MenuSensorMode) as String,
            sensorModeLabel(AppConfig.getSensorMode()),
            :sensor_mode,
            null
        ));
        menu.addItem(new WatchUi.MenuItem(
            WatchUi.loadResource(Rez.Strings.MenuArtifact) as String,
            AppConfig.getArtifactThresholdPct().toString() + "%",
            :artifact,
            null
        ));
        menu.addItem(new WatchUi.MenuItem(
            WatchUi.loadResource(Rez.Strings.SetReadinessMetric) as String,
            metricLabel(AppConfig.getReadinessMetric()),
            :readiness_metric,
            null
        ));
        menu.addItem(new WatchUi.ToggleMenuItem(
            WatchUi.loadResource(Rez.Strings.MenuBreathing) as String,
            null,
            :breathing,
            AppConfig.isGuidedBreathing(),
            null
        ));
        menu.addItem(new WatchUi.ToggleMenuItem(
            WatchUi.loadResource(Rez.Strings.MenuSaveFit) as String,
            null,
            :save_fit,
            AppConfig.isSaveFitActivity(),
            null
        ));
        menu.addItem(new WatchUi.ToggleMenuItem(
            WatchUi.loadResource(Rez.Strings.SetOpticalCompare) as String,
            null,
            :optical_compare,
            AppConfig.isOpticalCompareEnabled(),
            null
        ));
        menu.addItem(new WatchUi.ToggleMenuItem(
            WatchUi.loadResource(Rez.Strings.MenuWatchCheckin) as String,
            null,
            :watch_checkin,
            AppConfig.isWatchCheckinEnabled(),
            null
        ));
        if (AppConfig.isIntervalsEnabled()) {
            menu.addItem(new WatchUi.MenuItem(
                WatchUi.loadResource(Rez.Strings.MenuSyncNow) as String,
                null,
                :sync_now,
                null
            ));
            menu.addItem(new WatchUi.MenuItem(
                WatchUi.loadResource(Rez.Strings.MenuRestoreIntervals) as String,
                null,
                :restore_intervals,
                null
            ));
        }
        Cloud.go(Cloud.OP_MENU_ADD, menu, null);
        if (hasSavedSensor()) {
            menu.addItem(new WatchUi.MenuItem(
                WatchUi.loadResource(Rez.Strings.MenuForgetSensor) as String,
                savedSensorLabel(),
                :forget_sensor,
                null
            ));
        }

        return menu;
    }

    function protocolTimerItem(proto as Number) as WatchUi.MenuItem {
        if (proto == HrvModels.PROTOCOL_ORTHO) {
            return new WatchUi.MenuItem(
                WatchUi.loadResource(Rez.Strings.MenuOrthoPhase) as String,
                orthoLabel(AppConfig.getOrthoPhaseSec()),
                :ortho_phase,
                null
            );
        }
        return new WatchUi.MenuItem(
            WatchUi.loadResource(Rez.Strings.MenuDuration) as String,
            AppConfig.getMeasureDurationSec().toString() + " s",
            :duration,
            null
        );
    }

    function hasSavedSensor() as Boolean {
        return AppConfig.getPreferredAntId() != 0 || AppConfig.getPreferredBleName().length() > 0;
    }

    function protocolLabel(proto as Number) as String {
        return (proto == HrvModels.PROTOCOL_ORTHO)
            ? (WatchUi.loadResource(Rez.Strings.SetProtoOrtho) as String)
            : (WatchUi.loadResource(Rez.Strings.SetProtoMorning) as String);
    }

    function orthoLabel(sec as Number) as String {
        return (sec == 90)
            ? (WatchUi.loadResource(Rez.Strings.SetOrtho90) as String)
            : (WatchUi.loadResource(Rez.Strings.SetOrtho120) as String);
    }

    function metricLabel(metric as Number) as String {
        return (metric == HrvModels.METRIC_NORMALISED)
            ? (WatchUi.loadResource(Rez.Strings.MenuMetricNormShort) as String)
            : (WatchUi.loadResource(Rez.Strings.FitLnRmssdLabel) as String);
    }

    function sensorModeLabel(mode as Number) as String {
        if (mode == HrvModels.SENSOR_ANT) { return WatchUi.loadResource(Rez.Strings.SetModeAnt) as String; }
        if (mode == HrvModels.SENSOR_BLE) { return WatchUi.loadResource(Rez.Strings.SetModeBle) as String; }
        return WatchUi.loadResource(Rez.Strings.SetModeAuto) as String;
    }

    function savedSensorLabel() as String {
        var antId = AppConfig.getPreferredAntId();
        var bleName = AppConfig.getPreferredBleName();
        var label = "";
        if (antId > 0) {
            label = "ANT+ #" + antId.toString();
        }
        if (bleName.length() > 0) {
            if (label.length() > 0) {
                label += " / ";
            }
            label += bleName;
        }
        if (label.length() == 0) {
            return WatchUi.loadResource(Rez.Strings.MenuSensorNone) as String;
        }
        return label;
    }
}

class SettingsMenuDelegate extends WatchUi.Menu2InputDelegate {
    private var _menu as WatchUi.Menu2;
    private var _sync as IntervalsSync;
    private var _syncItem as WatchUi.MenuItem? = null;
    private var _restoreItem as WatchUi.MenuItem? = null;
    // One restore at a time: both report to `_restoreItem`.
    private var _restoring as Boolean = false;
    // The running restore reads Intervals.icu, not TrueHRV Cloud.
    private var _fromIntervals as Boolean = false;

    public function initialize(menu as WatchUi.Menu2) {
        Menu2InputDelegate.initialize();
        _menu = menu;
        _sync = new IntervalsSync();
    }

    public function onSelect(item as WatchUi.MenuItem) as Void {
        var id = item.getId();

        if (id == :protocol) {
            var nextP = (AppConfig.getProtocolType() == HrvModels.PROTOCOL_MORNING)
                ? HrvModels.PROTOCOL_ORTHO : HrvModels.PROTOCOL_MORNING;
            AppConfig.setProp("protocolType", nextP);
            item.setSubLabel(SettingsMenu.protocolLabel(nextP));
            var timerIdx = _menu.findItemById(:duration);
            if (timerIdx < 0) {
                timerIdx = _menu.findItemById(:ortho_phase);
            }
            if (timerIdx >= 0) {
                _menu.updateItem(SettingsMenu.protocolTimerItem(nextP), timerIdx);
            }
            WatchUi.requestUpdate();
        } else if (id == :duration) {
            var d = AppConfig.getMeasureDurationSec();
            var nextD = (d == 60) ? 90 : ((d == 90) ? 120 : ((d == 120) ? 180 : 60));
            AppConfig.setProp("measureDurationSec", nextD);
            item.setSubLabel(nextD.toString() + " s");
        } else if (id == :ortho_phase) {
            var o = AppConfig.getOrthoPhaseSec();
            var nextO = (o == 90) ? 120 : 90;
            AppConfig.setProp("orthoPhaseSec", nextO);
            item.setSubLabel(SettingsMenu.orthoLabel(nextO));
        } else if (id == :warmup) {
            var w = AppConfig.getWarmupSec();
            var nextW = (w == 0) ? 10 : ((w == 10) ? 15 : ((w == 15) ? 30
                : ((w == 30) ? 45 : ((w == 45) ? 60 : 0))));
            AppConfig.setProp("warmupSec", nextW);
            item.setSubLabel(nextW.toString() + " s");
        } else if (id == :sensor_mode) {
            var m = (AppConfig.getSensorMode() + 1) % 3;
            AppConfig.setProp("sensorMode", m);
            item.setSubLabel(SettingsMenu.sensorModeLabel(m));
        } else if (id == :artifact) {
            var a = AppConfig.getArtifactThresholdPct();
            var nextA = (a == 15) ? 20 : ((a == 20) ? 25 : 15);
            AppConfig.setProp("artifactThresholdPct", nextA);
            item.setSubLabel(nextA.toString() + "%");
        } else if (id == :readiness_metric) {
            var nextM = (AppConfig.getReadinessMetric() == HrvModels.METRIC_NORMALISED)
                ? HrvModels.METRIC_LN_RMSSD : HrvModels.METRIC_NORMALISED;
            AppConfig.setProp("readinessMetric", nextM);
            HistoryStore.refreshForMetric();
            item.setSubLabel(SettingsMenu.metricLabel(nextM));
        } else if (id == :breathing && item instanceof WatchUi.ToggleMenuItem) {
            AppConfig.setProp("guidedBreathing", (item as WatchUi.ToggleMenuItem).isEnabled());
        } else if (id == :save_fit && item instanceof WatchUi.ToggleMenuItem) {
            AppConfig.setProp("saveFitActivity", (item as WatchUi.ToggleMenuItem).isEnabled());
        } else if (id == :optical_compare && item instanceof WatchUi.ToggleMenuItem) {
            AppConfig.setProp("recordOpticalCompare", (item as WatchUi.ToggleMenuItem).isEnabled());
        } else if (id == :watch_checkin && item instanceof WatchUi.ToggleMenuItem) {
            AppConfig.setProp("watchCheckin", (item as WatchUi.ToggleMenuItem).isEnabled());
        } else if (id == :sync_now) {
            _syncItem = item;
            var res = _sync.syncNextUnsynced(method(:onSyncComplete), 0);
            if (res == 0) {
                item.setSubLabel(WatchUi.loadResource(Rez.Strings.MenuSyncNone) as String);
            } else if (res < 0) {
                item.setSubLabel(WatchUi.loadResource(Rez.Strings.MenuSyncFail) as String);
            } else {
                item.setSubLabel("...");
            }
        } else if (id == :restore_intervals) {
            if (_restoring) {
                return;
            }
            _restoreItem = item;
            _fromIntervals = true;
            if (_sync.restoreHistory(method(:onRestoreProgress))) {
                _restoring = true;
                item.setSubLabel("1/" + _sync.RESTORE_CHUNKS.toString() + "...");
            } else {
                item.setSubLabel(WatchUi.loadResource(Rez.Strings.MenuSyncFail) as String);
            }
        } else if (id == :cloud) {
            Cloud.go(Cloud.OP_MENU_SELECT, item, null);
        } else if (id == :cloud_sync) {
            item.setSubLabel("...");
            Cloud.go(Cloud.OP_MANUAL_SYNC, item, null);
        } else if (id == :cloud_restore) {
            if (_restoring) {
                return;
            }
            _restoreItem = item;
            _fromIntervals = false;
            _restoring = true;
            item.setSubLabel("...");
            Cloud.go(Cloud.OP_RESTORE, method(:onRestoreProgress), null);
        } else if (id == :forget_sensor) {
            AppConfig.clearPreferredSensors();
            item.setSubLabel(WatchUi.loadResource(Rez.Strings.MenuSensorCleared) as String);
        }
    }

    public function onSyncComplete(ok as Boolean) as Void {
        var si = _syncItem;
        if (si != null) {
            si.setSubLabel(ok
                ? (WatchUi.loadResource(Rez.Strings.MenuSyncOk) as String)
                : (WatchUi.loadResource(Rez.Strings.MenuSyncFail) as String));
            WatchUi.requestUpdate();
        }
    }

    public function onRestoreProgress(done as Boolean, ok as Boolean, restoredCount as Number, chunkIdx as Number, totalChunks as Number) as Void {
        if (done) {
            _restoring = false;
        }
        var ri = _restoreItem;
        if (ri == null) {
            return;
        }
        if (!done) {
            ri.setSubLabel((chunkIdx + 1).toString() + "/" + totalChunks.toString() + " (+" + restoredCount.toString() + ")");
        } else if (ok) {
            if (restoredCount > 0) {
                ri.setSubLabel("+" + restoredCount.toString() + " " + (WatchUi.loadResource(Rez.Strings.MenuRestoreOk) as String));
            } else {
                // Intervals restore reads only days with the TrueHRV line;
                // when it found none, say so: Kubios and others stay out.
                ri.setSubLabel(WatchUi.loadResource(
                    (_fromIntervals && _sync.restoreSeen == 0)
                    ? Rez.Strings.MenuRestoreNoneIntervals
                    : Rez.Strings.MenuRestoreNone) as String);
            }
        } else {
            if (restoredCount > 0) {
                ri.setSubLabel("+" + restoredCount.toString() + " (" + (WatchUi.loadResource(Rez.Strings.MenuSyncFail) as String) + ")");
            } else {
                ri.setSubLabel(WatchUi.loadResource(Rez.Strings.MenuSyncFail) as String);
            }
        }
        WatchUi.requestUpdate();
    }

    public function onBack() as Void {
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
    }
}
