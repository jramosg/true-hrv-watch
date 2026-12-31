"""Independent re-port of the final `source/hrv/HrvCalculator.mc` (adds
MAD_WIDEN_MIN_FRAC = 0.05).  Written directly from the .mc text, line by line,
including the literal bubble sort (sortFloatPrefix) and the _sortScratch
array.  Float32 emulation via mc_port.f (double op + round to binary32 is
exact for + - * / ; see mc_port.py)."""
from mc_port import f, absf, minf, _Base


class PatchedCalc(_Base):
    WINDOW_SIZE = 11

    def __init__(self, threshold_pct):
        # private const ...f
        self.MIN_RR_MS = f(300.0)
        self.MAX_RR_MS = f(2000.0)
        self.MAX_RSA_DEV = f(0.55)
        self.MAX_SLOPE_JUMP = f(0.32)
        self.TREND_DAMP = f(0.65)
        self.HIGH_RSA_MAD_FRAC = f(0.08)
        self.MAD_WIDEN_MIN_FRAC = f(0.05)
        self._thresholdFrac = f(f(float(threshold_pct)) / f(100.0))
        self._sortScratch = [f(0.0)] * 11
        self.reset()

    # names expected by mc_port._Base
    @property
    def clean(self):
        return self._cleanRrs

    @property
    def total_beats(self):
        return self._totalBeats

    @property
    def artifact_count(self):
        return self._artifactCount

    @property
    def pair_count(self):
        return self._pairCount

    @property
    def nn50_count(self):
        return self._nn50Count

    @property
    def sum_sq_diff(self):
        return self._sumSqDiff

    @property
    def min_hr(self):
        return self._minHr

    @property
    def max_hr(self):
        return self._maxHr

    def reset(self):
        self._cleanRrs = []
        self._recentWindow = []
        self._winMed = f(0.0)
        self._winMad = f(0.0)
        self._prevWasClean = False
        self._prev2WasClean = False
        self._lastRejectedShort = False
        self._consecutiveRejects = 0
        self._sumSqDiff = f(0.0)
        self._pairCount = 0
        self._nn50Count = 0
        self._totalBeats = 0
        self._artifactCount = 0
        self._minHr = 0
        self._maxHr = 0
        self._lastRr = f(0.0)
        self.reseeds = 0

    def add_beat(self, rrMs):
        rrMs = f(rrMs)
        self._totalBeats += 1

        if rrMs < self.MIN_RR_MS or rrMs > self.MAX_RR_MS:
            self._artifactCount += 1
            self._prevWasClean = False
            self._prev2WasClean = False
            self._lastRejectedShort = (rrMs < self.MIN_RR_MS)
            return False

        winSize = len(self._recentWindow)
        cleanCount = len(self._cleanRrs)
        med = self._winMed if winSize >= 3 else f(0.0)
        prev = self._cleanRrs[cleanCount - 1] if cleanCount > 0 else f(0.0)

        rejected = self.isBeatArtifact(rrMs, med, prev, winSize, cleanCount)

        addPair = False
        diff = f(0.0)
        if (not rejected) and self._prevWasClean and prev > f(0.0):
            diff = f(rrMs - prev)
            addPair = True

        if rejected:
            self._lastRejectedShort = (
                med > f(0.0)
                and rrMs < f(med * f(f(1.0) - f(f(0.5) * self._thresholdFrac))))
            self._consecutiveRejects += 1
            if self._consecutiveRejects >= 4:
                self._recentWindow = []
                self._winMed = f(0.0)
                self._winMad = f(0.0)
                self._consecutiveRejects = 0
                self._lastRejectedShort = False
                self._prev2WasClean = False
                addPair = False
                self.reseeds += 1
            else:
                self._artifactCount += 1
                self._prevWasClean = False
                self._prev2WasClean = False
                return False
        else:
            self._consecutiveRejects = 0
            self._lastRejectedShort = False

        if addPair:
            self._sumSqDiff = f(self._sumSqDiff + f(diff * diff))
            self._pairCount += 1
            if absf(diff) > f(50.0):
                self._nn50Count += 1
            self._prev2WasClean = True
        else:
            self._prev2WasClean = False

        self._cleanRrs.append(rrMs)
        self._lastRr = rrMs
        self._prevWasClean = True

        self.pushRecentWindow(rrMs)
        self.updateWindowStats()

        instHr = int(round(f(f(60000.0) / rrMs)))
        if self._minHr == 0 or instHr < self._minHr:
            self._minHr = instHr
        if instHr > self._maxHr:
            self._maxHr = instHr
        return True

    def add_gap(self):
        self._prevWasClean = False
        self._prev2WasClean = False
        self._lastRejectedShort = False

    def isBeatArtifact(self, rrMs, med, prev, winSize, cleanCount):
        thr = self._thresholdFrac
        if self._lastRejectedShort and med > f(0.0):
            if f(f(rrMs - med) / med) > f(f(0.5) * thr):
                return True
            if (prev > f(0.0) and f(f(rrMs - prev) / prev) > f(f(0.5) * thr)
                    and rrMs > med):
                return True

        jumpFrac = (f(absf(f(rrMs - prev)) / prev)
                    if (self._prevWasClean and prev > f(0.0)) else f(0.0))
        predErr = f(999.0)
        if self._prevWasClean and self._prev2WasClean and cleanCount >= 2:
            prev2 = self._cleanRrs[cleanCount - 2]
            pred = f(prev + f(self.TREND_DAMP * f(prev - prev2)))
            predErr = f(absf(f(rrMs - pred)) / prev)

        jumpCap = minf(f(thr + f(0.05)), f(0.25))
        predCap = minf(f(thr + f(0.05)), f(0.24))
        madFrac = (f(self._winMad / med)
                   if (winSize >= 5 and med > f(0.0)) else f(0.0))
        highRsaOrStartup = (winSize < 8 or madFrac >= self.HIGH_RSA_MAD_FRAC)
        smoothStep = self._prevWasClean and (
            jumpFrac <= jumpCap or
            (self._prev2WasClean and highRsaOrStartup
             and jumpFrac <= self.MAX_SLOPE_JUMP and predErr <= predCap)
        )

        if med > f(0.0):
            devMed = f(absf(f(rrMs - med)) / med)
            medTol = thr
            if winSize >= 5 and madFrac >= self.MAD_WIDEN_MIN_FRAC:
                madScale = f(2.0) if self._prevWasClean else f(1.0)
                medTol = minf(f(thr + f(madScale * madFrac)), self.MAX_RSA_DEV)
            if devMed > medTol:
                smoothOverride = (smoothStep and self._prev2WasClean
                                  and highRsaOrStartup and predErr <= predCap
                                  and devMed <= self.MAX_RSA_DEV)
                postRejectAnchor = ((not self._prevWasClean) and prev > f(0.0)
                                    and f(absf(f(rrMs - prev)) / prev) <= thr
                                    and devMed <= self.MAX_RSA_DEV)
                if (not smoothOverride) and (not postRejectAnchor):
                    return True

        if self._prevWasClean and prev > f(0.0) and (not smoothStep):
            return True
        return False

    def pushRecentWindow(self, rrMs):
        n = len(self._recentWindow)
        if n < self.WINDOW_SIZE:
            self._recentWindow.append(rrMs)
            return
        for i in range(self.WINDOW_SIZE - 1):
            self._recentWindow[i] = self._recentWindow[i + 1]
        self._recentWindow[self.WINDOW_SIZE - 1] = rrMs

    def updateWindowStats(self):
        n = len(self._recentWindow)
        if n < 3:
            self._winMed = f(0.0)
            self._winMad = f(0.0)
            return
        for i in range(n):
            self._sortScratch[i] = self._recentWindow[i]
        self.sortFloatPrefix(self._sortScratch, n)
        self._winMed = self.medianFromSorted(self._sortScratch, n)
        if n < 5:
            self._winMad = f(0.0)
            return
        for i in range(n):
            self._sortScratch[i] = absf(f(self._sortScratch[i] - self._winMed))
        self.sortFloatPrefix(self._sortScratch, n)
        self._winMad = self.medianFromSorted(self._sortScratch, n)

    @staticmethod
    def sortFloatPrefix(arr, n):
        for i in range(n - 1):
            for j in range(n - i - 1):
                if arr[j] > arr[j + 1]:
                    tmp = arr[j]
                    arr[j] = arr[j + 1]
                    arr[j + 1] = tmp

    @staticmethod
    def medianFromSorted(arr, n):
        if n % 2 == 1:
            return arr[n // 2]
        return f(f(arr[n // 2 - 1] + arr[n // 2]) / f(2.0))
