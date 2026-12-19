import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.WatchUi;

class InsightsView extends WatchUi.View {
    private var _visibleRows as Number = 4;
    private var _insights as Array<InsightsEngine.TagInsight>;
    private var _offset as Number = 0;

    public function initialize() {
        View.initialize();
        _visibleRows = Theme.compactScreen() ? 3 : 4;
        _insights = InsightsEngine.computeTagInsights(HistoryStore.loadAll());
    }

    public function scrollDown() as Boolean {
        if (_offset + _visibleRows < _insights.size()) {
            _offset += 1;
            WatchUi.requestUpdate();
            return true;
        }
        return false;
    }

    public function scrollUp() as Boolean {
        if (_offset > 0) {
            _offset -= 1;
            WatchUi.requestUpdate();
            return true;
        }
        return false;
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

        dc.setColor(Theme.CYAN, Graphics.COLOR_TRANSPARENT);
        Theme.drawFitted(dc, Theme.compact(dc) ? Theme.slot(dc, 0) : (h * 0.145f).toNumber(), Graphics.FONT_SMALL, Application.loadResource(Rez.Strings.InsightsTitle) as String, null);

        var count = _insights.size();
        if (count == 0) {
            dc.setColor(Theme.TEXT, Graphics.COLOR_TRANSPARENT);
            Theme.drawFitted(dc, (h * 0.42f).toNumber(), Graphics.FONT_XTINY, Application.loadResource(Rez.Strings.InsightsEmpty1) as String, null);
            Theme.drawFitted(dc, (h * 0.52f).toNumber(), Graphics.FONT_XTINY, Application.loadResource(Rez.Strings.InsightsEmpty2) as String, null);

            dc.setColor(Theme.MUTED, Graphics.COLOR_TRANSPARENT);
            Theme.drawFitted(dc, (h * 0.67f).toNumber(), Graphics.FONT_XTINY, Application.loadResource(Rez.Strings.InsightsEmptyHint) as String, null);
            return;
        }

        if (!Theme.compact(dc)) {
            dc.setColor(Theme.MUTED, Graphics.COLOR_TRANSPARENT);
            Theme.drawFitted(dc, (h * 0.235f).toNumber(), Graphics.FONT_XTINY, Application.loadResource(Rez.Strings.InsightsSubtitle) as String, null);
        }

        // Wider rows on the 454 px AMOLED watches so a tag label never meets its value.
        var wide = (minDim >= 400);
        var leftX = (w * (wide ? 0.10f : 0.13f)).toNumber();
        var rightX = (w * (wide ? 0.90f : 0.87f)).toNumber();
        var y = Theme.compact(dc) ? Theme.slot(dc, 3) : (h * 0.35f).toNumber();
        var rowStep = Theme.compact(dc) ? (Theme.slot(dc, 1) - Theme.slot(dc, 0)) : (h * 0.125f).toNumber();
        var hasLowSample = false;

        for (var i = 0; i < _visibleRows; i++) {
            var idx = _offset + i;
            if (idx >= count) {
                break;
            }
            var item = _insights[idx];
            if (item.lowSample) {
                hasLowSample = true;
            }

            var tagLabel = Theme.insightTagLabel(item.tagMask);
            dc.setColor(Theme.TEXT, Graphics.COLOR_TRANSPARENT);
            dc.drawText(leftX, y, Graphics.FONT_XTINY, tagLabel,
                Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);

            var pctInt = Math.round(item.effectPct).toNumber();
            var pctStr = (pctInt > 0) ? ("+" + pctInt.toString() + "%") : (pctInt.toString() + "%");
            var sampleStr = " (n=" + item.nTagged.toString() + ")" + (item.lowSample ? "*" : "");
            var rightTxt = pctStr + sampleStr;

            dc.setColor(Theme.effectColor(item.effectPct), Graphics.COLOR_TRANSPARENT);
            dc.drawText(rightX, y, Graphics.FONT_XTINY, rightTxt,
                Graphics.TEXT_JUSTIFY_RIGHT | Graphics.TEXT_JUSTIFY_VCENTER);

            if (i < _visibleRows - 1 && (idx + 1) < count) {
                Theme.drawDivider(dc, leftX, rightX, y + (rowStep / 2));
            }
            y += rowStep;
        }

        if (hasLowSample) {
            dc.setColor(Theme.AMBER, Graphics.COLOR_TRANSPARENT);
            Theme.drawFitted(dc, Theme.compact(dc) ? Theme.slot(dc, 6) : (h * 0.855f).toNumber(), Graphics.FONT_XTINY, Application.loadResource(Rez.Strings.InsightsLowSample) as String, null);
        } else {
            dc.setColor(Theme.MUTED, Graphics.COLOR_TRANSPARENT);
            Theme.drawFitted(dc, Theme.compact(dc) ? Theme.slot(dc, 6) : (h * 0.855f).toNumber(), Graphics.FONT_XTINY, Application.loadResource(Rez.Strings.InsightsAssocNote) as String, null);
        }
    }
}
