import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

class TrendsView extends WatchUi.View {
    private var _recent as Array<HrvModels.DailyRecord> = [] as Array<HrvModels.DailyRecord>;
    private var _status as HrvModels.BaselineStatus? = null;
    private var _cacheVersion as Number = -1;
    private var _cacheMetric as Number = -1;

    public function initialize() {
        View.initialize();
    }

    public function onShow() as Void {
        refreshData();
    }

    // Drop the full history before drawing and loading string resources.
    private function refreshData() as Void {
        var ver = HistoryStore.version();
        var metric = AppConfig.getReadinessMetric();
        if (_cacheVersion == ver && _cacheMetric == metric) {
            return;
        }
        _recent = [] as Array<HrvModels.DailyRecord>;
        _status = null;
        var all = HistoryStore.loadAll();
        _recent = HistoryStore.recentOf(all, 14);
        _status = BaselineEngine.computeLatestStatus(all);
        _cacheVersion = ver;
        _cacheMetric = metric;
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

        refreshData();
        var recent = _recent;
        var status = _status;

        // The title counts the plotted points: 7 on 128 KB-class watches, up to 14 elsewhere.
        var shown = recent.size();
        if (shown < 2) {
            shown = (HistoryStore.maxRecords() < 14) ? HistoryStore.maxRecords() : 14;
        }
        // Everything below is drawn on the series the advice is decided on: ln(rMSSD), or
        // ln(rMSSD/RR) under the normalised metric (unless today has no resting HR).
        var metric = (status != null) ? status.metric : HrvModels.METRIC_LN_RMSSD;
        var norm = metric == HrvModels.METRIC_NORMALISED;
        dc.setColor(Theme.CYAN, Graphics.COLOR_TRANSPARENT);
        Theme.drawFitted(dc, (h * 0.15f).toNumber(), Graphics.FONT_SMALL, Lang.format(Application.loadResource(
            norm ? Rez.Strings.TrendsTitleNorm : Rez.Strings.TrendsTitle) as String, [shown]), null);

        if (recent.size() < 2 || status == null) {
            Theme.drawLabel(dc, (h * 0.48f).toNumber(), Theme.MUTED, uiText(Rez.Strings.TrendsNoData), null);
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

        // Each day's value on that series; null for a day it cannot place (no signal, or
        // no resting HR to normalise by), which then has no dot and no say in the 7d line.
        var n = recent.size();
        var vals = new [n] as Array<Float or Null>;
        for (var i = 0; i < n; i++) {
            var r = recent[i];
            if (r.rmssd > 0.0f && (!norm || r.rhr > 0.0f)) {
                vals[i] = BaselineEngine.seriesValue(r, metric);
            }
        }

        // Compute Y range covering points + normal range band
        var minVal = status.decSwcLow - 0.15f;
        var maxVal = status.decSwcHigh + 0.15f;
        for (var i = 0; i < n; i++) {
            var v = vals[i];
            if (v == null) { continue; }
            if (v < minVal) { minVal = v - 0.10f; }
            if (v > maxVal) { maxVal = v + 0.10f; }
        }
        var span = maxVal - minVal;
        if (span < 0.2f) { span = 0.2f; }

        // Shaded 60d normal range band with crisp top/bottom hairlines
        var bandTop = valueToY(status.decSwcHigh, minVal, span, chartY, chartH);
        var bandBot = valueToY(status.decSwcLow, minVal, span, chartY, chartH);
        if (bandBot < bandTop + 6) { bandBot = bandTop + 6; }
        dc.setColor(Theme.BAND_FILL, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(chartX, bandTop, chartW, bandBot - bandTop);
        dc.setPenWidth(1);
        dc.setColor(Theme.BAND_EDGE, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(chartX, bandTop, chartX + chartW, bandTop);
        dc.drawLine(chartX, bandBot, chartX + chartW, bandBot);

        // Pass 1: Smooth 7d rolling baseline polyline
        var prevX = 0;
        var prevY = 0;
        var lineW = (minDim >= 360) ? 3 : 2;
        var started = false;
        for (var i = 0; i < n; i++) {
            var x = chartX + ((n > 1) ? ((i * chartW) / (n - 1)) : (chartW / 2));

            var sum7 = 0.0f;
            var cnt7 = 0;
            var startK = (i - 6 > 0) ? (i - 6) : 0;
            for (var k = startK; k <= i; k++) {
                var vk = vals[k];
                if (vk != null) {
                    sum7 += vk;
                    cnt7 += 1;
                }
            }
            if (cnt7 == 0) { continue; }
            var lineY = valueToY(sum7 / cnt7.toFloat(), minVal, span, chartY, chartH);

            dc.setColor(Theme.BLUE, Graphics.COLOR_TRANSPARENT);
            if (started) {
                dc.setPenWidth(lineW);
                dc.drawLine(prevX, prevY, x, lineY);
            }
            dc.fillCircle(x, lineY, lineW);
            prevX = x;
            prevY = lineY;
            started = true;
        }

        // Pass 2: Daily dots with crisp black cutout rings
        var dotR = minDim / 55;
        if (dotR < 4) { dotR = 4; }
        for (var i = 0; i < n; i++) {
            var v = vals[i];
            if (v == null) { continue; }
            var x = chartX + ((n > 1) ? ((i * chartW) / (n - 1)) : (chartW / 2));
            var ptY = valueToY(v, minVal, span, chartY, chartH);
            dc.setColor(Theme.BG, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(x, ptY, dotR + 2);
            dc.setColor(Theme.adviceColor(recent[i].advice), Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(x, ptY, dotR);
        }

        // Footer
        var footer = "7d: " +
            BaselineEngine.displayValue(status.decBase7, metric) +
            " • " + (uiText(Rez.Strings.TrendsRange)) + ": " +
            BaselineEngine.displayRange(status.decSwcLow, status.decSwcHigh, metric);
        Theme.drawLabel(dc, (h * 0.79f).toNumber(), Theme.MUTED, footer, null);
    }

    private function valueToY(val as Float, minVal as Float, span as Float, chartY as Number, chartH as Number) as Number {
        var frac = (val - minVal) / span;
        if (frac < 0.0f) { frac = 0.0f; }
        if (frac > 1.0f) { frac = 1.0f; }
        return chartY + chartH - (frac * chartH.toFloat()).toNumber();
    }
}
