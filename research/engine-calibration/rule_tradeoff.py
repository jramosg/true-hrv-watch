"""Trade-off between false alarms (stationary athlete) and sensitivity (real HRV drop) for readiness rule variants.
V0 = current engine (Python mirror of BaselineEngine.evaluate, includes every rule).
V1..V3 = simplified alternatives that use the same baseline definitions (60-day mean/SD of prior eligible days, SD floor 0.08).
Usage: python3 -B rule_tradeoff.py [repo root]"""
import importlib.util, math, os, random, sys
sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
root = sys.argv[1] if len(sys.argv) > 1 else os.path.abspath(os.path.join(HERE, "..", ".."))
spec = importlib.util.spec_from_file_location("vp", os.path.join(root, "tests", "verify_project.py"))
vp = importlib.util.module_from_spec(spec); spec.loader.exec_module(vp)
DAY = 86400; T0 = 1_700_000_000
SD_TRUE = 0.12; MEAN = 4.0

def series(drop_sd, drop_len, seed, n_pre=70, phi=0.3):
    """ln rMSSD series: n_pre stationary days, then drop_len days shifted by -drop_sd*SD_TRUE, then 10 recovery days."""
    rnd = random.Random(seed); e = 0.0; out = []
    for d in range(n_pre + drop_len + 10):
        e = phi * e + math.sqrt(1 - phi * phi) * rnd.gauss(0, SD_TRUE)
        shift = -drop_sd * SD_TRUE if n_pre <= d < n_pre + drop_len else 0.0
        out.append(MEAN + shift + e)
    return out

def baseline(prior):
    w = prior[-60:]
    m = sum(w) / len(w)
    sd = math.sqrt(sum((x - m) ** 2 for x in w) / (len(w) - 1)) if len(w) > 1 else 0.0
    return m, max(sd, 0.08)

def rule_v1(lns, i):   # two-day confirmation
    m, sd = baseline(lns[:i]); z0 = (lns[i] - m) / sd; z1 = (lns[i - 1] - m) / sd
    if z0 < -1 and z1 < -1: return "RED"
    if z0 < -1 or (z0 < -0.5 and z1 < -0.5): return "AMBER"
    return "GREEN"
def rule_v2(lns, i):   # 7-day mean vs SWC band (HRV-guided training style)
    m, sd = baseline(lns[:i]); m7 = sum(lns[i - 6:i + 1]) / 7
    if m7 < m - 1.0 * sd: return "RED"
    if m7 < m - 0.5 * sd: return "AMBER"
    return "GREEN"
def rule_v3(lns, i):   # same single-day structure, wider thresholds
    m, sd = baseline(lns[:i]); z = (lns[i] - m) / sd
    if z < -1.5: return "RED"
    if z < -1.0: return "AMBER"
    return "GREEN"
def rule_v0(lns, i):
    hist = [vp.make_daily_record(f"d{k:04d}", T0 + k * DAY, lns[k], rhr=52.0) for k in range(max(0, i - 74), i)]
    rec = vp.make_daily_record(f"d{i:04d}", T0 + i * DAY, lns[i], rhr=52.0)
    return vp.ref_baseline_evaluate(rec, hist)["advice"]
RULES = [("V0 motor completo (con confirmacion 2 dias)", rule_v0), ("V1 confirmar 2 dias", rule_v1),
         ("V2 media 7d vs banda SWC", rule_v2), ("V3 umbrales -1.0/-1.5 SD, 1 dia", rule_v3)]

N = 150
print(f"{N} trials per cell; true day-to-day SD(ln)={SD_TRUE}, AR(1) phi=0.3; drop lasts 5 days then 10 recovery days\n")
hdr = "rule".ljust(34) + " | H0: non-green% (RED%) | detect<=2d for drop of: -0.5SD  -1.0SD  -1.5SD  -2.0SD | mean latency(d) @-1.0SD"
print(hdr); print("-" * len(hdr))
for name, fn in RULES:
    # H0 false alarms (no drop), days 31..69 only
    ng = rd = tot = 0
    for s in range(N):
        ls = series(0.0, 0, 5000 + s)
        for i in range(31, 70):
            a = fn(ls, i); tot += 1; ng += (a != "GREEN"); rd += (a == "RED")
    det = []; lat = []
    for drop in (0.5, 1.0, 1.5, 2.0):
        hit = 0
        for s in range(N):
            ls = series(drop, 5, 9000 + s)
            first = None
            for k in range(0, 5):
                if fn(ls, 70 + k) != "GREEN": first = k; break
            if first is not None and first <= 1: hit += 1
            if drop == 1.0 and first is not None: lat.append(first + 1)
        det.append(100 * hit / N)
    ml = (sum(lat) / len(lat)) if lat else float('nan')
    print(name.ljust(34) + f" | {100*ng/tot:6.1f}% ({100*rd/tot:4.1f}%)       | " + "      ".join(f"{x:5.1f}%" for x in det) + f"            | {ml:4.2f}")
