import Toybox.Lang;
import Toybox.Test;
import Toybox.Time;

(:test)
function bleModelRequiresAnExactPolarName(logger as Test.Logger) as Boolean {
    Test.assertMessage(bleModelFromName("Polar H10") == HrvModels.MODEL_POLAR_H10, "bare H10");
    Test.assertMessage(bleModelFromName("polar h10 A1b2C3d4") == HrvModels.MODEL_POLAR_H10,
        "H10 with factory ID");
    Test.assertMessage(bleModelFromName("Polar Verity Sense A1B2C3D4")
        == HrvModels.MODEL_POLAR_VERITY_SENSE, "Verity Sense with factory ID");
    var unrelated = [
        "Polar H100", "My H10", "My Polar H10", "Polar H10 Home",
        "Polar H10 A1B2C3G4", "Polar H10 A1B2C3D4 2", "Polar Verity", "BLE HRM"
    ] as Array<String>;
    for (var i = 0; i < unrelated.size(); i++) {
        Test.assertMessage(bleModelFromName(unrelated[i]) == HrvModels.MODEL_UNKNOWN,
            "ambiguous name: " + unrelated[i]);
    }
    return true;
}

(:test)
function bleModelAcceptsLateEvidenceOnlyFromTheSameDevice(logger as Test.Logger) as Boolean {
    var h10 = HrvModels.MODEL_POLAR_H10;
    var verity = HrvModels.MODEL_POLAR_VERITY_SENSE;
    var unknown = HrvModels.MODEL_UNKNOWN;
    Test.assertMessage(bleMergeModel(unknown, h10, true) == h10, "same device resolves late");
    Test.assertMessage(bleMergeModel(h10, unknown, true) == h10, "same device unnamed after reconnect");
    Test.assertMessage(bleMergeModel(unknown, h10, false) == BLE_MODEL_CONFLICT,
        "new name cannot label another device's beats");
    Test.assertMessage(bleMergeModel(h10, h10, false) == BLE_MODEL_CONFLICT,
        "two contributing devices are ambiguous");
    Test.assertMessage(bleMergeModel(h10, verity, true) == BLE_MODEL_CONFLICT,
        "conflicting names are ambiguous");
    return bleMergeModel(BLE_MODEL_CONFLICT, h10, true) == BLE_MODEL_CONFLICT;
}

(:test)
function bleModelSurvivesHistoryWithCustomFieldsAndLegacyRecords(logger as Test.Logger) as Boolean {
    var result = new HrvModels.HrvMeasurementResult();
    result.sensorType = HrvModels.SRC_BLE;
    result.sensorName = "Polar H10 A1B2C3D4";
    result.sensorModel = HrvModels.MODEL_POLAR_H10;
    var rec = HrvModels.DailyRecord.fromResult(result, Time.now());
    var compact = rec.toCompact();
    Test.assertMessage(compact.size() == 27 && compact[24] == null
        && compact[25] == false && compact[26] == 1, "compact numeric model");
    Test.assertMessage(compact.toString().find("A1B2C3D4") == null, "no identifier");

    rec.customFields = { "sleep_1" => 2 } as Dictionary<String, Object>;
    rec.markRestored();
    compact = rec.toCompact();
    var restored = HrvModels.DailyRecord.fromCompact(compact);
    var fields = restored.customFields;
    Test.assertMessage(restored.restored && restored.synced && fields != null
        && fields["sleep_1"] == 2 && restored.sensorModel == 1, "model and existing slots");
    var legacy = HrvModels.DailyRecord.fromCompact(compact.slice(0, 26));
    Test.assertMessage(legacy.src.equals("BLE") && legacy.restored
        && legacy.sensorModel == 0, "legacy record stays unknown");
    compact[26] = "polar_h10";
    Test.assertMessage(HrvModels.DailyRecord.fromCompact(compact).sensorModel == 0,
        "a history string is not a model ID");
    compact[10] = HrvModels.SRC_WATCH;
    compact[26] = 1;
    return HrvModels.DailyRecord.fromCompact(compact).sensorModel == 0;
}

(:test)
function intervalsNotesPreserveAnAdjacentBleModelOnly(logger as Test.Logger) as Boolean {
    var rec = new HrvModels.DailyRecord();
    var note = "TrueHRV | Custom HRV" + IntervalsNotes.sensorNote("BLE", 2) + " | Tags: Travel";
    Test.assertMessage(note.equals("TrueHRV | Custom HRV | Sensor: BLE | Model: polar_verity_sense | Tags: Travel"),
        "model precedes tags");
    IntervalsNotes.restoreSensor(note, rec);
    Test.assertMessage(rec.src.equals("BLE") && rec.sensorModel == 2, "model restored");
    IntervalsNotes.restoreSensor("TrueHRV | Custom HRV | Sensor: BLE", rec);
    Test.assertMessage(rec.src.equals("BLE") && rec.sensorModel == 0, "legacy model unknown");
    IntervalsNotes.restoreSensor("TrueHRV | Custom HRV | Sensor: BLE | Tags: Travel | Model: polar_h10", rec);
    Test.assertMessage(rec.sensorModel == 0, "a model after tags is ignored");
    IntervalsNotes.restoreSensor("TrueHRV | Custom HRV | Sensor: ANT+ | Model: polar_h10", rec);
    Test.assertMessage(rec.src.equals("ANT+") && rec.sensorModel == 0, "ANT+ has no model inference");
    IntervalsNotes.restoreSensor("TrueHRV | Custom HRV | Sensor: BLE | Model: Polar H10 A1B2C3D4", rec);
    Test.assertMessage(rec.src.equals("BLE") && rec.sensorModel == 0, "an advertised name is ignored");
    IntervalsNotes.restoreSensor(
        "TrueHRV | Custom HRV | Sensor: BLE | Model: polar_h10 | Model: polar_verity_sense", rec);
    Test.assertMessage(rec.src.equals("BLE") && rec.sensorModel == 0, "duplicate models");
    IntervalsNotes.restoreSensor(
        "TrueHRV | Custom HRV | Sensor: BLE | Model: polar_h10 | Sensor: ANT+", rec);
    return rec.src.equals(HrvModels.SRC_RESTORED) && rec.sensorModel == 0
        && IntervalsNotes.sensorNote(HrvModels.SRC_WATCH, 1).equals(" | Sensor: WATCH");
}

(:test)
function sensorModelHistoryPreservesTagOrder(logger as Test.Logger) as Boolean {
    var mask = HrvModels.TAG_TRAVEL | HrvModels.TAG_SICK | HrvModels.TAG_LOW_INTAKE;
    return HrvModels.formatTagsShort(mask).equals("Sick,Trv,Fuel")
        && HrvModels.formatTagsFull(mask).equals("Sick, Travel, Low Intake");
}
