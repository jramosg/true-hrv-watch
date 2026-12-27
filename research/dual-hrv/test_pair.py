"""Decoder tests and optional checks against two Connect IQ simulator files."""
import csv
import io
import math
from pathlib import Path
import sys
import unittest
from unittest.mock import Mock, patch

from read_pair import (Beat, GAP, INVALID, KEPT, SLOTS, append_frame,
                       check_summary, duplicate_warning, read_capture, write_csv)


def frame(beats):
    packet = [len(beats)] + [0] * (3 * SLOTS)
    for i, b in enumerate(beats):
        start = 1 + 3 * (i % SLOTS)
        packet[start:start + 3] = [b.raw, b.received, b.flags]
    return packet


def fixture(gap=False):
    a, b = [], []
    for i in range(60):
        a.append(Beat(1048 if i % 2 else 1000, 500 + i * 1000, KEPT))
        raw = 1010 if i % 2 else 990
        at = 1500 + i // 2 * 2000
        if gap and i == 12:
            b.append(Beat(240, at, 0))
        else:
            b.append(Beat(raw, at, KEPT | GAP if gap and i == 30 else KEPT))
    return {"strap": a, "garmin": b}


class PairTests(unittest.TestCase):
    def test_wrap_repeat_batched_times_and_partial_final_record(self):
        for source, expected in fixture(True).items():
            beats = []
            for n in (0, 3, 5, 5, 12, 20, 25, 30, 36, 44, 49, 54, 60):
                append_frame(beats, frame(expected[:n]), source)
            self.assertEqual(expected, beats)

    def test_missing_and_contradictory_snapshots(self):
        beats = fixture()["strap"]
        with self.assertRaisesRegex(ValueError, "lost 1"):
            append_frame([], frame(beats[:9]), "strap")
        with self.assertRaisesRegex(ValueError, "backwards"):
            append_frame(beats[:3], frame(beats[:2]), "strap")
        corrupt = frame(beats[:3])
        corrupt[1] += 1
        with self.assertRaisesRegex(ValueError, "changed"):
            append_frame(beats[:2], corrupt, "strap")

    def test_bad_values_and_time_order(self):
        for bad in (Beat(0, 500, KEPT), Beat(0, 500, INVALID | KEPT),
                    Beat(1000, 60000, KEPT), Beat(1000, 300, 8),
                    Beat(65535, 500, 0), Beat(1000, 100, KEPT)):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                append_frame([], frame([Beat(999, 300, KEPT), bad]), "garmin")
        with self.assertRaises(ValueError):
            append_frame([], [0, 1, 2], "strap")

    def test_csv_has_no_artificial_zero_or_absolute_time(self):
        out = io.StringIO()
        write_csv(out, {"strap": [Beat(1000, 0, KEPT)],
                        "garmin": [Beat(0, 500, INVALID | GAP)]})
        a, b = list(csv.DictReader(io.StringIO(out.getvalue())))
        self.assertEqual(a["interval_ms"], "976.5625")
        self.assertEqual(b["interval_ms"], "")
        self.assertEqual(b["gap_before"], "1")
        self.assertNotIn("timestamp", b)

    def test_summary_checks_and_rejection_boundaries(self):
        beats = fixture(True)["garmin"]
        summary = {"garmin_valid": 59, "garmin_rmssd": math.nan, "garmin_issues": 1}
        check_summary("garmin", beats, summary)
        summary.update(garmin_issues=0, garmin_rmssd=20.0)
        with self.assertRaises(ValueError):
            check_summary("garmin", beats, summary)
        beats[30] = Beat(990, beats[30].received, KEPT)
        check_summary("garmin", beats, summary)
        for key, value in (("garmin_valid", 60), ("garmin_rmssd", 19),
                           ("garmin_issues", 16), ("garmin_rmssd", math.nan)):
            with self.subTest(key=key), self.assertRaises(ValueError):
                check_summary("garmin", beats, {**summary, key: value})

    def test_duplicate_hint_handles_offset_and_tick_units(self):
        streams = fixture()
        self.assertIsNone(duplicate_warning(streams))
        streams["strap"] = [Beat(900 + i, 1000 * i, KEPT) for i in range(60)]
        streams["garmin"] = [Beat(int(b.ms("strap") + 0.5), b.received, KEPT)
                             for b in streams["strap"][4:]]
        result = duplicate_warning(streams)
        self.assertIn("56 consecutive", result)
        self.assertIn("strap #5 and Garmin #1", result)

    def test_full_duplicate_includes_rejected_beats_and_ignores_delivery_time(self):
        streams = fixture()
        streams["garmin"] = [Beat(int(b.ms("strap") + 0.5), b.received + 300,
                                  0 if i % 5 == 0 else KEPT)
                             for i, b in enumerate(streams["strap"])]
        self.assertIn("All 60 intervals", duplicate_warning(streams))

    def test_csv_excludes_only_complete_matches(self):
        streams = {"strap": [Beat(576, 100, 0)] * 21,
                   "garmin": [Beat(563, 200, KEPT)] * 21}

        def sources():
            out = io.StringIO()
            write_csv(out, streams)
            return [row["source"] for row in csv.DictReader(io.StringIO(out.getvalue()))]

        self.assertEqual(sources(), ["strap"] * 21)
        streams["garmin"][0] = Beat(562, 200, 0)
        self.assertIn("20 consecutive", duplicate_warning(streams))
        self.assertEqual(sources(), ["strap"] * 21 + ["garmin"] * 21)
        streams["garmin"].pop(0)
        self.assertEqual(sources(), ["strap"] * 21 + ["garmin"] * 20)
        self.assertIsNone(duplicate_warning({"strap": [], "garmin": []}))

    def test_current_and_legacy_duplicate_sessions(self):
        streams = fixture()
        streams["garmin"] = [Beat(1023 if i % 2 else 977, b.received, KEPT)
                             for i, b in enumerate(streams["garmin"])]

        def capture(issues, value):
            records = [{"name": "record", "dev": {
                key + "_window": frame(beats[:n]) for key, beats in streams.items()}}
                for n in range(8, 60, 8)]
            session = {"strap_transport": 1, "garmin_setup": 3, "garmin_callbacks": 30,
                       "strap_tail": frame(streams["strap"]), "strap_valid": 60,
                       "strap_rmssd": 46.875, "strap_issues": 0,
                       "garmin_tail": frame(streams["garmin"]), "garmin_valid": 60,
                       "garmin_rmssd": value, "garmin_issues": issues}
            records.append({"name": "session", "dev": session})
            path = Mock()
            path.read_bytes.return_value = b"\x0c\x10" + bytes(6) + b".FIT\x9a\x42"
            with patch("read_pair.decode", return_value=(records, {})):
                return read_capture(path)

        for issues, value in ((0, 46.0), (32, math.nan), (33, None)):
            session, raw = capture(issues, value)
            self.assertEqual(raw, streams)
            self.assertEqual(session["strap_rmssd"], 46.875)
            self.assertEqual(session["garmin_issues"], issues | 32)
            self.assertIsNone(session["garmin_rmssd"])
        with self.assertRaisesRegex(ValueError, "rMSSD disagrees"):
            capture(0, 45.0)
        with self.assertRaisesRegex(ValueError, "summary flags"):
            capture(32, 46.0)
        streams["garmin"][0] = Beat(978, 1500, KEPT)
        with self.assertRaisesRegex(ValueError, "duplicate flag"):
            capture(32, None)

    def test_invalid_intervals_do_not_create_or_bridge_matches(self):
        streams = {"strap": [Beat(1024, 0, KEPT)] * 19,
                   "garmin": [Beat(1000, 0, KEPT)] * 19}
        self.assertIn("All 19 intervals", duplicate_warning(streams))
        for beats in streams.values():
            beats.extend([Beat(0, 0, INVALID)] * 20 + beats[:19])
        self.assertIsNone(duplicate_warning(streams))
        for beats in streams.values():
            beats.append(beats[-1])
        self.assertIn("20 consecutive", duplicate_warning(streams))


def check_replays(clean, gap, duplicate_fit=None):
    test = unittest.TestCase()
    cases = [(clean, "clean"), (gap, "gap")]
    if duplicate_fit is not None:
        cases.append((duplicate_fit, "duplicate"))
    for path, kind in cases:
        session, streams = read_capture(Path(path))
        test.assertEqual(session["strap_transport"], 0)
        test.assertEqual(session["garmin_callbacks"], 30)
        expected = fixture(kind == "gap")
        if kind == "duplicate":
            expected["garmin"] = [Beat(1023 if i % 2 else 977, b.received, KEPT)
                                  for i, b in enumerate(expected["garmin"])]
        test.assertEqual(streams, expected)
        test.assertEqual(session["strap_rmssd"], 46.875)
        if kind == "clean":
            test.assertEqual(session["garmin_issues"], 0)
            test.assertEqual(session["garmin_rmssd"], 20.0)
        elif kind == "gap":
            test.assertEqual(session["garmin_issues"], 1)
            value = session.get("garmin_rmssd")
            test.assertTrue(value is None or math.isnan(value))
        else:
            test.assertEqual(session["garmin_issues"], 32)
            test.assertIsNone(session["garmin_rmssd"])
        print(f"Verified all 120 intervals and both summary fields in {path}")


if __name__ == "__main__":
    if len(sys.argv) in (3, 4):
        check_replays(*sys.argv[1:])
    else:
        unittest.main()
