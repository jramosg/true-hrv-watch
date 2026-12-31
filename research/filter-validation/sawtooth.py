"""Frequency of the accept/reject sawtooth (R A R A R within 12 beats) on CLEAN
input, legacy vs previous-NEW vs PATCHED, per scenario and threshold."""
import collections, os, random, sys
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import run_study as R, gen
S = R.scenarios(); S.update(R.heldout())
N_TRIALS = 10 if os.environ.get("FAST") == "1" else 100
def sawtooth(acc):
    # indices of rejects; look for 3 rejects with gaps of exactly 2 (one accept between)
    rej = [i for i, a in enumerate(acc) if not a]
    for k in range(len(rej) - 2):
        if rej[k+1] - rej[k] == 2 and rej[k+2] - rej[k+1] == 2:
            return True
    return False
res = collections.defaultdict(lambda: collections.defaultdict(lambda: [0, 0, 0]))  # name,thr -> filter -> [trials with sawtooth, extra rejects (sum) , trials]
names = [n for n in S if n.startswith(("legit_", "ortho_", "HO_ortho", "gap", "start_clean", "rsa_br06_a1", "rsa_br09_a1", "K_gap"))]
for name in names:
    for t in range(N_TRIALS):
        spec = S[name](random.Random(f"{name}:{t}"))
        st = gen.clean_stream(spec["clean"])
        for thr in (15, 20, 25):
            row = {}
            for fn, cls in R.FILTERS.items():
                c, acc, _, _ = R.run_stream(cls, thr, st)
                row[fn] = (sawtooth(acc), acc.count(False))
            for fn in row:
                r = res[(name, thr)][fn]
                r[0] += row[fn][0]; r[1] += row[fn][1] - row['legacy'][1]; r[2] += 1
print(f"scenario thr | trials with sawtooth (of {N_TRIALS}): legacy / new / patched")
tot = collections.defaultdict(lambda: collections.Counter())
for (name, thr), d in sorted(res.items()):
    if any(d[f][0] for f in d):
        print(f"{name:28s} {thr} | {d['legacy'][0]:3d} / {d['new'][0]:3d} / {d['patched'][0]:3d}")
    for f in d: tot[thr][f] += d[f][0]
print(f"TOTAL trials with sawtooth across {len(names)} scenarios x {N_TRIALS}:", {thr: dict(v) for thr, v in tot.items()})
