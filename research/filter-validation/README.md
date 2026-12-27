# Artifact filter validation (`filter-validation/`)

Independent Python ports of `source/hrv/HrvCalculator.mc` with IEEE-754 binary32 rounding emulation, adversarial and held-out synthetic RR benchmarks, single-beat rejection-boundary sweeps, transition sawtooth analysis, and cross-checks against the repository's Python mirrors.

## Filter implementations compared

- **`LegacyCalc`** (`mc_port.py`): port of the original `main` 5-beat rolling median filter + fixed 25% step guard.
- **`NewCalc`** (`mc_port.py`): port of the first RSA-aware redesign (11-beat window, MAD tolerance widening, damped trend prediction, compensatory-pause guard) **before** adding the `MAD_WIDEN_MIN_FRAC` gate.
- **`PatchedCalc`** (`mc_port_patched.py`): line-by-line port of the final `source/hrv/HrvCalculator.mc`, adding `MAD_WIDEN_MIN_FRAC = 0.05` (tolerance widening activates only when $\mathrm{MAD}/\mathrm{median} \ge 5\%$) and literal `sortFloatPrefix` scratch sorting.
- **`variants.py`**: exploratory parameter gates (`vA`–`vG`) evaluated when selecting `MAD_WIDEN_MIN_FRAC = 0.05`.

## Requirements

- Python 3.9+ standard library only (`math`, `random`, `struct`, `json`, `statistics`, `multiprocessing`, `ast`).

## Exact commands and runtime estimates

Run from the repository root (or from inside `research/filter-validation/`):

### 1. Hand-derived unit tests and device-float32 replay (< 1 s)

```bash
python3 -B research/filter-validation/test_ports.py
python3 -B research/filter-validation/test_patched.py
python3 -B research/filter-validation/author_tests_on_port.py
python3 -B research/filter-validation/author_tests_on_patched.py
```

**Expected output:** Every `ok` assertion line printed, ending with `all port tests passed` and `all patched hand tests passed` (exit code `0`).

### 2. Mirror fidelity vs repository tests (~1 s with `FAST=1`; ~25 s full)

Compares `PatchedCalc` and `LegacyCalc` against `RefHrvCalc` (`tests/verify_project.py`) and `LegacyHrvCalc` (`tests/hrv_filter_study.py`) via read-only AST parsing:

```bash
# Quick check (3 trials/scenario + 200 fuzz streams, ~1 s)
FAST=1 python3 -B research/filter-validation/compare_mirror2.py
FAST=1 python3 -B research/filter-validation/compare_legacy_mirror.py

# Full 51,480 stream-runs / 11.86M beats (~25 s; reproduces results/compare_mirror2_output.txt)
python3 -B research/filter-validation/compare_mirror2.py
```

**Expected output (full `compare_mirror2.py`):** `0` diverging stream-runs and `0` differing decisions in float64 across 51,480 stream-runs (11,861,064 beats); 20 fuzz boundary ties in binary32 (`results/compare_mirror2_output.txt`).

### 3. Main (84 scenarios) and held-out (29 scenarios) synthetic study

```bash
# Reduced run via Makefile (~5 s; writes to research/out/)
make -C research filter-study FAST=1

# Full reproduction of results/main_groups.txt (84 x 100 trials, ~45-90 s)
python3 -B research/filter-validation/run_study.py 100 f32 results3_main.json main
python3 -B research/filter-validation/summary3.py main results3_main.json

# Optional re-seeded replication (seed salt)
SEEDSALT="rep2:" python3 -B research/filter-validation/run_study.py 100 f32 results3_salt.json main

# Full reproduction of results/ho_groups.txt (29 x 200 trials, ~30-60 s)
python3 -B research/filter-validation/run_study.py 200 f32 results3_ho.json ho
python3 -B research/filter-validation/summary3.py ho results3_ho.json
```

For the earlier 2-way comparison (`LegacyCalc` vs pre-gate `NewCalc`, 100 trials/scenario) that produced `results/report_tables.md` and `results/summary_f32.txt`:

```bash
python3 -B research/filter-validation/run_study.py 100 f32 results_f32.json main
python3 -B research/filter-validation/report.py results_f32.json
python3 -B research/filter-validation/summary.py results_f32.json > summary_f32.txt
```

### 4. Effective rejection boundary sweeps (`d50` / `d05`, ~10–20 s full, ~2 s `FAST=1`)

```bash
python3 -B research/filter-validation/sweep2.py
python3 -B research/filter-validation/sweep2_report.py
```

**Expected output:** Deviation (%) at 50% and 5% acceptance probability across `steady`, `start4`, `start7`, and `gap` positions for `normal`, `lowhrv`, `highrsa`, and `verylow` bases at 15/20/25% thresholds (`results/sweep2_report.txt`). (`sweep.py` + `sweep_report.py` run the earlier 2-filter coarse grid across `short`, `short_nopause`, and `long` modes.)

### 5. Sawtooth rejection pattern and diagnostic helpers (~3–8 s)

```bash
python3 -B research/filter-validation/sawtooth.py
python3 -B research/filter-validation/sawtooth2.py
python3 -B research/filter-validation/leakdev.py 20
python3 -B research/filter-validation/bigleaks.py 20 0.25 5
```

## Committed summary results (`results/`)

Raw per-trial JSON dumps (`results*.json`, 11–49 MB each) and intermediate aggregate JSONs are excluded via `research/.gitignore` to keep the repository compact; all can be regenerated with the commands above. The small text tables cited by `docs/VALIDATION.md` are preserved in `results/`:

- `results/main_groups.txt` is the 3-way group table (`legacy / previous-NEW / PATCHED`) on the 84 main scenarios (100 trials/scenario).
- `results/ho_groups.txt` is the 3-way group table on the 29 held-out scenarios (200 trials/scenario).
- `results/sweep2_report.txt` is the effective premature-beat rejection boundary ($d_{50}$, $d_{05}$, and MAD widening activation rate).
- `results/compare_mirror2_output.txt` is the float64 logic equivalence and float32 boundary diff vs `tests/verify_project.py`.
- `results/report_tables.md` and `results/summary_f32.txt` are the per-scenario and grouped tables from the initial `legacy` vs pre-gate `new` study that surfaced the low-MAD widening regression.
