#!/usr/bin/env python3
"""Analyze TrueHRV FIT activity files: session developer fields, 1 Hz RR timeline,
record spacing, post-measurement RR freeze detection, and optional overview plot.

Usage:
    python3 -B analyze.py [fit_dir_or_files...] [--out rr_overview.png] [--no-plot]

Defaults to research/real-data/fit/ when no path argument is supplied.
Requires only the Python standard library for console diagnostics; matplotlib is
optional and used only to render the overview PNG plot.
"""
import argparse
import math
import os
import sys

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import fitdec  # noqa: E402


def collect_fit_files(targets):
    files = []
    for target in targets:
        if os.path.isfile(target):
            files.append(target)
        elif os.path.isdir(target):
            for root, dirs, names in os.walk(target):
                dirs.sort()
                for name in sorted(names):
                    if name.lower().endswith(".fit"):
                        files.append(os.path.join(root, name))
    return files


def analyze_file(path):
    msgs, _ = fitdec.decode(path)
    sessions = [m for m in msgs if m["name"] == "session"]
    if not sessions:
        print(f"\n=== {os.path.basename(path)}  (no session message found; skipping)")
        return None
    sess = sessions[0]
    recs = [m for m in msgs if m["name"] == "record"]
    t0 = sess["f"].get("start_time")
    if t0 is None and recs:
        t0 = recs[0]["f"].get("timestamp", 0)
    t0 = t0 or 0
    t = [(m["f"].get("timestamp") or t0) - t0 for m in recs]
    rr = [m["dev"].get("rr_interval") for m in recs]
    hr = [m["f"].get("heart_rate") for m in recs]
    dev = sess["dev"]
    elapsed_ms = sess["f"].get("total_elapsed_time") or 0
    label = os.path.splitext(os.path.basename(path))[0]

    print(f"\n=== {label}  elapsed={elapsed_ms / 1000:.1f}s  records={len(recs)}")
    print("  session fields:", {k: (round(v, 3) if isinstance(v, float) else v) for k, v in dev.items()})

    valid = [(ti, r) for ti, r in zip(t, rr, strict=False) if r is not None and r < 65000]
    last_change = None
    for i in range(1, len(valid)):
        if valid[i][1] != valid[i - 1][1]:
            last_change = valid[i][0]
    run = 0
    maxrun = 0
    maxrun_start = None
    cur_start = None
    for i in range(1, len(valid)):
        if valid[i][1] == valid[i - 1][1]:
            if run == 0:
                cur_start = valid[i - 1][0]
            run += 1
            if run > maxrun:
                maxrun, maxrun_start = run, cur_start
        else:
            run = 0

    end_val = valid[-1][1] if valid else None
    print(
        f"  valid RR samples: {len(valid)}; last time RR value changed: t={last_change}s; "
        f"longest run of identical RR: {maxrun} records starting t={maxrun_start}s (value {end_val} at end)"
    )
    if len(t) > 1:
        gaps = [t[i + 1] - t[i] for i in range(len(t) - 1)]
        print(f"  record spacing (s): min {min(gaps)} max {max(gaps)} mean {sum(gaps) / len(gaps):.2f}")
    else:
        print("  record spacing (s): insufficient records")

    # rMSSD from the 1 Hz-sampled stream up to the freeze (for orientation only)
    seq = [r for ti, r in valid if last_change is None or ti <= last_change]
    d = [seq[i + 1] - seq[i] for i in range(len(seq) - 1)]
    rm = math.sqrt(sum(x * x for x in d) / len(d)) if d else float("nan")
    print(f"  rMSSD of recorded RR before freeze ({len(seq)} samples @~1Hz): {rm:.1f} ms")
    sev = [((m["f"].get("timestamp") or t0) - t0, m["f"].get("event_type")) for m in msgs if m["name"] == "event"]
    print("  events (t, type):", sev)

    return {
        "label": label,
        "elapsed_s": elapsed_ms / 1000.0,
        "dev": dev,
        "t": t,
        "hr": hr,
        "valid": valid,
        "last_change": last_change,
    }


def render_plot(items, out_path):
    try:
        import matplotlib
        matplotlib.use("Agg")
        import matplotlib.pyplot as plt
    except ImportError:
        print("\n(plot skipped: matplotlib is not installed; install matplotlib or pass --no-plot)")
        return

    fig, axes = plt.subplots(len(items), 1, figsize=(11, 3.1 * len(items)), sharex=False, squeeze=False)
    for ax_row, item in zip(axes, items, strict=False):
        ax = ax_row[0]
        valid = item["valid"]
        t = item["t"]
        hr = item["hr"]
        dev = item["dev"]
        ax.plot(
            [ti for ti, _ in valid],
            [r for _, r in valid],
            ".-",
            ms=3,
            lw=0.8,
            color="#2a9d8f",
            label="rr_interval (recorded)",
        )
        ax2 = ax.twinx()
        ax2.plot([ti for ti, h in zip(t, hr, strict=False) if h], [h for h in hr if h], color="#e63946", lw=1, label="HR (watch)")
        ax2.set_ylabel("HR bpm", color="#e63946")
        rmssd_s = f"{dev['rmssd']:.1f}" if isinstance(dev.get("rmssd"), (int, float)) else "n/a"
        art_s = f"{dev['artifacts']:.1f}%" if isinstance(dev.get("artifacts"), (int, float)) else "n/a"
        ax.set_title(
            f"{item['label']}  rMSSD={rmssd_s}  art={art_s}  elapsed={item['elapsed_s']:.0f}s",
            fontsize=9,
        )
        ax.set_ylabel("RR ms")
        ax.grid(alpha=0.3)
        if item["last_change"] is not None:
            ax.axvline(item["last_change"], color="k", ls="--", lw=0.8)
    axes[-1][0].set_xlabel("seconds from session start")
    fig.tight_layout()
    fig.savefig(out_path, dpi=110)
    print("\nsaved", out_path)


def main():
    parser = argparse.ArgumentParser(
        description="Analyze TrueHRV FIT activity recordings (stdlib decoder; optional matplotlib plot)."
    )
    parser.add_argument(
        "paths",
        nargs="*",
        default=[os.path.join(HERE, "fit")],
        help="Directory containing .fit files (searched recursively) or individual .fit files "
        "(default: research/real-data/fit/).",
    )
    parser.add_argument(
        "--out",
        default=os.path.join(HERE, "rr_overview.png"),
        help="Output PNG path when plotting (default: research/real-data/rr_overview.png).",
    )
    parser.add_argument(
        "--no-plot",
        action="store_true",
        help="Print text diagnostics only and skip generating the PNG plot.",
    )
    args = parser.parse_args()

    fit_files = collect_fit_files(args.paths)
    if not fit_files:
        shown = ", ".join(args.paths)
        print(f"No .fit files found in: {shown}", file=sys.stderr)
        print("Pass a directory containing .fit files (see research/real-data/README.md).", file=sys.stderr)
        sys.exit(1)

    parsed = []
    for path in fit_files:
        info = analyze_file(path)
        if info is not None:
            parsed.append(info)

    if parsed and not args.no_plot:
        render_plot(parsed, args.out)


if __name__ == "__main__":
    main()
