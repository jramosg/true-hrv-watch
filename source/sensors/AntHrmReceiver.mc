import Toybox.Ant;
import Toybox.Lang;
import Toybox.System;

// Last failure (getLastError(), for diagnostics).
const ANT_E_NONE = 0;
const ANT_E_OPEN = 1;    // channel creation, config, or open failed
const ANT_E_REOPEN = 2;  // channel closed and reopen failed

class AntHrmReceiver {
    private const DEVICE_TYPE_HRM = 120;
    private const ANT_FREQUENCY = 57;
    private const MESSAGE_PERIOD = 8070;
    // Covers 2-beat Page 4 recovery at the 30 bpm (2000 ms) floor while
    // rejecting 64 s wraps of the 16-bit ANT+ heartbeat timer.
    private const MAX_RX_GAP_MS = 5000;

    const ANT_RF_IGNORE = 0;
    const ANT_RF_LOST_SEARCH = 1;
    const ANT_RF_REOPEN = 2;

    public static function classifyRfEvent(eventCode as Number) as Number {
        if (eventCode == Ant.MSG_CODE_EVENT_RX_FAIL_GO_TO_SEARCH ||
            eventCode == Ant.MSG_CODE_EVENT_RX_SEARCH_TIMEOUT) {
            return ANT_RF_LOST_SEARCH;
        }
        if (eventCode == Ant.MSG_CODE_EVENT_CHANNEL_CLOSED) {
            return ANT_RF_REOPEN;
        }
        return ANT_RF_IGNORE;
    }

    private var _channel as Ant.GenericChannel? = null;
    private var _listener as SensorManager;
    private var _running as Boolean = false;
    private var _connected as Boolean = false;
    private var _deviceId as Number = 0;
    private var _lastBeatTime as Number? = null;
    private var _lastBeatCount as Number? = null;
    private var _err as Number = ANT_E_NONE;
    private var _lastBeatRxMs as Number = 0;

    public function initialize(listener as SensorManager) {
        _listener = listener;
    }

    public function start(preferredDeviceId as Number) as Boolean {
        if (_running) {
            return true;
        }
        _err = ANT_E_NONE;
        try {
            var assignment = new Ant.ChannelAssignment(
                Ant.CHANNEL_TYPE_RX_NOT_TX,
                Ant.NETWORK_PLUS
            );
            var ch = new Ant.GenericChannel(method(:onAntMessage), assignment);
            _channel = ch;

            var config = new Ant.DeviceConfig({
                :deviceNumber => preferredDeviceId,
                :deviceType => DEVICE_TYPE_HRM,
                :transmissionType => 0,
                :messagePeriod => MESSAGE_PERIOD,
                :radioFrequency => ANT_FREQUENCY,
                :searchTimeoutLowPriority => 10,
                :searchThreshold => 0
            });
            ch.setDeviceConfig(config);

            _lastBeatTime = null;
            _lastBeatCount = null;
            _lastBeatRxMs = 0;
            _connected = false;
            _deviceId = preferredDeviceId;
            _running = ch.open();
            if (!_running) {
                _err = ANT_E_OPEN;
                stop();
                return false;
            }
            return true;
        } catch (ex) {
            _err = ANT_E_OPEN;
            stop();
            return false;
        }
    }

    public function getLastError() as Number {
        return _err;
    }

    public function isRunning() as Boolean {
        return _running;
    }

    public function stop() as Void {
        _running = false;
        _connected = false;
        var ch = _channel;
        if (ch != null) {
            try {
                ch.close();
            } catch (ex) {
            }
            try {
                ch.release();
            } catch (ex2) {
            }
            _channel = null;
        }
    }

    public function getDeviceLabel() as String {
        if (_deviceId > 0) {
            return "ANT+ #" + _deviceId.toString();
        }
        return "ANT+ HRM";
    }

    public function onAntMessage(msg as Ant.Message) as Void {
        if (!_running) {
            return;
        }
        var payload = msg.getPayload();
        if (msg.messageId == Ant.MSG_ID_BROADCAST_DATA) {
            handleBroadcast(payload);
        } else if (msg.messageId == Ant.MSG_ID_CHANNEL_RESPONSE_EVENT && payload.size() >= 2) {
            var msgSubId = payload[0] & 0xFF;
            if (msgSubId == Ant.MSG_ID_RF_EVENT) {
                var eventCode = payload[1] & 0xFF;
                var rfAct = classifyRfEvent(eventCode);
                if (rfAct == ANT_RF_LOST_SEARCH) {
                    _connected = false;
                    _lastBeatTime = null;
                    _lastBeatCount = null;
                    _lastBeatRxMs = 0;
                    _listener.onAntBeatGap();
                    _listener.onAntSearchState();
                } else if (rfAct == ANT_RF_REOPEN) {
                    var ch = _channel;
                    if (ch != null && _running) {
                        var reopened = false;
                        try {
                            reopened = ch.open();
                        } catch (ex) {
                            reopened = false;
                        }
                        if (!reopened) {
                            _err = ANT_E_REOPEN;
                            _connected = false;
                            _lastBeatTime = null;
                            _lastBeatCount = null;
                            _lastBeatRxMs = 0;
                            _running = false;
                            _listener.onAntBeatGap();
                            _listener.onAntSearchState();
                        }
                    }
                }
            }
        }
    }

    private function handleBroadcast(payload as Array<Number>) as Void {
        processBroadcast(payload, System.getTimer());
    }

    // Decodes an 8-byte ANT+ HRM broadcast at wall-clock timestamp nowMs (ms).
    // Public so unit tests can feed synthetic ANT+ packets deterministically.
    public function processBroadcast(payload as Array<Number>, nowMs as Number) as Void {
        if (payload.size() < 8) {
            return;
        }
        if (!_connected) {
            _connected = true;
            _err = ANT_E_NONE;
            var ch = _channel;
            if (ch != null) {
                try {
                    var cfg = ch.getDeviceConfig();
                    if (cfg != null && cfg.deviceNumber > 0) {
                        _deviceId = cfg.deviceNumber;
                    }
                } catch (ex) {
                }
            }
            _listener.onAntConnected(getDeviceLabel(), _deviceId);
        }

        var page = payload[0] & 0x7F;
        var beatTime = (payload[4] & 0xFF) | ((payload[5] & 0xFF) << 8);
        var beatCount = payload[6] & 0xFF;
        var hrBpm = payload[7] & 0xFF;

        if (_lastBeatCount == null || _lastBeatTime == null) {
            _lastBeatCount = beatCount;
            _lastBeatTime = beatTime;
            _lastBeatRxMs = nowMs;
            return;
        }

        var prevCount = _lastBeatCount as Number;
        var prevTime = _lastBeatTime as Number;
        var beatDelta = (beatCount - prevCount) & 0xFF;

        if (beatDelta == 0) {
            return;
        }

        var rxElapsed = nowMs - _lastBeatRxMs;
        if (rxElapsed < 0 || rxElapsed >= MAX_RX_GAP_MS) {
            // Stale broadcast (e.g. 64 s 16-bit timer wrap) or 32-bit timer rollover
            _listener.onAntBeatGap();
        } else if (beatDelta == 1) {
            var diffTicks = (beatTime - prevTime) & 0xFFFF;
            var rrMs = (diffTicks.toFloat() * 1000.0f) / 1024.0f;
            _listener.onAntBeat(hrBpm, rrMs);
        } else if (beatDelta == 2 && page == 4) {
            // Page 4 carries previous heartbeat event time in bytes 2-3
            var midBeatTime = (payload[2] & 0xFF) | ((payload[3] & 0xFF) << 8);
            var ticks1 = (midBeatTime - prevTime) & 0xFFFF;
            var ticks2 = (beatTime - midBeatTime) & 0xFFFF;
            var rr1 = (ticks1.toFloat() * 1000.0f) / 1024.0f;
            var rr2 = (ticks2.toFloat() * 1000.0f) / 1024.0f;
            _listener.onAntBeat(hrBpm, rr1);
            _listener.onAntBeat(hrBpm, rr2);
        } else {
            // Missed beats that cannot be reconstructed cleanly -> break RMSSD pair chain
            _listener.onAntBeatGap();
        }

        _lastBeatCount = beatCount;
        _lastBeatTime = beatTime;
        _lastBeatRxMs = nowMs;
    }

    // A strap is being tracked (broadcasts arrive); false while searching.
    public function isConnected() as Boolean {
        return _connected;
    }
}
