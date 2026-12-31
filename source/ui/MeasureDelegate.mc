import Toybox.Lang;
import Toybox.WatchUi;

class MeasureDelegate extends WatchUi.BehaviorDelegate {
    private var _view as MeasureView;

    public function initialize(view as MeasureView) {
        BehaviorDelegate.initialize();
        _view = view;
    }

    public function onSelect() as Boolean {
        return _view.onSelectPressed();
    }

    public function onTap(event as WatchUi.ClickEvent) as Boolean {
        return _view.onSelectPressed();
    }

    public function onBack() as Boolean {
        return _view.onBackPressed();
    }
}
