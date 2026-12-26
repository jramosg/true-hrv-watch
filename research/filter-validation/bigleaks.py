import collections, os, random, statistics as st, sys
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import run_study as R
S = R.scenarios()
thr = int(sys.argv[1]); mindev = float(sys.argv[2]); show = int(sys.argv[3])
cnt = collections.Counter(); shown = 0
for name in S:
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
            if tg[i] == 'N': hist.append(it[1])
            elif tg[i] == 'A' and len(hist) >= 3:
                ref = st.median(hist[-5:]); d = abs(it[1]-ref)/ref
                if d >= mindev and aN[i] and not aL[i]:
                    # classify mechanism context
                    cnt[(name.split('_')[0], i < 10)] += 1
                    if shown < show:
                        shown += 1
                        print(f"-- {name} t={t} beat#{i} dev={d:.2f} ev={ei[i]}")
                        for j in range(max(0,i-4), min(len(beats), i+4)):
                            print(f"   {j:4d} {beats[j][1]:7.1f} {tg[j]} L={'acc' if aL[j] else 'REJ'} N={'acc' if aN[j] else 'REJ'}")
print(cnt.most_common(15))
