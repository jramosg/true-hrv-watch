"""Hand-derived cases for the PATCHED filter (read from the .mc, not run)."""
import os, sys
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mc_port import NewCalc, LegacyCalc
from mc_port_patched import PatchedCalc
bad = []
def chk(n, c, d=""):
    print(("ok   " if c else "FAIL ") + n, d)
    if not c: bad.append(n)
def feed(cls, seq, thr=20, gaps=()):
    c = cls(thr); acc = []
    for x in seq:
        acc.append(c.add_beat(float(x)))
    return c, acc
# shared basics (same values as test_ports.py)
c, a = feed(PatchedCalc, [1000]*10); chk("P const", all(a) and c.pair_count == 9 and c.compute_result()["rmssd"] == 0)
c, a = feed(PatchedCalc, [1000, 1020]*5); chk("P alt20", all(a) and abs(c.compute_result()["rmssd"]-20) < 1e-4)
c, a = feed(PatchedCalc, [1000, 1000, 250, 1000, 1000]); chk("P oob", a == [True, True, False, True, True] and c.pair_count == 2)
c, a = feed(PatchedCalc, [1000]*5+[1250], 25); chk("P boundary thr25 accept", a[-1] is True)
c, a = feed(PatchedCalc, [1000]*5+[1250], 20); chk("P boundary thr20 reject", a[-1] is False)
c, a = feed(PatchedCalc, [1000]*6+[1400]*4+[1400]); chk("P reseed", a == [True]*6+[False]*3+[True, True] and c.reseeds == 1)
c, a = feed(PatchedCalc, [1000]*6+[700, 1300, 1000]); chk("P PVC+pause rejected", a == [True]*6+[False, False, True])
# the patch itself.  Window of 8: 1000,1010,990,1000,1010,990,1000,1000
#   sorted 990 990 1000 1000 1000 1000 1010 1010 -> median 1000;
#   |dev| sorted 0 0 0 0 10 10 10 10 -> MAD 5 -> madFrac 0.005 (< 0.05)
#   next beat 792: devMed .208, jump from prev 1000 = .208 <= jumpCap .25
#   OLD tol = .2 + 2*.005 = .21 -> accepted ; PATCHED tol = .2 -> rejected
w = [1000, 1010, 990, 1000, 1010, 990, 1000, 1000]
c, a = feed(NewCalc, w + [792]);     chk("OLD accepts 792 (low MAD)", a[-1] is True)
c, a = feed(PatchedCalc, w + [792]); chk("PATCHED rejects 792 (low MAD)", a[-1] is False)
c, a = feed(LegacyCalc, w[-5:] + [792]); chk("LEGACY rejects 792", a[-1] is False)
c, a = feed(PatchedCalc, w + [800]); chk("PATCHED accepts 800 (dev .20 not > .20)", a[-1] is True)
# high-MAD window still widens: window of 8 = [1000,1150,1000,850]*2
#   sorted 850 850 1000 1000 1000 1000 1150 1150 -> med 1000; |dev| 0/150 -> MAD 75
#   madFrac .075 (>= .05, < .08) -> tol = .2 + 2*.075 = .35 ; next beat 700:
#   devMed .30 <= .35, jump from 850 = .176 <= jumpCap -> accepted (OLD and PATCHED)
#   with the plain .2 tolerance it would be rejected (smooth override needs madFrac>=.08)
hw = [1000, 1150, 1000, 850]*2
c, a = feed(NewCalc, hw + [700]);     chk("OLD accepts 700 (MAD .075)", all(a))
c, a = feed(PatchedCalc, hw + [700]); chk("PATCHED accepts 700 (MAD .075)", all(a))
c, a = feed(LegacyCalc, hw + [700]);  chk("LEGACY rejects 700", a[-1] is False)
print("FAILURES", bad) if bad else print("all patched hand tests passed")
sys.exit(1 if bad else 0)
