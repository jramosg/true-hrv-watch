import Toybox.Lang;
import Toybox.WatchUi;

class HomeDelegate extends WatchUi.BehaviorDelegate {
    public function initialize() {
        BehaviorDelegate.initialize();
    }

    public function onSelect() as Boolean {
        startMeasurement();
        return true;
    }

    public function onTap(clickEvent as WatchUi.ClickEvent) as Boolean {
        startMeasurement();
        return true;
    }

    public function onNextPage() as Boolean {
        WatchUi.switchToView(new TrendsView(), new TrendsDelegate(), WatchUi.SLIDE_UP);
        return true;
    }

    public function onPreviousPage() as Boolean {
        var hv = new HistoryView();
        WatchUi.switchToView(hv, new HistoryDelegate(hv), WatchUi.SLIDE_DOWN);
        return true;
    }

    public function onMenu() as Boolean {
        var menu = SettingsMenu.createMenu();
        WatchUi.pushView(menu, new SettingsMenuDelegate(menu), WatchUi.SLIDE_LEFT);
        return true;
    }

    private function startMeasurement() as Void {
        var view = new MeasureView();
        WatchUi.pushView(view, new MeasureDelegate(view), WatchUi.SLIDE_LEFT);
    }
}
