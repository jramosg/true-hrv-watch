import json, os, sys
HERE = os.path.dirname(os.path.abspath(__file__))
path = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, 'sweep.json')
r = json.load(open(path))
DEVS = [round(0.10 + 0.04*i, 3) for i in range(14)]
def row(where, mode, base, thr, idx):
    return [r[f"{where}|{mode}|{base}"][f"{thr}|{d}"][idx] for d in DEVS]
def fmt(v): return " ".join(f"{int(round(x*100)):3d}" for x in v)
print("dev%      " + " ".join(f"{int(d*100):3d}" for d in DEVS))
import sys
for where in ("steady","start4","start7","gap"):
  for mode in ("short","short_nopause","long"):
    for base in ("normal","highrsa","lowhrv","verylow"):
      for thr in (15,20,25):
        L = row(where,mode,base,thr,0); N = row(where,mode,base,thr,1)
        flag = "  <-- NEW accepts more" if any(n > l + 0.05 for n,l in zip(N,L, strict=False)) else ""
        print(f"{where:6s} {mode:13s} {base:8s} thr{thr} L {fmt(L)}\n{'':37s} N {fmt(N)}{flag}")
