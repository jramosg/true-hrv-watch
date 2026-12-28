import Toybox.Lang;
import Toybox.Math;

class HrvCalculator {
    private const WINDOW_SIZE = 11;
    static const MIN_RR_MS = 300.0f;
    static const MAX_RR_MS = 2000.0f;
    private const MAX_RSA_DEV = 0.55f;
    private const MAX_SLOPE_JUMP = 0.32f;
    private const TREND_DAMP = 0.65f;
    private const HIGH_RSA_MAD_FRAC = 0.08f;
    // Below this MAD/median the beat-to-beat spread is not RSA: keep the user threshold
    private const MAD_WIDEN_MIN_FRAC = 0.05f;

    private var _thresholdFrac as Float = 0.20f;
    private var _cleanRrs as Array<Float> = [] as Array<Float>;
    private var _recentWindow as Array<Float> = [] as Array<Float>;
    private var _sortScratch as Array<Float> = [0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0.0f] as Array<Float>;
    private var _winMed as Float = 0.0f;
    private var _winMad as Float = 0.0f;
    private var _prevWasClean as Boolean = false;
    private var _prev2WasClean as Boolean = false;
    private var _lastRejectedShort as Boolean = false;
    private var _consecutiveRejects as Number = 0;
    private var _sumSqDiff as Float = 0.0f;
    private var _pairCount as Number = 0;
    private var _nn50Count as Number = 0;
    private var _totalBeats as Number = 0;
    private var _artifactCount as Number = 0;
    private var _minHr as Number = 0;
    private var _maxHr as Number = 0;
    private var _lastRr as Float = 0.0f;

    public function initialize(artifactThresholdPct as Number) {
        _thresholdFrac = artifactThresholdPct.toFloat() / 100.0f;
        reset();
    }

    public function reset() as Void {
        _cleanRrs = [] as Array<Float>;
        _recentWindow = [] as Array<Float>;
        _winMed = 0.0f;
        _winMad = 0.0f;
        _prevWasClean = false;
        _prev2WasClean = false;
        _lastRejectedShort = false;
        _consecutiveRejects = 0;
        _sumSqDiff = 0.0f;
        _pairCount = 0;
        _nn50Count = 0;
        _totalBeats = 0;
        _artifactCount = 0;
        _minHr = 0;
        _maxHr = 0;
        _lastRr = 0.0f;
    }

    public static function isValidRr(rrMs as Float) as Boolean {
        return rrMs >= MIN_RR_MS && rrMs <= MAX_RR_MS;
    }

    public function addBeat(rrMs as Float) as Boolean {
        _totalBeats += 1;

        // Physiological bounds check (30 - 200 bpm)
        if (rrMs < MIN_RR_MS || rrMs > MAX_RR_MS) {
            _artifactCount += 1;
            _prevWasClean = false;
            _prev2WasClean = false;
            _lastRejectedShort = (rrMs < MIN_RR_MS);
            return false;
        }

        var winSize = _recentWindow.size();
        var cleanCount = _cleanRrs.size();
        var med = (winSize >= 3) ? _winMed : 0.0f;
        var prev = (cleanCount > 0) ? _cleanRrs[cleanCount - 1] : 0.0f;

        var rejected = isBeatArtifact(rrMs, med, prev, winSize, cleanCount);

        var addPair = false;
        var diff = 0.0f;
        if (!rejected && _prevWasClean && prev > 0.0f) {
            diff = rrMs - prev;
            addPair = true;
        }

        if (rejected) {
            _lastRejectedShort = (med > 0.0f && rrMs < med * (1.0f - 0.5f * _thresholdFrac));
            _consecutiveRejects += 1;
            if (_consecutiveRejects >= 4) {
                // Re-seed window on sustained physiological HR shift without bridging across stale beats
                _recentWindow = [] as Array<Float>;
                _winMed = 0.0f;
                _winMad = 0.0f;
                _consecutiveRejects = 0;
                _lastRejectedShort = false;
                _prev2WasClean = false;
                addPair = false;
            } else {
                _artifactCount += 1;
                _prevWasClean = false;
                _prev2WasClean = false;
                return false;
            }
        } else {
            _consecutiveRejects = 0;
            _lastRejectedShort = false;
        }

        if (addPair) {
            _sumSqDiff += diff * diff;
            _pairCount += 1;
            if (absFloat(diff) > 50.0f) {
                _nn50Count += 1;
            }
            _prev2WasClean = true;
        } else {
            _prev2WasClean = false;
        }

        _cleanRrs.add(rrMs);
        _lastRr = rrMs;
        _prevWasClean = true;

        pushRecentWindow(rrMs);
        updateWindowStats();

        var instHr = Math.round(60000.0f / rrMs).toNumber();
        if (_minHr == 0 || instHr < _minHr) {
            _minHr = instHr;
        }
        if (instHr > _maxHr) {
            _maxHr = instHr;
        }

        return true;
    }

    public function addGap() as Void {
        _prevWasClean = false;
        _prev2WasClean = false;
        _lastRejectedShort = false;
    }

    public function getTotalBeats() as Number {
        return _totalBeats;
    }

    public function getValidBeats() as Number {
        return _cleanRrs.size();
    }

    public function getArtifactCount() as Number {
        return _artifactCount;
    }

    public function getArtifactPct() as Float {
        if (_totalBeats == 0) {
            return 0.0f;
        }
        return (_artifactCount.toFloat() * 100.0f) / _totalBeats.toFloat();
    }

    public function getLastRr() as Float {
        return _lastRr;
    }

    public function getLiveRmssd() as Float {
        if (_pairCount < 5) {
            return 0.0f;
        }
        return Math.sqrt(_sumSqDiff / _pairCount.toFloat()).toFloat();
    }

    public function computeResult(durationSec as Number, sensorType as String, sensorName as String) as HrvModels.HrvMeasurementResult {
        var res = new HrvModels.HrvMeasurementResult();
        res.durationSec = durationSec;
        res.sensorType = sensorType;
        res.sensorName = sensorName;
        res.totalBeats = _totalBeats;
        res.validBeats = _cleanRrs.size();
        res.artifactCount = _artifactCount;
        res.artifactPct = getArtifactPct();
        res.minHr = _minHr;
        res.maxHr = _maxHr;

        if (_cleanRrs.size() > 0) {
            var sumRr = 0.0f;
            for (var i = 0; i < _cleanRrs.size(); i++) {
                sumRr += _cleanRrs[i];
            }
            res.meanRr = sumRr / _cleanRrs.size().toFloat();
            if (res.meanRr > 0.0f) {
                res.rhr = 60000.0f / res.meanRr;
            }

            if (_cleanRrs.size() > 1) {
                var sumSqMean = 0.0f;
                for (var j = 0; j < _cleanRrs.size(); j++) {
                    var d = _cleanRrs[j] - res.meanRr;
                    sumSqMean += d * d;
                }
                res.sdnn = Math.sqrt(sumSqMean / (_cleanRrs.size() - 1).toFloat()).toFloat();
            }
        }

        if (_pairCount > 0) {
            res.rmssd = Math.sqrt(_sumSqDiff / _pairCount.toFloat()).toFloat();
            res.pnn50 = (_nn50Count.toFloat() * 100.0f) / _pairCount.toFloat();
            if (res.rmssd > 0.1f) {
                res.lnRmssd = Math.ln(res.rmssd).toFloat();
                var rawScore = (res.lnRmssd - 1.5f) * 2.0f;
                if (rawScore < 1.0f) {
                    rawScore = 1.0f;
                } else if (rawScore > 10.0f) {
                    rawScore = 10.0f;
                }
                res.score = rawScore;
            }
        }

        res.quality = classifyQuality(res.artifactPct, res.validBeats);
        // Isolated watch intervals separated by gaps cannot yield RMSSD.
        if (_pairCount == 0 && sensorType.equals(HrvModels.SRC_WATCH)) {
            res.quality = HrvModels.QUALITY_POOR;
        }
        return res;
    }

    public static function attachOrthostatic(
        supineRes as HrvModels.HrvMeasurementResult,
        standRes as HrvModels.HrvMeasurementResult,
        peakStandHr as Number
    ) as HrvModels.HrvMeasurementResult {
        supineRes.isOrthostatic = true;
        supineRes.standRmssd = standRes.rmssd;
        supineRes.standLnRmssd = standRes.lnRmssd;
        supineRes.standHr = standRes.rhr;
        supineRes.peakStandHr = (peakStandHr > standRes.maxHr) ? peakStandHr : standRes.maxHr;
        supineRes.orthoDeltaHr = standRes.rhr - supineRes.rhr;
        if (supineRes.rmssd > 0.1f) {
            supineRes.orthoRmssdRatio = standRes.rmssd / supineRes.rmssd;
        } else {
            supineRes.orthoRmssdRatio = 0.0f;
        }

        supineRes.totalBeats += standRes.totalBeats;
        supineRes.validBeats += standRes.validBeats;
        supineRes.artifactCount += standRes.artifactCount;
        if (supineRes.totalBeats > 0) {
            supineRes.artifactPct = (supineRes.artifactCount.toFloat() * 100.0f) / supineRes.totalBeats.toFloat();
        }
        if (standRes.quality > supineRes.quality) {
            supineRes.quality = standRes.quality;
        }
        supineRes.durationSec += standRes.durationSec;
        return supineRes;
    }

    private function classifyQuality(artPct as Float, validBeats as Number) as Number {
        if (validBeats < 20 || artPct > 10.0f) {
            return HrvModels.QUALITY_POOR;
        }
        if (artPct >= 5.0f) {
            return HrvModels.QUALITY_FAIR;
        }
        return HrvModels.QUALITY_GOOD;
    }

    private function isBeatArtifact(
        rrMs as Float,
        med as Float,
        prev as Float,
        winSize as Number,
        cleanCount as Number
    ) as Boolean {
        // Compensatory pause guard immediately after a rejected premature beat
        if (_lastRejectedShort && med > 0.0f) {
            if (((rrMs - med) / med) > 0.5f * _thresholdFrac) {
                return true;
            }
            if (prev > 0.0f && ((rrMs - prev) / prev) > 0.5f * _thresholdFrac && rrMs > med) {
                return true;
            }
        }

        var jumpFrac = (_prevWasClean && prev > 0.0f) ? (absFloat(rrMs - prev) / prev) : 0.0f;
        var predErr = 999.0f;
        if (_prevWasClean && _prev2WasClean && cleanCount >= 2) {
            var prev2 = _cleanRrs[cleanCount - 2];
            var pred = prev + TREND_DAMP * (prev - prev2);
            predErr = absFloat(rrMs - pred) / prev;
        }

        var jumpCap = minFloat(_thresholdFrac + 0.05f, 0.25f);
        var predCap = minFloat(_thresholdFrac + 0.05f, 0.24f);
        var madFrac = (winSize >= 5 && med > 0.0f) ? (_winMad / med) : 0.0f;
        var highRsaOrStartup = (winSize < 8 || madFrac >= HIGH_RSA_MAD_FRAC);
        var smoothStep = _prevWasClean && (
            jumpFrac <= jumpCap ||
            (_prev2WasClean && highRsaOrStartup && jumpFrac <= MAX_SLOPE_JUMP && predErr <= predCap)
        );

        // Local median deviation check (MAD-scaled for high RSA, bounded by MAX_RSA_DEV)
        if (med > 0.0f) {
            var devMed = absFloat(rrMs - med) / med;
            var medTol = _thresholdFrac;
            if (winSize >= 5 && madFrac >= MAD_WIDEN_MIN_FRAC) {
                var madScale = _prevWasClean ? 2.0f : 1.0f;
                medTol = minFloat(_thresholdFrac + madScale * madFrac, MAX_RSA_DEV);
            }
            if (devMed > medTol) {
                var smoothOverride = smoothStep && _prev2WasClean && highRsaOrStartup && predErr <= predCap && devMed <= MAX_RSA_DEV;
                var postRejectAnchor = !_prevWasClean && prev > 0.0f && (absFloat(rrMs - prev) / prev) <= _thresholdFrac && devMed <= MAX_RSA_DEV;
                if (!smoothOverride && !postRejectAnchor) {
                    return true;
                }
            }
        }

        // Adjacent jump / trajectory smoothness guard on continuous clean pairs
        if (_prevWasClean && prev > 0.0f && !smoothStep) {
            return true;
        }

        return false;
    }

    private function pushRecentWindow(rrMs as Float) as Void {
        var n = _recentWindow.size();
        if (n < WINDOW_SIZE) {
            _recentWindow.add(rrMs);
            return;
        }
        for (var i = 0; i < WINDOW_SIZE - 1; i++) {
            _recentWindow[i] = _recentWindow[i + 1];
        }
        _recentWindow[WINDOW_SIZE - 1] = rrMs;
    }

    private function updateWindowStats() as Void {
        var n = _recentWindow.size();
        if (n < 3) {
            _winMed = 0.0f;
            _winMad = 0.0f;
            return;
        }
        for (var i = 0; i < n; i++) {
            _sortScratch[i] = _recentWindow[i];
        }
        sortFloatPrefix(_sortScratch, n);
        _winMed = medianFromSorted(_sortScratch, n);
        if (n < 5) {
            _winMad = 0.0f;
            return;
        }
        for (var i = 0; i < n; i++) {
            _sortScratch[i] = absFloat(_sortScratch[i] - _winMed);
        }
        sortFloatPrefix(_sortScratch, n);
        _winMad = medianFromSorted(_sortScratch, n);
    }

    private function sortFloatPrefix(arr as Array<Float>, n as Number) as Void {
        for (var i = 0; i < n - 1; i++) {
            for (var j = 0; j < n - i - 1; j++) {
                if (arr[j] > arr[j + 1]) {
                    var tmp = arr[j];
                    arr[j] = arr[j + 1];
                    arr[j + 1] = tmp;
                }
            }
        }
    }

    private function medianFromSorted(arr as Array<Float>, n as Number) as Float {
        if ((n % 2) == 1) {
            return arr[n / 2];
        }
        return (arr[n / 2 - 1] + arr[n / 2]) / 2.0f;
    }

    private function minFloat(a as Float, b as Float) as Float {
        return (a < b) ? a : b;
    }

    private function absFloat(v as Float) as Float {
        return (v < 0.0f) ? -v : v;
    }
}
