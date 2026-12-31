"""For artifact-tagged beats: histogram of deviation (vs median of previous 5
N-tagged beats) for beats accepted by NEW-only / LEGACY-only / both."""
import collections, os, random, statistics as st, sys
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import run_study as R
S = R.scenarios()
thr = int(sys.argv[1]) if len(sys.argv) > 1 else 20
bins = [0, .15, .20, .25, .30, .35, .40, .50, .70, 9]
def b(d):
    for i in range(len(bins)-1):
        if bins[i] <= d < bins[i+1]: return i
H = {k: collections.Counter() for k in ("both", "new_only", "leg_only", "tot")}
where = collections.defaultdict(lambda: collections.Counter())
for name in S:
    if S[name] is None: continue
    for t in range(100):
        rng = random.Random(f"{name}:{t}")
        spec = S[name](rng)
        stream = spec["stream"]
        if stream is None: continue
        cL, aL, tg, ei = R.run_stream(R.LegacyCalc, thr, stream)
        cN, aN, _, _ = R.run_stream(R.NewCalc, thr, stream)
        beats = [it for it in stream if it[0] == 'b']
        hist = []
        for i, it in enumerate(beats):
            if tg[i] == 'N':
                hist.append(it[1])
            elif tg[i] == 'A' and len(hist) >= 3:
                ref = st.median(hist[-5:])
                d = abs(it[1] - ref) / ref
                k = b(d)
                H["tot"][k] += 1
                if aL[i] and aN[i]: H["both"][k] += 1
                elif aN[i] and not aL[i]:
                    H["new_only"][k] += 1; where["new_only"][name.split('_')[0]] += 1
                elif aL[i] and not aN[i]:
                    H["leg_only"][k] += 1; where["leg_only"][name.split('_')[0]] += 1
print(f"thr={thr}  deviation bin of artifact beats | total | accepted by both | NEW-only accepted | LEGACY-only accepted")
for i in range(len(bins)-1):
    print(f"  {bins[i]*100:4.0f}-{min(bins[i+1],9)*100:4.0f}% | {H['tot'][i]:6d} | {H['both'][i]:5d} | {H['new_only'][i]:5d} | {H['leg_only'][i]:5d}")
print("new_only by scenario family:", dict(where["new_only"].most_common(12)))
print("leg_only by scenario family:", dict(where["leg_only"].most_common(12)))
