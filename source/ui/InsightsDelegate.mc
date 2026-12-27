import Toybox.Lang;
import Toybox.WatchUi;

(:insights)
class InsightsDelegate extends WatchUi.BehaviorDelegate {
    private var _view as InsightsView;

    public function initialize(view as InsightsView) {
        BehaviorDelegate.initialize();
        _view = view;
    }

    public function onNextPage() as Boolean {
        _view.scrollDown();
        return true;
    }

    public function onPreviousPage() as Boolean {
        _view.scrollUp();
        return true;
    }

    public function onBack() as Boolean {
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        return true;
    }
}
