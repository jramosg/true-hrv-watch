import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.WatchUi;

class HistoryView extends WatchUi.View {
    private var _visibleRows as Number = 4;
    private var _records as Array<HrvModels.DailyRecord> = [] as Array<HrvModels.DailyRecord>;
    private var _loaded as Boolean = false;
    private var _offset as Number = 0;
    private var _selectedIdx as Number = 0;
    private var _rowStartY as Number = 0;
    private var _rowStep as Number = 0;
    (:regular)
    private var _hintTopY as Number = 0;
    (:regular)
    private var _hintBotY as Number = 0;

    private var _headerStr as String;
    private var _emptyStr as String;
    private var _legendStr as String;
    (:regular)
    private var _hintStr as String = "";

    public function initialize() {
        // Compact screens: the rows start below the subscreen.
        _visibleRows = Theme.compactScreen() ? 3 : 4;
        View.initialize();
        _headerStr = uiText(Rez.Strings.HistoryTitle);
        _emptyStr = uiText(Rez.Strings.HistoryEmpty);
        _legendStr = uiText(Rez.Strings.HistoryLegend);
        loadDeleteHint();
    }

    (:lowmem)
    private function loadDeleteHint() as Void {}

    (:regular)
    private function loadDeleteHint() as Void {
        var isTouch = System.getDeviceSettings().isTouchScreen;
        _hintStr = Application.loadResource(isTouch ? Rez.Strings.HistoryDeleteHintTouch : Rez.Strings.HistoryDeleteHint) as String;
    }

    // The history is loaded once, on the first show. Returning from a
    // confirmation dialog must not load it again: the delete functions below
    // keep _records up to date.
    public function onShow() as Void {
        if (!_loaded) {
            reloadData();
        }
    }

    private function reloadData() as Void {
        // Drop the old array before loadAll() builds the new one.
        _records = [] as Array<HrvModels.DailyRecord>;
        _records = HistoryStore.loadAll();
        _loaded = true;
        syncSelection();
    }

    // Deletes the day `d` from the loaded history and saves it.
    (:regular)
    public function deleteDate(d as String) as Void {
        HistoryStore.deleteRecordFrom(_records, d);
        syncSelection();
        WatchUi.requestUpdate();
    }

    (:regular)
    public function deleteAll() as Void {
        HistoryStore.clearAll();
        _records = [] as Array<HrvModels.DailyRecord>;
        syncSelection();
        WatchUi.requestUpdate();
    }

    public function moveDown() as Boolean {
        if (_selectedIdx + 1 < _records.size()) {
            _selectedIdx += 1;
            if (_selectedIdx >= _offset + _visibleRows) {
                _offset = _selectedIdx - _visibleRows + 1;
            }
            WatchUi.requestUpdate();
            return true;
        }
        return false;
    }

    public function moveUp() as Boolean {
        if (_selectedIdx > 0) {
            _selectedIdx -= 1;
            if (_selectedIdx < _offset) {
                _offset = _selectedIdx;
            }
            WatchUi.requestUpdate();
            return true;
        }
        return false;
    }

    (:regular)
    public function getRecordCount() as Number {
        return _records.size();
    }

    (:regular)
    public function getSelectedRecord() as HrvModels.DailyRecord? {
        var count = _records.size();
        if (count == 0) {
            return null;
        }
        syncSelection();
        return _records[count - 1 - _selectedIdx];
    }

    // Returns: 0 = ignore tap, 1 = newly selected row, 2 = open delete prompt
    (:regular)
    public function handleTapY(tapY as Number) as Number {
        var count = _records.size();
        if (count == 0) {
            return 0;
        }
        var visibleRows = count - _offset;
        if (visibleRows > _visibleRows) {
            visibleRows = _visibleRows;
        }
        var regionTop = _rowStartY - (_rowStep / 2);
        if (_rowStep > 0 && visibleRows > 0 && tapY >= regionTop && tapY < regionTop + (visibleRows * _rowStep)) {
            var rowIdx = (tapY - regionTop) / _rowStep;
            var target = _offset + rowIdx;
            if (target >= 0 && target < count) {
                if (target == _selectedIdx) {
                    return 2;
                }
                _selectedIdx = target;
                WatchUi.requestUpdate();
                return 1;
            }
        }
        if (_hintBotY > _hintTopY && tapY >= _hintTopY && tapY <= _hintBotY) {
            return 2;
        }
        return 0;
    }

    private function syncSelection() as Void {
        var count = _records.size();
        if (count <= 0) {
            _selectedIdx = 0;
            _offset = 0;
            return;
        }
        if (_selectedIdx >= count) {
            _selectedIdx = count - 1;
        } else if (_selectedIdx < 0) {
            _selectedIdx = 0;
        }
        if (_selectedIdx < _offset) {
            _offset = _selectedIdx;
        } else if (_selectedIdx >= _offset + _visibleRows) {
            _offset = _selectedIdx - _visibleRows + 1;
        }
        var maxOffset = (count > _visibleRows) ? (count - _visibleRows) : 0;
        if (_offset > maxOffset) {
            _offset = maxOffset;
        }
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        Theme.enableAA(dc);

        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var cy = h / 2;
        var minDim = (w < h) ? w : h;

        dc.setColor(Theme.BG, Theme.BG);
        dc.clear();
        Theme.drawSubtleBorder(dc, cx, cy, minDim);

        var count = _records.size();
        syncSelection();

        var title = _headerStr;
        if (count > 0) {
            title = title + " " + (_selectedIdx + 1).toString() + "/" + count.toString();
        }
        var titleFont = (minDim >= 360) ? Graphics.FONT_SMALL : Graphics.FONT_XTINY;
        dc.setColor(Theme.CYAN, Graphics.COLOR_TRANSPARENT);
        Theme.drawFitted(dc, Theme.compact(dc) ? Theme.slot(dc, 0) : (h * 0.14f).toNumber(), titleFont, title, null);

        if (count == 0) {
            Theme.drawLabel(dc, (h * 0.48f).toNumber(), Theme.MUTED, _emptyStr, null);
            return;
        }

        // The 454 px AMOLED watches get the widest rows (the text is larger there).
        var wide = (Theme.isWide(minDim));
        var leftX = (w * (wide ? 0.10f : 0.12f)).toNumber();
        var rightX = (w * (wide ? 0.90f : 0.88f)).toNumber();
        _rowStartY = (h * 0.28f).toNumber();
        _rowStep = (h * 0.135f).toNumber();
        if (Theme.compact(dc)) {
            _rowStartY = Theme.slot(dc, 3);
            _rowStep = Theme.slot(dc, 1) - Theme.slot(dc, 0);
        }
        var fontH = dc.getFontHeight(Graphics.FONT_XTINY);
        var dotR = minDim / 60;
        var haloR = dotR + 3;
        var padY = (fontH >= 24) ? 4 : 2;
        var textGap = 16;
        // Same on every screen: 0.06 on the 454 px watches put the corners of
        // the first row's box outside the circle.
        var boxX = (w * 0.09f).toNumber();
        var boxW = w - (2 * boxX);
        var boxH = fontH + (padY * 2);
        var availW = rightX - (leftX + textGap) - 6;
        var y = _rowStartY;

        for (var i = 0; i < _visibleRows; i++) {
            var listIdx = _offset + i;
            var revIdx = count - 1 - listIdx;
            if (revIdx < 0) {
                break;
            }
            var rec = _records[revIdx];
            var isSelected = (listIdx == _selectedIdx);

            if (isSelected) {
                dc.setColor(Theme.SURFACE, Graphics.COLOR_TRANSPARENT);
                dc.fillRoundedRectangle(boxX, y - (boxH / 2), boxW, boxH, 6);
                dc.setPenWidth(1);
                dc.setColor(Theme.CYAN, Graphics.COLOR_TRANSPARENT);
                dc.drawRoundedRectangle(boxX, y - (boxH / 2), boxW, boxH, 6);
            }

            var dotColor = Theme.adviceColor(rec.advice);
            dc.setColor(Theme.adviceHalo(rec.advice), Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(leftX + 3, y, haloR);
            dc.setColor(dotColor, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(leftX + 3, y, dotR);

            var leftTxt = HistoryStore.formatShortDate(rec.date);
            if (HrvModels.isWatchSensorSrc(rec.src)) { leftTxt += " " + rec.src; }
            if (rec.ortho) { leftTxt += " O"; }
            if (rec.tags != 0) { leftTxt += rec.ortho ? "#" : " #"; }

            var syncMark = rec.synced ? "*" : "";
            var rightTxt = rec.rmssd.format("%.0f") + "ms " + rec.rhr.format("%.0f") + "bpm";
            if (rec.synced) { rightTxt += " *"; }

            var leftW = dc.getTextWidthInPixels(leftTxt, Graphics.FONT_XTINY);
            if (leftW + dc.getTextWidthInPixels(rightTxt, Graphics.FONT_XTINY) > availW) {
                rightTxt = rec.rmssd.format("%.0f") + "ms " + rec.rhr.format("%.0f") + syncMark;
                if (leftW + dc.getTextWidthInPixels(rightTxt, Graphics.FONT_XTINY) > availW) {
                    rightTxt = rec.rmssd.format("%.0f") + "ms" + syncMark;
                }
            }

            if (leftW + dc.getTextWidthInPixels(rightTxt, Graphics.FONT_XTINY) > availW
                    && HrvModels.isWatchSensorSrc(rec.src)) {
                leftTxt = HistoryStore.formatShortDate(rec.date) + (rec.src.equals(HrvModels.SRC_WATCH) ? " W" : " OPT");
                if (rec.ortho) { leftTxt += " O"; }
            }

            dc.setColor(isSelected ? Theme.TEXT : Theme.MUTED, Graphics.COLOR_TRANSPARENT);
            dc.drawText(leftX + textGap, y, Graphics.FONT_XTINY, leftTxt,
                Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);

            dc.setColor(Theme.TEXT, Graphics.COLOR_TRANSPARENT);
            dc.drawText(rightX, y, Graphics.FONT_XTINY, rightTxt,
                Graphics.TEXT_JUSTIFY_RIGHT | Graphics.TEXT_JUSTIFY_VCENTER);

            if (!isSelected && i < _visibleRows - 1 && revIdx > 0 && (listIdx + 1) != _selectedIdx) {
                Theme.drawDivider(dc, leftX, rightX, y + (_rowStep / 2));
            }
            y += _rowStep;
        }

        var legendY = Theme.compact(dc) ? Theme.slot(dc, 1) : (h * 0.775f).toNumber();
        dc.setColor(Theme.MUTED, Graphics.COLOR_TRANSPARENT);
        Theme.drawFitted(dc, legendY, Graphics.FONT_XTINY, _legendStr, null);

        drawDeleteHint(dc, h, fontH);
    }

    (:lowmem)
    private function drawDeleteHint(dc as Graphics.Dc, h as Number, fontH as Number) as Void {}

    (:regular)
    private function drawDeleteHint(dc as Graphics.Dc, h as Number, fontH as Number) as Void {
        var hintY = Theme.compact(dc) ? Theme.slot(dc, 6) : (h * 0.855f).toNumber();
        _hintTopY = hintY - (fontH / 2) - 4;
        _hintBotY = hintY + (fontH / 2) + 4;
        Theme.drawLabel(dc, hintY, Theme.MUTED, _hintStr, null);
    }
}
