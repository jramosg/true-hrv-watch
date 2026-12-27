import Toybox.Application;
import Toybox.Attention;
import Toybox.Communications;
import Toybox.Graphics;
import Toybox.Lang;
import Toybox.System;
import Toybox.Time;
import Toybox.Timer;
import Toybox.WatchUi;

// Pairing screen (device authorization flow): shows a short code, the user
// types it on the website while signed in, and the watch polls for its token.
(:cloud)
class CloudLinkView extends WatchUi.View {
    private const STAGE_WAIT = 1;
    private const STAGE_DONE = 2;
    private const STAGE_ERROR = 3;
    private const MAX_POLL_FAILURES = 12;

    private var _stage as Number = 0;
    private var _requested as Boolean = false;
    private var _visible as Boolean = false;
    private var _base as String = "";
    private var _userCode as String = "";
    private var _deviceCode as String = "";
    private var _url as String = "";
    private var _interval as Number = 5;
    private var _deadline as Number = 0;
    private var _failures as Number = 0;
    private var _polling as Boolean = false;
    private var _timer as Timer.Timer? = null;

    public function initialize() {
        View.initialize();
    }

    public function onShow() as Void {
        _visible = true;
        if (!_requested) {
            _base = Cloud.baseUrl();
            _requested = true;
            requestCode();
        } else if (_stage == STAGE_WAIT) {
            startTimer();
        }
    }

    // The timer holds a Method pointing back at this view; stopping it here
    // breaks that cycle so the view can be freed.
    public function onHide() as Void {
        _visible = false;
        stopTimer();
    }

    private function jsonOptions() as Dictionary {
        return {
            :method => Communications.HTTP_REQUEST_METHOD_POST,
            :headers => { "Content-Type" => Communications.REQUEST_CONTENT_TYPE_JSON },
            :responseType => Communications.HTTP_RESPONSE_CONTENT_TYPE_JSON
        };
    }

    private function requestCode() as Void {
        var body = { "name" => "Garmin", "model" => System.getDeviceSettings().partNumber };
        try {
            Communications.makeWebRequest(
                _base + "/v1/device/code", body, jsonOptions(), method(:onCode)
            );
        } catch (ex) {
            fail();
        }
    }

    public function onCode(responseCode as Number, data as Dictionary or String or Null) as Void {
        if (!_visible || !_base.equals(Cloud.baseUrl())) {
            fail();
            return;
        }
        if (responseCode == 200 && data instanceof Dictionary) {
            var d = data as Dictionary;
            var userCode = d.get("user_code");
            var deviceCode = d.get("device_code");
            if (userCode instanceof String && deviceCode instanceof String) {
                _userCode = userCode as String;
                _deviceCode = deviceCode as String;
                var url = d.get("verification_url");
                if (url instanceof String) {
                    _url = stripScheme(url as String);
                }
                var interval = d.get("interval");
                if (interval instanceof Number && (interval as Number) >= 2) {
                    _interval = interval as Number;
                }
                var expires = d.get("expires_in");
                _deadline = Time.now().value() + ((expires instanceof Number) ? (expires as Number) : 600);
                _stage = STAGE_WAIT;
                startTimer();
                WatchUi.requestUpdate();
                return;
            }
        }
        fail();
    }

    private function stripScheme(url as String) as String {
        var idx = url.find("://");
        if (idx == null) {
            return url;
        }
        var rest = url.substring(idx + 3, url.length());
        return (rest != null) ? rest : url;
    }

    private function startTimer() as Void {
        if (_timer != null) {
            return;
        }
        var t = new Timer.Timer();
        _timer = t;
        t.start(method(:onTick), _interval * 1000, true);
    }

    private function stopTimer() as Void {
        var t = _timer;
        if (t != null) {
            t.stop();
            _timer = null;
        }
        _polling = false;
    }

    public function onTick() as Void {
        if (_polling) {
            return;
        }
        if (!_base.equals(Cloud.baseUrl()) || Time.now().value() > _deadline) {
            fail();
            return;
        }
        _polling = true;
        try {
            Communications.makeWebRequest(
                _base + "/v1/device/token", { "device_code" => _deviceCode }, jsonOptions(), method(:onToken)
            );
        } catch (ex) {
            _polling = false;
        }
    }

    public function onToken(responseCode as Number, data as Dictionary or String or Null) as Void {
        _polling = false;
        if (!_visible || !_base.equals(Cloud.baseUrl())) {
            fail();
            return;
        }
        if (responseCode == 200 && data instanceof Dictionary) {
            var token = (data as Dictionary).get("access_token");
            if (token instanceof String && !Cloud.isLinked()
                    && Cloud.completeLink(token as String)) {
                stopTimer();
                _stage = STAGE_DONE;
                if (Attention has :vibrate) {
                    Attention.vibrate([new Attention.VibeProfile(70, 200)] as Array<Attention.VibeProfile>);
                }
                WatchUi.requestUpdate();
                return;
            }
        }
        // 400 means "not approved yet" (or slow down); anything else counts
        // as a transient failure, so a dead connection does not poll forever.
        if (responseCode != 400) {
            _failures += 1;
            if (_failures >= MAX_POLL_FAILURES) {
                fail();
            }
        }
    }

    private function fail() as Void {
        stopTimer();
        _stage = STAGE_ERROR;
        WatchUi.requestUpdate();
    }

    private function linkStatusPart(idx as Number) as String {
        var s = Application.loadResource(Rez.Strings.CloudLinkStatus) as String;
        for (var i = 0; i < idx; i++) {
            var sep = s.find("|");
            if (sep == null) { return ""; }
            s = s.substring(sep + 1, s.length()) as String;
        }
        var sep = s.find("|");
        return (sep == null) ? s : (s.substring(0, sep) as String);
    }

    public function onUpdate(dc as Graphics.Dc) as Void {
        Theme.enableAA(dc);
        var w = dc.getWidth();
        var h = dc.getHeight();
        var cx = w / 2;

        dc.setColor(Theme.BG, Theme.BG);
        dc.clear();

        dc.setColor(Theme.MUTED, Graphics.COLOR_TRANSPARENT);
        dc.drawText(cx, (h * 0.16f).toNumber(), Graphics.FONT_XTINY,
            Application.loadResource(Rez.Strings.CloudLinkTitle) as String,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);

        if (_stage == STAGE_WAIT) {
            dc.setColor(Theme.CYAN, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, (h * 0.34f).toNumber(), Graphics.FONT_XTINY, _url,
                Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
            dc.setColor(Theme.TEXT, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, (h * 0.52f).toNumber(), Graphics.FONT_MEDIUM, _userCode,
                Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
            dc.setColor(Theme.MUTED, Graphics.COLOR_TRANSPARENT);
            Theme.drawFitted(dc, (h * 0.72f).toNumber(), Graphics.FONT_XTINY,
                linkStatusPart(0), null);
        } else if (_stage == STAGE_DONE) {
            dc.setColor(Theme.GREEN, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, (h * 0.5f).toNumber(), Graphics.FONT_MEDIUM,
                linkStatusPart(1),
                Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        } else if (_stage == STAGE_ERROR) {
            dc.setColor(Theme.RED, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, (h * 0.5f).toNumber(), Graphics.FONT_SMALL,
                linkStatusPart(2),
                Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        } else {
            dc.setColor(Theme.MUTED, Graphics.COLOR_TRANSPARENT);
            dc.drawText(cx, (h * 0.5f).toNumber(), Graphics.FONT_SMALL, "...",
                Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
        }
    }
}

(:cloud)
class CloudLinkDelegate extends WatchUi.BehaviorDelegate {
    private var _item as WatchUi.MenuItem?;

    // `item` is the settings row to refresh once the screen closes, so it
    // shows "Linked" instead of the stale "Not linked".
    public function initialize(item as WatchUi.MenuItem?) {
        BehaviorDelegate.initialize();
        _item = item;
    }

    private function close() as Boolean {
        var item = _item;
        if (item != null) {
            item.setSubLabel(Cloud.menuLabel());
        }
        Cloud.syncMenuRows();
        WatchUi.popView(WatchUi.SLIDE_RIGHT);
        return true;
    }

    public function onSelect() as Boolean {
        return close();
    }

    public function onBack() as Boolean {
        return close();
    }
}
