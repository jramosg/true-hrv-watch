import Toybox.Application.Properties;
import Toybox.Application.Storage;
import Toybox.Lang;
import Toybox.Test;
import Toybox.WatchUi;

// Unit tests for Issue #17 custom check-in fields and built-in question toggles.
// Runs on both fenix7pro and fr245 (`(:test)`).

(:test)
function customCheckinValidatesAndRejectsReservedCodes(logger as Test.Logger) as Boolean {
    var valid = AppConfig.isValidCustomCode("Legs")
        && AppConfig.isValidCustomCode("Morning_Mood_2")
        && AppConfig.isValidCustomCode("a")
        && AppConfig.isValidCustomCode("A123456789012345678901234567890123456789012345678901234567890123"); // 64 chars

    var invalidSyntax = !AppConfig.isValidCustomCode("")
        && !AppConfig.isValidCustomCode("1Legs")
        && !AppConfig.isValidCustomCode("_Legs")
        && !AppConfig.isValidCustomCode("Bad-Code")
        && !AppConfig.isValidCustomCode("Bad Code")
        && !AppConfig.isValidCustomCode("A1234567890123456789012345678901234567890123456789012345678901234"); // 65 chars

    var reserved = !AppConfig.isValidCustomCode("hrv")
        && !AppConfig.isValidCustomCode("HRV")
        && !AppConfig.isValidCustomCode("hrvSDNN")
        && !AppConfig.isValidCustomCode("restingHR")
        && !AppConfig.isValidCustomCode("sleepQuality")
        && !AppConfig.isValidCustomCode("TrueHrvRmssd")
        && !AppConfig.isValidCustomCode("truehrvrmssd")
        && !AppConfig.isValidCustomCode("TrueHrvSdnn")
        && !AppConfig.isValidCustomCode("TrueHrvRhr")
        && !AppConfig.isValidCustomCode("comments")
        && !AppConfig.isValidCustomCode("readiness")
        && !AppConfig.isValidCustomCode("BaevskySI")
        && !AppConfig.isValidCustomCode("baevskysi")
        && !AppConfig.isValidCustomCode("menstrualPhasePredicted");

    logger.debug("valid=" + valid + " invalidSyntax=" + invalidSyntax + " reserved=" + reserved);
    return valid && invalidSyntax && reserved;
}

(:test)
function customCheckinParsesSlotOptionsWithTypesAndCaps(logger as Test.Logger) as Boolean {
    // Plain integers
    var o1 = AppConfig.parseSlotOptions("1, 2, 3, 4");
    var o1Ok = o1.size() == 4
        && ((o1[0] as Array)[0] as String).equals("1")
        && ((o1[0] as Array)[1] instanceof Number) && (o1[0] as Array)[1] == 1
        && ((o1[3] as Array)[1] instanceof Number) && (o1[3] as Array)[1] == 4;

    // Label=Value with ints, decimals, negative, and strings
    var o2 = AppConfig.parseSlotOptions("None=1, Mild=1.5, Heavy=-2, Note=high");
    var o2Ok = o2.size() == 4
        && ((o2[0] as Array)[0] as String).equals("None") && ((o2[0] as Array)[1] instanceof Number) && (o2[0] as Array)[1] == 1
        && ((o2[1] as Array)[0] as String).equals("Mild") && ((o2[1] as Array)[1] instanceof Float) && (o2[1] as Array)[1] == 1.5f
        && ((o2[2] as Array)[0] as String).equals("Heavy") && ((o2[2] as Array)[1] instanceof Number) && (o2[2] as Array)[1] == -2
        && ((o2[3] as Array)[0] as String).equals("Note") && ((o2[3] as Array)[1] instanceof String) && ((o2[3] as Array)[1] as String).equals("high");

    // Bounds > 1_000_000 fall back to String
    var oBounds = AppConfig.parseSlotOptions("Max=1000000, Over=1000001");
    var oBoundsOk = oBounds.size() == 2
        && ((oBounds[0] as Array)[1] instanceof Number) && (oBounds[0] as Array)[1] == 1000000
        && ((oBounds[1] as Array)[1] instanceof String) && ((oBounds[1] as Array)[1] as String).equals("1000001");

    // Cap at 8 options, deduplicate case-insensitively and by wire value, require >= 2
    var oCap = AppConfig.parseSlotOptions("a=1, A=2, dupVal=1, b=2, c=3, d=4, e=5, f=6, g=7, h=8, i=9");
    var oCapOk = oCap.size() == 8
        && ((oCap[0] as Array)[0] as String).equals("a")
        && ((oCap[1] as Array)[0] as String).equals("b")
        && ((oCap[7] as Array)[0] as String).equals("h");

    var oTooFew = AppConfig.parseSlotOptions("OnlyOne=1");
    var oEmpty = AppConfig.parseSlotOptions(" , = , ");

    logger.debug("o1=" + o1Ok + " o2=" + o2Ok + " bounds=" + oBoundsOk + " cap=" + oCapOk);
    return o1Ok && o2Ok && oBoundsOk && oCapOk && oTooFew.size() == 0 && oEmpty.size() == 0;
}

(:test)
function customCheckinDailyRecordCompactRoundTrip24vs25(logger as Test.Logger) as Boolean {
    var rec = new HrvModels.DailyRecord();
    rec.date = "2026-04-01";
    rec.ts = 1775001600;
    rec.rmssd = 55.0f;
    rec.lnRmssd = 4.0f;
    rec.rhr = 50.0f;
    rec.sleep = 4;

    // Without customFields -> exact 24-element array
    var c24 = rec.toCompact();
    var r24 = HrvModels.DailyRecord.fromCompact(c24);
    var ok24 = c24.size() == 24 && r24.customFields == null && r24.date.equals("2026-04-01");

    // With customFields -> 25-element array, round-trips cleanly
    rec.customFields = {
        "Legs" => 3,
        "Temp" => 36.6f,
        "MoodNote" => "good"
    } as Dictionary<String, Object>;
    var c25 = rec.toCompact();
    var r25 = HrvModels.DailyRecord.fromCompact(c25);
    var cf = r25.customFields;
    var ok25 = c25.size() == 25 && cf != null && cf.size() == 3
        && cf.get("Legs") == 3
        && cf.get("Temp") == 36.6f
        && (cf.get("MoodNote") as String).equals("good");

    logger.debug("ok24=" + ok24 + " ok25=" + ok25);
    return ok24 && ok25;
}

(:test, :cloudtest)
function customCheckinConfigPrecedenceCloudOverProperties(logger as Test.Logger) as Boolean {
    Storage.deleteValue(AppConfig.CHECKIN_CONFIG_STORE);
    Properties.setValue("askSleep", true);
    Properties.setValue("askFatigue", false);
    Properties.setValue("askSoreness", true);
    Properties.setValue("askStress", false);
    Properties.setValue("askCondition", true);
    Properties.setValue("customSlot1Code", "Legs");
    Properties.setValue("customSlot1Label", "Leg Feel");
    Properties.setValue("customSlot1Options", "Heavy=1, Fresh=4");
    Properties.setValue("customSlot2Code", "legs"); // duplicate case-insensitively -> skipped
    Properties.setValue("customSlot2Label", "Dup");
    Properties.setValue("customSlot2Options", "A=1, B=2");
    Properties.setValue("customSlot3Code", "TrueHrvRmssd"); // reserved -> skipped
    Properties.setValue("customSlot3Label", "Bad");
    Properties.setValue("customSlot3Options", "A=1, B=2");

    var propMask = AppConfig.getCheckinAskMask();
    var propSlots = AppConfig.getCustomSlots();
    var propOk = propMask == (AppConfig.ASK_SLEEP | AppConfig.ASK_SORENESS | AppConfig.ASK_COND)
        && propSlots.size() == 1
        && ((propSlots[0] as Array)[0] as String).equals("Legs")
        && ((propSlots[0] as Array)[1] as String).equals("Leg Feel")
        && (propSlots[0] as Array)[3] == 0;

    // Cloud storage takes precedence over Properties
    Storage.setValue(AppConfig.CHECKIN_CONFIG_STORE, {
        "ask" => AppConfig.ASK_SLEEP,
        "slots" => [
            ["Energy", "Energy", [["Low", 1], ["High", 3]]]
        ]
    });
    var cloudMask = AppConfig.getCheckinAskMask();
    var cloudSlots = AppConfig.getCustomSlots();
    var cloudOk = cloudMask == AppConfig.ASK_SLEEP
        && cloudSlots.size() == 1
        && ((cloudSlots[0] as Array)[0] as String).equals("Energy");

    // Clearing cloud storage falls back to Properties
    Storage.deleteValue(AppConfig.CHECKIN_CONFIG_STORE);
    var fallbackOk = AppConfig.getCheckinAskMask() == propMask
        && AppConfig.getCustomSlots().size() == 1
        && ((AppConfig.getCustomSlots()[0] as Array)[0] as String).equals("Legs");

    // Restore default properties
    Properties.setValue("askFatigue", true);
    Properties.setValue("askStress", true);
    Properties.setValue("customSlot1Code", "");
    Properties.setValue("customSlot1Label", "");
    Properties.setValue("customSlot1Options", "");
    Properties.setValue("customSlot2Code", "");
    Properties.setValue("customSlot2Label", "");
    Properties.setValue("customSlot2Options", "");
    Properties.setValue("customSlot3Code", "");
    Properties.setValue("customSlot3Label", "");
    Properties.setValue("customSlot3Options", "");

    logger.debug("prop=" + propOk + " cloud=" + cloudOk + " fallback=" + fallbackOk);
    return propOk && cloudOk && fallbackOk;
}

(:test, :cloudtest)
function customCheckinTogglesInTagsMenuEmitOnlyWhenOn(logger as Test.Logger) as Boolean {
    Storage.setValue(AppConfig.CHECKIN_CONFIG_STORE, {
        "ask" => AppConfig.ASK_SLEEP,
        "slots" => [
            ["Legs", "Leg Feel", [["Heavy", 1], ["Fresh", 4]], 0]
        ],
        "toggles" => [
            ["SaunaYesterday", "Sauna", 1, 1],
            ["ColdPlunge", "Cold", "Yes", 0]
        ]
    });

    var result = new HrvModels.HrvMeasurementResult();
    var view = new QuestionnaireView(result);
    var del = new QuestionnaireDelegate(view, result, false);

    // Steps contain only built-in sleep (0) and choice slot (5), never toggles
    var stepsOk = view.steps.size() == 2 && view.steps[0] == 0 && view.steps[1] == 5
        && del.getCustomToggles().size() == 2;

    // Select choice slot option 2 (Fresh => 4)
    view.customSel[0] = 2;

    // Toggle Sauna ON, Cold ON, then Cold OFF through TagsMenuDelegate
    var tDel = new TagsMenuDelegate(del);
    var saunaItem = new WatchUi.ToggleMenuItem("Sauna", "yesterday", 0, true, null);
    tDel.onSelect(saunaItem);
    var coldOn = new WatchUi.ToggleMenuItem("Cold", null, 1, true, null);
    tDel.onSelect(coldOn);
    var coldOff = new WatchUi.ToggleMenuItem("Cold", null, 1, false, null);
    tDel.onSelect(coldOff);
    var alcItem = new WatchUi.ToggleMenuItem("Alcohol", null, -HrvModels.TAG_ALCOHOL, true, null);
    tDel.onSelect(alcItem);

    var cf = del.collectCustomFields();
    var cfOk = cf.size() == 2
        && cf.get("Legs") == 4
        && cf.get("SaunaYesterday") == 1
        && !cf.hasKey("ColdPlunge")
        && del.getTagsMask() == HrvModels.TAG_ALCOHOL;

    // All toggles OFF leaves only selected choice slot
    var saunaOff = new WatchUi.ToggleMenuItem("Sauna", "yesterday", 0, false, null);
    tDel.onSelect(saunaOff);
    tDel.onSelect(new WatchUi.ToggleMenuItem("Alcohol", null,
        -HrvModels.TAG_ALCOHOL, false, null));
    var cfOff = del.collectCustomFields();
    var offOk = del.getTagsMask() == 0 && cfOff.size() == 1 && cfOff.get("Legs") == 4 && !cfOff.hasKey("SaunaYesterday");

    Storage.deleteValue(AppConfig.CHECKIN_CONFIG_STORE);
    logger.debug("steps=" + stepsOk + " cf=" + cfOk + " off=" + offOk);
    return stepsOk && cfOk && offOk;
}
