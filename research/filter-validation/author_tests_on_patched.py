"""Replay the repository's algorithm tests (tests/verify_project.py 3, 3b-3e) on
the float32 Monkey C port (final PatchedCalc) to verify device float32 semantics."""
import math, os, sys
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from mc_port_patched import PatchedCalc as NewCalc
def feed(c, xs): return [c.add_beat(x) for x in xs]
res = []
c = NewCalc(20); a = feed(c, [1000.0, 1040.0, 980.0, 1020.0, 1010.0, 960.0]); a2 = c.add_beat(1600.0); a3 = c.add_beat(1000.0)
r = c.compute_result()
res.append(("3 exact math", all(a) and a2 is False and a3 is True and abs(r["rmssd"] - math.sqrt(9400/5)) < 1e-3 and r["artifactCount"] == 1 and abs(r["pnn50"] - 20) < 1e-3, r["rmssd"]))
c = NewCalc(20); feed(c, [1000.0]*4); a = feed(c, [650.0]*3); b = c.add_beat(650.0); d = c.add_beat(655.0)
res.append(("3b reseed", a == [False]*3 and b and d and c.artifact_count == 3 and c.pair_count == 4, (a, b, d, c.pair_count)))
ok = True; det = []
for mean_rr, amp in ((1200.0, 0.20), (1400.0, 0.25)):
    seq = []; t = 0.0
    while t < 120.0:
        rr = mean_rr * (1 + amp * math.sin(2*math.pi*0.1*t)); seq.append(rr); t += rr/1000.0
    gt = math.sqrt(sum((seq[i+1]-seq[i])**2 for i in range(len(seq)-1)) / (len(seq)-1))
    c = NewCalc(20); acc = feed(c, seq); r = c.compute_result()
    ok &= all(acc) and abs(r["rmssd"] - gt) < 0.01
    det.append((mean_rr, amp, acc.count(False), r["rmssd"], gt))
res.append(("3c 6/min RSA", ok, det))
c = NewCalc(25); feed(c, [800.0, 805.0, 795.0, 802.0, 798.0]); x = (c.add_beat(520.0), c.add_beat(960.0), c.add_beat(801.0))
res.append(("3d prem+pause", x == (False, False, True) and c.artifact_count == 2 and c.compute_result()["rmssd"] < 10, x))
c = NewCalc(20); feed(c, [1000.0]*8); x = (c.add_beat(1180.0), c.add_beat(1400.0))
c2 = NewCalc(20); feed(c2, [1000.0, 1005.0, 995.0, 1002.0, 998.0]); y = c2.add_beat(650.0); c2.add_gap(); z = c2.add_beat(1120.0)
res.append(("3e ramp+gap", x == (True, False) and y is False and z is True, (x, y, z)))
for n, o, d in res: print(("ok   " if o else "FAIL ") + n, d)
