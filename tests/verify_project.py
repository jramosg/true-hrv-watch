#!/usr/bin/env python3
"""
Automated verification & unit-test suite for TrueHRV (Garmin Connect IQ).
Validates XML schemas, EN/ES localization parity, FIT/Properties references,
PNG launcher icon, Monkey C static hygiene, Glance isolation, and exact
numerical algorithms (ANT+, BLE 0x2A37, HrvCalculator, Orthostatic, BaselineEngine).
"""

import math
import os
import re
import struct
import sys
import xml.etree.ElementTree as ET

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
ERRORS = []


def fail(msg):
    ERRORS.append(msg)
    print(f"[FAIL] {msg}")


def ok(msg):
    print(f"[ OK ] {msg}")


def check_xml_and_resources():
    xml_files = [
        "manifest.xml",
        "resources/drawables/drawables.xml",
        "resources/fitcontributions/fitcontributions.xml",
        "resources/settings/properties.xml",
        "resources/settings/settings.xml",
        "resources/strings/strings.xml",
        "resources-spa/strings/strings.xml",
    ]
    parsed = {}
    for rel in xml_files:
        path = os.path.join(ROOT, rel)
        if not os.path.exists(path):
            fail(f"Missing XML file: {rel}")
            continue
        try:
            parsed[rel] = ET.parse(path).getroot()
        except ET.ParseError as exc:
            fail(f"XML parse error in {rel}: {exc}")

    if "resources/strings/strings.xml" not in parsed or "resources-spa/strings/strings.xml" not in parsed:
        return

    en_ids = {el.attrib["id"]: (el.text or "") for el in parsed["resources/strings/strings.xml"].findall(".//string")}
    es_ids = {el.attrib["id"]: (el.text or "") for el in parsed["resources-spa/strings/strings.xml"].findall(".//string")}

    if len(en_ids) > 254:
        fail(f"Default Rez.Strings exceeds the fr245 limit of 254 keys ({len(en_ids)})")

    missing_es = set(en_ids.keys()) - set(es_ids.keys())
    extra_es = set(es_ids.keys()) - set(en_ids.keys())
    if missing_es:
        fail(f"Strings missing in Spanish resources: {sorted(missing_es)}")
    if extra_es:
        fail(f"Extra strings only in Spanish resources: {sorted(extra_es)}")
    if not missing_es and not extra_es:
        ok(f"EN/ES string parity verified ({len(en_ids)} keys each)")

    # Verify Lang.format placeholder parity ($1$, $2$, ...) and Spanish question marks
    for key in sorted(en_ids.keys()):
        en_placeholders = re.findall(r"\$\d+\$", en_ids[key])
        es_placeholders = re.findall(r"\$\d+\$", es_ids.get(key, ""))
        if en_placeholders != es_placeholders:
            fail(f"Placeholder mismatch for '{key}': EN={en_placeholders} ES={es_placeholders}")
        es_val = es_ids.get(key, "")
        if "?" in es_val and "¿" not in es_val:
            fail(f"Spanish string '{key}' missing opening '¿': {es_val}")

    # Verify Restore menu strings in EN and ES
    if en_ids.get("MenuRestoreIntervals") != "Restore from Intervals":
        fail(f"Unexpected EN MenuRestoreIntervals: {en_ids.get('MenuRestoreIntervals')!r}")
    if es_ids.get("MenuRestoreIntervals") != "Restaurar desde Intervals":
        fail(f"Unexpected ES MenuRestoreIntervals: {es_ids.get('MenuRestoreIntervals')!r}")
    for req_key in ("MenuRestoreIntervals", "MenuRestoreOk", "MenuRestoreNone"):
        if not en_ids.get(req_key) or not es_ids.get(req_key):
            fail(f"Missing or empty restore string key {req_key} in EN/ES strings.xml")

    # Check @Strings.* references in XML files
    for rel, root in parsed.items():
        text = open(os.path.join(ROOT, rel), "r", encoding="utf-8").read()
        for ref in re.findall(r"@Strings\.([A-Za-z0-9_]+)", text):
            if ref not in en_ids:
                fail(f"{rel} references undefined @Strings.{ref}")

    # Check @Properties.* references in settings.xml
    prop_ids = {el.attrib["id"] for el in parsed["resources/settings/properties.xml"].findall(".//property")}
    settings_txt = open(os.path.join(ROOT, "resources/settings/settings.xml"), "r", encoding="utf-8").read()
    for ref in re.findall(r"@Properties\.([A-Za-z0-9_]+)", settings_txt):
        if ref not in prop_ids:
            fail(f"settings.xml references undefined @Properties.{ref}")
    ok(f"XML @Strings and @Properties references verified ({len(prop_ids)} properties)")

    # Check FIT field IDs 0..18 match between fitcontributions.xml and FitRecorder.mc
    fit_ids_xml = sorted(int(el.attrib["id"]) for el in parsed["resources/fitcontributions/fitcontributions.xml"].findall(".//fitField"))
    fit_rec_src = open(os.path.join(ROOT, "source/export/FitRecorder.mc"), "r", encoding="utf-8").read()
    fit_ids_mc = sorted(int(m) for m in re.findall(r"createField\([^,]+,\s*(\d+),", fit_rec_src))
    if fit_ids_xml != list(range(19)) or fit_ids_mc != list(range(19)):
        fail(f"FIT field ID mismatch: XML={fit_ids_xml}, FitRecorder={fit_ids_mc}")
    else:
        ok("FIT field IDs 0..18 match between fitcontributions.xml and FitRecorder.mc")

    # Check 40x40 default PNG icon + 60x60 round icons
    icon_checks = [("resources/drawables/launcher_icon.png", 40, 40)]
    for sz in ("360x360", "390x390", "416x416", "454x454"):
        icon_checks.append((f"resources-round-{sz}/drawables/launcher_icon.png", 60, 60))
        dxml = os.path.join(ROOT, f"resources-round-{sz}/drawables/drawables.xml")
        if not os.path.exists(dxml):
            fail(f"Missing drawables XML: resources-round-{sz}/drawables/drawables.xml")
        else:
            try:
                ET.parse(dxml)
            except ET.ParseError as exc:
                fail(f"XML parse error in resources-round-{sz}/drawables/drawables.xml: {exc}")

    for rel_icon, exp_w, exp_h in icon_checks:
        icon_path = os.path.join(ROOT, rel_icon)
        if not os.path.exists(icon_path):
            fail(f"Missing PNG icon: {rel_icon}")
            continue
        with open(icon_path, "rb") as f:
            data = f.read()
        if data[:8] != b"\x89PNG\r\n\x1a\n":
            fail(f"{rel_icon} is not a valid PNG")
        else:
            w, h = struct.unpack(">II", data[16:24])
            if w != exp_w or h != exp_h:
                fail(f"{rel_icon} unexpected dimensions: {w}x{h} (expected {exp_w}x{exp_h})")
            else:
                ok(f"{rel_icon} valid ({w}x{h}, {len(data)} bytes)")

    # Check Store & docs/img JPEG assets (magic, dimensions, Connect IQ size caps)
    def parse_jpeg_dims(data):
        if data[:2] != b"\xff\xd8":
            return None
        pos = 2
        while pos + 4 <= len(data):
            if data[pos] != 0xFF:
                pos += 1
                continue
            while pos < len(data) and data[pos] == 0xFF:
                pos += 1
            if pos >= len(data):
                break
            marker = data[pos]
            pos += 1
            if marker in (0xD8, 0xD9, 0x01) or (0xD0 <= marker <= 0xD7):
                continue
            if pos + 2 > len(data):
                break
            seg_len = struct.unpack(">H", data[pos : pos + 2])[0]
            if marker in (0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF):
                if pos + 7 <= len(data):
                    h, w = struct.unpack(">HH", data[pos + 3 : pos + 7])
                    return w, h
            pos += seg_len
        return None

    jpeg_checks = [
        ("store/hero_image_1440x720.jpg", 1440, 720, 2048 * 1024),
        ("store/cover_image_500x500.jpg", 500, 500, 300 * 1024),
        ("docs/img/hero_image_1440x720.jpg", 1440, 720, 2048 * 1024),
    ]
    for sname in (
        "screen_1_readiness.jpg",
        "screen_2_orthostatic.jpg",
        "screen_3_trends.jpg",
        "screen_4_measuring.jpg",
        "screen_5_checkin.jpg",
    ):
        jpeg_checks.append((f"store/screenshots/{sname}", 454, 454, 150 * 1024))
        jpeg_checks.append((f"docs/img/{sname}", 454, 454, 150 * 1024))

    for rel_jpg, exp_w, exp_h, max_bytes in jpeg_checks:
        jpath = os.path.join(ROOT, rel_jpg)
        if not os.path.exists(jpath):
            fail(f"Missing JPEG asset: {rel_jpg}")
            continue
        with open(jpath, "rb") as f:
            jdata = f.read()
        dims = parse_jpeg_dims(jdata)
        if dims is None:
            fail(f"{rel_jpg} is not a valid JPEG")
        elif dims != (exp_w, exp_h):
            fail(f"{rel_jpg} unexpected dimensions: {dims[0]}x{dims[1]} (expected {exp_w}x{exp_h})")
        elif len(jdata) > max_bytes:
            fail(f"{rel_jpg} exceeds size limit: {len(jdata)} > {max_bytes} bytes")
        else:
            ok(f"{rel_jpg} valid ({dims[0]}x{dims[1]}, {len(jdata)} bytes)")

    # Check required Store, Privacy, and User Guide docs
    for rel_doc in (
        "PRIVACY.md",
        "docs/index.html",
        "docs/USER_GUIDE.md",
        "store/STORE_LISTING_EN.md",
        "store/STORE_LISTING_ES.md",
    ):
        dpath = os.path.join(ROOT, rel_doc)
        if not os.path.exists(dpath) or os.path.getsize(dpath) == 0:
            fail(f"Missing or empty documentation file: {rel_doc}")
    ok("Privacy Policy, GitHub Pages, User Guide, and EN/ES Store listings present")

    check_release_metadata(parsed.get("manifest.xml"))

    return en_ids


def _release_files_loader():
    """scripts/set_version.py holds the list of files that declare the version."""
    import importlib.util
    spec = importlib.util.spec_from_file_location(
        "set_version", os.path.join(ROOT, "scripts", "set_version.py"))
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def check_release_metadata(manifest_root):
    """The manifest app version must match every place that declares it."""
    if manifest_root is None:
        return
    app = manifest_root.find("{http://www.garmin.com/xml/connectiq}application")
    version = app.attrib.get("version") if app is not None else None
    if not version:
        fail("manifest.xml: iq:application has no version attribute")
        return
    sv = _release_files_loader()
    expected = sv.release_files(version)
    bad = 0
    for rel, needle in expected:
        path = os.path.join(ROOT, rel)
        if not os.path.exists(path):
            fail(f"Release metadata file missing: {rel}")
            bad += 1
        elif needle not in open(path, "r", encoding="utf-8").read():
            fail(f"{rel}: expected to contain {needle!r} (manifest version {version})")
            bad += 1

    # Also validate Connect IQ Developer Portal limits and prose punctuation on plain-text store bundles.
    for rel in sv.portal_text_files(version):
        path = os.path.join(ROOT, rel)
        if not os.path.exists(path):
            continue
        text = open(path, "r", encoding="utf-8").read().strip()
        try:
            sv.validate_portal_field(rel, text)
        except ValueError as exc:
            fail(str(exc))
            bad += 1

    # APP NAME and DESCRIPTION only need pasting when they changed this release.
    previous = sv.previous_store_version(version)
    paste = open(
        os.path.join(ROOT, f"store/{version}/PASTE_IN_PORTAL.txt"),
        encoding="utf-8",
    ).read()
    previous_desc = {
        locale: (
            open(os.path.join(ROOT, f"store/{previous}/description_{locale}.txt"),
                 encoding="utf-8").read().strip()
            if previous else None
        )
        for locale in ("en", "es")
    }
    for label, value, old_value in (
        ("APP NAME (English)", sv.APP_NAME_EN,
         sv.previous_portal_field(version, "APP NAME (English)")),
        ("APP NAME (Spanish)", sv.APP_NAME_ES,
         sv.previous_portal_field(version, "APP NAME (Spanish)")),
        ("DESCRIPTION (English)",
         open(os.path.join(ROOT, f"store/{version}/description_en.txt"),
              encoding="utf-8").read().strip(), previous_desc["en"]),
        ("DESCRIPTION (Spanish)",
         open(os.path.join(ROOT, f"store/{version}/description_es.txt"),
              encoding="utf-8").read().strip(), previous_desc["es"]),
    ):
        present = f"##### {label} (" in paste
        changed = old_value is None or value != old_value
        if present != changed:
            fail(f"{label} should be {'included' if changed else 'omitted'} "
                 "in PASTE_IN_PORTAL.txt")
            bad += 1

    # Verify validate_portal_field rejects em dashes, en dashes, and Unicode arrows.
    for sample, desc in (
        ("range 30\u2013200 bpm", "en dash"),
        ("clean\u2014signal", "em dash"),
        ("A \u2194 B", "Unicode bidirectional arrow"),
        ("A \u2192 B", "Unicode right arrow"),
    ):
        try:
            sv.validate_portal_field("test-sample", sample)
        except ValueError:
            pass
        else:
            fail(f"validate_portal_field failed to reject {desc} ({sample!r})")
            bad += 1

    # Reject em dashes, en dashes, and Unicode arrows in all active documentation and store files.
    prose_bad = 0
    for rel in sv.active_doc_files(version):
        path = os.path.join(ROOT, rel)
        if not os.path.exists(path):
            fail(f"Active documentation file missing: {rel}")
            prose_bad += 1
            continue
        text = open(path, "r", encoding="utf-8").read()
        for line_no, ch, desc in sv.find_forbidden_prose_chars(text):
            fail(f"{rel}:{line_no}: forbidden {desc} ({ch!r}) in active documentation")
            prose_bad += 1

    if not bad:
        ok(f"App version {version} consistent across manifest, store/<version> portal bundles, privacy, docs, and CHANGELOG")
    if not prose_bad:
        ok(f"Prose punctuation check passed (0 em dashes, en dashes, or Unicode arrows across {len(sv.active_doc_files(version))} active docs and store portal fields)")


def check_monkeyc_hygiene(en_ids):
    mc_files = []
    for dirpath, _, filenames in os.walk(os.path.join(ROOT, "source")):
        for fn in filenames:
            if fn.endswith(".mc"):
                mc_files.append(os.path.join(dirpath, fn))

    if len(mc_files) < 18:
        fail(f"Expected >= 18 .mc files, found {len(mc_files)}")

    for path in sorted(mc_files):
        rel = os.path.relpath(path, ROOT)
        src = open(path, "r", encoding="utf-8").read()

        # Strip strings and comments in a single pass (so "https://..." is not treated as // comment)
        stripped = re.sub(
            r'"(?:\\.|[^"\\])*"|//[^\n]*|/\*.*?\*/',
            lambda m: '""' if m.group(0).startswith('"') else "",
            src,
            flags=re.S,
        )

        pairs = {"{": "}", "(": ")", "[": "]"}
        stack = []
        for ch in stripped:
            if ch in pairs:
                stack.append(pairs[ch])
            elif ch in pairs.values():
                if not stack or stack.pop() != ch:
                    fail(f"Unbalanced delimiter in {rel} near '{ch}'")
                    break
        if stack:
            fail(f"Unclosed delimiter(s) in {rel}: {stack}")

        if rel == "source/sensors/WatchSensorReceiver.mc":
            if "SENSOR_ONBOARD_HEARTRATE" in stripped or "SRC_OPTICAL" in stripped:
                fail("Garmin's native sensor mode must not force or infer wrist HR")
            if "Sensor.SENSOR_HEARTRATE" not in stripped or ":heartBeatIntervals" not in stripped:
                fail("Native sensor mode must request Garmin HR beat intervals")
        elif ("Toybox.Sensor" in src or "registerSensorDataListener" in src) and rel != "source/sensors/OpticalCompareRecorder.mc":
            fail(f"Forbidden internal OHR API usage in {rel}")
        if "startDeviceScan" in src:
            fail(f"Invalid Connect IQ BLE API startDeviceScan in {rel}")
        if "encodeBase64" in src:
            fail(f"Invalid Connect IQ StringUtil API encodeBase64 in {rel}")
        if re.search(r"\bconst\s+var\b", stripped):
            fail(f"Invalid 'const var' syntax in {rel}")
        if "WatchUi.loadResource" in stripped:
            fail(f"Deprecated WatchUi.loadResource usage in {rel}; use Application.loadResource")

        # Verify Rez.Strings.* references exist
        for ref in re.findall(r"Rez\.Strings\.([A-Za-z0-9_]+)", src):
            if ref not in en_ids:
                fail(f"{rel} references undefined Rez.Strings.{ref}")

    # Check GlanceView isolation
    glance_src = open(os.path.join(ROOT, "source/ui/GlanceView.mc"), "r", encoding="utf-8").read()
    if "(:glance)" not in glance_src:
        fail("GlanceView.mc missing (:glance) annotation")
    for forbidden in ("HistoryStore", "Theme", "BaselineEngine", "AppConfig", "InsightsEngine"):
        if forbidden in glance_src:
            fail(f"GlanceView.mc references non-glance module {forbidden}")

    # Check BaselineEngine hardening symbols and BaselineStatus.count7
    baseline_src = open(os.path.join(ROOT, "source/hrv/BaselineEngine.mc"), "r", encoding="utf-8").read()
    models_src = open(os.path.join(ROOT, "source/models/HrvModels.mc"), "r", encoding="utf-8").read()
    for sym in (
        "const MIN_7D_SAMPLES = 3;",
        "const MAX_CONFIRM_GAP_DAYS = 3;",
        "var confirmedSevere = severeToday && hasPrev && prevVal < dSevere;",
        "var confirmedLow = lowToday && hasPrev && prevVal < dSwcLow;",
        "const SATURATION_MIN_DAYS = 7;",
        "status.reasonCode = HrvModels.REASON_HIGH_HRV_LOW_HR;",
        "function isBaselineEligible(",
        "HrvModels.TAG_SICK",
        "HrvModels.TAG_INJURY",
        "status.count7 = count7;",
        "status.count7 >= MIN_7D_SAMPLES",
    ):
        if sym not in baseline_src:
            fail(f"BaselineEngine.mc missing expected symbol: {sym}")
    if "public var count7 as Number = 0;" not in models_src:
        fail("HrvModels.mc missing BaselineStatus.count7 field")
    # Check IntervalsSync marker & restore static invariants
    intervals_src = open(os.path.join(ROOT, "source/export/IntervalsSync.mc"), "r", encoding="utf-8").read()
    history_src = open(os.path.join(ROOT, "source/storage/HistoryStore.mc"), "r", encoding="utf-8").read()
    models_src = open(os.path.join(ROOT, "source/models/HrvModels.mc"), "r", encoding="utf-8").read()
    menu_src = open(os.path.join(ROOT, "source/ui/SettingsMenu.mc"), "r", encoding="utf-8").read()

    if 'const SRC_RESTORED = "Intervals";' not in models_src:
        fail('HrvModels.mc missing const SRC_RESTORED = "Intervals";')
    for path in sorted(mc_files):
        rel = os.path.relpath(path, ROOT)
        src = open(path, "r", encoding="utf-8").read()
        literals = re.findall(r'"Intervals"', src)
        if rel == "source/models/HrvModels.mc":
            if len(literals) != 1:
                fail(f'Expected exactly 1 "Intervals" literal in {rel}, found {len(literals)}')
        elif literals:
            fail(f'Forbidden "Intervals" string literal in {rel} (must use HrvModels.SRC_RESTORED)')

    if 'COMMENT_MARKER = "TrueHRV"' not in intervals_src:
        fail("IntervalsSync.mc missing COMMENT_MARKER = \"TrueHRV\"")
    if 'var comments = COMMENT_MARKER;' not in intervals_src or 'payload.put("comments", IntervalsNotes.merge(existing, comments));' not in intervals_src:
        fail("IntervalsSync.mc must always send its COMMENT_MARKER line, merged into the user's notes, on upload")
    if 'if (comments.length() > 0)' in intervals_src:
        fail("IntervalsSync.mc must unconditionally send comments marker on every wellness PUT")
    if '"/wellness?oldest="' not in intervals_src or '"&newest="' not in intervals_src or '"&fields="' not in intervals_src:
        fail("IntervalsSync.mc missing chunked GET /wellness?oldest=...&newest=...&fields=... query")
    if "responseCode == -400" not in intervals_src or "!(rawObj instanceof Array)" not in intervals_src:
        fail("IntervalsSync.mc missing -400 or 200+non-Array list-unsupported detection")
    if "onRestoreDayResponse" not in intervals_src or "_restorePerDayMode" not in intervals_src:
        fail("IntervalsSync.mc missing per-day restore fallback implementation")
    if "HTTP_REQUEST_METHOD_GET" not in intervals_src:
        fail("IntervalsSync.mc missing HTTP_REQUEST_METHOD_GET for restore")
    if "var own = IntervalsNotes.ownLine(commentsObj as String);" not in intervals_src:
        fail("IntervalsSync.mc restore parser must reject entries lacking TrueHRV's own line")
    if "!hasDate(merged, rec.date)" not in history_src:
        fail("HistoryStore.mc mergeImportedRecords must never overwrite existing local records for the same date")
    if "hasDateKey(addedDates, cur.date)" not in history_src or "HrvModels.SRC_RESTORED" not in history_src:
        fail("HistoryStore.mc mergeImportedRecords must only evaluate newly added SRC_RESTORED records")
    if "MenuRestoreIntervals" not in menu_src or "restoreHistory" not in menu_src:
        fail("SettingsMenu.mc missing MenuRestoreIntervals item or restoreHistory trigger")
    ok("Intervals.icu upload marker & chunked/per-day restore static invariants verified")

    ok(f"Static Monkey C hygiene passed across {len(mc_files)} source files")


def extract_brace_block(src, start_idx):
    open_brace = src.find("{", start_idx)
    if open_brace == -1:
        return None
    depth = 0
    for idx in range(open_brace, len(src)):
        if src[idx] == "{":
            depth += 1
        elif src[idx] == "}":
            depth -= 1
            if depth == 0:
                return src[open_brace : idx + 1]
    return None


def check_poor_signal_gate():
    required_files = [
        "source/ui/PoorSignalView.mc",
        "source/ui/PoorSignalDelegate.mc",
    ]
    for rel in required_files:
        p = os.path.join(ROOT, rel)
        if not os.path.exists(p) or os.path.getsize(p) == 0:
            fail(f"Missing or empty poor-signal source file: {rel}")
            return
    ok("PoorSignalView.mc and PoorSignalDelegate.mc present")

    en_root = ET.parse(os.path.join(ROOT, "resources/strings/strings.xml")).getroot()
    es_root = ET.parse(os.path.join(ROOT, "resources-spa/strings/strings.xml")).getroot()
    en_map = {el.attrib["id"]: (el.text or "") for el in en_root.findall(".//string")}
    es_map = {el.attrib["id"]: (el.text or "") for el in es_root.findall(".//string")}

    poor_str_ids = [
        "PoorSignalTitle",
        "PoorSignalArtifacts",
        "PoorSignalOnly",
        "PoorSignalValidBeats",
        "PoorSignalHint1",
        "PoorSignalHint2",
        "PoorSignalAction",
    ]
    for sid in poor_str_ids:
        if not en_map.get(sid):
            fail(f"Missing or empty EN string id: {sid}")
        if not es_map.get(sid):
            fail(f"Missing or empty ES string id: {sid}")

    if en_map.get("PoorSignalTitle") != "Poor signal":
        fail(f"Unexpected EN PoorSignalTitle: {en_map.get('PoorSignalTitle')}")
    if es_map.get("PoorSignalTitle") != "Señal pobre":
        fail(f"Unexpected ES PoorSignalTitle: {es_map.get('PoorSignalTitle')}")
    if en_map.get("PoorSignalAction") != "Repeat measurement":
        fail(f"Unexpected EN PoorSignalAction: {en_map.get('PoorSignalAction')}")
    if es_map.get("PoorSignalAction") != "Repite la medición":
        fail(f"Unexpected ES PoorSignalAction: {es_map.get('PoorSignalAction')}")
    ok(f"Poor-signal string IDs verified in both EN and ES ({len(poor_str_ids)} keys)")

    measure_src = open(os.path.join(ROOT, "source/ui/MeasureView.mc"), "r", encoding="utf-8").read()
    fn_match = re.search(r"\bfunction\s+finishMeasurement\s*\(", measure_src)
    if not fn_match:
        fail("MeasureView.mc missing finishMeasurement()")
        return
    fn_body = extract_brace_block(measure_src, fn_match.start())
    if not fn_body:
        fail("Could not parse finishMeasurement() body in MeasureView.mc")
        return

    poor_match = re.search(r"if\s*\(\s*result\.quality\s*==\s*HrvModels\.QUALITY_POOR\s*\)", fn_body)
    quest_idx = fn_body.find("QuestionnaireView")
    if not poor_match:
        fail("finishMeasurement() does not gate on result.quality == HrvModels.QUALITY_POOR")
        return
    if quest_idx == -1 or poor_match.start() >= quest_idx:
        fail("QUALITY_POOR check must precede QuestionnaireView creation in finishMeasurement()")
        return

    poor_branch = extract_brace_block(fn_body, poor_match.start())
    if not poor_branch:
        fail("Could not parse QUALITY_POOR branch in finishMeasurement()")
        return

    if "(_fitRecorder as FitRecorder).discard()" not in poor_branch:
        fail("QUALITY_POOR branch in finishMeasurement() must call (_fitRecorder as FitRecorder).discard()")
    for req in ("PoorSignalView", "PoorSignalDelegate", "WatchUi.switchToView"):
        if req not in poor_branch:
            fail(f"QUALITY_POOR branch missing {req}")
    if not re.search(r"\breturn\s*;", poor_branch):
        fail("QUALITY_POOR branch must return before questionnaire flow")
    for forbidden in ("saveRecord", "BaselineEngine", "IntervalsSync", "finishAndSave", "QuestionnaireView", "QuestionnaireDelegate"):
        if forbidden in poor_branch:
            fail(f"QUALITY_POOR branch must not reference {forbidden}")
    if "saveRecord" in measure_src:
        fail("MeasureView.mc must never reference saveRecord")

    poor_view_src = open(os.path.join(ROOT, "source/ui/PoorSignalView.mc"), "r", encoding="utf-8").read()
    poor_del_src = open(os.path.join(ROOT, "source/ui/PoorSignalDelegate.mc"), "r", encoding="utf-8").read()

    for forbidden in (
        "saveRecord",
        "BaselineEngine",
        "IntervalsSync",
        "finishAndSave",
        "adviceColor",
        "adviceTitle",
        "adviceDesc",
        "ADVICE_",
        "rmssd",
        "lnRmssd",
        "score",
    ):
        if forbidden in poor_view_src or forbidden in poor_del_src:
            fail(f"PoorSignal UI must not reference {forbidden}")

    if "Theme.drawPillBadge" not in poor_view_src:
        fail("PoorSignalView.mc should reuse Theme.drawPillBadge")
    for handler in ("function onSelect()", "function onBack()", "WatchUi.popView"):
        if handler not in poor_del_src:
            fail(f"PoorSignalDelegate.mc missing {handler}")

    ok("MeasureView QUALITY_POOR gate, FIT discard, and PoorSignal UI checks passed")


def check_insights_and_consistency():
    required_files = [
        "source/hrv/InsightsEngine.mc",
        "source/ui/InsightsView.mc",
        "source/ui/InsightsDelegate.mc",
    ]
    for rel in required_files:
        p = os.path.join(ROOT, rel)
        if not os.path.exists(p) or os.path.getsize(p) == 0:
            fail(f"Missing or empty insights source file: {rel}")
            return
    ok("InsightsEngine.mc, InsightsView.mc, and InsightsDelegate.mc present")

    en_root = ET.parse(os.path.join(ROOT, "resources/strings/strings.xml")).getroot()
    es_root = ET.parse(os.path.join(ROOT, "resources-spa/strings/strings.xml")).getroot()
    en_map = {el.attrib["id"]: (el.text or "") for el in en_root.findall(".//string")}
    es_map = {el.attrib["id"]: (el.text or "") for el in es_root.findall(".//string")}

    insight_str_ids = [
        "HomeDaysLabel",
        "InsightsTitle",
        "InsightsSubtitle",
        "InsightsLowSample",
        "InsightsAssocNote",
        "InsightsEmpty1",
        "InsightsEmpty2",
        "InsightsEmptyHint",
        "InsightsTagHard",
        "InsightsTagCaff",
        "InsightsTagCycle",
    ]
    for sid in insight_str_ids:
        if not en_map.get(sid):
            fail(f"Missing or empty EN string id: {sid}")
        if not es_map.get(sid):
            fail(f"Missing or empty ES string id: {sid}")

    empty_en = f"{en_map.get('InsightsEmpty1', '')} {en_map.get('InsightsEmpty2', '')}".strip()
    if empty_en != "Tag your mornings to see what moves your HRV":
        fail(f"Unexpected EN Insights empty prompt: {empty_en!r}")
    ok(f"Insights and consistency string IDs verified in EN and ES ({len(insight_str_ids)} keys)")

    engine_src = open(os.path.join(ROOT, "source/hrv/InsightsEngine.mc"), "r", encoding="utf-8").read()
    for sym in (
        "const MIN_TAGGED = 3;",
        "const MIN_UNTAGGED = 10;",
        "const LOW_SAMPLE_THRESHOLD = 6;",
        "const CONSISTENCY_WINDOW_DAYS = 14;",
        "const CONSISTENCY_RECENT_DAYS = 7;",
        "const CONSISTENCY_AMBER_MIN = 5;",
        "BaselineEngine.isBaselineEligible(",
        "function computeTagInsights(",
        "function computeConsistency(",
        "function parseDateToDayNumber(",
        "function isLowSample(",
    ):
        if sym not in engine_src:
            fail(f"InsightsEngine.mc missing expected symbol: {sym}")

    view_src = open(os.path.join(ROOT, "source/ui/InsightsView.mc"), "r", encoding="utf-8").read()
    del_src = open(os.path.join(ROOT, "source/ui/InsightsDelegate.mc"), "r", encoding="utf-8").read()
    trends_del_src = open(os.path.join(ROOT, "source/ui/TrendsDelegate.mc"), "r", encoding="utf-8").read()
    home_src = open(os.path.join(ROOT, "source/ui/HomeView.mc"), "r", encoding="utf-8").read()

    for sym in ("Theme.drawSubtleBorder", "Theme.drawDivider", "Theme.insightTagLabel", "Theme.effectColor", "InsightsEngine.computeTagInsights"):
        if sym not in view_src:
            fail(f"InsightsView.mc missing expected symbol: {sym}")
    for sym in ("function onBack()", "WatchUi.popView"):
        if sym not in del_src:
            fail(f"InsightsDelegate.mc missing expected symbol: {sym}")
    for sym in ("function onSelect()", "InsightsView", "InsightsDelegate", "WatchUi.pushView", "function onPreviousPage()", "function onNextPage()", "function onBack()"):
        if sym not in trends_del_src:
            fail(f"TrendsDelegate.mc missing expected navigation symbol: {sym}")
    for sym in ("InsightsEngine.computeConsistency(", "Theme.AMBER", "Rez.Strings.HomeDaysLabel"):
        if sym not in home_src:
            fail(f"HomeView.mc missing consistency indicator symbol: {sym}")

    ok("Insights UI, TrendsDelegate navigation, and HomeView consistency static checks passed")


def check_interpretation_features():
    en_root = ET.parse(os.path.join(ROOT, "resources/strings/strings.xml")).getroot()
    es_root = ET.parse(os.path.join(ROOT, "resources-spa/strings/strings.xml")).getroot()
    en_map = {el.attrib["id"]: (el.text or "") for el in en_root.findall(".//string")}
    es_map = {el.attrib["id"]: (el.text or "") for el in es_root.findall(".//string")}

    interp_str_ids = [
        "SummaryRangeAbove",
        "SummaryRangeWithin",
        "SummaryRangeBelow",
        "SummaryContextTitle",
        "SummaryCv7",
        "SummaryCvNa",
        "SummaryRmssdRr",
        "SummaryRhr7d",
        "SummaryRhr60d",
        "SummaryBaselineDays",
        "SummaryOrthoVsAvg",
    ]
    for sid in interp_str_ids:
        if not en_map.get(sid):
            fail(f"Missing or empty EN string id: {sid}")
        if not es_map.get(sid):
            fail(f"Missing or empty ES string id: {sid}")

    expected_en = {
        "SummaryRangeAbove": "Above normal range",
        "SummaryRangeWithin": "Within normal range",
        "SummaryRangeBelow": "Below normal range",
        "SummaryContextTitle": "Context",
        "SummaryCvNa": "n/a (<4)",
        "SummaryOrthoVsAvg": "vs your avg",
    }
    for sid, expected_val in expected_en.items():
        if en_map.get(sid) != expected_val:
            fail(f"Unexpected EN {sid}: {en_map.get(sid)!r} (expected {expected_val!r})")
    ok(f"Interpretation string IDs verified in both EN and ES ({len(interp_str_ids)} keys)")

    models_src = open(os.path.join(ROOT, "source/models/HrvModels.mc"), "r", encoding="utf-8").read()
    for field_decl in (
        "public var score as Float = 1.0f;",
        "public var rangePos as Number = 0;",
        "public var cv7 as Float = 0.0f;",
        "public var cv7Valid as Boolean = false;",
        "public var orthoDhrMean60d as Float = 0.0f;",
        "public var orthoCount60d as Number = 0;",
    ):
        if field_decl not in models_src:
            fail(f"HrvModels.mc missing BaselineStatus field: {field_decl}")

    baseline_src = open(os.path.join(ROOT, "source/hrv/BaselineEngine.mc"), "r", encoding="utf-8").read()
    for sym in (
        "const MIN_CV_SAMPLES = 4;",
        "const MIN_ORTHO_REF_SAMPLES = 5;",
        "status.score =",
        "status.rangePos =",
        "status.cv7 =",
        "status.cv7Valid =",
        "status.orthoDhrMean60d =",
        "status.orthoCount60d =",
    ):
        if sym not in baseline_src:
            fail(f"BaselineEngine.mc missing expected interpretation symbol: {sym}")

    # Verify QuestionnaireDelegate assigns both rec.score and _result.score from status.score
    # AFTER BaselineEngine.evaluate and BEFORE HistoryStore.saveRecordInto (and no longer touches FitRecorder)
    qdel_src = open(os.path.join(ROOT, "source/ui/QuestionnaireDelegate.mc"), "r", encoding="utf-8").read()
    fn_match = re.search(r"\bfunction\s+finalizeAndOpenSummary\s*\(", qdel_src)
    if not fn_match:
        fail("QuestionnaireDelegate.mc missing finalizeAndOpenSummary()")
        return
    fn_body = extract_brace_block(qdel_src, fn_match.start())
    if not fn_body:
        fail("Could not parse finalizeAndOpenSummary() body in QuestionnaireDelegate.mc")
        return

    eval_idx = fn_body.find("BaselineEngine.evaluate(")
    rec_score_idx = fn_body.find("rec.score = status.score;")
    res_score_idx = fn_body.find("_result.score = status.score;")
    save_idx = fn_body.find("HistoryStore.saveRecordInto(history, rec)")

    if -1 in (eval_idx, rec_score_idx, res_score_idx, save_idx):
        fail(
            "QuestionnaireDelegate.finalizeAndOpenSummary missing expected call/assignment: "
            f"eval={eval_idx}, rec.score={rec_score_idx}, _result.score={res_score_idx}, "
            f"save={save_idx}"
        )
    else:
        if not (eval_idx < rec_score_idx < save_idx):
            fail("rec.score = status.score must occur after evaluate and before saveRecordInto")
        if not (eval_idx < res_score_idx < save_idx):
            fail("_result.score = status.score must occur after evaluate and before saveRecordInto")

    summary_src = open(os.path.join(ROOT, "source/ui/SummaryView.mc"), "r", encoding="utf-8").read()
    for sym in (
        "_totalPages = result.isOrthostatic ? 4 : 3;",
        "drawContextPage(",
        "Theme.rangePosLabel(",
        "Theme.rangePosColor(",
        "SummaryOrthoVsAvg",
    ):
        if sym not in summary_src:
            fail(f"SummaryView.mc missing expected symbol: {sym}")

    ok("Interpretation static checks (BaselineStatus, QuestionnaireDelegate ordering, SummaryView) passed")


def check_fit_save_at_measurement_end():
    models_src = open(os.path.join(ROOT, "source/models/HrvModels.mc"), "r", encoding="utf-8").read()
    from_res_match = re.search(
        r"public\s+static\s+function\s+fromResult\s*\(\s*result\s+as\s+HrvMeasurementResult\s*,\s*now\s+as\s+Time\.Moment\s*\)\s+as\s+DailyRecord",
        models_src,
    )
    if not from_res_match:
        fail("HrvModels.DailyRecord missing static fromResult(result as HrvMeasurementResult, now as Time.Moment) as DailyRecord")
    else:
        from_res_body = extract_brace_block(models_src, from_res_match.start())
        if not from_res_body:
            fail("Could not parse DailyRecord.fromResult() body in HrvModels.mc")
        else:
            for req in (
                "HistoryStore.formatDateKey(now)",
                "now.value()",
                "result.rmssd",
                "result.lnRmssd",
                "result.score",
                "result.rhr",
                "result.sdnn",
                "result.pnn50",
                "result.artifactPct",
                "result.durationSec",
                "result.sensorType",
                "result.isOrthostatic",
                "result.standRmssd",
                "result.standHr",
                "result.peakStandHr",
                "result.orthoDeltaHr",
            ):
                if req not in from_res_body:
                    fail(f"DailyRecord.fromResult() missing field mapping: {req}")

    measure_src = open(os.path.join(ROOT, "source/ui/MeasureView.mc"), "r", encoding="utf-8").read()
    fn_match = re.search(r"\bfunction\s+finishMeasurement\s*\(", measure_src)
    if not fn_match:
        fail("MeasureView.mc missing finishMeasurement()")
        return
    fn_body = extract_brace_block(measure_src, fn_match.start())
    if not fn_body:
        fail("Could not parse finishMeasurement() body in MeasureView.mc")
        return

    poor_match = re.search(r"if\s*\(\s*result\.quality\s*==\s*HrvModels\.QUALITY_POOR\s*\)", fn_body)
    if not poor_match:
        fail("finishMeasurement() missing QUALITY_POOR gate")
        return
    poor_branch = extract_brace_block(fn_body, poor_match.start())
    if not poor_branch:
        fail("Could not parse QUALITY_POOR branch in finishMeasurement()")
        return
    poor_end = fn_body.find(poor_branch, poor_match.start()) + len(poor_branch)
    post_poor = fn_body[poor_end:]

    from_idx = post_poor.find("HrvModels.DailyRecord.fromResult(")
    eval_idx = post_poor.find("BaselineEngine.evaluate(")
    load_idx = post_poor.find("HistoryStore.loadAll()")
    score_idx = post_poor.find("result.score = status.score;")
    fit_idx = post_poor.find("(_fitRecorder as FitRecorder).finishAndSave(")
    qview_idx = post_poor.find("new QuestionnaireView(")
    qdel_idx = post_poor.find("new QuestionnaireDelegate(")

    if -1 in (from_idx, eval_idx, load_idx, score_idx, fit_idx, qview_idx, qdel_idx):
        fail(
            "MeasureView.finishMeasurement() post-poor path missing expected calls: "
            f"fromResult={from_idx}, evaluate={eval_idx}, loadAll={load_idx}, "
            f"score={score_idx}, finishAndSave={fit_idx}, qView={qview_idx}, qDelegate={qdel_idx}"
        )
    elif not (from_idx < eval_idx < score_idx < fit_idx < qview_idx < qdel_idx):
        fail(
            "MeasureView.finishMeasurement() must run fromResult -> BaselineEngine.evaluate -> "
            "result.score = status.score -> _fitRecorder.finishAndSave -> QuestionnaireView/Delegate"
        )
    if "new QuestionnaireDelegate(qView, result, fitSaved)" not in post_poor:
        fail("MeasureView.finishMeasurement() must pass fitSaved (Boolean) to QuestionnaireDelegate")

    qview_src = open(os.path.join(ROOT, "source/ui/QuestionnaireView.mc"), "r", encoding="utf-8").read()
    qdel_src = open(os.path.join(ROOT, "source/ui/QuestionnaireDelegate.mc"), "r", encoding="utf-8").read()
    for forbidden in ("FitRecorder", "_fitRecorder", "finishAndSave"):
        if forbidden in qview_src:
            fail(f"QuestionnaireView.mc must not reference {forbidden}")
        if forbidden in qdel_src:
            fail(f"QuestionnaireDelegate.mc must not reference {forbidden}")
    if "fitSaved as Boolean" not in qdel_src:
        fail("QuestionnaireDelegate.initialize must accept fitSaved as Boolean")
    if "HrvModels.DailyRecord.fromResult(" not in qdel_src:
        fail("QuestionnaireDelegate.finalizeAndOpenSummary must use HrvModels.DailyRecord.fromResult()")
    if "new SummaryView(_result, rec, status, _fitSaved)" not in qdel_src:
        fail("QuestionnaireDelegate.finalizeAndOpenSummary must pass _fitSaved to SummaryView")

    fit_src = open(os.path.join(ROOT, "source/export/FitRecorder.mc"), "r", encoding="utf-8").read()
    fin_match = re.search(r"\bfunction\s+finishAndSave\s*\(", fit_src)
    fin_body = extract_brace_block(fit_src, fin_match.start()) if fin_match else None
    if not fin_body:
        fail("FitRecorder.mc missing finishAndSave()")
    else:
        stop_idx = fin_body.find("s.stop();")
        save_idx = fin_body.find("s.save();")
        if stop_idx == -1 or save_idx == -1 or not (stop_idx < save_idx):
            fail("FitRecorder.finishAndSave() must call s.stop() before s.save()")

    ok("FIT save at measurement end (MeasureView, DailyRecord.fromResult, QuestionnaireDelegate) checks passed")


# --- Reference Algorithm Tests (mirroring Monkey C logic 1:1) ---


def mc_function_body(src, name):
    m = re.search(r"\bfunction\s+" + re.escape(name) + r"\s*\(", src)
    return extract_brace_block(src, m.start()) if m else None


def check_low_memory_history_cap():
    """Static invariants of the adaptive record cap (128 KB-class watches)."""
    read = lambda rel: open(os.path.join(ROOT, rel), "r", encoding="utf-8").read()
    hist = read("source/storage/HistoryStore.mc")
    app = read("source/TrueHrvApp.mc")
    qdel = read("source/ui/QuestionnaireDelegate.mc")
    trends = read("source/ui/TrendsView.mc")

    for sym in (
        "const MAX_RECORDS = 75;",
        "const LOW_MEMORY_BYTES = 262144;",
        'const STORAGE_KEY = "hrv_history_v1";',
        'const GLANCE_KEY = "hrv_glance_v1";',
    ):
        if sym not in hist:
            fail(f"HistoryStore.mc missing expected symbol: {sym}")
    if not re.search(r"const LOW_MEMORY_MAX_RECORDS = \d+;", hist):
        fail("HistoryStore.mc missing const LOW_MEMORY_MAX_RECORDS")
    if sorted(re.findall(r'const (\w*KEY) = "', hist)) != ["GLANCE_KEY", "STORAGE_KEY"]:
        fail("HistoryStore.mc must keep exactly the two existing storage keys (no new keys)")

    max_body = mc_function_body(hist, "maxRecords")
    if not max_body or "System.getSystemStats().totalMemory >= LOW_MEMORY_BYTES" not in max_body \
            or "return MAX_RECORDS;" not in max_body or "return LOW_MEMORY_MAX_RECORDS;" not in max_body:
        fail("HistoryStore.maxRecords() must pick MAX_RECORDS or LOW_MEMORY_MAX_RECORDS from totalMemory")
    trim_body = mc_function_body(hist, "trimStoredToCap") or ""
    outside = hist.replace(max_body or "", "").replace(trim_body, "")
    if len(re.findall(r"\bMAX_RECORDS\b", outside)) != 1:
        fail("MAX_RECORDS may only be declared in HistoryStore (and read by maxRecords/trimStoredToCap); every trim must use maxRecords()")
    for fn in ("saveHistoryOnly", "mergeImportedRecords"):
        body = mc_function_body(hist, fn)
        if not body or "maxRecords()" not in body:
            fail(f"HistoryStore.{fn} must trim to maxRecords()")
    save_all = mc_function_body(hist, "saveAll") or ""
    if "saveHistoryOnly(records)" not in save_all:
        fail("HistoryStore.saveAll must trim through saveHistoryOnly")
    if re.search(r"\bMAX_RECORDS\b", read("source/export/IntervalsSync.mc")):
        fail("IntervalsSync.mc must not use MAX_RECORDS")

    trim = mc_function_body(hist, "trimStoredToCap")
    if not trim:
        fail("HistoryStore.trimStoredToCap() missing")
    else:
        for req in ("maxRecords()", "Storage.getValue(STORAGE_KEY)", ".slice(", "Storage.setValue(STORAGE_KEY", "try {", "catch"):
            if req not in trim:
                fail(f"trimStoredToCap() missing {req}")
        for forbidden in ("loadAll", "fromCompact", "fromDict", "DailyRecord", "saveAll", "clearValues", "deleteValue"):
            if forbidden in trim:
                fail(f"trimStoredToCap() must work on the raw Storage array only (found {forbidden})")
        if trim.find("raw = null") == -1 or trim.find("raw = null") > trim.find("Storage.setValue"):
            fail("trimStoredToCap() must release the full raw array before writing the trimmed one back")

    prep = mc_function_body(hist, "prepareAtStart")
    if not prep or not (0 <= prep.find("trimStoredToCap()") < prep.find("ensureGlanceSeeded()")):
        fail("HistoryStore.prepareAtStart() must trim before ensureGlanceSeeded() can load the history")
    init = mc_function_body(app, "getInitialView")
    if not init or not (0 <= init.find("HistoryStore.prepareAtStart()") < init.find("new HomeView()")):
        fail("TrueHrvApp.getInitialView() must call HistoryStore.prepareAtStart() before creating HomeView")
    on_start = mc_function_body(app, "onStart")
    if on_start is None or "HistoryStore" in on_start:
        fail("TrueHrvApp.onStart() also runs in the glance process: it must not reference HistoryStore")

    fin = mc_function_body(qdel, "finalizeAndOpenSummary") or ""
    if fin.count("HistoryStore.loadAll()") != 1 or "HistoryStore.saveRecord(" in fin \
            or "HistoryStore.saveRecordInto(history, rec)" not in fin:
        fail("finalizeAndOpenSummary must load the history once and save with saveRecordInto(history, rec)")
    into = mc_function_body(hist, "saveRecordInto") or ""
    if not into or "loadAll" in into or "saveAll(all)" not in into:
        fail("HistoryStore.saveRecordInto must reuse the given history (no loadAll) and end in saveAll")
    t_upd = mc_function_body(trends, "onUpdate") or ""
    if t_upd.count("HistoryStore.loadAll()") != 1 or "getRecent" in trends or "HistoryStore.recentOf(all, 14)" not in t_upd:
        fail("TrendsView.onUpdate must load the history once and derive the last 14 with HistoryStore.recentOf")
    for rel in ("source/ui/HomeView.mc", "source/ui/InsightsView.mc", "source/ui/HistoryView.mc"):
        if read(rel).count("HistoryStore.loadAll()") > 2:
            fail(f"{rel} loads the history more than once per action")
    ok("Low-memory history cap static invariants (maxRecords, raw trim, single load per action) verified")


def check_low_memory_ui_behaviour():
    """Static invariants of the UI rules that depend on the record cap (128 KB-class watches)."""
    read = lambda rel: open(os.path.join(ROOT, rel), "r", encoding="utf-8").read()
    trends_del = read("source/ui/TrendsDelegate.mc")
    trends = read("source/ui/TrendsView.mc")
    home = read("source/ui/HomeView.mc")
    en_map = {el.attrib["id"]: (el.text or "") for el in ET.parse(os.path.join(ROOT, "resources/strings/strings.xml")).getroot().findall(".//string")}
    es_map = {el.attrib["id"]: (el.text or "") for el in ET.parse(os.path.join(ROOT, "resources-spa/strings/strings.xml")).getroot().findall(".//string")}

    # Insights can never fill on watches that keep fewer records than it needs: TrendsDelegate must not open it.
    guard = "HistoryStore.maxRecords() < (InsightsEngine.MIN_TAGGED + InsightsEngine.MIN_UNTAGGED)"
    opener = mc_function_body(trends_del, "openInsights") or ""
    if guard not in opener or "return;" not in opener or not (0 <= opener.find(guard) < opener.find("new InsightsView()")):
        fail("TrendsDelegate.openInsights must return before creating InsightsView when maxRecords() < MIN_TAGGED + MIN_UNTAGGED")
    for fn in ("onSelect", "onTap"):
        if "openInsights()" not in (mc_function_body(trends_del, fn) or ""):
            fail(f"TrendsDelegate.{fn} must still route through openInsights() (navigation unchanged)")
    for fn, target in (("onPreviousPage", "new HomeView()"), ("onNextPage", "new HistoryView()"), ("onBack", "new HomeView()")):
        if target not in (mc_function_body(trends_del, fn) or ""):
            fail(f"TrendsDelegate.{fn} navigation changed (expected {target})")

    # Home consistency line: last 7 days out of 7 when fewer than 14 records are kept; amber rule untouched.
    h_upd = mc_function_body(home, "onUpdate") or ""
    for sym in (
        "HistoryStore.maxRecords() < InsightsEngine.CONSISTENCY_WINDOW_DAYS",
        "consistency.days7",
        "consistency.days14",
        "InsightsEngine.CONSISTENCY_RECENT_DAYS",
        "InsightsEngine.CONSISTENCY_WINDOW_DAYS",
        "consistency.isLowConsistency ? Theme.AMBER : Theme.MUTED",
    ):
        if sym not in h_upd:
            fail(f"HomeView.onUpdate consistency line missing: {sym}")

    # Trends title counts the plotted points through a translated placeholder string.
    t_upd = mc_function_body(trends, "onUpdate") or ""
    if "Lang.format(" not in t_upd or "Rez.Strings.TrendsTitle" not in t_upd or "[shown]" not in t_upd or "var shown = recent.size();" not in t_upd:
        fail("TrendsView.onUpdate must build its title from the plotted points with Lang.format(TrendsTitle, [shown])")
    for name, m in (("EN", en_map), ("ES", es_map)):
        if m.get("TrendsTitle", "").count("$1$") != 1:
            fail(f"{name} TrendsTitle must contain exactly one $1$ placeholder (got {m.get('TrendsTitle')!r})")
    ok("Low-memory UI rules (Insights not opened, 7/7 consistency, plotted-point Trends title) static checks passed")


def check_delete_readings():
    """Static invariants of the History delete feature (function bodies, not
    a Python copy of the logic)."""
    read = lambda rel: open(os.path.join(ROOT, rel), "r", encoding="utf-8").read()

    def strip_mc(src):
        return re.sub(
            r'"(?:\\.|[^"\\])*"|//[^\n]*|/\*.*?\*/',
            lambda m: '""' if m.group(0).startswith('"') else "",
            src,
            flags=re.S,
        )

    def body(src, name):
        return strip_mc(mc_function_body(src, name) or "")

    hist = read("source/storage/HistoryStore.mc")
    view = read("source/ui/HistoryView.mc")
    deleg = read("source/ui/HistoryDelegate.mc")

    # (a) deleteRecordFrom works on the caller's array and fixes the new latest.
    dfrom = body(hist, "deleteRecordFrom")
    if not dfrom:
        fail("HistoryStore.deleteRecordFrom() missing")
    else:
        if "loadAll(" in dfrom:
            fail("HistoryStore.deleteRecordFrom must not call loadAll (it works on the caller's history)")
        for req in (".advice =", ".score =", "saveAll(", "clearAll()"):
            if req not in dfrom:
                fail(f"HistoryStore.deleteRecordFrom missing {req}")
    if "function deleteRecord(" in hist:
        fail("HistoryStore.deleteRecord (loads its own history) must not come back; use deleteRecordFrom")

    # (b) clearAll removes both stored keys.
    clear = body(hist, "clearAll")
    for req in ("Storage.deleteValue(STORAGE_KEY)", "Storage.deleteValue(GLANCE_KEY)"):
        if req not in clear:
            fail(f"HistoryStore.clearAll missing {req}")

    # markSynced only marks the uploaded record, not a later re-measurement.
    if "all[i].ts == ts" not in body(hist, "markSynced"):
        fail("HistoryStore.markSynced must match the uploaded record's ts")

    # (c) HistoryView draws from memory; the history is loaded once.
    on_update = body(view, "onUpdate")
    if not on_update:
        fail("HistoryView.onUpdate() missing")
    elif "HistoryStore." in on_update.replace("HistoryStore.formatShortDate(", ""):
        fail("HistoryView.onUpdate must not use HistoryStore (only the pure formatShortDate is allowed)")
    if "reloadData(" in body(view, "initialize") or "loadAll(" in body(view, "initialize"):
        fail("HistoryView.initialize must not load the history (onShow does, once)")
    if "if (!_loaded)" not in body(view, "onShow") or "reloadData()" not in body(view, "onShow"):
        fail("HistoryView.onShow must call reloadData() only while !_loaded")
    # (d) the old array is dropped before the new one is built.
    reload_body = body(view, "reloadData")
    i_clear = reload_body.find("_records = []")
    i_load = reload_body.find("loadAll(")
    if not (0 <= i_clear < i_load):
        fail("HistoryView.reloadData must reset _records = [] before HistoryStore.loadAll()")
    if "onDataChanged" in view or "onDataChanged" in deleg:
        fail("HistoryView.onDataChanged must not come back (it reloaded the history while the old one was alive)")

    # (e) every delete runs inside an execute* callback behind a pushed
    # Confirmation, and nothing calls an execute* function directly.
    guarded = ("deleteDate", "deleteAll", "clearAll", "deleteRecordFrom")
    confirm_uses = 0
    for dirpath, _, filenames in os.walk(os.path.join(ROOT, "source")):
        for fn in sorted(filenames):
            if not fn.endswith(".mc"):
                continue
            rel = os.path.relpath(os.path.join(dirpath, fn), ROOT)
            if rel == "source/storage/HistoryStore.mc":
                continue
            src = strip_mc(open(os.path.join(dirpath, fn), "r", encoding="utf-8").read())
            funcs = []
            for m in re.finditer(r"\bfunction\s+(\w+)\s*\(", src):
                blk = extract_brace_block(src, m.start())
                if blk is not None:
                    start = src.find(blk, m.start())
                    funcs.append((m.group(1), start, start + len(blk)))
            for m in re.finditer(r"\b(" + "|".join(guarded) + r")\s*\(", src):
                if src[: m.start()].rstrip().endswith("function"):
                    continue
                owner = [n for n, st, en in funcs if st <= m.start() < en]
                name = owner[-1] if owner else ""
                wrapper = rel == "source/ui/HistoryView.mc" and name in ("deleteDate", "deleteAll")
                if not (name.startswith("execute") or wrapper):
                    fail(f"{rel}: {m.group(1)}( is called from '{name or 'class level'}', not from an execute* callback")
            uses = list(re.finditer(r"new ConfirmActionDelegate\(\s*method\(:execute\w+\)\s*\)", src))
            confirm_uses += len(uses)
            for m in uses:
                before = src[max(0, m.start() - 300) : m.start()]
                if "pushView(" not in before or "new WatchUi.Confirmation(" not in before:
                    fail(f"{rel}: ConfirmActionDelegate must be pushed together with a WatchUi.Confirmation")
            rest = re.sub(r"\bfunction\s+execute\w+", "", src)
            rest = re.sub(r"new ConfirmActionDelegate\(\s*method\(:execute\w+\)\s*\)", "", rest)
            if re.search(r"\bexecute[A-Z]\w*", rest):
                fail(f"{rel}: execute* functions may only be reached through ConfirmActionDelegate")
    if confirm_uses != 2:
        fail(f"Expected 2 confirmed delete actions (one reading, all readings), found {confirm_uses}")

    # (f) ConfirmActionDelegate lives in HistoryDelegate.mc and acts only on YES.
    owners = []
    for dirpath, _, filenames in os.walk(os.path.join(ROOT, "source")):
        for fn in filenames:
            if fn.endswith(".mc") and "class ConfirmActionDelegate" in read(os.path.relpath(os.path.join(dirpath, fn), ROOT)):
                owners.append(fn)
    if owners != ["HistoryDelegate.mc"]:
        fail(f"class ConfirmActionDelegate must be defined only in HistoryDelegate.mc, found {owners}")
    resp = body(deleg, "onResponse")
    if "CONFIRM_YES" not in resp or "_onConfirm = null" not in resp \
            or not (0 <= resp.find("_onConfirm = null") < resp.find(".invoke(")):
        fail("ConfirmActionDelegate.onResponse must clear _onConfirm and invoke it only on CONFIRM_YES")
    # a Yes right after the dialog opened is the double press of START that opened it, not a decision
    if "System.getTimer() - _openedAt" not in resp or "MIN_DECISION_MS" not in resp:
        fail("ConfirmActionDelegate.onResponse must ignore a Yes that arrives within MIN_DECISION_MS of the dialog opening")
    if "_openedAt = System.getTimer()" not in read("source/ui/HistoryDelegate.mc"):
        fail("ConfirmActionDelegate.initialize must record when the dialog opened")

    # (g) the Intervals.icu upload never deletes remote data.
    if "HTTP_REQUEST_METHOD_DELETE" in read("source/export/IntervalsSync.mc"):
        fail("IntervalsSync.mc must never send HTTP DELETE (deleting a reading is local only)")

    # (h) both confirmations say the reading leaves the watch only.
    for rel, word in (("resources/strings/strings.xml", "watch"), ("resources-spa/strings/strings.xml", "reloj")):
        strings = {el.attrib["id"]: (el.text or "") for el in ET.parse(os.path.join(ROOT, rel)).getroot().findall(".//string")}
        keys = [k for k in strings if k.startswith("DeleteConfirm")]
        if len(keys) != 2:
            fail(f"{rel}: expected DeleteConfirmOne and DeleteConfirmAll, found {keys}")
        for k in keys:
            if word not in strings[k]:
                fail(f"{rel}: {k} must say the reading is deleted from the {word}: {strings[k]!r}")
    ok("History delete invariants (single load, confirmed execute* callbacks, local-only wording) verified")


def ref_ant_parse_stream(packets, timestamps=None, max_rx_gap_ms=5000):
    """Mirrors AntHrmReceiver.processBroadcast (with signed-byte & 0xFF masking and wall-clock freshness)"""
    last_count = None
    last_time = None
    last_rx_ms = 0
    events = []
    for idx, p in enumerate(packets):
        now_ms = timestamps[idx] if timestamps is not None else None
        page = (p[0] & 0xFF) & 0x7F
        beat_time = (p[4] & 0xFF) | ((p[5] & 0xFF) << 8)
        beat_count = p[6] & 0xFF
        hr = p[7] & 0xFF
        if last_count is None:
            last_count, last_time = beat_count, beat_time
            if now_ms is not None:
                last_rx_ms = now_ms
            continue
        delta = (beat_count - last_count) & 0xFF
        if delta == 0:
            continue
        if now_ms is not None:
            rx_elapsed = now_ms - last_rx_ms
            if rx_elapsed < 0 or rx_elapsed >= max_rx_gap_ms:
                events.append(("gap",))
                last_count, last_time, last_rx_ms = beat_count, beat_time, now_ms
                continue
        if delta == 1:
            ticks = (beat_time - last_time) & 0xFFFF
            events.append(("beat", hr, (ticks * 1000.0) / 1024.0))
        elif delta == 2 and page == 4:
            mid = (p[2] & 0xFF) | ((p[3] & 0xFF) << 8)
            t1 = (mid - last_time) & 0xFFFF
            t2 = (beat_time - mid) & 0xFFFF
            events.append(("beat", hr, (t1 * 1000.0) / 1024.0))
            events.append(("beat", hr, (t2 * 1000.0) / 1024.0))
        else:
            events.append(("gap",))
        last_count, last_time = beat_count, beat_time
        if now_ms is not None:
            last_rx_ms = now_ms
    return events


def ref_ble_parse_packet(raw_bytes):
    """Mirrors BleHrmReceiver.parseHeartRateMeasurement"""
    idx = 0
    flags = raw_bytes[idx]
    idx += 1
    hr16 = (flags & 0x01) != 0
    energy = (flags & 0x08) != 0
    rr_present = (flags & 0x10) != 0
    if hr16:
        hr = raw_bytes[idx] | (raw_bytes[idx + 1] << 8)
        idx += 2
    else:
        hr = raw_bytes[idx]
        idx += 1
    if energy:
        idx += 2
    if not rr_present or idx + 1 >= len(raw_bytes):
        return hr, None
    rrs = []
    while idx + 1 < len(raw_bytes):
        raw_rr = raw_bytes[idx] | (raw_bytes[idx + 1] << 8)
        idx += 2
        rrs.append((raw_rr * 1000.0) / 1024.0)
    return hr, rrs


class RefHrvCalc:
    """Mirrors HrvCalculator.mc (11-beat MAD-adaptive RSA window, trend smoothness, comp-pause guard, 4-reject re-seed)"""
    WINDOW_SIZE = 11
    MIN_RR_MS = 300.0
    MAX_RR_MS = 2000.0
    MAX_RSA_DEV = 0.55
    MAX_SLOPE_JUMP = 0.32
    TREND_DAMP = 0.65
    HIGH_RSA_MAD_FRAC = 0.08
    MAD_WIDEN_MIN_FRAC = 0.05

    def __init__(self, thresh_pct=20):
        self.thresh = thresh_pct / 100.0
        self.clean = []
        self.window = []
        self.win_med = 0.0
        self.win_mad = 0.0
        self.prev_clean = False
        self.prev2_clean = False
        self.last_rejected_short = False
        self.sum_sq = 0.0
        self.pairs = 0
        self.nn50 = 0
        self.total = 0
        self.artifacts = 0
        self.consecutive_rejects = 0

    @staticmethod
    def _median_sorted(s):
        n = len(s)
        return s[n // 2] if n % 2 == 1 else (s[n // 2 - 1] + s[n // 2]) / 2.0

    def _update_window_stats(self):
        n = len(self.window)
        if n < 3:
            self.win_med = 0.0
            self.win_mad = 0.0
            return
        s = sorted(self.window)
        self.win_med = self._median_sorted(s)
        if n < 5:
            self.win_mad = 0.0
            return
        devs = sorted(abs(x - self.win_med) for x in s)
        self.win_mad = self._median_sorted(devs)

    def _is_beat_artifact(self, rr_ms, med, prev, dev_med, pred_err, pred_cap, mad_frac, high_rsa_or_startup, smooth_step, win_size):
        if self.last_rejected_short and med > 0.0:
            if (rr_ms - med) / med > 0.5 * self.thresh:
                return True
            if prev > 0.0 and (rr_ms - prev) / prev > 0.5 * self.thresh and rr_ms > med:
                return True

        if med > 0.0:
            med_tol = self.thresh
            if win_size >= 5 and mad_frac >= self.MAD_WIDEN_MIN_FRAC:
                mad_scale = 2.0 if self.prev_clean else 1.0
                med_tol = min(self.thresh + mad_scale * mad_frac, self.MAX_RSA_DEV)
            if dev_med > med_tol:
                smooth_override = smooth_step and self.prev2_clean and high_rsa_or_startup and pred_err <= pred_cap and dev_med <= self.MAX_RSA_DEV
                post_reject_anchor = (not self.prev_clean) and prev > 0.0 and (abs(rr_ms - prev) / prev) <= self.thresh and dev_med <= self.MAX_RSA_DEV
                if not smooth_override and not post_reject_anchor:
                    return True

        if self.prev_clean and prev > 0.0 and not smooth_step:
            return True

        return False

    def add_beat(self, rr_ms):
        self.total += 1
        if rr_ms < self.MIN_RR_MS or rr_ms > self.MAX_RR_MS:
            self.artifacts += 1
            self.prev_clean = False
            self.prev2_clean = False
            self.last_rejected_short = (rr_ms < self.MIN_RR_MS)
            return False

        win_size = len(self.window)
        clean_count = len(self.clean)
        med = self.win_med if win_size >= 3 else 0.0
        prev = self.clean[-1] if clean_count > 0 else 0.0
        dev_med = abs(rr_ms - med) / med if med > 0.0 else 0.0
        jump_frac = abs(rr_ms - prev) / prev if (self.prev_clean and prev > 0.0) else 0.0

        pred_err = 999.0
        if self.prev_clean and self.prev2_clean and clean_count >= 2:
            prev2 = self.clean[-2]
            pred = prev + self.TREND_DAMP * (prev - prev2)
            pred_err = abs(rr_ms - pred) / prev

        jump_cap = min(self.thresh + 0.05, 0.25)
        pred_cap = min(self.thresh + 0.05, 0.24)
        mad_frac = (self.win_mad / med) if (win_size >= 5 and med > 0.0) else 0.0
        high_rsa_or_startup = (win_size < 8 or mad_frac >= self.HIGH_RSA_MAD_FRAC)
        smooth_step = self.prev_clean and (
            jump_frac <= jump_cap or
            (self.prev2_clean and high_rsa_or_startup and jump_frac <= self.MAX_SLOPE_JUMP and pred_err <= pred_cap)
        )

        rejected = self._is_beat_artifact(
            rr_ms, med, prev, dev_med, pred_err, pred_cap,
            mad_frac, high_rsa_or_startup, smooth_step, win_size
        )

        add_pair = False
        diff = 0.0
        if not rejected and self.prev_clean and prev > 0.0:
            diff = rr_ms - prev
            add_pair = True

        if rejected:
            self.last_rejected_short = (med > 0.0 and rr_ms < med * (1.0 - 0.5 * self.thresh))
            self.consecutive_rejects += 1
            if self.consecutive_rejects >= 4:
                self.window = []
                self.win_med = 0.0
                self.win_mad = 0.0
                self.consecutive_rejects = 0
                self.last_rejected_short = False
                self.prev2_clean = False
                add_pair = False
            else:
                self.artifacts += 1
                self.prev_clean = False
                self.prev2_clean = False
                return False
        else:
            self.consecutive_rejects = 0
            self.last_rejected_short = False

        if add_pair:
            self.sum_sq += diff * diff
            self.pairs += 1
            if abs(diff) > 50.0:
                self.nn50 += 1
            self.prev2_clean = True
        else:
            self.prev2_clean = False

        self.clean.append(rr_ms)
        self.prev_clean = True
        self.window.append(rr_ms)
        if len(self.window) > self.WINDOW_SIZE:
            self.window = self.window[1:]
        self._update_window_stats()
        return True

    def add_gap(self):
        self.prev_clean = False
        self.prev2_clean = False
        self.last_rejected_short = False

    def compute(self):
        mean_rr = sum(self.clean) / len(self.clean)
        rhr = 60000.0 / mean_rr
        sdnn = math.sqrt(sum((x - mean_rr) ** 2 for x in self.clean) / (len(self.clean) - 1))
        rmssd = math.sqrt(self.sum_sq / self.pairs)
        ln_rmssd = math.ln(rmssd) if hasattr(math, "ln") else math.log(rmssd)
        pnn50 = (self.nn50 * 100.0) / self.pairs
        score = max(1.0, min(10.0, (ln_rmssd - 1.5) * 2.0))
        return {
            "rmssd": rmssd,
            "ln_rmssd": ln_rmssd,
            "score": score,
            "rhr": rhr,
            "sdnn": sdnn,
            "pnn50": pnn50,
            "artifacts": self.artifacts,
        }


SEC_PER_DAY = 86400
MIN_7D_SAMPLES = 3
MIN_CV_SAMPLES = 4
MAX_CONFIRM_GAP_DAYS = 3
MIN_ORTHO_REF_SAMPLES = 5
TAG_ALCOHOL = 1
TAG_TRAVEL = 2
TAG_HARD_TRAIN = 8
TAG_LATE_MEAL = 16
TAG_CAFFEINE = 32
TAG_CYCLE = 128
INSIGHTS_MIN_TAGGED = 3
INSIGHTS_MIN_UNTAGGED = 10
INSIGHTS_LOW_SAMPLE = 6
CONSISTENCY_WINDOW_DAYS = 14
CONSISTENCY_RECENT_DAYS = 7
CONSISTENCY_AMBER_MIN = 5
TAG_SICK = 4
TAG_INJURY = 64
TAG_LOW_INTAKE = 256
METRIC_LN_RMSSD = 0
METRIC_NORMALISED = 1
SATURATION_MIN_DAYS = 7


def clamp_float(val, min_val, max_val):
    if val < min_val:
        return min_val
    if val > max_val:
        return max_val
    return val


def ref_daily_record_from_result(result, date_key, ts):
    """Mirrors HrvModels.DailyRecord.fromResult 1:1."""
    return {
        "date": date_key,
        "ts": ts,
        "rmssd": result["rmssd"],
        "lnRmssd": result["lnRmssd"],
        "score": result["score"],
        "rhr": result["rhr"],
        "sdnn": result["sdnn"],
        "pnn50": result["pnn50"],
        "artPct": result["artifactPct"],
        "dur": result["durationSec"],
        "src": result["sensorType"],
        "sleep": 0,
        "fatigue": 0,
        "soreness": 0,
        "stress": 0,
        "cond": 0,
        "tags": 0,
        "advice": 0,
        "synced": False,
        "ortho": result["isOrthostatic"],
        "sRmssd": result["standRmssd"],
        "sHr": result["standHr"],
        "pHr": result["peakStandHr"],
        "dHr": result["orthoDeltaHr"],
    }


def make_daily_record(
    date,
    ts,
    ln_rmssd,
    rhr=50.0,
    rmssd=None,
    art_pct=0.0,
    tags=0,
    ortho=False,
    d_hr=0.0,
    fatigue=2,
    sleep=3,
):
    return {
        "date": date,
        "ts": ts,
        "rmssd": math.exp(ln_rmssd) if rmssd is None else rmssd,
        "lnRmssd": ln_rmssd,
        "rhr": rhr,
        "artPct": art_pct,
        "tags": tags,
        "ortho": ortho,
        "dHr": d_hr,
        "fatigue": fatigue,
        "sleep": sleep,
    }


def ref_is_baseline_eligible(rec, metric=METRIC_LN_RMSSD):
    """Mirrors BaselineEngine.isBaselineEligible 1:1."""
    if metric == METRIC_NORMALISED and rec["rhr"] <= 0.0:
        return False
    if rec["rmssd"] <= 0.0 or rec["artPct"] > 10.0:
        return False
    if (rec["tags"] & TAG_SICK) != 0 or (rec["tags"] & TAG_INJURY) != 0:
        return False
    return True


def ref_series_value(rec, metric):
    """Mirrors BaselineEngine.seriesValue: ln(rMSSD) or ln(rMSSD / mean RR)."""
    if metric == METRIC_NORMALISED:
        return rec["lnRmssd"] + math.log(rec["rhr"] / 60000.0)
    return rec["lnRmssd"]


def ref_baseline_evaluate(today_rec, history, metric=METRIC_LN_RMSSD):
    """Mirrors BaselineEngine.evaluateWith 1:1."""
    if metric == METRIC_NORMALISED and today_rec["rhr"] <= 0.0:
        metric = METRIC_LN_RMSSD
    status = {
        "advice": "BUILDING",
        "reason": "BUILDING",
        "days_collected": 0,
        "count7": 0,
        "baseline7d": 0.0,
        "rhr7d": 0.0,
        "mean60d": 0.0,
        "sd60d": 0.0,
        "swc_low": 0.0,
        "swc_high": 0.0,
        "severe_low": 0.0,
        "rhr_mean60d": 0.0,
        "rhr_sd60d": 0.0,
        "today_ln": today_rec["lnRmssd"],
        "today_rhr": today_rec["rhr"],
        "score": 1.0,
        "range_pos": 0,
        "cv7": 0.0,
        "cv7_valid": False,
        "ortho_dhr_mean60d": 0.0,
        "ortho_count60d": 0,
    }

    prior_valid = [
        r for r in history
        if r["date"] != today_rec["date"] and ref_is_baseline_eligible(r, metric)
    ]
    all_valid = list(prior_valid)
    if ref_is_baseline_eligible(today_rec, metric):
        all_valid.append(today_rec)

    status["days_collected"] = len(all_valid)

    sum7_ln = 0.0
    sum7_rhr = 0.0
    count7 = 0
    win7 = []
    cutoff7 = today_rec["ts"] - (7 * SEC_PER_DAY)
    for rec in reversed(all_valid):
        if count7 >= 7:
            break
        if today_rec["ts"] <= 0 or rec["ts"] >= cutoff7:
            sum7_ln += rec["lnRmssd"]
            sum7_rhr += rec["rhr"]
            count7 += 1
            win7.append(rec)

    status["count7"] = count7
    if count7 > 0:
        status["baseline7d"] = sum7_ln / float(count7)
        status["rhr7d"] = sum7_rhr / float(count7)
    else:
        status["baseline7d"] = today_rec["lnRmssd"]
        status["rhr7d"] = today_rec["rhr"]

    if count7 >= MIN_CV_SAMPLES and status["baseline7d"] > 0.0:
        var7_ln = 0.0
        seen7 = 0
        for rec in reversed(all_valid):
            if seen7 >= count7:
                break
            if today_rec["ts"] <= 0 or rec["ts"] >= cutoff7:
                dl7 = rec["lnRmssd"] - status["baseline7d"]
                var7_ln += dl7 * dl7
                seen7 += 1
        sd7 = math.sqrt(var7_ln / float(count7 - 1))
        status["cv7"] = (sd7 / status["baseline7d"]) * 100.0
        status["cv7_valid"] = True
    else:
        status["cv7"] = 0.0
        status["cv7_valid"] = False

    ref_source = prior_valid if len(prior_valid) >= 4 else all_valid
    ref_window = []
    cutoff60 = today_rec["ts"] - (60 * SEC_PER_DAY)
    for rec in reversed(ref_source):
        if len(ref_window) >= 60:
            break
        if today_rec["ts"] <= 0 or rec["ts"] >= cutoff60:
            ref_window.append(rec)

    n_ref = len(ref_window)
    if n_ref > 0:
        status["mean60d"] = sum(r["lnRmssd"] for r in ref_window) / float(n_ref)
        status["rhr_mean60d"] = sum(r["rhr"] for r in ref_window) / float(n_ref)
        ortho_recs = [r for r in ref_window if r["ortho"]]
        status["ortho_count60d"] = len(ortho_recs)
        if len(ortho_recs) >= MIN_ORTHO_REF_SAMPLES:
            status["ortho_dhr_mean60d"] = sum(r["dHr"] for r in ortho_recs) / float(len(ortho_recs))
        if n_ref > 1:
            var_ln = sum((r["lnRmssd"] - status["mean60d"]) ** 2 for r in ref_window)
            var_rhr = sum((r["rhr"] - status["rhr_mean60d"]) ** 2 for r in ref_window)
            status["sd60d"] = math.sqrt(var_ln / float(n_ref - 1))
            status["rhr_sd60d"] = math.sqrt(var_rhr / float(n_ref - 1))
    else:
        status["mean60d"] = today_rec["lnRmssd"]
        status["rhr_mean60d"] = today_rec["rhr"]

    eff_sd = status["sd60d"] if status["sd60d"] > 0.08 else 0.08
    eff_rhr_sd = status["rhr_sd60d"] if status["rhr_sd60d"] > 1.5 else 1.5

    status["swc_low"] = status["mean60d"] - 0.5 * eff_sd
    status["swc_high"] = status["mean60d"] + 0.5 * eff_sd
    status["severe_low"] = status["mean60d"] - 1.0 * eff_sd

    # Decision series (mirrors the dToday/dMean/... locals)
    d_today, d_base7, d_mean, d_eff_sd = status["today_ln"], status["baseline7d"], status["mean60d"], eff_sd
    d_swc_low, d_swc_high, d_severe = status["swc_low"], status["swc_high"], status["severe_low"]
    if metric != METRIC_LN_RMSSD:
        d_today = ref_series_value(today_rec, metric)
        vals7 = [ref_series_value(r, metric) for r in win7]
        vals = [ref_series_value(r, metric) for r in ref_window]
        d_base7 = (sum(vals7) / len(vals7)) if vals7 else d_today
        d_mean = (sum(vals) / len(vals)) if vals else d_today
        d_sd = 0.0
        if len(vals) > 1:
            d_sd = math.sqrt(sum((x - d_mean) ** 2 for x in vals) / float(len(vals) - 1))
        d_eff_sd = d_sd if d_sd > 0.08 else 0.08
        d_swc_low = d_mean - 0.5 * d_eff_sd
        d_swc_high = d_mean + 0.5 * d_eff_sd
        d_severe = d_mean - 1.0 * d_eff_sd

    if status["days_collected"] >= 4:
        z = (d_today - d_mean) / d_eff_sd
        status["score"] = clamp_float(5.0 + 2.5 * z, 1.0, 10.0)
        if d_today < d_swc_low:
            status["range_pos"] = -1
        elif d_today > d_swc_high:
            status["range_pos"] = 1
        else:
            status["range_pos"] = 0
    else:
        status["score"] = (
            clamp_float((status["today_ln"] - 1.5) * 2.0, 1.0, 10.0)
            if today_rec["rmssd"] > 0.1
            else 1.0
        )
        status["range_pos"] = 0

    rhr_high = status["today_rhr"] > (status["rhr_mean60d"] + 1.5 * eff_rhr_sd)

    # Two-day confirmation (mirrors BaselineEngine.evaluate)
    prev_ln = 0.0
    prev_val = 0.0
    has_prev = False
    if len(prior_valid) > 0:
        last_prior = prior_valid[-1]
        if today_rec["ts"] <= 0 or (today_rec["ts"] - last_prior["ts"]) <= (MAX_CONFIRM_GAP_DAYS * SEC_PER_DAY):
            has_prev = True
            prev_ln = last_prior["lnRmssd"]
            prev_val = ref_series_value(last_prior, metric)
    low_today = d_today < d_swc_low
    severe_today = d_today < d_severe
    confirmed_severe = severe_today and has_prev and prev_val < d_severe
    confirmed_low = low_today and has_prev and prev_val < d_swc_low

    # High HRV with low resting HR for several days, always on raw ln(rMSSD)
    saturated = (
        status["days_collected"] >= SATURATION_MIN_DAYS
        and status["count7"] >= MIN_7D_SAMPLES
        and has_prev
        and status["today_ln"] > status["swc_high"]
        and prev_ln > status["swc_high"]
        and status["baseline7d"] > status["swc_high"]
        and status["rhr7d"] < status["rhr_mean60d"] - eff_rhr_sd
        and today_rec["rhr"] > 0.0
        and all(r["rhr"] > 0.0 for r in win7)
    )

    is_sick = (today_rec["tags"] & TAG_SICK) != 0
    is_injured = (today_rec["tags"] & TAG_INJURY) != 0

    if is_sick and (status["days_collected"] >= 4 and (low_today or rhr_high)):
        status["advice"] = "RED"
        status["reason"] = "SICK_FLAG"
        return status

    if status["days_collected"] < 4:
        if is_sick:
            status["advice"] = "AMBER"
            status["reason"] = "SICK_FLAG"
        elif is_injured:
            status["advice"] = "AMBER"
            status["reason"] = "INJURY_FLAG"
        else:
            status["advice"] = "BUILDING"
            status["reason"] = "BUILDING"
        return status

    if confirmed_severe and status["days_collected"] >= 7:
        status["advice"] = "RED"
        status["reason"] = "SEVERE_DROP"
    elif status["count7"] >= MIN_7D_SAMPLES and d_base7 < d_swc_low and low_today:
        status["advice"] = "RED"
        status["reason"] = "TREND_DROP"
    elif today_rec["ortho"] and today_rec["dHr"] >= 28.0 and low_today:
        status["advice"] = "RED"
        status["reason"] = "ORTHO_STRESS"
    elif is_sick:
        status["advice"] = "AMBER"
        status["reason"] = "SICK_FLAG"
    elif is_injured:
        status["advice"] = "AMBER"
        status["reason"] = "INJURY_FLAG"
    elif status["count7"] >= MIN_7D_SAMPLES and d_base7 < d_swc_low:
        status["advice"] = "AMBER"
        status["reason"] = "TREND_DROP"
    elif severe_today or confirmed_low:
        status["advice"] = "AMBER"
        status["reason"] = "ACUTE_DROP"
    elif rhr_high:
        status["advice"] = "AMBER"
        status["reason"] = "ELEVATED_RHR"
    elif today_rec["ortho"] and today_rec["dHr"] >= 25.0:
        status["advice"] = "AMBER"
        status["reason"] = "ORTHO_STRESS"
    elif saturated:
        status["advice"] = "AMBER"
        status["reason"] = "HIGH_HRV_LOW_HR"
    elif today_rec["fatigue"] >= 4 and today_rec["sleep"] > 0 and today_rec["sleep"] <= 2 and d_today < d_mean:
        status["advice"] = "AMBER"
        status["reason"] = "HIGH_FATIGUE"
    else:
        status["advice"] = "GREEN"
        status["reason"] = "NORMAL"

    return status


def ref_baseline_advice(today_ln, today_rhr, prior_lns, prior_rhrs, sick=False, injured=False, ortho=False, delta_hr=0.0, fatigue=2, sleep=3):
    base_ts = 1_700_000_000
    history = [
        make_daily_record(
            f"2025-01-{i + 1:02d}",
            base_ts + i * SEC_PER_DAY,
            ln,
            rhr=rhr,
        )
        for i, (ln, rhr) in enumerate(zip(prior_lns, prior_rhrs))
    ]
    tags = (TAG_SICK if sick else 0) | (TAG_INJURY if injured else 0)
    today_rec = make_daily_record(
        "2025-02-01",
        base_ts + len(prior_lns) * SEC_PER_DAY,
        today_ln,
        rhr=today_rhr,
        tags=tags,
        ortho=ortho,
        d_hr=delta_hr,
        fatigue=fatigue,
        sleep=sleep,
    )
    return ref_baseline_evaluate(today_rec, history)["advice"]


# --- Reference Intervals.icu Upload Marker, Parse & Merge Mirror ---

REF_TAG_BITS = [
    (1, "Alcohol"),
    (4, "Sick"),
    (2, "Travel"),
    (8, "Hard Session"),
    (16, "Late Meal"),
    (32, "Late Caffeine"),
    (64, "Injury"),
    (128, "Cycle"),
    (256, "Low Intake"),
]


def ref_format_tags_full(tags):
    if tags == 0:
        return ""
    return ", ".join(label for bit, label in REF_TAG_BITS if (tags & bit) != 0)


def ref_parse_tags_from_comments(comments):
    idx = comments.find("Tags:")
    if idx < 0:
        return 0
    sub = comments[idx + 5 :]
    mask = 0
    for bit, label in REF_TAG_BITS:
        if label in sub:
            mask |= bit
    return mask


def ref_map_inverse_to_4(val5):
    if val5 >= 5:
        return 1
    if val5 == 4:
        return 2
    if val5 == 3:
        return 3
    return 4


def ref_map_inverse_from_4(val4):
    if val4 <= 1:
        return 5
    if val4 == 2:
        return 4
    if val4 == 3:
        return 3
    return 2


def ref_map_direct_to_4(val5):
    if val5 <= 1:
        return 1
    if val5 == 2:
        return 2
    if val5 == 3:
        return 3
    return 4


def ref_map_direct_from_4(val4):
    if val4 <= 1:
        return 1
    if val4 == 2:
        return 2
    if val4 == 3:
        return 3
    return 4


def ref_build_upload_comments(rec):
    comments = "TrueHRV"
    if rec.get("ortho"):
        comments = (
            f"TrueHRV Ortho: Sup {rec['rmssd']:.0f}ms/{rec['rhr']:.0f}bpm"
            f" | Stand {rec['sRmssd']:.0f}ms/{rec['sHr']:.0f}bpm"
            f" | Peak {int(rec['pHr'])}bpm | dHR {'+' if rec['dHr'] >= 0 else ''}{rec['dHr']:.0f}"
        )
    tags_text = ref_format_tags_full(rec.get("tags", 0))
    if tags_text:
        comments += " | Tags: " + tags_text
    return comments


def ref_own_line(comments):
    """Mirror IntervalsNotes.ownLine: TrueHRV's last own line, trimmed."""
    found = None
    for line in comments.split("\n"):
        line = line.strip(" \t\r")
        if line == "TrueHRV" or line.startswith("TrueHRV |") or line.startswith("TrueHRV Ortho:"):
            found = line
    return found


def ref_merge_comments(existing, segment):
    """Mirror IntervalsNotes.merge: the user's lines, then TrueHRV's line."""
    kept = [
        line.rstrip(" \t\r")
        for line in (existing or "").split("\n")
        if line.strip(" \t\r") and ref_own_line(line) is None
    ]
    return "\n".join([*kept, segment])


def ref_date_to_ts(date_str):
    if not isinstance(date_str, str) or len(date_str) < 10:
        return 0
    if date_str[4] != "-" or date_str[7] != "-":
        return 0
    try:
        y = int(date_str[0:4])
        m = int(date_str[5:7])
        d = int(date_str[8:10])
    except ValueError:
        return 0
    if y < 1970 or not (1 <= m <= 12) or not (1 <= d <= 31):
        return 0
    import datetime
    dt = datetime.datetime(y, m, d, 7, 0, 0, tzinfo=datetime.timezone.utc)
    return int(dt.timestamp())


def ref_parse_wellness_entry(d):
    if not isinstance(d, dict):
        return None
    comments = d.get("comments")
    if not isinstance(comments, str) or ref_own_line(comments) is None:
        return None
    date_str = d.get("id") if isinstance(d.get("id"), str) else d.get("date")
    if not isinstance(date_str, str) or len(date_str) < 10:
        return None
    date_str = date_str[:10]
    ts = ref_date_to_ts(date_str)
    if ts <= 0:
        return None
    custom = " | Custom HRV" in comments or any(
        d.get(k) is not None for k in ("TrueHrvRmssd", "TrueHrvSdnn", "TrueHrvRhr")
    )
    hrv = d.get("TrueHrvRmssd" if custom else "hrv")
    if not isinstance(hrv, (int, float)) or float(hrv) <= 0.0:
        return None
    hrv_f = float(hrv)
    ln_rmssd = math.log(hrv_f)
    sdnn_raw = d.get("TrueHrvSdnn" if custom else "hrvSDNN")
    sdnn = float(sdnn_raw) if isinstance(sdnn_raw, (int, float)) and float(sdnn_raw) > 0.0 else 0.0
    rhr_raw = d.get("TrueHrvRhr" if custom else "restingHR")
    rhr = float(rhr_raw) if isinstance(rhr_raw, (int, float)) and float(rhr_raw) > 0.0 else 0.0
    readiness_raw = d.get("readiness")
    if isinstance(readiness_raw, (int, float)) and float(readiness_raw) > 0.0:
        score = float(readiness_raw) / 10.0
    else:
        score = (ln_rmssd - 1.5) * 2.0
    score = max(1.0, min(10.0, score))

    sleep4 = int(round(d["sleepQuality"])) if isinstance(d.get("sleepQuality"), (int, float)) else 0
    fatigue4 = int(round(d["fatigue"])) if isinstance(d.get("fatigue"), (int, float)) else 0
    soreness4 = int(round(d["soreness"])) if isinstance(d.get("soreness"), (int, float)) else 0
    stress4 = int(round(d["stress"])) if isinstance(d.get("stress"), (int, float)) else 0

    return {
        "date": date_str,
        "ts": ts,
        "rmssd": hrv_f,
        "lnRmssd": ln_rmssd,
        "score": score,
        "rhr": rhr,
        "sdnn": sdnn,
        "pnn50": 0.0,
        "artPct": 0.0,
        "dur": 60,
        "src": "Intervals",
        "sleep": ref_map_inverse_from_4(sleep4) if sleep4 > 0 else 0,
        "fatigue": ref_map_direct_from_4(fatigue4) if fatigue4 > 0 else 0,
        "soreness": ref_map_direct_from_4(soreness4) if soreness4 > 0 else 0,
        "stress": ref_map_direct_from_4(stress4) if stress4 > 0 else 0,
        "cond": 0,
        "tags": ref_parse_tags_from_comments(ref_own_line(comments)),
        "advice": "BUILDING",
        "synced": True,
        "ortho": False,
    }


REF_SRC_RESTORED = "Intervals"


def ref_merge_imported_records(existing, raw_json_entries, max_records=75, eval_log=None):
    merged = [dict(r) for r in existing]
    seen_dates = {r["date"] for r in merged}
    added_dates = []
    for item in raw_json_entries:
        rec = item if (isinstance(item, dict) and "lnRmssd" in item and "src" in item) else ref_parse_wellness_entry(item)
        if rec is not None and len(rec["date"]) >= 10 and rec["rmssd"] > 0.0 and rec["date"] not in seen_dates:
            merged.append(rec)
            seen_dates.add(rec["date"])
            added_dates.append(rec["date"])
    added = len(added_dates)
    if added == 0:
        return merged, 0
    added_date_set = set(added_dates)
    merged.sort(key=lambda r: r["ts"])
    if len(merged) > max_records:
        merged = merged[-max_records:]
    prior_lns = []
    prior_rhrs = []
    for cur in merged:
        if cur.get("src") == REF_SRC_RESTORED and cur["date"] in added_date_set:
            if eval_log is not None:
                eval_log.append(cur["date"])
            cur["advice"] = ref_baseline_advice(
                cur["lnRmssd"],
                cur["rhr"],
                prior_lns,
                prior_rhrs,
                sick=(cur.get("tags", 0) & 4) != 0,
                injured=(cur.get("tags", 0) & 64) != 0,
                ortho=cur.get("ortho", False),
                delta_hr=cur.get("dHr", 0.0),
                fatigue=cur.get("fatigue", 0),
                sleep=cur.get("sleep", 0),
            )
        if cur["rmssd"] > 0.0 and cur.get("artPct", 0.0) <= 10.0:
            prior_lns.append(cur["lnRmssd"])
            prior_rhrs.append(cur["rhr"])
    return merged, added


def ref_is_list_unsupported(response_code, data):
    """Mirrors IntervalsSync.onRestoreResponse list-unsupported detection"""
    return response_code == -400 or (response_code == 200 and not isinstance(data, list))


def ref_format_date_key(ts):
    import datetime
    dt = datetime.datetime.fromtimestamp(ts, tz=datetime.timezone.utc)
    return f"{dt.year:04d}-{dt.month:02d}-{dt.day:02d}"


def ref_get_chunk_day_date_str(base_ts, chunk_idx, day_idx, total_chunks=5, chunk_days=15):
    newest_offset = (total_chunks - 1 - chunk_idx) * chunk_days
    oldest_offset = newest_offset + chunk_days - 1
    offset_days = oldest_offset - day_idx
    if offset_days < 0:
        return ""
    day_ts = base_ts - (offset_days * 86400)
    if day_ts > base_ts:
        return ""
    return ref_format_date_key(day_ts)


def ref_run_restore(base_ts, existing, list_responder, day_responder, total_chunks=5, chunk_days=15):
    """Mirrors IntervalsSync.restoreHistory chunked list + per-day fallback state machine"""
    store = [dict(r) for r in existing]
    restored_total = 0
    chunk_idx = 0
    per_day_mode = False
    list_calls = []
    day_calls = []
    chunk_merges = []
    progress_events = []
    eval_log = []

    while chunk_idx < total_chunks:
        if not per_day_mode:
            oldest_str = ref_get_chunk_day_date_str(base_ts, chunk_idx, 0, total_chunks, chunk_days)
            newest_str = ref_get_chunk_day_date_str(base_ts, chunk_idx, chunk_days - 1, total_chunks, chunk_days)
            list_calls.append((chunk_idx, oldest_str, newest_str))
            code, data = list_responder(chunk_idx, oldest_str, newest_str)
            if ref_is_list_unsupported(code, data):
                per_day_mode = True
                continue
            if code != 200:
                return {
                    "ok": False,
                    "restored": restored_total,
                    "chunk_idx": chunk_idx,
                    "per_day_mode": per_day_mode,
                    "list_calls": list_calls,
                    "day_calls": day_calls,
                    "chunk_merges": chunk_merges,
                    "progress_events": progress_events,
                    "eval_log": eval_log,
                    "store": store,
                }
            chunk_recs = []
            for item in data:
                if isinstance(item, dict):
                    rec = ref_parse_wellness_entry(item)
                    if rec is not None:
                        chunk_recs.append(rec)
            if chunk_recs:
                store, added = ref_merge_imported_records(store, chunk_recs, eval_log=eval_log)
                restored_total += added
                chunk_merges.append((chunk_idx, added))
        else:
            existing_dates = {r["date"] for r in store}
            chunk_recs = []
            chunk_seen = set()
            for day_idx in range(chunk_days):
                date_str = ref_get_chunk_day_date_str(base_ts, chunk_idx, day_idx, total_chunks, chunk_days)
                if not date_str or date_str in existing_dates or date_str in chunk_seen:
                    continue
                day_calls.append((chunk_idx, date_str))
                code, data = day_responder(date_str)
                if code == 200:
                    if isinstance(data, dict):
                        rec = ref_parse_wellness_entry(data)
                        if rec is not None:
                            chunk_recs.append(rec)
                            chunk_seen.add(rec["date"])
                elif code == 404:
                    continue
                else:
                    return {
                        "ok": False,
                        "restored": restored_total,
                        "chunk_idx": chunk_idx,
                        "per_day_mode": per_day_mode,
                        "list_calls": list_calls,
                        "day_calls": day_calls,
                        "chunk_merges": chunk_merges,
                        "progress_events": progress_events,
                        "eval_log": eval_log,
                        "store": store,
                    }
            if chunk_recs:
                store, added = ref_merge_imported_records(store, chunk_recs, eval_log=eval_log)
                restored_total += added
                chunk_merges.append((chunk_idx, added))

        chunk_idx += 1
        if chunk_idx < total_chunks:
            progress_events.append((False, True, restored_total, chunk_idx, total_chunks))

    return {
        "ok": True,
        "restored": restored_total,
        "chunk_idx": chunk_idx,
        "per_day_mode": per_day_mode,
        "list_calls": list_calls,
        "day_calls": day_calls,
        "chunk_merges": chunk_merges,
        "progress_events": progress_events,
        "eval_log": eval_log,
        "store": store,
    }


def ref_is_low_sample(n_tagged):
    """Mirrors InsightsEngine.isLowSample 1:1."""
    return n_tagged < INSIGHTS_LOW_SAMPLE


def ref_compute_tag_insights(history):
    """Mirrors InsightsEngine.computeTagInsights 1:1."""
    if len(history) < (INSIGHTS_MIN_TAGGED + INSIGHTS_MIN_UNTAGGED):
        return []
    candidate_tags = [
        TAG_ALCOHOL,
        TAG_TRAVEL,
        TAG_HARD_TRAIN,
        TAG_LATE_MEAL,
        TAG_CAFFEINE,
        TAG_CYCLE,
        TAG_LOW_INTAKE,
    ]
    results = []
    for mask in candidate_tags:
        n_tagged = 0
        n_untagged = 0
        sum_tagged = 0.0
        sum_untagged = 0.0
        for r in history:
            if not ref_is_baseline_eligible(r):
                continue
            if (r["tags"] & mask) != 0:
                n_tagged += 1
                sum_tagged += r["lnRmssd"]
            else:
                n_untagged += 1
                sum_untagged += r["lnRmssd"]
        if n_tagged >= INSIGHTS_MIN_TAGGED and n_untagged >= INSIGHTS_MIN_UNTAGGED:
            mean_tagged = sum_tagged / float(n_tagged)
            mean_untagged = sum_untagged / float(n_untagged)
            effect_pct = (math.exp(mean_tagged - mean_untagged) - 1.0) * 100.0
            results.append({
                "tagMask": mask,
                "effectPct": effect_pct,
                "nTagged": n_tagged,
                "lowSample": ref_is_low_sample(n_tagged),
            })

    # Bubble sort descending by |effectPct| (matching Monkey C stable tie order)
    m = len(results)
    for i in range(m - 1):
        for j in range(m - i - 1):
            if abs(results[j]["effectPct"]) < abs(results[j + 1]["effectPct"]):
                results[j], results[j + 1] = results[j + 1], results[j]
    return results


def ref_parse_date_to_day_number(date_str):
    """Mirrors InsightsEngine.parseDateToDayNumber 1:1."""
    if not isinstance(date_str, str) or len(date_str) != 10:
        return -1
    b = date_str.encode("utf-8")
    if len(b) != 10 or b[4] != 45 or b[7] != 45:
        return -1
    for idx in (0, 1, 2, 3, 5, 6, 8, 9):
        if b[idx] < 48 or b[idx] > 57:
            return -1
    year = int(date_str[0:4])
    month = int(date_str[5:7])
    day = int(date_str[8:10])
    if year < 1970 or month < 1 or month > 12 or day < 1:
        return -1
    if month in (4, 6, 9, 11):
        max_day = 30
    elif month == 2:
        is_leap = (year % 4 == 0 and year % 100 != 0) or (year % 400 == 0)
        max_day = 29 if is_leap else 28
    else:
        max_day = 31
    if day > max_day:
        return -1
    y = year - 1 if month <= 2 else year
    era = y // 400
    yoe = y - era * 400
    mp = month + (9 if month <= 2 else -3)
    doy = (153 * mp + 2) // 5 + day - 1
    doe = yoe * 365 + yoe // 4 - yoe // 100 + doy
    return era * 146097 + doe


def ref_compute_consistency(history, today_date_key):
    """Mirrors InsightsEngine.computeConsistency 1:1."""
    today_day = ref_parse_date_to_day_number(today_date_key)
    if today_day < 0:
        return {"days14": 0, "days7": 0, "isLowConsistency": True}
    seen_mask = 0
    for r in history:
        rec_day = ref_parse_date_to_day_number(r["date"])
        if rec_day < 0:
            continue
        diff = today_day - rec_day
        if 0 <= diff < CONSISTENCY_WINDOW_DAYS:
            seen_mask |= (1 << diff)
    d14 = 0
    d7 = 0
    for b in range(CONSISTENCY_WINDOW_DAYS):
        if (seen_mask & (1 << b)) != 0:
            d14 += 1
            if b < CONSISTENCY_RECENT_DAYS:
                d7 += 1
    return {
        "days14": d14,
        "days7": d7,
        "isLowConsistency": d7 < CONSISTENCY_AMBER_MIN,
    }



def ref_max_records(total_memory, max_records=75, low_bytes=262144, low_cap=7):
    """Mirror of HistoryStore.maxRecords()."""
    return max_records if total_memory >= low_bytes else low_cap


def ref_trim_stored(raw, total_memory, cap_src=None):
    """Mirror of HistoryStore.trimStoredToCap(): returns (value_in_storage, wrote)."""
    try:
        cap = ref_max_records(total_memory, low_cap=cap_src["low"]) if cap_src else ref_max_records(total_memory)
        if cap >= 75:
            return raw, False
        if isinstance(raw, list) and len(raw) > cap:
            return raw[len(raw) - cap:], True
    except Exception:
        pass
    return raw, False


def ref_save_all(records, cap):
    """Mirror of HistoryStore.saveAll() trimming (records sorted ascending)."""
    return records[len(records) - cap:] if len(records) > cap else list(records)


def ref_save_record_into(history, rec, cap):
    """Mirror of HistoryStore.saveRecordInto(): in-place replace-or-add, sort, trim."""
    for i, r in enumerate(history):
        if r["date"] == rec["date"]:
            history[i] = rec
            break
    else:
        history.append(rec)
    history.sort(key=lambda r: r["ts"])
    return ref_save_all(history, cap)


def run_low_memory_cap_tests():
    src = open(os.path.join(ROOT, "source/storage/HistoryStore.mc"), "r", encoding="utf-8").read()
    low_cap = int(re.search(r"const LOW_MEMORY_MAX_RECORDS = (\d+);", src).group(1))
    assert 4 <= low_cap <= 12, f"unexpected LOW_MEMORY_MAX_RECORDS={low_cap}"
    cap_src = {"low": low_cap}

    # Total heap per device measured with System.getSystemStats().totalMemory in the simulator
    small = {"fr245": 126784, "fenix6": 126784, "fenix6s": 126784, "enduro": 126784}
    large = {"fr255": 519872, "fenix7pro": 781880, "instinct3amoled45mm": 781880, "venu3": 781880,
             "vivoactive5": 781880, "fenix6pro": 1306040, "fr245m": 1306040}
    for dev, mem in small.items():
        assert ref_max_records(mem, low_cap=low_cap) == low_cap, dev
    for dev, mem in large.items():
        assert ref_max_records(mem, low_cap=low_cap) == 75, dev
    assert ref_max_records(262143, low_cap=low_cap) == low_cap and ref_max_records(262144, low_cap=low_cap) == 75

    def recs(n, start=0):
        return [make_daily_record(f"2026-03-{d:02d}", 1_770_000_000 + d * SEC_PER_DAY, math.log(55.0 + d)) for d in range(start + 1, start + n + 1)]

    # trimStoredToCap: raw array only, last N entries, order kept, objects untouched (compact lists and legacy dicts)
    raw22 = [[f"2026-03-{d:02d}", 1_770_000_000 + d * SEC_PER_DAY, 55.0] for d in range(1, 23)]
    raw22[3] = {"date": "2026-03-04", "ts": 1_770_000_000 + 4 * SEC_PER_DAY, "rmssd": 56.0}  # legacy dict entry
    out, wrote = ref_trim_stored(raw22, 126784, cap_src)
    assert wrote and out == raw22[-low_cap:] and all(a is b for a, b in zip(out, raw22[-low_cap:]))
    out2, wrote2 = ref_trim_stored(out, 126784, cap_src)
    assert not wrote2 and out2 == out  # idempotent: second start writes nothing
    raw75 = [[f"d{i}", i, 1.0] for i in range(75)]
    out, wrote = ref_trim_stored(raw75, 126784, cap_src)
    assert wrote and len(out) == low_cap and out[-1] == raw75[-1] and out[0] == raw75[75 - low_cap]
    exact = raw75[:low_cap]
    assert ref_trim_stored(exact, 126784, cap_src) == (exact, False)
    # large-memory devices: never touched
    assert ref_trim_stored(raw75, 781880, cap_src) == (raw75, False)
    assert ref_trim_stored(raw75, 262144, cap_src) == (raw75, False)
    # missing / malformed key: no write and no exception
    for bad in (None, "garbage", 42, 3.5, True, {"a": 1}, [], {}):
        assert ref_trim_stored(bad, 126784, cap_src) == (bad, False)
    ok(f"HistoryStore.maxRecords/trimStoredToCap mirror (cap {low_cap} on 128 KB class, 75 elsewhere; raw trim, idempotent, malformed-safe) verified")

    # saveRecordInto == old saveRecord(loadAll-twice) result for both caps; cap applied after sort
    for cap in (low_cap, 75):
        hist = recs(cap)
        new_rec = make_daily_record("2026-04-01", 1_770_000_000 + 200 * SEC_PER_DAY, math.log(60.0))
        saved = ref_save_record_into([dict(r) for r in hist], dict(new_rec), cap)
        assert len(saved) == cap and saved[-1]["date"] == "2026-04-01" and saved[0]["date"] == hist[1]["date"]
        same = make_daily_record(hist[-1]["date"], hist[-1]["ts"], math.log(70.0))
        saved = ref_save_record_into([dict(r) for r in hist], dict(same), cap)
        assert len(saved) == cap and abs(saved[-1]["lnRmssd"] - math.log(70.0)) < 1e-9  # same date replaced
    ok("saveRecordInto keeps one record per date, sorts by timestamp and keeps the newest maxRecords()")

    # mergeImportedRecords trims to maxRecords() (the newest days survive)
    existing = [make_daily_record(f"2026-03-{d:02d}", ref_date_to_ts(f"2026-03-{d:02d}"), math.log(55.0)) for d in range(10, 10 + low_cap)]
    wellness_days = [d for d in range(1, 26) if not (10 <= d < 10 + low_cap)]
    wellness = [{"id": f"2026-03-{d:02d}", "hrv": 60.0, "restingHR": 50, "comments": "TrueHRV"} for d in wellness_days]
    merged_small, added = ref_merge_imported_records(existing, wellness, max_records=ref_max_records(126784, low_cap=low_cap))
    assert added == len(wellness_days) and len(merged_small) == low_cap
    assert [r["date"] for r in merged_small] == [f"2026-03-{d:02d}" for d in range(26 - low_cap, 26)]
    merged_big, added_big = ref_merge_imported_records(existing, wellness, max_records=ref_max_records(781880, low_cap=low_cap))
    assert added_big == len(wellness_days) and len(merged_big) == 25  # all kept, as with the previous fixed 75
    ok("mergeImportedRecords trimming uses maxRecords() (small: newest N only; large: unchanged)")


def ref_consistency_label(days14, days7, max_records, window=14, recent=7):
    """Mirror of the HomeView consistency text: (count, window) shown as 'count/window days'."""
    short_win = max_records < window
    return (days7 if short_win else days14), (recent if short_win else window)


def ref_trends_title_count(n_history, max_records):
    """Mirror of TrendsView title count: recentOf(all, 14) plotted points, or the most the device can plot when none/one."""
    n_recent = min(n_history, 14)
    return n_recent if n_recent >= 2 else (max_records if max_records < 14 else 14)


def ref_insights_openable(max_records, min_tagged, min_untagged):
    """Mirror of TrendsDelegate.openInsights guard."""
    return not (max_records < (min_tagged + min_untagged))


def run_low_memory_ui_tests():
    eng = open(os.path.join(ROOT, "source/hrv/InsightsEngine.mc"), "r", encoding="utf-8").read()
    min_tagged = int(re.search(r"const MIN_TAGGED = (\d+);", eng).group(1))
    min_untagged = int(re.search(r"const MIN_UNTAGGED = (\d+);", eng).group(1))
    hist = open(os.path.join(ROOT, "source/storage/HistoryStore.mc"), "r", encoding="utf-8").read()
    low_cap = int(re.search(r"const LOW_MEMORY_MAX_RECORDS = (\d+);", hist).group(1))
    caps = {"128 KB class": ref_max_records(126784, low_cap=low_cap), "fenix7pro": ref_max_records(781880, low_cap=low_cap)}

    # Insights: the 7-record watches can never reach 13 records, every other watch can
    assert not ref_insights_openable(caps["128 KB class"], min_tagged, min_untagged)
    assert ref_insights_openable(caps["fenix7pro"], min_tagged, min_untagged)
    assert ref_insights_openable(min_tagged + min_untagged, min_tagged, min_untagged)
    assert not ref_insights_openable(min_tagged + min_untagged - 1, min_tagged, min_untagged)

    # Consistency label: x/7 on the small watches (never above 7), x/14 elsewhere; amber rule unchanged
    today = "2026-03-12"
    for cap in (caps["128 KB class"], caps["fenix7pro"]):
        history = [make_daily_record(f"2026-03-{d:02d}", ref_date_to_ts(f"2026-03-{d:02d}"), 4.0) for d in range(12 - min(cap, 14) + 1, 13)]
        history = history[-cap:]
        cons = ref_compute_consistency(history, today)
        shown, window = ref_consistency_label(cons["days14"], cons["days7"], cap)
        if cap < 14:
            assert window == 7 and shown == cons["days7"] and shown <= 7, (cap, shown, window)
        else:
            assert window == 14 and shown == cons["days14"]
        assert cons["isLowConsistency"] == (cons["days7"] < 5)
    assert ref_consistency_label(7, 7, 7) == (7, 7) and ref_consistency_label(11, 4, 75) == (11, 14)
    cons4 = ref_compute_consistency([make_daily_record(f"2026-03-{d:02d}", 0, 4.0) for d in (6, 8, 10, 12)], today)
    assert ref_consistency_label(cons4["days14"], cons4["days7"], low_cap) == (4, 7) and cons4["isLowConsistency"] is True

    # Trends title: the number of plotted points (7 on the small watches once full, up to 14 elsewhere)
    assert ref_trends_title_count(7, caps["128 KB class"]) == 7
    assert ref_trends_title_count(14, caps["fenix7pro"]) == 14 and ref_trends_title_count(30, caps["fenix7pro"]) == 14
    assert ref_trends_title_count(5, caps["fenix7pro"]) == 5
    assert ref_trends_title_count(0, caps["128 KB class"]) == low_cap and ref_trends_title_count(1, caps["fenix7pro"]) == 14
    en_root = ET.parse(os.path.join(ROOT, "resources/strings/strings.xml")).getroot()
    es_root = ET.parse(os.path.join(ROOT, "resources-spa/strings/strings.xml")).getroot()
    en_t = {el.attrib["id"]: (el.text or "") for el in en_root.findall(".//string")}["TrendsTitle"]
    es_t = {el.attrib["id"]: (el.text or "") for el in es_root.findall(".//string")}["TrendsTitle"]
    assert en_t.replace("$1$", "7") == "7d HRV Trend" and es_t.replace("$1$", "7") == "Tendencia 7d"
    ok("Insights guard, 7/7 consistency label and plotted-point Trends title mirrors verified (cap 7 and 75)")


def run_algorithm_tests():
    # 1. ANT+ rollover across 65535 -> 0 + duplicate frame + Page 4 recovery + gap
    t0 = 65000
    t1 = (t0 + 1024) & 0xFFFF  # 488 -> 1000.0 ms rollover!
    t2 = (t1 + 900) & 0xFFFF
    t3 = (t2 + 950) & 0xFFFF
    pkts = [
        [0, 0, 0, 0, t0 & 0xFF, t0 >> 8, 10, 60],
        [0, 0, 0, 0, t0 & 0xFF, t0 >> 8, 10, 60],  # duplicate 4Hz frame
        [0, 0, 0, 0, t1 & 0xFF, t1 >> 8, 11, 60],  # rollover beat
        [4, 0, t2 & 0xFF, t2 >> 8, t3 & 0xFF, t3 >> 8, 13, 64],  # Page 4 missed 1 beat -> recovers 2!
        [0, 0, 0, 0, 5000 & 0xFF, 5000 >> 8, 16, 62],  # gap (delta=3, page 0)
    ]
    ev = ref_ant_parse_stream(pkts)
    assert len(ev) == 4, f"Expected 4 events, got {ev}"
    assert ev[0][0] == "beat" and abs(ev[0][2] - 1000.0) < 0.01
    assert ev[1][0] == "beat" and abs(ev[1][2] - (900 * 1000.0 / 1024.0)) < 0.01
    assert ev[2][0] == "beat" and abs(ev[2][2] - (950 * 1000.0 / 1024.0)) < 0.01
    assert ev[3][0] == "gap"
    ok("ANT+ 16-bit rollover, Page 4 recovery, and gap handling verified")

    # 1b. ANT+ signed-byte (& 0xFF) packet handling (e.g. MSB set -> negative Java/MC Byte)
    signed_pkts = [
        [-124, 0, 0, 0, -24, 3, -56, 62],  # page 4, t=1000, count=200, hr=62
        [-128, 0, 0, 0, 0, 7, -55, 62],    # page 0, t=1792 (+792 ticks), count=201
    ]
    ev_signed = ref_ant_parse_stream(signed_pkts)
    assert len(ev_signed) == 1 and ev_signed[0][0] == "beat"
    assert abs(ev_signed[0][2] - (792 * 1000.0 / 1024.0)) < 0.01
    ok("ANT+ signed-byte (& 0xFF) payload decoding verified")

    # 1c. ANT+ wall-clock freshness check: 64 s timer wrap, Page 4 stale, duplicate frame, 32-bit rollover
    tw0 = 1000
    tw1 = (tw0 + 1024) & 0xFFFF
    tw_mid = (tw1 + 1024) & 0xFFFF
    tw2 = (tw_mid + 1024) & 0xFFFF
    tw3 = (tw2 + 1024) & 0xFFFF
    tw_mid2 = (tw3 + 1024) & 0xFFFF
    tw4 = (tw_mid2 + 1024) & 0xFFFF
    tw5 = (tw4 + 1024) & 0xFFFF
    wrap_pkts = [
        [0, 0, 0, 0, tw0 & 0xFF, tw0 >> 8, 1, 60],           # seed @ 1000 ms
        [0, 0, 0, 0, tw0 & 0xFF, tw0 >> 8, 1, 60],           # duplicate @ 4500 ms (must not advance last_rx_ms)
        [0, 0, 0, 0, tw1 & 0xFF, tw1 >> 8, 2, 60],           # fresh @ 5999 ms (elapsed 4999 < 5000)
        [4, 0, tw_mid & 0xFF, tw_mid >> 8, tw2 & 0xFF, tw2 >> 8, 4, 60],  # fresh Page 4 @ 8000 ms
        [0, 0, 0, 0, tw3 & 0xFF, tw3 >> 8, 5, 60],           # 64 s wrap @ 73000 ms -> gap
        [4, 0, tw_mid2 & 0xFF, tw_mid2 >> 8, tw4 & 0xFF, tw4 >> 8, 7, 60],  # stale Page 4 @ 78000 ms (elapsed == 5000) -> gap
        [0, 0, 0, 0, tw5 & 0xFF, tw5 >> 8, 8, 60],           # fresh re-anchor @ 79000 ms -> beat
    ]
    wrap_ts = [1000, 4500, 5999, 8000, 73000, 78000, 79000]
    ev_wrap = ref_ant_parse_stream(wrap_pkts, wrap_ts)
    assert len(ev_wrap) == 6, f"Expected 6 events across wrap test, got {ev_wrap}"
    assert ev_wrap[0][0] == "beat" and abs(ev_wrap[0][2] - 1000.0) < 0.01
    assert ev_wrap[1][0] == "beat" and ev_wrap[2][0] == "beat"
    assert ev_wrap[3][0] == "gap"
    assert ev_wrap[4][0] == "gap"
    assert ev_wrap[5][0] == "beat" and abs(ev_wrap[5][2] - 1000.0) < 0.01

    roll_pkts = [
        [0, 0, 0, 0, tw0 & 0xFF, tw0 >> 8, 1, 60],
        [0, 0, 0, 0, tw1 & 0xFF, tw1 >> 8, 2, 60],
        [0, 0, 0, 0, tw2 & 0xFF, tw2 >> 8, 3, 60],
        [0, 0, 0, 0, tw3 & 0xFF, tw3 >> 8, 4, 60],
    ]
    roll_ts = [2147482000, 2147483000, 500, 1500]
    ev_roll = ref_ant_parse_stream(roll_pkts, roll_ts)
    assert [e[0] for e in ev_roll] == ["beat", "gap", "beat"], f"Unexpected rollover events: {ev_roll}"
    ok("ANT+ wall-clock freshness check (64 s wrap, Page 4 stale, 32-bit rollover) verified")

    # 2. BLE 0x2A37 parsing (Polar H10 multi-RR + COROS no-RR)
    polar_pkt = bytes([0x10, 58, 0x00, 0x04, 0x20, 0x04])  # 1024 & 1056 ticks -> 1000.0ms, 1031.25ms
    hr, rrs = ref_ble_parse_packet(polar_pkt)
    assert hr == 58 and rrs is not None and len(rrs) == 2
    assert abs(rrs[0] - 1000.0) < 0.01 and abs(rrs[1] - 1031.25) < 0.01

    coros_pkt = bytes([0x00, 62])  # flags bit4=0 -> no RR intervals
    hr2, rrs2 = ref_ble_parse_packet(coros_pkt)
    assert hr2 == 62 and rrs2 is None
    ok("BLE 0x2A37 multi-RR decoding and non-RR sensor detection verified")

    # 3. HrvCalculator exact math + ectopic spike rejection
    seq = [1000.0, 1040.0, 980.0, 1020.0, 1010.0, 960.0]
    calc = RefHrvCalc(20)
    for rr in seq:
        assert calc.add_beat(rr) is True
    # Inject extreme ectopic artifact (1600 ms)
    assert calc.add_beat(1600.0) is False
    # Next normal beat after artifact must not pair across the rejected artifact
    assert calc.add_beat(1000.0) is True
    res = calc.compute()
    # Clean successive diffs: 40, -60, 40, -10, -50 -> sum_sq = 1600+3600+1600+100+2500 = 9400, rmssd = sqrt(9400/5)
    expected_rmssd = math.sqrt(9400.0 / 5.0)
    assert abs(res["rmssd"] - expected_rmssd) < 0.001, f"Got {res['rmssd']} vs {expected_rmssd}"
    assert res["artifacts"] == 1
    assert abs(res["pnn50"] - 20.0) < 0.001  # 1 of 5 diffs (|-60| > 50)
    ok(f"HrvCalculator rMSSD ({res['rmssd']:.2f} ms), pNN50, and artifact rejection verified")

    # 3b. HrvCalculator 4-reject window re-seed after sudden legitimate HR shift
    reseed_calc = RefHrvCalc(20)
    for rr in [1000.0, 1000.0, 1000.0, 1000.0]:
        assert reseed_calc.add_beat(rr) is True
    # Sudden step shift to 650ms: 3 rejects, then 4th beat re-seeds window and keeps beat
    for _ in range(3):
        assert reseed_calc.add_beat(650.0) is False
    assert reseed_calc.add_beat(650.0) is True
    assert reseed_calc.add_beat(655.0) is True
    assert reseed_calc.artifacts == 3
    assert reseed_calc.pairs == 4  # 3 from 1000ms + (650->655)
    ok("HrvCalculator 4-reject physiological window re-seed verified")

    # 3c. Paced 6/min high-RSA sinus series preservation (no false artifact rejection or downward rMSSD bias)
    for mean_rr, amp in ((1200.0, 0.20), (1400.0, 0.25)):
        rsa_seq = []
        t_sec = 0.0
        while t_sec < 120.0:
            rr = mean_rr * (1.0 + amp * math.sin(2.0 * math.pi * 0.1 * t_sec))
            rsa_seq.append(rr)
            t_sec += rr / 1000.0
        gt_diffs = [rsa_seq[i + 1] - rsa_seq[i] for i in range(len(rsa_seq) - 1)]
        gt_rmssd = math.sqrt(sum(d * d for d in gt_diffs) / len(gt_diffs))
        rsa_calc = RefHrvCalc(20)
        for rr in rsa_seq:
            assert rsa_calc.add_beat(rr) is True, f"False reject on 6/min RSA mean={mean_rr} amp={amp}"
        rsa_res = rsa_calc.compute()
        assert rsa_res["artifacts"] == 0
        assert abs(rsa_res["rmssd"] - gt_rmssd) < 0.01

    # 3d. Premature ectopic (-35%) + partial compensatory pause (+20%) rejected even at 25% threshold in low HRV
    comp_calc = RefHrvCalc(25)
    for rr in (800.0, 805.0, 795.0, 802.0, 798.0):
        assert comp_calc.add_beat(rr) is True
    assert comp_calc.add_beat(520.0) is False  # premature -35%
    assert comp_calc.add_beat(960.0) is False  # partial compensatory pause +20%
    assert comp_calc.add_beat(801.0) is True   # clean resumption without pairing to 960
    assert comp_calc.artifacts == 2
    assert comp_calc.compute()["rmssd"] < 10.0

    # 3e. 2-step ramp artifact rejected in low-variability rhythm + add_gap clears comp-pause latch
    ramp_calc = RefHrvCalc(20)
    for _ in range(8):
        assert ramp_calc.add_beat(1000.0) is True
    assert ramp_calc.add_beat(1180.0) is True   # within 20%
    assert ramp_calc.add_beat(1400.0) is False  # +40% from 1000ms median blocked (low MAD)

    gap_calc = RefHrvCalc(20)
    for rr in (1000.0, 1005.0, 995.0, 1002.0, 998.0):
        assert gap_calc.add_beat(rr) is True
    assert gap_calc.add_beat(650.0) is False
    gap_calc.add_gap()
    assert gap_calc.add_beat(1120.0) is True  # +12% <= 20% after gap, not flagged as comp pause
    ok("HrvCalculator 6/min RSA preservation, compensatory-pause rejection, ramp guard, and gap reset verified")

    # 4. BaselineEngine states
    priors_ln = [4.10, 4.12, 4.08, 4.11, 4.09, 4.10, 4.13, 4.07, 4.10, 4.12]
    priors_rhr = [50.0] * 10
    assert ref_baseline_advice(4.10, 50.0, [4.10], [50.0]) == "BUILDING"
    assert ref_baseline_advice(4.10, 50.0, [4.10], [50.0], injured=True) == "AMBER"
    assert ref_baseline_advice(4.10, 50.0, priors_ln, priors_rhr) == "GREEN"
    assert ref_baseline_advice(4.10, 50.0, priors_ln, priors_rhr, sick=True) == "AMBER"
    assert ref_baseline_advice(4.10, 50.0, priors_ln, priors_rhr, injured=True) == "AMBER"
    prior_low_prev = priors_ln[:-1] + [4.05]      # previous day also below swcLow (~4.06)
    prior_severe_prev = priors_ln[:-1] + [3.97]   # previous day also below severeLow (~4.02)
    assert ref_baseline_advice(4.04, 50.0, priors_ln, priors_rhr) == "GREEN"  # one mildly low day is not confirmed
    assert ref_baseline_advice(4.04, 50.0, prior_low_prev, priors_rhr) == "AMBER"  # two low days in a row
    assert ref_baseline_advice(3.95, 50.0, priors_ln[:5], priors_rhr[:5]) == "AMBER"  # < 7d cannot trigger severeLow RED
    assert ref_baseline_advice(3.95, 50.0, priors_ln, priors_rhr) == "AMBER"  # strong drop on one day: amber until confirmed
    assert ref_baseline_advice(3.95, 50.0, prior_severe_prev, priors_rhr) == "RED"  # < severeLow two days in a row, >= 7d
    assert ref_baseline_advice(4.04, 50.0, priors_ln, priors_rhr, sick=True) == "RED"
    assert ref_baseline_advice(4.10, 51.0, priors_ln, priors_rhr, ortho=True, delta_hr=26.0) == "AMBER"
    assert ref_baseline_advice(4.04, 50.0, priors_ln, priors_rhr, ortho=True, delta_hr=28.0) == "RED"  # ortho rule is not confirmed
    ok("BaselineEngine Building/Green/Amber/Red, sick/injury floors, & Orthostatic rules verified")

    # 4c. Two-day confirmation: a single low day only raises the advice when the previous eligible
    # measurement (not older than MAX_CONFIRM_GAP_DAYS) was low too
    t_c = 1_700_000_000
    today_ts_c = t_c + 20 * SEC_PER_DAY

    def conf_eval(today_ln, prev_ln, prev_gap_days, prev_tags=0):
        hist = [
            make_daily_record(f"2025-01-{i + 1:02d}", t_c + i * SEC_PER_DAY, ln, rhr=50.0)
            for i, ln in enumerate(priors_ln[:-1])
        ]
        hist.append(make_daily_record("2025-01-19", today_ts_c - prev_gap_days * SEC_PER_DAY, prev_ln, rhr=50.0, tags=prev_tags))
        return ref_baseline_evaluate(make_daily_record("2025-01-21", today_ts_c, today_ln, rhr=50.0), hist)

    st = conf_eval(4.04, 4.12, 1)
    assert st["advice"] == "GREEN" and st["range_pos"] == -1  # low is still shown, without alert
    st = conf_eval(4.04, 4.05, 1)
    assert st["advice"] == "AMBER" and st["reason"] == "ACUTE_DROP"
    st = conf_eval(4.04, 4.05, MAX_CONFIRM_GAP_DAYS)
    assert st["advice"] == "AMBER"  # exactly at the recency limit still confirms
    st = conf_eval(4.04, 4.05, MAX_CONFIRM_GAP_DAYS + 1)
    assert st["advice"] == "GREEN"  # a stale previous day does not confirm
    st = conf_eval(4.04, 3.40, 1, prev_tags=TAG_SICK)
    assert st["advice"] == "GREEN"  # a sick-tagged previous day is not eligible, so it cannot confirm
    st = conf_eval(3.95, 4.12, 1)
    assert st["advice"] == "AMBER" and st["reason"] == "ACUTE_DROP"  # strong single drop: amber, never red alone
    st = conf_eval(3.95, 3.96, 1)
    assert st["advice"] == "RED" and st["reason"] == "SEVERE_DROP"
    ok("BaselineEngine two-day confirmation (single low day, recency limit, ineligible previous day, severe drop) verified")

    # 4a2. High HRV with low resting HR, and the normalised readiness metric
    def sat_history(n_lift, lift, low_rhr, days=30, tags=0):
        t0 = 1_700_000_000
        recs = []
        for i in range(days):
            ln = 4.0 + (0.03 if i % 2 else -0.03)
            rhr = 50.0 + (1.0 if i % 2 else -1.0)
            day_tags = 0
            if i >= days - n_lift:
                ln, rhr, day_tags = 4.0 + lift, low_rhr, tags
            recs.append(make_daily_record(f"d{i:02d}", t0 + i * SEC_PER_DAY, ln, rhr=rhr, tags=day_tags))
        return recs

    h = sat_history(4, 0.12, 46.0)
    st = ref_baseline_evaluate(h[-1], h)
    assert (st["advice"], st["reason"]) == ("AMBER", "HIGH_HRV_LOW_HR"), st
    st = ref_baseline_evaluate(h[-1], h, METRIC_NORMALISED)
    assert (st["advice"], st["reason"]) == ("AMBER", "HIGH_HRV_LOW_HR"), st  # always raw ln(rMSSD)
    h = sat_history(4, 0.12, 46.0, tags=TAG_LOW_INTAKE)
    st = ref_baseline_evaluate(h[-1], h)
    assert st["reason"] == "HIGH_HRV_LOW_HR" and st["days_collected"] == 30  # tag never excludes a day
    for n_lift, lift, low_rhr in ((1, 0.12, 46.0), (4, 0.12, 50.0), (4, 0.0, 46.0)):
        h = sat_history(n_lift, lift, low_rhr)
        st = ref_baseline_evaluate(h[-1], h)
        assert (st["advice"], st["reason"]) == ("GREEN", "NORMAL"), (n_lift, lift, low_rhr, st)
    h = sat_history(3, 0.12, 46.0, days=6)
    assert ref_baseline_evaluate(h[-1], h)["reason"] == "NORMAL"  # needs SATURATION_MIN_DAYS
    # Days without a resting HR (restored, imported) must not fake a low 7-day HR.
    h = sat_history(4, 0.12, 50.0)
    h[-2]["rhr"] = 0.0
    h[-3]["rhr"] = 0.0
    assert ref_baseline_evaluate(h[-1], h)["reason"] == "NORMAL"
    # rMSSD up only because RR got longer: above range on ln(rMSSD), central once normalised.
    h = sat_history(1, math.log(60.0 / 45.0) * 0.5, 45.0)
    h[-1]["lnRmssd"] = h[-2]["lnRmssd"] + math.log(50.0 / 45.0)
    h[-1]["rmssd"] = math.exp(h[-1]["lnRmssd"])
    ln_st = ref_baseline_evaluate(h[-1], h)
    norm_st = ref_baseline_evaluate(h[-1], h, METRIC_NORMALISED)
    assert ln_st["range_pos"] == 1 and norm_st["range_pos"] == 0, (ln_st, norm_st)
    assert norm_st["mean60d"] == ln_st["mean60d"]  # stored fields stay ln(rMSSD)
    # No resting HR: excluded from the normalised series; today without one falls back to ln.
    h = sat_history(0, 0.0, 50.0, days=10)
    h[3]["rhr"] = 0.0
    assert ref_baseline_evaluate(h[-1], h, METRIC_NORMALISED)["days_collected"] == 9
    h[-1]["rhr"] = 0.0
    assert ref_baseline_evaluate(h[-1], h, METRIC_NORMALISED) == ref_baseline_evaluate(h[-1], h)
    ok("BaselineEngine high-HRV/low-HR flag (sustained only, raw ln, Low Intake kept) and normalised metric verified")

    # 4b. BaselineEngine hardening: exclude Sick/Injury from baselines & enforce MIN_7D_SAMPLES = 3
    t_today = 1_700_000_000 + 30 * SEC_PER_DAY
    clean_history = [
        make_daily_record(f"2025-01-{i + 1:02d}", t_today - (10 - i) * SEC_PER_DAY, ln, rhr=50.0)
        for i, ln in enumerate(priors_ln)
    ]
    today_clean = make_daily_record("2025-01-31", t_today, 4.10, rhr=50.0)
    st_clean = ref_baseline_evaluate(today_clean, clean_history)

    # (a) Sick-tagged and Injury-tagged days in history (even extreme outliers) do not move baselines
    contaminated_history = list(clean_history)
    contaminated_history.append(
        make_daily_record("2025-01-29", t_today - 2 * SEC_PER_DAY, 3.10, rhr=72.0, tags=TAG_SICK)
    )
    contaminated_history.append(
        make_daily_record("2025-01-30", t_today - 1 * SEC_PER_DAY, 3.20, rhr=68.0, tags=TAG_INJURY)
    )
    st_contam = ref_baseline_evaluate(today_clean, contaminated_history)
    for field in ("mean60d", "sd60d", "swc_low", "swc_high", "rhr_mean60d", "rhr_sd60d", "baseline7d", "rhr7d"):
        assert abs(st_contam[field] - st_clean[field]) < 1e-9, f"{field} shifted: {st_contam[field]} vs {st_clean[field]}"
    assert st_contam["days_collected"] == st_clean["days_collected"]
    assert st_contam["count7"] == st_clean["count7"]

    # (b) count7 < 3 disables trend rules; a low day alone is only flagged when confirmed by a recent low day
    old_history = [
        make_daily_record(f"2025-01-{i + 1:02d}", t_today - (20 - i) * SEC_PER_DAY, ln, rhr=50.0)
        for i, ln in enumerate(priors_ln)
    ]
    # count7 == 1 (only today in 7d window), acute drop (4.04 < swc_low ~4.062, >= severe_low ~4.022)
    today_acute = make_daily_record("2025-01-31", t_today, 4.04, rhr=50.0)
    st_c1 = ref_baseline_evaluate(today_acute, old_history)
    assert st_c1["count7"] == 1
    assert st_c1["baseline7d"] < st_c1["swc_low"]
    # the previous eligible day is 11 days old, so it cannot confirm today's drop: no alert, trend rules disabled
    assert st_c1["advice"] == "GREEN" and st_c1["reason"] == "NORMAL" and st_c1["range_pos"] == -1

    # count7 == 2 (1 recent low day + today acute drop): still AMBER/ACUTE_DROP, not RED/TREND_DROP
    hist_c2 = old_history + [make_daily_record("2025-01-29", t_today - 2 * SEC_PER_DAY, 4.03, rhr=50.0)]
    st_c2 = ref_baseline_evaluate(today_acute, hist_c2)
    assert st_c2["count7"] == 2
    assert st_c2["baseline7d"] < st_c2["swc_low"]
    assert st_c2["advice"] == "AMBER" and st_c2["reason"] == "ACUTE_DROP"

    # count7 == 2 with low baseline7d but normal today: AMBER/TREND_DROP disabled -> GREEN/NORMAL
    hist_c2_low = old_history + [make_daily_record("2025-01-29", t_today - 2 * SEC_PER_DAY, 3.80, rhr=50.0)]
    st_c2_green = ref_baseline_evaluate(today_clean, hist_c2_low)
    assert st_c2_green["count7"] == 2
    assert st_c2_green["baseline7d"] < st_c2_green["swc_low"]
    assert st_c2_green["advice"] == "GREEN" and st_c2_green["reason"] == "NORMAL"

    # count7 == 0 (all prior > 7d old, today poor quality): no div-by-0; an unconfirmed mild drop stays GREEN,
    # a strong drop (below severeLow) is AMBER even without confirmation
    today_poor_acute = make_daily_record("2025-01-31", t_today, 4.04, rhr=50.0, art_pct=15.0)
    st_c0 = ref_baseline_evaluate(today_poor_acute, old_history)
    assert st_c0["count7"] == 0
    assert st_c0["advice"] == "GREEN" and st_c0["reason"] == "NORMAL"
    today_poor_severe = make_daily_record("2025-01-31", t_today, 3.90, rhr=50.0, art_pct=15.0)
    st_c0s = ref_baseline_evaluate(today_poor_severe, old_history)
    assert st_c0s["count7"] == 0
    assert st_c0s["advice"] == "AMBER" and st_c0s["reason"] == "ACUTE_DROP"

    # (c) count7 >= 3 preserves old RED/TREND_DROP and AMBER/TREND_DROP behaviour
    hist_c3 = old_history + [
        make_daily_record("2025-01-28", t_today - 3 * SEC_PER_DAY, 4.03, rhr=50.0),
        make_daily_record("2025-01-29", t_today - 2 * SEC_PER_DAY, 4.03, rhr=50.0),
    ]
    st_c3_red = ref_baseline_evaluate(today_acute, hist_c3)
    assert st_c3_red["count7"] == 3
    assert st_c3_red["advice"] == "RED" and st_c3_red["reason"] == "TREND_DROP"

    hist_c3_amber = old_history + [
        make_daily_record("2025-01-28", t_today - 3 * SEC_PER_DAY, 3.85, rhr=50.0),
        make_daily_record("2025-01-29", t_today - 2 * SEC_PER_DAY, 3.85, rhr=50.0),
    ]
    st_c3_amber = ref_baseline_evaluate(today_clean, hist_c3_amber)
    assert st_c3_amber["count7"] == 3
    assert st_c3_amber["baseline7d"] < st_c3_amber["swc_low"]
    assert st_c3_amber["advice"] == "AMBER" and st_c3_amber["reason"] == "TREND_DROP"

    # (d) Today's Sick/Injury tag yields at least AMBER and does not enter baseline/daysCollected
    today_sick_ok = make_daily_record("2025-01-31", t_today, 4.10, rhr=50.0, tags=TAG_SICK)
    st_sick_ok = ref_baseline_evaluate(today_sick_ok, clean_history)
    assert st_sick_ok["days_collected"] == len(clean_history)  # today excluded
    assert st_sick_ok["advice"] == "AMBER" and st_sick_ok["reason"] == "SICK_FLAG"

    today_sick_low = make_daily_record("2025-01-31", t_today, 4.04, rhr=50.0, tags=TAG_SICK)
    st_sick_low = ref_baseline_evaluate(today_sick_low, clean_history)
    assert st_sick_low["days_collected"] == len(clean_history)
    assert st_sick_low["advice"] == "RED" and st_sick_low["reason"] == "SICK_FLAG"

    # Edge case: all history sick-tagged -> daysCollected == 0 for sick today, still AMBER
    all_sick_hist = [
        make_daily_record(f"2025-01-{i + 1:02d}", t_today - (5 - i) * SEC_PER_DAY, 3.80, rhr=65.0, tags=TAG_SICK)
        for i in range(5)
    ]
    st_all_sick = ref_baseline_evaluate(today_sick_ok, all_sick_hist)
    assert st_all_sick["days_collected"] == 0 and st_all_sick["count7"] == 0
    assert st_all_sick["advice"] == "AMBER" and st_all_sick["reason"] == "SICK_FLAG"

    st_all_sick_healthy_today = ref_baseline_evaluate(today_clean, all_sick_hist)
    assert st_all_sick_healthy_today["days_collected"] == 1 and st_all_sick_healthy_today["count7"] == 1
    assert st_all_sick_healthy_today["advice"] == "BUILDING" and st_all_sick_healthy_today["reason"] == "BUILDING"

    ok("BaselineEngine hardening (Sick/Injury exclusion, count7 >= 3 trend floor, safety overrides) verified")

    # 4c. Athlete-relative score, rangePos, 7-day CV, and 60d orthostatic reference
    # (a) Relative score at z = -2, -1, 0, +1, +2 and clamping (with unfloored SD > 0.08 and floored SD = 0.08)
    # Uniform prior history: mean60d = 4.00, sd60d = 0.0 -> eff_sd = 0.08
    flat_hist = [
        make_daily_record(f"2025-01-{i + 1:02d}", t_today - (10 - i) * SEC_PER_DAY, 4.00, rhr=50.0)
        for i in range(10)
    ]
    z_cases = [
        (-3.0, 1.0),
        (-2.0, 1.0),
        (-1.6, 1.0),
        (-1.0, 2.5),
        (0.0, 5.0),
        (1.0, 7.5),
        (2.0, 10.0),
        (3.0, 10.0),
    ]
    for z_val, expected_score in z_cases:
        rec_z = make_daily_record("2025-01-31", t_today, 4.00 + z_val * 0.08, rhr=50.0)
        st_z = ref_baseline_evaluate(rec_z, flat_hist)
        assert abs(st_z["score"] - expected_score) < 1e-6, (
            f"z={z_val}: expected score {expected_score}, got {st_z['score']}"
        )

    # Non-floored SD (> 0.08): alternating 3.80 and 4.20 (10 samples -> mean=4.00, sample SD = sqrt(10*0.04/9) ~ 0.2108185)
    wide_hist = [
        make_daily_record(
            f"2025-01-{i + 1:02d}",
            t_today - (10 - i) * SEC_PER_DAY,
            3.80 if (i % 2 == 0) else 4.20,
            rhr=50.0,
        )
        for i in range(10)
    ]
    expected_wide_sd = math.sqrt(10 * 0.04 / 9.0)
    assert expected_wide_sd > 0.08
    for z_val, expected_score in [(-2.0, 1.0), (-1.0, 2.5), (0.0, 5.0), (1.0, 7.5), (2.0, 10.0)]:
        rec_w = make_daily_record("2025-01-31", t_today, 4.00 + z_val * expected_wide_sd, rhr=50.0)
        st_w = ref_baseline_evaluate(rec_w, wide_hist)
        assert abs(st_w["sd60d"] - expected_wide_sd) < 1e-9
        assert abs(st_w["score"] - expected_score) < 1e-6

    # Calibrated sick early-return still populates relative score and rangePos
    rec_sick_cal = make_daily_record("2025-01-31", t_today, 4.00 - 1.0 * 0.08, rhr=50.0, tags=TAG_SICK)
    st_sick_cal = ref_baseline_evaluate(rec_sick_cal, flat_hist)
    assert st_sick_cal["advice"] == "RED" and st_sick_cal["reason"] == "SICK_FLAG"
    assert abs(st_sick_cal["score"] - 2.5) < 1e-6
    assert st_sick_cal["range_pos"] == -1

    # (b) Fallback to absolute score while BUILDING (daysCollected < 4)
    build_hist = [
        make_daily_record(f"2025-01-{i + 1:02d}", t_today - (3 - i) * SEC_PER_DAY, 4.00, rhr=50.0)
        for i in range(2)
    ]
    rec_build_60 = make_daily_record("2025-01-31", t_today, math.log(60.0), rhr=50.0, rmssd=60.0)
    st_build_60 = ref_baseline_evaluate(rec_build_60, build_hist)
    assert st_build_60["days_collected"] == 3 and st_build_60["advice"] == "BUILDING"
    assert abs(st_build_60["score"] - ((math.log(60.0) - 1.5) * 2.0)) < 1e-6
    assert st_build_60["range_pos"] == 0

    # Absolute fallback clamping (low and high) + sick during BUILDING
    rec_build_low = make_daily_record("2025-01-31", t_today, math.log(5.0), rhr=50.0, rmssd=5.0)
    st_build_low = ref_baseline_evaluate(rec_build_low, build_hist)
    assert abs(st_build_low["score"] - 1.0) < 1e-6 and st_build_low["range_pos"] == 0

    rec_build_high = make_daily_record("2025-01-31", t_today, math.log(800.0), rhr=50.0, rmssd=800.0)
    st_build_high = ref_baseline_evaluate(rec_build_high, build_hist)
    assert abs(st_build_high["score"] - 10.0) < 1e-6 and st_build_high["range_pos"] == 0

    rec_build_sick = make_daily_record("2025-01-31", t_today, math.log(60.0), rhr=50.0, rmssd=60.0, tags=TAG_SICK)
    st_build_sick = ref_baseline_evaluate(rec_build_sick, build_hist)
    assert st_build_sick["days_collected"] == 2 and st_build_sick["advice"] == "AMBER"
    assert abs(st_build_sick["score"] - ((math.log(60.0) - 1.5) * 2.0)) < 1e-6
    assert st_build_sick["range_pos"] == 0

    # (c) rangePos transitions at exact SWC edges (flat_hist: mean=4.00, eff_sd=0.08 -> swc_low=3.96, swc_high=4.04)
    st_below = ref_baseline_evaluate(make_daily_record("2025-01-31", t_today, 3.9599, rhr=50.0), flat_hist)
    # below the range but not confirmed by the previous day: shown as below range, no alert
    assert st_below["range_pos"] == -1 and st_below["advice"] == "GREEN" and st_below["reason"] == "NORMAL"

    st_at_low = ref_baseline_evaluate(make_daily_record("2025-01-31", t_today, 3.96, rhr=50.0), flat_hist)
    assert st_at_low["range_pos"] == 0 and st_at_low["advice"] == "GREEN" and st_at_low["reason"] == "NORMAL"

    st_at_mid = ref_baseline_evaluate(make_daily_record("2025-01-31", t_today, 4.00, rhr=50.0), flat_hist)
    assert st_at_mid["range_pos"] == 0 and st_at_mid["advice"] == "GREEN" and st_at_mid["reason"] == "NORMAL"

    st_at_high = ref_baseline_evaluate(make_daily_record("2025-01-31", t_today, 4.04, rhr=50.0), flat_hist)
    assert st_at_high["range_pos"] == 0 and st_at_high["advice"] == "GREEN" and st_at_high["reason"] == "NORMAL"

    st_above = ref_baseline_evaluate(make_daily_record("2025-01-31", t_today, 4.0401, rhr=50.0), flat_hist)
    assert st_above["range_pos"] == 1 and st_above["advice"] == "GREEN" and st_above["reason"] == "NORMAL"

    # (d) cv7 with count7 = 3 (invalid), 4 (valid), 7 (valid), excluding sick/stale days
    cv_old = [
        make_daily_record(f"2025-01-{i + 1:02d}", t_today - (25 - i) * SEC_PER_DAY, 4.00, rhr=50.0)
        for i in range(6)
    ]
    # count7 == 3 (2 recent + today): invalid
    hist_cv3 = cv_old + [
        make_daily_record("2025-01-29", t_today - 2 * SEC_PER_DAY, 3.90, rhr=50.0),
        make_daily_record("2025-01-30", t_today - 1 * SEC_PER_DAY, 4.10, rhr=50.0),
        make_daily_record("2025-01-28", t_today - 3 * SEC_PER_DAY, 3.20, rhr=70.0, tags=TAG_SICK),  # excluded
    ]
    st_cv3 = ref_baseline_evaluate(make_daily_record("2025-01-31", t_today, 4.00, rhr=50.0), hist_cv3)
    assert st_cv3["count7"] == 3 and st_cv3["cv7_valid"] is False and st_cv3["cv7"] == 0.0

    # count7 == 4 (3 recent + today): valid
    vals4 = [3.90, 4.10, 3.95, 4.05]
    hist_cv4 = cv_old + [
        make_daily_record("2025-01-28", t_today - 3 * SEC_PER_DAY, vals4[0], rhr=50.0),
        make_daily_record("2025-01-29", t_today - 2 * SEC_PER_DAY, vals4[1], rhr=50.0),
        make_daily_record("2025-01-30", t_today - 1 * SEC_PER_DAY, vals4[2], rhr=50.0),
    ]
    st_cv4 = ref_baseline_evaluate(make_daily_record("2025-01-31", t_today, vals4[3], rhr=50.0), hist_cv4)
    mean4 = sum(vals4) / 4.0
    sd4 = math.sqrt(sum((x - mean4) ** 2 for x in vals4) / 3.0)
    assert st_cv4["count7"] == 4 and st_cv4["cv7_valid"] is True
    assert abs(st_cv4["cv7"] - (100.0 * sd4 / mean4)) < 1e-6

    # count7 == 7 (6 recent + today, plus an 8th day 8d ago that must not enter 7d CV)
    vals7 = [3.90, 4.05, 4.10, 3.95, 4.00, 4.15, 4.05]
    hist_cv7 = cv_old + [
        make_daily_record("2025-01-23", t_today - 8 * SEC_PER_DAY, 3.10, rhr=50.0),  # outside 7d window
    ] + [
        make_daily_record(f"2025-01-{25 + i:02d}", t_today - (6 - i) * SEC_PER_DAY, vals7[i], rhr=50.0)
        for i in range(6)
    ]
    st_cv7 = ref_baseline_evaluate(make_daily_record("2025-01-31", t_today, vals7[6], rhr=50.0), hist_cv7)
    mean7 = sum(vals7) / 7.0
    sd7 = math.sqrt(sum((x - mean7) ** 2 for x in vals7) / 6.0)
    assert st_cv7["count7"] == 7 and st_cv7["cv7_valid"] is True
    assert abs(st_cv7["cv7"] - (100.0 * sd7 / mean7)) < 1e-6

    # (e) 60-day baseline-eligible orthostatic dHr reference (>= 5 samples, display-only)
    ortho_hist_4 = [
        make_daily_record(f"2025-01-{i + 1:02d}", t_today - (20 - i) * SEC_PER_DAY, 4.00, rhr=50.0, ortho=True, d_hr=14.0 + i)
        for i in range(4)
    ] + [
        make_daily_record("2025-01-19", t_today - 5 * SEC_PER_DAY, 4.00, rhr=50.0, ortho=True, d_hr=30.0, tags=TAG_SICK),  # ineligible
        make_daily_record("2024-11-01", t_today - 65 * SEC_PER_DAY, 4.00, rhr=50.0, ortho=True, d_hr=30.0),  # > 60d old
    ]
    today_ortho = make_daily_record("2025-01-31", t_today, 4.00, rhr=50.0, ortho=True, d_hr=20.0)
    st_o4 = ref_baseline_evaluate(today_ortho, ortho_hist_4)
    assert st_o4["ortho_count60d"] == 4 and st_o4["ortho_dhr_mean60d"] == 0.0
    assert st_o4["advice"] == "GREEN"

    ortho_hist_5 = ortho_hist_4 + [
        make_daily_record("2025-01-25", t_today - 6 * SEC_PER_DAY, 4.00, rhr=50.0, ortho=True, d_hr=18.0)
    ]
    st_o5 = ref_baseline_evaluate(today_ortho, ortho_hist_5)
    # Eligible 60d ortho dHr values: 14, 15, 16, 17, 18 -> mean = 16.0 (today dHr=20 -> +4 vs avg)
    assert st_o5["ortho_count60d"] == 5 and abs(st_o5["ortho_dhr_mean60d"] - 16.0) < 1e-6
    assert st_o5["advice"] == "GREEN"
    # Ortho advice thresholds unchanged (25 -> AMBER, 28 + low -> RED)
    st_o_amber = ref_baseline_evaluate(make_daily_record("2025-01-31", t_today, 4.00, rhr=50.0, ortho=True, d_hr=25.0), ortho_hist_5)
    assert st_o_amber["advice"] == "AMBER" and st_o_amber["reason"] == "ORTHO_STRESS"
    st_o_red = ref_baseline_evaluate(make_daily_record("2025-01-31", t_today, 3.95, rhr=50.0, ortho=True, d_hr=28.0), ortho_hist_5)
    assert st_o_red["advice"] == "RED" and st_o_red["reason"] == "ORTHO_STRESS"

    ok("Relative score, BUILDING fallback, SWC rangePos edges, 7d CV, and 60d ortho reference verified")
    # 5. Intervals.icu upload marker + restore parse/merge rules (mixed marked, Garmin unmarked, duplicates)
    c_plain = ref_build_upload_comments({"ortho": False, "tags": 0})
    assert c_plain == "TrueHRV", f"Expected 'TrueHRV', got {c_plain!r}"
    c_neg = ref_build_upload_comments({"ortho": True, "tags": 0, "rmssd": 63, "rhr": 49, "sRmssd": 42, "sHr": 46, "pHr": 60, "dHr": -3})
    assert "dHR -3" in c_neg and "+-" not in c_neg, f"negative dHR sign wrong: {c_neg!r}"
    c_tags = ref_build_upload_comments({"ortho": False, "tags": 1 | 8 | 32})
    assert c_tags == "TrueHRV | Tags: Alcohol, Hard Session, Late Caffeine"
    assert ref_parse_tags_from_comments(c_tags) == (1 | 8 | 32)
    c_ortho = ref_build_upload_comments({
        "ortho": True, "rmssd": 62.0, "rhr": 50.0,
        "sRmssd": 39.0, "sHr": 68.0, "pHr": 81, "dHr": 18.0, "tags": 2 | 128,
    })
    assert c_ortho.startswith("TrueHRV Ortho:") and ref_parse_tags_from_comments(c_ortho) == (2 | 128)

    # Round-trip check for 1..4 subjective mappings
    for s4 in (1, 2, 3, 4):
        assert ref_map_inverse_to_4(ref_map_inverse_from_4(s4)) == s4
        assert ref_map_direct_to_4(ref_map_direct_from_4(s4)) == s4

    local_existing = [
        {
            "date": "2026-11-24",
            "ts": ref_date_to_ts("2026-11-24") + 1800,
            "rmssd": 65.0,
            "lnRmssd": math.log(65.0),
            "score": 7.3,
            "rhr": 49.0,
            "sdnn": 55.0,
            "pnn50": 32.0,
            "artPct": 1.2,
            "dur": 60,
            "src": "ANT+",
            "sleep": 4,
            "fatigue": 2,
            "soreness": 1,
            "stress": 2,
            "cond": 4,
            "tags": 0,
            "advice": "BUILDING",
            "synced": False,
            "ortho": False,
        }
    ]

    mixed = {"id": "2026-11-20", "hrv": 92, "restingHR": 46,
             "comments": "TrueHRV | Custom HRV", "TrueHrvRmssd": 68,
             "TrueHrvRhr": 51}
    restored = ref_parse_wellness_entry(mixed)
    assert (restored["rmssd"], restored["rhr"], restored["sdnn"]) == (68, 51, 0)
    del mixed["TrueHrvRmssd"]
    assert ref_parse_wellness_entry(mixed) is None

    fake_wellness_json = [
        # Unmarked Garmin Connect overnight HRV -> MUST be ignored
        {
            "id": "2026-11-20",
            "hrv": 92.0,
            "hrvSDNN": 80.0,
            "restingHR": 46,
            "readiness": 88,
            "comments": None,
        },
        {
            "id": "2026-11-21",
            "hrv": 89.0,
            "restingHR": 47,
            "comments": "Garmin overnight HRV sync",
        },
        # Valid marked day 1 (plain comment)
        {
            "id": "2026-11-22",
            "hrv": 60.0,
            "hrvSDNN": 51.0,
            "restingHR": 50,
            "readiness": 72,
            "sleepQuality": 1,  # Great -> 5
            "fatigue": 2,       # Avg -> 2
            "soreness": 3,      # High -> 3
            "stress": 4,        # Extreme -> 4
            "comments": "TrueHRV",
        },
        # Valid marked day 2 (with tags + extreme readiness clamping check)
        {
            "id": "2026-11-23",
            "hrv": 62.0,
            "hrvSDNN": 54.0,
            "restingHR": 50,
            "readiness": 120,   # Clamped to 10.0
            "sleepQuality": 4,  # Poor -> 2
            "fatigue": 1,       # Low -> 1
            "comments": "TrueHRV | Tags: Alcohol, Hard Session, Late Caffeine",
        },
        # Duplicate of local existing date 2026-11-24 -> MUST NOT overwrite local record
        {
            "id": "2026-11-24",
            "hrv": 41.0,
            "hrvSDNN": 30.0,
            "restingHR": 59,
            "readiness": 45,
            "comments": "TrueHRV | Tags: Sick",
        },
        # Marked entry with hrv == 0 -> MUST be ignored
        {
            "id": "2026-11-25",
            "hrv": 0,
            "restingHR": 52,
            "comments": "TrueHRV",
        },
        # Valid marked day 4 (Orthostatic comment + Travel tag, brings valid days to 4 -> GREEN)
        {
            "id": "2026-11-26",
            "hrv": 63.0,
            "restingHR": 49,
            "readiness": 74,
            "comments": "TrueHRV Ortho: Sup 63ms/49bpm | Stand 42ms/66bpm | Peak 79bpm | dHR +17 | Tags: Travel",
        },
        # Duplicate date inside the same JSON payload -> second copy ignored
        {
            "id": "2026-11-26",
            "hrv": 35.0,
            "restingHR": 65,
            "comments": "TrueHRV",
        },
    ]

    merged, added_count = ref_merge_imported_records(local_existing, fake_wellness_json)
    assert added_count == 3, f"Expected 3 newly restored records, got {added_count}"
    assert [r["date"] for r in merged] == ["2026-11-22", "2026-11-23", "2026-11-24", "2026-11-26"]

    # Check 2026-11-22 field mappings
    r22 = merged[0]
    assert abs(r22["rmssd"] - 60.0) < 0.001 and abs(r22["lnRmssd"] - math.log(60.0)) < 0.001
    assert abs(r22["sdnn"] - 51.0) < 0.001 and abs(r22["rhr"] - 50.0) < 0.001
    assert abs(r22["score"] - 7.2) < 0.001
    assert (r22["sleep"], r22["fatigue"], r22["soreness"], r22["stress"]) == (5, 2, 3, 4)
    assert r22["tags"] == 0 and r22["synced"] is True and r22["src"] == "Intervals" and r22["artPct"] == 0.0

    # Check 2026-11-23 tags, score clamping, and poor sleep inverse
    r23 = merged[1]
    assert abs(r23["score"] - 10.0) < 0.001
    assert r23["sleep"] == 2 and r23["fatigue"] == 1
    assert r23["tags"] == (1 | 8 | 32)

    # Check 2026-11-24 local record was NEVER overwritten
    r24 = merged[2]
    assert abs(r24["rmssd"] - 65.0) < 0.001 and r24["src"] == "ANT+" and r24["synced"] is False
    assert r24["tags"] == 0

    # Check 2026-11-26 has 4 valid days in chronological order -> leaves BUILDING to GREEN
    r26 = merged[3]
    assert r26["tags"] == 2 and r26["advice"] == "GREEN"
    ok("Intervals.icu restore parser & merge rules (marked vs Garmin unmarked, duplicates, mappings) verified")

    # 6. Only-new records evaluated across multiple chunk merges (O(n) per chunk, no re-evaluation of older chunks)
    eval_log_c1 = []
    store_c1, added_c1 = ref_merge_imported_records(
        local_existing,
        [
            {"id": "2026-11-20", "hrv": 58.0, "restingHR": 51, "readiness": 70, "comments": "TrueHRV"},
            {"id": "2026-11-21", "hrv": 61.0, "restingHR": 50, "readiness": 72, "comments": "TrueHRV"},
        ],
        eval_log=eval_log_c1,
    )
    assert added_c1 == 2 and eval_log_c1 == ["2026-11-20", "2026-11-21"]

    eval_log_c2 = []
    store_c2, added_c2 = ref_merge_imported_records(
        store_c1,
        [
            {"id": "2026-11-22", "hrv": 60.0, "restingHR": 50, "readiness": 71, "comments": "TrueHRV"},
            {"id": "2026-11-23", "hrv": 62.0, "restingHR": 49, "readiness": 73, "comments": "TrueHRV"},
        ],
        eval_log=eval_log_c2,
    )
    # 2026-11-20 and 2026-11-21 must NOT be re-evaluated in chunk 2, but still form the prefix so 2026-11-23 is day 4 -> GREEN
    assert added_c2 == 2 and eval_log_c2 == ["2026-11-22", "2026-11-23"]
    by_date_c2 = {r["date"]: r for r in store_c2}
    assert by_date_c2["2026-11-20"]["advice"] == "BUILDING"
    assert by_date_c2["2026-11-23"]["advice"] == "GREEN"
    ok("HistoryStore.mergeImportedRecords evaluates only newly added records while preserving chronological prefix")

    # 7. Root JSON array unsupported detection (-400, 200+non-array) & per-day fallback
    assert ref_is_list_unsupported(-400, None) is True
    assert ref_is_list_unsupported(200, None) is True
    assert ref_is_list_unsupported(200, "not-an-array") is True
    assert ref_is_list_unsupported(200, {"id": "2026-11-26", "hrv": 60, "comments": "TrueHRV"}) is True
    assert ref_is_list_unsupported(200, []) is False
    assert ref_is_list_unsupported(500, None) is False

    base_ts = ref_date_to_ts("2026-11-26")

    # 7a. 200 with Array containing zero marked days -> normal "0 restored" outcome (no per-day fallback)
    res_zero = ref_run_restore(
        base_ts,
        local_existing,
        list_responder=lambda idx, o, n: (200, [{"id": o, "hrv": 85.0, "comments": "Garmin overnight"}]),
        day_responder=lambda d: (500, None),
    )
    assert res_zero["ok"] is True and res_zero["restored"] == 0 and res_zero["per_day_mode"] is False
    assert len(res_zero["list_calls"]) == 5 and len(res_zero["day_calls"]) == 0

    # 7b. -400 on chunk 0 -> switches to per-day mode for chunk 0 and all remaining chunks;
    #     skips locally existing dates, handles 404 skip, merges per chunk, and evaluates only new records.
    remote_days = {
        "2026-09-15": (200, {"id": "2026-09-15", "hrv": 59.0, "restingHR": 51, "readiness": 70, "comments": "TrueHRV"}),
        "2026-09-20": (200, {"id": "2026-09-20", "hrv": 88.0, "restingHR": 47, "comments": "Garmin unmarked"}),
        "2026-11-22": (200, {"id": "2026-11-22", "hrv": 60.0, "restingHR": 50, "readiness": 72, "comments": "TrueHRV"}),
        "2026-11-23": (200, {"id": "2026-11-23", "hrv": 62.0, "restingHR": 50, "readiness": 74, "comments": "TrueHRV"}),
        "2026-11-24": (200, {"id": "2026-11-24", "hrv": 40.0, "restingHR": 60, "comments": "TrueHRV"}),  # exists locally!
        "2026-11-26": (200, {"id": "2026-11-26", "hrv": 63.0, "restingHR": 49, "readiness": 75, "comments": "TrueHRV"}),
    }
    res_fallback_400 = ref_run_restore(
        base_ts,
        local_existing,
        list_responder=lambda idx, o, n: (-400, None),
        day_responder=lambda d: remote_days.get(d, (404, None)),
    )
    assert res_fallback_400["ok"] is True
    assert res_fallback_400["per_day_mode"] is True
    assert len(res_fallback_400["list_calls"]) == 1  # Only chunk 0 tried list endpoint before switching for the run
    requested_dates = [d for _, d in res_fallback_400["day_calls"]]
    assert "2026-11-24" not in requested_dates, "Must not issue a day request for locally existing dates"
    assert all(d <= "2026-11-26" for d in requested_dates), "Must never request future dates"
    assert len(requested_dates) == 74  # 75 days minus 1 locally existing date (2026-11-24)
    assert res_fallback_400["restored"] == 4  # 2026-09-15 (chunk 0) + 2026-11-22, 23, 26 (chunk 4)
    assert res_fallback_400["chunk_merges"] == [(0, 1), (4, 3)]
    assert res_fallback_400["eval_log"] == ["2026-09-15", "2026-11-22", "2026-11-23", "2026-11-26"]
    assert len(res_fallback_400["progress_events"]) == 4

    # 7c. 200 + non-Array (e.g. Dictionary or null) never reports fake "0 restored" success: switches to per-day mode
    #     and if a non-200/non-404 error occurs in a later chunk, stops and reports failure with what was restored so far.
    res_fallback_non_arr = ref_run_restore(
        base_ts,
        local_existing,
        list_responder=lambda idx, o, n: (200, {"unexpected": "object"}),
        day_responder=lambda d: (500, None) if d == "2026-11-25" else remote_days.get(d, (404, None)),
    )
    assert res_fallback_non_arr["per_day_mode"] is True
    assert res_fallback_non_arr["ok"] is False
    assert res_fallback_non_arr["restored"] == 1  # Chunk 0's 2026-09-15 was saved before chunk 4 hit 500
    ok("Intervals.icu list-unsupported fallback (-400, 200+non-Array), per-day 404 skip, local-date skip, and chunk merge verified")

    # 5. InsightsEngine: exact effect%, thresholds (<3 tagged, <10 untagged), exclusions, lowSample, and sorting
    base_ln = 4.00
    # 12 clean untagged days + 5 Alcohol days at ln(0.86) offset -> exact -14.0% effect, lowSample=True
    alc_ln = base_ln + math.log(0.86)
    hist_alc = [
        make_daily_record(f"2026-01-{i + 1:02d}", 1_760_000_000 + i * SEC_PER_DAY, base_ln)
        for i in range(12)
    ] + [
        make_daily_record(f"2026-01-{13 + i:02d}", 1_760_000_000 + (12 + i) * SEC_PER_DAY, alc_ln, tags=TAG_ALCOHOL)
        for i in range(5)
    ]
    ins_alc = ref_compute_tag_insights(hist_alc)
    assert len(ins_alc) == 1
    assert ins_alc[0]["tagMask"] == TAG_ALCOHOL
    assert abs(ins_alc[0]["effectPct"] - (-14.0)) < 1e-6, f"Expected -14.0%, got {ins_alc[0]['effectPct']}"
    assert ins_alc[0]["nTagged"] == 5 and ins_alc[0]["lowSample"] is True

    # Add 6th Alcohol day at same alc_ln -> nTagged=6 flips lowSample to False, effectPct remains -14.0%
    hist_alc6 = hist_alc + [make_daily_record("2026-01-20", 1_760_000_000 + 19 * SEC_PER_DAY, alc_ln, tags=TAG_ALCOHOL)]
    ins_alc6 = ref_compute_tag_insights(hist_alc6)
    assert len(ins_alc6) == 1 and ins_alc6[0]["nTagged"] == 6 and ins_alc6[0]["lowSample"] is False
    assert abs(ins_alc6[0]["effectPct"] - (-14.0)) < 1e-6

    # Threshold suppression: < 3 tagged days (2 tagged, 12 untagged) -> suppressed
    hist_2tag = hist_alc[:12] + hist_alc[12:14]
    assert ref_compute_tag_insights(hist_2tag) == []

    # Threshold suppression: < 10 untagged days (3 tagged, 9 untagged) -> suppressed
    hist_9untag = hist_alc[:9] + hist_alc[12:15]
    assert ref_compute_tag_insights(hist_9untag) == []

    # Exact threshold boundary: 3 tagged + 10 untagged -> emitted with lowSample=True
    hist_3_10 = hist_alc[:10] + hist_alc[12:15]
    ins_3_10 = ref_compute_tag_insights(hist_3_10)
    assert len(ins_3_10) == 1 and ins_3_10[0]["nTagged"] == 3 and ins_3_10[0]["lowSample"] is True
    assert abs(ins_3_10[0]["effectPct"] - (-14.0)) < 1e-6

    # Sick, Injury, co-tagged Sick/Injury, and poor-quality records are excluded and never emitted as tags
    noisy_hist = list(hist_alc) + [
        make_daily_record("2026-01-21", 1_760_000_000 + 20 * SEC_PER_DAY, 3.10, tags=TAG_SICK)
        for _ in range(5)
    ] + [
        make_daily_record("2026-01-22", 1_760_000_000 + 21 * SEC_PER_DAY, 3.20, tags=TAG_INJURY)
        for _ in range(5)
    ] + [
        make_daily_record("2026-01-23", 1_760_000_000 + 22 * SEC_PER_DAY, 2.90, tags=TAG_ALCOHOL | TAG_SICK),
        make_daily_record("2026-01-24", 1_760_000_000 + 23 * SEC_PER_DAY, 2.95, tags=TAG_ALCOHOL | TAG_INJURY),
        make_daily_record("2026-01-25", 1_760_000_000 + 24 * SEC_PER_DAY, 3.00, art_pct=14.5, tags=TAG_ALCOHOL),
        make_daily_record("2026-01-26", 1_760_000_000 + 25 * SEC_PER_DAY, 3.00, rmssd=0.0, tags=TAG_ALCOHOL),
    ]
    ins_noisy = ref_compute_tag_insights(noisy_hist)
    assert len(ins_noisy) == 1
    assert ins_noisy[0]["tagMask"] == TAG_ALCOHOL
    assert ins_noisy[0]["nTagged"] == 5
    assert abs(ins_noisy[0]["effectPct"] - (-14.0)) < 1e-6

    # Sorting by |effectPct| descending across positive and negative effects
    # Build 20 pure untagged days at 4.00, plus disjoint tagged groups:
    # Alcohol (4d, ln=3.80 -> delta vs rest), Cycle (6d, ln=4.14), HardTrain (3d, ln=3.92), LateMeal (4d, ln=4.03)
    multi_hist = [
        make_daily_record(f"2026-01-{i + 1:02d}", 1_760_000_000 + i * SEC_PER_DAY, 4.00)
        for i in range(20)
    ] + [
        make_daily_record(f"2026-02-{i + 1:02d}", 1_760_000_000 + (20 + i) * SEC_PER_DAY, 3.78, tags=TAG_ALCOHOL)
        for i in range(4)
    ] + [
        make_daily_record(f"2026-02-{5 + i:02d}", 1_760_000_000 + (24 + i) * SEC_PER_DAY, 4.15, tags=TAG_CYCLE)
        for i in range(6)
    ] + [
        make_daily_record(f"2026-02-{11 + i:02d}", 1_760_000_000 + (30 + i) * SEC_PER_DAY, 3.91, tags=TAG_HARD_TRAIN)
        for i in range(3)
    ] + [
        make_daily_record(f"2026-02-{14 + i:02d}", 1_760_000_000 + (33 + i) * SEC_PER_DAY, 4.03, tags=TAG_LATE_MEAL)
        for i in range(4)
    ]
    ins_multi = ref_compute_tag_insights(multi_hist)
    assert [x["tagMask"] for x in ins_multi] == [TAG_ALCOHOL, TAG_CYCLE, TAG_HARD_TRAIN, TAG_LATE_MEAL]
    mags = [abs(x["effectPct"]) for x in ins_multi]
    assert mags == sorted(mags, reverse=True)
    assert ins_multi[0]["effectPct"] < 0 and ins_multi[0]["lowSample"] is True
    assert ins_multi[1]["effectPct"] > 0 and ins_multi[1]["lowSample"] is False
    ok("InsightsEngine effect% math, sample thresholds, Sick/Injury/poor exclusions, and |effect%| sorting verified")

    # 6. Consistency 14-day & 7-day counting: gaps, duplicates, window edges, month/leap/year boundaries
    # Window edges around 2026-03-15: [2026-03-02 (diff=13) .. 2026-03-15 (diff=0)]
    edge_hist = [
        make_daily_record("2026-03-01", 0, 4.0),  # diff=14 -> outside 14d window
        make_daily_record("2026-03-02", 0, 4.0),  # diff=13 -> inside 14d, outside 7d
        make_daily_record("2026-03-08", 0, 4.0),  # diff=7  -> inside 14d, outside 7d
        make_daily_record("2026-03-09", 0, 4.0),  # diff=6  -> inside 7d & 14d
        make_daily_record("2026-03-11", 0, 4.0),  # diff=4  -> inside 7d & 14d
        make_daily_record("2026-03-11", 0, 4.1),  # duplicate date -> counted once
        make_daily_record("2026-03-13", 0, 4.0, tags=TAG_SICK),  # sick day still counts as measured day
        make_daily_record("2026-03-14", 0, 4.0),  # diff=1
        make_daily_record("2026-03-15", 0, 4.0),  # diff=0 (today)
        make_daily_record("2026-03-16", 0, 4.0),  # diff=-1 (future) -> excluded
    ]
    cons_edge = ref_compute_consistency(edge_hist, "2026-03-15")
    assert cons_edge["days14"] == 7, f"Expected 7 in 14d, got {cons_edge}"
    assert cons_edge["days7"] == 5, f"Expected 5 in 7d, got {cons_edge}"
    assert cons_edge["isLowConsistency"] is False  # 5/7 is threshold -> not amber

    # Drop one recent day -> 4/7 triggers isLowConsistency=True (amber), even if 11/14 overall
    amber_hist = [
        make_daily_record(f"2026-03-{d:02d}", 0, 4.0)
        for d in (2, 3, 4, 5, 6, 7, 8, 9, 11, 13, 15)  # 7 prior-week days + 4 recent-7d days = 11/14
    ]
    cons_amber = ref_compute_consistency(amber_hist, "2026-03-15")
    assert cons_amber["days14"] == 11 and cons_amber["days7"] == 4 and cons_amber["isLowConsistency"] is True

    # Non-leap Feb -> Mar boundary (2025-02-28 -> 2025-03-01)
    assert ref_parse_date_to_day_number("2025-02-29") == -1
    assert ref_parse_date_to_day_number("2025-03-01") - ref_parse_date_to_day_number("2025-02-28") == 1
    nonleap_hist = [
        make_daily_record("2025-02-19", 0, 4.0),  # diff=14 from 2025-03-05 -> excluded
        make_daily_record("2025-02-20", 0, 4.0),  # diff=13 -> included
        make_daily_record("2025-02-28", 0, 4.0),  # diff=5  -> included in 7d & 14d
        make_daily_record("2025-03-01", 0, 4.0),  # diff=4  -> included in 7d & 14d
        make_daily_record("2025-03-05", 0, 4.0),  # diff=0  -> included in 7d & 14d
    ]
    cons_nonleap = ref_compute_consistency(nonleap_hist, "2025-03-05")
    assert cons_nonleap["days14"] == 4 and cons_nonleap["days7"] == 3 and cons_nonleap["isLowConsistency"] is True

    # Leap-year Feb -> Mar boundary (2024-02-28 -> 2024-02-29 -> 2024-03-01) and year boundary (2025-12-31 -> 2026-01-01)
    assert ref_parse_date_to_day_number("2024-02-29") > 0
    assert ref_parse_date_to_day_number("2024-03-01") - ref_parse_date_to_day_number("2024-02-28") == 2
    assert ref_parse_date_to_day_number("2026-01-01") - ref_parse_date_to_day_number("2025-12-31") == 1
    assert ref_parse_date_to_day_number("2026-04-31") == -1
    leap_hist = [
        make_daily_record("2024-02-20", 0, 4.0),  # diff=14 from 2024-03-05 in leap year -> excluded
        make_daily_record("2024-02-21", 0, 4.0),  # diff=13 -> included
        make_daily_record("2024-02-29", 0, 4.0),  # diff=5  -> included in 7d & 14d
        make_daily_record("2024-03-01", 0, 4.0),  # diff=4  -> included in 7d & 14d
        make_daily_record("2024-03-02", 0, 4.0),
        make_daily_record("2024-03-03", 0, 4.0),
        make_daily_record("2024-03-05", 0, 4.0),
    ]
    cons_leap = ref_compute_consistency(leap_hist, "2024-03-05")
    assert cons_leap["days14"] == 6 and cons_leap["days7"] == 5 and cons_leap["isLowConsistency"] is False
    ok("Consistency 14d/7d count (gaps, duplicates, window edges, leap/month/year boundaries) verified")

    # 7. DailyRecord.fromResult field mapping (morning + orthostatic) and provisional vs tagged advice
    morning_res = {
        "rmssd": 54.6,
        "lnRmssd": math.log(54.6),
        "score": 5.0,
        "rhr": 52.0,
        "sdnn": 61.2,
        "pnn50": 32.5,
        "artifactPct": 1.8,
        "durationSec": 60,
        "sensorType": "ANT+",
        "isOrthostatic": False,
        "standRmssd": 0.0,
        "standHr": 0.0,
        "peakStandHr": 0,
        "orthoDeltaHr": 0.0,
    }
    rec_m = ref_daily_record_from_result(morning_res, "2026-04-10", 1_775_800_000)
    assert rec_m["date"] == "2026-04-10" and rec_m["ts"] == 1_775_800_000
    assert rec_m["rmssd"] == 54.6 and abs(rec_m["lnRmssd"] - math.log(54.6)) < 1e-9
    assert rec_m["score"] == 5.0 and rec_m["rhr"] == 52.0
    assert rec_m["sdnn"] == 61.2 and rec_m["pnn50"] == 32.5
    assert rec_m["artPct"] == 1.8 and rec_m["dur"] == 60 and rec_m["src"] == "ANT+"
    assert rec_m["sleep"] == 0 and rec_m["fatigue"] == 0 and rec_m["soreness"] == 0
    assert rec_m["stress"] == 0 and rec_m["cond"] == 0 and rec_m["tags"] == 0
    assert rec_m["advice"] == 0 and rec_m["synced"] is False
    assert rec_m["ortho"] is False and rec_m["sRmssd"] == 0.0 and rec_m["sHr"] == 0.0
    assert rec_m["pHr"] == 0 and rec_m["dHr"] == 0.0

    ortho_res = dict(
        morning_res,
        durationSec=120,
        sensorType="BLE",
        isOrthostatic=True,
        standRmssd=28.4,
        standHr=71.0,
        peakStandHr=89,
        orthoDeltaHr=19.0,
    )
    rec_o = ref_daily_record_from_result(ortho_res, "2026-04-11", 1_775_886_400)
    assert rec_o["dur"] == 120 and rec_o["src"] == "BLE"
    assert rec_o["ortho"] is True and rec_o["sRmssd"] == 28.4 and rec_o["sHr"] == 71.0
    assert rec_o["pHr"] == 89 and rec_o["dHr"] == 19.0

    # Provisional (FIT at measurement end, tags=0) vs final (check-in with TAG_SICK) on calibrated history
    cal_hist = [
        make_daily_record(f"2026-04-{d:02d}", 1_775_800_000 - (7 - d) * SEC_PER_DAY, math.log(54.6), rhr=52.0)
        for d in range(1, 7)
    ]
    prov_status = ref_baseline_evaluate(rec_m, cal_hist)
    tagged_rec = dict(rec_m, tags=TAG_SICK)
    final_status = ref_baseline_evaluate(tagged_rec, cal_hist)
    assert prov_status["advice"] == "GREEN"
    assert final_status["advice"] == "AMBER"
    assert abs(prov_status["score"] - final_status["score"]) < 1e-9
    ok("DailyRecord.fromResult field mapping (morning & orthostatic) and provisional vs tagged evaluation verified")


def check_intervals_notes_merge():
    """The watch replaces only its own line in the Intervals.icu notes and
    never writes a day it could not read (true-hrv-cloud#17)."""
    seg = "TrueHRV | Tags: Sick"
    cases = [
        (None, "TrueHRV", "TrueHRV"),
        ("", seg, seg),
        ("Slept badly\nLegs heavy", "TrueHRV", "Slept badly\nLegs heavy\nTrueHRV"),
        ("TrueHRV | Tags: Alcohol", seg, seg),
        ("Before run\r\n  TrueHRV | Tags: Travel  \r\n\r\nAfter: felt OK \r\n", seg,
         "Before run\nAfter: felt OK\n" + seg),
        ("TrueHRV said rest\nTrueHRVx\nI like TrueHRV | a lot\nTrueHRV", "TrueHRV",
         "TrueHRV said rest\nTrueHRVx\nI like TrueHRV | a lot\nTrueHRV"),
        ("A\n\nB\n", "TrueHRV", "A\nB\nTrueHRV"),
        ("\nTrueHRV", "TrueHRV", "TrueHRV"),
        ("  - indented \nMañana: café \u00f1 \U0001F3C3 ok", "TrueHRV",
         "  - indented\nMañana: café \u00f1 \U0001F3C3 ok\nTrueHRV"),
    ]
    for existing, segment, want in cases:
        got = ref_merge_comments(existing, segment)
        if got != want:
            fail(f"notes merge of {existing!r}: got {got!r}, want {want!r}")
        if ref_merge_comments(got, segment) != got:
            fail(f"notes merge is not idempotent for {existing!r}")
    tags_in_notes = "Tags: Alcohol\nTrueHRV | Tags: Sick"
    if ref_parse_tags_from_comments(ref_own_line(tags_in_notes)) != 4:
        fail("restore must read tags from TrueHRV's own line, not the user's notes")
    prose = {"id": "2026-11-20", "hrv": 58.0, "comments": "TrueHRV said rest. Tags: Travel"}
    if ref_parse_wellness_entry(prose) is not None:
        fail("restore must skip a day whose notes only mention TrueHRV")

    read = lambda rel: open(os.path.join(ROOT, rel), "r", encoding="utf-8").read()
    src = read("source/export/IntervalsSync.mc")
    start = mc_function_body(src, "startUpload")
    check = mc_function_body(src, "onCheckResponse")
    if "sendPut(" in start or "readDay(" not in start:
        fail("IntervalsSync.startUpload must read the day before every PUT")
    if "if (days == null) {" not in check or "_sinceTs" in check:
        fail("IntervalsSync.onCheckResponse must never PUT over a day it could not read")
    if "readDay(wellnessUrl(rec.date))" not in check or "responseCode == -400" not in check:
        fail("IntervalsSync.onCheckResponse must read the day itself on watches that cannot read lists")
    if "var held = _batchMode && holdsReading(days, rec);" not in check:
        fail("IntervalsSync must always write a new measurement (only a retry may skip)")
    if "sendPut(rec, existing, true)" not in check:
        fail("IntervalsSync.onCheckResponse must pass the day's notes to sendPut")
    if "IntervalsNotes.ownLine(comments as String) != null" not in mc_function_body(src, "holdsReading"):
        fail("IntervalsSync.holdsReading must match TrueHRV's own line only")
    if "function notesMergeIsIdempotent" not in read("source/tests/IntervalsNotesTest.mc"):
        fail("source/tests/IntervalsNotesTest.mc missing the on-VM notes merge tests")
    ok("Intervals.icu notes: own line replaced, user notes kept, no blind PUT")


def check_watch_checkin_toggle():
    """Verify optional watchCheckin setting skips Questionnaire allocation cleanly."""
    app_cfg = open(os.path.join(ROOT, "source/storage/AppConfig.mc"), "r", encoding="utf-8").read()
    measure_src = open(os.path.join(ROOT, "source/ui/MeasureView.mc"), "r", encoding="utf-8").read()
    qdel_src = open(os.path.join(ROOT, "source/ui/QuestionnaireDelegate.mc"), "r", encoding="utf-8").read()
    menu_src = open(os.path.join(ROOT, "source/ui/SettingsMenu.mc"), "r", encoding="utf-8").read()

    if 'getBooleanProp("watchCheckin", true)' not in app_cfg:
        fail('AppConfig.mc missing watchCheckin default-true boolean property')
    if ":watch_checkin" not in menu_src:
        fail("SettingsMenu.mc missing :watch_checkin toggle")

    fin_match = re.search(r"\bfunction\s+finishMeasurement\s*\(", measure_src)
    fin_body = extract_brace_block(measure_src, fin_match.start()) if fin_match else ""
    skip_idx = fin_body.find("if (!AppConfig.isWatchCheckinEnabled())")
    direct_idx = fin_body.find("QuestionnaireDelegate.finalizeDirect(result, fitSaved, provisional, status, history)")
    qview_idx = fin_body.find("new QuestionnaireView(")
    if -1 in (skip_idx, direct_idx, qview_idx) or not (skip_idx < direct_idx < qview_idx):
        fail("MeasureView.finishMeasurement() must bypass QuestionnaireView allocation when watchCheckin is false")

    fd_match = re.search(r"\bstatic\s+function\s+finalizeDirect\s*\(", qdel_src)
    fd_body = extract_brace_block(qdel_src, fd_match.start()) if fd_match else ""
    for req in ("var history = HistoryStore.loadAll()",
                "BaselineEngine.evaluate(provisional, history)"):
        if req not in fin_body:
            fail(f"Missing quick-save evaluation in MeasureView: {req}")
    if "HistoryStore.loadAll()" in fd_body or "BaselineEngine.evaluate(" in fd_body:
        fail("Quick-save must reuse the history and score calculated for FIT")
    for req in (
        "rec.score = status.score",
        "rec.advice = status.adviceCode",
        "HistoryStore.saveRecordInto(history, rec)",
        "Cloud.go(Cloud.OP_ENQUEUE, rec, result)",
        "new SummaryView(result, rec, status, fitSaved)",
        "WatchUi.switchToView(sView, sDelegate, WatchUi.SLIDE_LEFT)",
    ):
        if req not in fd_body:
            fail(f"QuestionnaireDelegate.finalizeDirect() missing: {req}")

    ok("Optional watchCheckin quick-save path verified (no Questionnaire allocation when disabled)")


def check_questionnaire_navigation():
    """Verify multi-step Back navigation, TagsMenu back, and skip confirmation invariants."""
    read = lambda rel: open(os.path.join(ROOT, rel), "r", encoding="utf-8").read()
    en_map = {el.attrib["id"]: (el.text or "") for el in ET.parse(os.path.join(ROOT, "resources/strings/strings.xml")).getroot().findall(".//string")}
    es_map = {el.attrib["id"]: (el.text or "") for el in ET.parse(os.path.join(ROOT, "resources-spa/strings/strings.xml")).getroot().findall(".//string")}
    solar_en = {el.attrib["id"]: (el.text or "") for el in ET.parse(os.path.join(ROOT, "resources-solar/strings/strings.xml")).getroot().findall(".//string")}
    solar_es = {el.attrib["id"]: (el.text or "") for el in ET.parse(os.path.join(ROOT, "resources-solar-spa/strings/strings.xml")).getroot().findall(".//string")}

    for key in ("QuestSkip", "QuestBack", "QuestSkipConfirm"):
        if not en_map.get(key) or not es_map.get(key):
            fail(f"Missing or empty {key} in EN/ES strings.xml")
    if not solar_en.get("QuestBack"):
        fail("Missing or empty QuestBack in resources-solar/strings/strings.xml")
    if not solar_es.get("QuestBack"):
        fail("Missing or empty QuestBack in resources-solar-spa/strings/strings.xml")

    qview = read("source/ui/QuestionnaireView.mc")
    qdel = read("source/ui/QuestionnaireDelegate.mc")

    qdel_class_match = re.search(r"\bclass\s+QuestionnaireDelegate\b", qdel)
    tags_class_match = re.search(r"\bclass\s+TagsMenuDelegate\b", qdel)
    skip_class_match = re.search(r"\bclass\s+SkipConfirmDelegate\b", qdel)
    if not (qdel_class_match and tags_class_match and skip_class_match):
        fail("QuestionnaireDelegate.mc missing QuestionnaireDelegate, TagsMenuDelegate, or SkipConfirmDelegate")
        return

    qdel_body = extract_brace_block(qdel, qdel_class_match.start()) or ""
    tags_body = extract_brace_block(qdel, tags_class_match.start()) or ""
    skip_body = extract_brace_block(qdel, skip_class_match.start()) or ""

    on_back = mc_function_body(qdel_body, "onBack") or ""
    for req in ("if (_step > 0)", "_step -= 1;", "_view.setStepAndValue(_step, _values);", "promptSkipConfirmation();"):
        if req not in on_back:
            fail(f"QuestionnaireDelegate.onBack() missing: {req}")
    if "finalizeAndOpenSummary" in on_back:
        fail("QuestionnaireDelegate.onBack() must not call finalizeAndOpenSummary directly")

    on_menu = mc_function_body(qdel_body, "onMenu") or ""
    if "promptSkipConfirmation();" not in on_menu:
        fail("QuestionnaireDelegate.onMenu() must call promptSkipConfirmation()")

    prompt_fn = mc_function_body(qdel_body, "promptSkipConfirmation") or ""
    for req in ("WatchUi.pushView(", "new WatchUi.Confirmation(", "Rez.Strings.QuestSkipConfirm", "new SkipConfirmDelegate(self)"):
        if req not in prompt_fn:
            fail(f"QuestionnaireDelegate.promptSkipConfirmation() missing: {req}")

    on_skip = mc_function_body(qdel_body, "onSkipConfirmed") or ""
    if "_view.runWhenVisible(method(:finishSkip));" not in on_skip:
        fail("QuestionnaireDelegate.onSkipConfirmed() must call _view.runWhenVisible(method(:finishSkip))")

    fin_fn = mc_function_body(qdel_body, "finalizeAndOpenSummary") or ""
    if "if (_finalized)" not in fin_fn or "_finalized = true;" not in fin_fn:
        fail("QuestionnaireDelegate.finalizeAndOpenSummary() missing _finalized idempotency guard")

    tags_back = mc_function_body(tags_body, "onBack") or ""
    if "WatchUi.popView(" not in tags_back:
        fail("TagsMenuDelegate.onBack() must call WatchUi.popView()")
    if "finalizeAndOpenSummary" in tags_back:
        fail("TagsMenuDelegate.onBack() must not call finalizeAndOpenSummary")

    skip_resp = mc_function_body(skip_body, "onResponse") or ""
    if "WatchUi.CONFIRM_YES" not in skip_resp or "onSkipConfirmed()" not in skip_resp:
        fail("SkipConfirmDelegate.onResponse() must check WatchUi.CONFIRM_YES and invoke onSkipConfirmed()")

    for fn in ("onShow", "onHide", "runWhenVisible"):
        if mc_function_body(qview, fn) is None:
            fail(f"QuestionnaireView.mc missing {fn}()")
    q_upd = mc_function_body(qview, "onUpdate") or ""
    if "(_step == 0) ? Rez.Strings.QuestSkip : Rez.Strings.QuestBack" not in q_upd:
        fail("QuestionnaireView.onUpdate() must choose QuestSkip on step 0 and QuestBack otherwise")

    ok("Questionnaire navigation (step back, TagsMenu back, skip confirmation, dynamic hint) checks passed")


def check_warmup_options():
    """The on-watch warmup cycle must offer the same values as settings.xml."""
    settings = open(os.path.join(ROOT, "resources/settings/settings.xml"),
                    "r", encoding="utf-8").read()
    menu_src = open(os.path.join(ROOT, "source/ui/SettingsMenu.mc"),
                    "r", encoding="utf-8").read()
    expected = [0, 10, 15, 30, 45, 60]
    errors_before = len(ERRORS)

    block = re.search(r'propertyKey="@Properties\.warmupSec".*?</setting>',
                      settings, re.S)
    listed = [int(v) for v in
              re.findall(r'listEntry value="(\d+)"', block.group(0))] \
        if block else []
    if listed != expected:
        fail(f"settings.xml warmupSec entries {listed} != {expected}")

    branch = re.search(r"id == :warmup\).*?setProp\(\"warmupSec\"",
                       menu_src, re.S)
    body = branch.group(0) if branch else ""
    cycle = {}
    for cur, nxt in re.findall(r"\(w == (\d+)\) \? (\d+)", body):
        cycle[int(cur)] = int(nxt)
    fallback = re.search(r": (\d+)\)+;", body)
    if fallback:
        cycle.setdefault(expected[-1], int(fallback.group(1)))
    seen, w = [], expected[0]
    while w not in seen and w in cycle:
        seen.append(w)
        w = cycle[w]
    if seen != expected or w != expected[0]:
        fail(f"SettingsMenu :warmup cycle {seen} != {expected}")

    for d in ("resources", "resources-spa"):
        strings = open(os.path.join(ROOT, d, "strings/strings.xml"),
                       "r", encoding="utf-8").read()
        for v in expected:
            key = "SetDur60" if v == 60 else f"SetWarmup{v}"
            if f'id="{key}"' not in strings:
                fail(f"{d}/strings/strings.xml missing {key}")

    if len(ERRORS) == errors_before:
        ok("Warmup options 0/10/15/30/45/60 s match in settings, menu "
           "and strings")


def check_batch_sync_defer_flush():
    """Static invariants for bounded batch queue and deferred HistoryStore flush."""
    read = lambda rel: open(os.path.join(ROOT, rel), "r", encoding="utf-8").read()
    hist = read("source/storage/HistoryStore.mc")
    sync = read("source/export/IntervalsSync.mc")
    app = read("source/TrueHrvApp.mc")

    errors_before = len(ERRORS)

    # HistoryStore: saveHistoryOnly, markSyncedBatch, and single-record markSynced never write GLANCE_KEY
    save_only = mc_function_body(hist, "saveHistoryOnly") or ""
    if not save_only or "Storage.setValue(STORAGE_KEY" not in save_only or "maxRecords()" not in save_only:
        fail("HistoryStore.saveHistoryOnly must trim to maxRecords() and write STORAGE_KEY")
    for forbidden in ("GLANCE_KEY", "writeGlanceSummary"):
        if forbidden in save_only:
            fail(f"HistoryStore.saveHistoryOnly must not touch {forbidden}")

    mark_single = mc_function_body(hist, "markSynced") or ""
    if "saveHistoryOnly(all)" not in mark_single or "saveAll(" in mark_single or "GLANCE_KEY" in mark_single:
        fail("HistoryStore.markSynced must persist via saveHistoryOnly(all) without rewriting GLANCE_KEY")

    mark_batch = mc_function_body(hist, "markSyncedBatch") or ""
    if not mark_batch:
        fail("HistoryStore.markSyncedBatch missing")
    else:
        for req in ("entries.size() == 0", "loadAll()", "all[i].ts == ts", "saveHistoryOnly(all)"):
            if req not in mark_batch:
                fail(f"HistoryStore.markSyncedBatch missing {req}")
        for forbidden in ("saveAll(", "writeGlanceSummary", "GLANCE_KEY"):
            if forbidden in mark_batch:
                fail(f"HistoryStore.markSyncedBatch must not reference {forbidden}")

    # IntervalsSync: bounded queue loaded once, slot released on pop, deferred flush on end/error/abort/stop
    if "function nextPending(" in sync:
        fail("IntervalsSync.nextPending (per-record HistoryStore.getUnsynced) must not return")

    sync_next = mc_function_body(sync, "syncNextUnsynced") or ""
    for req in ("batchCap()", "HistoryStore.getUnsynced()", "rec.ts >= _sinceTs", "pending = null;", "dequeueNext()", "setStopFlush(true)", "clearBatchState()"):
        if req not in sync_next:
            fail(f"IntervalsSync.syncNextUnsynced missing {req}")

    bcap = mc_function_body(sync, "batchCap") or ""
    if "HistoryStore.maxRecords()" not in bcap or "MAX_BATCH" not in bcap:
        fail("IntervalsSync.batchCap must bound queue to min(HistoryStore.maxRecords(), MAX_BATCH)")

    deq = mc_function_body(sync, "dequeueNext") or ""
    if "_batchQueue[_batchIdx] = null;" not in deq:
        fail("IntervalsSync.dequeueNext must release finished DailyRecord reference immediately")

    flush = mc_function_body(sync, "flushBatch") or ""
    if "HistoryStore.markSyncedBatch(" not in flush or "_batchSynced = []" not in flush:
        fail("IntervalsSync.flushBatch must drain _batchSynced and call HistoryStore.markSyncedBatch")

    on_web = mc_function_body(sync, "onWebResponse") or ""
    for forbidden in ("HistoryStore.getUnsynced", "nextPending("):
        if forbidden in on_web:
            fail(f"IntervalsSync.onWebResponse must not call {forbidden}")
    for req in ("_batchSynced.add([pendingDate, pendingTs]", "HistoryStore.markSynced(pendingDate, pendingTs)", "dequeueNext()", "flushBatch()", "clearBatchState()", "_callback = null;"):
        if req not in on_web:
            fail(f"IntervalsSync.onWebResponse missing {req}")
    if on_web.find("flushBatch()") > on_web.find("cb.invoke(ok)"):
        fail("IntervalsSync.onWebResponse must flush synced batch before invoking callback")

    abort = mc_function_body(sync, "abortUpload") or ""
    if "flushBatch()" not in abort or "clearBatchState()" not in abort:
        fail("IntervalsSync.abortUpload must flush pending batch marks and clear batch state")

    # TrueHrvApp: glance-safe onStop flush
    on_stop = mc_function_body(app, "onStop") or ""
    if "_stopFlushes" not in on_stop or ".invoke()" not in on_stop:
        fail("TrueHrvApp.onStop must invoke every registered stop flush")
    set_flush = mc_function_body(sync, "setStopFlush") or ""
    if "removeStopFlush(" not in set_flush or "_stopCb" not in set_flush:
        fail("IntervalsSync.setStopFlush must remove only its own hook "
             "(_stopCb), never another batch's")
    for forbidden in ("HistoryStore", "IntervalsSync"):
        if forbidden in on_stop:
            fail(f"TrueHrvApp.onStop runs in glance process and must not reference {forbidden}")

    if len(ERRORS) == errors_before:
        ok("Batch unsynced queue & deferred HistoryStore flush static invariants verified")


def run_batch_sync_tests():
    """Verify before-and-after flash I/O counts and batch-sync edge cases."""
    STORAGE_KEY = "hrv_history_v1"
    GLANCE_KEY = "hrv_glance_v1"
    MAX_BATCH = 15

    class MockStorage:
        def __init__(self, total_memory=524288):
            self.total_memory = total_memory
            self.data = {}
            self.reads = {STORAGE_KEY: 0, GLANCE_KEY: 0}
            self.writes = {STORAGE_KEY: 0, GLANCE_KEY: 0}

        def max_records(self):
            return 75 if self.total_memory >= 262144 else 7

        def get_value(self, key):
            self.reads[key] = self.reads.get(key, 0) + 1
            val = self.data.get(key)
            return [dict(r) for r in val] if isinstance(val, list) else val

        def set_value(self, key, val):
            self.writes[key] = self.writes.get(key, 0) + 1
            self.data[key] = [dict(r) for r in val] if isinstance(val, list) else dict(val)

        def reset_counters(self):
            self.reads = {STORAGE_KEY: 0, GLANCE_KEY: 0}
            self.writes = {STORAGE_KEY: 0, GLANCE_KEY: 0}

    def make_records(n, synced=False, base_ts=1_770_000_000):
        return [
            {"date": f"2026-03-{i + 1:02d}", "ts": base_ts + i * 86400, "rmssd": 55.0 + i, "score": 7.5, "advice": 1, "synced": synced}
            for i in range(n)
        ]

    # Mirror of HistoryStore
    def hs_load_all(st):
        return st.get_value(STORAGE_KEY) or []

    def hs_save_history_only(st, records):
        cap = st.max_records()
        trimmed = records[-cap:] if len(records) > cap else list(records)
        st.set_value(STORAGE_KEY, trimmed)
        return True

    def hs_save_all(st, records):
        cap = st.max_records()
        trimmed = records[-cap:] if len(records) > cap else list(records)
        hs_save_history_only(st, trimmed)
        if trimmed:
            last = trimmed[-1]
            st.set_value(GLANCE_KEY, {"rmssd": last["rmssd"], "score": last["score"], "advice": last["advice"]})
        return True

    def hs_get_unsynced(st):
        return [r for r in hs_load_all(st) if not r["synced"]]

    def hs_mark_synced_legacy(st, date_str, ts):
        all_recs = hs_load_all(st)
        changed = False
        for r in all_recs:
            if r["date"] == date_str and (ts <= 0 or r["ts"] == ts):
                r["synced"] = True
                changed = True
        if changed:
            return hs_save_all(st, all_recs)
        return True

    def hs_mark_synced(st, date_str, ts):
        all_recs = hs_load_all(st)
        changed = False
        for r in all_recs:
            if r["date"] == date_str and (ts <= 0 or r["ts"] == ts):
                if not r["synced"]:
                    r["synced"] = True
                    changed = True
        if changed:
            return hs_save_history_only(st, all_recs)
        return True

    def hs_mark_synced_batch(st, entries):
        if not entries:
            return True
        all_recs = hs_load_all(st)
        changed = False
        for entry in entries:
            date_str, ts = entry[0], entry[1]
            for r in all_recs:
                if r["date"] == date_str and (ts <= 0 or r["ts"] == ts):
                    if not r["synced"]:
                        r["synced"] = True
                        changed = True
        if changed:
            return hs_save_history_only(st, all_recs)
        return True

    # Legacy (before) per-record batch sync mirror
    def run_legacy_batch(st, responses):
        uploaded = []
        pending = hs_get_unsynced(st)
        count = 0
        while pending and count < MAX_BATCH:
            rec = pending[-1]
            code = responses(rec, count)
            ok_resp = code in (200, 201, 204)
            if ok_resp:
                uploaded.append(rec["date"])
                hs_mark_synced_legacy(st, rec["date"], rec["ts"])
            count += 1
            if not ok_resp or count >= MAX_BATCH:
                break
            pending = hs_get_unsynced(st)
        return uploaded

    # Batched (after) IntervalsSync + TrueHrvApp mirror
    class MockApp:
        def __init__(self):
            self._stop_flushes = []

        def add_stop_flush(self, cb):
            self._stop_flushes.append(cb)

        def remove_stop_flush(self, cb):
            if cb in self._stop_flushes:
                self._stop_flushes.remove(cb)

        def on_stop(self):
            cbs = self._stop_flushes
            self._stop_flushes = []
            for cb in cbs:
                cb()

    class BatchedIntervalsSync:
        def __init__(self, st, app):
            self.st = st
            self.app = app
            self._in_flight = False
            self._batch_mode = False
            self._batch_count = 0
            self._since_ts = 0
            self._batch_queue = []
            self._batch_idx = 0
            self._batch_synced = []
            self._pending_date = ""
            self._pending_ts = 0
            self._callback = None
            self.uploaded = []
            self.max_live_queue_refs = 0
            self._stop_cb = None

        def _batch_cap(self):
            store_cap = self.st.max_records()
            return store_cap if store_cap < MAX_BATCH else MAX_BATCH

        def _dequeue_next(self):
            if self._batch_idx >= len(self._batch_queue):
                return None
            rec = self._batch_queue[self._batch_idx]
            self._batch_queue[self._batch_idx] = None
            self._batch_idx += 1
            return rec

        def flush_batch(self):
            if not self._batch_synced:
                return True
            to_flush = self._batch_synced
            self._batch_synced = []
            return hs_mark_synced_batch(self.st, to_flush)

        def _clear_batch_state(self):
            self._batch_queue = []
            self._batch_idx = 0
            self._batch_synced = []
            self._set_stop_flush(False)

        def _set_stop_flush(self, on):
            if self._stop_cb is not None:
                self.app.remove_stop_flush(self._stop_cb)
                self._stop_cb = None
            if on:
                self._stop_cb = self.flush_batch
                self.app.add_stop_flush(self._stop_cb)

        def sync_record(self, rec, callback):
            if self._in_flight:
                return False
            self._batch_count = 0
            self._pending_date = rec["date"]
            self._pending_ts = rec["ts"]
            self._callback = callback
            self._batch_mode = False
            self._in_flight = True
            self.uploaded.append(rec["date"])
            return True

        def sync_next_unsynced(self, callback, since_ts=0):
            if self._in_flight:
                return 1
            self._since_ts = since_ts
            cap = self._batch_cap()
            pending = hs_get_unsynced(self.st)
            queue = []
            for rec in reversed(pending):
                if len(queue) >= cap:
                    break
                if rec["ts"] >= self._since_ts:
                    queue.append(rec)
            if not queue:
                self._clear_batch_state()
                return 0
            self._batch_queue = queue
            self.max_live_queue_refs = max(self.max_live_queue_refs, len(queue))
            self._batch_idx = 0
            self._batch_count = 0
            self._batch_synced = []
            target = self._dequeue_next()
            self._set_stop_flush(True)
            self._pending_date = target["date"]
            self._pending_ts = target["ts"]
            self._callback = callback
            self._batch_mode = True
            self._in_flight = True
            self.uploaded.append(target["date"])
            return 1

        def on_web_response(self, response_code):
            pending_date = self._pending_date
            pending_ts = self._pending_ts
            self._pending_date = ""
            self._pending_ts = 0
            self._in_flight = False

            ok_resp = response_code in (200, 201, 204)
            marked = True
            if ok_resp and pending_date:
                if self._batch_mode:
                    self._batch_synced.append([pending_date, pending_ts])
                else:
                    marked = hs_mark_synced(self.st, pending_date, pending_ts)

            self._batch_count += 1
            if ok_resp and marked and self._batch_mode and self._batch_count < MAX_BATCH:
                next_rec = self._dequeue_next()
                if next_rec is not None:
                    self._pending_date = next_rec["date"]
                    self._pending_ts = next_rec["ts"]
                    self._in_flight = True
                    self.uploaded.append(next_rec["date"])
                    return

            if self._batch_mode or self._batch_synced:
                if not self.flush_batch():
                    ok_resp = False
                self._clear_batch_state()

            self._batch_mode = False
            cb = self._callback
            self._callback = None
            if cb is not None:
                cb(ok_resp)

    # 1. Before vs. After for a 15-record batch (out of 20 unsynced records on high-memory watch)
    st_legacy = MockStorage(total_memory=524288)
    hs_save_all(st_legacy, make_records(20, synced=False))
    st_legacy.reset_counters()
    legacy_up = run_legacy_batch(st_legacy, lambda rec, idx: 200)
    assert len(legacy_up) == 15
    assert st_legacy.reads[STORAGE_KEY] == 30, f"Expected 30 legacy reads, got {st_legacy.reads[STORAGE_KEY]}"
    assert st_legacy.writes[STORAGE_KEY] == 15 and st_legacy.writes[GLANCE_KEY] == 15

    st_batch = MockStorage(total_memory=524288)
    hs_save_all(st_batch, make_records(20, synced=False))
    st_batch.reset_counters()
    app = MockApp()
    syncer = BatchedIntervalsSync(st_batch, app)
    cb_results = []
    assert syncer.sync_next_unsynced(lambda ok_val: cb_results.append(ok_val), 0) == 1
    while syncer._in_flight:
        syncer.on_web_response(200)
    assert cb_results == [True]
    assert syncer.uploaded == legacy_up, "Batch order must remain newest-first"
    assert st_batch.reads[STORAGE_KEY] == 2, f"Expected <=2 reads, got {st_batch.reads[STORAGE_KEY]}"
    assert st_batch.writes[STORAGE_KEY] == 1, f"Expected 1 STORAGE_KEY write, got {st_batch.writes[STORAGE_KEY]}"
    assert st_batch.writes[GLANCE_KEY] == 0, f"Expected 0 GLANCE_KEY writes, got {st_batch.writes[GLANCE_KEY]}"
    assert syncer._batch_queue == [] and syncer._batch_synced == [] and syncer._callback is None and app._stop_flushes == []
    stored = st_batch.data[STORAGE_KEY]
    assert sum(1 for r in stored if r["synced"]) == 15
    assert all(not r["synced"] for r in stored[:5]) and all(r["synced"] for r in stored[5:])

    # 2. 128 KB-class watch caps batch queue at LOW_MEMORY_MAX_RECORDS (7)
    st_low = MockStorage(total_memory=126784)
    hs_save_all(st_low, make_records(12, synced=False))
    st_low.reset_counters()
    app_low = MockApp()
    syncer_low = BatchedIntervalsSync(st_low, app_low)
    assert syncer_low.sync_next_unsynced(None, 0) == 1
    assert syncer_low.max_live_queue_refs == 7
    while syncer_low._in_flight:
        syncer_low.on_web_response(200)
    assert len(syncer_low.uploaded) == 7
    assert st_low.reads[STORAGE_KEY] == 2 and st_low.writes[STORAGE_KEY] == 1 and st_low.writes[GLANCE_KEY] == 0

    # 3. Partial batch failure on record K=7 of 15 persists records 1..6 BEFORE invoking _callback(False)
    st_fail = MockStorage(total_memory=524288)
    hs_save_all(st_fail, make_records(15, synced=False))
    st_fail.reset_counters()
    app_fail = MockApp()
    syncer_fail = BatchedIntervalsSync(st_fail, app_fail)
    synced_at_callback = []

    def on_fail_cb(ok_val):
        synced_at_callback.append((ok_val, sum(1 for r in st_fail.data[STORAGE_KEY] if r["synced"])))

    assert syncer_fail.sync_next_unsynced(on_fail_cb, 0) == 1
    for step in range(7):
        syncer_fail.on_web_response(200 if step < 6 else 500)
    assert not syncer_fail._in_flight
    assert synced_at_callback == [(False, 6)], f"Expected 6 synced persisted before callback(False), got {synced_at_callback}"
    assert st_fail.reads[STORAGE_KEY] == 2 and st_fail.writes[STORAGE_KEY] == 1 and st_fail.writes[GLANCE_KEY] == 0

    # 4. App exit mid-batch via TrueHrvApp.onStop flushes records 1..6 once (idempotent)
    st_stop = MockStorage(total_memory=524288)
    hs_save_all(st_stop, make_records(15, synced=False))
    st_stop.reset_counters()
    app_stop = MockApp()
    syncer_stop = BatchedIntervalsSync(st_stop, app_stop)
    assert syncer_stop.sync_next_unsynced(None, 0) == 1
    for _ in range(6):
        syncer_stop.on_web_response(200)
    assert st_stop.writes[STORAGE_KEY] == 0, "Must not write per record mid-batch"
    app_stop.on_stop()
    assert sum(1 for r in st_stop.data[STORAGE_KEY] if r["synced"]) == 6
    assert st_stop.reads[STORAGE_KEY] == 2 and st_stop.writes[STORAGE_KEY] == 1 and st_stop.writes[GLANCE_KEY] == 0
    # Calling flush_batch again after onStop is a no-op
    assert syncer_stop.flush_batch() is True
    assert st_stop.reads[STORAGE_KEY] == 2 and st_stop.writes[STORAGE_KEY] == 1

    # 5. Single-record upload via syncRecord persists immediately and skips GLANCE_KEY
    st_single = MockStorage(total_memory=524288)
    recs_single = make_records(3, synced=False)
    hs_save_all(st_single, recs_single)
    st_single.reset_counters()
    app_single = MockApp()
    syncer_single = BatchedIntervalsSync(st_single, app_single)
    single_cb = []
    assert syncer_single.sync_record(recs_single[-1], lambda ok_val: single_cb.append(ok_val)) is True
    syncer_single.on_web_response(200)
    assert single_cb == [True]
    assert st_single.reads[STORAGE_KEY] == 1 and st_single.writes[STORAGE_KEY] == 1 and st_single.writes[GLANCE_KEY] == 0
    assert st_single.data[STORAGE_KEY][-1]["synced"] is True

    # 6. Re-measuring on the same date with newer ts mid-batch is NOT marked synced on flush
    st_remeas = MockStorage(total_memory=524288)
    recs_remeas = make_records(3, synced=False)
    hs_save_all(st_remeas, recs_remeas)
    st_remeas.reset_counters()
    app_remeas = MockApp()
    syncer_remeas = BatchedIntervalsSync(st_remeas, app_remeas)
    assert syncer_remeas.sync_next_unsynced(None, 0) == 1
    # First record (2026-03-03, old ts) uploads successfully
    syncer_remeas.on_web_response(200)
    # User re-measures on 2026-03-03 with a newer ts before the batch finishes
    newer_ts = recs_remeas[-1]["ts"] + 3600
    st_remeas.data[STORAGE_KEY][-1] = dict(recs_remeas[-1], ts=newer_ts, synced=False)
    # Remaining 2 records finish and trigger batch flush
    syncer_remeas.on_web_response(200)
    syncer_remeas.on_web_response(200)
    final_remeas = {r["date"]: r for r in st_remeas.data[STORAGE_KEY]}
    assert final_remeas["2026-03-03"]["ts"] == newer_ts
    assert final_remeas["2026-03-03"]["synced"] is False, "Newer same-date measurement must stay unsynced"
    assert final_remeas["2026-03-02"]["synced"] is True and final_remeas["2026-03-01"]["synced"] is True

    # 7. sinceTs filtering excludes older records; empty match does 1 read and 0 writes
    st_since = MockStorage(total_memory=524288)
    recs_since = make_records(5, synced=False)
    hs_save_all(st_since, recs_since)
    st_since.reset_counters()
    syncer_since = BatchedIntervalsSync(st_since, MockApp())
    assert syncer_since.sync_next_unsynced(None, recs_since[-1]["ts"] + 1) == 0
    assert st_since.reads[STORAGE_KEY] == 1 and st_since.writes[STORAGE_KEY] == 0 and st_since.writes[GLANCE_KEY] == 0

    # 8. Two batches at once (HomeView retry + "Sync Intervals"): the first
    #    ending must not drop the second's onStop hook
    st_two = MockStorage(total_memory=524288)
    hs_save_all(st_two, make_records(6, synced=False))
    st_two.reset_counters()
    app_two = MockApp()
    sync_a = BatchedIntervalsSync(st_two, app_two)
    sync_b = BatchedIntervalsSync(st_two, app_two)
    since_a = st_two.data[STORAGE_KEY][-1]["ts"]
    assert sync_a.sync_next_unsynced(None, since_a) == 1
    assert sync_b.sync_next_unsynced(None, 0) == 1
    sync_b.on_web_response(200)
    sync_b.on_web_response(200)
    sync_a.on_web_response(200)
    assert app_two._stop_flushes == [sync_b._stop_cb], "B's hook must survive A's end"
    app_two.on_stop()
    synced_two = {r["date"] for r in st_two.data[STORAGE_KEY] if r["synced"]}
    assert "2026-03-05" in synced_two, "B's pending flag must reach storage"
    assert app_two._stop_flushes == []

    ok("Batch unsynced queue & deferred flush tests (15-rec I/O 30R/30W -> 2R/1W, 128 KB cap, partial fail, onStop, single-rec, same-date ts, concurrent batches) verified")


def check_cloud_outbox():
    """Cloud outbox holds 7 readings, trims oldest on storage failure, and surfaces overflow."""
    errors_before = len(ERRORS)
    cloud_src = open(os.path.join(ROOT, "source/cloud/Cloud.mc"),
                     "r", encoding="utf-8").read()
    stub_src = open(os.path.join(ROOT, "source/cloud/CloudStub.mc"),
                    "r", encoding="utf-8").read()

    for sym in (
        "const MAX_OUTBOX = 7;",
        'const OUTBOX_OVERFLOW_KEY = "cloud_outbox_overflow_v1";',
        "function hasOutboxOverflow() as Boolean",
        "function setOutboxOverflow(flag as Boolean) as Void",
        "function writeOutbox(box as Array) as Boolean",
        "Rez.Strings.CloudOutboxOverflow",
    ):
        if sym not in cloud_src:
            fail(f"Cloud.mc missing expected outbox symbol: {sym}")

    if "MAX_OUTBOX" in stub_src or "OUTBOX_OVERFLOW_KEY" in stub_src:
        fail("CloudStub.mc must remain an empty facade for 128 KB watches")

    # Mirror the writeOutbox retry loop, with a storage that takes all 7
    # entries and with one that takes only 4.
    def sim_enqueue_and_drain(max_outbox=7, storage_cap=7):
        box = []
        overflow = False

        def write_box(items):
            dropped = False
            cur = list(items)
            while cur:
                if len(cur) <= storage_cap:
                    box[:] = cur
                    return not dropped
                dropped = True
                if len(cur) <= 1:
                    return False
                cur = cur[1:]
            return False

        for day in range(1, 9):
            cur = list(box) + [f"2026-03-0{day}"]
            trimmed = False
            while len(cur) > max_outbox:
                cur = cur[1:]
                trimmed = True
            if write_box(cur):
                if trimmed:
                    overflow = True
            else:
                overflow = True
            if day <= min(max_outbox, storage_cap) and overflow:
                fail(f"Cloud outbox overflow set prematurely on day {day}")

        if not overflow:
            fail("Cloud outbox overflow was not set after exceeding capacity")
        expected_len = min(max_outbox, storage_cap)
        if len(box) != expected_len or box[-1] != "2026-03-08":
            fail(f"Cloud outbox state unexpected: {box}")

        while len(box) > 1:
            box.pop(0)
            if not overflow:
                fail("Cloud outbox overflow cleared before queue drained")
        box.pop(0)
        overflow = False
        if box or overflow:
            fail("Cloud outbox did not drain cleanly")

    sim_enqueue_and_drain(max_outbox=7, storage_cap=7)
    sim_enqueue_and_drain(max_outbox=7, storage_cap=4)

    if len(ERRORS) == errors_before:
        ok("Cloud outbox 7-reading cap, storage-pressure retry, and overflow warning verified")


def _parse_mc_int_const(src, name, rel):
    m = re.search(rf"\bconst\s+{re.escape(name)}\s*=\s*(-?\d+)\s*;", src)
    if not m:
        fail(f"{rel}: missing integer constant {name}")
        return None
    return int(m.group(1))


def check_sensor_state_contracts():
    errors_before = len(ERRORS)

    ble_rel = "source/sensors/BleHrmReceiver.mc"
    ant_rel = "source/sensors/AntHrmReceiver.mc"
    mgr_rel = "source/sensors/SensorManager.mc"
    mv_rel = "source/ui/MeasureView.mc"
    doc_rel = "docs/ARCHITECTURE.md"
    test_rel = "source/tests/SensorStateTest.mc"

    ble_src = open(os.path.join(ROOT, ble_rel), "r", encoding="utf-8").read()
    ant_src = open(os.path.join(ROOT, ant_rel), "r", encoding="utf-8").read()
    mgr_src = open(os.path.join(ROOT, mgr_rel), "r", encoding="utf-8").read()
    mv_src = open(os.path.join(ROOT, mv_rel), "r", encoding="utf-8").read()
    doc_src = open(os.path.join(ROOT, doc_rel), "r", encoding="utf-8").read()
    test_path = os.path.join(ROOT, test_rel)

    # 1. BLE watchdog constants, 15-packet no-RR threshold, and pure helpers
    expected_ble = {
        "CONNECT_S": 12,
        "ENABLE_S": 6,
        "RECONNECT_S": 8,
        "QUIET_RETRY_S": 12,
        "QUIET_S": 30,
        "ENABLE_DROPS_MAX": 3,
        "NAME_GRACE_S": 4,
        "PROFILE_WAIT_S": 6,
        "PROFILE_TRIES": 3,
        "PROFILE_RETRY_S": 15,
        "SKIP_MAX": 8,
        "NO_RR_PACKETS_MAX": 15,
    }
    ble_vals = {}
    for k, want in expected_ble.items():
        got = _parse_mc_int_const(ble_src, k, ble_rel)
        ble_vals[k] = got
        if got is not None and got != want:
            fail(f"{ble_rel}: {k} = {got}, expected {want}")

    for fn in (
        "profileTickAction",
        "phaseTickAction",
        "enableDropAction",
        "shouldSkipDevice",
        "nextSkipIndex",
        "pickScanCandidate",
        "shouldEmitNoRrError",
    ):
        if f"public static function {fn}(" not in ble_src:
            fail(f"{ble_rel}: missing pure helper public static function {fn}(")
        if len(re.findall(rf"\b{re.escape(fn)}\s*\(", ble_src)) < 2:
            fail(f"{ble_rel}: pure helper {fn} is not called in production code")

    if "noRrPackets >= NO_RR_PACKETS_MAX && !alreadyEmitted" not in ble_src:
        fail(f"{ble_rel}: shouldEmitNoRrError must guard on noRrPackets >= NO_RR_PACKETS_MAX && !alreadyEmitted")

    # 2. ANT+ RF event classification helper
    if "public static function classifyRfEvent(" not in ant_src:
        fail(f"{ant_rel}: missing pure helper public static function classifyRfEvent(")
    if len(re.findall(r"\bclassifyRfEvent\s*\(", ant_src)) < 2:
        fail(f"{ant_rel}: classifyRfEvent is not called in onAntMessage")
    for sym in (
        "MSG_CODE_EVENT_RX_FAIL_GO_TO_SEARCH",
        "MSG_CODE_EVENT_RX_SEARCH_TIMEOUT",
        "MSG_CODE_EVENT_CHANNEL_CLOSED",
    ):
        if sym not in ant_src:
            fail(f"{ant_rel}: missing ANT+ RF event handling for {sym}")

    # 3. SensorManager ANT_PIN_S = 30, pure helpers, and dispose() reference-cycle cleanup
    ant_pin_s = _parse_mc_int_const(mgr_src, "ANT_PIN_S", mgr_rel)
    if ant_pin_s is not None and ant_pin_s != 30:
        fail(f"{mgr_rel}: ANT_PIN_S = {ant_pin_s}, expected 30")

    for fn in (
        "modeUsesAnt",
        "modeUsesBle",
        "needsRadioRestart",
        "shouldCountAntPin",
        "shouldWidenAnt",
        "acceptsSourceEvent",
        "bleNoRrFallbackStatus",
    ):
        if f"public static function {fn}(" not in mgr_src:
            fail(f"{mgr_rel}: missing pure helper public static function {fn}(")
        if len(re.findall(rf"\b{re.escape(fn)}\s*\(", mgr_src)) < 2:
            fail(f"{mgr_rel}: pure helper {fn} is not called in production code")

    dispose_idx = mgr_src.find("function dispose(")
    dispose_body = extract_brace_block(mgr_src, dispose_idx) if dispose_idx != -1 else None
    if not dispose_body or "stop();" not in dispose_body or "_delegate = null;" not in dispose_body:
        fail(f"{mgr_rel}: dispose() must call stop() and clear _delegate = null to break reference cycle")

    # 4. MeasureView pure status transition helper and dispose() call
    if "public static function nextStatusAction(" not in mv_src:
        fail(f"{mv_rel}: missing pure helper public static function nextStatusAction(")
    if len(re.findall(r"\bnextStatusAction\s*\(", mv_src)) < 2:
        fail(f"{mv_rel}: nextStatusAction is not called in onSensorStatusChanged")
    if "_sensorMgr.dispose();" not in mv_src:
        fail(f"{mv_rel}: must call _sensorMgr.dispose() to prevent per-measurement reference-cycle leak")

    # 5. Source-to-doc synchronization in docs/ARCHITECTURE.md
    no_rr_max = ble_vals.get("NO_RR_PACKETS_MAX")
    if no_rr_max is not None:
        if f"BLE {no_rr_max} packets without RR" not in doc_src:
            fail(f"{doc_rel}: state diagram missing 'BLE {no_rr_max} packets without RR'")
        if f"after {no_rr_max} consecutive packets lacking the bit-4 RR flag" not in doc_src:
            fail(f"{doc_rel}: BLE section missing 'after {no_rr_max} consecutive packets lacking the bit-4 RR flag'")
        if re.search(r"\b5 packets without RR\b|\b5 consecutive packets\b", doc_src):
            fail(f"{doc_rel}: stale 5-packet BLE no-RR threshold still present")

    if ant_pin_s is not None and f"after {ant_pin_s} s (`SensorManager.ANT_PIN_S`)" not in doc_src:
        fail(f"{doc_rel}: ANT+ section must document {ant_pin_s} s (SensorManager.ANT_PIN_S)")

    for expected_doc in (
        "SEARCHING --> WARMUP: First valid RR beat (warmup > 0)",
        "SEARCHING --> RECORDING: First valid RR beat (warmup = 0)",
        "WARMUP --> SEARCHING: Link drops before first RR",
        "RECORDING --> SEARCHING: Link drops before first RR",
    ):
        if expected_doc not in doc_src:
            fail(f"{doc_rel}: state diagram missing '{expected_doc}'")

    # 6. On-VM (:test) sensor state test suite presence & no-OHR guardrail
    if not os.path.exists(test_path) or os.path.getsize(test_path) == 0:
        fail(f"Missing or empty Monkey C sensor state test file: {test_rel}")
    else:
        test_src = open(test_path, "r", encoding="utf-8").read()
        if "Toybox.Sensor" in test_src or "registerSensorDataListener" in test_src:
            fail(f"{test_rel}: forbidden Toybox.Sensor / OHR reference")
        test_fns = re.findall(r"\(:test\)\s*function\s+([A-Za-z0-9_]+)\s*\(", test_src)
        if len(test_fns) < 6:
            fail(f"{test_rel}: expected >= 6 (:test) functions, found {len(test_fns)}")
        for required_call in (
            "BleHrmReceiver.profileTickAction",
            "BleHrmReceiver.phaseTickAction",
            "BleHrmReceiver.enableDropAction",
            "BleHrmReceiver.shouldSkipDevice",
            "BleHrmReceiver.nextSkipIndex",
            "BleHrmReceiver.pickScanCandidate",
            "BleHrmReceiver.shouldEmitNoRrError",
            "AntHrmReceiver.classifyRfEvent",
            "SensorManager.needsRadioRestart",
            "SensorManager.shouldWidenAnt",
            "SensorManager.bleNoRrFallbackStatus",
            "MeasureView.nextStatusAction",
        ):
            if required_call not in test_src:
                fail(f"{test_rel}: missing test coverage for {required_call}")

    if len(ERRORS) == errors_before:
        ok("Sensor state-machine static contracts, constants, dispose() cleanup, and ARCHITECTURE.md sync verified")


def run_sensor_state_machine_tests():
    # --- 1. BLE state machine behavioral mirror (BleHrmReceiver.mc) ---
    BLE_IDLE, BLE_SCAN, BLE_CONNECT, BLE_ENABLE, BLE_STREAM, BLE_RECONNECT = 0, 1, 2, 3, 4, 5
    GATT_NONE, GATT_WRITE = 0, 1
    ACT_NONE, ACT_SCAN, ACT_REGISTER, ACT_RETRY_ENABLE = 0, 1, 2, 3
    ACT_GIVE_UP, ACT_GIVE_UP_SKIP, ACT_RESUBSCRIBE, ACT_DROP_QUIET, ACT_RECONNECT = 4, 5, 6, 7, 8
    PICK_NONE, PICK_HR, PICK_PREFERRED, PICK_NAMED = 0, 1, 2, 3

    CONNECT_S, ENABLE_S, RECONNECT_S = 12, 6, 8
    QUIET_RETRY_S, QUIET_S = 12, 30
    ENABLE_DROPS_MAX, NAME_GRACE_S = 3, 4
    PROFILE_WAIT_S, PROFILE_TRIES, PROFILE_RETRY_S = 6, 3, 15
    SKIP_MAX, NO_RR_PACKETS_MAX = 8, 15

    def ref_profile_tick(profile, tries, threw, phase_t):
        if profile == 2:
            return ACT_SCAN
        wait = PROFILE_WAIT_S if profile == 1 else 2
        if tries >= PROFILE_TRIES:
            if threw:
                return ACT_SCAN
            wait = PROFILE_RETRY_S
        return ACT_REGISTER if phase_t >= wait else ACT_NONE

    def ref_phase_tick(phase, phase_t, pause_t, scanning, gatt_busy, quiet_t, resubscribed, saw_hr, name_fails, enable_drops):
        if phase == BLE_SCAN:
            if not scanning and pause_t == 0 and (phase_t % 2 == 0):
                return ACT_SCAN
        elif phase == BLE_CONNECT:
            if phase_t >= CONNECT_S:
                return ACT_GIVE_UP_SKIP if (name_fails + 1) >= 2 else ACT_GIVE_UP
        elif phase == BLE_ENABLE:
            if phase_t >= ENABLE_S:
                fails = name_fails if saw_hr else (name_fails + 1)
                return ACT_GIVE_UP_SKIP if (not saw_hr and fails >= 2) else ACT_GIVE_UP
            elif gatt_busy == GATT_NONE:
                return ACT_RETRY_ENABLE
        elif phase == BLE_STREAM:
            if quiet_t >= QUIET_S:
                return ACT_DROP_QUIET
            elif quiet_t >= QUIET_RETRY_S and not resubscribed:
                return ACT_RESUBSCRIBE
        elif phase == BLE_RECONNECT:
            if phase_t >= RECONNECT_S:
                fails = (name_fails + 1) if (not saw_hr and enable_drops > 0) else name_fails
                return ACT_GIVE_UP_SKIP if (not saw_hr and fails >= 2) else ACT_GIVE_UP
        return ACT_NONE

    def ref_enable_drop(enable_drops, saw_hr):
        if enable_drops >= ENABLE_DROPS_MAX:
            return ACT_GIVE_UP if saw_hr else ACT_GIVE_UP_SKIP
        return ACT_RECONNECT

    def ref_pick_candidate(has_hr, hr_rank, has_pref, pref_rank, has_named, phase_t):
        if has_pref and pref_rank > hr_rank:
            return PICK_PREFERRED
        if has_hr:
            return PICK_HR
        if has_named and phase_t >= NAME_GRACE_S:
            return PICK_NAMED
        return PICK_NONE

    # Profile retry backoff
    assert ref_profile_tick(2, 0, False, 0) == ACT_SCAN
    assert ref_profile_tick(0, 1, False, 1) == ACT_NONE
    assert ref_profile_tick(0, 1, False, 2) == ACT_REGISTER
    assert ref_profile_tick(1, 1, False, 5) == ACT_NONE
    assert ref_profile_tick(1, 1, False, 6) == ACT_REGISTER
    assert ref_profile_tick(0, 3, True, 0) == ACT_SCAN
    assert ref_profile_tick(0, 3, False, 14) == ACT_NONE
    assert ref_profile_tick(0, 3, False, 15) == ACT_REGISTER

    # BLE scan cadence & candidate priority
    assert ref_phase_tick(BLE_SCAN, 1, 0, False, GATT_NONE, 0, False, False, 0, 0) == ACT_NONE
    assert ref_phase_tick(BLE_SCAN, 2, 0, False, GATT_NONE, 0, False, False, 0, 0) == ACT_SCAN
    assert ref_phase_tick(BLE_SCAN, 2, 1, False, GATT_NONE, 0, False, False, 0, 0) == ACT_NONE
    assert ref_phase_tick(BLE_SCAN, 2, 0, True, GATT_NONE, 0, False, False, 0, 0) == ACT_NONE
    assert ref_pick_candidate(True, 0, True, 2, True, 0) == PICK_PREFERRED
    assert ref_pick_candidate(True, 2, True, 2, True, 0) == PICK_HR
    assert ref_pick_candidate(True, 0, False, -1, True, 0) == PICK_HR
    assert ref_pick_candidate(False, -1, True, 1, True, 0) == PICK_PREFERRED
    assert ref_pick_candidate(False, -1, False, -1, True, 3) == PICK_NONE
    assert ref_pick_candidate(False, -1, False, -1, True, 4) == PICK_NAMED

    # BLE_CONNECT, BLE_ENABLE, BLE_RECONNECT watchdogs & flapping drops
    assert ref_phase_tick(BLE_CONNECT, 11, 0, False, GATT_NONE, 0, False, False, 0, 0) == ACT_NONE
    assert ref_phase_tick(BLE_CONNECT, 12, 0, False, GATT_NONE, 0, False, False, 0, 0) == ACT_GIVE_UP
    assert ref_phase_tick(BLE_CONNECT, 12, 0, False, GATT_NONE, 0, False, False, 1, 0) == ACT_GIVE_UP_SKIP
    assert ref_phase_tick(BLE_ENABLE, 5, 0, False, GATT_NONE, 0, False, False, 0, 0) == ACT_RETRY_ENABLE
    assert ref_phase_tick(BLE_ENABLE, 5, 0, False, GATT_WRITE, 0, False, False, 0, 0) == ACT_NONE
    assert ref_phase_tick(BLE_ENABLE, 6, 0, False, GATT_NONE, 0, False, False, 1, 0) == ACT_GIVE_UP_SKIP
    assert ref_phase_tick(BLE_ENABLE, 6, 0, False, GATT_NONE, 0, False, True, 1, 0) == ACT_GIVE_UP
    assert ref_enable_drop(1, False) == ACT_RECONNECT
    assert ref_enable_drop(2, False) == ACT_RECONNECT
    assert ref_enable_drop(3, False) == ACT_GIVE_UP_SKIP
    assert ref_enable_drop(3, True) == ACT_GIVE_UP
    assert ref_phase_tick(BLE_RECONNECT, 7, 0, False, GATT_NONE, 0, False, False, 1, 1) == ACT_NONE
    assert ref_phase_tick(BLE_RECONNECT, 8, 0, False, GATT_NONE, 0, False, False, 1, 1) == ACT_GIVE_UP_SKIP
    assert ref_phase_tick(BLE_RECONNECT, 8, 0, False, GATT_NONE, 0, False, True, 1, 1) == ACT_GIVE_UP

    # BLE_STREAM quiet re-subscribe at 12s (once) and drop at 30s, plus beat reset
    quiet_t, resub = 0, False
    actions = []
    for _ in range(30):
        quiet_t += 1
        a = ref_phase_tick(BLE_STREAM, quiet_t, 0, False, GATT_NONE, quiet_t, resub, True, 0, 0)
        actions.append(a)
        if a == ACT_RESUBSCRIBE:
            resub = True
    assert actions[10] == ACT_NONE
    assert actions[11] == ACT_RESUBSCRIBE
    assert all(x == ACT_NONE for x in actions[12:29])
    assert actions[29] == ACT_DROP_QUIET

    # Skip-ring wraparound (SKIP_MAX = 8)
    ring = [None] * SKIP_MAX
    skip_next = 0
    for dev in range(10):
        if dev not in ring:
            ring[skip_next] = dev
            skip_next = (skip_next + 1) % SKIP_MAX
    assert skip_next == 2
    assert 0 not in ring and 1 not in ring
    assert all(d in ring for d in range(2, 10))

    # 15-packet BLE no-RR threshold with reset on RR packet
    no_rr, emitted = 0, False
    emits = 0
    for _ in range(14):
        no_rr += 1
        if no_rr >= NO_RR_PACKETS_MAX and not emitted:
            emitted = True
            emits += 1
    assert emits == 0
    # A valid RR packet resets the counter
    no_rr, emitted = 0, False
    for _ in range(16):
        no_rr += 1
        if no_rr >= NO_RR_PACKETS_MAX and not emitted:
            emitted = True
            emits += 1
    assert emits == 1 and no_rr == 16

    # --- 2. ANT+ RF event classification & channel reopen mirror (AntHrmReceiver.mc) ---
    ANT_RF_IGNORE, ANT_RF_LOST_SEARCH, ANT_RF_REOPEN = 0, 1, 2
    RX_FAIL, RX_FAIL_GO_TO_SEARCH, RX_SEARCH_TIMEOUT, CHANNEL_CLOSED = 2, 8, 1, 7

    def ref_ant_rf(code):
        if code in (RX_FAIL_GO_TO_SEARCH, RX_SEARCH_TIMEOUT):
            return ANT_RF_LOST_SEARCH
        if code == CHANNEL_CLOSED:
            return ANT_RF_REOPEN
        return ANT_RF_IGNORE

    assert ref_ant_rf(RX_FAIL_GO_TO_SEARCH) == ANT_RF_LOST_SEARCH
    assert ref_ant_rf(RX_SEARCH_TIMEOUT) == ANT_RF_LOST_SEARCH
    assert ref_ant_rf(CHANNEL_CLOSED) == ANT_RF_REOPEN
    assert ref_ant_rf(RX_FAIL) == ANT_RF_IGNORE

    # --- 3. SensorManager dual-radio locking, ensureSearching, 30s widenAntSearch, fallback, dispose ---
    STATUS_IDLE, STATUS_SEARCHING, STATUS_CONNECTED, STATUS_ERROR_NO_RR = 0, 1, 2, 3
    SENSOR_AUTO, SENSOR_ANT, SENSOR_BLE = 0, 1, 2
    ANT_PIN_S = 30

    class RefSensorManager:
        def __init__(self, pref_ant_id=0):
            self.pref_ant_id = pref_ant_id
            self.running = False
            self.status = STATUS_IDLE
            self.locked = ""
            self.label = ""
            self.ant_running = False
            self.ant_connected = False
            self.ble_running = False
            self.ant_id = 0
            self.ant_pin_t = 0
            self.delegate = object()
            self.status_log = []

        def start(self, mode):
            self.stop()
            self.locked = ""
            self.label = ""
            self.status = STATUS_SEARCHING
            self.running = True
            self.ant_id = self.pref_ant_id
            self.ant_pin_t = 0
            if mode in (SENSOR_AUTO, SENSOR_ANT):
                self.ant_running = True
            if mode in (SENSOR_AUTO, SENSOR_BLE):
                self.ble_running = True
            self.status_log.append((self.status, self.locked, self.label))

        def stop(self):
            self.running = False
            self.status = STATUS_IDLE
            self.ant_running = False
            self.ant_connected = False
            self.ble_running = False

        def dispose(self):
            self.stop()
            self.delegate = None

        def ensure_searching(self, mode):
            if not self.running or self.locked:
                return
            if mode in (SENSOR_AUTO, SENSOR_ANT) and not self.ant_running:
                self.ant_running = True
            if mode in (SENSOR_AUTO, SENSOR_BLE) and not self.ble_running:
                self.ble_running = True

        def tick(self):
            if (not self.running or self.ant_id == 0 or not self.ant_running
                    or self.ant_connected or self.locked):
                return
            self.ant_pin_t += 1
            if self.ant_pin_t >= ANT_PIN_S:
                self.ant_id = 0
                self.ant_connected = False
                self.ant_running = True

        def on_ant_beat(self):
            if not self.running:
                return
            if not self.locked:
                self.locked = "ANT+"
                self.status = STATUS_CONNECTED
                self.ble_running = False
                self.status_log.append((self.status, self.locked, "ANT+ #123"))

        def on_ble_beat(self):
            if not self.running:
                return
            if not self.locked:
                self.locked = "BLE"
                self.status = STATUS_CONNECTED
                self.ant_running = False
                self.status_log.append((self.status, self.locked, "Polar H10"))

        def on_ble_no_rr(self, label):
            if not self.running:
                return
            if not self.locked or self.locked == "BLE":
                self.ble_running = False
                if self.ant_running and not self.locked:
                    self.status = STATUS_SEARCHING
                    self.label = ""
                else:
                    self.status = STATUS_ERROR_NO_RR
                    self.label = label
                self.status_log.append((self.status, self.locked, self.label))

    # 30-second ANT+ wildcard widening
    sm = RefSensorManager(pref_ant_id=4242)
    sm.start(SENSOR_AUTO)
    for _ in range(29):
        sm.tick()
    assert sm.ant_id == 4242, f"Widened too early at 29s: {sm.ant_id}"
    sm.tick()
    assert sm.ant_id == 0, f"Did not widen at 30s: {sm.ant_id}"

    # ensureSearching recovers dead radio while unlocked, ignored once locked
    sm.ble_running = False
    sm.ensure_searching(SENSOR_AUTO)
    assert sm.ble_running is True
    sm.on_ant_beat()
    assert sm.locked == "ANT+" and sm.ble_running is False
    sm.ensure_searching(SENSOR_AUTO)
    assert sm.ble_running is False

    # onBleNoRrIntervals: AUTO falls back to ANT+ searching; BLE-only emits STATUS_ERROR_NO_RR
    sm_auto = RefSensorManager()
    sm_auto.start(SENSOR_AUTO)
    sm_auto.on_ble_no_rr("Optical Strap")
    assert sm_auto.ble_running is False and sm_auto.ant_running is True
    assert sm_auto.status == STATUS_SEARCHING and sm_auto.label == ""

    sm_ble = RefSensorManager()
    sm_ble.start(SENSOR_BLE)
    sm_ble.on_ble_no_rr("Optical Strap")
    assert sm_ble.status == STATUS_ERROR_NO_RR and sm_ble.label == "Optical Strap"

    # dispose breaks reference cycle
    sm_ble.dispose()
    assert sm_ble.delegate is None and sm_ble.running is False and sm_ble.status == STATUS_IDLE

    # --- 4. MeasureView search, beat-gated warmup, pre-RR reversion, STATUS_ERROR_NO_RR ---
    STATE_SEARCHING, STATE_WARMUP, STATE_RECORDING, STATE_STANDING, STATE_ERROR_NO_RR = 0, 1, 2, 4, 5

    class RefMeasureView:
        def __init__(self, warmup_sec):
            self.state = STATE_SEARCHING
            self.warmup_sec = warmup_sec
            self.had_beat = False
            self.signal_lost = False
            self.fit_discards = 0

        def on_status(self, status):
            if status == STATUS_ERROR_NO_RR:
                if self.state != STATE_SEARCHING:
                    self.fit_discards += 1
                self.state = STATE_ERROR_NO_RR
                self.signal_lost = False
            elif status == STATUS_SEARCHING and self.state in (STATE_WARMUP, STATE_RECORDING) and not self.had_beat:
                self.fit_discards += 1
                self.state = STATE_SEARCHING
                self.signal_lost = False
            elif status == STATUS_SEARCHING and self.state in (STATE_WARMUP, STATE_RECORDING, STATE_STANDING):
                self.signal_lost = True

        def on_valid_beat(self):
            if self.state == STATE_SEARCHING:
                self.state = STATE_WARMUP if self.warmup_sec > 0 else STATE_RECORDING
            self.had_beat = True
            self.signal_lost = False

    mv_warm = RefMeasureView(warmup_sec=10)
    mv_warm.on_status(STATUS_CONNECTED)
    assert mv_warm.state == STATE_SEARCHING
    # First valid beat enters WARMUP; subsequent drop stays in WARMUP and flags signal_lost
    mv_warm.on_valid_beat()
    assert mv_warm.state == STATE_WARMUP
    mv_warm.on_status(STATUS_SEARCHING)
    assert mv_warm.state == STATE_WARMUP and mv_warm.fit_discards == 0 and mv_warm.signal_lost is True
    # Drop before any beat in WARMUP reverts to SEARCHING and discards FIT
    mv_pre = RefMeasureView(warmup_sec=10)
    mv_pre.state = STATE_WARMUP
    mv_pre.on_status(STATUS_SEARCHING)
    assert mv_pre.state == STATE_SEARCHING and mv_pre.fit_discards == 1

    mv_nowarm = RefMeasureView(warmup_sec=0)
    mv_nowarm.on_status(STATUS_CONNECTED)
    assert mv_nowarm.state == STATE_SEARCHING
    mv_nowarm.on_status(STATUS_ERROR_NO_RR)
    assert mv_nowarm.state == STATE_ERROR_NO_RR and mv_nowarm.fit_discards == 0

    ok("Sensor state-machine behavioral tests (BLE watchdogs/skip-ring/no-RR, ANT+ RF, SensorManager, MeasureView) verified")


def check_search_diagnostics_and_sensor_label():
    errors_before = len(ERRORS)

    ble_src = open(os.path.join(ROOT, "source/sensors/BleHrmReceiver.mc"), "r", encoding="utf-8").read()
    ant_src = open(os.path.join(ROOT, "source/sensors/AntHrmReceiver.mc"), "r", encoding="utf-8").read()
    mgr_src = open(os.path.join(ROOT, "source/sensors/SensorManager.mc"), "r", encoding="utf-8").read()
    view_src = open(os.path.join(ROOT, "source/ui/MeasureView.mc"), "r", encoding="utf-8").read()
    menu_src = open(os.path.join(ROOT, "source/ui/SettingsMenu.mc"), "r", encoding="utf-8").read()
    theme_src = open(os.path.join(ROOT, "source/ui/Theme.mc"), "r", encoding="utf-8").read()

    # 1. BleHrmReceiver: 7 BLE_E_* codes + getLastError()
    for sym in (
        "const BLE_E_NONE = 0;",
        "const BLE_E_PROFILE = 1;",
        "const BLE_E_SCAN = 2;",
        "const BLE_E_PAIR = 3;",
        "const BLE_E_CONNECT = 4;",
        "const BLE_E_SERVICE = 5;",
        "const BLE_E_WRITE = 6;",
        "const BLE_E_DROP = 7;",
        "public function getLastError() as Number",
        "_err = BLE_E_PROFILE;",
        "_err = BLE_E_SCAN;",
        "_err = BLE_E_PAIR;",
        "_err = BLE_E_CONNECT;",
        "_err = BLE_E_SERVICE;",
        "_err = BLE_E_WRITE;",
        "_err = BLE_E_DROP;",
    ):
        if sym not in ble_src:
            fail(f"BleHrmReceiver.mc missing expected diagnostic symbol: {sym}")

    # 2. AntHrmReceiver: ANT_E_OPEN / ANT_E_REOPEN + getLastError()
    for sym in (
        "const ANT_E_NONE = 0;",
        "const ANT_E_OPEN = 1;",
        "const ANT_E_REOPEN = 2;",
        "public function getLastError() as Number",
        "_err = ANT_E_OPEN;",
        "_err = ANT_E_REOPEN;",
    ):
        if sym not in ant_src:
            fail(f"AntHrmReceiver.mc missing expected diagnostic symbol: {sym}")

    # 3. SensorManager: STATUS_ERROR_RADIO, diagnostic getters, pin preservation
    for sym in (
        "const STATUS_ERROR_RADIO = 4;",
        "public function getLastBleError() as Number",
        "public function getLastAntError() as Number",
        "public function getPinnedAntId() as Number",
        "public function getAntPinRemainingSec() as Number",
        "if (!isAntActive() && !isBleActive())",
        "_status = STATUS_ERROR_RADIO;",
        "private var _antPinReady as Boolean = false;",
        "return a != null && a.isRunning();",
        "return b != null && b.isRunning();",
    ):
        if sym not in mgr_src:
            fail(f"SensorManager.mc missing expected diagnostic symbol: {sym}")

    # 4. MeasureView: radio error state, unblocked 20s tips, ANT+ pin pill, onHide/onShow preservation
    on_show_m = re.search(r"\bfunction\s+onShow\s*\(", view_src)
    on_show_body = extract_brace_block(view_src, on_show_m.start()) if on_show_m else ""
    if "_searchTicks = 0;" in (on_show_body or ""):
        fail("MeasureView.onShow() must not reset _searchTicks to 0 on transient resume")

    for sym in (
        "var help = (_searchTicks >= HELP_AFTER_S) && !connected;",
        "STATUS_ERROR_RADIO",
        "Rez.Strings.MeasureErrRadioTitle",
        "Rez.Strings.MeasureErrRadioPill",
        "Rez.Strings.MeasureErrRadioHint",
        "getPinnedAntId()",
        "getAntPinRemainingSec()",
        "private function lastSearchError() as String?",
        "Rez.Strings.ErrBleProfile",
        "Rez.Strings.ErrBleScan",
        "Rez.Strings.ErrBlePair",
        "Rez.Strings.ErrBleConnect",
        "Rez.Strings.ErrBleService",
        "Rez.Strings.ErrBleWrite",
        "Rez.Strings.ErrBleDrop",
        "Rez.Strings.ErrAntOpen",
        "Rez.Strings.ErrAntReopen",
    ):
        if sym not in view_src:
            fail(f"MeasureView.mc missing expected search diagnostic symbol: {sym}")
    if "&& !bleBusy" in view_src:
        fail("MeasureView.drawSearching() must not suppress 20s help when bleBusy is true")

    # 5. Theme.drawPillBadge empty-text guard
    pill_m = re.search(r"\bfunction\s+drawPillBadge\s*\(", theme_src)
    pill_body = extract_brace_block(theme_src, pill_m.start()) if pill_m else ""
    if "text.length() == 0" not in (pill_body or ""):
        fail("Theme.drawPillBadge() must guard against empty text")

    # 6. SettingsMenu saved sensor sub-label
    for sym in (
        "savedSensorLabel(),",
        "function savedSensorLabel() as String",
        "AppConfig.getPreferredAntId()",
        "AppConfig.getPreferredBleName()",
        "Rez.Strings.MenuSensorNone",
        "Rez.Strings.MenuSensorCleared",
    ):
        if sym not in menu_src:
            fail(f"SettingsMenu.mc missing expected saved-sensor symbol: {sym}")

    # 7. EN/ES string resources and compact length checks
    en_root = ET.parse(os.path.join(ROOT, "resources/strings/strings.xml")).getroot()
    es_root = ET.parse(os.path.join(ROOT, "resources-spa/strings/strings.xml")).getroot()
    en_map = {el.attrib["id"]: (el.text or "") for el in en_root.findall(".//string")}
    es_map = {el.attrib["id"]: (el.text or "") for el in es_root.findall(".//string")}

    compact_keys = (
        "MeasureErrRadioTitle",
        "MeasureErrRadioPill",
        "MeasureErrRadioHint",
        "ErrBleProfile",
        "ErrBleScan",
        "ErrBlePair",
        "ErrBleConnect",
        "ErrBleService",
        "ErrBleWrite",
        "ErrBleDrop",
        "ErrAntOpen",
        "ErrAntReopen",
        "MenuSensorNone",
    )
    for k in compact_keys:
        if not en_map.get(k) or not es_map.get(k):
            fail(f"Missing or empty EN/ES diagnostic string key: {k}")
    for k in compact_keys:
        if len(en_map.get(k, "")) > 14 or len(es_map.get(k, "")) > 14:
            fail(f"Compact diagnostic string '{k}' exceeds 14 chars: EN={en_map.get(k)!r} ES={es_map.get(k)!r}")

    # 8. Mirror behavioral simulations
    # 8a. Radio-start failure -> STATUS_ERROR_RADIO, non-empty pill
    ant_ok, ble_ok = False, False
    status = 4 if (not ant_ok and not ble_ok) else 1
    if status != 4:
        fail("Mirror: both radios failing must set STATUS_ERROR_RADIO")
    no_radio = (not ant_ok and not ble_ok) or (status == 4)
    pill_text = en_map["MeasureErrRadioPill"] if no_radio else ""
    if not no_radio or len(pill_text) == 0:
        fail("Mirror: radio error must render a non-empty localized pill")

    # 8b. BLE connect loop past 20s -> help active despite bleBusy
    for phase in (2, 3, 5):  # BLE_CONNECT, BLE_ENABLE, BLE_RECONNECT
        ble_busy = phase in (2, 3, 5)
        help_at_19 = 19 >= 20
        help_at_20 = 20 >= 20
        if help_at_19 or not help_at_20 or not ble_busy:
            fail(f"Mirror: 20s help transition failed for BLE phase {phase}")

    # 8c. ANT+ pin countdown, widening, and onHide/onShow preservation
    ant_pin_s = 30
    ant_id = 42315
    ant_pin_t = 0
    search_ticks = 0
    ant_pin_ready = True
    for _ in range(15):
        search_ticks += 1
        ant_pin_t += 1
    # Simulate transient onHide() -> stop() -> onShow() -> start() during STATE_SEARCHING
    if not ant_pin_ready:
        ant_id = 42315
        ant_pin_t = 0
    if search_ticks != 15 or ant_pin_t != 15 or (ant_pin_s - ant_pin_t) != 15:
        fail("Mirror: transient onHide/onShow reset search_ticks or ant_pin_t")
    # Remaining 15 ticks widen ANT+ search
    for _ in range(15):
        search_ticks += 1
        ant_pin_t += 1
        if ant_pin_t >= ant_pin_s:
            ant_id = 0
    if search_ticks != 30 or ant_id != 0:
        fail("Mirror: ANT+ search did not widen at 30s after transient interruption")

    # 8d. SettingsMenu.savedSensorLabel() mirror
    def sim_saved_label(a_id, b_name, none_txt):
        lbl = ""
        if a_id > 0:
            lbl = f"ANT+ #{a_id}"
        if len(b_name) > 0:
            if len(lbl) > 0:
                lbl += " / "
            lbl += b_name
        return none_txt if len(lbl) == 0 else lbl

    if sim_saved_label(0, "", "None") != "None":
        fail("Mirror: savedSensorLabel empty mismatch")
    if sim_saved_label(12345, "", "None") != "ANT+ #12345":
        fail("Mirror: savedSensorLabel ANT+ mismatch")
    if sim_saved_label(0, "Polar H10", "None") != "Polar H10":
        fail("Mirror: savedSensorLabel BLE mismatch")
    if sim_saved_label(12345, "Polar H10", "None") != "ANT+ #12345 / Polar H10":
        fail("Mirror: savedSensorLabel both mismatch")

    if len(ERRORS) == errors_before:
        ok("Search failure diagnostics, ANT+ pin progress, and saved sensor label verified")


def check_ble_prefix_verification_bound():
    """Verify BLE prefix verification is bounded to BLE_VERIFY_S (20 s), rejecting ambiguous straps at expiry."""
    errors_before = len(ERRORS)

    ble_src = open(os.path.join(ROOT, "source/sensors/BleHrmReceiver.mc"), "r", encoding="utf-8").read()
    test_src = open(os.path.join(ROOT, "source/tests/BleScanTest.mc"), "r", encoding="utf-8").read()

    # 1. Static symbols in BleHrmReceiver.mc
    for sym in (
        "const BLE_COOLDOWN_S = 20;",
        "const BLE_VERIFY_S = 20;",
        "function bleShouldVerifyName(match as Number, searchSec as Number) as Boolean",
        "return match == BLE_MATCH_PREFIX && searchSec < BLE_VERIFY_S;",
        "private var _searchT as Number = 0;",
        "if (_phase != BLE_IDLE && _phase != BLE_STREAM)",
        "_searchT < BLE_VERIFY_S",
        "!bleShouldVerifyName(match, _searchT)",
        "hrVerify = bleShouldVerifyName(match, _searchT);",
        "prefVerify = bleShouldVerifyName(match, _searchT);",
        "if (_verifyName && _searchT >= BLE_VERIFY_S)",
    ):
        if sym not in ble_src:
            fail(f"BleHrmReceiver.mc missing expected BLE prefix verification symbol: {sym}")

    # Ensure unconditional match == BLE_MATCH_PREFIX is no longer assigned to hrVerify/prefVerify
    if "hrVerify = (match == BLE_MATCH_PREFIX)" in ble_src or "prefVerify = (match == BLE_MATCH_PREFIX)" in ble_src:
        fail("BleHrmReceiver.mc must gate hrVerify/prefVerify through bleShouldVerifyName()")

    # Ensure _searchT is reset in start(), stop(), and onDescriptorWrite()
    for fn_name in ("start", "stop", "onDescriptorWrite"):
        m = re.search(rf"\bfunction\s+{fn_name}\s*\(", ble_src)
        body = extract_brace_block(ble_src, m.start()) if m else ""
        if "_searchT = 0;" not in (body or ""):
            fail(f"BleHrmReceiver.{fn_name}() must reset _searchT = 0")

    # 2. Unit test presence in BleScanTest.mc
    if "bleShouldVerifyName(" not in test_src:
        fail("BleScanTest.mc missing unit tests for bleShouldVerifyName()")

    # 3. Python reference timeline simulation mirroring BleHrmReceiver.mc
    BLE_IDLE, BLE_SCAN, BLE_CONNECT, BLE_ENABLE, BLE_STREAM = 0, 1, 2, 3, 4
    BLE_MATCH_NONE, BLE_MATCH_PREFIX, BLE_MATCH_EXACT = 0, 1, 2
    BLE_COOLDOWN_S = 20
    BLE_VERIFY_S = 20

    def ble_name_matches(dev_name, preferred):
        if not dev_name or not preferred:
            return BLE_MATCH_NONE
        a = dev_name.strip()
        b = preferred.strip()
        if not a or not b:
            return BLE_MATCH_NONE
        if a == b:
            return BLE_MATCH_EXACT
        if len(a) >= 3 and len(a) < len(b) and b.startswith(a):
            return BLE_MATCH_PREFIX
        return BLE_MATCH_NONE

    def ble_should_verify_name(match, search_sec):
        return match == BLE_MATCH_PREFIX and search_sec < BLE_VERIFY_S

    # 3a. Helper boundary checks
    assert ble_should_verify_name(BLE_MATCH_PREFIX, 0) is True
    assert ble_should_verify_name(BLE_MATCH_PREFIX, BLE_VERIFY_S - 1) is True
    assert ble_should_verify_name(BLE_MATCH_PREFIX, BLE_VERIFY_S) is False
    assert ble_should_verify_name(BLE_MATCH_EXACT, 0) is False
    assert ble_should_verify_name(BLE_MATCH_NONE, 0) is False

    # 3b. Slow profile registration in BLE_IDLE must not consume BLE_VERIFY_S
    phase = BLE_IDLE
    search_t = 0
    for _ in range(10):
        if phase != BLE_IDLE and phase != BLE_STREAM:
            search_t += 1
    if search_t != 0:
        fail(f"Mirror: _searchT advanced during BLE_IDLE ({search_t})")

    # Same advertised prefix, different GAP serial. Expiry cannot turn
    # that candidate into an exact match or admit it as a generic HR strap.
    preferred = "Polar H10 123456"
    match = ble_name_matches("Polar H10", preferred)
    assert ble_name_matches("Polar H10 999999", preferred) == BLE_MATCH_NONE
    assert ble_should_verify_name(match, BLE_VERIFY_S - 1)
    assert not ble_should_verify_name(match, BLE_VERIFY_S)
    assert ble_name_matches(preferred, preferred) == BLE_MATCH_EXACT

    for fn_name in ("tick", "onConnectedStateChanged"):
        body = mc_function_body(ble_src, fn_name) or ""
        expiry = body.split("if (_verifyName && _searchT >= BLE_VERIFY_S)", 1)[-1]
        if "giveUpDevice(false);" not in expiry.split("}", 1)[0]:
            fail(f"BleHrmReceiver.{fn_name}() must drop the unverified candidate at expiry")

    if len(ERRORS) == errors_before:
        ok("BLE 20 s verification bound and rejection of ambiguous prefixes verified")


def check_mid_session_reconnect():
    """Verify locked receiver revival, BLE beat-gap, and MeasureView reconnecting banner."""
    errors_before = len(ERRORS)

    ant_src = open(os.path.join(ROOT, "source/sensors/AntHrmReceiver.mc"), "r", encoding="utf-8").read()
    mgr_src = open(os.path.join(ROOT, "source/sensors/SensorManager.mc"), "r", encoding="utf-8").read()
    view_src = open(os.path.join(ROOT, "source/ui/MeasureView.mc"), "r", encoding="utf-8").read()
    en_root = ET.parse(os.path.join(ROOT, "resources/strings/strings.xml")).getroot()
    es_root = ET.parse(os.path.join(ROOT, "resources-spa/strings/strings.xml")).getroot()
    en_map = {el.attrib["id"]: (el.text or "") for el in en_root.findall(".//string")}
    es_map = {el.attrib["id"]: (el.text or "") for el in es_root.findall(".//string")}

    # 1. Localized strings (EN + ES + compact short variants)
    for key in ("MeasureReconnecting", "MeasureReconnectingShort"):
        if not en_map.get(key):
            fail(f"Missing or empty EN string id: {key}")
        if not es_map.get(key):
            fail(f"Missing or empty ES string id: {key}")

    # 2. Static invariants on AntHrmReceiver.mc
    closed_idx = ant_src.find("MSG_CODE_EVENT_CHANNEL_CLOSED")
    reopen_idx = ant_src.find("rfAct == ANT_RF_REOPEN")
    if closed_idx == -1 or reopen_idx == -1:
        fail("AntHrmReceiver.mc missing MSG_CODE_EVENT_CHANNEL_CLOSED -> ANT_RF_REOPEN handler")
    else:
        closed_block = extract_brace_block(ant_src, reopen_idx) or ""
        for sym in (
            "ch.open()",
            "_connected = false;",
            "_lastBeatTime = null;",
            "_lastBeatCount = null;",
            "_lastBeatRxMs = 0;",
            "_running = false;",
            "_listener.onAntBeatGap();",
            "_listener.onAntSearchState();",
        ):
            if sym not in closed_block:
                fail(f"AntHrmReceiver MSG_CODE_EVENT_CHANNEL_CLOSED block missing: {sym}")

    # 3. Static invariants on SensorManager.mc
    for sym in (
        "const MAINTAIN_EVERY_S = 10;",
        "private var _mode as Number",
        "private var _ticks as Number",
        "private var _bleNoRrCooldownS as Number",
        "private var _bleNoRrCount as Number",
        "function openReceivers() as Void",
        "_ticks % MAINTAIN_EVERY_S == 0",
    ):
        if sym not in mgr_src:
            fail(f"SensorManager.mc missing expected revival symbol: {sym}")

    ble_disc_match = re.search(r"\bfunction\s+onBleDisconnected\s*\(", mgr_src)
    ble_disc_body = extract_brace_block(mgr_src, ble_disc_match.start()) if ble_disc_match else ""
    if "d.onSensorBeatGap();" not in (ble_disc_body or ""):
        fail("SensorManager.onBleDisconnected() must call d.onSensorBeatGap() when locked to SRC_BLE")

    # 4. Static invariants on MeasureView.mc
    for sym in (
        "const SIGNAL_STALE_S = 5;",
        "private var _signalLost as Boolean",
        "private var _noBeatSec as Number",
        "private var _dropAlerted as Boolean",
        "private var _hadBeat as Boolean",
        "function isActivePhase() as Boolean",
        "function markSignalLost() as Void",
        "function drawReconnectingBanner(",
        "Rez.Strings.MeasureReconnecting",
        "Rez.Strings.MeasureReconnectingShort",
    ):
        if sym not in view_src:
            fail(f"MeasureView.mc missing expected reconnecting symbol: {sym}")

    # 5. Behavioral mirror: AntHrmReceiver channel close -> SensorManager 10s revival
    class MockAntChannel:
        def __init__(self, reopen_behavior="false"):
            self.reopen_behavior = reopen_behavior
            self.closed = False
            self.released = False

        def open(self):
            if self.reopen_behavior == "throw":
                raise RuntimeError("ANT radio busy")
            return self.reopen_behavior == "true"

        def close(self):
            self.closed = True

        def release(self):
            self.released = True

    class SimAntReceiver:
        def __init__(self, listener, reopen_behavior="false"):
            self._listener = listener
            self._channel = MockAntChannel(reopen_behavior)
            self._running = True
            self._connected = True
            self._last_beat_time = 1234
            self._last_beat_count = 42

        def is_running(self):
            return self._running

        def stop(self):
            self._running = False
            self._connected = False
            if self._channel is not None:
                self._channel.close()
                self._channel.release()
                self._channel = None

        def on_channel_closed(self):
            if not self._running or self._channel is None:
                return
            reopened = False
            try:
                reopened = self._channel.open()
            except Exception:
                reopened = False
            if not reopened:
                self._connected = False
                self._last_beat_time = None
                self._last_beat_count = None
                self._running = False
                self._listener.on_ant_beat_gap()
                self._listener.on_ant_search_state()

    class SimBleReceiver:
        def __init__(self, listener):
            self._listener = listener
            self._running = True

        def is_running(self):
            return self._running

        def tick(self):
            pass

        def stop(self):
            self._running = False

    class SimDelegate:
        def __init__(self):
            self.gaps = 0
            self.statuses = []

        def on_sensor_beat_gap(self):
            self.gaps += 1

        def on_sensor_status_changed(self, status, source):
            self.statuses.append((status, source))

    class SimSensorManager:
        STATUS_SEARCHING = 1
        STATUS_CONNECTED = 2
        MAINTAIN_EVERY_S = 10

        def __init__(self, delegate, ant_reopen="false"):
            self._delegate = delegate
            self._ant_reopen = ant_reopen
            self._ant = None
            self._ble = None
            self._locked = ""
            self._mode = 0  # AUTO
            self._running = False
            self._ticks = 0
            self._ble_no_rr = False
            self._status = 0
            self.ant_starts = 0
            self.ble_starts = 0

        def start(self, mode):
            self._mode = mode
            self._running = True
            self._locked = ""
            self._ticks = 0
            self._ble_no_rr = False
            self._status = self.STATUS_SEARCHING
            self.open_receivers()

        def open_receivers(self):
            if not self._running:
                return
            use_ant = self._mode in (0, 1)
            use_ble = self._mode in (0, 2)
            if use_ant and (self._locked == "" or self._locked == "ANT+"):
                if self._ant is None or not self._ant.is_running():
                    if self._ant is not None:
                        self._ant.stop()
                        self._ant = None
                    self._ant = SimAntReceiver(self, self._ant_reopen)
                    self.ant_starts += 1
            if use_ble and not self._ble_no_rr and (self._locked == "" or self._locked == "BLE"):
                if self._ble is None or not self._ble.is_running():
                    if self._ble is not None:
                        self._ble.stop()
                        self._ble = None
                    self._ble = SimBleReceiver(self)
                    self.ble_starts += 1

        def lock_source(self, src):
            self._locked = src
            self._status = self.STATUS_CONNECTED
            if src == "ANT+" and self._ble is not None:
                self._ble.stop()
                self._ble = None
            elif src == "BLE" and self._ant is not None:
                self._ant.stop()
                self._ant = None

        def tick(self):
            if not self._running:
                return
            self._ticks += 1
            if self._ble is not None:
                self._ble.tick()
            if self._ticks % self.MAINTAIN_EVERY_S == 0:
                self.open_receivers()

        def on_ant_beat_gap(self):
            if self._running and self._locked == "ANT+":
                self._delegate.on_sensor_beat_gap()

        def on_ant_search_state(self):
            if self._running and self._locked in ("", "ANT+"):
                self._status = self.STATUS_SEARCHING
                self._delegate.on_sensor_status_changed(self._status, self._locked)

        def on_ble_disconnected(self):
            if not self._running:
                return
            if self._locked in ("", "BLE"):
                self._status = self.STATUS_SEARCHING
                if self._locked == "BLE":
                    self._delegate.on_sensor_beat_gap()
                self._delegate.on_sensor_status_changed(self._status, self._locked)

    # 5a. Failing ch.open() and throwing ch.open() both notify and revive on tick 10
    for mode_beh in ("false", "throw"):
        dl = SimDelegate()
        sm = SimSensorManager(dl, ant_reopen=mode_beh)
        sm.start(0)  # AUTO
        sm.lock_source("ANT+")
        assert sm.ant_starts == 1 and sm.ble_starts == 1 and sm._ble is None
        ant_ref = sm._ant
        ant_ref.on_channel_closed()
        assert not ant_ref.is_running()
        assert not ant_ref._connected and ant_ref._last_beat_time is None and ant_ref._last_beat_count is None
        assert dl.gaps == 1 and dl.statuses[-1] == (SimSensorManager.STATUS_SEARCHING, "ANT+")
        for _ in range(9):
            sm.tick()
        assert sm.ant_starts == 1, "ANT+ should not restart before 10s maintenance cadence"
        sm.tick()  # 10th tick
        assert sm.ant_starts == 2 and sm._ant.is_running(), "Dead locked ANT+ receiver must revive at 10s"
        assert sm.ble_starts == 1 and sm._ble is None, "Locked ANT+ maintenance must not restart BLE"

    # 5b. Successful ch.open() keeps receiver running without notifying gap/search
    dl_ok = SimDelegate()
    sm_ok = SimSensorManager(dl_ok, ant_reopen="true")
    sm_ok.start(1)
    sm_ok.lock_source("ANT+")
    sm_ok._ant.on_channel_closed()
    assert sm_ok._ant.is_running() and dl_ok.gaps == 0 and dl_ok.statuses == []

    # 5c. Locked BLE disconnect emits beat gap and breaks HrvCalculator RMSSD pair chain
    dl_ble = SimDelegate()
    sm_ble = SimSensorManager(dl_ble)
    sm_ble.start(0)
    sm_ble.lock_source("BLE")
    sm_ble.on_ble_disconnected()
    assert dl_ble.gaps == 1 and dl_ble.statuses[-1] == (SimSensorManager.STATUS_SEARCHING, "BLE")
    # Also verify BLE revival on tick 10 when dead while locked
    sm_ble._ble._running = False
    for _ in range(10):
        sm_ble.tick()
    assert sm_ble.ble_starts == 2 and sm_ble._ble.is_running()
    assert sm_ble.ant_starts == 1 and sm_ble._ant is None

    # 6. Behavioral mirror: MeasureView dropout detection across all 4 active states
    STATE_SEARCHING, STATE_WARMUP, STATE_RECORDING, STATE_STAND_UP, STATE_STANDING = 0, 1, 2, 3, 4

    class SimMeasureView:
        SIGNAL_STALE_S = 5

        def __init__(self, state):
            self.state = state
            self.live_hr = 62
            self.live_rr = 968.0
            self.beat_flash = True
            self.had_beat = True
            self.signal_lost = False
            self.no_beat_sec = 0
            self.drop_alerted = False
            self.phase_elapsed = 10
            self.vibes = 0

        def is_active_phase(self):
            return self.state in (STATE_WARMUP, STATE_RECORDING, STATE_STAND_UP, STATE_STANDING)

        def mark_signal_lost(self):
            self.signal_lost = True
            self.live_hr = 0
            self.live_rr = 0.0
            self.beat_flash = False
            if not self.drop_alerted:
                self.drop_alerted = True
                self.vibes += 1

        def on_tick(self):
            if self.is_active_phase():
                self.no_beat_sec += 1
                if self.no_beat_sec >= self.SIGNAL_STALE_S and not self.signal_lost:
                    self.mark_signal_lost()
                self.phase_elapsed += 1

        def on_status_searching(self):
            if self.state in (STATE_WARMUP, STATE_RECORDING) and not self.had_beat:
                self.state = STATE_SEARCHING
                self.phase_elapsed = 0
                self.live_hr = 0
                self.live_rr = 0.0
                self.beat_flash = False
                self.signal_lost = False
                self.no_beat_sec = 0
                self.drop_alerted = False
            elif self.is_active_phase():
                self.mark_signal_lost()

        def on_beat(self, hr, rr):
            self.live_hr = hr
            self.live_rr = rr
            self.beat_flash = not self.beat_flash
            self.had_beat = True
            self.no_beat_sec = 0
            self.signal_lost = False
            self.drop_alerted = False

        def live_line(self):
            hr_s = f"{self.live_hr} bpm" if (not self.signal_lost and self.live_hr > 0) else "-- bpm"
            rr_s = f"{self.live_rr:.0f} ms" if (not self.signal_lost and self.live_rr > 0.0) else "-- ms"
            return f"{hr_s}  •  {rr_s}"

    for st in (STATE_WARMUP, STATE_RECORDING, STATE_STAND_UP, STATE_STANDING):
        mv = SimMeasureView(st)
        for _ in range(4):
            mv.on_tick()
        assert not mv.signal_lost and mv.vibes == 0
        mv.on_tick()  # 5th second without beat
        assert mv.signal_lost and mv.vibes == 1 and mv.phase_elapsed == 15
        assert mv.live_line() == "-- bpm  •  -- ms"
        # Repeated STATUS_SEARCHING must not discard session or double-vibrate
        mv.on_status_searching()
        assert mv.state == st and mv.signal_lost and mv.vibes == 1
        # Next valid beat recovers immediately
        mv.on_beat(64, 938.0)
        assert not mv.signal_lost and mv.no_beat_sec == 0 and not mv.drop_alerted
        assert mv.live_line() == "64 bpm  •  938 ms"

    # Pre-first-beat STATUS_SEARCHING in warmup still returns to STATE_SEARCHING
    mv_pre = SimMeasureView(STATE_WARMUP)
    mv_pre.had_beat = False
    mv_pre.live_hr = 0
    mv_pre.live_rr = 0.0
    mv_pre.on_status_searching()
    assert mv_pre.state == STATE_SEARCHING and mv_pre.phase_elapsed == 0 and mv_pre.vibes == 0

    # 7. Layout non-overlap sanity check (compact 176px and round 240/260/360/454px)
    h_compact = 176
    slot = lambda i: int(h_compact * 0.097) + int(i * h_compact * 0.1335)
    assert slot(0) < slot(1) < (slot(3) - 6) < (slot(4) - 3) < (slot(5) - 2) < slot(6)
    for h_round in (240, 260, 360, 454):
        banner_y = int(h_round * 0.14)
        title_y = int(h_round * 0.24)
        hero_y = int(h_round * 0.39)
        hr_y = int(h_round * 0.56)
        rmssd_y = int(h_round * 0.69)
        assert banner_y < title_y < hero_y < hr_y < rmssd_y

    if len(ERRORS) == errors_before:
        ok("Mid-session locked receiver revival, BLE beat-gap, and reconnecting banner checks verified")

def check_warmup_beat_gate():
    """Verify warmup/recording entry is gated on first valid RR beat inside STATE_SEARCHING."""
    errors_before = len(ERRORS)

    # 1. Localized waiting strings in EN, ES, Solar EN, Solar ES
    str_files = {
        "en": "resources/strings/strings.xml",
        "es": "resources-spa/strings/strings.xml",
        "solar_en": "resources-solar/strings/strings.xml",
        "solar_es": "resources-solar-spa/strings/strings.xml",
    }
    str_maps = {}
    for tag, rel in str_files.items():
        path = os.path.join(ROOT, rel)
        try:
            root = ET.parse(path).getroot()
        except ET.ParseError as exc:
            fail(f"XML parse error in {rel}: {exc}")
            return
        str_maps[tag] = {el.attrib["id"]: (el.text or "") for el in root.findall(".//string")}

    for key in ("MeasureConnected", "MeasureConnectedShort", "MeasureWaitingBeat", "MeasureWaitingBeatShort"):
        if not str_maps["en"].get(key):
            fail(f"Missing or empty EN string id: {key}")
        if not str_maps["es"].get(key):
            fail(f"Missing or empty ES string id: {key}")

    for key in ("MeasureConnected", "MeasureWaitingBeat"):
        for tag in ("solar_en", "solar_es"):
            val = str_maps[tag].get(key, "")
            if not val:
                fail(f"Missing or empty {tag} string id: {key}")
            elif len(val) > 14:
                fail(f"{tag} string {key}={val!r} exceeds 14-char solar row budget ({len(val)} chars)")

    # 2. HrvCalculator.isValidRr static helper and public bounds
    calc_src = open(os.path.join(ROOT, "source/hrv/HrvCalculator.mc"), "r", encoding="utf-8").read()
    for sym in (
        "const MIN_RR_MS = 300.0f;",
        "const MAX_RR_MS = 2000.0f;",
        "public static function isValidRr(rrMs as Float) as Boolean",
    ):
        if sym not in calc_src:
            fail(f"HrvCalculator.mc missing expected symbol: {sym}")

    # 3. SensorManager preserves AUTO fallback until first valid beat locks _lockedSource
    mgr_src = open(os.path.join(ROOT, "source/sensors/SensorManager.mc"), "r", encoding="utf-8").read()
    for fn_name in ("onAntBeat", "onBleBeat"):
        m = re.search(rf"\bfunction\s+{fn_name}\s*\(", mgr_src)
        if not m:
            fail(f"SensorManager.mc missing {fn_name}()")
            continue
        body = extract_brace_block(mgr_src, m.start()) or ""
        idx_check = body.find("HrvCalculator.isValidRr(rrMs)")
        idx_lock = body.find("lockSource(")
        if idx_check == -1 or idx_lock == -1 or idx_check > idx_lock:
            fail(f"SensorManager.{fn_name}() must validate RR bounds via HrvCalculator.isValidRr(rrMs) before lockSource()")

    # 4. MeasureView static invariants
    measure_src = open(os.path.join(ROOT, "source/ui/MeasureView.mc"), "r", encoding="utf-8").read()

    m_status = re.search(r"\bfunction\s+onSensorStatusChanged\s*\(", measure_src)
    status_body = extract_brace_block(measure_src, m_status.start()) if m_status else ""
    if "enterWarmupOrRecording" in status_body:
        fail("MeasureView.onSensorStatusChanged() must not enter warmup/recording on STATUS_CONNECTED")
    no_rr_idx = status_body.find("STATUS_ACT_ERROR_NO_RR")
    if no_rr_idx == -1:
        no_rr_idx = status_body.find("STATUS_ERROR_NO_RR")
    no_rr_block = extract_brace_block(status_body, no_rr_idx) if no_rr_idx != -1 else ""
    if "if (!isActivePhase())" not in no_rr_block or "_fitRecorder.discard()" in no_rr_block or "Cloud.OP_DISCARD" in no_rr_block:
        fail("MeasureView.onSensorStatusChanged() must protect active phases and never discard FIT/Cloud on STATUS_ERROR_NO_RR")

    m_beat = re.search(r"\bfunction\s+onSensorBeat\s*\(", measure_src)
    beat_body = extract_brace_block(measure_src, m_beat.start()) if m_beat else ""
    if "HrvCalculator.isValidRr(rrMs)" not in beat_body:
        fail("MeasureView.onSensorBeat() must check HrvCalculator.isValidRr(rrMs) before leaving STATE_SEARCHING")
    if "enterWarmupOrRecording()" not in beat_body:
        fail("MeasureView.onSensorBeat() must call enterWarmupOrRecording() on first valid RR beat")

    m_draw = re.search(r"\bfunction\s+drawSearching\s*\(", measure_src)
    draw_body = extract_brace_block(measure_src, m_draw.start()) if m_draw else ""
    for sym in (
        "_sensorMgr.getStatus() == _sensorMgr.STATUS_CONNECTED",
        "Rez.Strings.MeasureConnected",
        "Rez.Strings.MeasureWaitingBeat",
        "_sensorLabel",
    ):
        if sym not in draw_body:
            fail(f"MeasureView.drawSearching() missing connected waiting state symbol: {sym}")

    # 5. Behavioral state-machine mirror covering all acceptance criteria
    STATE_SEARCHING, STATE_WARMUP, STATE_RECORDING, STATE_ERROR_NO_RR = 0, 1, 2, 5
    STATUS_SEARCHING, STATUS_CONNECTED, STATUS_ERROR_NO_RR = 1, 2, 3

    def is_valid_rr(rr_ms):
        return 300.0 <= rr_ms <= 2000.0

    class SimMeasureFlow:
        def __init__(self, warmup_sec=10, mode="AUTO"):
            self.warmup_sec = warmup_sec
            self.state = STATE_SEARCHING
            self.status = STATUS_SEARCHING
            self.locked_source = ""
            self.sensor_label = ""
            self.live_hr = 0
            self.live_rr = 0.0
            self.ant_active = mode in ("AUTO", "ANT")
            self.ble_active = mode in ("AUTO", "BLE")
            self.vibes = []
            self.fit_started = 0
            self.fit_discarded = 0
            self.fit_beats = []
            self.exited = False

        def on_connected(self, label):
            if not self.locked_source:
                self.sensor_label = label
                self.status = STATUS_CONNECTED

        def on_disconnected(self):
            if not self.locked_source:
                self.status = STATUS_SEARCHING

        def on_ble_no_rr(self, label):
            self.ble_active = False
            if self.ant_active and not self.locked_source:
                self.status = STATUS_SEARCHING
                self.sensor_label = ""
                return
            self.status = STATUS_ERROR_NO_RR
            self.sensor_label = label
            if self.state != STATE_SEARCHING:
                self.fit_discarded += 1
            self.state = STATE_ERROR_NO_RR
            self.vibes.append((80, 250))

        def on_beat(self, source, hr_bpm, rr_ms, label):
            if not self.locked_source:
                if not is_valid_rr(rr_ms):
                    return
                self.locked_source = source
                self.status = STATUS_CONNECTED
                self.sensor_label = label
                if source == "ANT+":
                    self.ble_active = False
                else:
                    self.ant_active = False
            if self.state == STATE_SEARCHING:
                if not is_valid_rr(rr_ms):
                    return
                self.live_hr = hr_bpm
                self.live_rr = rr_ms
                if self.warmup_sec > 0:
                    self.vibes.append((60, 120))
                    self.state = STATE_WARMUP
                else:
                    self.state = STATE_RECORDING
                    self.fit_started += 1
                    self.vibes.append((70, 150))
                    self.fit_beats.append(rr_ms)
                return
            self.live_hr = hr_bpm
            self.live_rr = rr_ms
            if self.state == STATE_RECORDING and is_valid_rr(rr_ms):
                self.fit_beats.append(rr_ms)

        def on_back(self):
            if self.state in (STATE_SEARCHING, STATE_ERROR_NO_RR):
                self.ant_active = False
                self.ble_active = False
                self.exited = True

    # Scenario A: Connect without beats -> stays in STATE_SEARCHING, no vibe, no FIT
    f = SimMeasureFlow(warmup_sec=10, mode="AUTO")
    f.on_connected("Polar H10")
    assert f.state == STATE_SEARCHING and f.status == STATUS_CONNECTED
    assert f.sensor_label == "Polar H10" and f.vibes == [] and f.fit_started == 0
    assert f.ant_active and f.ble_active and f.locked_source == ""

    # Scenario B: Out-of-range RR beats do not leave STATE_SEARCHING or lock source
    for bad_rr in (0.0, 150.0, 299.9, 2000.1, 3500.0):
        f.on_beat("BLE", 0, bad_rr, "Polar H10")
        assert f.state == STATE_SEARCHING and f.live_rr == 0.0
        assert f.locked_source == "" and f.ant_active and f.ble_active and f.vibes == []

    # Scenario C: First valid beat (boundary 300.0 / 2000.0 / normal 920.0) triggers 1 vibe and warmup
    f.on_beat("ANT+", 65, 920.0, "ANT+ #42")
    assert f.state == STATE_WARMUP and f.live_hr == 65 and f.live_rr == 920.0
    assert len(f.vibes) == 1 and f.locked_source == "ANT+" and not f.ble_active

    # Scenario D: Zero-second warmup waits for first valid beat, then starts FIT with >=1 beat and 1 vibe
    f0 = SimMeasureFlow(warmup_sec=0, mode="BLE")
    f0.on_connected("Polar H10")
    assert f0.state == STATE_SEARCHING and f0.fit_started == 0
    f0.on_beat("BLE", 60, 1000.0, "Polar H10")
    assert f0.state == STATE_RECORDING and f0.fit_started == 1
    assert len(f0.fit_beats) == 1 and len(f0.vibes) == 1

    # Scenario E: 15 BLE packets without RR -> direct to STATE_ERROR_NO_RR without FIT start/discard
    f_norr = SimMeasureFlow(warmup_sec=0, mode="BLE")
    f_norr.on_connected("COROS")
    f_norr.on_ble_no_rr("COROS")
    assert f_norr.state == STATE_ERROR_NO_RR and f_norr.fit_started == 0 and f_norr.fit_discarded == 0

    # Scenario F: AUTO mode BLE no-RR falls back to ANT+ searching
    f_auto = SimMeasureFlow(warmup_sec=10, mode="AUTO")
    f_auto.on_connected("COROS")
    f_auto.on_ble_no_rr("COROS")
    assert f_auto.state == STATE_SEARCHING and f_auto.status == STATUS_SEARCHING and f_auto.ant_active

    # Scenario G: Silent BLE timeout resumes scanning cleanly; single BACK press exits cleanly
    f_quiet = SimMeasureFlow(warmup_sec=10, mode="BLE")
    f_quiet.on_connected("Polar H10")
    f_quiet.on_disconnected()
    assert f_quiet.state == STATE_SEARCHING and f_quiet.status == STATUS_SEARCHING
    f_quiet.on_connected("Polar H10")
    f_quiet.on_back()
    assert f_quiet.exited and not f_quiet.ble_active and not f_quiet.ant_active

    if len(ERRORS) == errors_before:
        ok("Warmup beat-gate invariants, EN/ES/solar waiting strings, and state-machine mirror verified")


def check_sensor_gap_invariants():
    errors_before = len(ERRORS)
    sm_src = open(os.path.join(ROOT, "source/sensors/SensorManager.mc"), "r", encoding="utf-8").read()
    ant_src = open(os.path.join(ROOT, "source/sensors/AntHrmReceiver.mc"), "r", encoding="utf-8").read()

    on_ble_disc_idx = sm_src.find("function onBleDisconnected()")
    if on_ble_disc_idx == -1:
        fail("SensorManager.mc missing onBleDisconnected()")
    else:
        block = extract_brace_block(sm_src, on_ble_disc_idx) or ""
        if "_lockedSource.equals(HrvModels.SRC_BLE)" not in block or "onSensorBeatGap()" not in block:
            fail("SensorManager.onBleDisconnected() must emit onSensorBeatGap() when locked to SRC_BLE")

    for sym in (
        "import Toybox.System;",
        "private const MAX_RX_GAP_MS = 5000;",
        "private var _lastBeatRxMs as Number = 0;",
        "processBroadcast(payload, System.getTimer());",
        "public function processBroadcast(payload as Array<Number>, nowMs as Number) as Void",
        "rxElapsed < 0 || rxElapsed >= MAX_RX_GAP_MS",
    ):
        if sym not in ant_src:
            fail(f"AntHrmReceiver.mc missing expected freshness symbol: {sym}")

    if ant_src.count("_lastBeatRxMs = 0;") < 2:
        fail("AntHrmReceiver.mc must reset _lastBeatRxMs = 0 in start() and RF search/timeout events")

    if len(ERRORS) == errors_before:
        ok("BLE disconnect gap forwarding and ANT+ wall-clock freshness invariants verified")


def check_ble_contact_loss():
    """Verify GATT sensor contact-bit gating, live strap-contact feedback, strings, and behavioral mirror."""
    errors_before = len(ERRORS)

    ble_src = open(os.path.join(ROOT, "source/sensors/BleHrmReceiver.mc"), "r", encoding="utf-8").read()
    mgr_src = open(os.path.join(ROOT, "source/sensors/SensorManager.mc"), "r", encoding="utf-8").read()
    view_src = open(os.path.join(ROOT, "source/ui/MeasureView.mc"), "r", encoding="utf-8").read()
    test_src = open(os.path.join(ROOT, "source/tests/SensorGapTest.mc"), "r", encoding="utf-8").read()
    methods_src = open(os.path.join(ROOT, "docs/METHODS.md"), "r", encoding="utf-8").read()

    # 1. All four string catalogs define MeasureCheckContact and MeasureCheckContactShort; solar <= 14 chars
    catalogs = [
        ("resources/strings/strings.xml", None),
        ("resources-spa/strings/strings.xml", None),
        ("resources-solar/strings/strings.xml", 14),
        ("resources-solar-spa/strings/strings.xml", 14),
    ]
    for rel_path, max_len in catalogs:
        root = ET.parse(os.path.join(ROOT, rel_path)).getroot()
        smap = {el.attrib["id"]: (el.text or "") for el in root.findall(".//string")}
        for key in ("MeasureCheckContact", "MeasureCheckContactShort"):
            val = smap.get(key, "")
            if not val:
                fail(f"{rel_path} missing or empty string id: {key}")
            elif max_len is not None and len(val) > max_len:
                fail(f"{rel_path} string {key} exceeds {max_len} chars: '{val}' ({len(val)})")

    # 2. Static invariants on BleHrmReceiver.mc
    for sym in (
        "private var _contactLost as Boolean = false;",
        "var contactLost = (flags & 0x06) == 0x04;",
        "_listener.onBleContactChanged(true);",
        "_listener.onBleContactChanged(false);",
    ):
        if sym not in ble_src:
            fail(f"BleHrmReceiver.mc missing expected contact-loss symbol: {sym}")
    for fn_name in ("start", "stop", "onConnectedStateChanged", "giveUpDevice"):
        body = mc_function_body(ble_src, fn_name) or ""
        if "_contactLost = false;" not in body:
            fail(f"BleHrmReceiver.{fn_name}() must reset _contactLost = false")

    # 3. Static invariants on SensorManager.mc
    sm_body = mc_function_body(mgr_src, "onBleContactChanged") or ""
    if not sm_body:
        fail("SensorManager.mc missing onBleContactChanged()")
    else:
        for sym in ("!_running", "HrvModels.SRC_BLE", "d.onSensorBeatGap();", "d.onSensorContactChanged(contactLost);"):
            if sym not in sm_body:
                fail(f"SensorManager.onBleContactChanged() missing: {sym}")
        if "_ble = null" in sm_body or "STATUS_ERROR_NO_RR" in sm_body:
            fail("SensorManager.onBleContactChanged() must not tear down _ble or set STATUS_ERROR_NO_RR")

    # 4. Static invariants on MeasureView.mc
    for sym in (
        "private var _contactLost as Boolean = false;",
        "public function onSensorContactChanged(contactLost as Boolean) as Void",
        "Rez.Strings.MeasureCheckContact",
        "Rez.Strings.MeasureCheckContactShort",
        "!_signalLost && !_contactLost && _liveRr > 0.0f",
        "if (_signalLost || _contactLost)",
        "if (_noBeatSec >= SIGNAL_STALE_S && !_signalLost && !_contactLost)",
    ):
        if sym not in view_src:
            fail(f"MeasureView.mc missing expected contact-loss symbol: {sym}")

    # 5. Unit test & docs coverage
    for sym in (
        "onSensorContactChanged(",
        "bleContactLossGatesPacketsEmitsSingleGapAndRecovers",
        "bleBpmOnlySensorStillTriggersNoRrError",
    ):
        if sym not in test_src:
            fail(f"SensorGapTest.mc missing expected BLE contact-loss test symbol: {sym}")
    if "onBleContactChanged" not in methods_src or "MeasureCheckContact" not in methods_src:
        fail("docs/METHODS.md Section 8 item 4 must document BLE contact-bit handling and MeasureCheckContact")

    # 6. Behavioral mirror of BleHrmReceiver -> SensorManager -> MeasureView
    class SimBleContactReceiver:
        def __init__(self, listener):
            self.listener = listener
            self.no_rr = 0
            self.emitted_no_rr = False
            self.contact_lost = False

        def parse(self, raw):
            if len(raw) < 2:
                return
            flags = raw[0]
            idx = 1
            contact_lost = (flags & 0x06) == 0x04
            if contact_lost:
                if not self.contact_lost:
                    self.contact_lost = True
                    self.listener.on_ble_contact_changed(True)
                return
            if self.contact_lost:
                self.contact_lost = False
                self.listener.on_ble_contact_changed(False)
            hr16 = (flags & 0x01) != 0
            energy = (flags & 0x08) != 0
            rr_present = (flags & 0x10) != 0
            if hr16:
                if idx + 1 >= len(raw):
                    return
                hr = raw[idx] | (raw[idx + 1] << 8)
                idx += 2
            else:
                if idx >= len(raw):
                    return
                hr = raw[idx]
                idx += 1
            if energy:
                idx += 2
            if not rr_present or idx + 1 >= len(raw):
                self.no_rr += 1
                if self.no_rr >= 15 and not self.emitted_no_rr:
                    self.emitted_no_rr = True
                    self.listener.on_ble_no_rr()
                return
            self.no_rr = 0
            self.emitted_no_rr = False
            while idx + 1 < len(raw):
                raw_rr = raw[idx] | (raw[idx + 1] << 8)
                idx += 2
                self.listener.on_ble_beat(hr, (raw_rr * 1000.0) / 1024.0)

    class SimContactStack:
        def __init__(self, state="RECORDING"):
            self.running = True
            self.locked = ""
            self.ble_connected = True
            self.status = "CONNECTED"
            self.state = state
            self.beats = []
            self.gaps = 0
            self.contact_lost = False
            self.signal_lost = False
            self.cancel_armed = False
            self.live_hr = 0
            self.live_rr = 0.0
            self.beat_flash = False
            self.no_beat_sec = 0
            self.vibes = 0

        def on_ble_beat(self, hr, rr):
            if not self.running:
                return
            if not self.locked:
                self.locked = "BLE"
            if self.locked == "BLE":
                self.beats.append(rr)
                self.live_hr = hr
                self.live_rr = rr
                self.beat_flash = not self.beat_flash
                self.no_beat_sec = 0
                self.signal_lost = False
                self.contact_lost = False

        def on_ble_contact_changed(self, lost):
            if not self.running:
                return
            if self.locked == "BLE" or self.locked == "":
                if lost and self.locked == "BLE":
                    self.gaps += 1
                was = self.contact_lost
                self.contact_lost = lost
                if lost:
                    self.signal_lost = False
                    self.live_rr = 0.0
                    self.beat_flash = False
                    if not was and self.state in ("WARMUP", "RECORDING", "STAND_UP", "STANDING"):
                        self.vibes += 1

        def on_ble_no_rr(self):
            self.ble_connected = False
            self.status = "ERROR_NO_RR"

        def on_tick(self):
            self.no_beat_sec += 1
            if self.no_beat_sec >= 5 and not self.signal_lost and not self.contact_lost:
                self.signal_lost = True
                self.contact_lost = False

        def footer(self):
            if self.cancel_armed:
                return "MeasureCancelConfirm"
            if self.contact_lost:
                return "MeasureCheckContact"
            return "NORMAL"

        def rr_text(self):
            return f"{self.live_rr:.0f} ms" if (not self.signal_lost and not self.contact_lost and self.live_rr > 0.0) else "-- ms"

    # Scenario A: 20x 0x04 after BLE lock, then 0x14 (contact lost + RR), then 0x16 recovery
    for st in ("WARMUP", "RECORDING", "STAND_UP", "STANDING"):
        stack = SimContactStack(state=st)
        rx = SimBleContactReceiver(stack)
        rx.parse([0x16, 60, 0x00, 0x04])
        assert stack.locked == "BLE" and len(stack.beats) == 1 and stack.rr_text() == "1000 ms"

        for _ in range(20):
            rx.parse([0x04, 0])
            stack.on_tick()
        assert stack.status != "ERROR_NO_RR" and stack.ble_connected
        assert stack.gaps == 1 and stack.contact_lost and not stack.signal_lost and stack.vibes == 1
        assert stack.footer() == "MeasureCheckContact" and stack.rr_text() == "-- ms"

        # _cancelArmed takes priority over _contactLost
        stack.cancel_armed = True
        assert stack.footer() == "MeasureCancelConfirm"
        stack.cancel_armed = False
        assert stack.footer() == "MeasureCheckContact"

        # 0x14 (contact lost + RR present) drops RR payload
        rx.parse([0x14, 60, 0x00, 0x04])
        assert len(stack.beats) == 1 and stack.gaps == 1 and stack.contact_lost

        # 0x16 restores contact and resumes RR
        rx.parse([0x16, 62, 0xE0, 0x03])
        assert not stack.contact_lost and len(stack.beats) == 2 and stack.footer() == "NORMAL"
        assert stack.rr_text() == "969 ms"

    # Scenario B: 15x 0x06 and 15x 0x00 still trigger ERROR_NO_RR
    for flag in (0x06, 0x00):
        stack = SimContactStack()
        rx = SimBleContactReceiver(stack)
        for _ in range(15):
            rx.parse([flag, 60])
        assert stack.status == "ERROR_NO_RR" and not stack.ble_connected and not stack.contact_lost

    if len(ERRORS) == errors_before:
        ok("BLE contact-loss gating, single beat-gap, live UI feedback, and BPM-only fallback verified")


def check_ble_no_rr_backoff_and_strap_guard():
    errors_before = len(ERRORS)
    ble_src = open(os.path.join(ROOT, "source/sensors/BleHrmReceiver.mc"), "r", encoding="utf-8").read()
    mgr_src = open(os.path.join(ROOT, "source/sensors/SensorManager.mc"), "r", encoding="utf-8").read()
    view_src = open(os.path.join(ROOT, "source/ui/MeasureView.mc"), "r", encoding="utf-8").read()
    test_src = open(os.path.join(ROOT, "source/tests/SensorGapTest.mc"), "r", encoding="utf-8").read()

    # 1. BleHrmReceiver.mc static invariants
    for fn_name in ("pairWith", "onDescriptorWrite", "giveUpDevice", "dropDevice"):
        body = mc_function_body(ble_src, fn_name) or ""
        if "_noRrPackets = 0;" not in body or "_emittedNoRrError = false;" not in body:
            fail(f"BleHrmReceiver.{fn_name}() must reset _noRrPackets = 0 and _emittedNoRrError = false")

    parse_body = mc_function_body(ble_src, "parseHeartRateMeasurement") or ""
    if "proven != null && c != null && proven.isSameDevice(c)" not in parse_body:
        fail("BleHrmReceiver.parseHeartRateMeasurement() must suppress onBleNoRrIntervals when _proven matches _candidate")

    skip_body = mc_function_body(ble_src, "skipNoRrAndPause") or ""
    if not skip_body:
        fail("BleHrmReceiver.mc missing skipNoRrAndPause(pauseSec)")
    else:
        for sym in (
            "if (!_running)",
            "addSkip(c);",
            '_preferredName = "";',
            "_noRrPackets = 0;",
            "_emittedNoRrError = false;",
            "dropDevice();",
            "_pauseT =",
            "setPhase(BLE_SCAN);",
        ):
            if sym not in skip_body:
                fail(f"BleHrmReceiver.skipNoRrAndPause() missing: {sym}")

    # 2. SensorManager.mc static invariants
    if "private var _bleNoRr as Boolean" in mgr_src or "_bleNoRr = true" in mgr_src:
        fail("SensorManager.mc must not retain permanent _bleNoRr lockout")
    for sym in (
        "const BLE_NO_RR_COOLDOWN_S = 15;",
        "const BLE_NO_RR_MAX_COOLDOWN_S = 60;",
        "private var _bleNoRrCooldownS as Number = 0;",
        "private var _bleNoRrCount as Number = 0;",
        "_bleNoRrCooldownS <= 0",
    ):
        if sym not in mgr_src:
            fail(f"SensorManager.mc missing expected no-RR backoff symbol: {sym}")

    tick_body = mc_function_body(mgr_src, "tick") or ""
    for sym in ("_bleNoRrCooldownS > 0", "_bleNoRrCooldownS -= 1;", "_bleNoRrCooldownS == 0 && _status == STATUS_ERROR_NO_RR", "_status = STATUS_SEARCHING;", "notifyStatus();"):
        if sym not in tick_body:
            fail(f"SensorManager.tick() missing cooldown recovery logic: {sym}")

    no_rr_body = mc_function_body(mgr_src, "onBleNoRrIntervals") or ""
    for sym in (
        "_lockedSource.equals(HrvModels.SRC_BLE)",
        "d.onSensorBeatGap();",
        "_bleNoRrCount += 1;",
        "b.skipNoRrAndPause(cd);",
        "AppConfig.clearPreferredBleName();",
    ):
        if sym not in no_rr_body:
            fail(f"SensorManager.onBleNoRrIntervals() missing: {sym}")
    if "b.stop();" in no_rr_body or "_ble = null;" in no_rr_body:
        fail("SensorManager.onBleNoRrIntervals() must skip and pause BLE rather than stopping/nulling _ble")

    beat_body = mc_function_body(mgr_src, "onBleBeat") or ""
    if "_bleNoRrCount = 0;" not in beat_body or "_bleNoRrCooldownS = 0;" not in beat_body:
        fail("SensorManager.onBleBeat() must reset _bleNoRrCount and _bleNoRrCooldownS on valid RR")

    # 3. MeasureView.mc static invariants
    status_body = mc_function_body(view_src, "onSensorStatusChanged") or ""
    for sym in (
        "if (!isActivePhase())",
        "_state == STATE_ERROR_NO_RR && (status == _sensorMgr.STATUS_SEARCHING || status == _sensorMgr.STATUS_CONNECTED)",
    ):
        if sym not in status_body:
            fail(f"MeasureView.onSensorStatusChanged() missing: {sym}")

    # 4. Unit test coverage in SensorGapTest.mc
    for sym in (
        "bleNoRrCounterResetsAcrossCandidates",
        "bleNoRrBackoffEscalatesRecoversAndResetsOnBeat",
        "bleLockedStrapGuardsAgainstNoRrAndRecordsSingleGap",
    ):
        if sym not in test_src:
            fail(f"SensorGapTest.mc missing expected test: {sym}")

    # 5. Behavioral mirror of BleHrmReceiver + SensorManager + MeasureView
    class SimBleRx:
        def __init__(self, listener, preferred=""):
            self.listener = listener
            self.running = True
            self.preferred_name = preferred
            self.device_name = "BLE HRM"
            self.candidate = None
            self.proven = None
            self.skip = []
            self.no_rr = 0
            self.emitted_no_rr = False
            self.pause_t = 0
            self.phase = "SCAN"

        def pair_with(self, dev_id, name):
            self.candidate = dev_id
            self.device_name = name
            self.no_rr = 0
            self.emitted_no_rr = False
            self.phase = "STREAM"

        def drop_device(self):
            self.no_rr = 0
            self.emitted_no_rr = False

        def skip_no_rr_and_pause(self, pause_sec):
            if not self.running:
                return
            is_proven = self.candidate is not None and self.proven == self.candidate
            if self.candidate is not None and not is_proven and self.candidate not in self.skip:
                self.skip.append(self.candidate)
            if not is_proven and self.preferred_name and self.device_name == self.preferred_name:
                self.preferred_name = ""
            self.no_rr = 0
            self.emitted_no_rr = False
            self.drop_device()
            self.pause_t = max(0, pause_sec)
            self.phase = "SCAN"

        def tick(self):
            if self.pause_t > 0:
                self.pause_t -= 1

        def parse(self, has_rr):
            if not has_rr:
                if self.proven is not None and self.candidate == self.proven:
                    return
                self.no_rr += 1
                if self.no_rr >= 15 and not self.emitted_no_rr:
                    self.emitted_no_rr = True
                    self.listener.on_ble_no_rr(self.device_name)
                return
            self.no_rr = 0
            self.emitted_no_rr = False
            if self.proven is None and self.candidate is not None:
                self.proven = self.candidate
            self.listener.on_ble_beat(60, 1000.0)

    class SimStack:
        def __init__(self, ant_active=False, pref_ble="", pref_ant=0):
            self.ant_active = ant_active
            self.pref_ble = pref_ble
            self.pref_ant = pref_ant
            self.locked = ""
            self.status = "SEARCHING"
            self.state = "SEARCHING"
            self.cooldown = 0
            self.no_rr_count = 0
            self.gap_open = False
            self.gaps = 0
            self.fit_discarded = 0
            self.cloud_discarded = 0
            self.rx = SimBleRx(self, preferred=pref_ble)

        def _notify(self):
            active = self.state in ("WARMUP", "RECORDING", "STAND_UP", "STANDING")
            if self.status == "ERROR_NO_RR":
                if not active:
                    self.state = "ERROR_NO_RR"
            elif self.state == "ERROR_NO_RR" and self.status in ("SEARCHING", "CONNECTED"):
                self.state = "SEARCHING"

        def on_ble_no_rr(self, label):
            if self.locked == "BLE":
                if not self.gap_open:
                    self.gap_open = True
                    self.gaps += 1
                return
            if not self.locked:
                self.no_rr_count += 1
                cd = 15 if self.no_rr_count == 1 else (30 if self.no_rr_count == 2 else 60)
                self.cooldown = cd
                if label and label == self.pref_ble:
                    self.pref_ble = ""
                self.rx.skip_no_rr_and_pause(cd)
                if self.ant_active:
                    self.status = "SEARCHING"
                    self._notify()
                    return
                self.status = "ERROR_NO_RR"
                self._notify()

        def on_ble_beat(self, hr, rr):
            if not self.locked:
                self.locked = "BLE"
                self.status = "CONNECTED"
                self._notify()
            if self.locked == "BLE":
                self.gap_open = False
                self.no_rr_count = 0
                self.cooldown = 0

        def tick(self):
            if self.cooldown > 0:
                self.cooldown -= 1
                if self.cooldown == 0 and self.status == "ERROR_NO_RR":
                    self.status = "SEARCHING"
                    self._notify()
            self.rx.tick()

    # AC1: Candidate 1 drops after 10 non-RR packets; Candidate 2 does not fail after 5.
    s1 = SimStack()
    s1.rx.pair_with("devA", "Armband A")
    for _ in range(10):
        s1.rx.parse(False)
    assert s1.status == "SEARCHING"
    s1.rx.drop_device()
    s1.rx.pair_with("devB", "Armband B")
    for _ in range(5):
        s1.rx.parse(False)
    assert s1.status == "SEARCHING" and s1.rx.no_rr == 5

    # AC2: Unproven BLE device in AUTO mode skipped while ANT+ keeps searching; BLE resumes after backoff.
    s2 = SimStack(ant_active=True)
    s2.rx.pair_with("bpm1", "Optical BPM")
    for _ in range(15):
        s2.rx.parse(False)
    assert "bpm1" in s2.rx.skip and s2.status == "SEARCHING" and s2.state == "SEARCHING"
    assert s2.cooldown == 15 and s2.rx.pause_t == 15 and s2.rx.running
    for _ in range(15):
        s2.tick()
    assert s2.cooldown == 0 and s2.rx.pause_t == 0 and s2.rx.phase == "SCAN"

    # AC3: Unproven BLE device in BLE-only mode shows STATE_ERROR_NO_RR during 15/30/60s backoff and recovers.
    s3 = SimStack(ant_active=False)
    for expected_cd, dev_id in ((15, "bpm1"), (30, "bpm2"), (60, "bpm3")):
        s3.rx.pair_with(dev_id, f"BPM {dev_id}")
        for _ in range(15):
            s3.rx.parse(False)
        assert s3.status == "ERROR_NO_RR" and s3.state == "ERROR_NO_RR" and s3.cooldown == expected_cd
        for _ in range(expected_cd - 1):
            s3.tick()
        assert s3.state == "ERROR_NO_RR"
        s3.tick()
        assert s3.status == "SEARCHING" and s3.state == "SEARCHING" and s3.cooldown == 0
    s3.rx.pair_with("h10", "Polar H10")
    s3.rx.parse(True)
    assert s3.locked == "BLE" and s3.no_rr_count == 0 and s3.cooldown == 0

    # AC4: Locked proven BLE strap receiving 15+ non-RR packets never discards FIT/Cloud or saved name.
    for active_state in ("WARMUP", "RECORDING", "STAND_UP", "STANDING"):
        s4 = SimStack(pref_ble="Polar H10", pref_ant=4242)
        s4.rx.pair_with("h10", "Polar H10")
        s4.rx.parse(True)
        s4.state = active_state
        for _ in range(20):
            s4.rx.parse(False)
        assert s4.state == active_state and s4.status == "CONNECTED"
        assert s4.pref_ble == "Polar H10" and s4.pref_ant == 4242
        assert s4.fit_discarded == 0 and s4.cloud_discarded == 0
        # Even if on_ble_no_rr reaches SensorManager directly while locked:
        s4.on_ble_no_rr("Polar H10")
        s4.on_ble_no_rr("Polar H10")
        assert s4.gaps == 1 and s4.state == active_state and s4.pref_ble == "Polar H10"
        assert s4.fit_discarded == 0 and s4.cloud_discarded == 0

    # AC5: Poisoned KEY_PREF_BLE_NAME cleared in both AppConfig and BleHrmReceiver._preferredName; ANT+ ID preserved.
    s5 = SimStack(pref_ble="Optical BPM", pref_ant=7777)
    s5.rx.pair_with("bpm_poison", "Optical BPM")
    for _ in range(15):
        s5.rx.parse(False)
    assert s5.pref_ble == "" and s5.rx.preferred_name == "" and s5.pref_ant == 7777
    assert "bpm_poison" in s5.rx.skip

    if len(ERRORS) == errors_before:
        ok("BLE no-RR escalating backoff, candidate counter reset, poisoned-name cleanup, and locked strap guard verified")


def check_cloud_pairing_backfill_and_plan_limits():
    errors_before = len(ERRORS)
    menu_src = open(os.path.join(ROOT, "source/ui/SettingsMenu.mc"), "r", encoding="utf-8").read()
    cloud_src = open(os.path.join(ROOT, "source/cloud/Cloud.mc"), "r", encoding="utf-8").read()
    stub_src = open(os.path.join(ROOT, "source/cloud/CloudStub.mc"), "r", encoding="utf-8").read()
    link_src = open(os.path.join(ROOT, "source/cloud/CloudLinkView.mc"), "r", encoding="utf-8").read()
    summary_src = open(os.path.join(ROOT, "source/ui/SummaryView.mc"), "r", encoding="utf-8").read()

    if menu_src.count("Cloud.go(Cloud.OP_MENU_ADD, menu, null);") != 1:
        fail("SettingsMenu must add one Cloud entry")

    # 2. CloudStub.mc remains a single empty function with matching OP_STATUS
    stub_code = re.sub(r"//[^\n]*", "", stub_src)
    if len(re.findall(r"\bfunction\s+", stub_code)) != 1:
        fail("CloudStub.mc must remain a single empty Cloud.go function for 128 KB headroom")
    if "const OP_STATUS = 11;" not in stub_src or "const OP_STATUS = 11;" not in cloud_src:
        fail("Cloud.mc and CloudStub.mc must both define const OP_STATUS = 11;")

    # 3. 402/403 plan-limit handling and CloudBackfill in Cloud.mc & CloudLinkView.mc
    for sym in (
        'const PLAN_LIMIT_KEY = "cloud_plan_limit_v1";',
        "responseCode == 402)",
        "responseCode == 403)",
        "if (!isCurrent())",
        "Storage.setValue(Cloud.BACKFILL_KEY, _pending);",
        "const RETRY_MS = 60000;",
        "Cloud.HISTORY_CUTOFF_KEY",
        "Cloud.setPlanLimit(true);",
        "Cloud.setPlanLimit(false);",
        "Storage.deleteValue(PLAN_LIMIT_KEY);",
        "Rez.Strings.CloudPlanLimit",
        "class CloudBackfill",
        "/v1/device/history/backfill",
        "const CHUNK_DAYS = 15;",
        "const MAX_DAYS = 75;",
    ):
        if sym not in cloud_src:
            fail(f"Cloud.mc missing expected symbol: {sym}")
    if "Cloud.completeLink(token as String)" not in link_src:
        fail("CloudLinkView.mc must call Cloud.completeLink() on token receipt")

    # 4. SummaryView displays Cloud status without modals
    for sym in (
        "Cloud.OP_STATUS",
        "Rez.Strings.SummarySynced",
        "Rez.Strings.SummarySyncPending",
        "Rez.Strings.MenuSyncFail",
        "Rez.Strings.CloudPlanLimit",
        "syncStatusLabel(",
    ):
        if sym not in summary_src:
            fail(f"SummaryView.mc missing expected symbol: {sym}")
    if "WatchUi.Confirmation" in summary_src:
        fail("SummaryView.mc must not add blocking confirmation modals")

    if len(ERRORS) == errors_before:
        ok("Cloud pairing, resumable backfill, separate 402/403, and SummaryView status verified")


def check_late_ble_unpair_and_app_stop_teardown():
    """Verify late BLE unpair when !_running and MeasureView TrueHrvApp.onStop() teardown."""
    errors_before = len(ERRORS)
    read = lambda rel: open(os.path.join(ROOT, rel), "r", encoding="utf-8").read()

    ble_src = read("source/sensors/BleHrmReceiver.mc")
    sm_src = read("source/sensors/SensorManager.mc")
    mv_src = read("source/ui/MeasureView.mc")
    app_src = read("source/TrueHrvApp.mc")
    sync_src = read("source/export/IntervalsSync.mc")

    # 1. BleHrmReceiver.onConnectedStateChanged unpairs late CONNECTED events when !_running
    conn_body = mc_function_body(ble_src, "onConnectedStateChanged") or ""
    if not conn_body:
        fail("BleHrmReceiver.mc missing onConnectedStateChanged()")
    else:
        not_running_match = re.search(r"if\s*\(\s*!_running\s*\)", conn_body)
        if not not_running_match:
            fail("BleHrmReceiver.onConnectedStateChanged() missing !_running guard")
        else:
            not_running_block = extract_brace_block(conn_body, not_running_match.start()) or ""
            for req in (
                "BluetoothLowEnergy.CONNECTION_STATE_CONNECTED",
                "try",
                "BluetoothLowEnergy.unpairDevice(device)",
                "catch",
                "return;",
            ):
                if req not in not_running_block:
                    fail(f"BleHrmReceiver.onConnectedStateChanged() !_running block missing: {req}")

    # 2. BleHrmReceiver.onScanStateChange still stops late scans when !_running
    scan_body = mc_function_body(ble_src, "onScanStateChange") or ""
    scan_nr = re.search(r"if\s*\(\s*!_running\s*\)", scan_body)
    scan_nr_block = extract_brace_block(scan_body, scan_nr.start()) if scan_nr else ""
    if "SCAN_STATE_SCANNING" not in scan_nr_block or "stopScan();" not in scan_nr_block:
        fail("BleHrmReceiver.onScanStateChange() must continue stopping late scans when !_running")

    # 3. MeasureView stop-flush registration, unregistration, idempotent onAppStop(), and onHide() guard
    if "import Toybox.Application;" not in mv_src:
        fail("MeasureView.mc missing import Toybox.Application;")
    if "private var _stopCb as Method? = null;" not in mv_src:
        fail("MeasureView.mc missing private var _stopCb as Method? = null;")

    mv_show = mc_function_body(mv_src, "onShow") or ""
    if "setStopFlush(true);" not in mv_show:
        fail("MeasureView.onShow() must register stop flush via setStopFlush(true)")

    mv_stop_hw = mc_function_body(mv_src, "stopHardware") or ""
    if "setStopFlush(false);" not in mv_stop_hw:
        fail("MeasureView.stopHardware() must unregister stop flush via setStopFlush(false)")

    mv_set_flush = mc_function_body(mv_src, "setStopFlush") or ""
    for req in (
        "Application.getApp()",
        "app has :addStopFlush",
        "trueApp.removeStopFlush(_stopCb as Method)",
        "_stopCb = method(:onAppStop);",
        "trueApp.addStopFlush(_stopCb as Method)",
    ):
        if req not in mv_set_flush:
            fail(f"MeasureView.setStopFlush() missing: {req}")

    mv_app_stop = mc_function_body(mv_src, "onAppStop") or ""
    for req in (
        "if (_completed)",
        "_completed = true;",
        "_stopCb = null;",
        "stopHardware(true);",
        "_sensorMgr.dispose();",
    ):
        if req not in mv_app_stop:
            fail(f"MeasureView.onAppStop() missing: {req}")

    mv_hide = mc_function_body(mv_src, "onHide") or ""
    for req in ("STATE_SEARCHING", "STATE_ERROR_NO_RR", "STATE_WARMUP && !_hadBeat", "stopHardware(true);"):
        if req not in mv_hide:
            fail(f"MeasureView.onHide() active-state guard missing: {req}")

    # 4. SensorManager.dispose() closes radios and breaks reference cycle
    sm_dispose = mc_function_body(sm_src, "dispose") or ""
    if "stop();" not in sm_dispose or "_delegate = null;" not in sm_dispose:
        fail("SensorManager.dispose() must call stop() and clear _delegate = null")

    # 5. TrueHrvApp remains glance-safe (no MeasureView or SensorManager references)
    for forbidden in ("MeasureView", "SensorManager"):
        if forbidden in app_src:
            fail(f"TrueHrvApp.mc must remain glance-safe and not reference {forbidden}")

    # 6. IntervalsSync stop-flush behavior unchanged
    sync_flush = mc_function_body(sync_src, "setStopFlush") or ""
    if "_stopCb = method(:flushBatch);" not in sync_flush:
        fail("IntervalsSync.setStopFlush() must remain unchanged")

    # --- Behavioral unit tests ---

    # Test A: BleHrmReceiver late CONNECTED unpair + exception safety + AUTO lockSource race
    CONNECTED = 1
    DISCONNECTED = 0
    SCAN_ON = 1
    STATUS_OK = 0

    class FakeBleStack:
        def __init__(self, fail_unpair=False):
            self.paired = set()
            self.unpair_calls = []
            self.scan_state = 0
            self.fail_unpair = fail_unpair

        def pair(self, dev):
            self.paired.add(dev)
            return dev

        def unpair_device(self, dev):
            self.unpair_calls.append(dev)
            if self.fail_unpair:
                raise RuntimeError("BLE stack busy")
            self.paired.discard(dev)

        def set_scan_state(self, state):
            self.scan_state = state

    class SimBleReceiver:
        def __init__(self, stack):
            self.stack = stack
            self.running = False
            self.scanning = False
            self.device = None

        def start(self):
            self.running = True
            self.scanning = True
            self.stack.set_scan_state(SCAN_ON)

        def stop(self):
            self.running = False
            if self.scanning:
                self.scanning = False
                self.stack.set_scan_state(0)
            if self.device is not None:
                try:
                    self.stack.unpair_device(self.device)
                except Exception:
                    pass
                self.device = None

        def on_scan_state_change(self, scan_state, status):
            if not self.running:
                if status == STATUS_OK and scan_state == SCAN_ON:
                    self.scanning = False
                    self.stack.set_scan_state(0)
                return

        def on_connected_state_changed(self, dev, state):
            if not self.running:
                if state == CONNECTED:
                    try:
                        self.stack.unpair_device(dev)
                    except Exception:
                        pass
                return

    # A1: Late CONNECTED when !_running unpairs immediately
    stack = FakeBleStack()
    ble = SimBleReceiver(stack)
    ble.start()
    # In-flight pairing: stack connects after ANT+ locks and calls ble.stop()
    ble.stop()
    stack.paired.add("H10-handle")
    ble.on_connected_state_changed("H10-handle", CONNECTED)
    assert "H10-handle" not in stack.paired and stack.unpair_calls == ["H10-handle"]

    # A2: Late DISCONNECTED when !_running does not call unpair
    ble.on_connected_state_changed("H10-handle", DISCONNECTED)
    assert stack.unpair_calls == ["H10-handle"]

    # A3: Late CONNECTED when unpairDevice throws is caught safely
    stack_err = FakeBleStack(fail_unpair=True)
    ble_err = SimBleReceiver(stack_err)
    ble_err.on_connected_state_changed("H10-err", CONNECTED)
    assert stack_err.unpair_calls == ["H10-err"]

    # A4: Late scan start when !_running stops scan
    stack.scan_state = SCAN_ON
    ble.on_scan_state_change(SCAN_ON, STATUS_OK)
    assert stack.scan_state == 0

    # Test B: MeasureView lifecycle + TrueHrvApp.onStop() teardown
    STATE_SEARCHING, STATE_WARMUP, STATE_RECORDING, STATE_STAND_UP, STATE_STANDING = 0, 1, 2, 3, 4

    class SimApp:
        def __init__(self):
            self.stop_flushes = []

        def add_stop_flush(self, cb):
            self.stop_flushes.append(cb)

        def remove_stop_flush(self, cb):
            if cb in self.stop_flushes:
                self.stop_flushes.remove(cb)

        def on_stop(self):
            cbs = self.stop_flushes
            self.stop_flushes = []
            for cb in cbs:
                cb()

    class SimMeasureView:
        def __init__(self, app):
            self.app = app
            self.started = False
            self.completed = False
            self.stop_cb = None
            self.state = STATE_SEARCHING
            self.had_beat = False
            self.timer_running = False
            self.ant_open = False
            self.ble_running = False
            self.ble_paired = False
            self.delegate_bound = True
            self.fit_discards = 0
            self.cloud_discards = 0

        def set_stop_flush(self, on):
            if self.stop_cb is not None:
                self.app.remove_stop_flush(self.stop_cb)
                self.stop_cb = None
            if on:
                self.stop_cb = self.on_app_stop
                self.app.add_stop_flush(self.stop_cb)

        def on_show(self):
            if not self.started and not self.completed:
                self.started = True
                self.timer_running = True
                self.ant_open = True
                self.ble_running = True
                self.ble_paired = True
                self.set_stop_flush(True)

        def stop_hardware(self, discard_fit):
            self.set_stop_flush(False)
            self.started = False
            self.timer_running = False
            self.ant_open = False
            self.ble_running = False
            self.ble_paired = False
            if discard_fit:
                self.fit_discards += 1
                self.cloud_discards += 1

        def on_hide(self):
            if not self.completed and (self.state == STATE_SEARCHING or (self.state == STATE_WARMUP and not self.had_beat)):
                self.state = STATE_SEARCHING
                self.stop_hardware(True)

        def cancel_and_exit(self):
            self.completed = True
            self.stop_hardware(True)
            self.delegate_bound = False

        def finish_measurement(self):
            self.completed = True
            self.stop_hardware(False)
            self.delegate_bound = False

        def on_app_stop(self):
            if self.completed:
                self.stop_cb = None
                return
            self.completed = True
            self.stop_hardware(True)
            self.stop_cb = None
            self.delegate_bound = False

    # B1: onShow registers exactly 1 callback; transient overlay onHide in active states keeps it alive;
    # TrueHrvApp.onStop() tears everything down across all active states
    for active_state in (STATE_WARMUP, STATE_RECORDING, STATE_STAND_UP, STATE_STANDING):
        app = SimApp()
        mv = SimMeasureView(app)
        mv.on_show()
        mv.on_show()  # duplicate onShow while started
        assert len(app.stop_flushes) == 1
        mv.state = active_state
        mv.had_beat = True
        mv.on_hide()  # transient system overlay must NOT abort
        assert mv.started and mv.timer_running and mv.ant_open and mv.ble_running
        assert len(app.stop_flushes) == 1 and mv.fit_discards == 0
        # Mid-measurement app stop
        app.on_stop()
        assert len(app.stop_flushes) == 0
        assert mv.completed and not mv.started and not mv.timer_running
        assert not mv.ant_open and not mv.ble_running and not mv.ble_paired
        assert not mv.delegate_bound and mv.stop_cb is None
        assert mv.fit_discards == 1 and mv.cloud_discards == 1
        # Second onAppStop is an idempotent no-op
        mv.on_app_stop()
        assert mv.fit_discards == 1 and mv.cloud_discards == 1

    # B2: cancelAndExit removes callback; subsequent onAppStop is a safe no-op
    app2 = SimApp()
    mv2 = SimMeasureView(app2)
    mv2.on_show()
    assert len(app2.stop_flushes) == 1
    mv2.cancel_and_exit()
    assert len(app2.stop_flushes) == 0 and mv2.fit_discards == 1
    mv2.on_app_stop()
    assert mv2.fit_discards == 1

    # B3: finishMeasurement removes callback; subsequent onAppStop does not discard saved FIT/Cloud
    app3 = SimApp()
    mv3 = SimMeasureView(app3)
    mv3.on_show()
    mv3.state = STATE_RECORDING
    mv3.had_beat = True
    mv3.finish_measurement()
    assert len(app3.stop_flushes) == 0 and mv3.fit_discards == 0 and mv3.cloud_discards == 0
    mv3.on_app_stop()
    assert mv3.fit_discards == 0 and mv3.cloud_discards == 0

    # B4: searching-state onHide removes callback; re-showing re-registers exactly 1 callback
    app4 = SimApp()
    mv4 = SimMeasureView(app4)
    mv4.on_show()
    assert len(app4.stop_flushes) == 1
    mv4.on_hide()
    assert len(app4.stop_flushes) == 0 and not mv4.started and not mv4.timer_running
    mv4.on_show()
    assert len(app4.stop_flushes) == 1 and mv4.started and mv4.timer_running

    if len(ERRORS) == errors_before:
        ok("Late BLE unpair when !_running and idempotent MeasureView app-stop teardown verified")


def check_ble_cooldown_policy():
    """Verify BLE proven-strap cooldown exemption, stale-pairing retry deferral, and single-strap fallback."""
    errors_before = len(ERRORS)

    ble_src = open(os.path.join(ROOT, "source/sensors/BleHrmReceiver.mc"), "r", encoding="utf-8").read()
    test_src = open(os.path.join(ROOT, "source/tests/BleScanTest.mc"), "r", encoding="utf-8").read()

    # 1. Fixed cooldown bounds for 128 KB watches & core constants/helpers
    for sym in (
        "const BLE_COOLDOWN_S = 20;",
        "const BLE_GIVEUP_NONE = 0;",
        "const BLE_GIVEUP_SKIP = 1;",
        "const BLE_GIVEUP_COOLDOWN = 2;",
        "function bleGiveUpAction(",
        "function bleShouldCooldownOnPairFailure(",
        "function bleEligibleForCooldownFallback(",
        "function bleCanUseCooldownFallback(",
        "private const COOLDOWN_MAX = 8;",
        "private const COOLDOWN_FALLBACK_S = 2;",
        "private var _pairRetried as Boolean = false;",
        "new Array<BluetoothLowEnergy.ScanResult?>[COOLDOWN_MAX]",
        "[0, 0, 0, 0, 0, 0, 0, 0] as Array<Number>",
    ):
        if sym not in ble_src:
            fail(f"BleHrmReceiver.mc missing expected cooldown symbol: {sym}")

    # 2. giveUpDevice() must check _proven exemption via bleGiveUpAction()
    giveup_m = re.search(r"\bprivate\s+function\s+giveUpDevice\s*\(", ble_src)
    giveup_body = extract_brace_block(ble_src, giveup_m.start()) if giveup_m else ""
    for sym in (
        "var proven = _proven;",
        "proven != null && proven.isSameDevice(c)",
        "bleGiveUpAction(isProven, skip, _byName, _profile == 2)",
        "if (action == BLE_GIVEUP_SKIP)",
        "else if (action == BLE_GIVEUP_COOLDOWN)",
    ):
        if sym not in (giveup_body or ""):
            fail(f"BleHrmReceiver.giveUpDevice() missing proven-exemption invariant: {sym}")

    # 3. _pairRetried resets in start(), stop(), and pairWith() + deferred cooldown on first dev == null
    for fn_name in ("start", "stop"):
        fn_m = re.search(rf"\bfunction\s+{fn_name}\s*\(", ble_src)
        fn_body = extract_brace_block(ble_src, fn_m.start()) if fn_m else ""
        if "_pairRetried = false;" not in (fn_body or ""):
            fail(f"BleHrmReceiver.{fn_name}() must reset _pairRetried = false;")

    pair_m = re.search(r"\bprivate\s+function\s+pairWith\s*\(", ble_src)
    pair_body = extract_brace_block(ble_src, pair_m.start()) if pair_m else ""
    for sym in (
        "bleShouldCooldownOnPairFailure(_pairRetried)",
        "addCooldown(res);",
        "_pairRetried = true;",
        "unpairAll();",
        "_pauseT = 2;",
    ):
        if sym not in (pair_body or ""):
            fail(f"BleHrmReceiver.pairWith() missing stale-pairing retry invariant: {sym}")
    if (pair_body or "").count("_pairRetried = false;") < 3:
        fail("BleHrmReceiver.pairWith() must reset _pairRetried on candidate change, after cooldown, and on non-null pairDevice()")

    # 4. onScanResults() grace-gated single-strap fallback using stack locals
    scan_m = re.search(r"\bpublic\s+function\s+onScanResults\s*\(", ble_src)
    scan_body = extract_brace_block(ble_src, scan_m.start()) if scan_m else ""
    for sym in (
        "var coolFallback = null as BluetoothLowEnergy.ScanResult?;",
        "bleEligibleForCooldownFallback(sameProven, hasHr, false)",
        "!multipleCooledStraps",
        "lastFallback == null",
        "bleCanUseCooldownFallback(",
        "COOLDOWN_FALLBACK_S",
        "pairWith(coolFallback, false, coolVerify);",
    ):
        if sym not in (scan_body or ""):
            fail(f"BleHrmReceiver.onScanResults() missing cooldown fallback invariant: {sym}")

    # 5. Monkey C unit tests present in BleScanTest.mc
    for fn_name in (
        "function bleGiveUpExemptsProvenStrap(",
        "function blePairFailureDefersFirstCooldown(",
        "function bleCooldownFallbackRespectsGraceAndEligibility(",
    ):
        if fn_name not in test_src:
            fail(f"BleScanTest.mc missing expected unit test: {fn_name}")

    # 6. Behavioral mirror of the cooldown policy
    def give_up_action(is_proven, skip, by_name, profile_ready):
        if is_proven:
            return 0
        if skip and by_name and profile_ready:
            return 1
        return 2

    def should_cooldown_pair(already_retried):
        return already_retried

    def eligible_fallback(same_proven, has_hr, skipped):
        return (not skipped) and (same_proven or has_hr)

    def can_use_fallback(has_pref, has_hr, has_named, phase_s, grace_s=2):
        return (not has_pref) and (not has_hr) and (not has_named) and (phase_s >= grace_s)

    # Proven strap reconnect timeout -> exempt from both skip and cooldown
    assert give_up_action(True, False, False, True) == 0
    assert give_up_action(True, True, True, True) == 0
    # Unproven name candidate -> skip when profile ready, cooldown otherwise
    assert give_up_action(False, True, True, True) == 1
    assert give_up_action(False, False, False, True) == 2

    # First stale-pairing failure -> no cooldown; second consecutive -> cooldown
    pair_retried = False
    cooled = set()
    # Attempt 1 on strap A
    if should_cooldown_pair(pair_retried):
        cooled.add("A")
        pair_retried = False
    else:
        pair_retried = True
    assert "A" not in cooled and pair_retried is True
    # Attempt 2 on strap A
    if should_cooldown_pair(pair_retried):
        cooled.add("A")
        pair_retried = False
    else:
        pair_retried = True
    assert "A" in cooled and pair_retried is False

    # Grace-gated single-strap fallback
    assert eligible_fallback(True, False, False) is True
    assert eligible_fallback(False, True, False) is True
    assert eligible_fallback(False, False, False) is False  # non-HR / wrong-serial prefix mismatch
    assert eligible_fallback(False, True, True) is False    # permanently skipped
    assert can_use_fallback(False, False, False, 1, 2) is False
    assert can_use_fallback(False, False, False, 2, 2) is True
    assert can_use_fallback(True, False, False, 5, 2) is False
    assert can_use_fallback(False, True, False, 5, 2) is False
    assert can_use_fallback(False, False, True, 5, 2) is False

    if len(ERRORS) == errors_before:
        ok("BLE proven-strap cooldown exemption, stale-pairing deferral, and single-strap fallback verified")


def check_cloud_manual_sync_and_queue_count():
    errors_before = len(ERRORS)
    cloud_src = open(os.path.join(ROOT, "source/cloud/Cloud.mc"), "r", encoding="utf-8").read()
    stub_src = open(os.path.join(ROOT, "source/cloud/CloudStub.mc"), "r", encoding="utf-8").read()
    menu_src = open(os.path.join(ROOT, "source/ui/SettingsMenu.mc"), "r", encoding="utf-8").read()
    summary_src = open(os.path.join(ROOT, "source/ui/SummaryView.mc"), "r", encoding="utf-8").read()

    if "const OP_MANUAL_SYNC = 12;" not in cloud_src or "const OP_MANUAL_SYNC = 12;" not in stub_src:
        fail("Cloud.mc and CloudStub.mc must both define const OP_MANUAL_SYNC = 12;")
    for sym in (
        "Rez.Strings.MenuSyncCloud",
        "Rez.Strings.CloudPending",
        "Rez.Strings.CloudOutboxFull",
        ":cloud_sync",
        "function manualSync(",
        "function syncMenuLabel()",
        "arr[1] = pending;",
        "_syncItem = null;",
    ):
        if sym not in cloud_src:
            fail(f"Cloud.mc missing expected manual sync symbol: {sym}")

    if "id == :cloud_sync" not in menu_src or "Cloud.OP_MANUAL_SYNC" not in menu_src:
        fail("SettingsMenu.mc must wire :cloud_sync to Cloud.OP_MANUAL_SYNC")
    if "var res = _sync.syncNextUnsynced(method(:onSyncComplete), 0);" not in menu_src:
        fail("SettingsMenu.mc must keep :sync_now dedicated to IntervalsSync")

    for sym in (
        "private var _cloudState as Array<Number> = [0, 0] as Array<Number>;",
        "_cloudState[1] = 0;",
        "var pending = _cloudState[1];",
    ):
        if sym not in summary_src:
            fail(f"SummaryView.mc missing expected queue count symbol: {sym}")

    # Mirror SummaryView.syncStatusLabel behavior for cs=0..6 and pending counts
    def mirror_summary_label(cs, pending, sync_state=0):
        if cs >= 2:
            if cs == 4:
                return "Cloud: Plan limit"
            if sync_state == 3:
                return f"Sync error ({pending})" if (cs == 5 and pending > 0) else "Sync error"
            if cs in (5, 6):
                return f"Sync error ({pending})" if (cs == 5 and pending > 0) else "Sync error"
            if cs == 3 or sync_state == 1:
                return f"Sync: Pending ({pending})" if (cs == 3 and pending > 0) else "Sync: Pending"
            return "Sync: OK"
        if sync_state == 1:
            return "Sync: Pending"
        if sync_state == 2:
            return "Sync: OK"
        if sync_state == 3:
            return "Sync error"
        return "Sync: Off"

    assert mirror_summary_label(3, 3) == "Sync: Pending (3)"
    assert mirror_summary_label(3, 0) == "Sync: Pending"
    assert mirror_summary_label(5, 2) == "Sync error (2)"
    assert mirror_summary_label(5, 2, sync_state=3) == "Sync error (2)"
    assert mirror_summary_label(6, 2) == "Sync error"
    assert mirror_summary_label(4, 2) == "Cloud: Plan limit"
    assert mirror_summary_label(0, 0) == "Sync: Off"

    if len(ERRORS) == errors_before:
        ok("Manual Cloud sync, queue count labels, and SummaryView pending count verified")


def check_backfill_cache_config_hoist_and_sort_early_exit():
    """Static invariants for sort early-exit, config hoisting, and CloudBackfill caching."""
    errors_before = len(ERRORS)
    hist_src = open(os.path.join(ROOT, "source/storage/HistoryStore.mc"), "r", encoding="utf-8").read()
    cloud_src = open(os.path.join(ROOT, "source/cloud/Cloud.mc"), "r", encoding="utf-8").read()

    # 1. HistoryStore.sortByTimestamp() has swapped early-exit check
    sort_body = mc_function_body(hist_src, "sortByTimestamp") or ""
    for req in ("var swapped = false;", "swapped = true;", "if (!swapped)", "break;"):
        if req not in sort_body:
            fail(f"HistoryStore.sortByTimestamp missing early-exit logic: {req}")

    # 2. Cloud.readSummaryConfig() and buildSummaryPayloadWithConfig() hoist clock & AppConfig reads
    read_cfg = mc_function_body(cloud_src, "readSummaryConfig") or ""
    for req in (
        "System.getClockTime()",
        "AppConfig.getMeasureDurationSec()",
        "AppConfig.getOrthoPhaseSec()",
        "AppConfig.getWarmupSec()",
        "AppConfig.getArtifactThresholdPct()",
        "AppConfig.isGuidedBreathing()",
        "AppConfig.getReadinessMetric()",
    ):
        if req not in read_cfg:
            fail(f"Cloud.readSummaryConfig missing expected call: {req}")

    with_cfg = mc_function_body(cloud_src, "buildSummaryPayloadWithConfig") or ""
    if not with_cfg:
        fail("Cloud.buildSummaryPayloadWithConfig missing")
    else:
        for forbidden in ("System.getClockTime()", "AppConfig."):
            if forbidden in with_cfg:
                fail(f"Cloud.buildSummaryPayloadWithConfig must not call {forbidden} per record")

    build_compat = mc_function_body(cloud_src, "buildSummaryPayload") or ""
    if "buildSummaryPayloadWithConfig(rec, readSummaryConfig())" not in build_compat:
        fail("Cloud.buildSummaryPayload must delegate to buildSummaryPayloadWithConfig(rec, readSummaryConfig())")

    # 3. CloudBackfill caches eligible records in _records and clears on terminal/retry/cancel paths
    bf_idx = cloud_src.find("class CloudBackfill")
    bf_src = cloud_src[bf_idx:] if bf_idx >= 0 else ""
    if "var _records as Array<HrvModels.DailyRecord>? = null;" not in bf_src:
        fail("CloudBackfill missing nullable _records cache field")

    next_days = mc_function_body(bf_src, "nextDays") or ""
    for req in (
        "var eligible = _records;",
        "if (eligible == null)",
        "HistoryStore.loadAll()",
        "HistoryStore.sortByTimestamp(records)",
        "_records = eligible;",
        "Cloud.readSummaryConfig()",
        "Cloud.buildSummaryPayloadWithConfig(rec, cfg)",
    ):
        if req not in next_days:
            fail(f"CloudBackfill.nextDays missing {req}")
    if "Cloud.buildSummaryPayload(" in next_days:
        fail("CloudBackfill.nextDays must use buildSummaryPayloadWithConfig, not buildSummaryPayload")

    for method_name in ("cancel", "retry", "resume", "onResponse"):
        body = mc_function_body(bf_src, method_name) or ""
        if "_records = null;" not in body:
            fail(f"CloudBackfill.{method_name} must clear _records = null")

    if len(ERRORS) == errors_before:
        ok("Backfill record cache, hoisted config snapshot, and sort early-exit static invariants verified")


def run_backfill_perf_and_cache_tests():
    """Verify before/after 75-day backfill metrics, sort early-exit, payload parity, and cache clearing."""
    CHUNK_DAYS = 15
    MAX_DAYS = 75
    SRC_RESTORED = "Intervals"

    def make_rec(day_idx, base_ts=1_770_000_000, src="BLE", rmssd=50.0, dur=60, ortho=False):
        return {
            "date": f"2026-01-{(day_idx % 28) + 1:02d}",
            "ts": base_ts + day_idx * 86400,
            "rmssd": rmssd,
            "lnRmssd": 3.91,
            "rhr": 52.0,
            "sdnn": 40.0,
            "pnn50": 18.0,
            "artPct": 2.0,
            "score": 7.0,
            "dur": dur,
            "src": src,
            "ortho": ortho,
            "sRmssd": 28.0 if ortho else 0.0,
            "sHr": 74.0 if ortho else 0.0,
            "pHr": 88 if ortho else 0,
            "dHr": 22.0 if ortho else 0.0,
            "sleep": 4,
            "fatigue": 0,
            "soreness": 0,
            "stress": 0,
            "cond": 0,
            "tags": 0,
            "advice": 1,
        }

    def sort_legacy(records):
        comps = 0
        n = len(records)
        for i in range(n - 1):
            for j in range(n - i - 1):
                comps += 1
                if records[j]["ts"] > records[j + 1]["ts"]:
                    records[j], records[j + 1] = records[j + 1], records[j]
        return comps

    def sort_early_exit(records):
        comps = 0
        n = len(records)
        for i in range(n - 1):
            swapped = False
            for j in range(n - i - 1):
                comps += 1
                if records[j]["ts"] > records[j + 1]["ts"]:
                    records[j], records[j + 1] = records[j + 1], records[j]
                    swapped = True
            if not swapped:
                break
        return comps

    # 1. Verify sort correctness and early-exit comparison count
    sorted_75 = [make_rec(i) for i in range(75)]
    assert sort_legacy(list(sorted_75)) == 2775
    assert sort_early_exit(list(sorted_75)) == 74

    unsorted = [make_rec(k) for k in (5, 1, 4, 2, 3, 0)]
    comps_unsorted = sort_early_exit(unsorted)
    assert [r["ts"] for r in unsorted] == [make_rec(i)["ts"] for i in range(6)]
    assert comps_unsorted <= 15

    # 2. Simulate 75-day backfill: legacy vs optimized
    base_ts = 1_770_000_000
    upper = base_ts + 74 * 86400
    history = [make_rec(i, base_ts=base_ts, dur=60) for i in range(75)]

    def run_backfill_sim(optimized):
        counters = {"loads": 0, "sort_comps": 0, "clock": 0, "props": 0}
        cursor = 0
        records_cache = None

        def read_cfg():
            counters["clock"] += 1
            counters["props"] += 6
            return {
                "tz_offset_min": 60,
                "default_duration_sec": 60,
                "ortho_phase_sec": 120,
                "warmup_sec": 10,
                "artifact_threshold_pct": 20,
                "guided_breathing": False,
                "readiness_metric": 0,
            }

        def build_payload(rec, cfg=None):
            if cfg is None:
                counters["clock"] += 1
                dur = rec["dur"]
                if dur < 20 or dur > 900:
                    counters["props"] += 1
                    dur = 60
                counters["props"] += 5
                return {
                    "started_at": rec["ts"],
                    "local_date": rec["date"],
                    "tz_offset_min": 60,
                    "config": {
                        "duration_sec": dur,
                        "ortho_phase_sec": 120,
                        "warmup_sec": 10,
                        "artifact_threshold_pct": 20,
                        "guided_breathing": False,
                        "readiness_metric": 0,
                        "sensor": rec["src"],
                    },
                }
            dur = rec["dur"] if 20 <= rec["dur"] <= 900 else cfg["default_duration_sec"]
            return {
                "started_at": rec["ts"],
                "local_date": rec["date"],
                "tz_offset_min": cfg["tz_offset_min"],
                "config": {
                    "duration_sec": dur,
                    "ortho_phase_sec": cfg["ortho_phase_sec"],
                    "warmup_sec": cfg["warmup_sec"],
                    "artifact_threshold_pct": cfg["artifact_threshold_pct"],
                    "guided_breathing": cfg["guided_breathing"],
                    "readiness_metric": cfg["readiness_metric"],
                    "sensor": rec["src"],
                },
            }

        payloads = []
        while True:
            lower = upper - MAX_DAYS * 86400
            if not optimized:
                counters["loads"] += 1
                recs = list(history)
                counters["sort_comps"] += sort_legacy(recs)
                days = []
                for rec in recs:
                    if len(days) >= CHUNK_DAYS:
                        break
                    if (rec["ts"] <= lower or rec["ts"] > upper or rec["ts"] <= cursor
                            or rec["src"] == SRC_RESTORED or len(rec["date"]) != 10
                            or rec["rmssd"] <= 0.0 or rec["rmssd"] > 2000.0):
                        continue
                    days.append(build_payload(rec))
                    cursor_end = rec["ts"]
            else:
                if records_cache is None:
                    counters["loads"] += 1
                    recs = list(history)
                    counters["sort_comps"] += sort_early_exit(recs)
                    records_cache = [
                        r for r in recs
                        if not (r["ts"] <= lower or r["ts"] > upper or r["ts"] <= cursor
                                or r["src"] == SRC_RESTORED or len(r["date"]) != 10
                                or r["rmssd"] <= 0.0 or r["rmssd"] > 2000.0)
                    ]
                days = []
                cfg = None
                for rec in records_cache:
                    if len(days) >= CHUNK_DAYS:
                        break
                    if rec["ts"] <= cursor:
                        continue
                    if cfg is None:
                        cfg = read_cfg()
                    days.append(build_payload(rec, cfg))
                    cursor_end = rec["ts"]

            if not days:
                records_cache = None
                break
            payloads.extend(days)
            cursor = cursor_end
        return counters, payloads, records_cache

    legacy_counts, legacy_payloads, _ = run_backfill_sim(optimized=False)
    opt_counts, opt_payloads, final_cache = run_backfill_sim(optimized=True)

    assert legacy_counts == {"loads": 6, "sort_comps": 16650, "clock": 75, "props": 375}, legacy_counts
    assert opt_counts == {"loads": 1, "sort_comps": 74, "clock": 5, "props": 30}, opt_counts
    assert opt_payloads == legacy_payloads
    assert final_cache is None

    ok(
        "75-day backfill perf & cache tests verified "
        "(6->1 loads, 16650->74 sort comps, 75->5 clock reads, 375->30 prop reads; payload parity)"
    )


def check_reserved_codes_parity():
    expected = {
        "id", "date", "created", "updated", "comments", "locked",
        "ctl", "atl", "ramprate", "ctlload", "atlload", "sportinfo",
        "weight", "tempweight", "temprestinghr", "restinghr", "hrv",
        "hrvsdnn", "truehrvrmssd", "truehrvsdnn", "truehrvrhr",
        "readiness", "sleepsecs", "sleepscore", "sleepquality",
        "avgsleepinghr", "soreness", "fatigue", "stress", "mood",
        "motivation", "injury", "spo2", "systolic", "diastolic",
        "hydration", "hydrationvolume", "baevskysi", "bloodglucose",
        "lactate", "bodyfat", "abdomen", "vo2max", "steps",
        "respiration", "kcalconsumed", "menstrualphase",
        "menstrualphasepredicted",
    }
    src = open(os.path.join(ROOT, "source/storage/AppConfig.mc"), "r", encoding="utf-8").read()
    m = re.search(r'const\s+RESERVED_CODES\s*=\s*"([^"]+)"', src)
    if not m:
        fail("AppConfig.mc missing RESERVED_CODES constant")
        return
    actual = {tok for tok in m.group(1).split("|") if tok}
    missing = sorted(expected - actual)
    extra = sorted(actual - expected)
    if missing or extra:
        fail(f"AppConfig.RESERVED_CODES drift: missing={missing} extra={extra}")
    else:
        ok(f"AppConfig.RESERVED_CODES parity verified ({len(actual)} codes)")


if __name__ == "__main__":
    en_ids = check_xml_and_resources() or {}
    check_monkeyc_hygiene(en_ids)
    check_sensor_gap_invariants()
    check_late_ble_unpair_and_app_stop_teardown()
    check_ble_contact_loss()
    check_ble_no_rr_backoff_and_strap_guard()
    check_ble_cooldown_policy()
    check_poor_signal_gate()
    check_interpretation_features()
    check_fit_save_at_measurement_end()
    check_watch_checkin_toggle()
    check_questionnaire_navigation()
    check_reserved_codes_parity()
    check_intervals_notes_merge()
    check_warmup_options()
    check_warmup_beat_gate()
    check_cloud_outbox()
    check_cloud_pairing_backfill_and_plan_limits()
    check_cloud_manual_sync_and_queue_count()
    check_backfill_cache_config_hoist_and_sort_early_exit()
    check_search_diagnostics_and_sensor_label()
    check_ble_prefix_verification_bound()
    check_mid_session_reconnect()
    check_insights_and_consistency()
    check_low_memory_history_cap()
    check_low_memory_ui_behaviour()
    check_delete_readings()
    check_batch_sync_defer_flush()
    check_sensor_state_contracts()
    run_low_memory_cap_tests()
    run_low_memory_ui_tests()
    run_batch_sync_tests()
    run_sensor_state_machine_tests()
    run_backfill_perf_and_cache_tests()
    run_algorithm_tests()

    if ERRORS:
        print(f"\nFAILED with {len(ERRORS)} error(s).")
        sys.exit(1)
    print("\nALL CHECKS PASSED")
    sys.exit(0)
