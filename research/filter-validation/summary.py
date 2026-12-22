import json, statistics as st, sys
res = json.load(open(sys.argv[1] if len(sys.argv) > 1 else 'results_f32.json'))
def grp(sc):
    if sc.startswith('rsa_'):
        return 'RSA plausible' if '[plaus]' in sc else 'RSA extreme'
    if sc.startswith(('lowhrv','LH_','LATE_LH')): return 'low HRV 10-25ms'
    if sc.startswith(('verylow','VL_','LATE_VL')): return 'very low HRV 4-9ms'
    if sc.startswith('K_burst4') or sc.startswith('K_burst6') or sc=='LH_burst4': return 'bursts>=4 (reseed path)'
    if sc.startswith(('K_','mixed','LATE_K')): return 'artifact kinds (mixed bases)'
    if sc.startswith('start'): return 'first 10 beats'
    if sc.startswith('gap'): return 'post-gap'
    if sc.startswith('ortho'): return 'orthostatic'
    if sc.startswith('legit'): return 'legit fast changes'
    return 'other'
G = {}
for sc, _trials in res.items():
    G.setdefault(grp(sc), []).append(sc)
def m(xs):
    xs = [x for x in xs if x is not None]; return st.fmean(xs) if xs else float('nan')
for thr in (15, 20, 25):
    print(f"\n=== thr {thr}% ===")
    print(f"{'group':30s} {'nTr':>5s} | {'FR% L':>6s} {'FR% N':>6s} | {'POORclean L/N':>13s} | {'detBeat L':>9s} {'detBeat N':>9s} | {'detEv L':>7s} {'detEv N':>7s} | {'|biasA| L':>9s} {'|biasA| N':>9s} | {'leak>10 L/N':>11s} | {'silent L/N':>10s} | {'paired N worse/better (>2pp)':>28s}")
    for g, scs in sorted(G.items()):
        d = {f: {k: [] for k in ('fr','poor_c','det_beat','det_ev','abs_a','leak10','silent10')} for f in ('legacy','new')}
        worse = better = n = 0
        for sc in scs:
            for t in res[sc]:
                for f in ('legacy','new'):
                    x = t[f"{f}|{thr}"]
                    d[f]['fr'].append(x['fr']); d[f]['poor_c'].append(x['poor_c'])
                    if 'bias_a' in x:
                        d[f]['det_beat'].append(x['det_beat']); d[f]['det_ev'].append(x['det_ev'])
                        d[f]['abs_a'].append(abs(x['bias_a'])); d[f]['leak10'].append(x['leak10']); d[f]['silent10'].append(x['silent10'])
                xl, xn = t[f"legacy|{thr}"], t[f"new|{thr}"]
                if 'bias_a' in xl:
                    n += 1
                    if abs(xn['bias_a']) > abs(xl['bias_a']) + 2: worse += 1
                    if abs(xl['bias_a']) > abs(xn['bias_a']) + 2: better += 1
        L, N = d['legacy'], d['new']
        ntr = len(L['fr'])
        print(f"{g:30s} {ntr:5d} | {m(L['fr']):6.2f} {m(N['fr']):6.2f} | {sum(L['poor_c']):6d}/{sum(N['poor_c']):<6d} | {m(L['det_beat']):9.1f} {m(N['det_beat']):9.1f} | {m(L['det_ev']):7.1f} {m(N['det_ev']):7.1f} | {m(L['abs_a']):9.1f} {m(N['abs_a']):9.1f} | {sum(L['leak10']):5d}/{sum(N['leak10']):<5d} | {sum(L['silent10']):4d}/{sum(N['silent10']):<4d} | {worse:12d}/{better:<12d} (of {n})")
