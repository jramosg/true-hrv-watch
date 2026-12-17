import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

class TrueHrvApp extends Application.AppBase {
    public function initialize() {
        AppBase.initialize();
    }

    public function onStart(state as Dictionary?) as Void {
    }

    public function onStop(state as Dictionary?) as Void {
    }

    public function getInitialView() as [WatchUi.Views] or [WatchUi.Views, WatchUi.InputDelegates] {
        Theme.adaptToDisplay();
        LicenseManager.ensureTrialStarted();
        HistoryStore.prepareAtStart();
        HistoryStore.refreshForMetric();
        return [new HomeView(), new HomeDelegate()];
    }

    (:glance)
    public function getGlanceView() as [WatchUi.GlanceView] or [WatchUi.GlanceView, WatchUi.GlanceViewDelegate] or Null {
        return [new TrueHrvGlanceView()];
    }

    public function onSettingsChanged() as Void {
        HistoryStore.refreshForMetric();
        WatchUi.requestUpdate();
    }
}
