"""Diff RefHrvCalc (Python mirror in tests/verify_project.py) against the
independent pre-gate port (mc_port.NewCalc) on identical RR streams.
Note: RefHrvCalc in tests/verify_project.py includes the final MAD_WIDEN_MIN_FRAC
gate; see compare_mirror2.py for the exact match against PatchedCalc.
RefHrvCalc source is parsed via AST (no import => no .pyc written in tests/)."""
import ast, collections, math, os, random, sys
sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import mc_port, gen, run_study as R

REPO_ROOT = sys.argv[1] if len(sys.argv) > 1 else os.path.abspath(os.path.join(HERE, "..", ".."))
VP_PATH = os.path.join(REPO_ROOT, "tests", "verify_project.py")
tree = ast.parse(open(VP_PATH, encoding="utf-8").read(), VP_PATH)
cls_node = next(n for n in tree.body if isinstance(n, ast.ClassDef) and n.name == "RefHrvCalc")
ns = {"math": math}
exec(compile(ast.Module([cls_node], []), VP_PATH, "exec"), ns)
Ref = ns["RefHrvCalc"]

def run_ref(thr, stream):
    c = Ref(thr); acc = []
    for it in stream:
        if it[0] == 'g': c.add_gap()
        else: acc.append(c.add_beat(it[1]))
    rm = math.sqrt(c.sum_sq / c.pairs) if c.pairs else 0.0
    return acc, rm, c.pairs, c.artifacts, c.total

def run_port(thr, stream, f32):
    mc_port.F32 = f32
    c = mc_port.NewCalc(thr); acc = []
    for it in stream:
        if it[0] == 'g': c.add_gap()
        else: acc.append(c.add_beat(it[1]))
    r = c.compute_result()
    return acc, r["rmssd"], c.pair_count, c.artifact_count, c.total_beats

def fuzz_stream(rng):
    n = rng.choice((60, 150, 300, 600))
    style = rng.choice(("walk", "rsa", "int_ties", "noisy"))
    out = []
    x = rng.uniform(550, 1500)
    ph = rng.random()
    for _i in range(n):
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
        streams.append((name, gen.clean_stream(spec["clean"])))
        if spec["stream"] is not None: streams.append((name, spec["stream"]))
rng = random.Random("fuzz")
for _i in range(n_fz): streams.append(("fuzz", fuzz_stream(rng)))

tot_beats = 0
for label, f32 in (("port in float64 vs RefHrvCalc (logic check)", False),
                   ("port in float32 vs RefHrvCalc (f32 effect)", True)):
    div_streams = 0; div_beats = 0; rm_div = 0; maxrel = 0; byname = collections.Counter(); ex = []
    tot_beats = 0
    for name, st in streams:
        for thr in (15, 20, 25):
            ra, rr_, rp, rart, rtot = run_ref(thr, st)
            pa, pr_, pp, part, ptot = run_port(thr, st, f32)
            tot_beats += len(ra)
            nd = sum(1 for x, y in zip(ra, pa, strict=False) if x != y)
            rel = abs(rr_ - pr_) / rr_ if rr_ > 0 else abs(pr_)
            if nd or rel > 1e-6 or rp != pp or rart != part:
                div_streams += 1; div_beats += nd; byname[name.split('_')[0]] += 1
                if rel > 1e-6: rm_div += 1
                maxrel = max(maxrel, rel)
                if len(ex) < 3:
                    i = next((k for k, (x, y) in enumerate(zip(ra, pa, strict=False)) if x != y), None)
                    ex.append((name, thr, nd, i, rr_, pr_))
    print(f"[{label}] streams x thr compared: {len(streams)*3}, beats: {tot_beats}")
    print(f"   diverging stream-runs: {div_streams}, differing accept/reject decisions: {div_beats}, rMSSD differing >1e-6 rel: {rm_div}, max rel rMSSD diff: {maxrel:.3g}")
    print("   by family:", dict(byname.most_common(8)), "examples:", ex)
mc_port.F32 = True
