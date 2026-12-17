import Toybox.Lang;
import Toybox.Math;

module BaselineEngine {
    const SEC_PER_DAY = 86400;
    const MIN_7D_SAMPLES = 3;
    const MIN_CV_SAMPLES = 4;
    // A single low day is only confirmed by a previous eligible measurement not older than this
    const MAX_CONFIRM_GAP_DAYS = 3;
    const MIN_ORTHO_REF_SAMPLES = 5;
    // The high-HRV/low-HR flag needs a week of eligible days behind its range
    const SATURATION_MIN_DAYS = 7;

    function clampFloat(val as Float, minVal as Float, maxVal as Float) as Float {
        if (val < minVal) { return minVal; }
        if (val > maxVal) { return maxVal; }
        return val;
    }

    // Records that may feed the baseline: usable signal, not sick/injured.
    // The normalised series also needs a resting HR. The Low Intake tag never
    // excludes a day: those are the days the high-HRV/low-HR flag must see.
    function isBaselineEligible(r as HrvModels.DailyRecord, metric as Number) as Boolean {
        if (metric == HrvModels.METRIC_NORMALISED && r.rhr <= 0.0f) {
            return false;
        }
        var excludedTags = HrvModels.TAG_SICK | HrvModels.TAG_INJURY;
        return r.rmssd > 0.0f && r.artPct <= 10.0f && (r.tags & excludedTags) == 0;
    }

    // The day's value on the decision series: ln(rMSSD), or ln(rMSSD / mean RR).
    function seriesValue(r as HrvModels.DailyRecord, metric as Number) as Float {
        if (metric == HrvModels.METRIC_NORMALISED) {
            return r.lnRmssd + Math.ln(r.rhr / 60000.0f).toFloat();
        }
        return r.lnRmssd;
    }

    // A value of the decision series as the screens show it: rMSSD in ms for
    // ln(rMSSD), rMSSD/RR in % for ln(rMSSD/RR).
    function displayValue(v as Float, metric as Number) as String {
        var x = Math.pow(Math.E, v).toFloat();
        return (metric == HrvModels.METRIC_NORMALISED)
            ? (x * 100.0f).format("%.1f") + "%" : x.format("%.0f") + " ms";
    }

    function displayRange(lo as Float, hi as Float, metric as Number) as String {
        var a = Math.pow(Math.E, lo).toFloat();
        var b = Math.pow(Math.E, hi).toFloat();
        return (metric == HrvModels.METRIC_NORMALISED)
            ? (a * 100.0f).format("%.1f") + "-" + (b * 100.0f).format("%.1f") + "%"
            : a.format("%.0f") + "-" + b.format("%.0f") + " ms";
    }

    // [7-day mean, 60-day mean, 60-day SD] of the decision series. Each day's
    // value is computed once (it costs a Math.ln).
    function seriesStats(win7 as Array<HrvModels.DailyRecord>, ref as Array<HrvModels.DailyRecord>,
            metric as Number) as Array<Float> {
        var s7 = 0.0f;
        for (var i = 0; i < win7.size(); i++) {
            s7 += seriesValue(win7[i], metric);
        }
        var base7 = (win7.size() > 0) ? (s7 / win7.size().toFloat()) : 0.0f;
        var n = ref.size();
        if (n == 0) {
            return [base7, 0.0f, 0.0f] as Array<Float>;
        }
        var vals = [] as Array<Float>;
        var s = 0.0f;
        for (var i = 0; i < n; i++) {
            var v = seriesValue(ref[i], metric);
            vals.add(v);
            s += v;
        }
        var mean = s / n.toFloat();
        var sd = 0.0f;
        if (n > 1) {
            var v = 0.0f;
            for (var i = 0; i < n; i++) {
                var d = vals[i] - mean;
                v += d * d;
            }
            sd = Math.sqrt(v / (n - 1).toFloat()).toFloat();
        }
        return [base7, mean, sd] as Array<Float>;
    }

    // Scores with the readiness metric picked in the settings.
    function evaluate(todayRecord as HrvModels.DailyRecord, history as Array<HrvModels.DailyRecord>) as HrvModels.BaselineStatus {
        return evaluateWith(todayRecord, history, AppConfig.getReadinessMetric());
    }

    // The stored fields (mean60d, swc*, baseline7d, todayLn) are always ln(rMSSD), the
    // series the screens draw. `metric` picks the series the score, range position
    // and drop rules are decided on.
    function evaluateWith(todayRecord as HrvModels.DailyRecord, history as Array<HrvModels.DailyRecord>,
            metric as Number) as HrvModels.BaselineStatus {
        if (metric == HrvModels.METRIC_NORMALISED && todayRecord.rhr <= 0.0f) {
            metric = HrvModels.METRIC_LN_RMSSD; // no resting HR to normalise by
        }
        var status = new HrvModels.BaselineStatus();
        status.todayLn = todayRecord.lnRmssd;
        status.todayRhr = todayRecord.rhr;

        // Build clean chronological list excluding duplicate of today, poor-quality, and sick/injury days
        var priorValid = [] as Array<HrvModels.DailyRecord>;
        for (var i = 0; i < history.size(); i++) {
            var r = history[i];
            if (!r.date.equals(todayRecord.date) && isBaselineEligible(r, metric)) {
                priorValid.add(r);
            }
        }

        var allValid = [] as Array<HrvModels.DailyRecord>;
        for (var i = 0; i < priorValid.size(); i++) {
            allValid.add(priorValid[i]);
        }
        if (isBaselineEligible(todayRecord, metric)) {
            allValid.add(todayRecord);
        }

        status.daysCollected = allValid.size();

        // 7-day rolling baseline (within 7 days of todayRecord.ts, or up to last 7 records)
        var sum7Ln = 0.0f;
        var sum7Rhr = 0.0f;
        var count7 = 0;
        var win7 = [] as Array<HrvModels.DailyRecord>;
        // A day with no resting HR (restored or imported) would drag rhr7d down
        var rhrKnown7 = todayRecord.rhr > 0.0f;
        var cutoff7 = todayRecord.ts - (7 * SEC_PER_DAY);
        for (var i = allValid.size() - 1; i >= 0 && count7 < 7; i--) {
            var rec = allValid[i];
            if (todayRecord.ts <= 0 || rec.ts >= cutoff7) {
                sum7Ln += rec.lnRmssd;
                sum7Rhr += rec.rhr;
                count7 += 1;
                win7.add(rec);
                if (rec.rhr <= 0.0f) { rhrKnown7 = false; }
            }
        }
        status.count7 = count7;
        if (count7 > 0) {
            status.baseline7d = sum7Ln / count7.toFloat();
            status.rhr7d = sum7Rhr / count7.toFloat();
        } else {
            status.baseline7d = todayRecord.lnRmssd;
            status.rhr7d = todayRecord.rhr;
        }

        // 7-day coefficient of variation (display-only, requires >= 4 eligible samples)
        if (count7 >= MIN_CV_SAMPLES && status.baseline7d > 0.0f) {
            var var7Ln = 0.0f;
            var seen7 = 0;
            for (var i = allValid.size() - 1; i >= 0 && seen7 < count7; i--) {
                var rec = allValid[i];
                if (todayRecord.ts <= 0 || rec.ts >= cutoff7) {
                    var dl7 = rec.lnRmssd - status.baseline7d;
                    var7Ln += dl7 * dl7;
                    seen7 += 1;
                }
            }
            var sd7 = Math.sqrt(var7Ln / (count7 - 1).toFloat()).toFloat();
            status.cv7 = (sd7 / status.baseline7d) * 100.0f;
            status.cv7Valid = true;
        } else {
            status.cv7 = 0.0f;
            status.cv7Valid = false;
        }

        // 60-day normal range (use prior records if >= 4, else include today)
        var refSource = (priorValid.size() >= 4) ? priorValid : allValid;
        var refWindow = [] as Array<HrvModels.DailyRecord>;
        var cutoff60 = todayRecord.ts - (60 * SEC_PER_DAY);
        for (var i = refSource.size() - 1; i >= 0 && refWindow.size() < 60; i--) {
            var rec = refSource[i];
            if (todayRecord.ts <= 0 || rec.ts >= cutoff60) {
                refWindow.add(rec);
            }
        }

        var nRef = refWindow.size();
        if (nRef > 0) {
            var sumLn = 0.0f;
            var sumRhr = 0.0f;
            var sumOrthoDhr = 0.0f;
            var orthoCount = 0;
            for (var i = 0; i < nRef; i++) {
                sumLn += refWindow[i].lnRmssd;
                sumRhr += refWindow[i].rhr;
                if (refWindow[i].ortho) {
                    sumOrthoDhr += refWindow[i].dHr;
                    orthoCount += 1;
                }
            }
            status.mean60d = sumLn / nRef.toFloat();
            status.rhrMean60d = sumRhr / nRef.toFloat();
            status.orthoCount60d = orthoCount;
            if (orthoCount >= MIN_ORTHO_REF_SAMPLES) {
                status.orthoDhrMean60d = sumOrthoDhr / orthoCount.toFloat();
            }

            if (nRef > 1) {
                var varLn = 0.0f;
                var varRhr = 0.0f;
                for (var i = 0; i < nRef; i++) {
                    var dl = refWindow[i].lnRmssd - status.mean60d;
                    var dr = refWindow[i].rhr - status.rhrMean60d;
                    varLn += dl * dl;
                    varRhr += dr * dr;
                }
                status.sd60d = Math.sqrt(varLn / (nRef - 1).toFloat()).toFloat();
                status.rhrSd60d = Math.sqrt(varRhr / (nRef - 1).toFloat()).toFloat();
            }
        } else {
            status.mean60d = todayRecord.lnRmssd;
            status.rhrMean60d = todayRecord.rhr;
        }

        var effSd = (status.sd60d > 0.08f) ? status.sd60d : 0.08f;
        var effRhrSd = (status.rhrSd60d > 1.5f) ? status.rhrSd60d : 1.5f;

        status.swcLow = status.mean60d - (0.5f * effSd);
        status.swcHigh = status.mean60d + (0.5f * effSd);
        status.severeLow = status.mean60d - (1.0f * effSd);

        if (status.mean60d > 0.0f) {
            status.deltaFromBaselinePct = ((todayRecord.lnRmssd - status.mean60d) / status.mean60d) * 100.0f;
        }

        // Decision series: ln(rMSSD) itself, or the normalised one on the same days
        var dToday = status.todayLn;
        var dBase7 = status.baseline7d;
        var dMean = status.mean60d;
        var dEffSd = effSd;
        var dSwcLow = status.swcLow;
        var dSwcHigh = status.swcHigh;
        var dSevere = status.severeLow;
        if (metric != HrvModels.METRIC_LN_RMSSD) {
            dToday = seriesValue(todayRecord, metric);
            var ds = seriesStats(win7, refWindow, metric);
            dBase7 = (count7 > 0) ? ds[0] : dToday;
            dMean = (nRef > 0) ? ds[1] : dToday;
            dEffSd = (ds[2] > 0.08f) ? ds[2] : 0.08f;
            dSwcLow = dMean - (0.5f * dEffSd);
            dSwcHigh = dMean + (0.5f * dEffSd);
            dSevere = dMean - (1.0f * dEffSd);
        }
        status.metric = metric;
        status.decToday = dToday;
        status.decBase7 = dBase7;
        status.decMean60d = dMean;
        status.decSwcLow = dSwcLow;
        status.decSwcHigh = dSwcHigh;

        // Athlete-relative score & normal-range position when calibrated (daysCollected >= 4)
        if (status.daysCollected >= 4) {
            var z = (dToday - dMean) / dEffSd;
            status.score = clampFloat(5.0f + (2.5f * z), 1.0f, 10.0f);
            if (dToday < dSwcLow) {
                status.rangePos = -1;
            } else if (dToday > dSwcHigh) {
                status.rangePos = 1;
            } else {
                status.rangePos = 0;
            }
        } else {
            status.score = (todayRecord.rmssd > 0.1f)
                ? clampFloat((status.todayLn - 1.5f) * 2.0f, 1.0f, 10.0f)
                : 1.0f;
            status.rangePos = 0;
        }

        var rhrHigh = status.todayRhr > (status.rhrMean60d + 1.5f * effRhrSd);

        // Two-day confirmation: a drop on one day alone is mostly day-to-day noise, so it only raises the
        // advice if the previous eligible measurement (at most MAX_CONFIRM_GAP_DAYS old) was low as well.
        var prevLn = 0.0f;
        var prevVal = 0.0f;
        var hasPrev = false;
        if (priorValid.size() > 0) {
            var lastPrior = priorValid[priorValid.size() - 1];
            if (todayRecord.ts <= 0 || (todayRecord.ts - lastPrior.ts) <= (MAX_CONFIRM_GAP_DAYS * SEC_PER_DAY)) {
                hasPrev = true;
                prevLn = lastPrior.lnRmssd;
                prevVal = seriesValue(lastPrior, metric);
            }
        }
        var lowToday = dToday < dSwcLow;
        var severeToday = dToday < dSevere;
        var confirmedSevere = severeToday && hasPrev && prevVal < dSevere;
        var confirmedLow = lowToday && hasPrev && prevVal < dSwcLow;

        // High HRV with low resting HR for several days: ln(rMSSD) above the normal range
        // today, the day before and on the 7-day mean, with the 7-day resting HR below its
        // own range. Good adaptation looks like this, but so do accumulated fatigue and low
        // energy intake, so it asks for a check, not a rest day. Always raw ln(rMSSD).
        var saturated = status.daysCollected >= SATURATION_MIN_DAYS
            && status.count7 >= MIN_7D_SAMPLES && hasPrev
            && status.todayLn > status.swcHigh && prevLn > status.swcHigh
            && status.baseline7d > status.swcHigh
            && status.rhr7d < (status.rhrMean60d - effRhrSd) && rhrKnown7;
        var isSick = (todayRecord.tags & HrvModels.TAG_SICK) != 0;
        var isInjured = (todayRecord.tags & HrvModels.TAG_INJURY) != 0;

        // Safety-first override even during initial calibration
        if (isSick && (status.daysCollected >= 4 && (lowToday || rhrHigh))) {
            status.adviceCode = HrvModels.ADVICE_RED;
            status.reasonCode = HrvModels.REASON_SICK_FLAG;
            return status;
        }

        if (status.daysCollected < 4) {
            if (isSick) {
                status.adviceCode = HrvModels.ADVICE_AMBER;
                status.reasonCode = HrvModels.REASON_SICK_FLAG;
            } else if (isInjured) {
                status.adviceCode = HrvModels.ADVICE_AMBER;
                status.reasonCode = HrvModels.REASON_INJURY_FLAG;
            } else {
                status.adviceCode = HrvModels.ADVICE_BUILDING;
                status.reasonCode = HrvModels.REASON_BUILDING;
            }
            return status;
        }

        if (confirmedSevere && status.daysCollected >= 7) {
            status.adviceCode = HrvModels.ADVICE_RED;
            status.reasonCode = HrvModels.REASON_SEVERE_DROP;
        } else if (status.count7 >= MIN_7D_SAMPLES && dBase7 < dSwcLow && lowToday) {
            status.adviceCode = HrvModels.ADVICE_RED;
            status.reasonCode = HrvModels.REASON_TREND_DROP;
        } else if (todayRecord.ortho && todayRecord.dHr >= 28.0f && lowToday) {
            status.adviceCode = HrvModels.ADVICE_RED;
            status.reasonCode = HrvModels.REASON_ORTHO_STRESS;
        } else if (isSick) {
            status.adviceCode = HrvModels.ADVICE_AMBER;
            status.reasonCode = HrvModels.REASON_SICK_FLAG;
        } else if (isInjured) {
            status.adviceCode = HrvModels.ADVICE_AMBER;
            status.reasonCode = HrvModels.REASON_INJURY_FLAG;
        } else if (status.count7 >= MIN_7D_SAMPLES && dBase7 < dSwcLow) {
            status.adviceCode = HrvModels.ADVICE_AMBER;
            status.reasonCode = HrvModels.REASON_TREND_DROP;
        } else if (severeToday || confirmedLow) {
            status.adviceCode = HrvModels.ADVICE_AMBER;
            status.reasonCode = HrvModels.REASON_ACUTE_DROP;
        } else if (rhrHigh) {
            status.adviceCode = HrvModels.ADVICE_AMBER;
            status.reasonCode = HrvModels.REASON_ELEVATED_RHR;
        } else if (todayRecord.ortho && todayRecord.dHr >= 25.0f) {
            status.adviceCode = HrvModels.ADVICE_AMBER;
            status.reasonCode = HrvModels.REASON_ORTHO_STRESS;
        } else if (saturated) {
            status.adviceCode = HrvModels.ADVICE_AMBER;
            status.reasonCode = HrvModels.REASON_HIGH_HRV_LOW_HR;
        } else if (todayRecord.fatigue >= 4 && todayRecord.sleep > 0 && todayRecord.sleep <= 2 && dToday < dMean) {
            status.adviceCode = HrvModels.ADVICE_AMBER;
            status.reasonCode = HrvModels.REASON_HIGH_FATIGUE;
        } else {
            status.adviceCode = HrvModels.ADVICE_GREEN;
            status.reasonCode = HrvModels.REASON_NORMAL;
        }

        return status;
    }

    function computeLatestStatus(history as Array<HrvModels.DailyRecord>) as HrvModels.BaselineStatus? {
        if (history.size() == 0) {
            return null;
        }
        var latest = history[history.size() - 1];
        return evaluate(latest, history);
    }
}
