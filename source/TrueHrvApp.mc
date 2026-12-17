import Toybox.Application;
import Toybox.Lang;
import Toybox.WatchUi;

class TrueHrvApp extends Application.AppBase {
    // Saves an Intervals.icu batch's pending synced flags if the app stops
    // mid-batch. A list: HomeView's retry and "Sync Intervals" each own an
    // IntervalsSync and can run at once. No HistoryStore here (glance-safe).
    private var _stopFlushes as Array<Method> = [] as Array<Method>;

    public function initialize() {
        AppBase.initialize();
    }

    public function addStopFlush(cb as Method) as Void {
        _stopFlushes.add(cb);
    }

    public function removeStopFlush(cb as Method) as Void {
        _stopFlushes.remove(cb);
    }

    public function onStart(state as Dictionary?) as Void {
    }

    public function onStop(state as Dictionary?) as Void {
        var cbs = _stopFlushes;
        _stopFlushes = [] as Array<Method>;
        for (var i = 0; i < cbs.size(); i++) {
            cbs[i].invoke();
        }
    }

    public function getInitialView() as [WatchUi.Views] or [WatchUi.Views, WatchUi.InputDelegates] {
        Theme.adaptToDisplay();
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
