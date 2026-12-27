import Toybox.Application;
import Toybox.Lang;
import Toybox.System;
import Toybox.Timer;
import Toybox.WatchUi;

// Accelerated synthetic fixture. Six intervals per source per update, with
// repeated receipt times and optional rejection and gap. The final
// group goes only into the SESSION, even if the simulator repeats a RECORD.
(:clean)
const REPLAY = :clean;
(:duplicate)
const REPLAY = :duplicate;
(:gap)
const REPLAY = :gap;
const INJECT_FAULTS = REPLAY == :gap;

class PairApp extends Application.AppBase {
    private var _fit as PairFit = new PairFit();
    private var _timer as Timer.Timer = new Timer.Timer();
    private var _batch as Number = 0;

    function initialize() { AppBase.initialize(); }

    function getInitialView() as [WatchUi.Views] or [WatchUi.Views, WatchUi.InputDelegates] {
        if (_fit.start(0)) {
            _timer.start(method(:tick), 1000, true);
        } else {
            System.println("REPLAY: FIT start failed");
            System.exit();
        }
        return [new WatchUi.View()];
    }

    function tick() as Void {
        for (var i = 0; i < 6; i++) {
            var n = _batch * 6 + i;
            var ticks = (n % 2 == 0) ? 1000 : 1048;
            _fit.strap.add(ticks * (1000.0f / 1024.0f), 500 + n * 1000);
            if (INJECT_FAULTS && n == 30) { _fit.garmin.gap(); }
            var ms = (n % 2 == 0) ? 990.0f : 1010.0f;
            if (REPLAY == :duplicate) { ms = n % 2 == 0 ? 977.0f : 1023.0f; }
            _fit.garmin.add((INJECT_FAULTS && n == 12) ? 240.0f : ms, 1500 + n / 2 * 2000);
            if (n % 2 == 1) { _fit.callbacks++; }
        }
        _batch++;
        if (_batch == 10) {
            _timer.stop();
            var saved = _fit.save();
            System.println("REPLAY saved=" + saved + " fixture=" + REPLAY.toString());
            System.exit();
        } else if (!_fit.record(60, _batch == 4 ? null : 61)) {
            _timer.stop();
            System.println("REPLAY: record failed");
            System.exit();
        }
    }

    function onStop(state as Dictionary?) as Void {
        _timer.stop();
        _fit.discard();
    }
}
