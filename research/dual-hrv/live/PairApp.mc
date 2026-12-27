import Toybox.Application;
import Toybox.Lang;
import Toybox.System;
import Toybox.WatchUi;

class PairApp extends Application.AppBase {
    private var _view as MeasureView?;

    function initialize() { AppBase.initialize(); }

    function getInitialView() as [WatchUi.Views] or
            [WatchUi.Views, WatchUi.InputDelegates] {
        var view = new MeasureView();
        _view = view;
        return [view, new PairDelegate(view)];
    }

    function onStop(state as Dictionary?) as Void {
        var view = _view;
        if (view != null) { view.close(); }
        _view = null;
    }
}

class PairDelegate extends WatchUi.BehaviorDelegate {
    private var _view as MeasureView;

    function initialize(view as MeasureView) {
        BehaviorDelegate.initialize();
        _view = view;
    }

    function onSelect() as Boolean {
        _view.begin();
        return true;
    }

    function onTap(event as WatchUi.ClickEvent) as Boolean {
        return onSelect();
    }

    function onBack() as Boolean {
        _view.close();
        System.exit();
    }
}
