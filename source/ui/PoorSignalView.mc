import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

class PoorSignalView extends WatchUi.View {
    private var _result as HrvModels.HrvMeasurementResult;

    public function initialize(result as HrvModels.HrvMeasurementResult) {
        View.initialize();
        _result = result;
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

        var qColor = Theme.qualityColor(HrvModels.QUALITY_POOR);
        dc.setColor(qColor, Graphics.COLOR_TRANSPARENT);
        Theme.drawFitted(dc, Theme.compact(dc) ? Theme.slot(dc, 0) : (h * 0.19f).toNumber(), Graphics.FONT_SMALL, uiText(Rez.Strings.PoorSignalTitle), null);

        var artTxt = _result.artifactPct.format("%.1f") + "% " +
            (uiText(Rez.Strings.PoorSignalArtifacts));
        var beatsLabel = uiText(Rez.Strings.PoorSignalValidBeats);
        var beatsTxt = (_result.validBeats < 20)
            ? ((uiText(Rez.Strings.PoorSignalOnly)) + " " +
                _result.validBeats.toString() + " " + beatsLabel)
            : (_result.validBeats.toString() + " " + beatsLabel);

        var lowBeatsOnly = (_result.validBeats < 20 && _result.artifactPct <= 10.0f);
        var primaryReason = lowBeatsOnly ? beatsTxt : artTxt;
        var secondaryReason = lowBeatsOnly ? artTxt : beatsTxt;

        Theme.drawPillBadge(
            dc, cx, Theme.compact(dc) ? Theme.slot(dc, 3) : (h * 0.35f).toNumber(),
            primaryReason, Theme.SURFACE, qColor, Theme.TEXT, Graphics.FONT_XTINY
        );

        Theme.drawLabel(dc, Theme.compact(dc) ? Theme.slot(dc, 4) : (h * 0.48f).toNumber(), Theme.TEXT, secondaryReason, null);

        var hint = _result.sensorType.equals(HrvModels.SRC_WATCH)
            ? Rez.Strings.PoorSignalWatch : Rez.Strings.PoorSignalHint1;
        Theme.drawLabel(dc, Theme.compact(dc) ? Theme.slot(dc, 5) : (h * 0.60f).toNumber(), Theme.MUTED, uiText(hint), null);
        if (!Theme.compact(dc)) {
            Theme.drawFitted(dc, (h * 0.69f).toNumber(), Graphics.FONT_XTINY, uiText(Rez.Strings.PoorSignalHint2), null);
        }

        Theme.drawLabel(dc, Theme.compact(dc) ? Theme.slot(dc, 6) : (h * 0.82f).toNumber(), Theme.CYAN, uiText(Rez.Strings.PoorSignalAction), null);
    }
}
