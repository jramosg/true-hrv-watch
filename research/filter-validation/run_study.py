"""Scenario definitions + evaluation of LEGACY vs NEW vs PATCHED over thresholds 15/20/25.
Usage: python3 -B run_study.py [n_trials] [f32|f64] [outname] [main|ho]
Set FAST=1 in the environment to default n_trials to 5 for quick verification."""
import json
import multiprocessing as mp
import os
import random
import sys

sys.dont_write_bytecode = True
os.environ.setdefault("PYTHONDONTWRITEBYTECODE", "1")
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import gen  # noqa: E402
import mc_port  # noqa: E402
from mc_port import LegacyCalc, NewCalc  # noqa: E402
from mc_port_patched import PatchedCalc  # noqa: E402

THRS = (15, 20, 25)
FILTERS = {"legacy": LegacyCalc, "new": NewCalc, "patched": PatchedCalc}
for _v in filter(None, os.environ.get("VARIANTS", "").split(",")):
    import variants  # noqa: E402
    FILTERS[_v] = variants.make(_v)
MIXED = ["pvc", "pac", "missed", "extra", "outlier", "burst"]
ALL_KINDS = ["pvc", "pac", "missed", "extra", "outlier", "burst", "bigeminy",
             "burst4", "burst6", "gap", "gap_span"]
PLAUS = {6: 0.20, 9: 0.15, 12: 0.10, 15: 0.10}   # max "plausible" RSA amp


# ---------------------------------------------------------------------------
def rsa_cell(br, amp):
    def build(rng):
        c, info = gen.gen_clean(
            rng, 180.0, rng.uniform(700, 1500), br, amp,
            rng.uniform(0.30, 0.45), rng.uniform(4, 15),
            rng.uniform(0.01, 0.04))
        st, ev, sk = gen.contaminate(rng, c, MIXED, 6)
        return dict(clean=c, stream=st, events=ev, skip=sk, info=info)
    return build


def from_base(base_fn, kinds, n_events, **kw):
    def build(rng):
        c, info = base_fn(rng)
        st, ev, sk = gen.contaminate(rng, c, kinds, n_events, **kw)
        return dict(clean=c, stream=st, events=ev, skip=sk, info=info)
    return build


def base_kind(kind):
    return lambda rng: gen.base_series(rng, kind)


def start_build(kinds, n_events):
    def build(rng):
        c, info = gen.base_mix(rng)
        if n_events == 0:
            return dict(clean=c, stream=None, events=[], skip=[], info=info)
        if n_events == 1:
            fp = [rng.randint(0, 9)]
        else:
            a = rng.randint(0, 3)
            fp = [a, a + rng.randint(3, 6)]
        st, ev, sk = gen.contaminate(rng, c, kinds, n_events, fixed_pos=fp)
        return dict(clean=c, stream=st, events=ev, skip=sk, info=info)
    return build


def ortho_build(kind):
    def build(rng):
        mean = rng.uniform(850, 1250)
        A = rng.uniform(0.27, 0.33)
        orth = dict(A=A, A_ss=A * rng.uniform(0.55, 0.8),
                    T_rec=rng.uniform(15, 30),
                    rsa_scale=rng.uniform(0.4, 0.6))
        common = dict(mean_rr=mean, br=rng.choice((9, 12, 15)),
                      rsa_amp=rng.uniform(0.06, 0.12),
                      p_in=rng.uniform(0.3, 0.45),
                      noise_sd=rng.uniform(5, 12),
                      drift_amp=rng.uniform(0.01, 0.03))
        if kind == "full":
            orth.update(onset=rng.uniform(40, 70), T_fall=rng.uniform(8, 15))
            c, info = gen.gen_clean(rng, 180.0, ortho=orth, **common)
        elif kind == "fast":
            orth.update(onset=rng.uniform(40, 70), T_fall=rng.uniform(3, 6))
            c, info = gen.gen_clean(rng, 180.0, ortho=orth, **common)
        elif kind == "vfast":
            orth.update(onset=rng.uniform(40, 70), T_fall=rng.uniform(1.5, 3))
            c, info = gen.gen_clean(rng, 180.0, ortho=orth, **common)
        elif kind == "hirsa":   # strong RSA persisting through the stand
            common.update(br=rng.choice((6, 9)),
                          rsa_amp=rng.uniform(0.12, 0.18))
            orth.update(onset=rng.uniform(40, 70), T_fall=rng.uniform(8, 15),
                        rsa_scale=rng.uniform(0.6, 0.9))
            c, info = gen.gen_clean(rng, 180.0, ortho=orth, **common)
        elif kind == "gap":     # dropout during the transition
            orth.update(onset=rng.uniform(40, 70), T_fall=rng.uniform(8, 15))
            c, info = gen.gen_clean(rng, 180.0, ortho=orth, **common)
        elif kind == "start":   # recording begins as the transition starts
            orth.update(onset=rng.uniform(0, 3), T_fall=rng.uniform(8, 15))
            c, info = gen.gen_clean(rng, 180.0, ortho=orth, **common)
        elif kind == "standcalc":   # stand calc starts 15 s after onset
            orth.update(onset=0.0, T_fall=rng.uniform(8, 15))
            c, info = gen.gen_clean(rng, 135.0, ortho=orth, **common)
            ts = info["t"]
            k0 = next(i for i, t in enumerate(ts) if t >= 15.0)
            c = c[k0:]
            info = {"t": [t - ts[k0] + 15.0 for t in ts[k0:]],
                    "lows": info["lows"][k0:]}
            orth["onset"] = -15.0
        lo = next((i for i, t in enumerate(info["t"]) if t >= orth["onset"]), 0)
        hi = next((i for i, t in enumerate(info["t"])
                   if t >= orth["onset"] + orth["T_fall"] + 10.0), len(c))
        info["trans"] = (lo, hi)
        if kind == "standcalc":
            info["trans"] = (0, 15)
        if kind == "gap":
            p = lo + rng.randint(1, 6)
            st, ev, sk = gen.contaminate(rng, c, ["gap"], 1, fixed_pos=[p])
        else:
            st, ev, sk = gen.contaminate(rng, c, MIXED, 5)
        return dict(clean=c, stream=st, events=ev, skip=sk, info=info)
    return build


def step_build(kind):
    def build(rng):
        c, info = gen.base_series(rng, "normal")
        i0 = rng.randint(40, max(41, min(100, len(c) - 60)))
        mag = rng.uniform(0.25, 0.35) * rng.choice((-1, 1))
        r = {"step_fast": 1, "step2": 2, "ramp4": 4}[kind]
        c = list(c)
        for k in range(i0, len(c)):
            frac = min(1.0, (k - i0 + 1) / r)
            c[k] = gen.quant(min(max(c[k] * (1 + mag * frac), 330.0), 1990.0))
        info["trans"] = (i0, i0 + 8)
        st, ev, sk = gen.contaminate(rng, c, MIXED, 4, min_pos=i0 + 20)
        return dict(clean=c, stream=st, events=ev, skip=sk, info=info)
    return build


def sigh_build(rng):
    c, info = gen.gen_clean(rng, 180.0, rng.uniform(800, 1300),
                            rng.choice((9, 12)), rng.uniform(0.05, 0.12),
                            rng.uniform(0.3, 0.45), rng.uniform(5, 12),
                            0.02, sighs=3)
    st, ev, sk = gen.contaminate(rng, c, MIXED, 5)
    return dict(clean=c, stream=st, events=ev, skip=sk, info=info)


def ho_ortho(shape):
    def build(rng):
        mean = rng.uniform(850, 1250)
        A = rng.uniform(0.27, 0.33)
        orth = dict(A=A, A_ss=A * rng.uniform(0.55, 0.8),
                    T_rec=rng.uniform(15, 30),
                    rsa_scale=rng.uniform(0.4, 0.6), shape=shape,
                    onset=rng.uniform(40, 70), T_fall=rng.uniform(6, 15))
        c, info = gen.gen_clean(rng, 180.0, ortho=orth, mean_rr=mean,
                                br=rng.choice((9, 12, 15)),
                                rsa_amp=rng.uniform(0.06, 0.12),
                                p_in=rng.uniform(0.3, 0.45),
                                noise_sd=rng.uniform(5, 12),
                                drift_amp=rng.uniform(0.01, 0.03))
        lo = next((i for i, t in enumerate(info["t"]) if t >= orth["onset"]), 0)
        hi = next((i for i, t in enumerate(info["t"])
                   if t >= orth["onset"] + orth["T_fall"] + 10.0), len(c))
        info["trans"] = (lo, hi)
        st, ev, sk = gen.contaminate(rng, c, MIXED, 5)
        return dict(clean=c, stream=st, events=ev, skip=sk, info=info)
    return build


def ho_lowhrv_rsa13(kinds):
    def build(rng):
        c, info = gen.gen_clean(rng, 180.0, rng.uniform(700, 1100),
                                rng.choice((12, 15)), rng.uniform(0.01, 0.03),
                                rng.uniform(0.30, 0.45), rng.uniform(2, 6),
                                rng.uniform(0.005, 0.02),
                                target_rmssd=rng.uniform(8, 25))
        st, ev, sk = gen.contaminate(rng, c, kinds, 6)
        return dict(clean=c, stream=st, events=ev, skip=sk, info=info)
    return build


def heldout():
    S = {}
    for k in ("pvc_ho", "pac_ho", "outlier_ho"):
        S[f"HO_{k}_mix"] = from_base(gen.base_mix, [k], 6)
        S[f"HO_{k}_normal"] = from_base(base_kind("normal"), [k], 6)
        S[f"HO_{k}_lowhrv"] = from_base(base_kind("lowhrv"), [k], 6)
        S[f"HO_{k}_verylow"] = from_base(base_kind("verylow"), [k], 6)
    S["HO_lowhrv_rsa1-3_mixed"] = ho_lowhrv_rsa13(MIXED)
    S["HO_lowhrv_rsa1-3_pvc_ho"] = ho_lowhrv_rsa13(["pvc_ho"])
    S["HO_lowhrv_rsa1-3_pac_ho"] = ho_lowhrv_rsa13(["pac_ho"])
    for shape in ("linear", "smooth", "delayed", "twostage", "overshoot"):
        S[f"HO_ortho_{shape}"] = ho_ortho(shape)
    for name, kind in (("gap+pvc", "gap+pvc"), ("gap+n1+pvc", "gap+n1+pvc"),
                       ("gap+n2+outlier", "gap+n2+outlier"),
                       ("pvc+n1+gap", "pvc+n1+gap"),
                       ("outlier+gap", "outlier+gap"),
                       ("gap+pvc_ho", "gap+pvc_ho"),
                       ("gap+n1+pac_ho", "gap+n1+pac_ho"),
                       ("gap+n2+extra", "gap+n2+extra"),
                       ("gap+burst", "gap+burst"),
                       ("gap+n1+outlier_ho", "gap+n1+outlier_ho")):
        S[f"HO_near_{name}"] = from_base(gen.base_mix, [kind], 3)
    S["HO_near_gap_hirsa_pvc_ho"] = from_base(base_kind("highrsa"),
                                              ["gap+n1+pvc_ho"], 3)
    return S


def scenarios():
    S = {}
    for br in (6, 9, 12, 15):
        for a in (3, 5, 10, 15, 20, 30):
            tag = "plaus" if a / 100 <= PLAUS[br] + 1e-9 else "extreme"
            S[f"rsa_br{br:02d}_a{a:02d}[{tag}]"] = rsa_cell(br, a / 100)
    S["lowhrv_10-25_mixed"] = from_base(base_kind("lowhrv"), MIXED, 6)
    S["verylow_4-9_mixed"] = from_base(base_kind("verylow"), MIXED, 6)
    S["mixed_lo_3pct"] = from_base(gen.base_mix, MIXED, 5)
    S["mixed_hi_8pct"] = from_base(gen.base_mix, MIXED, 14, spacing=5)
    for k in ALL_KINDS:
        S[f"K_{k}"] = from_base(gen.base_mix, [k], 6)
    for k in ("pvc", "pac", "missed", "extra", "outlier", "burst", "gap_span",
              "burst4"):
        S[f"LH_{k}"] = from_base(base_kind("lowhrv"), [k], 6)
    for k in ("pvc", "outlier", "burst"):
        S[f"VL_{k}"] = from_base(base_kind("verylow"), [k], 6)
    # same artifact kinds but never in the first 20 beats (isolates startup)
    for k in ("pvc", "pac", "burst"):
        S[f"LATE_LH_{k}"] = from_base(base_kind("lowhrv"), [k], 6, min_pos=20)
        S[f"LATE_VL_{k}"] = from_base(base_kind("verylow"), [k], 6, min_pos=20)
        S[f"LATE_K_{k}"] = from_base(gen.base_mix, [k], 6, min_pos=20)
    # first 10 beats
    S["start_clean"] = start_build([], 0)
    for k in ("pvc", "pac", "outlier", "extra", "missed", "burst"):
        S[f"start_{k}"] = start_build([k], 1)
    S["start_2events"] = start_build(MIXED, 2)
    # gaps
    S["gapA_clean_gap"] = from_base(gen.base_mix, ["gap"], 3)
    S["gapA_hirsa"] = from_base(base_kind("highrsa"), ["gap"], 3)
    S["gapB_span"] = from_base(gen.base_mix, ["gap_span"], 3)
    S["gapC_gap+pvc"] = from_base(gen.base_mix, ["gap+pvc"], 3)
    S["gapD_gap+outlier"] = from_base(gen.base_mix, ["gap+outlier"], 3)
    S["gapE_gap+extra"] = from_base(gen.base_mix, ["gap+extra"], 3)
    # legit fast changes
    S["ortho_full"] = ortho_build("full")
    S["ortho_fast"] = ortho_build("fast")
    S["ortho_start"] = ortho_build("start")
    S["ortho_standcalc"] = ortho_build("standcalc")
    S["ortho_vfast_1.5-3s"] = ortho_build("vfast")
    S["ortho_hirsa"] = ortho_build("hirsa")
    S["ortho_gap_in_transition"] = ortho_build("gap")
    S["legit_step1"] = step_build("step_fast")
    S["legit_step2"] = step_build("step2")
    S["legit_ramp4"] = step_build("ramp4")
    S["legit_sigh"] = sigh_build
    return S


# ---------------------------------------------------------------------------
def run_stream(cls, thr, stream):
    c = cls(thr)
    acc, tags, eids = [], [], []
    for it in stream:
        if it[0] == "g":
            c.add_gap()
        else:
            acc.append(c.add_beat(it[1]))
            tags.append(it[2])
            eids.append(it[3])
    return c, acc, tags, eids


def max_run(acc, lo=0, hi=None):
    hi = len(acc) if hi is None else hi
    best = cur = 0
    for a in acc[lo:hi]:
        cur = 0 if a else cur + 1
        best = max(best, cur)
    return best


def evaluate(spec):
    """spec: output of a scenario builder. Returns metrics per filter/thr."""
    clean = spec["clean"]
    truth = gen.rmssd(clean)
    truth_art = gen.rmssd_pairs(clean, spec["skip"]) if spec["skip"] else truth
    trans = spec["info"].get("trans")
    cstream = gen.clean_stream(clean)
    out = {"truth": truth, "truth_art": truth_art, "n": len(clean),
           "kind": spec["info"].get("kind", "")}
    for fname, cls in FILTERS.items():
        for thr in THRS:
            m = {}
            # ---- clean run
            c, acc, _, _ = run_stream(cls, thr, cstream)
            r = c.compute_result()
            nrej = acc.count(False)
            m["fr"] = 100.0 * nrej / len(acc)
            m["bias_c"] = 100.0 * (r["rmssd"] - truth) / truth
            m["poor_c"] = int(r["quality"] == "POOR")
            m["fairplus_c"] = int(r["quality"] != "GOOD")
            m["maxrun"] = max_run(acc)
            m["first10"] = acc[:10].count(False)
            m["reseeds_c"] = c.reseeds
            if trans and trans[1] > trans[0]:
                m["trans_rej"] = acc[trans[0]:trans[1]].count(False)
                m["trans_run"] = max_run(acc, trans[0], trans[1])
            # ---- contaminated run
            if spec["stream"] is not None:
                c, acc, tags, eids = run_stream(cls, thr, spec["stream"])
                r = c.compute_result()
                a_beats = [i for i, t in enumerate(tags) if t == "A"]
                n_beats = [i for i, t in enumerate(tags) if t == "N"]
                m["det_beat"] = (100.0 * sum(1 for i in a_beats if not acc[i])
                                 / len(a_beats)) if a_beats else None
                ev_ok, ev_n = 0, 0
                by = {}
                for i in a_beats:
                    by.setdefault(eids[i], []).append(i)
                for _eid, idxs in by.items():
                    ev_n += 1
                    ev_ok += all(not acc[i] for i in idxs)
                m["det_ev"] = 100.0 * ev_ok / ev_n if ev_n else None
                m["fr_n"] = (100.0 * sum(1 for i in n_beats if not acc[i])
                             / len(n_beats)) if n_beats else 0.0
                m["bias_a"] = 100.0 * (r["rmssd"] - truth_art) / truth_art
                m["artpct_a"] = r["artifactPct"]
                m["poor_a"] = int(r["quality"] == "POOR")
                m["leak10"] = int(m["bias_a"] > 10.0)
                m["silent10"] = int(m["bias_a"] > 10.0 and not m["poor_a"])
                m["reseeds_a"] = c.reseeds
                # beats that leaked (artifact tag accepted)
                m["leaked_beats"] = sum(1 for i in a_beats if acc[i])
                # detection by deviation vs median of previous 5 normal beats
                bins = [[0, 0] for _ in range(5)]
                hist = []
                for i, it in enumerate([x for x in spec["stream"]
                                        if x[0] == "b"]):
                    if tags[i] == "N":
                        hist.append(it[1])
                    elif tags[i] == "A" and len(hist) >= 3:
                        h = sorted(hist[-5:])
                        ref = h[len(h) // 2]
                        d = abs(it[1] - ref) / ref
                        bi = (0 if d < .20 else 1 if d < .25 else
                              2 if d < .30 else 3 if d < .40 else 4)
                        bins[bi][1] += 1
                        bins[bi][0] += (not acc[i])
                m["detbins"] = bins
            out[f"{fname}|{thr}"] = m
    return out


def task(args):
    name, trial, f32 = args
    mc_port.F32 = f32
    S = scenarios()
    S.update(heldout())
    rng = random.Random(f"{os.environ.get('SEEDSALT', '')}{name}:{trial}")
    spec = S[name](rng)
    res = evaluate(spec)
    return name, trial, res


def main():
    default_trials = 5 if os.environ.get("FAST") == "1" else 40
    n_trials = int(sys.argv[1]) if len(sys.argv) > 1 else default_trials
    f32 = (sys.argv[2] != "f64") if len(sys.argv) > 2 else True
    outname = sys.argv[3] if len(sys.argv) > 3 else "results.json"
    mode = sys.argv[4] if len(sys.argv) > 4 else "main"
    names = list(heldout().keys()) if mode == "ho" else list(scenarios().keys())
    jobs = [(n, t, f32) for n in names for t in range(n_trials)]
    res = {n: [None] * n_trials for n in names}
    with mp.Pool(max(1, (os.cpu_count() or 4) - 1)) as pool:
        for k, (n, t, r) in enumerate(pool.imap_unordered(task, jobs, 4)):
            res[n][t] = r
            if k % 400 == 0:
                print(f"{k}/{len(jobs)}", flush=True)
    outpath = outname if os.path.isabs(outname) else os.path.join(HERE, outname)
    with open(outpath, "w") as fh:
        json.dump(res, fh)
    print(f"done ({len(names)} scenarios x {n_trials} trials -> {outpath})")


if __name__ == "__main__":
    main()
