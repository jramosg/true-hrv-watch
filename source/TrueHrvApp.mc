import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

class TrueHrvApp extends Application.AppBase {
    private var _stopFlush as Method? = null;

    public function initialize() {
        AppBase.initialize();
    }

    public function registerStopFlush(cb as Method?) as Void {
        _stopFlush = cb;
    }

    public function onStart(state as Dictionary?) as Void {
    }

    public function onStop(state as Dictionary?) as Void {
        var cb = _stopFlush;
        _stopFlush = null;
        if (cb != null) {
            cb.invoke();
        }
    }

    public function getInitialView() as [WatchUi.Views] or [WatchUi.Views, WatchUi.InputDelegates] {
        Theme.adaptToDisplay();
        LicenseManager.ensureTrialStarted();
        HistoryStore.prepareAtStart();
        return [new HomeView(), new HomeDelegate()];
    }

    (:glance)
    public function getGlanceView() as [WatchUi.GlanceView] or [WatchUi.GlanceView, WatchUi.GlanceViewDelegate] or Null {
        return [new TrueHrvGlanceView()];
    }

    public function onSettingsChanged() as Void {
        WatchUi.requestUpdate();
    }
}
