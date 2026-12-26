import Toybox.Lang;
import Toybox.System;
import Toybox.WatchUi;

class HistoryDelegate extends WatchUi.BehaviorDelegate {
    private var _view as HistoryView;
    (:regular)
    private var _pendingDate as String? = null;

    public function initialize(view as HistoryView) {
        BehaviorDelegate.initialize();
        _view = view;
    }

    public function onNextPage() as Boolean {
        if (!_view.moveDown()) {
            WatchUi.switchToView(new HomeView(), new HomeDelegate(), WatchUi.SLIDE_UP);
        }
        return true;
    }

    public function onPreviousPage() as Boolean {
        if (!_view.moveUp()) {
            WatchUi.switchToView(new TrendsView(), new TrendsDelegate(), WatchUi.SLIDE_DOWN);
        }
        return true;
    }

    (:regular)
    public function onSelect() as Boolean {
        promptDeleteSelected();
        return true;
    }

    (:regular)
    public function onTap(clickEvent as WatchUi.ClickEvent) as Boolean {
        var coords = clickEvent.getCoordinates();
        if (_view.handleTapY(coords[1]) == 2) {
            promptDeleteSelected();
        }
        return true;
    }

    // MENU: delete every reading, after a confirmation.
    (:regular)
    public function onMenu() as Boolean {
        var count = _view.getRecordCount();
        if (count > 0) {
            WatchUi.pushView(
                new WatchUi.Confirmation(Theme.formatDeleteAllConfirm(count)),
                new ConfirmActionDelegate(method(:executeDeleteAll)),
                WatchUi.SLIDE_LEFT
            );
        }
        return true;
    }

    public function onBack() as Boolean {
        WatchUi.switchToView(new HomeView(), new HomeDelegate(), WatchUi.SLIDE_UP);
        return true;
    }

    (:regular)
    private function promptDeleteSelected() as Void {
        var rec = _view.getSelectedRecord();
        if (rec == null) {
            return;
        }
        _pendingDate = rec.date;
        WatchUi.pushView(
            new WatchUi.Confirmation(Theme.formatDeleteConfirm(rec)),
            new ConfirmActionDelegate(method(:executeDeleteOne)),
            WatchUi.SLIDE_LEFT
        );
    }

    (:regular)
    public function executeDeleteOne() as Void {
        if (_pendingDate != null) {
            _view.deleteDate(_pendingDate);
        }
        _pendingDate = null;
    }

    (:regular)
    public function executeDeleteAll() as Void {
        _pendingDate = null;
        _view.deleteAll();
    }
}

(:regular)
class ConfirmActionDelegate extends WatchUi.ConfirmationDelegate {
    // START both opens the dialog and confirms it, so a "Yes" that arrives
    // within this time of the dialog opening is a double press, not a decision.
    private const MIN_DECISION_MS = 700;

    private var _onConfirm as Method?;
    private var _openedAt as Number;

    public function initialize(onConfirm as Method) {
        ConfirmationDelegate.initialize();
        _onConfirm = onConfirm;
        _openedAt = System.getTimer();
    }

    public function onResponse(response as WatchUi.Confirm) as Boolean {
        var cb = _onConfirm;
        _onConfirm = null;
        if (response == WatchUi.CONFIRM_YES && cb != null &&
            (System.getTimer() - _openedAt) >= MIN_DECISION_MS) {
            cb.invoke();
        }
        return true;
    }
}
