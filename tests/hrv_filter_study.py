#!/usr/bin/env python3
"""
Empirical study of TrueHRV's beat-to-beat artifact filter (HrvCalculator.mc).

Compares the original 5-beat filter (LegacyHrvCalc) against the updated
11-beat MAD + trend + compensatory-pause filter (RefHrvCalc in verify_project.py)
using deterministic synthetic RR series across:
  (a) Paced breathing at 6 breaths/min (0.1 Hz), mean RR 1000-1400 ms,
      RSA amplitude 5-30% of mean RR + small noise
  (b) Spontaneous breathing at 12-15 breaths/min (0.20-0.25 Hz) with moderate RSA
  (c) Low-HRV elderly-like series
  (d) Same series with injected artifacts at known indices:
      - Premature beat (30-45% drop) + compensatory pause (full and partial)
      - Missed beat (RR doubles)
      - Single outliers (+/-35% to +/-80%)
      - Short bursts (2-3 consecutive artifact beats)
  (e) Additional stress check: 60s HR-domain asymmetric RSA + LF drift + 15ms noise

Metrics reported per scenario and threshold (15%, 20%, 25%):
  - Legitimate-beat false rejection rate (CleanRej%)
  - Clean rMSSD bias vs ground truth (%)
  - Artifact true-positive rate (ArtTPR%) & false-negative rate (ArtFNR%)
  - Artifact-contaminated rMSSD bias after filtering vs clean ground truth (%)
"""

import math
import os
import random
import statistics
import sys

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
if SCRIPT_DIR not in sys.path:
    sys.path.insert(0, SCRIPT_DIR)

from verify_project import RefHrvCalc  # noqa: E402


class LegacyHrvCalc:
    """Exact mirror of original HrvCalculator.mc (5-beat trailing median + 25% jump guard + 4-reject re-seed)."""

    def __init__(self, thresh_pct=20):
        self.thresh = thresh_pct / 100.0
        self.clean = []
        self.window = []
        self.prev_clean = False
        self.sum_sq = 0.0
        self.pairs = 0
        self.nn50 = 0
        self.total = 0
        self.artifacts = 0
        self.consecutive_rejects = 0

    def add_beat(self, rr_ms):
        self.total += 1
        if rr_ms < 300.0 or rr_ms > 2000.0:
            self.artifacts += 1
            self.prev_clean = False
            return False
        rejected = False
        if len(self.window) >= 3:
            s = sorted(self.window)
            n = len(s)
            med = s[n // 2] if n % 2 == 1 else (s[n // 2 - 1] + s[n // 2]) / 2.0
            if med > 0.0 and abs(rr_ms - med) / med > self.thresh:
                rejected = True
        add_pair = False
        diff = 0.0
        if not rejected and self.prev_clean and len(self.clean) > 0:
            prev = self.clean[-1]
            diff = rr_ms - prev
            if abs(diff) / prev > 0.25:
                rejected = True
            else:
                add_pair = True
        if rejected:
            self.consecutive_rejects += 1
            if self.consecutive_rejects >= 4:
                self.window = []
                self.consecutive_rejects = 0
                add_pair = False
            else:
                self.artifacts += 1
                self.prev_clean = False
                return False
        else:
            self.consecutive_rejects = 0
        if add_pair:
            self.sum_sq += diff * diff
            self.pairs += 1
            if abs(diff) > 50.0:
                self.nn50 += 1
        self.clean.append(rr_ms)
        self.prev_clean = True
        self.window.append(rr_ms)
        if len(self.window) > 5:
            self.window = self.window[1:]
        return True

    def add_gap(self):
        self.prev_clean = False

    def compute(self):
        rmssd = math.sqrt(self.sum_sq / self.pairs) if self.pairs > 0 else 0.0
        return {"rmssd": rmssd, "artifacts": self.artifacts}


def compute_clean_rmssd(rrs):
    if len(rrs) < 2:
        return 0.0
    diffs = [rrs[i + 1] - rrs[i] for i in range(len(rrs) - 1)]
    return math.sqrt(sum(d * d for d in diffs) / len(diffs))


def generate_rr_series(
    rng,
    duration_sec=120.0,
    mean_rr_ms=1100.0,
    resp_bpm=6.0,
    rsa_amp_frac=0.15,
    noise_sd_ms=10.0,
    lf_amp_frac=0.0,
    hr_domain=False,
):
    """Generate a continuous-time physiologically plausible sinus RR sequence."""
    rrs = []
    t = 0.0
    freq_resp = resp_bpm / 60.0
    phase_resp = rng.uniform(0.0, 2.0 * math.pi)
    phase_lf = rng.uniform(0.0, 2.0 * math.pi)
    freq_lf = rng.uniform(0.05, 0.09)
    mean_hr = 60000.0 / mean_rr_ms

    while t < duration_sec:
        mod = rsa_amp_frac * math.sin(
            2.0 * math.pi * freq_resp * t + phase_resp
        ) + lf_amp_frac * math.sin(2.0 * math.pi * freq_lf * t + phase_lf)
        if hr_domain:
            hr = mean_hr / (1.0 + mod)
            rr = (60000.0 / hr) + rng.gauss(0.0, noise_sd_ms)
        else:
            rr = mean_rr_ms * (1.0 + mod) + rng.gauss(0.0, noise_sd_ms)
        rr = max(320.0, min(1950.0, rr))
        rrs.append(rr)
        t += rr / 1000.0
    return rrs


def inject_artifacts(rng, clean_rrs, scenario_tag="mixed"):
    """
    Inject artifacts at well-spaced known indices into clean_rrs.

    Returns (contaminated_rrs, artifact_records) where each record is:
      (index_in_contaminated, artifact_type)
    """
    rrs = list(clean_rrs)
    n = len(rrs)
    if n < 30:
        return rrs, []

    if scenario_tag == "mixed":
        cycle = [
            "ectopic_full",
            "missed",
            "outlier",
            "burst2",
            "ectopic_partial",
            "burst3",
        ]
    else:
        cycle = [scenario_tag]

    out = []
    art_records = []
    i = 0
    next_slot = 8
    cyc_idx = 0

    while i < n:
        if i == next_slot and i + 6 < n:
            kind = cycle[cyc_idx % len(cycle)]
            cyc_idx += 1
            if kind == "ectopic_full":
                drop = rng.uniform(0.30, 0.45)
                b1 = rrs[i] * (1.0 - drop)
                b2 = rrs[i] + rrs[i + 1] - b1
                art_records.append((len(out), "ectopic_premature"))
                out.append(b1)
                art_records.append((len(out), "ectopic_comp_full"))
                out.append(b2)
                i += 2
                next_slot = i + 9
            elif kind == "ectopic_partial":
                drop = rng.uniform(0.30, 0.45)
                comp = rng.uniform(0.60, 0.85)
                b1 = rrs[i] * (1.0 - drop)
                b2 = rrs[i + 1] + comp * (rrs[i] - b1)
                art_records.append((len(out), "ectopic_premature"))
                out.append(b1)
                art_records.append((len(out), "ectopic_comp_partial"))
                out.append(b2)
                i += 2
                next_slot = i + 9
            elif kind == "missed":
                merged = rrs[i] + rrs[i + 1]
                art_records.append((len(out), "missed"))
                out.append(merged)
                i += 2
                next_slot = i + 9
            elif kind == "outlier":
                factor = (
                    rng.uniform(0.45, 0.65)
                    if rng.random() < 0.5
                    else rng.uniform(1.35, 1.80)
                )
                art_records.append((len(out), "outlier"))
                out.append(rrs[i] * factor)
                i += 1
                next_slot = i + 9
            elif kind in ("burst2", "burst3"):
                blen = 2 if kind == "burst2" else 3
                for b in range(blen):
                    factor = (
                        rng.uniform(0.45, 0.65)
                        if (b % 2 == 0)
                        else rng.uniform(1.38, 1.80)
                    )
                    art_records.append((len(out), kind))
                    out.append(rrs[i + b] * factor)
                i += blen
                next_slot = i + 10
        else:
            out.append(rrs[i])
            i += 1

    return out, art_records


def eval_filter_on_series(
    calc_factory, thresh_pct, clean_rrs, contam_rrs=None, art_records=None
):
    gt_rmssd = compute_clean_rmssd(clean_rrs)

    c_clean = calc_factory(thresh_pct)
    accepted_clean = [c_clean.add_beat(rr) for rr in clean_rrs]
    res_clean = c_clean.compute()
    clean_rej_rate = (len(clean_rrs) - sum(1 for a in accepted_clean if a)) / len(
        clean_rrs
    )
    clean_bias_pct = (
        ((res_clean["rmssd"] - gt_rmssd) / gt_rmssd) * 100.0 if gt_rmssd > 0 else 0.0
    )

    stats = {
        "gt_rmssd": gt_rmssd,
        "clean_rmssd": res_clean["rmssd"],
        "clean_rej_rate": clean_rej_rate,
        "clean_bias_pct": clean_bias_pct,
    }

    if contam_rrs is not None and art_records is not None:
        art_idx_map = {idx: kind for idx, kind in art_records}
        c_contam = calc_factory(thresh_pct)
        accepted_contam = [c_contam.add_beat(rr) for rr in contam_rrs]
        res_contam = c_contam.compute()

        tp = 0
        fn = 0
        fp = 0
        clean_total_in_contam = 0
        by_type = {}
        for idx, acc in enumerate(accepted_contam):
            is_art = idx in art_idx_map
            rejected = not acc
            if is_art:
                kind = art_idx_map[idx]
                rec = by_type.setdefault(kind, [0, 0])
                rec[1] += 1
                if rejected:
                    tp += 1
                    rec[0] += 1
                else:
                    fn += 1
            else:
                clean_total_in_contam += 1
                if rejected:
                    fp += 1

        total_art = tp + fn
        tpr = tp / total_art if total_art > 0 else 0.0
        fnr = fn / total_art if total_art > 0 else 0.0
        contam_fpr = fp / clean_total_in_contam if clean_total_in_contam > 0 else 0.0
        contam_bias_pct = (
            ((res_contam["rmssd"] - gt_rmssd) / gt_rmssd) * 100.0
            if gt_rmssd > 0
            else 0.0
        )

        stats.update(
            {
                "contam_rmssd": res_contam["rmssd"],
                "contam_bias_pct": contam_bias_pct,
                "tp": tp,
                "fn": fn,
                "fp": fp,
                "total_art": total_art,
                "tpr": tpr,
                "fnr": fnr,
                "contam_fpr": contam_fpr,
                "by_type": by_type,
            }
        )
    return stats


def build_scenarios():
    scenarios = []
    for mean_rr in (1000.0, 1200.0, 1400.0):
        for amp in (0.05, 0.10, 0.15, 0.20, 0.25, 0.30):
            scenarios.append(
                {
                    "group": "paced_6bpm",
                    "label": f"6/min RR={int(mean_rr)} amp={int(amp * 100)}%",
                    "mean_rr": mean_rr,
                    "resp_bpm": 6.0,
                    "rsa_amp": amp,
                    "noise_sd": 10.0,
                    "lf_amp": 0.0,
                    "hr_domain": False,
                    "n_trials": 20,
                    "duration": 120.0,
                }
            )

    for mean_rr, resp_bpm, amp, label in (
        (900.0, 13.0, 0.05, "Spont 13/min RR=900 amp=5%"),
        (950.0, 12.0, 0.08, "Spont 12/min RR=950 amp=8%"),
        (1050.0, 14.0, 0.12, "Spont 14/min RR=1050 amp=12%"),
    ):
        scenarios.append(
            {
                "group": "spontaneous",
                "label": label,
                "mean_rr": mean_rr,
                "resp_bpm": resp_bpm,
                "rsa_amp": amp,
                "noise_sd": 12.0,
                "lf_amp": 0.02,
                "hr_domain": False,
                "n_trials": 20,
                "duration": 120.0,
            }
        )

    for mean_rr, resp_bpm, amp, noise_sd, label in (
        (800.0, 15.0, 0.015, 5.0, "LowHRV RR=800 amp=1.5%"),
        (900.0, 14.0, 0.025, 6.0, "LowHRV RR=900 amp=2.5%"),
    ):
        scenarios.append(
            {
                "group": "low_hrv",
                "label": label,
                "mean_rr": mean_rr,
                "resp_bpm": resp_bpm,
                "rsa_amp": amp,
                "noise_sd": noise_sd,
                "lf_amp": 0.01,
                "hr_domain": False,
                "n_trials": 20,
                "duration": 120.0,
            }
        )

    # 60s default measurement duration with HR-domain asymmetric RSA + LF drift + higher jitter
    for mean_rr, resp_bpm, amp, label in (
        (1000.0, 6.0, 0.15, "60s HR-RSA 6/m RR=1000 15%"),
        (1200.0, 6.0, 0.20, "60s HR-RSA 6/m RR=1200 20%"),
        (1350.0, 6.0, 0.25, "60s HR-RSA 6/m RR=1350 25%"),
    ):
        scenarios.append(
            {
                "group": "stress_60s",
                "label": label,
                "mean_rr": mean_rr,
                "resp_bpm": resp_bpm,
                "rsa_amp": amp,
                "noise_sd": 15.0,
                "lf_amp": 0.03,
                "hr_domain": True,
                "n_trials": 20,
                "duration": 60.0,
            }
        )

    return scenarios


def run_study(calc_factory, title):
    print("=" * 98)
    print(f"FILTER STUDY: {title}")
    print("=" * 98)
    scenarios = build_scenarios()

    for thresh in (15, 20, 25):
        print(f"\n--- Threshold = {thresh}% ---")
        hdr = (
            f"{'Scenario':<28} {'GT_rMSSD':>8} | "
            f"{'CleanRej%':>9} {'CleanBias%':>10} | "
            f"{'ArtTPR%':>7} {'ArtFNR%':>7} {'ContamBias%':>11}"
        )
        print(hdr)
        print("-" * len(hdr))

        type_totals = {}

        for s_idx, sc in enumerate(scenarios):
            rng = random.Random(10000 + s_idx * 97)
            gt_list = []
            clean_rej_list = []
            clean_bias_list = []
            contam_bias_list = []
            tp_sum = 0
            art_sum = 0

            for _ in range(sc["n_trials"]):
                clean = generate_rr_series(
                    rng,
                    duration_sec=sc["duration"],
                    mean_rr_ms=sc["mean_rr"],
                    resp_bpm=sc["resp_bpm"],
                    rsa_amp_frac=sc["rsa_amp"],
                    noise_sd_ms=sc["noise_sd"],
                    lf_amp_frac=sc["lf_amp"],
                    hr_domain=sc["hr_domain"],
                )
                contam, art_records = inject_artifacts(rng, clean, "mixed")
                st = eval_filter_on_series(
                    calc_factory, thresh, clean, contam, art_records
                )
                gt_list.append(st["gt_rmssd"])
                clean_rej_list.append(st["clean_rej_rate"] * 100.0)
                clean_bias_list.append(st["clean_bias_pct"])
                contam_bias_list.append(st["contam_bias_pct"])
                tp_sum += st["tp"]
                art_sum += st["total_art"]
                for k, (ktp, ktot) in st["by_type"].items():
                    prev = type_totals.setdefault(k, [0, 0])
                    prev[0] += ktp
                    prev[1] += ktot

            mean_gt = statistics.mean(gt_list)
            mean_crej = statistics.mean(clean_rej_list)
            mean_cbias = statistics.mean(clean_bias_list)
            mean_xbias = statistics.mean(contam_bias_list)
            tpr = (tp_sum / art_sum * 100.0) if art_sum else 0.0
            fnr = 100.0 - tpr

            print(
                f"{sc['label']:<28} {mean_gt:8.1f} | "
                f"{mean_crej:8.2f}% {mean_cbias:+9.2f}% | "
                f"{tpr:6.1f}% {fnr:6.1f}% {mean_xbias:+10.2f}%"
            )

        print("  Artifact detection breakdown by type:")
        parts = []
        for k in sorted(type_totals):
            ktp, ktot = type_totals[k]
            parts.append(f"{k}: {ktp}/{ktot} ({ktp / ktot * 100.0:.1f}%)")
        print("   ", " | ".join(parts))


if __name__ == "__main__":
    run_study(LegacyHrvCalc, "BEFORE: Original 5-beat Filter (LegacyHrvCalc)")
    print()
    run_study(
        RefHrvCalc,
        "AFTER: Updated 11-beat MAD + Trend + Comp-Pause Filter (RefHrvCalc)",
    )
