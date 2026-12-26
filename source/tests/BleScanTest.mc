import Toybox.Lang;
import Toybox.StringUtil;
import Toybox.Test;

// Advertising data parsing and name matching of BleHrmReceiver.mc. The
// connection state machine needs a real radio and is not covered here.
(:test)
function bleRawDataFindsTheHrService(logger as Test.Logger) as Boolean {
    // Flags, then a complete 16-bit UUID list with 0x180F and 0x180D.
    var list16 = [0x02, 0x01, 0x06, 0x05, 0x03, 0x0F, 0x18, 0x0D, 0x18]b;
    // Incomplete 16-bit list (0x02) with 0x180D only.
    var partial = [0x03, 0x02, 0x0D, 0x18]b;
    // Service data for 0x180D.
    var svcData = [0x04, 0x16, 0x0D, 0x18, 0x01]b;
    // Complete 128-bit list with 0000180D-0000-1000-8000-00805F9B34FB.
    var list128 = [0x11, 0x07, 0xFB, 0x34, 0x9B, 0x5F, 0x80, 0x00, 0x00, 0x80,
        0x00, 0x10, 0x00, 0x00, 0x0D, 0x18, 0x00, 0x00]b;
    Test.assertMessage(bleRawHasHrService(list16), "16-bit list");
    Test.assertMessage(bleRawHasHrService(partial), "incomplete 16-bit list");
    Test.assertMessage(bleRawHasHrService(svcData), "service data");
    Test.assertMessage(bleRawHasHrService(list128), "128-bit list");
    return true;
}

(:test)
function bleRawDataIgnoresOtherBytes(logger as Test.Logger) as Boolean {
    // Big-endian order is not the HR service.
    var bigEndian = [0x03, 0x03, 0x18, 0x0D]b;
    // 0x0D 0x18 inside manufacturer data (0xFF) must not count.
    var manuf = [0x05, 0xFF, 0x6B, 0x00, 0x0D, 0x18]b;
    // A name containing the bytes.
    var name = [0x04, 0x09, 0x0D, 0x18, 0x41]b;
    // Truncated and zero-length structures stop the parse.
    var truncated = [0x09, 0x03, 0x0D]b;
    var zero = [0x00, 0x03, 0x0D, 0x18]b;
    Test.assertMessage(!bleRawHasHrService(bigEndian), "big-endian");
    Test.assertMessage(!bleRawHasHrService(manuf), "manufacturer data");
    Test.assertMessage(!bleRawHasHrService(name), "device name");
    Test.assertMessage(!bleRawHasHrService(truncated), "truncated");
    Test.assertMessage(!bleRawHasHrService(zero), "zero length");
    Test.assertMessage(!bleRawHasHrService(null), "null");
    Test.assertMessage(!bleRawHasHrService([]b), "empty");
    return true;
}

(:test)
function bleNamesOfHeartRateSensors(logger as Test.Logger) as Boolean {
    var yes = ["RHYTHM+ 2.0", "Scosche Rhythm24", "TICKR 1A2B", "HRM-Pro:123456",
        "Polar H10 8C1E2F", "heart rate"];
    var no = ["Polar Vantage V3", "iPhone", "AirPods Pro", "Forerunner 970", ""];
    for (var i = 0; i < yes.size(); i++) {
        Test.assertMessage(bleLooksLikeHrName(yes[i]), yes[i]);
    }
    for (var i = 0; i < no.size(); i++) {
        Test.assertMessage(!bleLooksLikeHrName(no[i]), no[i]);
    }
    Test.assertMessage(!bleLooksLikeHrName(null), "null");
    return true;
}

(:test)
function bleCleanNameStripsNulAndWhitespace(logger as Test.Logger) as Boolean {
    var nulTrail = StringUtil.utf8ArrayToString([0x50, 0x6F, 0x6C, 0x61, 0x72, 0x00, 0x58]);
    var clean1 = bleCleanName("Polar H10 8C1E2F");
    var clean2 = bleCleanName("  Polar H10  ");
    var clean3 = bleCleanName(nulTrail);
    Test.assertMessage(clean1 != null && clean1.equals("Polar H10 8C1E2F"), "clean");
    Test.assertMessage(clean2 != null && clean2.equals("Polar H10"), "trimmed");
    Test.assertMessage(clean3 != null && clean3.equals("Polar"), "nul stripped");
    Test.assertMessage(bleCleanName("   ") == null, "whitespace only");
    Test.assertMessage(bleCleanName("") == null, "empty");
    Test.assertMessage(bleCleanName(null) == null, "null");
    return true;
}

(:test)
function bleRawLocalNameParsesAdTypes(logger as Test.Logger) as Boolean {
    // AD 0x09 Complete Local Name: "Polar H10 1A2B" with NUL + trailing space
    var complete = [0x02, 0x01, 0x06,
        0x11, 0x09, 0x50, 0x6F, 0x6C, 0x61, 0x72, 0x20, 0x48, 0x31, 0x30,
        0x20, 0x31, 0x41, 0x32, 0x42, 0x00, 0x20]b;
    // AD 0x08 Shortened Local Name: "Polar H10"
    var shortened = [0x0A, 0x08, 0x50, 0x6F, 0x6C, 0x61, 0x72, 0x20, 0x48, 0x31, 0x30]b;
    // 0x08 then 0x09: prefers 0x09 ("Polar H10 AB")
    var both1 = [0x06, 0x08, 0x50, 0x6F, 0x6C, 0x61, 0x72,
        0x0D, 0x09, 0x50, 0x6F, 0x6C, 0x61, 0x72, 0x20, 0x48, 0x31, 0x30, 0x20, 0x41, 0x42]b;
    // 0x09 then 0x08: keeps 0x09 ("Polar H10 AB")
    var both2 = [0x0D, 0x09, 0x50, 0x6F, 0x6C, 0x61, 0x72, 0x20, 0x48, 0x31, 0x30, 0x20, 0x41, 0x42,
        0x06, 0x08, 0x50, 0x6F, 0x6C, 0x61, 0x72]b;
    // Absent name: Flags + 0x180D + manufacturer data
    var noName = [0x02, 0x01, 0x06, 0x03, 0x03, 0x0D, 0x18, 0x04, 0xFF, 0x6B, 0x00, 0x01]b;
    var truncated = [0x09, 0x09, 0x50, 0x6F]b;
    var zero = [0x00, 0x04, 0x09, 0x41, 0x42, 0x43]b;

    var r1 = bleRawLocalName(complete);
    var r2 = bleRawLocalName(shortened);
    var r3 = bleRawLocalName(both1);
    var r4 = bleRawLocalName(both2);
    Test.assertMessage(r1 != null && r1.equals("Polar H10 1A2B"), "complete");
    Test.assertMessage(r2 != null && r2.equals("Polar H10"), "shortened");
    Test.assertMessage(r3 != null && r3.equals("Polar H10 AB"), "0x08 then 0x09");
    Test.assertMessage(r4 != null && r4.equals("Polar H10 AB"), "0x09 then 0x08");
    Test.assertMessage(bleRawLocalName(noName) == null, "no name");
    Test.assertMessage(bleRawLocalName(truncated) == null, "truncated");
    Test.assertMessage(bleRawLocalName(zero) == null, "zero length");
    Test.assertMessage(bleRawLocalName([]b) == null, "empty");
    Test.assertMessage(bleRawLocalName(null) == null, "null");
    return true;
}

(:test)
function bleNameMatchesExactAndPrefix(logger as Test.Logger) as Boolean {
    var nulName = StringUtil.utf8ArrayToString([
        0x50, 0x6F, 0x6C, 0x61, 0x72, 0x20, 0x48, 0x31, 0x30,
        0x20, 0x38, 0x43, 0x31, 0x45, 0x32, 0x46, 0x00
    ]);
    Test.assertMessage(
        bleNameMatches("Polar H10 8C1E2F", "Polar H10 8C1E2F") == BLE_MATCH_EXACT,
        "exact");
    Test.assertMessage(
        bleNameMatches(nulName, "  Polar H10 8C1E2F  ") == BLE_MATCH_EXACT,
        "exact with whitespace and nul");
    Test.assertMessage(
        bleNameMatches("Polar H10", "Polar H10 8C1E2F") == BLE_MATCH_PREFIX,
        "shortened prefix");
    Test.assertMessage(
        bleNameMatches("Po", "Polar H10 8C1E2F") == BLE_MATCH_NONE,
        "too-short prefix");
    Test.assertMessage(
        bleNameMatches("Polar H10 8C1E2F", "Polar H10") == BLE_MATCH_EXACT,
        "expanded GAP name matches saved prefix (>= 5 chars)");
    Test.assertMessage(
        bleNameMatches("Polar H10 8C1E2F", "Polar") == BLE_MATCH_EXACT,
        "expanded GAP name matches 5-char saved prefix");
    Test.assertMessage(
        bleNameMatches("Polar H10 8C1E2F", "Pola") == BLE_MATCH_NONE,
        "saved prefix shorter than 5 chars rejected");
    Test.assertMessage(
        bleNameMatches("Polar H10 111111", "Polar H10 8C1E2F") == BLE_MATCH_NONE,
        "different serial");
    Test.assertMessage(
        bleNameMatches("HRM-Pro:123456", "Polar H10 8C1E2F") == BLE_MATCH_NONE,
        "different brand");
    Test.assertMessage(
        bleNameMatches(null, "Polar H10 8C1E2F") == BLE_MATCH_NONE,
        "null scan name");
    Test.assertMessage(
        bleNameMatches("Polar H10 8C1E2F", null) == BLE_MATCH_NONE,
        "null preferred");
    Test.assertMessage(
        bleNameMatches("Polar H10 8C1E2F", "") == BLE_MATCH_NONE,
        "empty preferred");
    return true;
}

(:test)
function bleSharedPrefixRetry(logger as Test.Logger) as Boolean {
    var saved = "Polar H10 123456";
    var shortName = "Polar H10";
    Test.assertEqual(BLE_MATCH_PREFIX, bleNameMatches(shortName, saved));
    Test.assertEqual(BLE_MATCH_NONE, bleNameMatches("Polar H10 123457", saved));
    var remaining = BLE_COOLDOWN_S;
    for (var i = 0; i < 19; i++) {
        remaining = bleTickCooldown(remaining);
        Test.assert(remaining > 0);
    }
    Test.assertEqual(0, bleTickCooldown(remaining));
    Test.assertEqual(BLE_MATCH_EXACT, bleNameMatches(saved, saved));
    return true;
}

(:test)
function blePrefixVerificationBounded(logger as Test.Logger) as Boolean {
    // During the BLE pin window (hasPreferred == true), shortened-prefix
    // advertisements stay eligible for GAP verification without a 20 s lockout.
    Test.assertMessage(bleShouldVerifyName(BLE_MATCH_PREFIX, true), "prefix verified while pinned");
    Test.assertMessage(!bleShouldVerifyName(BLE_MATCH_EXACT, true), "exact never verifies while pinned");
    Test.assertMessage(!bleShouldVerifyName(BLE_MATCH_NONE, true), "none never verifies while pinned");

    // After BLE widening (hasPreferred == false), no prefix verification is needed
    // and any HR-advertising strap connects directly.
    Test.assertMessage(!bleShouldVerifyName(BLE_MATCH_PREFIX, false), "prefix does not verify when widened");
    Test.assertMessage(!bleShouldVerifyName(BLE_MATCH_EXACT, false), "exact does not verify when widened");
    Test.assertMessage(!bleShouldVerifyName(BLE_MATCH_NONE, false), "none does not verify when widened");
    Test.assertMessage(bleNameMatches("Polar H10 999999", "") == BLE_MATCH_NONE, "widened preferred matches none");
    return true;
}

(:test)
function bleGiveUpExemptsProvenStrap(logger as Test.Logger) as Boolean {
    // Proven strap is never skipped or cooled down, even when skip/byName/profileReady are true.
    Test.assertEqual(BLE_GIVEUP_NONE, bleGiveUpAction(true, false, false, true));
    Test.assertEqual(BLE_GIVEUP_NONE, bleGiveUpAction(true, true, true, true));
    Test.assertEqual(BLE_GIVEUP_NONE, bleGiveUpAction(true, true, true, false));
    // Non-proven name-matched candidate with registered profile is permanently skipped.
    Test.assertEqual(BLE_GIVEUP_SKIP, bleGiveUpAction(false, true, true, true));
    // Non-proven candidate without skip, without byName, or without profile enters cooldown.
    Test.assertEqual(BLE_GIVEUP_COOLDOWN, bleGiveUpAction(false, false, false, true));
    Test.assertEqual(BLE_GIVEUP_COOLDOWN, bleGiveUpAction(false, true, false, true));
    Test.assertEqual(BLE_GIVEUP_COOLDOWN, bleGiveUpAction(false, true, true, false));
    return true;
}

(:test)
function blePairFailureDefersFirstCooldown(logger as Test.Logger) as Boolean {
    // First stale-pairing pairDevice() == null skips cooldown for immediate retry.
    Test.assertMessage(!bleShouldCooldownOnPairFailure(false), "first failure defers cooldown");
    // Second consecutive pairDevice() == null on the same candidate applies cooldown.
    Test.assertMessage(bleShouldCooldownOnPairFailure(true), "second failure applies cooldown");
    return true;
}

(:test)
function bleCooldownFallbackRespectsGraceAndEligibility(logger as Test.Logger) as Boolean {
    // Eligibility: HR-advertising or proven straps are eligible; skipped or non-HR non-proven are not.
    Test.assertMessage(bleEligibleForCooldownFallback(true, false, false), "proven eligible");
    Test.assertMessage(bleEligibleForCooldownFallback(false, true, false), "hr eligible");
    Test.assertMessage(bleEligibleForCooldownFallback(true, true, false), "proven+hr eligible");
    Test.assertMessage(!bleEligibleForCooldownFallback(false, false, false), "non-hr non-proven excluded");
    Test.assertMessage(!bleEligibleForCooldownFallback(false, true, true), "skipped hr excluded");
    Test.assertMessage(!bleEligibleForCooldownFallback(true, false, true), "skipped proven excluded");

    // Grace-gated fallback: only when preferred, hrBest, and named are all absent and grace elapsed.
    Test.assertMessage(!bleCanUseCooldownFallback(false, false, false, 0, 2), "before grace (0s)");
    Test.assertMessage(!bleCanUseCooldownFallback(false, false, false, 1, 2), "before grace (1s)");
    Test.assertMessage(bleCanUseCooldownFallback(false, false, false, 2, 2), "at grace (2s)");
    Test.assertMessage(bleCanUseCooldownFallback(false, false, false, 5, 2), "after grace (5s)");
    Test.assertMessage(!bleCanUseCooldownFallback(true, false, false, 5, 2), "blocked by preferred");
    Test.assertMessage(!bleCanUseCooldownFallback(false, true, false, 5, 2), "blocked by hrBest");
    Test.assertMessage(!bleCanUseCooldownFallback(false, false, true, 5, 2), "blocked by named");
    return true;
}
