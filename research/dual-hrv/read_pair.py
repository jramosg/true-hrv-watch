"""Recover HRV Pair Test intervals from one original FIT, without resampling."""
import argparse
import csv
from dataclasses import dataclass
from difflib import SequenceMatcher
import math
from pathlib import Path
import struct
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "real-data"))
from fitdec import decode

SLOTS = 8
DUPLICATE = 32
KEPT, GAP, INVALID = 1, 2, 4
TRANSPORT = {0: "synthetic replay", 1: "ANT+", 2: "BLE"}
ISSUES = {1: "gap", 2: "duration mismatch", 4: "failed interval quality check",
          8: "unrepresentable interval", 16: "ambiguous sensor setup",
          DUPLICATE: "duplicate of strap, Garmin excluded"}


@dataclass(frozen=True)
class Beat:
    raw: int
    received: int
    flags: int

    def ms(self, source):
        if self.flags & INVALID:
            return None
        return self.raw * 1000 / 1024 if source == "strap" else self.raw


def append_frame(beats, frame, source):
    """Use cumulative ordinals, never FIT record times, as beat identity."""
    if not isinstance(frame, list) or len(frame) != 1 + 3 * SLOTS:
        raise ValueError(f"{source} snapshot missing or wrong size")
    if any(type(n) is not int or not 0 <= n < 65535 for n in frame):
        raise ValueError(f"{source} snapshot contains an invalid FIT value")
    end = frame[0]
    if end < len(beats):
        raise ValueError(f"{source} counter moved backwards")
    if end > len(beats) + SLOTS:
        lost = end - len(beats) - SLOTS
        raise ValueError(f"lost {lost} {source} beat(s) between FIT writes")
    for index in range(max(0, end - SLOTS), end):
        offset = 1 + index % SLOTS * 3
        beat = Beat(*frame[offset:offset + 3])
        if index < len(beats):
            if beats[index] != beat:
                raise ValueError(f"{source} beat {index + 1} changed on replay")
            continue
        if beat.received >= 60000 or (beats and beat.received < beats[-1].received):
            raise ValueError(f"bad {source} callback time")
        if (beat.flags & ~7 or bool(beat.flags & INVALID) != (beat.raw == 0)
                or (beat.flags & KEPT and not 300 <= (beat.ms(source) or 0) <= 2000)):
            raise ValueError(f"bad {source} beat flags or interval")
        beats.append(beat)


def check_summary(source, beats, session):
    kept = sum(bool(beat.flags & KEPT) for beat in beats)
    if kept != session[source + "_valid"]:
        raise ValueError(f"{source} count disagrees with SESSION")
    issues = session[source + "_issues"]
    value = session.get(source + "_rmssd")
    present = value is not None and math.isfinite(value)
    known = 63 if source == "garmin" else 15
    if issues is None or issues & ~known or present != (issues == 0):
        raise ValueError(f"inconsistent {source} summary flags")
    if issues:
        return
    if (kept < 20 or kept * 10 < len(beats) * 9 or beats[0].received > 3000
            or beats[-1].received < 57000 or any(b.flags & (GAP | INVALID) for b in beats)
            or any(b.received - a.received > 3000 for a, b in zip(beats, beats[1:], strict=False))
            or abs(sum(b.ms(source) for b in beats) - 60000) > 3000):
        raise ValueError(f"{source} summary has insufficient coverage or quality")
    diffs = [(b.ms(source) - a.ms(source)) ** 2 for a, b in zip(beats, beats[1:], strict=False)
             if a.flags & KEPT and b.flags & KEPT and not b.flags & GAP]
    if not diffs or not math.isclose(math.sqrt(sum(diffs) / len(diffs)), value,
                                     rel_tol=1e-5, abs_tol=0.001):
        raise ValueError(f"{source} rMSSD disagrees with accepted pairs")


def read_capture(path):
    data = path.read_bytes()
    if (len(data) < 14 or data[0] not in (12, 14) or data[8:12] != b".FIT" or
            data[0] + int.from_bytes(data[4:8], "little") + 2 != len(data)):
        raise ValueError("need a complete original FIT file")
    crc = 0
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ (0xA001 if crc & 1 else 0)
    if crc:
        raise ValueError("FIT checksum failed")
    messages, _ = decode(path)
    sessions = [m["dev"] for m in messages if m["name"] == "session"]
    if len(sessions) != 1 or sessions[0].get("strap_transport") not in TRANSPORT:
        raise ValueError("expected one HRV Pair Test session")
    session = sessions[0]
    setup = session.get("garmin_setup")
    callbacks = session.get("garmin_callbacks")
    if setup is None or setup & ~15 or callbacks is None:
        raise ValueError("missing or invalid Garmin diagnostics")
    streams = {"strap": [], "garmin": []}
    for message in messages:
        if message["name"] != "record":
            continue
        for source, beats in streams.items():
            frame = message["dev"].get(source + "_window")
            # A device may emit a RECORD before start() seeds the first values.
            if frame is None or frame == [65535] * (1 + 3 * SLOTS):
                continue
            append_frame(beats, frame, source)
    for source, beats in streams.items():
        append_frame(beats, session.get(source + "_tail"), source)
        check_summary(source, beats, session)
    if session["strap_transport"]:
        if bool(session["garmin_issues"] & 16) != (setup != 3):
            raise ValueError("inconsistent Garmin setup warning")
        if streams["garmin"] and (not callbacks or not setup & 2):
            raise ValueError("Garmin beats without an active listener")
    if duplicate(streams):
        session = {**session, "garmin_issues": session["garmin_issues"] | DUPLICATE,
                   "garmin_rmssd": None}
    elif session["garmin_issues"] & DUPLICATE:
        raise ValueError("Garmin duplicate flag disagrees with raw intervals")
    return session, streams


def rounded(streams, source):
    return [source if b.flags & INVALID or not b.raw else
            (b.raw * 1000 + 512) // 1024 if source == "strap" else b.raw
            for b in streams[source]]


def duplicate(streams):
    return bool(streams["strap"]) and rounded(streams, "strap") == rounded(streams, "garmin")


def duplicate_warning(streams):
    """Compare raw sequences even when the filter withheld both summaries."""
    if duplicate(streams):
        return (f"All {len(streams['strap'])} intervals match to the nearest millisecond. "
                "Garmin excluded. Turn off the saved strap under Garmin Sensors "
                "before repeating the test.")
    strap, garmin = rounded(streams, "strap"), rounded(streams, "garmin")
    match = SequenceMatcher(None, strap, garmin, autojunk=False).find_longest_match()
    if match.size < 20:
        return None
    return (f"{match.size} consecutive intervals match to the nearest millisecond "
            f"starting at strap #{match.a + 1} and Garmin #{match.b + 1}. "
            "Check for a shared sensor.")


def write_csv(out, streams):
    rows = csv.writer(out)
    rows.writerow(["source", "ordinal", "received_ms", "raw", "unit",
                   "interval_ms", "kept", "gap_before", "invalid"])
    for source, beats in streams.items():
        if source == "garmin" and duplicate(streams):
            continue
        unit = "1/1024 s" if source == "strap" else "ms"
        for number, beat in enumerate(beats, 1):
            rows.writerow([source, number, beat.received, beat.raw, unit, beat.ms(source),
                           int(bool(beat.flags & KEPT)), int(bool(beat.flags & GAP)),
                           int(bool(beat.flags & INVALID))])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("fit", type=Path)
    parser.add_argument("--csv", type=Path, help="write new CSV with relative times only")
    args = parser.parse_args()
    try:
        session, streams = read_capture(args.fit)
        print(f"{TRANSPORT[session['strap_transport']]} | "
              f"Garmin setup {session['garmin_setup']} | "
              f"{session['garmin_callbacks']} Garmin callbacks")
        for source, beats in streams.items():
            flags = session[source + "_issues"]
            warnings = ", ".join(name for bit, name in ISSUES.items() if bit & flags)
            result = warnings or f"rMSSD {session[source + '_rmssd']:.3f} ms"
            duration = sum(b.ms(source) or 0 for b in beats) / 1000
            print(f"{source} | {session[source + '_valid']}/{len(beats)} kept | "
                  f"{duration:.3f} s of intervals | {result}")
        warning = duplicate_warning(streams)
        if warning:
            print("WARNING:", warning)
        if session["strap_transport"]:
            if session["garmin_setup"] & 4:
                print("An external HR monitor was enabled in the watch settings. "
                      "Temporarily disable that pairing and reopen HRV Pair Test. "
                      "Keep wearing the strap for the direct connection.")
            print("Garmin interval source is unverified. Receipt times are not beat timestamps.")
        if args.csv:
            with args.csv.open("x", encoding="utf-8", newline="") as out:
                write_csv(out, streams)
    except (OSError, ValueError, KeyError, TypeError, IndexError, struct.error) as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()
