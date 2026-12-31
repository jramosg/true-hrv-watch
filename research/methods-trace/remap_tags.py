#!/usr/bin/env python3
"""Renumber the file:line trace tags of docs/METHODS.md after source changes.

docs/METHODS.md cites source lines with tags such as `[HistoryStore.mc:12-15]`
or `source/ui/MeasureView.mc:263-266`. The tags were verified against fixed
revisions of the code (BASE_REV, with an override for BaselineEngine.mc). When
the code moves on, this script maps every old line number to its new number
with `difflib.SequenceMatcher` (cross-checked against `git diff -U0`) and
sorts each tag into one of three classes:

  unchanged  the cited file did not change since its verification revision
  remapped   every cited line exists unchanged in the new file and the whole
             range stayed contiguous: the numbers are rewritten automatically
  review     a cited line was modified or deleted, the range changed length,
             or the two diff algorithms disagree: the tag is NOT rewritten
             and is listed for manual reading of the new code

Tags that start with `main:` cite the legacy filter on branch `main` and are
never touched. The script is meant to be run ONCE, on the document as it was
when the tags were last verified (`--doc-rev`, read through `git show`), so a
second run cannot renumber twice. Manual fixes of the review list are made
afterwards, by hand, in the document.

Usage (from the repository root, no bytecode):

    python3 -B research/methods-trace/remap_tags.py              # dry run
    python3 -B research/methods-trace/remap_tags.py --apply      # rewrite

Standard library only; needs `git` and the repository history.
"""
import argparse
import difflib
import re
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
DOC = "docs/METHODS.md"
# Revision the tags were verified against; BaselineEngine.mc was verified
# again at e58b725 (two-day confirmation) and has not changed since.
BASE_REV = "b2a4991"
REV_OVERRIDE = {"source/hrv/BaselineEngine.mc": "e58b725"}
# The document revision the tags are read from (last commit before this
# refresh), so that the script is idempotent with respect to the document.
DEFAULT_DOC_REV = "47a548d"
NEW_REV = "HEAD"

TAG_RE = re.compile(
    r"(?P<main>main:)?"
    r"(?P<path>(?:[A-Za-z0-9_.-]+/)*[A-Za-z0-9_-]+\.(?:mc|xml|py|ts|jungle))"
    r":(?P<spec>\d+(?:-\d+)?(?:,\d+(?:-\d+)?)*)"
)


def git(*args, check=True):
    res = subprocess.run(["git", *args], cwd=REPO, capture_output=True,
                         text=True)
    if check and res.returncode != 0:
        raise RuntimeError("git %s failed: %s" % (" ".join(args), res.stderr))
    return res.stdout


def show_lines(rev, path):
    """File content at `rev` as a list of lines (1-based via index + 1)."""
    text = git("show", "%s:%s" % (rev, path))
    lines = text.split("\n")
    if lines and lines[-1] == "":
        lines.pop()
    return lines


def tracked_index():
    """basename -> [repo paths] for every file a tag may cite."""
    index = {}
    for p in git("ls-files").split("\n"):
        if p.endswith((".mc", ".xml", ".py", ".ts", ".jungle")):
            index.setdefault(p.rsplit("/", 1)[-1], []).append(p)
    return index


def resolve(path, index):
    """Map the path written in a tag to the one tracked file it cites."""
    cands = [c for c in index.get(path.rsplit("/", 1)[-1], [])
             if c == path or c.endswith("/" + path)]
    if len(cands) > 1:  # prefer the application over harness copies
        cands = [c for c in cands
                 if not c.startswith(("research/", "web/", "resources-"))]
    if len(cands) != 1:
        raise ValueError("cannot resolve %r: %r" % (path, cands))
    return cands[0]


def difflib_map(old, new):
    """old line number -> new line number, only for identical lines."""
    sm = difflib.SequenceMatcher(None, old, new, autojunk=False)
    mapping = {}
    for tag, i1, i2, j1, _j2 in sm.get_opcodes():
        if tag == "equal":
            for k in range(i2 - i1):
                mapping[i1 + k + 1] = j1 + k + 1
    return mapping


HUNK_RE = re.compile(r"^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@")


def gitdiff_map(old_rev, new_rev, path, n_old):
    """Second opinion: old -> new line map from `git diff -U0` hunks."""
    out = git("diff", "-U0", "--diff-algorithm=histogram",
              "%s:%s" % (old_rev, path), "%s:%s" % (new_rev, path))
    hunks = []  # (last old line touched, net line delta, old lines touched)
    for line in out.split("\n"):
        m = HUNK_RE.match(line)
        if m:
            os_, oc, _ns, nc = m.groups()
            os_ = int(os_)
            oc = 1 if oc is None else int(oc)
            nc = 1 if _ns is None or nc is None else int(nc)
            # A zero count is a pure insertion placed AFTER old line os_.
            hunks.append((os_ + oc - 1 if oc else os_, nc - oc,
                          range(os_, os_ + oc)))
    touched = set()
    for _end, _delta, rng in hunks:
        touched.update(rng)
    mapping = {}
    for n in range(1, n_old + 1):
        if n not in touched:
            mapping[n] = n + sum(d for end, d, _r in hunks if end < n)
    return mapping


def parse_spec(spec):
    parts = []
    for item in spec.split(","):
        if "-" in item:
            a, b = item.split("-")
            parts.append((int(a), int(b)))
        else:
            parts.append((int(item), int(item)))
    return parts


def fmt_part(a, b):
    return str(a) if a == b else "%d-%d" % (a, b)


def classify_part(a, b, dmap, gmap):
    """Return (status, new_a, new_b, reason) for one `a-b` sub-range."""
    lines = range(a, b + 1)
    missing = [n for n in lines if n not in dmap]
    if missing:
        return ("review", None, None,
                "modified/deleted old lines %s" % fmt_part(missing[0],
                                                           missing[-1])
                if len(missing) > 1 else
                "modified/deleted old line %d" % missing[0])
    na, nb = dmap[a], dmap[b]
    if nb - na != b - a or any(dmap[n] != na + (n - a) for n in lines):
        return ("review", na, nb, "range changed length or was split "
                "(%d-%d -> %d-%d)" % (a, b, na, nb))
    if any(gmap.get(n) != dmap[n] for n in lines):
        return ("review", na, nb, "difflib and git diff disagree")
    return ("ok", na, nb, "")


def context_of(text, start, end, width=150):
    """The sentence-ish context around a tag, for the review list."""
    lo = max(0, start - width)
    hi = min(len(text), end + 40)
    return text[lo:hi].replace("\n", " ")


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    ap.add_argument("--doc-rev", default=DEFAULT_DOC_REV,
                    help="revision of docs/METHODS.md to read the tags from")
    ap.add_argument("--apply", action="store_true",
                    help="write the remapped document to docs/METHODS.md")
    ap.add_argument("--force", action="store_true",
                    help="with --apply, overwrite a document already edited")
    ap.add_argument("--report", default=None,
                    help="write the review list to this file")
    args = ap.parse_args()

    text = git("show", "%s:%s" % (args.doc_rev, DOC))
    index = tracked_index()
    cache = {}

    def maps_for(path):
        if path not in cache:
            old_rev = REV_OVERRIDE.get(path, BASE_REV)
            old = show_lines(old_rev, path)
            new = show_lines(NEW_REV, path)
            if old == new:
                cache[path] = None
            else:
                cache[path] = (old_rev, old, new,
                               difflib_map(old, new),
                               gitdiff_map(old_rev, NEW_REV, path, len(old)))
        return cache[path]

    counts = {"total": 0, "main": 0, "unchanged": 0, "remapped": 0,
              "renumbered": 0, "review": 0, "skipped": 0}
    review = []
    per_file = {}
    out = []
    pos = 0
    for m in TAG_RE.finditer(text):
        out.append(text[pos:m.start()])
        pos = m.end()
        if m.group("main"):
            counts["main"] += 1
            out.append(m.group(0))
            continue
        path = resolve(m.group("path"), index)
        # Tags of other documents or of this repo's ts files are not code
        # lines of source/ and are checked by check_trace_tags.py only.
        counts["total"] += 1
        per_file[path] = per_file.get(path, 0) + 1
        maps = maps_for(path)
        if maps is None:
            counts["unchanged"] += 1
            out.append(m.group(0))
            continue
        old_rev, old, new, dmap, gmap = maps
        new_parts = []
        tag_ok = True
        tag_moved = False
        for a, b in parse_spec(m.group("spec")):
            if b > len(old):
                review.append((path, m, (a, b), "range beyond end of old file",
                               old_rev, None))
                new_parts.append(fmt_part(a, b))
                tag_ok = False
                continue
            status, na, nb, why = classify_part(a, b, dmap, gmap)
            if status == "ok":
                tag_moved |= (na != a)
                new_parts.append(fmt_part(na, nb))
            else:
                tag_ok = False
                new_parts.append(fmt_part(a, b))
                review.append((path, m, (a, b), why, old_rev,
                               (na, nb) if na else None))
        if tag_ok:
            if tag_moved:
                counts["remapped"] += 1
            else:
                counts["unchanged"] += 1
        else:
            counts["review"] += 1
        out.append(m.group(0)[:m.start("spec") - m.start()]
                   + ",".join(new_parts))
    out.append(text[pos:])
    new_text = "".join(out)

    lines = []
    lines.append("tags counted (without main: ones): %d (main: %d)"
                 % (counts["total"], counts["main"]))
    lines.append("  unchanged numbers : %d" % counts["unchanged"])
    lines.append("  renumbered auto   : %d" % counts["remapped"])
    lines.append("  to review manually: %d" % counts["review"])
    lines.append("")
    for path in sorted(per_file):
        lines.append("  %-40s %4d tags%s" % (
            path, per_file[path],
            "" if cache.get(path) is None else
            "  (changed since %s)" % cache[path][0]))
    lines.append("")
    lines.append("REVIEW LIST (tag part, doc line, reason, old code):")
    for path, m, (a, b), why, _old_rev, newhull in review:
        docline = text.count("\n", 0, m.start()) + 1
        lines.append("")
        lines.append("METHODS.md:%d  %s:%s  part %s  [%s]" % (
            docline, path, m.group("spec"), fmt_part(a, b), why))
        lines.append("  claim: ..." + context_of(text, m.start(), m.end()))
        old = cache[path][1]
        shown = list(range(a, min(b, len(old)) + 1))
        if len(shown) > 6:  # keep the report readable for long ranges
            shown = shown[:4] + [None] + shown[-1:]
        for n in shown:
            if n is None:
                lines.append("  ...")
            else:
                lines.append("  old %5d: %s" % (n, old[n - 1].strip()[:110]))
        if newhull:
            lines.append("  new hull: %d-%d" % newhull)
    report = "\n".join(lines)
    print(report)
    if args.report:
        Path(args.report).write_text(report + "\n", encoding="utf-8")
    if args.apply:
        current = (REPO / DOC).read_text(encoding="utf-8")
        if current != text and not args.force:
            print("\nrefusing to overwrite %s: it already differs from %s "
                  "(manual fixes would be lost); use --force to override"
                  % (DOC, args.doc_rev), file=sys.stderr)
            return 2
        (REPO / DOC).write_text(new_text, encoding="utf-8")
        print("\nwrote %s" % DOC)
    return 0


if __name__ == "__main__":
    sys.exit(main())
