"""Legacy / previous-NEW / PATCHED tables.  usage: summary3.py out_prefix file1[,file2..] """
import collections, json, os, statistics as st, sys
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import report
FIL = ("legacy", "new", "patched")
THRS = (15, 20, 25)
prefix = sys.argv[1]
files = sys.argv[2].split(",")
res = collections.defaultdict(list)
for fn in files:
    for sc, tr in json.load(open(fn)).items():
        res[sc] += tr

def grp(sc):
    if sc.startswith('HO_pvc_ho') or sc.startswith('HO_pac_ho') or sc.startswith('HO_outlier_ho'):
        return 'HO premature/outlier 15-30%'
    if sc.startswith('HO_lowhrv'): return 'HO low HRV, RSA 1-3%'
    if sc.startswith('HO_ortho'): return 'HO orthostatic fall shapes'
    if sc.startswith('HO_near'): return 'HO artifact within 2 beats of gap'
    if sc.startswith('rsa_'): return 'RSA plausible' if '[plaus]' in sc else 'RSA extreme'
    if sc.startswith(('lowhrv','LH_','LATE_LH')): return 'low HRV 10-25ms'
    if sc.startswith(('verylow','VL_','LATE_VL')): return 'very low HRV 4-9ms'
    if sc.startswith(('K_burst4','K_burst6')) or sc == 'LH_burst4': return 'bursts>=4 (reseed)'
    if sc.startswith(('K_','mixed','LATE_K')): return 'artifact kinds (mixed)'
    if sc.startswith('start'): return 'first 10 beats'
    if sc.startswith('gap'): return 'post-gap'
    if sc.startswith('ortho'): return 'orthostatic'
    if sc.startswith('legit'): return 'legit fast changes'
    return 'other'
G = collections.defaultdict(list)
for sc in res: G[grp(sc)].append(sc)
m = lambda xs: st.fmean([x for x in xs if x is not None]) if [x for x in xs if x is not None] else float('nan')

out = []
for thr in THRS:
    out.append(f"\n=== thr {thr}% ===  each cell = legacy / previous-NEW / PATCHED")
    out.append(f"{'group':36s} {'trials':>6s} | {'clean wrong-rej %':>20s} | {'clean POOR':>13s} | {'detection %':>20s} | {'rMSSD>+10% trials':>17s} | {'mean |bias| %':>20s}")
    for g, scs in sorted(G.items()):
        cols = {}
        for f in FIL:
            xs = collections.defaultdict(list)
            for sc in scs:
                for t in res[sc]:
                    x = t[f"{f}|{thr}"]
                    xs['fr'].append(x['fr']); xs['poor'].append(x['poor_c'])
                    if 'bias_a' in x:
                        xs['det'].append(x['det_ev']); xs['leak'].append(x['leak10']); xs['abs'].append(abs(x['bias_a']))
            cols[f] = (m(xs['fr']), sum(xs['poor']), m(xs['det']), sum(xs['leak']), m(xs['abs']), len(xs['fr']))
        n = cols['legacy'][5]
        t3 = lambda i, fmt, cols=cols: " / ".join(fmt.format(cols[f][i]) for f in FIL)
        out.append(f"{g:36s} {n:6d} | {t3(0,'{:5.2f}'):>20s} | {t3(1,'{:d}'):>13s} | {t3(2,'{:5.1f}'):>20s} | {t3(3,'{:d}'):>17s} | {t3(4,'{:5.1f}'):>20s}")
open(prefix + "_groups.txt", "w").write("\n".join(out)); print("\n".join(out))

# per-scenario aggregates
A = {}
for sc, tr in res.items():
    for thr in THRS:
        for f in FIL: A[(sc, thr, f)] = report.agg(tr, f"{f}|{thr}")
json.dump({f"{k[0]}|{k[1]}|{k[2]}": v for k, v in A.items()}, open(prefix + "_agg.json", "w"))

def worse(base):
    rows = []
    for sc in res:
        for thr in THRS:
            B, P = A[(sc, thr, base)], A[(sc, thr, 'patched')]
            for mt, gw, eps in report.CHECKS:
                if mt not in B or B[mt] is None or P.get(mt) is None: continue
                d = (P[mt] - B[mt]) if gw else (B[mt] - P[mt])
                if d > eps:
                    rows.append((sc, thr, mt, B[mt], P[mt], d, d > report.MATERIAL[mt]))
    return rows
for base in ("legacy", "new"):
    rows = worse(base)
    with open(f"{prefix}_patched_worse_than_{base}.txt", "w") as fh:
        fh.write("scenario | thr | metric | %s | patched | delta | material\n" % base)
        for r in rows: fh.write(f"{r[0]} | {r[1]} | {r[2]} | {r[3]:.2f} | {r[4]:.2f} | {r[5]:.2f} | {'MATERIAL' if r[6] else ''}\n")
    print(f"\npatched worse than {base}: {len(rows)} (any > eps), {sum(r[6] for r in rows)} material, in {len(set((r[0], r[1]) for r in rows))} scenario-threshold cells")
