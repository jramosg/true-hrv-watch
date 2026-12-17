import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

class TrendsView extends WatchUi.View {
    public function initialize() {
        View.initialize();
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

        var all = HistoryStore.loadAll();
        var recent = HistoryStore.recentOf(all, 14);
        var status = BaselineEngine.computeLatestStatus(all);

        // The title counts the plotted points: 7 on 128 KB-class watches, up to 14 elsewhere.
        var shown = recent.size();
        if (shown < 2) {
            shown = (HistoryStore.maxRecords() < 14) ? HistoryStore.maxRecords() : 14;
        }
        dc.setColor(Theme.CYAN, Graphics.COLOR_TRANSPARENT);
        Theme.drawFitted(dc, (h * 0.15f).toNumber(), Graphics.FONT_SMALL, Lang.format(Application.loadResource(Rez.Strings.TrendsTitle) as String, [shown]), null);

        if (recent.size() < 2 || status == null) {
            dc.setColor(Theme.MUTED, Graphics.COLOR_TRANSPARENT);
            Theme.drawFitted(dc, (h * 0.48f).toNumber(), Graphics.FONT_XTINY, Application.loadResource(Rez.Strings.TrendsNoData) as String, null);
            return;
        }

        // Chart bounds
        var chartX = (w * 0.14f).toNumber();
        var chartW = (w * 0.72f).toNumber();
        var chartY = (h * 0.27f).toNumber();
        var chartH = (h * 0.44f).toNumber();
        var belowSub = Theme.subscreenBottom();
        if (chartY < belowSub) {
            chartH -= belowSub - chartY;
            chartY = belowSub;
        }

        // Compute Y range covering points + SWC band
        var minVal = status.swcLow - 0.15f;
        var maxVal = status.swcHigh + 0.15f;
        for (var i = 0; i < recent.size(); i++) {
            var v = recent[i].lnRmssd;
            if (v < minVal) { minVal = v - 0.10f; }
            if (v > maxVal) { maxVal = v + 0.10f; }
        }
        var span = maxVal - minVal;
        if (span < 0.2f) { span = 0.2f; }

        // Shaded 60d normal range band with crisp top/bottom hairlines
        var bandTop = valueToY(status.swcHigh, minVal, span, chartY, chartH);
        var bandBot = valueToY(status.swcLow, minVal, span, chartY, chartH);
        if (bandBot < bandTop + 6) { bandBot = bandTop + 6; }
        dc.setColor(Theme.BAND_FILL, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(chartX, bandTop, chartW, bandBot - bandTop);
        dc.setPenWidth(1);
        dc.setColor(Theme.BAND_EDGE, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(chartX, bandTop, chartX + chartW, bandTop);
        dc.drawLine(chartX, bandBot, chartX + chartW, bandBot);

        // Pass 1: Smooth 7d rolling baseline polyline
        var n = recent.size();
        var prevX = 0;
        var prevY = 0;
        var lineW = (minDim >= 360) ? 3 : 2;
        for (var i = 0; i < n; i++) {
            var x = chartX + ((n > 1) ? ((i * chartW) / (n - 1)) : (chartW / 2));

            var sum7 = 0.0f;
            var cnt7 = 0;
            var startK = (i - 6 > 0) ? (i - 6) : 0;
            for (var k = startK; k <= i; k++) {
                if (recent[k].rmssd > 0.0f) {
                    sum7 += recent[k].lnRmssd;
                    cnt7 += 1;
                }
            }
            var avg7 = (cnt7 > 0) ? (sum7 / cnt7.toFloat()) : recent[i].lnRmssd;
            var lineY = valueToY(avg7, minVal, span, chartY, chartH);

            dc.setColor(Theme.BLUE, Graphics.COLOR_TRANSPARENT);
            if (i > 0) {
                dc.setPenWidth(lineW);
                dc.drawLine(prevX, prevY, x, lineY);
            }
            dc.fillCircle(x, lineY, lineW);
            prevX = x;
            prevY = lineY;
        }

        // Pass 2: Daily ln(rMSSD) dots with crisp black cutout rings
        var dotR = minDim / 55;
        if (dotR < 4) { dotR = 4; }
        for (var i = 0; i < n; i++) {
            var x = chartX + ((n > 1) ? ((i * chartW) / (n - 1)) : (chartW / 2));
            var ptY = valueToY(recent[i].lnRmssd, minVal, span, chartY, chartH);
            dc.setColor(Theme.BG, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(x, ptY, dotR + 2);
            dc.setColor(Theme.adviceColor(recent[i].advice), Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(x, ptY, dotR);
        }

        // Footer
        var footer = (Application.loadResource(Rez.Strings.TrendsBase7d) as String) + ": " + status.baseline7d.format("%.2f") +
            " • " + (Application.loadResource(Rez.Strings.TrendsRange) as String) + ": " +
            status.swcLow.format("%.2f") + "-" + status.swcHigh.format("%.2f");
        dc.setColor(Theme.MUTED, Graphics.COLOR_TRANSPARENT);
        Theme.drawFitted(dc, (h * 0.79f).toNumber(), Graphics.FONT_XTINY, footer, null);
    }

    private function valueToY(val as Float, minVal as Float, span as Float, chartY as Number, chartH as Number) as Number {
        var frac = (val - minVal) / span;
        if (frac < 0.0f) { frac = 0.0f; }
        if (frac > 1.0f) { frac = 1.0f; }
        return chartY + chartH - (frac * chartH.toFloat()).toNumber();
    }
}
