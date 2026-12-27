import Toybox.Lang;
import Toybox.WatchUi;

class TrendsDelegate extends WatchUi.BehaviorDelegate {
    public function initialize() {
        BehaviorDelegate.initialize();
    }

    public function onSelect() as Boolean {
        openInsights();
        return true;
    }

    public function onTap(clickEvent as WatchUi.ClickEvent) as Boolean {
        openInsights();
        return true;
    }

    public function onPreviousPage() as Boolean {
        WatchUi.switchToView(new HomeView(), new HomeDelegate(), WatchUi.SLIDE_DOWN);
        return true;
    }

    public function onNextPage() as Boolean {
        var hv = new HistoryView();
        WatchUi.switchToView(hv, new HistoryDelegate(hv), WatchUi.SLIDE_UP);
        return true;
    }

    public function onBack() as Boolean {
        WatchUi.switchToView(new HomeView(), new HomeDelegate(), WatchUi.SLIDE_DOWN);
        return true;
    }

    (:insights)
    private function openInsights() as Void {
        // Watches that keep fewer records than Insights needs can never fill it.
        if (HistoryStore.maxRecords() < (InsightsEngine.MIN_TAGGED + InsightsEngine.MIN_UNTAGGED)) {
            return;
        }
        var iv = new InsightsView();
        WatchUi.pushView(iv, new InsightsDelegate(iv), WatchUi.SLIDE_LEFT);
    }

    (:noinsights)
    private function openInsights() as Void {}
}
