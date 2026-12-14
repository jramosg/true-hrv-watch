import Toybox.Lang;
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
