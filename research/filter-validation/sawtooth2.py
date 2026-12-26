import os, random, statistics as st, sys
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import run_study as R, gen
from sawtooth_lib import sawtooth
S = R.scenarios(); S.update(R.heldout())
N_TRIALS = 10 if os.environ.get("FAST") == "1" else 100
groups = {"sustained step/ramp (legit_step1/2, ramp4)": [n for n in S if n.startswith("legit_step") or n == "legit_ramp4"],
          "orthostatic fall (ortho_*, HO_ortho_*)": [n for n in S if n.startswith("ortho_") and n != "ortho_standcalc" or n.startswith("HO_ortho")]}
for gname, names in groups.items():
    for thr in (15, 20, 25):
        for fn in ("legacy", "new", "patched"):
            nt = ns = 0; rej = []; artp = []; bias = []; clean_bias_all = []; fair = poor = 0
            for name in names:
                for t in range(N_TRIALS):
                    spec = S[name](random.Random(f"{name}:{t}"))
                    stream = gen.clean_stream(spec["clean"])
                    c, acc, _, _ = R.run_stream(R.FILTERS[fn], thr, stream)
                    r = c.compute_result()
                    truth = gen.rmssd(spec["clean"])
                    nt += 1
                    if sawtooth(acc):
                        ns += 1; rej.append(acc.count(False)); artp.append(r["artifactPct"])
                        bias.append(100 * (r["rmssd"] - truth) / truth)
                        fair += r["artifactPct"] >= 5; poor += r["quality"] == "POOR"
            if ns:
                print(f"{gname:46s} thr{thr} {fn:8s}: sawtooth in {ns:3d}/{nt} trials ({100*ns/nt:4.1f}%); in those: rejects mean {st.fmean(rej):.1f} max {max(rej)}, artifact% mean {st.fmean(artp):.1f} max {max(artp):.1f}, >=5% (FAIR) {fair}, POOR {poor}, rMSSD bias mean {st.fmean(bias):+.1f}% worst {max(bias, key=abs):+.1f}%")
            else:
                print(f"{gname:46s} thr{thr} {fn:8s}: sawtooth in 0/{nt}")
