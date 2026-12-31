import Toybox.Application;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;
import Toybox.WatchUi;

module Theme {
    function drawLabel(dc as Graphics.Dc, y as Number, color as Number,
            text as String, alt as String?) as Void {
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        drawFitted(dc, y, Graphics.FONT_XTINY, text, alt);
    }

    (:regular)
    function isWide(minDim as Number) as Boolean { return minDim >= 400; }

    (:lowmem)
    function isWide(minDim as Number) as Boolean { return false; }

    // Only the Solar layout changes its palette at runtime.
    const BG = 0x000000;
    (:solar)
    var SURFACE as Number = 0x161B22;
    (:nosolar)
    const SURFACE = 0x161B22;
    (:solar)
    var TRACK as Number = 0x262E38;
    (:nosolar)
    const TRACK = 0x262E38;
    (:solar)
    var DIVIDER as Number = 0x232C36;
    (:nosolar)
    const DIVIDER = 0x232C36;
    (:solar)
    var BORDER as Number = 0x3A4552;
    (:nosolar)
    const BORDER = 0x3A4552;
    (:solar)
    var SUBTLE_RING as Number = 0x1B222A;
    (:nosolar)
    const SUBTLE_RING = 0x1B222A;
    (:solar)
    var BAND_FILL as Number = 0x11382C;
    (:nosolar)
    const BAND_FILL = 0x11382C;
    (:solar)
    var BAND_EDGE as Number = 0x1E5E49;
    (:nosolar)
    const BAND_EDGE = 0x1E5E49;
    (:solar)
    var HALO_GREEN as Number = 0x0C4A2E;
    (:nosolar)
    const HALO_GREEN = 0x0C4A2E;
    const TEXT = 0xFFFFFF;

    // The printed ring around a subscreen reaches this far past its box.
    const SUB_RING = 10;

    (:solar)
    var MUTED as Number = 0x9E9E9E;
    (:nosolar)
    const MUTED = 0x9E9E9E;
    (:solar)
    var GREEN as Number = 0x00E676;
    (:nosolar)
    const GREEN = 0x00E676;
    (:solar)
    var AMBER as Number = 0xFFB300;
    (:nosolar)
    const AMBER = 0xFFB300;
    (:solar)
    var RED as Number = 0xFF5252;
    (:nosolar)
    const RED = 0xFF5252;
    (:solar)
    var BLUE as Number = 0x29B6F6;
    (:nosolar)
    const BLUE = 0x29B6F6;
    (:solar)
    var CYAN as Number = 0x00E5FF;
    (:nosolar)
    const CYAN = 0x00E5FF;

    (:solar)
    var semiOctagon as Boolean = false;
    (:nosolar)
    const semiOctagon = false;

    // Monochrome (1 bit) screens, the Instinct line: every colour is drawn
    // black or white, so a grey or an accent colour can vanish into the
    // background. Keep the black fills and use white for the rest.
    // Call once at start.
    (:solar)
    function adaptToDisplay() as Void {
        semiOctagon = System.getDeviceSettings().screenShape
            == System.SCREEN_SHAPE_SEMI_OCTAGON;
        if (!semiOctagon) {
            return;
        }
        SURFACE = 0x000000;
        TRACK = 0x000000;
        SUBTLE_RING = 0x000000;
        BAND_FILL = 0x000000;
        HALO_GREEN = 0x000000;
        DIVIDER = TEXT;
        BORDER = TEXT;
        BAND_EDGE = TEXT;
        MUTED = TEXT;
        GREEN = TEXT;
        AMBER = TEXT;
        RED = TEXT;
        BLUE = TEXT;
        CYAN = TEXT;
    }

    // Short screens (the 176 px Instinct): the system font is 23 px tall
    // there, so a view draws its rows in fixed slots, not at fractions of h.
    (:solar)
    function compact(dc as Graphics.Dc) as Boolean {
        return dc.getHeight() < 200;
    }

    // Same test, for code that has no `dc` (a view's initialize).
    (:solar)
    function compactScreen() as Boolean {
        return System.getDeviceSettings().screenHeight < 200;
    }

    // Centre line of row `i` (0..6) on a compact screen: 17, 40 .. 158 px.
    (:solar)
    function slot(dc as Graphics.Dc, i as Number) as Number {
        var h = dc.getHeight();
        return (h * 0.097f).toNumber() + ((i * h * 0.1335f).toNumber());
    }

    // First row below the subscreen (Instinct), or 0 when there is none.
    (:solar)
    function subscreenBottom() as Number {
        if (WatchUi has :getSubscreen) {
            var sub = WatchUi.getSubscreen();
            if (sub != null) {
                return sub.y + sub.height + SUB_RING + 2;
            }
        }
        return 0;
    }

    // Horizontal space [x0, x1] where text whose centre line is at row `y`
    // and whose height is `fh` can be drawn. Round screens: the chord of the
    // circle. Other shapes: the full width, minus the cut corners. Where a
    // subscreen (Instinct) overlaps the rows, the span stops before it.
    (:solar)
    function textSpan(
        dc as Graphics.Dc,
        y as Number,
        fh as Number
    ) as Array<Number> {
        var w = dc.getWidth();
        var h = dc.getHeight();
        var margin = (w * 0.03f).toNumber();
        var x0 = margin;
        var x1 = w - margin;
        var top = y - (fh / 2);
        var bottom = y + (fh / 2);
        if (System.getDeviceSettings().screenShape
            == System.SCREEN_SHAPE_ROUND) {
            // The chord at the row's centre line, less a margin for the ring.
            var r = w / 2;
            var dy = (y - (h / 2)).abs().toFloat();
            var half = (dy >= r) ? 0 : Math.sqrt((r * r) - (dy * dy)).toNumber();
            var ring = (w * 0.03f).toNumber();
            x0 = (w / 2) - half + margin + ring;
            x1 = (w / 2) + half - margin - ring;
        } else {
            // The semi-octagon's lower corners are cut deeper than its upper ones.
            var cutTop = (w * 0.12f).toNumber();
            var cutBottom = (w * 0.14f).toNumber();
            var inset = cutTop - top;
            if (bottom - (h - cutBottom) > inset) { inset = bottom - (h - cutBottom); }
            if (inset > 0) {
                x0 += inset;
                x1 -= inset;
            }
        }
        if (WatchUi has :getSubscreen) {
            var sub = WatchUi.getSubscreen();
            if (sub != null && bottom > sub.y - SUB_RING
                && top < sub.y + sub.height + SUB_RING) {
                if (sub.x + (sub.width / 2) > w / 2) {
                    var edge = sub.x - SUB_RING - margin;
                    x1 = (edge < x1) ? edge : x1;
                } else {
                    var edge = sub.x + sub.width + SUB_RING + margin;
                    x0 = (edge > x0) ? edge : x0;
                }
            }
        }
        return [x0, x1] as Array<Number>;
    }

    // Draw `text` centred in the free span of row `y`. If it does not fit, try
    // in this order: `alt` (may be null), the same text in the smallest font,
    // two lines split at the space nearest the middle, then cut with "..".
    (:solar)
    function drawFitted(
        dc as Graphics.Dc,
        y as Number,
        font as Graphics.FontType,
        text as String,
        alt as String or Null
    ) as Void {
        var small = Graphics.FONT_XTINY;
        var fh = dc.getFontHeight(font);
        var span = textSpan(dc, y, fh);
        var maxW = span[1] - span[0];
        var cx = (span[0] + span[1]) / 2;
        var just = Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER;
        var cands = (alt != null) ? [text, alt] : [text];
        for (var i = 0; i < cands.size(); i++) {
            if (dc.getTextWidthInPixels(cands[i], font) <= maxW) {
                dc.drawText(cx, y, font, cands[i], just);
                return;
            }
        }
        var t = (alt != null) ? alt : text;
        if (!compact(dc)) {
            // Round and roomy screens: as before, draw it and let it overrun.
            dc.drawText(cx, y, font, t, just);
            return;
        }
        if (dc.getTextWidthInPixels(t, small) <= maxW) {
            dc.drawText(cx, y, small, t, just);
            return;
        }
        var sh = dc.getFontHeight(small);
        var mid = t.length() / 2;
        var cut = -1;
        for (var k = 0; k < t.length(); k++) {
            if (t.substring(k, k + 1).equals(" ")
                && (cut < 0 || (k - mid).abs() < (cut - mid).abs())) {
                cut = k;
            }
        }
        if (cut > 0) {
            var l1 = t.substring(0, cut);
            var l2 = t.substring(cut + 1, t.length());
            var s2 = textSpan(dc, y + (sh / 2), sh);
            if (dc.getTextWidthInPixels(l1, small) <= maxW
                && dc.getTextWidthInPixels(l2, small) <= s2[1] - s2[0]) {
                dc.drawText(cx, y - (sh / 2), small, l1, just);
                dc.drawText((s2[0] + s2[1]) / 2, y + (sh / 2), small, l2, just);
                return;
            }
        }
        while (t.length() > 3 && dc.getTextWidthInPixels(t + "..", small) > maxW) {
            t = t.substring(0, t.length() - 1);
        }
        dc.drawText(cx, y, small, t + "..", just);
    }

    function enableAA(dc as Graphics.Dc) as Void {
        if (dc has :setAntiAlias) {
            dc.setAntiAlias(true);
        }
    }

    function prepareCanvas(dc as Graphics.Dc, withBorder as Boolean) as Array<Number> {
        enableAA(dc);
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;
        var cy = h / 2;
        var minDim = (w < h) ? w : h;
        dc.setColor(BG, BG);
        dc.clear();
        if (withBorder) {
            drawSubtleBorder(dc, cx, cy, minDim);
        }
        return [w, h, cx, cy, minDim] as Array<Number>;
    }

    function adviceColor(code as Number) as Number {
        if (code == HrvModels.ADVICE_GREEN) { return GREEN; }
        if (code == HrvModels.ADVICE_AMBER) { return AMBER; }
        if (code == HrvModels.ADVICE_RED) { return RED; }
        return BLUE;
    }

    function adviceHalo(code as Number) as Number {
        if (code == HrvModels.ADVICE_GREEN) { return 0x0B4F2C; }
        if (code == HrvModels.ADVICE_AMBER) { return 0x4D3600; }
        if (code == HrvModels.ADVICE_RED) { return 0x4D1818; }
        return 0x0C3A52;
    }

    function adviceTitle(code as Number) as String {
        if (code == HrvModels.ADVICE_GREEN) { return uiText(Rez.Strings.AdviceGreenTitle); }
        if (code == HrvModels.ADVICE_AMBER) { return uiText(Rez.Strings.AdviceAmberTitle); }
        if (code == HrvModels.ADVICE_RED) { return uiText(Rez.Strings.AdviceRedTitle); }
        return uiText(Rez.Strings.AdviceBuildingTitle);
    }

    function adviceDesc(code as Number) as String {
        if (code == HrvModels.ADVICE_GREEN) { return uiText(Rez.Strings.AdviceGreenDesc); }
        if (code == HrvModels.ADVICE_AMBER) { return uiText(Rez.Strings.AdviceAmberDesc); }
        if (code == HrvModels.ADVICE_RED) { return uiText(Rez.Strings.AdviceRedDesc); }
        return uiText(Rez.Strings.AdviceBuildingDesc);
    }

    // The advice line, or the reason when the reason needs its own words.
    function statusDesc(status as HrvModels.BaselineStatus) as String {
        if (status.reasonCode == HrvModels.REASON_HIGH_HRV_LOW_HR) {
            return uiText(Rez.Strings.AdviceHighHrvLowHrDesc);
        }
        return adviceDesc(status.adviceCode);
    }

    // A shorter advice line for screens where statusDesc does not fit, or null.
    function statusDescShort(status as HrvModels.BaselineStatus) as String or Null {
        if (status.reasonCode == HrvModels.REASON_HIGH_HRV_LOW_HR) {
            return uiText(Rez.Strings.AdviceHighHrvLowHrShort);
        }
        return null;
    }

    function qualityLabel(q as Number) as String {
        if (q == HrvModels.QUALITY_GOOD) { return uiText(Rez.Strings.QualityGood); }
        if (q == HrvModels.QUALITY_FAIR) { return uiText(Rez.Strings.QualityFair); }
        return uiText(Rez.Strings.QualityPoor);
    }

    function qualityColor(q as Number) as Number {
        if (q == HrvModels.QUALITY_GOOD) { return GREEN; }
        if (q == HrvModels.QUALITY_FAIR) { return AMBER; }
        return RED;
    }

    function rangePosLabel(pos as Number) as String {
        if (pos > 0) { return uiText(Rez.Strings.SummaryRangeAbove); }
        if (pos < 0) { return uiText(Rez.Strings.SummaryRangeBelow); }
        return uiText(Rez.Strings.SummaryRangeWithin);
    }

    function rangePosColor(pos as Number) as Number {
        if (pos > 0) { return CYAN; }
        if (pos < 0) { return AMBER; }
        return MUTED;
    }

    (:insights)
    function insightTagLabel(mask as Number) as String {
        if (mask == HrvModels.TAG_ALCOHOL) { return "Alcohol"; }
        if (mask == HrvModels.TAG_TRAVEL) { return uiText(Rez.Strings.TagTravel); }
        if (mask == HrvModels.TAG_HARD_TRAIN) { return uiText(Rez.Strings.InsightsTagHard); }
        if (mask == HrvModels.TAG_LATE_MEAL) { return uiText(Rez.Strings.TagLateMeal); }
        if (mask == HrvModels.TAG_CAFFEINE) { return uiText(Rez.Strings.InsightsTagCaff); }
        if (mask == HrvModels.TAG_CYCLE) { return uiText(Rez.Strings.InsightsTagCycle); }
        if (mask == HrvModels.TAG_LOW_INTAKE) { return uiText(Rez.Strings.InsightsTagLowIntake); }
        return "";
    }

    function effectColor(effectPct as Float) as Number {
        if (effectPct >= 3.0f) { return GREEN; }
        if (effectPct <= -3.0f) { return AMBER; }
        return TEXT;
    }

    function drawSubtleBorder(dc as Graphics.Dc, cx as Number, cy as Number, minDim as Number) as Void {
        dc.setPenWidth(2);
        dc.setColor(SUBTLE_RING, Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(cx, cy, (minDim / 2) - 4);
    }

    function drawProgressRing(
        dc as Graphics.Dc,
        cx as Number,
        cy as Number,
        radius as Number,
        penWidth as Number,
        progress as Float,
        color as Number
    ) as Void {
        // A circle makes no sense on a semi-octagon screen with a subscreen.
        if (semiOctagon) {
            return;
        }
        dc.setPenWidth(penWidth);
        dc.setColor(TRACK, Graphics.COLOR_TRANSPARENT);
        dc.drawCircle(cx, cy, radius);

        if (progress <= 0.0f) {
            return;
        }
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        if (progress >= 0.995f) {
            dc.drawCircle(cx, cy, radius);
            return;
        }
        var sweep = (progress * 360.0f).toNumber();
        if (sweep <= 0) {
            return;
        }
        var endDeg = (90 - sweep + 360) % 360;
        dc.drawArc(cx, cy, radius, Graphics.ARC_CLOCKWISE, 90, endDeg);

        // Rounded circular end-caps at 90 deg and endDeg
        var capR = penWidth / 2;
        if (capR >= 2) {
            dc.fillCircle(cx, cy - radius, capR);
            var rad = (endDeg.toFloat() * 3.14159265f) / 180.0f;
            var ex = cx + Math.round(radius.toFloat() * Math.cos(rad)).toNumber();
            var ey = cy - Math.round(radius.toFloat() * Math.sin(rad)).toNumber();
            dc.fillCircle(ex, ey, capR);
        }
    }

    function drawHeroMetric(
        dc as Graphics.Dc,
        cx as Number,
        cy as Number,
        numStr as String,
        unitStr as String,
        numColor as Number,
        unitColor as Number,
        minDim as Number
    ) as Void {
        var numFont = (minDim >= 360) ? Graphics.FONT_NUMBER_HOT : Graphics.FONT_NUMBER_MEDIUM;
        var unitFont = (minDim >= 360) ? Graphics.FONT_SMALL : Graphics.FONT_XTINY;

        var numW = dc.getTextWidthInPixels(numStr, numFont);
        var unitW = (unitStr.length() > 0) ? dc.getTextWidthInPixels(unitStr, unitFont) : 0;
        var totalW = numW + unitW;
        var startX = cx - (totalW / 2);

        dc.setColor(numColor, Graphics.COLOR_TRANSPARENT);
        dc.drawText(startX, cy, numFont, numStr, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);

        if (unitW > 0) {
            var numH = dc.getFontHeight(numFont);
            var unitY = cy + (numH / 6);
            dc.setColor(unitColor, Graphics.COLOR_TRANSPARENT);
            dc.drawText(startX + numW, unitY, unitFont, unitStr, Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        }
    }

    function drawDivider(dc as Graphics.Dc, leftX as Number, rightX as Number, y as Number) as Void {
        dc.setPenWidth(1);
        dc.setColor(DIVIDER, Graphics.COLOR_TRANSPARENT);
        dc.drawLine(leftX, y, rightX, y);
    }

    function drawPillBadge(
        dc as Graphics.Dc,
        cx as Number,
        cy as Number,
        text as String,
        bgColor as Number,
        borderColor as Number,
        textColor as Number,
        font as Graphics.FontType
    ) as Void {
        if (text.length() == 0) {
            return;
        }
        var tw = dc.getTextWidthInPixels(text, font);
        var th = dc.getFontHeight(font);
        var padX = 14;
        var padY = 4;
        var pillW = tw + (padX * 2);
        var pillH = th + (padY * 2);
        var px = cx - (pillW / 2);
        var py = cy - (pillH / 2);
        var rad = pillH / 2;

        dc.setColor(bgColor, Graphics.COLOR_TRANSPARENT);
        dc.fillRoundedRectangle(px, py, pillW, pillH, rad);
        dc.setPenWidth(1);
        dc.setColor(borderColor, Graphics.COLOR_TRANSPARENT);
        dc.drawRoundedRectangle(px, py, pillW, pillH, rad);

        dc.setColor(textColor, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, cy, font, text, Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    function drawEcgPulse(
        dc as Graphics.Dc,
        cx as Number,
        cy as Number,
        width as Number,
        height as Number,
        color as Number
    ) as Void {
        var minY = subscreenBottom() + (height / 2);
        cy = (cy > minY) ? cy : minY;
        var x0 = cx - (width / 2);
        // Percentage pairs, with the vertical origin at 100.
        var pts = [24,100, 31,78, 37,100, 43,124, 49,0, 56,155,
                   62,100, 72,72, 80,100, 100,100]b;
        dc.setPenWidth(2);
        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        var x = x0;
        var y = cy;
        for (var i = 0; i < pts.size(); i += 2) {
            var nextX = x0 + (pts[i] * width + 50) / 100;
            var nextY = cy - height + (pts[i + 1] * height + 50) / 100;
            dc.drawLine(x, y, nextX, nextY);
            x = nextX;
            y = nextY;
        }
    }

    (:regular)
    function formatDeleteConfirm(rec as HrvModels.DailyRecord) as String {
        var tmpl = uiText(Rez.Strings.DeleteConfirmOne);
        return Lang.format(tmpl, [HistoryStore.formatShortDate(rec.date), rec.rmssd.format("%.0f")]);
    }

    (:regular)
    function formatDeleteAllConfirm(count as Number) as String {
        var tmpl = uiText(Rez.Strings.DeleteConfirmAll);
        return Lang.format(tmpl, [count.toString()]);
    }

    // The 128 KB watches and every other round or square watch build without
    // the Instinct 3 Solar layout code (see monkey.jungle): these stand in for
    // it, so the callers need no guard and the heap stays as it was.
    (:nosolar)
    function adaptToDisplay() as Void {}

    (:nosolar)
    function compact(dc as Graphics.Dc) as Boolean { return false; }

    (:nosolar)
    function compactScreen() as Boolean { return false; }

    (:nosolar)
    function slot(dc as Graphics.Dc, i as Number) as Number { return 0; }

    (:nosolar)
    function subscreenBottom() as Number { return 0; }

    // Centered text; `alt` replaces `text` when `text` is wider than the
    // chord of the round screen at row `y`, less a margin for the bezel.
    (:nosolar)
    function drawFitted(
        dc as Graphics.Dc,
        y as Number,
        font as Graphics.FontType,
        text as String,
        alt as String or Null
    ) as Void {
        var w = dc.getWidth();
        var t = text;
        if (alt != null) {
            var r = w / 2;
            var dy = y - (dc.getHeight() / 2);
            var chord = 2 * Math.sqrt((r * r) - (dy * dy)).toNumber();
            if (dc.getTextWidthInPixels(text, font) > chord - (w * 0.06f).toNumber()) {
                t = alt;
            }
        }
        dc.drawText(w / 2, y, font, t,
                    Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }
}

function uiText(id as Lang.ResourceId) as String {
    return Application.loadResource(id) as String;
}
