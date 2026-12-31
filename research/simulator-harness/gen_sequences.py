#!/usr/bin/env python3
"""Deterministic RR sequence generator (stdlib only, seeded).

Writes sequences.json (for the Python port) and Sequences.mc (Monkey C
Array literals).  A value < 0 in a sequence means "call addGap()".
Values are quantised like the real sensors (BLE: k/1024 s, ANT: 1 ms,
'tenth': 0.1 ms) so the decimal literals are exactly representable
(BLE, ANT) or at least identical between Python and Monkey C parsing.
"""
import json
import math
import os
import random
import sys

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
THRESHOLDS = [15, 20, 25]


def quant(v, mode):
    if mode == "ble":
        return round(v * 1.024) * 125 / 128  # k/1024 s in ms, exact in f32
    if mode == "ant":
        return float(round(v))
    if mode == "tenth":
        return round(v, 1)
    raise ValueError(mode)


def rsa(rng, n, mean, amp, f_resp, noise, lf_amp=0.0, lf_f=0.04,
        step_at=None, step_mean=None, amp_depth=0.0, amp_period=90.0):
    """RR series driven by beat time: RSA sine + LF drift + white noise."""
    out, t = [], 0.0
    phi = rng.uniform(0, 2 * math.pi)
    phi2 = rng.uniform(0, 2 * math.pi)
    for i in range(n):
        m = mean
        if step_at is not None and i >= step_at:
            m = step_mean
        a = amp + amp_depth * math.sin(2 * math.pi * t / amp_period)
        rr = m * (1.0 + a * math.sin(2 * math.pi * f_resp * t + phi)
                  + lf_amp * math.sin(2 * math.pi * lf_f * t + phi2))
        rr += rng.gauss(0.0, noise)
        out.append(rr)
        t += rr / 1000.0
    return out


def premature(rr, k, frac=0.62, comp=1.0):
    """Premature beat at k + compensatory pause (comp = share restored)."""
    short = rr[k] * frac
    lost = rr[k] - short
    rr[k] = short
    if k + 1 < len(rr):
        rr[k + 1] += lost * comp


def missed(rr, k):
    """Missed detection: beats k and k+1 merge into one long interval."""
    rr[k] = rr[k] + rr[k + 1]
    del rr[k + 1]


def extra(rr, k, split=0.45):
    """Spurious detection: beat k split into two short intervals."""
    a = rr[k] * split
    b = rr[k] - a
    rr[k] = a
    rr.insert(k + 1, b)


def outlier(rr, k, mult):
    rr[k] = rr[k] * mult


def burst(rr, k, mults):
    for j, m in enumerate(mults):
        rr[k + j] = rr[k + j] * m


def borderline(rr, k, dev, side):
    """Replace beat k by (local median of the 11 preceding beats) * (1 +-
    dev): an isolated deviation just above the user threshold."""
    w = sorted(x for x in rr[max(0, k - 11):k] if x is not None)
    med = w[len(w) // 2]
    rr[k] = med * (1.0 + side * dev)


GATE_DEVS = [0.153, 0.158, 0.165, 0.205, 0.212, 0.222, 0.255, 0.262, 0.275,
             0.19, 0.24, 0.30]


def build():
    seqs = []

    def add(name, desc, rr, mode):
        vals = [(-1.0 if x is None else quant(x, mode)) for x in rr]
        seqs.append({"name": name, "desc": desc, "mode": mode, "rr": vals})

    # 1 paced breathing, large RSA, clean
    r = random.Random(101)
    add("paced_clean", "6 br/min, mean 1000 ms, RSA +-22%, noise 8 ms",
        rsa(r, 300, 1000, 0.22, 0.10, 8, 0.02), "ble")
    # 2 spontaneous breathing, moderate RSA, clean
    r = random.Random(102)
    add("spont_clean", "13.8 br/min, mean 900 ms, RSA +-7%, noise 12 ms",
        rsa(r, 300, 900, 0.07, 0.23, 12, 0.02), "ble")
    # 3 low HRV, clean, ANT-like 1 ms resolution
    r = random.Random(103)
    add("lowhrv_clean", "mean 800 ms, RSA +-1.5%, noise 4 ms, 1 ms res",
        rsa(r, 250, 800, 0.015, 0.25, 4, 0.005), "ant")

    # 4 paced + contamination + gap
    r = random.Random(104)
    rr = rsa(r, 360, 1200, 0.20, 0.10, 8, 0.02)
    premature(rr, 40)
    premature(rr, 77, 0.55, 1.0)
    premature(rr, 115, 0.70, 0.6)       # partial compensation
    missed(rr, 150)
    extra(rr, 190)
    outlier(rr, 225, 1.55)
    outlier(rr, 250, 0.58)
    burst(rr, 280, [0.5, 1.6, 0.55])
    premature(rr, 310)
    rr.insert(200, None)                # one addGap()
    add("paced_artifacts", "paced 1200 ms, ectopic/missed/extra/outlier/gap",
        rr, "ble")

    # 5 spontaneous + contamination + gap
    r = random.Random(105)
    rr = rsa(r, 396, 850, 0.08, 0.22, 12, 0.02)
    for k in (25, 60, 133, 211, 299):
        premature(rr, k, r.uniform(0.55, 0.72), 1.0)
    for k in (90, 240):
        missed(rr, k)
    for k in (170, 330):
        extra(rr, k, r.uniform(0.4, 0.5))
    for k, m in ((12, 1.4), (105, 0.62), (260, 1.7)):
        outlier(rr, k, m)
    burst(rr, 350, [0.6, 1.5])
    rr.insert(180, None)
    add("spont_artifacts", "spont 850 ms, 5 PVC, 2 missed, 2 extra, gap",
        rr, "ble")

    # 6 low HRV + contamination incl. out-of-bounds values + gap
    r = random.Random(106)
    rr = rsa(r, 200, 950, 0.01, 0.25, 5, 0.004)
    premature(rr, 30)
    outlier(rr, 55, 0.25)               # < 300 ms -> bounds reject
    outlier(rr, 80, 2.3)                # > 2000 ms -> bounds reject
    burst(rr, 110, [0.6, 0.6, 1.8])
    missed(rr, 140)
    extra(rr, 165)
    rr.insert(100, None)
    add("lowhrv_artifacts", "low HRV 950 ms, bounds + burst + gap",
        rr, "tenth")

    # 7 sustained HR shift (step 1000 -> 650 ms) -> 4-reject re-seed
    r = random.Random(107)
    add("hr_step", "step 1000 -> 650 ms at beat 90",
        rsa(r, 180, 1000, 0.05, 0.22, 10, 0.0, 0.04, 90, 650), "ble")

    # 8 short, ectopy-heavy with pairs and partial pauses
    r = random.Random(108)
    rr = rsa(r, 130, 1000, 0.15, 0.10, 10, 0.02)
    for k, fr, cp in ((10, 0.60, 1.0), (23, 0.66, 0.5), (36, 0.5, 1.0),
                      (49, 0.7, 0.0), (62, 0.58, 1.0), (75, 0.64, 0.8),
                      (88, 0.52, 1.0), (101, 0.68, 1.0)):
        premature(rr, k, fr, cp)
    premature(rr, 112, 0.6, 0.0)
    premature(rr, 113, 0.6, 1.0)        # two in a row
    add("ectopy_heavy", "paced 1000 ms with 10 premature beats",
        rr, "ble")

    # 9 startup artifacts + fast HR (exercise recovery, ~100 bpm)
    r = random.Random(109)
    rr = rsa(r, 150, 600, 0.04, 0.25, 6, 0.01)
    outlier(rr, 1, 1.9)
    outlier(rr, 3, 0.5)
    outlier(rr, 6, 1.6)
    premature(rr, 40)
    missed(rr, 90)
    add("fast_startup_art", "600 ms mean, artifacts in first 10 beats",
        rr, "ble")
    # ---- gate-oriented sequences (patched filter: MAD_WIDEN_MIN_FRAC) ----
    # 10 low HRV (rMSSD ~10-20 ms) with isolated just-over-threshold beats
    r = random.Random(110)
    rr = rsa(r, 300, 1000, 0.012, 0.25, 6, 0.004)
    premature(rr, 40, 0.65, 1.0)
    premature(rr, 150, 0.7, 1.0)
    for j, k in enumerate(range(55, 285, 20)):
        borderline(rr, k, GATE_DEVS[j % len(GATE_DEVS)],
                   -1 if j % 2 == 0 else 1)
    missed(rr, 200)
    extra(rr, 230)
    add("lowhrv_ectopics", "low HRV ~1000 ms, PVC + borderline deviations",
        rr, "ble")

    # 11 mid HRV: RSA amplitude swept 2-7% so MAD/median crosses 0.05
    r = random.Random(111)
    rr = rsa(r, 400, 900, 0.055, 0.22, 14, 0.01, 0.04, None, None,
             0.03, 90.0)
    for j, k in enumerate(range(30, 380, 13)):
        borderline(rr, k, GATE_DEVS[j % len(GATE_DEVS)],
                   -1 if j % 3 else 1)
    premature(rr, 100, 0.6, 1.0)
    premature(rr, 250, 0.62, 1.0)
    add("midhrv_gate", "RSA 2.5-8.5% sweep (MAD/med ~0.05), borderline beats",
        rr, "ble")

    # 12 high-RSA paced breathing with ectopy (gate should be inactive)
    r = random.Random(112)
    rr = rsa(r, 320, 1100, 0.24, 0.095, 10, 0.02)
    premature(rr, 35, 0.6, 1.0)
    premature(rr, 120, 0.66, 0.7)
    premature(rr, 205, 0.55, 1.0)
    outlier(rr, 160, 1.6)
    outlier(rr, 260, 0.55)
    for j, k in enumerate((70, 95, 140, 180, 230, 280)):
        borderline(rr, k, GATE_DEVS[(j * 2) % len(GATE_DEVS)] + 0.1,
                   -1 if j % 2 else 1)
    missed(rr, 300)
    add("highrsa_ectopics", "paced 5.7 br/min RSA +-24%, ectopy",
        rr, "ble")
    return seqs


def fmt(v):
    s = repr(float(v))
    return s + "f"


def write_mc(seqs, path):
    lines = [
        "import Toybox.Lang;",
        "",
        "// GENERATED by gen_sequences.py -- do not edit.",
        "// A value < 0.0 means addGap().",
        "module Seqs {",
        "    const THRESHOLDS = [%s] as Array<Number>;"
        % ", ".join(str(t) for t in THRESHOLDS),
        "",
    ]
    for s in seqs:
        lines.append("    function %s() as Array<Float> {" % s["name"])
        lines.append("        return [")
        row = []
        for _i, v in enumerate(s["rr"]):
            row.append(fmt(v))
            if len(row) == 8:
                lines.append("            " + ", ".join(row) + ",")
                row = []
        if row:
            lines.append("            " + ", ".join(row) + ",")
        lines.append("        ] as Array<Float>;")
        lines.append("    }")
        lines.append("")
    lines.append("}")
    with open(path, "w") as f:
        f.write("\n".join(lines) + "\n")


def main():
    seqs = build()
    for s in seqs:
        assert 120 <= len(s["rr"]) <= 400, (s["name"], len(s["rr"]))
    with open(os.path.join(HERE, "sequences.json"), "w") as f:
        json.dump({"thresholds": THRESHOLDS, "sequences": seqs}, f)
    write_mc(seqs, os.path.join(HERE, "Sequences.mc"))
    for s in seqs:
        n_gap = sum(1 for v in s["rr"] if v < 0)
        print("%-18s n=%3d gaps=%d mode=%s  %s" %
              (s["name"], len(s["rr"]), n_gap, s["mode"], s["desc"]))


if __name__ == "__main__":
    main()
