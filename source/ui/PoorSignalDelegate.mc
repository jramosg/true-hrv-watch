import Toybox.Lang;
import Toybox.WatchUi;

class PoorSignalDelegate extends WatchUi.BehaviorDelegate {
    public function initialize() {
        BehaviorDelegate.initialize();
    }

    public function onSelect() as Boolean {
        var view = new MeasureView();
        WatchUi.switchToView(view, new MeasureDelegate(view), WatchUi.SLIDE_LEFT);
        return true;
    }

    public function onBack() as Boolean {
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        return true;
    }
}
