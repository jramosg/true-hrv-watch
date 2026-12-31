#!/usr/bin/env python3
"""Set the app version in every file that declares it, and build portal bundles.

    python3 scripts/set_version.py 1.1.1
    python3 scripts/set_version.py --rebuild-portal [1.1.0]

The files and the exact text each one must contain are listed once, in
`release_files()`; tests/verify_project.py checks the same list, so the two can
not drift apart. Each release keeps its own `store/<version>/` folder
(`description_{en,es}.txt`, `whats_new_{en,es}.txt`, `PASTE_IN_PORTAL.txt`) so
historical release notes are preserved cleanly. Mentions of the old version that
are not part of that list (prose such as "v1.1.0 or later") are printed so
they can be reviewed by hand.
"""
from datetime import date
import os
import re
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MANIFEST = "manifest.xml"
PORTAL_CHAR_LIMIT = 4000
APP_NAME_EN = "TrueHRV: HRV, Readiness & Recovery"
APP_NAME_ES = "TrueHRV: HRV, VFC y Recuperación"
UNICODE_ARROW_RE = re.compile(r"[\u2190-\u21ff\u27f0-\u27ff\u2900-\u297f]")
FORBIDDEN_PROSE_CHARS = (
    ("\u2014", "em dash"),
    ("\u2013", "en dash"),
    ("\u00ab", "left guillemet"),
    ("\u00bb", "right guillemet"),
    ("\u201c", "left double curly quote"),
    ("\u201d", "right double curly quote"),
    ("\u2018", "left single curly quote"),
    ("\u2019", "right single curly quote"),
)


def release_files(v):
    """(path, text that must be in the file) for a given version."""
    return (
        ("store/STORE_LISTING_EN.md", f"Version: {v} ·"),
        ("store/STORE_LISTING_EN.md", f"## What's New in v{v}"),
        ("store/STORE_LISTING_ES.md", f"Versión: {v} ·"),
        ("store/STORE_LISTING_ES.md", f"## Novedades de la v{v}"),
        (f"store/{v}/whats_new_en.txt", f"What's new in {v}"),
        (f"store/{v}/whats_new_es.txt", f"Novedades de la {v}"),
        (f"store/{v}/description_en.txt", "TrueHRV"),
        (f"store/{v}/description_es.txt", "TrueHRV"),
        (f"store/{v}/PASTE_IN_PORTAL.txt", f"TrueHRV {v}:"),
        ("PRIVACY.md", f"**App version / Versión:** {v}"),
        ("docs/index.html", f"Garmin Connect IQ · v{v}"),
        ("docs/index.html", f"App version {v}"),
        ("docs/index.html", f"Versión de la app {v}"),
        ("docs/USER_GUIDE.md", f"# TrueHRV v{v} "),
        ("CHANGELOG.md", f"## [{v}] - "),
    )


def portal_text_files(v):
    """Plain-text Connect IQ Portal fields checked for length, angle brackets, and prose punctuation."""
    return (
        f"store/{v}/description_en.txt",
        f"store/{v}/description_es.txt",
        f"store/{v}/whats_new_en.txt",
        f"store/{v}/whats_new_es.txt",
    )


def active_doc_files(v):
    """Active documentation, store listing, and landing page files checked for dashes, Unicode arrows, guillemets, and curly quotes."""
    return (
        "README.md",
        "PRIVACY.md",
        "docs/index.html",
        "docs/USER_GUIDE.md",
        "docs/METHODS.md",
        "docs/RESEARCH.md",
        "docs/VALIDATION.md",
        "docs/ARCHITECTURE.md",
        "store/STORE_LISTING_EN.md",
        "store/STORE_LISTING_ES.md",
        f"store/{v}/PASTE_IN_PORTAL.txt",
    )


def find_forbidden_prose_chars(text):
    """Return a list of (line_no, char, label) for em dashes, en dashes, Unicode arrows, guillemets, or curly quotes."""
    hits = []
    for line_no, line in enumerate(text.splitlines(), 1):
        for ch, desc in FORBIDDEN_PROSE_CHARS:
            if ch in line:
                hits.append((line_no, ch, desc))
        for m in UNICODE_ARROW_RE.finditer(line):
            hits.append((line_no, m.group(0), "Unicode arrow"))
    return hits


def read(rel):
    with open(os.path.join(ROOT, rel), encoding="utf-8") as f:
        return f.read()


def write(rel, text):
    full = os.path.join(ROOT, rel)
    os.makedirs(os.path.dirname(full), exist_ok=True)
    with open(full, "w", encoding="utf-8") as f:
        f.write(text)


def current_version():
    m = re.search(r'<iq:application[^>]*\sversion="([^"]+)"', read(MANIFEST))
    return m.group(1) if m else None


def validate_portal_field(label, text):
    if not text.strip():
        raise ValueError(f"{label} is empty")
    if "<" in text or ">" in text:
        raise ValueError(f"{label} contains angle brackets (< or >), rejected by Connect IQ Portal")
    if len(text) > PORTAL_CHAR_LIMIT:
        raise ValueError(f"{label} exceeds {PORTAL_CHAR_LIMIT} chars ({len(text)})")
    hits = find_forbidden_prose_chars(text)
    if hits:
        line_no, ch, desc = hits[0]
        raise ValueError(
            f"{label}:{line_no} contains forbidden {desc} ({ch!r}); use plain ASCII punctuation or words"
        )


def store_versions():
    """Return numeric store versions, oldest first."""
    store_dir = os.path.join(ROOT, "store")
    return sorted(
        (name for name in os.listdir(store_dir)
         if re.fullmatch(r"\d+\.\d+\.\d+", name)),
        key=lambda name: tuple(int(part) for part in name.split(".")),
    )


def previous_store_version(v):
    """Return the preceding numeric store version, if one exists."""
    versions = store_versions()
    index = versions.index(v)
    return versions[index - 1] if index else None


def previous_portal_field(v, field):
    """Read the most recent explicit field value from an earlier bundle."""
    versions = store_versions()
    index = versions.index(v)
    pattern = re.compile(
        rf"##### {re.escape(field)} \(\d+ chars\) #####\n\n"
        rf"(.*?)(?=\n\n#####)",
        re.DOTALL,
    )
    for previous in reversed(versions[:index]):
        paste_path = f"store/{previous}/PASTE_IN_PORTAL.txt"
        if not os.path.exists(os.path.join(ROOT, paste_path)):
            continue
        match = pattern.search(read(paste_path))
        if match:
            return match.group(1).strip()
    return None


def build_paste_in_portal(v):
    """Assemble `store/<v>/PASTE_IN_PORTAL.txt` from localized text files."""
    desc_en = read(f"store/{v}/description_en.txt").strip()
    desc_es = read(f"store/{v}/description_es.txt").strip()
    new_en = read(f"store/{v}/whats_new_en.txt").strip()
    new_es = read(f"store/{v}/whats_new_es.txt").strip()

    previous = previous_store_version(v)
    sections = []
    previous_name_en = previous_portal_field(v, "APP NAME (English)")
    previous_name_es = previous_portal_field(v, "APP NAME (Spanish)")
    if previous is None:
        previous_desc_en = previous_desc_es = None
    else:
        previous_desc_en = read(
            f"store/{previous}/description_en.txt").strip()
        previous_desc_es = read(
            f"store/{previous}/description_es.txt").strip()

    if previous_name_en is None or APP_NAME_EN != previous_name_en:
        sections.append(("APP NAME (English)", APP_NAME_EN))
    if previous_name_es is None or APP_NAME_ES != previous_name_es:
        sections.append(("APP NAME (Spanish)", APP_NAME_ES))
    if previous_desc_en is None or desc_en != previous_desc_en:
        sections.append(("DESCRIPTION (English)", desc_en))
    if previous_desc_es is None or desc_es != previous_desc_es:
        sections.append(("DESCRIPTION (Spanish)", desc_es))
    sections.extend([
        ("WHAT'S NEW (English)", new_en),
        ("WHAT'S NEW (Spanish)", new_es),
    ])

    for label, text in sections:
        validate_portal_field(label, text)

    bundle = (
        f"TrueHRV {v}: texts for the Connect IQ portal.\n"
        "Copy what is between two ##### lines, without the ##### lines.\n"
        "APP NAME and DESCRIPTION appear only when changed from the previous version.\n"
        "Plain text, no angle brackets (the portal rejects them).\n"
        f"Limit: {PORTAL_CHAR_LIMIT} characters per field.\n\n\n"
    )
    bundle += "\n\n".join(
        f"##### {label} ({len(text)} chars) #####\n\n{text}"
        for label, text in sections
    )
    bundle += "\n\n##### END #####\n"
    out_rel = f"store/{v}/PASTE_IN_PORTAL.txt"
    write(out_rel, bundle)
    return {
        "description_en": len(desc_en),
        "description_es": len(desc_es),
        "whats_new_en": len(new_en),
        "whats_new_es": len(new_es),
        "path": out_rel,
    }


def _copy_store_folder(old, new):
    old_dir = os.path.join(ROOT, "store", old)
    new_dir = os.path.join(ROOT, "store", new)
    if not os.path.isdir(old_dir) or old == new:
        return
    os.makedirs(new_dir, exist_ok=True)
    for fn in sorted(os.listdir(old_dir)):
        src = os.path.join(old_dir, fn)
        dst = os.path.join(new_dir, fn)
        if os.path.isfile(src) and not os.path.exists(dst):
            shutil.copy2(src, dst)


def main(argv):
    if len(argv) >= 2 and argv[1] == "--rebuild-portal":
        if len(argv) == 3:
            ver = argv[2]
        elif len(argv) == 2:
            ver = current_version()
        else:
            print(__doc__)
            return 2
        if not ver:
            print("manifest.xml has no application version")
            return 1
        stats = build_paste_in_portal(ver)
        print(
            f"Rebuilt {stats['path']} (desc EN={stats['description_en']}, "
            f"desc ES={stats['description_es']}, whats_new EN={stats['whats_new_en']}, "
            f"whats_new ES={stats['whats_new_es']})"
        )
        return 0

    if len(argv) != 2 or not re.fullmatch(r"\d+\.\d+\.\d+", argv[1]):
        print(__doc__)
        return 2
    new, old = argv[1], current_version()
    if old is None:
        print("manifest.xml has no application version")
        return 1
    if old == new:
        print(f"already at {new}")
        return 0

    # Preserve store/<old>/ history and seed store/<new>/ from it.
    _copy_store_folder(old, new)

    seen_files = set()
    for (o_path, o_text), (n_path, n_text) in zip(
        release_files(old), release_files(new)
    ):
        if n_path == "CHANGELOG.md":
            # Keep previous CHANGELOG heading intact; prepend a new section instead.
            changelog = read("CHANGELOG.md")
            if f"## [{new}] - " not in changelog:
                stub = f"## [Unreleased]\n\n## [{new}] - {date.today().isoformat()}\n\n"
                if "## [Unreleased]" in changelog:
                    write("CHANGELOG.md", changelog.replace("## [Unreleased]", stub.rstrip(), 1))
                else:
                    write("CHANGELOG.md", stub + changelog)
            continue
        if n_path.endswith("PASTE_IN_PORTAL.txt"):
            continue
        full = os.path.join(ROOT, n_path)
        if os.path.exists(full):
            text = read(n_path)
            if o_text in text:
                write(n_path, text.replace(o_text, n_text))
                seen_files.add(n_path)

    # Also update inline mentions of the old version inside the newly copied store/<new>/*.txt
    for rel in portal_text_files(new):
        full = os.path.join(ROOT, rel)
        if os.path.exists(full):
            text = read(rel).replace(f"v{old}", f"v{new}")
            write(rel, text)

    if os.path.exists(os.path.join(ROOT, f"store/{new}/description_en.txt")):
        build_paste_in_portal(new)

    write(
        MANIFEST,
        re.sub(
            r'(<iq:application[^>]*\sversion=")[^"]+"',
            lambda m: m.group(1) + new + '"',
            read(MANIFEST),
            count=1,
        ),
    )
    print(f"version {old} -> {new}. Other mentions of {old} to review by hand:")
    out = subprocess.run(
        [
            "git",
            "grep",
            "-n",
            "-F",
            old,
            "--",
            ".",
            ":!docs/BETA_HISTORY.md",
            ":!research",
            ":!docs/METHODS.md",
            ":!CHANGELOG.md",
            f":!store/{old}",
        ],
        cwd=ROOT,
        capture_output=True,
        text=True,
    ).stdout.strip()
    print(out or "  none")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
