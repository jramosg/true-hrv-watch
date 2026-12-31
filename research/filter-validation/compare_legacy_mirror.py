"""Diff LegacyHrvCalc (Python mirror in tests/hrv_filter_study.py) against the
independent LegacyCalc port (mc_port.LegacyCalc) on identical RR streams.
Usage: python3 -B compare_legacy_mirror.py [repo_root]"""
import ast, math, os, random, sys
sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import mc_port, gen, run_study as R

REPO_ROOT = sys.argv[1] if len(sys.argv) > 1 else os.path.abspath(os.path.join(HERE, "..", ".."))
STUDY_PATH = os.path.join(REPO_ROOT, "tests", "hrv_filter_study.py")
tree = ast.parse(open(STUDY_PATH, encoding="utf-8").read(), STUDY_PATH)
cls_node = next(n for n in tree.body if isinstance(n, ast.ClassDef) and n.name == "LegacyHrvCalc")
ns = {"math": math}
exec(compile(ast.Module([cls_node], []), STUDY_PATH, "exec"), ns)
LegRef = ns["LegacyHrvCalc"]


def fuzz_stream(rng):
    n = rng.choice((60, 150, 300, 600))
    style = rng.choice(("walk", "rsa", "int_ties", "noisy"))
    out = []
    x = rng.uniform(550, 1500)
    ph = rng.random()
    for _ in range(n):
        if style == "walk":
            x += rng.gauss(0, 25); x = min(max(x, 400), 1800); v = x
        elif style == "rsa":
            ph += 1 / rng.uniform(5, 12); v = 1000 + 250 * math.sin(2 * math.pi * ph) + rng.gauss(0, 15)
        elif style == "int_ties":
            v = rng.choice((800, 850, 900, 960, 1000, 1040, 1100, 1200, 1250, 1500, 1000, 1000, 1000))
        else:
            v = rng.uniform(450, 1700)
        r = rng.random()
        if r < 0.04: v *= rng.uniform(0.4, 0.8)
        elif r < 0.07: v *= rng.uniform(1.25, 1.9)
        elif r < 0.075: v = rng.choice((250, 299.9, 300.0, 2000.0, 2000.1, 2500))
        if style != "int_ties": v = round(v * 1.024) / 1.024
        if rng.random() < 0.02: out.append(("g",))
        out.append(("b", v, "N", -1))
    return out


streams = []
S = R.scenarios()
n_tr = 3 if os.environ.get("FAST") == "1" else 40
n_fz = 200 if os.environ.get("FAST") == "1" else 4000
for name in S:
    for t in range(n_tr):
        spec = S[name](random.Random(f"{name}:{t}"))
        streams.append(gen.clean_stream(spec["clean"]))
        if spec["stream"] is not None: streams.append(spec["stream"])
rng = random.Random("fuzz")
for _ in range(n_fz): streams.append(fuzz_stream(rng))
for f32 in (False, True):
    mc_port.F32 = f32; nd = 0; ns_ = 0; beats = 0
    for st in streams:
        for thr in (15, 20, 25):
            r = LegRef(thr); p = mc_port.LegacyCalc(thr); ra = []; pa = []
            for it in st:
                if it[0] == "g": r.add_gap(); p.add_gap()
                else: ra.append(r.add_beat(it[1])); pa.append(p.add_beat(it[1]))
            d = sum(1 for x, y in zip(ra, pa, strict=False) if x != y); beats += len(ra)
            nd += d; ns_ += (d > 0)
    print(f"legacy mirror vs LegacyCalc ({'f32' if f32 else 'f64'}): beats {beats}, diverging stream-runs {ns_}, differing decisions {nd}")
mc_port.F32 = True
