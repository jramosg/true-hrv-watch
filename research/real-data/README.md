# Real-device FIT decoding and timeline analysis (`real-data/`)

Minimal zero-dependency FIT protocol decoder with Connect IQ developer-field support (`fitdec.py`) and timeline inspection scripts (`analyze.py`, `summarize.py`) used to audit FIT files recorded by TrueHRV on physical Garmin watches.

## Dataset location and privacy warning

> **Privacy Warning:** The four pilot morning HRV FIT recordings committed on `main` under `research/real-data/fit/` (see `research/real-data/fit/README.md` on `main`) contain **personal health data and the watch serial number** from the author's Garmin fenix 7 Pro Solar (firmware 26.09).
> - **Keep this repository PRIVATE.**
> - Before any public release, **delete `research/real-data/fit/` AND scrub the git history** (e.g. via `git filter-repo`).
> - Anonymize serial numbers, timestamps, and personal identifiers before sharing excerpts or figures in a thesis or publication.

By default, `analyze.py` looks for `.fit` files in `research/real-data/fit/`. (If running from a development branch or worktree branched prior to the `main` commit that added `research/real-data/fit/`, pass a local directory of `.fit` files as an explicit argument.)

## Exporting additional FIT files from Garmin Connect

1. Open [Garmin Connect Web](https://connect.garmin.com/) and navigate to **Activities**, then **All Activities**.
2. Open the morning TrueHRV activity (note: watches running firmware that maps `SPORT_GENERIC` to `training` display it as *Training* or *Strength Training*).
3. Click the gear icon (top right) and select **Export Original** (downloads a `<activity_id>.zip` archive containing `<activity_id>_ACTIVITY.fit`).
4. Unzip one or more `.fit` files into a local folder and pass that folder to `analyze.py` or a single file to `summarize.py`.

## Requirements

- **Python 3.9+** standard library (`struct`, `argparse`, `math`, `collections`) for `fitdec.py`, `summarize.py`, and all text diagnostics in `analyze.py`.
- **Optional.** `matplotlib` is required **only** to render the `rr_overview.png` timeline figure in `analyze.py`. If `matplotlib` is not installed (or if `--no-plot` is passed), `analyze.py` prints the full console analysis and skips plot generation cleanly.

## Exact commands and runtime estimates

Run from the repository root (< 1 s for console output; ~1–2 s with `matplotlib` plot):

```bash
# Analyze the default dataset in research/real-data/fit/ (console + optional PNG)
python3 -B research/real-data/analyze.py

# Console diagnostics only (no matplotlib needed, no PNG written)
python3 -B research/real-data/analyze.py --no-plot

# Analyze any custom directory of exported FIT files and write plot to a chosen path
python3 -B research/real-data/analyze.py /path/to/exported_fits --out /tmp/rr_overview.png

# Inspect raw message counts, developer-field definitions, session fields, and edge records of one file
python3 -B research/real-data/summarize.py research/real-data/fit/25212234499_ACTIVITY.fit
```

## Expected output

For each `.fit` file, `analyze.py` prints:
- Total elapsed session duration (`total_elapsed_time`) and 1 Hz `record` count.
- TrueHRV session developer fields (`rmssd`, `ln_rmssd`, `readiness`, `sdnn`, `pnn50`, `artifacts`, etc.).
- Count of valid `rr_interval` record samples, timestamp `t` where `rr_interval` last changed (detecting post-measurement freeze when the session remained open during the check-in UI), and longest run of identical consecutive RR values.
- Inter-record timestamp spacing (`min`, `max`, `mean` in seconds) and orientation rMSSD computed on the 1 Hz record stream prior to freeze, demonstrating that `rr_interval` records accepted beats at 1 Hz rather than the raw beat-by-beat RR stream.
- Session `event` timestamps (`start` / `stop_all`).
