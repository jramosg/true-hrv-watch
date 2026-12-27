# Connect IQ simulator harness (`simulator-harness/`)

Executes the real Monkey C `HrvCalculator` inside the Garmin Connect IQ simulator via `monkeyc -t` / `monkeydo -t` and compares every output field, per-beat accept/reject verdict string, and big-endian IEEE-754 binary32 `rMSSD` hex encoding against the independent Python port (`hrv_port.py`).

## Components

- `gen_sequences.py` & `sequences.json`: deterministic generator of 12 synthetic RR sequences (120–400 beats each, quantized to BLE $1/1024\,\mathrm{s}$, ANT+ $1\,\mathrm{ms}$, or $0.1\,\mathrm{ms}$, including `addGap()` events) evaluated across thresholds `15`, `20`, and `25` (36 runs per device/variant). Writes `sequences.json` and `Sequences.mc`.
- `shell/`: minimal Connect IQ `watch-app` shell (`ValSimApp.mc`, `Harness.mc`, `Tests.mc` with `(:test)` functions, `manifest.xml`, `monkey.jungle`).
- `variants/`: historical Monkey C snapshots (`legacy_HrvCalculator.mc` from `main`, and `prev_HrvCalculator.mc` prior to the `MAD_WIDEN_MIN_FRAC` gate) compared alongside the current `source/hrv/HrvCalculator.mc`.
- `assemble.sh`: creates temporary `proj-<device>-<variant>/` build directories copying `source/hrv/HrvCalculator.mc` and `source/models/HrvModels.mc` from the repository root.
- `run_sim.sh` & `runone.sh`: compiles with `monkeyc -t -l 2 -w` and runs `monkeydo ... -t` against freshly launched simulator instances (restarting between runs to avoid `monkeydo` hangs).
- `hrv_port.py` & `compare.py`: independent binary32/binary64 ports (`NewPort`, `PrevPort`, `LegacyPort`) and report generator comparing simulator logs (`sim-<device>-<variant>.txt`) against the ports and `tests/verify_project.py`.

## Requirements

- Garmin Connect IQ SDK (tested with SDK `9.3.0`) with device packages `fenix7pro` and `fr245` installed via Connect IQ SDK Manager.
- A user-supplied DER developer signing key (`CIQ_KEY`). Never commit a key; see [`research/README.md`](../README.md) for `openssl` commands to generate a temporary throwaway key outside the repository.
- Python 3.9+ (standard library only).

## Exact commands and runtime estimates

### 1. Regenerate deterministic test sequences (< 1 s, no SDK needed)

```bash
python3 -B research/simulator-harness/gen_sequences.py
```

### 2. Assemble temporary Monkey C projects (< 1 s, no SDK needed)

Verifies that `source/hrv/HrvCalculator.mc`, `source/models/HrvModels.mc`, `shell/`, and `variants/` assemble cleanly:

```bash
./research/simulator-harness/assemble.sh
```

### 3. Full simulator build, test execution and comparison (~2–4 min)

Requires a GUI session (macOS `ConnectIQ.app` or Linux `simulator`) and user-supplied `CIQ_KEY`:

```bash
CIQ_SDK="$HOME/Library/Application Support/Garmin/ConnectIQ/Sdks/<sdk-folder>" \
CIQ_KEY="/tmp/ciq_throwaway.der" \
./research/simulator-harness/run_sim.sh
```

*(If `CIQ_SDK` is omitted, `run_sim.sh` searches standard Garmin SDK directories under `$HOME`. Set `DEVICES="fenix7pro"` to run on a single target in ~1–2 min.)*

To run a single `(:test)` entry point manually on an already-compiled `.prg`:

```bash
CIQ_SDK="/path/to/sdk" ./research/simulator-harness/runone.sh ValSim-fenix7pro-new.prg t_midhrv_gate out.raw
```

## Expected output (`results/compare_report.txt`)

- **Bit-exact agreement (`36/36` runs)** across all 6 `<device> / <variant>` combinations (`fenix7pro` and `fr245` $\times$ `new`, `prev`, `legacy`): `216/216` integer fields, `36/36` per-beat verdict strings, and `36/36` big-endian float32 `rMSSD` hex values (`max abs=0.000e+00`).
- **Cross-device identity (`147/147` non-volatile output lines)** between `fenix7pro` and low-memory `fr245`.
- **Gate effect on real Monkey C code:** `prev` vs `new` (`MAD_WIDEN_MIN_FRAC = 0.05`) changes 28 beat verdicts across 5 of 36 runs (`lowhrv_ectopics` and `midhrv_gate`), leaving clean and high-RSA sequences unchanged.
- **Heap footprint (`VALMEM|`):** ~2.4–2.9 KB delta from `before` to `afterResult` on a 397-beat sequence on both `fenix7pro` and `fr245`.
