import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Time;
import Toybox.WatchUi;

// Home views are recreated; the retry runs once per launch. The request
// keeps its IntervalsSync alive while in flight, nothing else holds it.
var gIntervalsRetried as Boolean = false;

class HomeView extends WatchUi.View {
    // Readings this recent that never reached Intervals.icu are sent again
    // when the app opens; older ones only from the settings menu.
    private const RETRY_WINDOW_SEC = 2 * 86400;

    private var _latest as HrvModels.DailyRecord? = null;
    private var _status as HrvModels.BaselineStatus? = null;
    private var _consistency as InsightsEngine.ConsistencyStats? = null;
    private var _cacheVersion as Number = -1;
    private var _cacheMetric as Number = -1;
    private var _cacheDate as String = "";

    public function initialize() {
        View.initialize();
    }

    // A reading whose upload failed (phone away, no signal) stays queued;
    // opening the home screen is the cheap moment to try again. Intervals.icu
    // is tried once per launch, before any new reading can be in flight.
    public function onShow() as Void {
        refreshMetrics();
        Cloud.go(Cloud.OP_FLUSH, null, null);
        if (!gIntervalsRetried && AppConfig.isIntervalsEnabled()) {
            gIntervalsRetried = true;
            new IntervalsSync().syncNextUnsynced(null, Time.now().value() - RETRY_WINDOW_SEC);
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

        refreshMetrics();
        var latest = _latest;
        var status = _status;
        var consistency = _consistency;

        var ringColor = (status != null) ? Theme.adviceColor(status.adviceCode) : Theme.BLUE;
        var ringProgress = (latest != null) ? (latest.score / 10.0f) : 0.25f;
        var penW = (minDim * 0.032f).toNumber();
        if (penW < 6) { penW = 6; }
        Theme.drawProgressRing(dc, cx, cy, (minDim / 2) - penW, penW, ringProgress, ringColor);

        // Top cyan header
        var isOrtho = (AppConfig.getProtocolType() == HrvModels.PROTOCOL_ORTHO);
        var protoLabel = isOrtho
            ? (uiText(Rez.Strings.ProtoOrthoShort))
            : (uiText(Rez.Strings.ProtoMorningShort));

        // The 454 px AMOLED watches only have room for the protocol label here.
        var compact = Theme.compact(dc);
        var hasData = (latest != null && status != null);
        if (!(compact && hasData)) {
            dc.setColor(Theme.CYAN, Graphics.COLOR_TRANSPARENT);
            var headerY = (h * 0.15f).toNumber();
            Theme.drawFitted(dc, headerY, Graphics.FONT_XTINY,
                (Theme.isWide(minDim)) ? protoLabel : ("TrueHRV • " + protoLabel),
                protoLabel);
        }

        if (latest == null || status == null || consistency == null) {
            Theme.drawEcgPulse(dc, cx, (h * 0.38f).toNumber(), (w * 0.56f).toNumber(), (h * 0.09f).toNumber(), Theme.GREEN);

            dc.setColor(Theme.TEXT, Graphics.COLOR_TRANSPARENT);
            Theme.drawFitted(dc, (h * 0.55f).toNumber(), Graphics.FONT_SMALL, uiText(Rez.Strings.HomeNoData), null);

            Theme.drawLabel(dc, (h * 0.67f).toNumber(), Theme.MUTED, Application.loadResource(AppConfig.getSensorMode() == HrvModels.SENSOR_WATCH
                    ? Rez.Strings.SetModeWatch : Rez.Strings.HomeNoDataSub) as String,
                uiText(Rez.Strings.HomeStartCue));
        } else {
            // Readiness headline
            Theme.drawLabel(dc, compact ? Theme.slot(dc, 0) : (h * 0.24f).toNumber(), ringColor, Theme.adviceTitle(status.adviceCode), null);

            // Hero metric: large digit + crisp " ms"
            Theme.drawHeroMetric(
                dc, cx, compact ? Theme.slot(dc, 3) : (h * 0.38f).toNumber(),
                latest.rmssd.format("%.0f"), " ms",
                Theme.TEXT, Theme.TEXT, minDim
            );

            // Score + RHR row
            var subLine = latest.score.format("%.1f") + "/10  •  " + latest.rhr.format("%.0f") + " bpm";
            Theme.drawLabel(dc, compact ? Theme.slot(dc, 4) : (h * 0.52f).toNumber(), Theme.MUTED, subLine, null);

            // 7d baseline vs 60d normal range bar
            drawBaselineBar(dc, w, h, minDim, status);

            // 14-day consistency indicator (amber when < 5 of last 7 days).
            // Watches that keep fewer than 14 records show the last 7 days.
            var shortWin = (HistoryStore.maxRecords() < InsightsEngine.CONSISTENCY_WINDOW_DAYS);
            var consTxt = (shortWin ? consistency.days7 : consistency.days14).toString() + "/" +
                (shortWin ? InsightsEngine.CONSISTENCY_RECENT_DAYS : InsightsEngine.CONSISTENCY_WINDOW_DAYS).toString() + " " +
                (uiText(Rez.Strings.HomeDaysLabel));
            dc.setColor(consistency.isLowConsistency ? Theme.AMBER : Theme.MUTED, Graphics.COLOR_TRANSPARENT);
            if (compact) {
                // The protocol row is left out here; this takes its place.
                Theme.drawFitted(dc, Theme.slot(dc, 1), Graphics.FONT_XTINY, consTxt, null);
            } else {
                Theme.drawFitted(dc, (h * ((Theme.isWide(minDim)) ? 0.775f : 0.785f)).toNumber(), Graphics.FONT_XTINY, consTxt, null);
            }
        }

        // Bottom Start Cue
        Theme.drawLabel(dc, compact ? Theme.slot(dc, 6) : (h * ((Theme.isWide(minDim)) ? 0.85f : 0.865f)).toNumber(), Theme.GREEN, uiText(Rez.Strings.HomeStartCue), null);
    }

    // Drop the loaded history before drawing and loading string resources.
    private function refreshMetrics() as Void {
        var ver = HistoryStore.version();
        var metric = AppConfig.getReadinessMetric();
        var todayKey = HistoryStore.formatDateKey(Time.now());
        if (_cacheVersion == ver && _cacheMetric == metric && _cacheDate.equals(todayKey)) {
            return;
        }
        _latest = null;
        _status = null;
        _consistency = null;
        var history = HistoryStore.loadAll();
        if (history.size() > 0) {
            var latest = history[history.size() - 1];
            _latest = latest;
            _status = BaselineEngine.evaluate(latest, history);
            _consistency = InsightsEngine.computeConsistency(history, todayKey);
        }
        _cacheVersion = ver;
        _cacheMetric = metric;
        _cacheDate = todayKey;
    }

    private function drawBaselineBar(
        dc as Graphics.Dc,
        w as Number,
        h as Number,
        minDim as Number,
        status as HrvModels.BaselineStatus
    ) as Void {
        var barW = (w * 0.64f).toNumber();
        var barX = (w - barW) / 2;
        var barH = (minDim * 0.055f).toNumber();
        if (barH < 12) { barH = 12; }
        var compact = Theme.compact(dc);
        var barY = compact ? (Theme.slot(dc, 5) - (barH / 2)) : (h * 0.60f).toNumber();
        var rad = barH / 2;

        dc.setColor(Theme.SURFACE, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(barX, barY, barW, barH, rad);

        // Normal range centered in middle 50% of gauge (0.25..0.75)
        var normX = barX + (barW * 0.25f).toNumber();
        var normW = (barW * 0.50f).toNumber();
        dc.setColor(Theme.BAND_FILL, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(normX, barY + 1, normW, barH - 2, rad - 1);

        // Crisp border around gauge pill
        dc.setPenWidth(1);
        dc.setColor(Theme.BORDER, Graphics.COLOR_TRANSPARENT);
        dc.drawRoundedRectangle(barX, barY, barW, barH, rad);

        // Map the 7d mean onto the normal range of the series the advice is decided on
        var span = status.decSwcHigh - status.decSwcLow;
        if (span < 0.05f) {
            span = 0.05f;
        }
        var rel = (status.decBase7 - status.decSwcLow) / span;
        var posFrac = 0.25f + (rel * 0.50f);
        if (posFrac < 0.08f) { posFrac = 0.08f; }
        if (posFrac > 0.92f) { posFrac = 0.92f; }

        var markerX = barX + (barW * posFrac).toNumber();
        var markerY = barY + (barH / 2);
        var dotR = (barH / 2) - 1;
        if (dotR < 4) { dotR = 4; }

        // Layered glowing marker dot
        dc.setColor(Theme.adviceHalo(status.adviceCode), Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(markerX, markerY, dotR + 3);
        dc.setColor(Theme.adviceColor(status.adviceCode), Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(markerX, markerY, dotR);
        if (dotR >= 5) {
            dc.setColor(Theme.TEXT, Graphics.COLOR_TRANSPARENT);
            dc.fillCircle(markerX - 1, markerY - 1, 1);
        }

        if (compact) { return; }
        var daysTxt = (uiText(Rez.Strings.HomeBaselineLabel)) + ": " +
            BaselineEngine.displayValue(status.decBase7, status.metric) +
            " (" + status.daysCollected.toString() + "d)";
        dc.setColor(Theme.MUTED, Graphics.COLOR_TRANSPARENT);
        dc.drawText(w / 2, barY + barH + (h * 0.048f).toNumber(), Graphics.FONT_XTINY, daysTxt,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }
}
