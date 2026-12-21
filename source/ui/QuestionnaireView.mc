import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

class QuestionnaireView extends WatchUi.View {
    private var _result as HrvModels.HrvMeasurementResult;
    private var _step as Number = 0;
    private var _values as Array<Number> = [3, 2, 2, 2, 3] as Array<Number>;
    private var _visible as Boolean = false;
    private var _pendingSkip as Method? = null;

    public function initialize(result as HrvModels.HrvMeasurementResult) {
        View.initialize();
        _result = result;
    }

    public function onShow() as Void {
        _visible = true;
        var cb = _pendingSkip;
        if (cb != null) {
            _pendingSkip = null;
            cb.invoke();
        }
    }

    public function onHide() as Void {
        _visible = false;
    }

    public function runWhenVisible(cb as Method) as Void {
        if (_visible) {
            cb.invoke();
        } else {
            _pendingSkip = cb;
        }
    }

    public function setStepAndValue(step as Number, values as Array<Number>) as Void {
        _step = step;
        _values = values;
        WatchUi.requestUpdate();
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

        var header = (Application.loadResource(Rez.Strings.QuestTitle) as String) +
            " " + (_step + 1).toString() + "/5 • " + _result.rmssd.format("%.0f") + "ms";
        dc.setColor(Theme.CYAN, Graphics.COLOR_TRANSPARENT);
        if (Theme.compact(dc)) {
            // Left of the subscreen: just the step, and the BACK action hint.
            Theme.drawFitted(dc, Theme.slot(dc, 0), Graphics.FONT_XTINY, (_step + 1).toString() + "/5", null);
        } else {
            Theme.drawFitted(dc, (h * 0.15f).toNumber(), Graphics.FONT_XTINY, header, null);
        }

        var qLabel = getQuestionLabel(_step);
        dc.setColor(Theme.TEXT, Graphics.COLOR_TRANSPARENT);
        Theme.drawFitted(dc, Theme.compact(dc) ? Theme.slot(dc, 3) : (h * 0.28f).toNumber(), Graphics.FONT_SMALL, qLabel, null);

        var val = _values[_step];
        var valColor = getBarColor(_step, val);

        // 5-segment horizontal picker bar with rounded corners & crisp borders
        var segCount = 5;
        var gap = 6;
        var totalW = (w * 0.72f).toNumber();
        var segW = (totalW - (gap * (segCount - 1))) / segCount;
        var startX = (w - (segW * segCount + gap * (segCount - 1))) / 2;
        var barH = (minDim * 0.095f).toNumber();
        if (barH < 20) { barH = 20; }
        var barY = (Theme.compact(dc) ? Theme.slot(dc, 4) : (h * 0.46f).toNumber()) - (barH / 2);

        for (var i = 0; i < segCount; i++) {
            var x = startX + i * (segW + gap);
            var active = ((i + 1) <= val);
            dc.setColor(active ? valColor : Theme.SURFACE, Graphics.COLOR_TRANSPARENT);
            dc.fillRoundedRectangle(x, barY, segW, barH, 5);
            dc.setPenWidth(1);
            dc.setColor(active ? valColor : Theme.BORDER, Graphics.COLOR_TRANSPARENT);
            dc.drawRoundedRectangle(x, barY, segW, barH, 5);
        }

        // Numeric + descriptive label pill
        var desc = val.toString() + "/5  •  " + getScaleLabel(_step, val);
        Theme.drawPillBadge(
            dc, cx, Theme.compact(dc) ? (Theme.slot(dc, 5) + 2) : (h * 0.62f).toNumber(),
            desc, Theme.SURFACE, valColor, valColor, Graphics.FONT_XTINY
        );

        // Footer hints
        dc.setColor(Theme.MUTED, Graphics.COLOR_TRANSPARENT);
        Theme.drawFitted(dc, Theme.compact(dc) ? Theme.slot(dc, 6) : (h * 0.77f).toNumber(), Graphics.FONT_XTINY, Application.loadResource(Rez.Strings.QuestHint) as String, null);
        var backRes = (_step == 0) ? Rez.Strings.QuestSkip : Rez.Strings.QuestBack;
        Theme.drawFitted(dc, Theme.compact(dc) ? Theme.slot(dc, 1) : (h * 0.86f).toNumber(), Graphics.FONT_XTINY, Application.loadResource(backRes) as String, null);
    }

    private function getQuestionLabel(step as Number) as String {
        if (step == 0) { return Application.loadResource(Rez.Strings.QuestSleep) as String; }
        if (step == 1) { return Application.loadResource(Rez.Strings.QuestFatigue) as String; }
        if (step == 2) { return Application.loadResource(Rez.Strings.QuestSoreness) as String; }
        if (step == 3) { return Application.loadResource(Rez.Strings.QuestStress) as String; }
        return Application.loadResource(Rez.Strings.QuestCondition) as String;
    }

    private function getScaleLabel(step as Number, val as Number) as String {
        if (step == 0 || step == 4) {
            if (val == 1) { return Application.loadResource(Rez.Strings.SleepVeryPoor) as String; }
            if (val == 2) { return Application.loadResource(Rez.Strings.SleepPoor) as String; }
            if (val == 3) { return Application.loadResource(Rez.Strings.SleepOk) as String; }
            if (val == 4) { return Application.loadResource(Rez.Strings.SleepGood) as String; }
            return Application.loadResource(Rez.Strings.SleepGreat) as String;
        }
        if (val == 1) { return Application.loadResource(Rez.Strings.ScaleVeryLow) as String; }
        if (val == 2) { return Application.loadResource(Rez.Strings.ScaleLow) as String; }
        if (val == 3) { return Application.loadResource(Rez.Strings.ScaleModerate) as String; }
        if (val == 4) { return Application.loadResource(Rez.Strings.ScaleHigh) as String; }
        return Application.loadResource(Rez.Strings.ScaleVeryHigh) as String;
    }

    private function getBarColor(step as Number, val as Number) as Number {
        if (step == 0 || step == 4) {
            if (val >= 4) { return Theme.GREEN; }
            if (val == 3) { return Theme.BLUE; }
            if (val == 2) { return Theme.AMBER; }
            return Theme.RED;
        }
        if (val <= 2) { return Theme.GREEN; }
        if (val == 3) { return Theme.AMBER; }
        return Theme.RED;
    }
}
