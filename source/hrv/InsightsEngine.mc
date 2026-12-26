import Toybox.Lang;
import Toybox.Math;

module InsightsEngine {
    const MIN_TAGGED = 3;
    const MIN_UNTAGGED = 10;
    const LOW_SAMPLE_THRESHOLD = 6;

    const CONSISTENCY_WINDOW_DAYS = 14;
    const CONSISTENCY_RECENT_DAYS = 7;
    const CONSISTENCY_AMBER_MIN = 5;

    (:insights)
    class TagInsight {
        public var tagMask as Number = 0;
        public var effectPct as Float = 0.0f;
        public var nTagged as Number = 0;
        public var lowSample as Boolean = false;

        public function initialize(mask as Number, effect as Float, count as Number, isLow as Boolean) {
            tagMask = mask;
            effectPct = effect;
            nTagged = count;
            lowSample = isLow;
        }
    }

    class ConsistencyStats {
        public var days14 as Number = 0;
        public var days7 as Number = 0;
        public var isLowConsistency as Boolean = true;

        public function initialize(d14 as Number, d7 as Number, low as Boolean) {
            days14 = d14;
            days7 = d7;
            isLowConsistency = low;
        }
    }

    (:insights)
    function isLowSample(nTagged as Number) as Boolean {
        return nTagged < LOW_SAMPLE_THRESHOLD;
    }

    // Computes typical percentage difference in rMSSD on days with each lifestyle tag
    // (excluding Sick and Injury) vs eligible untagged days in the athlete's history.
    (:insights)
    function computeTagInsights(history as Array<HrvModels.DailyRecord>) as Array<TagInsight> {
        var results = [] as Array<TagInsight>;
        var total = history.size();
        if (total < (MIN_TAGGED + MIN_UNTAGGED)) {
            return results;
        }

        var family = HrvModels.sensorFamily(history[total - 1].src);
        var candidateTags = [
            HrvModels.TAG_ALCOHOL,
            HrvModels.TAG_TRAVEL,
            HrvModels.TAG_HARD_TRAIN,
            HrvModels.TAG_LATE_MEAL,
            HrvModels.TAG_CAFFEINE,
            HrvModels.TAG_CYCLE,
            HrvModels.TAG_LOW_INTAKE
        ] as Array<Number>;

        var numCandidates = candidateTags.size();
        for (var t = 0; t < numCandidates; t++) {
            var mask = candidateTags[t];
            var nTagged = 0;
            var nUntagged = 0;
            var sumTagged = 0.0f;
            var sumUntagged = 0.0f;

            for (var i = 0; i < total; i++) {
                var r = history[i];
                // isBaselineEligible already drops poor-signal, Sick and Injury days
                if (HrvModels.sensorFamily(r.src) != family
                        || !BaselineEngine.isBaselineEligible(r, HrvModels.METRIC_LN_RMSSD)) {
                    continue;
                }
                if ((r.tags & mask) != 0) {
                    nTagged += 1;
                    sumTagged += r.lnRmssd;
                } else {
                    nUntagged += 1;
                    sumUntagged += r.lnRmssd;
                }
            }

            if (nTagged >= MIN_TAGGED && nUntagged >= MIN_UNTAGGED) {
                var meanTagged = sumTagged / nTagged.toFloat();
                var meanUntagged = sumUntagged / nUntagged.toFloat();
                var deltaLn = meanTagged - meanUntagged;
                var ratio = Math.pow(2.718281828459045d, deltaLn.toDouble()).toFloat();
                var effectPct = (ratio - 1.0f) * 100.0f;
                results.add(new TagInsight(mask, effectPct, nTagged, isLowSample(nTagged)));
            }
        }

        // Sort descending by |effectPct|
        var m = results.size();
        for (var i = 0; i < m - 1; i++) {
            for (var j = 0; j < m - i - 1; j++) {
                if (absFloat(results[j].effectPct) < absFloat(results[j + 1].effectPct)) {
                    var tmp = results[j];
                    results[j] = results[j + 1];
                    results[j + 1] = tmp;
                }
            }
        }

        return results;
    }

    // Counts unique calendar days with a measurement in [today - 13, today] and [today - 6, today]
    // using DailyRecord.date ("YYYY-MM-DD") keys without any additional storage or heap churn.
    function computeConsistency(history as Array<HrvModels.DailyRecord>, todayDateKey as String) as ConsistencyStats {
        var todayDay = parseDateToDayNumber(todayDateKey);
        if (todayDay < 0) {
            return new ConsistencyStats(0, 0, true);
        }

        var seenMask = 0;
        var n = history.size();
        for (var i = 0; i < n; i++) {
            var recDay = parseDateToDayNumber(history[i].date);
            if (recDay < 0) {
                continue;
            }
            var diff = todayDay - recDay;
            if (diff >= 0 && diff < CONSISTENCY_WINDOW_DAYS) {
                seenMask = seenMask | (1 << diff);
            }
        }

        var d14 = 0;
        var d7 = 0;
        for (var b = 0; b < CONSISTENCY_WINDOW_DAYS; b++) {
            if ((seenMask & (1 << b)) != 0) {
                d14 += 1;
                if (b < CONSISTENCY_RECENT_DAYS) {
                    d7 += 1;
                }
            }
        }

        return new ConsistencyStats(d14, d7, d7 < CONSISTENCY_AMBER_MIN);
    }

    // Pure civil-date ("YYYY-MM-DD") to Gregorian day-count conversion (Hinnant algorithm).
    // Returns -1 for malformed or invalid calendar dates.
    function parseDateToDayNumber(dateStr as String) as Number {
        if (dateStr.length() != 10) {
            return -1;
        }
        var bytes = dateStr.toUtf8Array();
        if (bytes.size() != 10 || bytes[4] != 45 || bytes[7] != 45) {
            return -1;
        }

        var y0 = digitAt(bytes, 0);
        var y1 = digitAt(bytes, 1);
        var y2 = digitAt(bytes, 2);
        var y3 = digitAt(bytes, 3);
        var m0 = digitAt(bytes, 5);
        var m1 = digitAt(bytes, 6);
        var d0 = digitAt(bytes, 8);
        var d1 = digitAt(bytes, 9);
        if (y0 < 0 || y1 < 0 || y2 < 0 || y3 < 0 || m0 < 0 || m1 < 0 || d0 < 0 || d1 < 0) {
            return -1;
        }

        var year = (y0 * 1000) + (y1 * 100) + (y2 * 10) + y3;
        var month = (m0 * 10) + m1;
        var day = (d0 * 10) + d1;
        if (year < 1970 || month < 1 || month > 12 || day < 1) {
            return -1;
        }

        var maxDay = 31;
        if (month == 4 || month == 6 || month == 9 || month == 11) {
            maxDay = 30;
        } else if (month == 2) {
            var isLeap = ((year % 4) == 0 && (year % 100) != 0) || ((year % 400) == 0);
            maxDay = isLeap ? 29 : 28;
        }
        if (day > maxDay) {
            return -1;
        }

        var y = (month <= 2) ? (year - 1) : year;
        var era = y / 400;
        var yoe = y - (era * 400);
        var mp = month + ((month <= 2) ? 9 : -3);
        var doy = ((153 * mp + 2) / 5) + day - 1;
        var doe = (yoe * 365) + (yoe / 4) - (yoe / 100) + doy;
        return (era * 146097) + doe;
    }

    function digitAt(bytes as Array<Number>, idx as Number) as Number {
        var b = bytes[idx];
        if (b < 48 || b > 57) {
            return -1;
        }
        return b - 48;
    }

    (:insights)
    function absFloat(v as Float) as Float {
        return (v < 0.0f) ? -v : v;
    }
}
