#!/usr/bin/env python3
"""Compare simulator output (VALSIM lines) with the Python ports.

variants: new (patched, MAD_WIDEN_MIN_FRAC gate), prev (before the gate),
legacy (main).  devices: fenix7pro, fr245.
"""
import json
import os
import re
import struct
import sys

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import hrv_port as P  # noqa: E402

DEVICES = os.environ.get("DEVICES", "fenix7pro fr245").split()
PORTS = {"new": P.NewPort, "prev": P.PrevPort, "legacy": P.LegacyPort}
INT_FIELDS = ["total", "valid", "art", "minHr", "maxHr", "quality"]
FLT_FIELDS = ["rmssd", "ln", "score", "rhr", "sdnn", "pnn50", "meanRr",
              "artPct", "live", "lastRr"]


def parse(path):
    runs, bits, mem = {}, {}, []
    for line in open(path):
        line = line.rstrip("\n")
        if line.startswith("VALSIM|"):
            p = line.split("|")
            d = {"name": p[1], "thr": int(p[2])}
            for kv in p[3:]:
                k, v = kv.split("=")
                d[k] = v
            runs[(p[1], int(p[2]))] = d
        elif line.startswith("VALSIMBITS|"):
            p = line.split("|")
            bits.setdefault((p[1], int(p[2])), {})[int(p[3])] = p[4]
        elif line.startswith("VALMEM|"):
            mem.append(line)
    for k, chunks in bits.items():
        bits[k] = "".join(chunks[o] for o in sorted(chunks))
    return runs, bits, mem


def hex32(x):
    return struct.pack(">f", x).hex()


def dec32(h):
    return struct.unpack(">f", bytes.fromhex(h))[0]


def compare(dev, variant, seqs, f32mode, out, verbose=False):
    cls = PORTS[variant]
    runs, bits, _ = parse(os.path.join(HERE, "sim-%s-%s.txt" % (dev, variant)))
    max_abs = {f: 0.0 for f in FLT_FIELDS}
    n = n_int_ok = n_int_tot = n_bits = n_hex = n_str = 0
    rm_abs = rm_rel = 0.0
    problems, rows = [], []
    for s in seqs["sequences"]:
        for thr in seqs["thresholds"]:
            sim = runs[(s["name"], thr)]
            res, pbits = P.run(cls, s["rr"], thr, f32mode)
            n += 1
            for f in INT_FIELDS:
                n_int_tot += 1
                if int(sim[f]) == res[f]:
                    n_int_ok += 1
                else:
                    problems.append("%s/%d %s sim=%s port=%s" %
                                    (s["name"], thr, f, sim[f], res[f]))
            sb = bits[(s["name"], thr)]
            if sb == pbits:
                n_bits += 1
            else:
                i = next(i for i in range(len(sb)) if sb[i] != pbits[i])
                problems.append("%s/%d verdict mismatch at beat %d" %
                                (s["name"], thr, i))
            for f in FLT_FIELDS:
                max_abs[f] = max(max_abs[f], abs(float(sim[f]) - res[f]))
            n_str += "%.6f" % res["rmssd"] == sim["rmssd"]
            n_hex += hex32(res["rmssd"]) == sim["rmssdHex"]
            sv = dec32(sim["rmssdHex"])
            rm_abs = max(rm_abs, abs(sv - res["rmssd"]))
            rm_rel = max(rm_rel, abs(sv - res["rmssd"]) / sv if sv else 0)
            rows.append((s["name"], thr, sim, res))
    out.append("--- %s / %s: simulator vs %s (%s) ---" %
               (dev, variant, cls.__name__,
                "float32" if f32mode else "float64"))
    out.append("runs=%d  int fields %d/%d  verdict strings %d/%d  "
               "rMSSD printed %d/%d  rMSSD float32-hex bit-exact %d/%d  "
               "rMSSD max abs=%.3e rel=%.3e" %
               (n, n_int_ok, n_int_tot, n_bits, n, n_str, n, n_hex, n,
                rm_abs, rm_rel))
    out.append("max |sim(%.6f print) - port|: " + "  ".join(
        "%s=%.1e" % (f, max_abs[f]) for f in FLT_FIELDS))
    for p in problems[:40]:
        out.append("  PROBLEM: " + p)
    return rows, (n_int_ok == n_int_tot and n_bits == n and n_hex == n)


def strip_vol(path):
    out = []
    for line in open(path):
        line = line.rstrip("\n")
        if line.startswith("VALMEM"):
            continue
        out.append(re.sub(r"\|ms5=\d+\|usedMem=\d+\|totalMem=\d+", "", line))
    return out


def load_repo_mirror(path, cls_name):
    import ast
    import math
    tree = ast.parse(open(path).read())
    for node in tree.body:
        if isinstance(node, ast.ClassDef) and node.name == cls_name:
            ns = {"math": math}
            exec(compile(ast.Module([node], []), path, "exec"), ns)
            return ns[cls_name]
    raise KeyError(cls_name)


def mirror_check(label, simfile, Cls, seqs, out):
    runs, bits, _ = parse(simfile)
    nb = na = nr = tot = 0
    for s in seqs["sequences"]:
        for thr in seqs["thresholds"]:
            tot += 1
            c = Cls(thr)
            b = []
            for v in s["rr"]:
                if v < 0:
                    c.add_gap()
                    b.append("G")
                else:
                    b.append("1" if c.add_beat(v) else "0")
            sim = runs[(s["name"], thr)]
            r = c.compute()
            nb += "".join(b) == bits[(s["name"], thr)]
            na += r["artifacts"] == int(sim["art"])
            nr += abs(r["rmssd"] - float(sim["rmssd"])) <= 1e-3
    out.append("%s vs %s: verdicts %d/%d, artifactCount %d/%d, rMSSD within "
               "1e-3 ms %d/%d" % (label, os.path.basename(simfile), nb, tot,
                                  na, tot, nr, tot))


def main():
    seqs = json.load(open(os.path.join(HERE, "sequences.json")))
    out = []
    all_exact = True
    rows_by = {}
    for dev in DEVICES:
        for variant in ("new", "prev", "legacy"):
            rows, ok = compare(dev, variant, seqs, True, out)
            rows_by[(dev, variant)] = rows
            all_exact &= ok
            out.append("")
    primary_dev = DEVICES[0]
    compare(primary_dev, "new", seqs, False, out)
    out.append("")
    out.append("ALL float32 sim-vs-port comparisons exact (ints, verdicts, "
               "rMSSD hex): %s" % all_exact)
    out.append("")

    # cross-device identity (when at least two devices were run)
    if len(DEVICES) >= 2:
        d0, d1 = DEVICES[0], DEVICES[1]
        for variant in ("new", "prev", "legacy"):
            a = strip_vol(os.path.join(HERE, "sim-%s-%s.txt" % (d0, variant)))
            b = strip_vol(os.path.join(HERE, "sim-%s-%s.txt" % (d1, variant)))
            out.append("%s vs %s identical output lines (%s): %d/%d"
                       % (d0, d1, variant, sum(x == y for x, y in zip(a, b, strict=False)), len(a)))
        out.append("")

    # gate effect: simulator prev vs simulator new
    out.append("=== GATE EFFECT (simulator output, %s): prev filter "
               "vs patched filter ===" % primary_dev)
    rp, bp, _ = parse(os.path.join(HERE, "sim-%s-prev.txt" % primary_dev))
    rn, bn, _ = parse(os.path.join(HERE, "sim-%s-new.txt" % primary_dev))
    out.append("%-18s %3s | %-9s %-9s | %-9s %-9s | %8s | %s" %
               ("sequence", "thr", "prev v/a", "rMSSD", "new v/a", "rMSSD",
                "beats", "differing beat indices (prev->new)"))
    changed_runs = 0
    changed_beats = 0
    for s in seqs["sequences"]:
        for thr in seqs["thresholds"]:
            k = (s["name"], thr)
            a, b = bp[k], bn[k]
            idx = [i for i in range(len(a)) if a[i] != b[i]]
            changed_runs += bool(idx)
            changed_beats += len(idx)
            det = " ".join("%d(%s->%s)" % (i, a[i], b[i]) for i in idx[:12])
            out.append("%-18s %3d | %3s/%-5s %9.3f | %3s/%-5s %9.3f | %8d | %s"
                       % (s["name"], thr, rp[k]["valid"], rp[k]["art"],
                          float(rp[k]["rmssd"]), rn[k]["valid"], rn[k]["art"],
                          float(rn[k]["rmssd"]), len(idx), det))
    out.append("runs with any changed verdict: %d of %d; total changed "
               "beats: %d" % (changed_runs, len(seqs["sequences"]) * 3,
                              changed_beats))
    out.append("")

    # madFrac coverage (port-based; sim verdicts are bit-exact with port)
    out.append("=== madFrac coverage (port trace, thr=20, calls with "
               "winSize>=5) ===")
    for s in seqs["sequences"]:
        c = P.NewPort(20)
        for v in s["rr"]:
            if v < 0:
                c.add_gap()
            else:
                c.add_beat(v)
        mf = [m for m, w in c.trace if w >= 5]
        out.append("%-18s calls=%3d  madFrac<0.05: %3d  >=0.05: %3d  "
                   "in[0.04,0.06]: %3d  min/max %.3f/%.3f" %
                   (s["name"], len(mf), sum(m < 0.05 for m in mf),
                    sum(m >= 0.05 for m in mf),
                    sum(0.04 <= m <= 0.06 for m in mf), min(mf), max(mf)))
    out.append("")

    # negative controls
    for portname, simvar in (("new", "prev"), ("prev", "new"),
                             ("new", "legacy")):
        runs_, bits_, _ = parse(os.path.join(
            HERE, "sim-%s-%s.txt" % (primary_dev, simvar)))
        d = 0
        for s in seqs["sequences"]:
            for thr in seqs["thresholds"]:
                res, pb = P.run(PORTS[portname], s["rr"], thr, True)
                d += pb != bits_[(s["name"], thr)]
        out.append("negative control: %s-port vs %s-sim: verdict strings "
                   "differ in %d of 36 runs" % (portname, simvar, d))
    out.append("")

    # timing / memory
    for dev in DEVICES:
        for variant in ("legacy", "prev", "new"):
            tot = beats = 0
            for line in open(os.path.join(
                    HERE, "sim-%s-%s.txt" % (dev, variant))):
                if line.startswith("VALSIM|"):
                    nn = int(re.search(r"\|n=(\d+)", line).group(1))
                    ms = int(re.search(r"ms5=(\d+)", line).group(1))
                    tot += ms
                    beats += 5 * nn
            out.append("sim time/beat %-9s %-6s %.3f ms (%d beats; host "
                       "dependent, NOT watch time)" %
                       (dev, variant, tot / beats, beats))
    for dev in DEVICES:
        for variant in ("legacy", "prev", "new"):
            _, _, mem = parse(os.path.join(
                HERE, "sim-%s-%s.txt" % (dev, variant)))
            for m in mem:
                out.append("%s %s %s" % (dev, variant, m.strip()))
    out.append("")

    # repo mirrors (read-only AST parse of RefHrvCalc from tests/verify_project.py)
    repo_root = os.path.abspath(os.path.join(HERE, "..", ".."))
    try:
        Ref = load_repo_mirror(os.path.join(repo_root, "tests", "verify_project.py"),
                               "RefHrvCalc")
        mirror_check("repo verify_project.RefHrvCalc (float64)",
                     os.path.join(HERE, "sim-%s-new.txt" % primary_dev), Ref, seqs,
                     out)
        mirror_check("repo verify_project.RefHrvCalc (float64)",
                     os.path.join(HERE, "sim-%s-prev.txt" % primary_dev), Ref, seqs,
                     out)
    except Exception as e:  # noqa: BLE001
        out.append("repo mirror check skipped: %r" % (e,))
    text = "\n".join(out)
    print(text)
    open(os.path.join(HERE, "compare_report.txt"), "w").write(text + "\n")


if __name__ == "__main__":
    main()
