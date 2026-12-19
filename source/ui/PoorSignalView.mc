import Toybox.Application;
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
        Theme.drawFitted(dc, Theme.compact(dc) ? Theme.slot(dc, 0) : (h * 0.19f).toNumber(), Graphics.FONT_SMALL, Application.loadResource(Rez.Strings.PoorSignalTitle) as String, null);

        var artTxt = _result.artifactPct.format("%.1f") + "% " +
            (Application.loadResource(Rez.Strings.PoorSignalArtifacts) as String);
        var beatsLabel = Application.loadResource(Rez.Strings.PoorSignalValidBeats) as String;
        var beatsTxt = (_result.validBeats < 20)
            ? ((Application.loadResource(Rez.Strings.PoorSignalOnly) as String) + " " +
                _result.validBeats.toString() + " " + beatsLabel)
            : (_result.validBeats.toString() + " " + beatsLabel);

        var lowBeatsOnly = (_result.validBeats < 20 && _result.artifactPct <= 10.0f);
        var primaryReason = lowBeatsOnly ? beatsTxt : artTxt;
        var secondaryReason = lowBeatsOnly ? artTxt : beatsTxt;

        Theme.drawPillBadge(
            dc, cx, Theme.compact(dc) ? Theme.slot(dc, 3) : (h * 0.35f).toNumber(),
            primaryReason, Theme.SURFACE, qColor, Theme.TEXT, Graphics.FONT_XTINY
        );

        dc.setColor(Theme.TEXT, Graphics.COLOR_TRANSPARENT);
        Theme.drawFitted(dc, Theme.compact(dc) ? Theme.slot(dc, 4) : (h * 0.48f).toNumber(), Graphics.FONT_XTINY, secondaryReason, null);

        dc.setColor(Theme.MUTED, Graphics.COLOR_TRANSPARENT);
        Theme.drawFitted(dc, Theme.compact(dc) ? Theme.slot(dc, 5) : (h * 0.60f).toNumber(), Graphics.FONT_XTINY, Application.loadResource(Rez.Strings.PoorSignalHint1) as String, null);
        if (!Theme.compact(dc)) {
            Theme.drawFitted(dc, (h * 0.69f).toNumber(), Graphics.FONT_XTINY, Application.loadResource(Rez.Strings.PoorSignalHint2) as String, null);
        }

        dc.setColor(Theme.CYAN, Graphics.COLOR_TRANSPARENT);
        Theme.drawFitted(dc, Theme.compact(dc) ? Theme.slot(dc, 6) : (h * 0.82f).toNumber(), Graphics.FONT_XTINY, Application.loadResource(Rez.Strings.PoorSignalAction) as String, null);
    }
}
