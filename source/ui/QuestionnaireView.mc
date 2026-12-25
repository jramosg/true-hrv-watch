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
    public var steps as Array<Number> = [0, 1, 2, 3, 4] as Array<Number>;
    public var customSlots as Array = [] as Array;
    public var customSel as Array<Number> = [] as Array<Number>;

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

    public function configureSteps(
        s as Array<Number>,
        slots as Array,
        cSel as Array<Number>,
        values as Array<Number>
    ) as Void {
        steps = s;
        customSlots = slots;
        customSel = cSel;
        _step = 0;
        _values = values;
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
        var total = steps.size();
        if (total == 0 || _step >= total) {
            return;
        }
        Theme.drawSubtleBorder(dc, cx, cy, minDim);

        var stepId = steps[_step];
        var stepFrac = (_step + 1).toString() + "/" + total.toString();
        var header = (Application.loadResource(Rez.Strings.QuestTitle) as String) +
            " " + stepFrac + " • " + _result.rmssd.format("%.0f") + "ms";
        dc.setColor(Theme.CYAN, Graphics.COLOR_TRANSPARENT);
        if (Theme.compact(dc)) {
            Theme.drawFitted(dc, Theme.slot(dc, 0), Graphics.FONT_XTINY, stepFrac, null);
        } else {
            Theme.drawFitted(dc, (h * 0.15f).toNumber(), Graphics.FONT_XTINY, header, null);
        }

        var isCustom = (stepId >= 5);
        var qLabel = "";
        var segCount = 5;
        var sel = 0;
        var valColor = Theme.CYAN;
        var desc = "";

        if (!isCustom) {
            qLabel = getQuestionLabel(stepId);
            sel = _values[stepId];
            valColor = getBarColor(stepId, sel);
            desc = sel.toString() + "/5  •  " + getScaleLabel(stepId, sel);
        } else {
            var slot = customSlots[stepId - 5] as Array;
            var opts = slot[2] as Array;
            qLabel = slot[1] as String;
            if (slot.size() >= 4 && slot[3] == 1) {
                qLabel = qLabel + " · " + (Application.loadResource(Rez.Strings.QuestPrevDay) as String);
            }
            segCount = opts.size();
            sel = customSel[stepId - 5];
            if (sel == 0) {
                valColor = Theme.MUTED;
                desc = Application.loadResource(Rez.Strings.QuestSlotSkip) as String;
            } else {
                valColor = Theme.CYAN;
                desc = sel.toString() + "/" + segCount.toString() + " • " + ((opts[sel - 1] as Array)[0] as String);
                var maxW = (w * 0.84f).toNumber() - 28;
                var len = desc.length();
                while (len > 3 && dc.getTextWidthInPixels(desc, Graphics.FONT_XTINY) > maxW) {
                    len -= 1;
                    desc = (desc.substring(0, len - 1) as String) + "..";
                }
            }
        }

        dc.setColor(Theme.TEXT, Graphics.COLOR_TRANSPARENT);
        Theme.drawFitted(dc, Theme.compact(dc) ? Theme.slot(dc, 3) : (h * 0.28f).toNumber(), Graphics.FONT_SMALL, qLabel, null);

        var gap = (segCount > 6) ? 3 : 6;
        var segW = ((w * 0.72f).toNumber() - (gap * (segCount - 1))) / segCount;
        var startX = (w - (segW * segCount + gap * (segCount - 1))) / 2;
        var barH = (minDim * 0.095f).toNumber();
        if (barH < 20) { barH = 20; }
        var barY = (Theme.compact(dc) ? Theme.slot(dc, 4) : (h * 0.46f).toNumber()) - (barH / 2);

        for (var i = 0; i < segCount; i++) {
            var x = startX + i * (segW + gap);
            var active = isCustom ? (sel > 0 && i == sel - 1) : ((i + 1) <= sel);
            dc.setColor(active ? valColor : Theme.SURFACE, Graphics.COLOR_TRANSPARENT);
            dc.fillRoundedRectangle(x, barY, segW, barH, 5);
            dc.setPenWidth(1);
            dc.setColor(active ? valColor : Theme.BORDER, Graphics.COLOR_TRANSPARENT);
            dc.drawRoundedRectangle(x, barY, segW, barH, 5);
        }

        Theme.drawPillBadge(
            dc, cx, Theme.compact(dc) ? (Theme.slot(dc, 5) + 2) : (h * 0.62f).toNumber(),
            desc, Theme.SURFACE, valColor, valColor, Graphics.FONT_XTINY
        );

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
