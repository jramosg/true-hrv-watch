import Toybox.Application;
import Toybox.Application.Storage;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.WatchUi;

(:glance)
class TrueHrvGlanceView extends WatchUi.GlanceView {
    public function initialize() {
        GlanceView.initialize();
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        if (dc has :setAntiAlias) {
            dc.setAntiAlias(true);
        }
        var h = dc.getHeight();
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_BLACK);
        dc.clear();

        var titleColor = 0x00E5FF;
        var dotColor = 0x29B6F6;
        var haloColor = 0x0C3A52;
        var rmssdText = Application.loadResource(Rez.Strings.GlanceReady) as String;
        var scoreText = "";

        try {
            var lastObj = Storage.getValue("hrv_glance_v1");
            if (lastObj instanceof Dictionary) {
                var last = lastObj as Dictionary;
                var rmssdObj = last.get("rmssd");
                var scoreObj = last.get("score");
                var advObj = last.get("advice");
                var rmssd = (rmssdObj instanceof Float) ? (rmssdObj as Float) : ((rmssdObj instanceof Number) ? (rmssdObj as Number).toFloat() : 0.0f);
                var score = (scoreObj instanceof Float) ? (scoreObj as Float) : ((scoreObj instanceof Number) ? (scoreObj as Number).toFloat() : 0.0f);
                var adv = (advObj instanceof Number) ? (advObj as Number) : 0;

                if (adv == 1) {
                    dotColor = 0x00E676;
                    haloColor = 0x0B4F2C;
                } else if (adv == 2) {
                    dotColor = 0xFFB300;
                    haloColor = 0x4D3600;
                } else if (adv == 3) {
                    dotColor = 0xFF5252;
                    haloColor = 0x4D1818;
                } else {
                    dotColor = 0x29B6F6;
                    haloColor = 0x0C3A52;
                }

                rmssdText = rmssd.format("%.0f") + " ms";
                scoreText = "  •  " + score.format("%.1f") + "/10";
            }
        } catch (ex) {
        }

        dc.setColor(titleColor, Graphics.COLOR_TRANSPARENT);
        dc.drawText(6, (h * 0.22f).toNumber(), Graphics.FONT_XTINY, "TrueHRV",
            Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);

        var rowY = (h * 0.66f).toNumber();
        dc.setColor(haloColor, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(12, rowY, 8);
        dc.setColor(dotColor, Graphics.COLOR_TRANSPARENT);
        dc.fillCircle(12, rowY, 5);

        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_TRANSPARENT);
        dc.drawText(26, rowY, Graphics.FONT_SMALL, rmssdText,
            Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);

        if (scoreText.length() > 0) {
            var rw = dc.getTextWidthInPixels(rmssdText, Graphics.FONT_SMALL);
            dc.setColor(0x9E9E9E, Graphics.COLOR_TRANSPARENT);
            dc.drawText(26 + rw, rowY, Graphics.FONT_XTINY, scoreText,
                Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        }
    }
}
