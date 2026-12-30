import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

class PoorSignalView extends WatchUi.View {
    private var _result as HrvModels.HrvMeasurementResult;

    public function initialize(result as HrvModels.HrvMeasurementResult) {
        View.initialize();
        _result = result;
    }

    private static function part(packed as String, idx as Number) as String {
        var cur = packed;
        for (var i = 0; i < idx; i++) {
            var sep = cur.find("|");
            if (sep == null) {
                return "";
            }
            cur = cur.substring(sep + 1, cur.length()) as String;
        }
        var end = cur.find("|");
        return (end == null) ? cur : (cur.substring(0, end) as String);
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

        Theme.drawPillBadge(
            dc, cx, Theme.compact(dc) ? Theme.slot(dc, 3) : (h * 0.35f).toNumber(),
            primaryReason, Theme.SURFACE, qColor, Theme.TEXT, Graphics.FONT_XTINY
        );

        var packed = uiText(Rez.Strings.PoorSignalHint1);
        Theme.drawLabel(
            dc, Theme.compact(dc) ? Theme.slot(dc, 4) : (h * 0.48f).toNumber(),
            Theme.TEXT, part(packed, 0), null
        );

        var isDirectNonOptical = (_result.sensorType.equals(HrvModels.SRC_ANT)
            || _result.sensorType.equals(HrvModels.SRC_BLE))
            && _result.sensorModel != HrvModels.MODEL_POLAR_VERITY_SENSE;
        var hintTxt = uiText(Rez.Strings.PoorSignalHint2);
        var showSubHint = false;
        if (isDirectNonOptical && _result.shortLongCount >= 2
                && _result.gapCount == 0
                && _result.doubleCount < _result.shortLongCount) {
            hintTxt = part(packed, 1);
            showSubHint = true;
        } else if (_result.gapCount > 0) {
            hintTxt = part(packed, 2);
            showSubHint = true;
        } else if (_result.sensorType.equals(HrvModels.SRC_WATCH)) {
            hintTxt = uiText(Rez.Strings.PoorSignalWatch);
            showSubHint = true;
        }
        Theme.drawLabel(dc, Theme.compact(dc) ? Theme.slot(dc, 5) : (h * 0.61f).toNumber(), Theme.MUTED, hintTxt, null);
        if (!Theme.compact(dc) && showSubHint) {
            Theme.drawFitted(dc, (h * 0.70f).toNumber(), Graphics.FONT_XTINY, uiText(Rez.Strings.PoorSignalHint2), null);
        }

        Theme.drawLabel(dc, Theme.compact(dc) ? Theme.slot(dc, 6) : (h * 0.82f).toNumber(), Theme.CYAN, uiText(Rez.Strings.PoorSignalAction), null);
    }
}
