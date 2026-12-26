# TrueHRV reproducible research and validation suite

This directory packages the offline validation, simulation, calibration, and FIT inspection tooling used to verify TrueHRV's algorithms and device behavior. All scripts are deterministic (fixed PRNG seeds) and run offline without contacting external services or writing Python bytecode (`python3 -B`).

## Directory index

| Subfolder | Purpose | Reference Outputs |
|---|---|---|
| [`dual-hrv/`](dual-hrv/README.md) | Standalone watch app and FIT reader for simultaneous direct strap and Garmin beat intervals. Includes a protocol to check the source on hardware. | Two synthetic replays and a local CSV export |
| [`filter-validation/`](filter-validation/README.md) | Independent IEEE-754 binary32 Python ports of `HrvCalculator.mc`, hand-derived unit tests, 84-scenario + 29-held-out adversarial synthetic RR study, single-beat rejection-boundary sweeps, sawtooth transition analysis, and AST comparison against `tests/verify_project.py`. | `filter-validation/results/` (`main_groups.txt`, `ho_groups.txt`, `sweep2_report.txt`, `report_tables.md`, `summary_f32.txt`, `compare_mirror2_output.txt`) |
| [`simulator-harness/`](simulator-harness/README.md) | Connect IQ simulator test app (`monkeyc -t` / `monkeydo -t`) that executes the real `source/hrv/HrvCalculator.mc` (plus legacy and pre-gate snapshots) on `fenix7pro` and `fr245` and checks bit-exact agreement with the float32 port. | `simulator-harness/results/compare_report.txt`, `simulator-harness/sequences.json` |
| [`engine-calibration/`](engine-calibration/README.md) | Stationary-athlete ($H_0$) false-alarm rate calibration and sensitivity/latency trade-off study for `BaselineEngine` readiness rules, importing the 1:1 Python mirror from `tests/verify_project.py`. | `engine-calibration/results/` (`h0_output.txt`, `tradeoff_output.txt`) |
| [`real-data/`](real-data/README.md) | Pure-stdlib FIT binary decoder (with Connect IQ developer fields) and analyzer for inspecting session duration, 1 Hz `rr_interval` streams, and post-measurement RR freeze behavior on watch-recorded FIT files. | `real-data/fit/` (committed on `main`; see privacy notice in [`real-data/README.md`](real-data/README.md)) |
| [`methods-trace/`](methods-trace/check_trace_tags.py) | Checker for the `file:line` trace tags of `docs/METHODS.md` (`check_trace_tags.py`: every tag must name an existing file and lines inside it; prints the tag count per file and writes a table of tag, claim context and first cited code line for human review) and the one-shot tag renumbering script used when the source moved (`remap_tags.py`: `difflib` line mapping cross-checked with `git diff`). It proves that a cited line exists, not that it supports the claim; that is what the table is for. | `methods-trace/results/tag_table.txt`, `methods-trace/results/remap_report.txt` |

---

## Mapping to project documentation

Each subfolder provides the executable evidence cited in `docs/METHODS.md` and `docs/VALIDATION.md` (alongside the repository's primary CI test suite `tests/verify_project.py` and `tests/hrv_filter_study.py`):

| Experiment / Tool | `docs/METHODS.md` Section | `docs/VALIDATION.md` Section |
|---|---|---|
| Float32 vs float64 port & mirror checks (`mc_port_patched.py`, `compare_mirror2.py`, `compare_legacy_mirror.py`) | §0 (On-device binary32 arithmetic), §2.3 (Formal definition & pseudocode), §3.2 (Numerical aspects) | §2 (Layered verification), §3 (Mirror fidelity & float32 sensitivity) |
| Hand-derived port unit tests (`test_ports.py`, `test_patched.py`, `author_tests_on_patched.py`) | §2.2 (Legacy filter), §2.3 (`MAD_WIDEN_MIN_FRAC = 0.05` gate, compensatory pause guard, 4-reject re-seed) | §2 (Independent re-implementation), §3 (Defect discovery & gate verification) |
| Adversarial & held-out synthetic RR study (`gen.py`, `run_study.py`, `summary3.py`, `report.py`) | §2.3–§2.5 (RSA tolerance widening, artifact quality gates), §3.1 (Valid pairs after rejection) | §3 (84 main scenarios, 29 held-out scenarios, clean false-rejection vs artifact bias tables, regressions vs legacy) |
| Effective rejection boundary & sawtooth checks (`sweep2.py`, `sweep2_report.py`, `sawtooth.py`, `sawtooth2.py`) | §2.3 (Threshold widening condition $\mathrm{MAD}/\mathrm{med} \ge 0.05$), §4.6 (Orthostatic transition) | §3 (Effective $d_{50}/d_{05}$ boundary table, accept/reject sawtooth on step/orthostatic ramps) |
| Connect IQ simulator bit-exactness & heap check (`simulator-harness/run_sim.sh`, `compare.py`, `Tests.mc`) | §0 (Monkey C `Float`), §2.3 (Complexity & memory per beat), §7 (Constrained-device engineering) | §2 (Layer 5: real Monkey C execution), §3 (36/36 float32 hex exactness, `fenix7pro` vs `fr245` parity, heap delta) |
| Readiness engine $H_0$ & rule trade-off (`h0_false_alarms.py`, `rule_tradeoff.py`) | §4.1–§4.3 (Eligibility, 7d baseline, 60d SWC band, ordered decision rules), §8 (Open design decisions) | §4 ($H_0$ stationary false-alarm rates, V0–V3 sensitivity vs false-alarm trade-off) |
| Real-device FIT inspection (`real-data/fitdec.py`, `analyze.py`, `summarize.py`) | §6.2 (FIT developer fields & 1 Hz `MESG_TYPE_RECORD` semantics) | §5 (Real-device FIT timer/check-in finding & stored-RR limitations), §7 (Threats to validity) |

---

## Requirements

- **Python 3.9+** (standard library only for `unit`, `filter-study`, `engine-calibration`, `simulator-harness/compare.py`, and `real-data` text diagnostics).
- **Optional.** `matplotlib` is only needed if rendering PNG plots with `real-data/analyze.py` (pass `--no-plot` or omit `matplotlib` for console output).
- **Optional.** Garmin Connect IQ SDK (e.g. 9.3.0) + OpenSSL is only needed to re-run `simulator-harness/run_sim.sh` (`make -C research simulator`), with target device packages `fenix7pro` and `fr245` installed via the Connect IQ SDK Manager.

### Environment variables for simulator runs

No developer key is included in or generated by this repository. To run the optional simulator target, provide:

- `CIQ_SDK`: path to the Connect IQ SDK directory (if unset, `run_sim.sh` searches `$HOME/Library/Application Support/Garmin/ConnectIQ/Sdks` on macOS and `$HOME/.Garmin/ConnectIQ/Sdks` on Linux).
- `CIQ_KEY`: path to a DER-encoded 4096-bit RSA signing key supplied by the user.

To generate a temporary throwaway signing key outside the repository (same `openssl` commands documented in the root [`README.md`](../README.md)):

```bash
openssl genrsa -out /tmp/ciq_throwaway.pem 4096
openssl pkcs8 -topk8 -inform PEM -outform DER -in /tmp/ciq_throwaway.pem -out /tmp/ciq_throwaway.der -nocrypt
rm -f /tmp/ciq_throwaway.pem
```

---

## Quick start (`Makefile`)

Run from the repository root (all commands invoke `python3 -B` and write temporary study files under `research/out/`, leaving tracked `results/` summaries untouched):

```bash
# 1. Unit tests for independent Monkey C ports (< 1 s)
make -C research unit

# 2. Reduced adversarial + held-out filter study, sweep, sawtooth & mirror check (~5-10 s)
make -C research filter-study FAST=1

# 3. Full filter study (100 main + 200 held-out trials/scenario + 80-trial sweep; ~2-4 min)
make -C research filter-study

# 4. Readiness engine H0 false-alarm & rule trade-off simulations (~3 s)
make -C research engine-calibration

# 5. Optional Connect IQ simulator harness (~2-4 min; requires SDK + signing key)
CIQ_SDK="/path/to/connectiq-sdk" CIQ_KEY="/tmp/ciq_throwaway.der" make -C research simulator

# Clean temporary outputs in research/out/ and simulator build artifacts
make -C research clean
```

Check the `docs/METHODS.md` trace tags after any change under `source/` (standard library only, no Makefile target, exit status 1 when a tag points outside its file):

```bash
python3 -B research/methods-trace/check_trace_tags.py
```
