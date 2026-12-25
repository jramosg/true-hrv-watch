#!/usr/bin/env python3
"""Check active user copy and Markdown docs against mechanical Unslop rules.

Uses Python 3 standard library only. Exits 0 when no unbaselined violations
exist and 1 with ``path:line:rule_id: excerpt`` diagnostics otherwise.
"""

from __future__ import annotations

import argparse
import ast
from collections import Counter
from dataclasses import dataclass
import html
import json
from pathlib import Path
import re
import sys
import xml.etree.ElementTree as ET

REPO_ROOT = Path(__file__).resolve().parent.parent
BASELINE_PATH = REPO_ROOT / "scripts" / "unslop_baseline.json"

# Active prose and user-copy scope for true-hrv-watch.
INCLUDE_GLOBS: tuple[str, ...] = (
    "README.md",
    "PRIVACY.md",
    "SECURITY.md",
    "docs/**/*.md",
    "store/STORE_LISTING_*.md",
    "resources*/strings/*.xml",
)

EXCLUDE_PARTS: frozenset[str] = frozenset(
    {
        ".git",
        "bin",
    }
)

EXCLUDE_NAMES: frozenset[str] = frozenset(
    {
        "CHANGELOG.md",
        "LICENSE",
    }
)

INCLUDE_LATEST_STORE = True

_WB_L = r"(?<![A-Za-z0-9_./-])"
_WB_R = r"(?![A-Za-z0-9_./-])"

RULES: tuple[tuple[str, re.Pattern[str]], ...] = (
    (
        "rule-7",
        re.compile(
            _WB_L
            + r"(?:additionally|crucial|delve[sd]?|delving|enhance[sd]?|enhancing|"
            + r"foster(?:s|ed|ing)?|landscape[s]?|pivotal|showcase[sd]?|showcasing|"
            + r"testament[s]?|underscore[sd]?|underscoring|vibrant)"
            + _WB_R,
            re.IGNORECASE,
        ),
    ),
    (
        "rule-8",
        re.compile(
            _WB_L
            + r"(?:serves?\s+as|served\s+as|serving\s+as|stands?\s+as|stood\s+as|"
            + r"standing\s+as|boasts?|boasted|boasting)"
            + _WB_R,
            re.IGNORECASE,
        ),
    ),
    (
        "rule-9",
        re.compile(
            _WB_L + r"not\s+(?:just|only)\b[^.!?\n]{1,120}\bbut\b",
            re.IGNORECASE,
        ),
    ),
    ("rule-13", re.compile(r"[\u2014\u2013]")),
    (
        "rule-18",
        re.compile(
            r"[\U0001F300-\U0001FAFF\u2600-\u26FF"
            r"\u2702-\u2705\u2708-\u270D\u2728\u274C\u274E\u2753-\u2755\u2757\u2764]"
        ),
    ),
    ("rule-19", re.compile(r"[\u2018\u2019\u201c\u201d]")),
    (
        "rule-23",
        re.compile(
            _WB_L
            + r"(?:in\s+order\s+to|it\s+is\s+important\s+to\s+note\s+that|"
            + r"it['\u2019]s\s+important\s+to\s+note\s+that|"
            + r"it\s+is\s+worth\s+noting\s+that|"
            + r"it['\u2019]s\s+worth\s+noting\s+that|"
            + r"needless\s+to\s+say|as\s+a\s+matter\s+of\s+fact)"
            + _WB_R,
            re.IGNORECASE,
        ),
    ),
    (
        "rule-26",
        re.compile(
            _WB_L
            + r"(?:substrate[s]?|wedge[s]?|vector[s]?|nexus|primitive[s]?|"
            + r"harness(?:es)?|surface[s]?|scaffolding|paradigm[s]?|"
            + r"ratchet[s]?|north\s+star|flywheel[s]?)"
            + _WB_R,
            re.IGNORECASE,
        ),
    ),
    (
        "rule-31",
        re.compile(
            _WB_L
            + r"(?:utiliz(?:e[sd]?|ing)|utilis(?:e[sd]?|ing)|leverag(?:e[sd]?|ing))"
            + _WB_R,
            re.IGNORECASE,
        ),
    ),
    (
        "rule-33",
        re.compile(r"[\u2190\u2192\u2194\u21D0\u21D2\u21D4\u2794\u279C\u27F5\u27F6]"),
    ),
)

# Narrow literal-technical exemptions so domain terms are not misflagged as AI slop.
_RULE_EXEMPTIONS: dict[str, tuple[re.Pattern[str], ...]] = {
    "rule-7": (
        re.compile(r"\bdigits,?\s+and\s+underscores\b", re.IGNORECASE),
        re.compile(r"\bunderscore\s+character\b", re.IGNORECASE),
    ),
    "rule-26": (
        re.compile(r"\b(?:test|spec)\s+vectors?\b", re.IGNORECASE),
        re.compile(r"\bvector\s+\d+\b", re.IGNORECASE),
        re.compile(r"\bvector\s+trend\b", re.IGNORECASE),
        re.compile(r"\b(?:simulator|test)\s+harness\b", re.IGNORECASE),
    ),
}

_IDENTIFIER_ONLY_RE = re.compile(r"^[a-z0-9_./:#-]+$")
_SEMVER_DIR_RE = re.compile(r"^(\d+)\.(\d+)\.(\d+)$")
_REGEX_PREV_KEYWORDS = frozenset(
    {
        "return",
        "case",
        "throw",
        "typeof",
        "void",
        "delete",
        "in",
        "instanceof",
        "of",
        "new",
        "yield",
        "await",
        "else",
        "do",
    }
)
_REGEX_PREV_CHARS = frozenset("([{,;:=!&|?+-*%^~<>")


@dataclass(frozen=True)
class Violation:
    path: str
    line: int
    rule: str
    excerpt: str

    def baseline_key(self) -> tuple[str, str, str]:
        return (self.path, self.rule, self.excerpt)


def _format_excerpt(text: str) -> str:
    collapsed = " ".join(text.strip().split())
    if len(collapsed) > 120:
        return collapsed[:117] + "..."
    return collapsed


def _strip_exemptions(rule_id: str, text: str) -> str:
    exemptions = _RULE_EXEMPTIONS.get(rule_id)
    if not exemptions:
        return text
    out = text
    for pat in exemptions:
        out = pat.sub("", out)
    return out


def _check_segment(
    text: str, rel_path: str, start_line: int, *, skip_identifier_only: bool = False
) -> list[Violation]:
    hits: list[Violation] = []
    for offset, raw_line in enumerate(text.splitlines()):
        stripped = raw_line.strip()
        if not stripped or stripped in ("\u2014", "\u2013"):
            continue
        if skip_identifier_only and _IDENTIFIER_ONLY_RE.fullmatch(stripped):
            continue
        line_no = start_line + offset
        excerpt = _format_excerpt(stripped)
        for rule_id, pattern in RULES:
            candidate = _strip_exemptions(rule_id, raw_line)
            if pattern.search(candidate):
                hits.append(Violation(rel_path, line_no, rule_id, excerpt))
    return hits


def _scan_markdown(path: Path, rel_path: str) -> list[Violation]:
    hits: list[Violation] = []
    in_fence = False
    fence_char = ""
    fence_len = 0
    for line_no, line in enumerate(
        path.read_text(encoding="utf-8", errors="replace").splitlines(), 1
    ):
        stripped = line.lstrip()
        fence_match = re.match(r"^(`{3,}|~{3,})", stripped)
        if fence_match:
            marker = fence_match.group(1)
            if not in_fence:
                in_fence = True
                fence_char = marker[0]
                fence_len = len(marker)
            elif marker[0] == fence_char and len(marker) >= fence_len:
                in_fence = False
            continue
        if in_fence:
            continue
        # Remove inline code spans and standalone empty-cell table dashes.
        cleaned = re.sub(r"`[^`]*`", "", line)
        cleaned = re.sub(r"\|\s*[\u2014\u2013]\s*(?=\|)", "| |", cleaned)
        hits.extend(_check_segment(cleaned, rel_path, line_no))
    return hits


def _scan_text(path: Path, rel_path: str) -> list[Violation]:
    text = path.read_text(encoding="utf-8", errors="replace")
    return _check_segment(text, rel_path, 1)


def _scan_xml(path: Path, rel_path: str) -> list[Violation]:
    raw = path.read_text(encoding="utf-8", errors="replace")
    # Validate XML structure while using regex offsets for exact line numbers.
    try:
        ET.fromstring(raw)
    except ET.ParseError:
        return []
    hits: list[Violation] = []
    # Strip XML comments while preserving newlines for line accuracy.
    no_comments = re.sub(
        r"<!--.*?-->",
        lambda m: "\n" * m.group(0).count("\n"),
        raw,
        flags=re.DOTALL,
    )
    for match in re.finditer(
        r"<string\b[^>]*>(.*?)</string>", no_comments, flags=re.DOTALL
    ):
        line_no = no_comments.count("\n", 0, match.start(1)) + 1
        content = html.unescape(match.group(1))
        hits.extend(_check_segment(content, rel_path, line_no))
    return hits


def _prev_allows_regex(text: str, pos: int) -> bool:
    j = pos - 1
    while j >= 0 and text[j] in " \t\r\n":
        j -= 1
    if j < 0:
        return True
    ch = text[j]
    if ch in _REGEX_PREV_CHARS:
        return True
    if ch.isalnum() or ch in ("_", "$"):
        end = j + 1
        while j >= 0 and (text[j].isalnum() or text[j] in ("_", "$")):
            j -= 1
        word = text[j + 1 : end]
        return word in _REGEX_PREV_KEYWORDS
    return False


def _scan_ts_source(text: str, rel_path: str, base_line: int = 1) -> list[Violation]:
    hits: list[Violation] = []
    n = len(text)
    i = 0
    line_no = base_line

    def scan_template(start_idx: int, start_ln: int) -> tuple[int, int]:
        idx = start_idx
        ln = start_ln
        chunk_start_ln = ln
        buf: list[str] = []

        def flush() -> None:
            if buf:
                hits.extend(
                    _check_segment(
                        "".join(buf),
                        rel_path,
                        chunk_start_ln,
                        skip_identifier_only=True,
                    )
                )
                buf.clear()

        while idx < n:
            ch = text[idx]
            if ch == "\\" and idx + 1 < n:
                nxt = text[idx + 1]
                buf.append(ch + nxt)
                if nxt == "\n":
                    ln += 1
                idx += 2
                continue
            if ch == "`":
                flush()
                return idx + 1, ln
            if ch == "$" and idx + 1 < n and text[idx + 1] == "{":
                flush()
                idx += 2
                idx, ln = scan_expr_block(idx, ln)
                chunk_start_ln = ln
                continue
            if ch == "\n":
                ln += 1
            buf.append(ch)
            idx += 1
        flush()
        return idx, ln

    def scan_expr_block(start_idx: int, start_ln: int) -> tuple[int, int]:
        idx = start_idx
        ln = start_ln
        depth = 1
        while idx < n and depth > 0:
            ch = text[idx]
            if ch == "\n":
                ln += 1
                idx += 1
            elif ch == "/" and idx + 1 < n and text[idx + 1] == "/":
                nl = text.find("\n", idx)
                idx = n if nl == -1 else nl
            elif ch == "/" and idx + 1 < n and text[idx + 1] == "*":
                end = text.find("*/", idx + 2)
                if end == -1:
                    return n, ln
                ln += text.count("\n", idx, end + 2)
                idx = end + 2
            elif ch in ("'", '"'):
                idx, ln = scan_quoted(idx, ln, ch)
            elif ch == "`":
                idx, ln = scan_template(idx + 1, ln)
            elif ch == "{":
                depth += 1
                idx += 1
            elif ch == "}":
                depth -= 1
                idx += 1
            else:
                idx += 1
        return idx, ln

    def scan_quoted(start_idx: int, start_ln: int, quote: str) -> tuple[int, int]:
        idx = start_idx + 1
        ln = start_ln
        buf: list[str] = []
        while idx < n:
            ch = text[idx]
            if ch == "\\" and idx + 1 < n:
                nxt = text[idx + 1]
                buf.append(ch + nxt)
                if nxt == "\n":
                    ln += 1
                idx += 2
                continue
            if ch == quote:
                idx += 1
                break
            if ch == "\n":
                ln += 1
            buf.append(ch)
            idx += 1
        hits.extend(
            _check_segment(
                "".join(buf), rel_path, start_ln, skip_identifier_only=True
            )
        )
        return idx, ln

    while i < n:
        ch = text[i]
        if ch == "\n":
            line_no += 1
            i += 1
        elif ch == "/" and i + 1 < n and text[i + 1] == "/":
            nl = text.find("\n", i)
            i = n if nl == -1 else nl
        elif ch == "/" and i + 1 < n and text[i + 1] == "*":
            end = text.find("*/", i + 2)
            if end == -1:
                break
            line_no += text.count("\n", i, end + 2)
            i = end + 2
        elif ch == "/" and _prev_allows_regex(text, i):
            # Skip regex literal /.../flags.
            j = i + 1
            in_class = False
            closed = False
            while j < n and text[j] != "\n":
                rc = text[j]
                if rc == "\\":
                    j += 2
                    continue
                if rc == "[":
                    in_class = True
                elif rc == "]":
                    in_class = False
                elif rc == "/" and not in_class:
                    j += 1
                    while j < n and text[j].isalpha():
                        j += 1
                    closed = True
                    break
                j += 1
            i = j if closed else i + 1
        elif ch in ("'", '"'):
            i, line_no = scan_quoted(i, line_no, ch)
        elif ch == "`":
            i, line_no = scan_template(i + 1, line_no)
        else:
            i += 1
    return hits


def _scan_ts(path: Path, rel_path: str) -> list[Violation]:
    text = path.read_text(encoding="utf-8", errors="replace")
    return _scan_ts_source(text, rel_path, 1)


def _scan_astro(path: Path, rel_path: str) -> list[Violation]:
    text = path.read_text(encoding="utf-8", errors="replace")
    hits: list[Violation] = []
    body = text
    body_start_line = 1
    fm = re.match(r"^---\r?\n(.*?)\r?\n---\r?\n?", text, flags=re.DOTALL)
    if fm:
        hits.extend(_scan_ts_source(fm.group(1), rel_path, 2))
        body_start_line = text.count("\n", 0, fm.end()) + 1
        body = text[fm.end() :]

    cleaned = re.sub(
        r"<(style|script)\b[^>]*>.*?</\1>",
        lambda m: "\n" * m.group(0).count("\n"),
        body,
        flags=re.DOTALL | re.IGNORECASE,
    )
    cleaned = re.sub(
        r"<!--.*?-->",
        lambda m: "\n" * m.group(0).count("\n"),
        cleaned,
        flags=re.DOTALL,
    )
    cleaned = re.sub(
        r"<[^>]+>",
        lambda m: "\n" * m.group(0).count("\n"),
        cleaned,
    )
    for offset, line in enumerate(cleaned.splitlines()):
        stripped = line.strip()
        if not stripped or re.fullmatch(r"\{[^{}]+\}", stripped):
            continue
        hits.extend(
            _check_segment(
                html.unescape(line),
                rel_path,
                body_start_line + offset,
                skip_identifier_only=True,
            )
        )
    return hits


def _docstring_node_ids(tree: ast.AST) -> set[int]:
    ids: set[int] = set()
    for node in ast.walk(tree):
        if isinstance(
            node, (ast.Module, ast.ClassDef, ast.FunctionDef, ast.AsyncFunctionDef)
        ):
            if (
                node.body
                and isinstance(node.body[0], ast.Expr)
                and isinstance(node.body[0].value, ast.Constant)
                and isinstance(node.body[0].value.value, str)
            ):
                ids.add(id(node.body[0].value))
    return ids


def _scan_python(path: Path, rel_path: str) -> list[Violation]:
    src = path.read_text(encoding="utf-8", errors="replace")
    try:
        tree = ast.parse(src)
    except SyntaxError:
        return []
    doc_ids = _docstring_node_ids(tree)
    hits: list[Violation] = []
    for node in ast.walk(tree):
        if (
            isinstance(node, ast.Constant)
            and isinstance(node.value, str)
            and id(node) not in doc_ids
        ):
            hits.extend(
                _check_segment(
                    node.value,
                    rel_path,
                    getattr(node, "lineno", 1),
                    skip_identifier_only=True,
                )
            )
    return hits


def _strip_html(text: str) -> str:
    cleaned = re.sub(r"<style[^>]*>.*?</style>", " ", text, flags=re.DOTALL | re.I)
    cleaned = re.sub(r"<!--.*?-->", " ", cleaned, flags=re.DOTALL)
    cleaned = re.sub(r"<[^>]+>", " ", cleaned)
    return html.unescape(cleaned)


def _scan_json(path: Path, rel_path: str) -> list[Violation]:
    raw = path.read_text(encoding="utf-8", errors="replace")
    try:
        json.loads(raw)
    except json.JSONDecodeError:
        return []
    hits: list[Violation] = []
    # Tokenize JSON strings with line numbers and skip object keys (followed by ':').
    for match in re.finditer(r'"((?:\\.|[^"\\])*)"(\s*:)?', raw):
        if match.group(2) is not None:
            continue
        line_no = raw.count("\n", 0, match.start()) + 1
        try:
            value = json.loads(f'"{match.group(1)}"')
        except json.JSONDecodeError:
            continue
        if not isinstance(value, str):
            continue
        text = _strip_html(value) if "<" in value and ">" in value else value
        hits.extend(
            _check_segment(text, rel_path, line_no, skip_identifier_only=True)
        )
    return hits


def _latest_store_files() -> list[Path]:
    store_dir = REPO_ROOT / "store"
    if not store_dir.is_dir():
        return []
    versioned: list[tuple[tuple[int, int, int], Path]] = []
    for child in store_dir.iterdir():
        if not child.is_dir():
            continue
        m = _SEMVER_DIR_RE.match(child.name)
        if m:
            ver = (int(m.group(1)), int(m.group(2)), int(m.group(3)))
            versioned.append((ver, child))
    files: list[Path] = []
    if versioned:
        _, latest_dir = max(versioned, key=lambda item: item[0])
        files.extend(sorted(latest_dir.glob("*.txt")))
    unreleased = store_dir / "unreleased"
    if unreleased.is_dir():
        files.extend(sorted(unreleased.glob("*.txt")))
    return files


def _is_excluded(path: Path) -> bool:
    if path.name in EXCLUDE_NAMES or ".test." in path.name:
        return True
    return any(part in EXCLUDE_PARTS for part in path.parts)


def discover_files(explicit: list[str]) -> list[Path]:
    if explicit:
        out: list[Path] = []
        for item in explicit:
            p = Path(item)
            if not p.is_absolute():
                p = REPO_ROOT / p
            if p.is_file():
                out.append(p.resolve())
        return sorted(set(out))

    found: set[Path] = set()
    for pattern in INCLUDE_GLOBS:
        for p in REPO_ROOT.glob(pattern):
            if p.is_file() and not _is_excluded(p):
                found.add(p.resolve())
    if INCLUDE_LATEST_STORE:
        for p in _latest_store_files():
            if p.is_file() and not _is_excluded(p):
                found.add(p.resolve())
    return sorted(found)


def scan_file(path: Path) -> list[Violation]:
    try:
        rel_path = path.resolve().relative_to(REPO_ROOT).as_posix()
    except ValueError:
        rel_path = path.as_posix()
    suffix = path.suffix.lower()
    if suffix == ".md":
        return _scan_markdown(path, rel_path)
    if suffix == ".txt":
        return _scan_text(path, rel_path)
    if suffix == ".xml":
        return _scan_xml(path, rel_path)
    if suffix in (".ts", ".tsx", ".js", ".mjs"):
        return _scan_ts(path, rel_path)
    if suffix == ".astro":
        return _scan_astro(path, rel_path)
    if suffix == ".py":
        return _scan_python(path, rel_path)
    if suffix == ".json":
        return _scan_json(path, rel_path)
    return []


def load_baseline() -> Counter[tuple[str, str, str]]:
    if not BASELINE_PATH.is_file():
        return Counter()
    data = json.loads(BASELINE_PATH.read_text(encoding="utf-8"))
    counts: Counter[tuple[str, str, str]] = Counter()
    for entry in data:
        key = (entry["path"], entry["rule"], entry["excerpt"])
        counts[key] += int(entry.get("count", 1))
    return counts


def write_baseline(violations: list[Violation]) -> None:
    counts = Counter(v.baseline_key() for v in violations)
    if not counts:
        if BASELINE_PATH.exists():
            BASELINE_PATH.unlink()
        return
    entries = [
        {"path": path, "rule": rule, "excerpt": excerpt, "count": count}
        for (path, rule, excerpt), count in sorted(counts.items())
    ]
    BASELINE_PATH.write_text(
        json.dumps(entries, indent=2, ensure_ascii=False) + "\n",
        encoding="utf-8",
    )


def filter_baseline(
    violations: list[Violation], baseline: Counter[tuple[str, str, str]]
) -> tuple[list[Violation], int]:
    remaining = Counter(baseline)
    unbaselined: list[Violation] = []
    skipped = 0
    for v in violations:
        key = v.baseline_key()
        if remaining[key] > 0:
            remaining[key] -= 1
            skipped += 1
        else:
            unbaselined.append(v)
    return unbaselined, skipped


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Check active user copy and docs against mechanical Unslop rules."
    )
    parser.add_argument(
        "paths",
        nargs="*",
        help="Optional file paths to scan instead of the repository default scope.",
    )
    parser.add_argument(
        "--no-baseline",
        action="store_true",
        help="Report all violations, including entries recorded in scripts/unslop_baseline.json.",
    )
    parser.add_argument(
        "--update-baseline",
        action="store_true",
        help="Rewrite scripts/unslop_baseline.json from the current scan results.",
    )
    args = parser.parse_args(argv)

    files = discover_files(args.paths)
    violations: list[Violation] = []
    for path in files:
        violations.extend(scan_file(path))
    violations.sort(key=lambda v: (v.path, v.line, v.rule, v.excerpt))

    if args.update_baseline:
        write_baseline(violations)
        print(
            f"Updated {BASELINE_PATH.relative_to(REPO_ROOT).as_posix()} "
            f"with {len(violations)} item(s) across {len(files)} file(s)."
        )
        return 0

    if args.no_baseline or args.paths:
        active, skipped = violations, 0
    else:
        active, skipped = filter_baseline(violations, load_baseline())

    for v in active:
        print(f"{v.path}:{v.line}:{v.rule}: {v.excerpt}")

    if active:
        return 1
    if skipped:
        print(
            f"Unslop check passed ({len(files)} files checked, "
            f"{skipped} baselined legacy item(s))."
        )
    else:
        print(f"Unslop check passed ({len(files)} files checked).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
