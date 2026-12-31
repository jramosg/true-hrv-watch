import Toybox.Lang;

// Watches with 128 KB of app memory (enduro, fenix6, fenix6s, fr245) build
// with this empty facade and without the cloud code (monkey.jungle). Every
// distinct function costs about 150 bytes of code even when empty, so the
// whole facade is one entry point: `Cloud.go(op, a, b)`.
(:nocloud)
module Cloud {
    const OP_BEGIN = 0;
    const OP_BEAT = 1;
    const OP_GAP = 2;
    const OP_PHASE = 3;
    const OP_FINISH = 4;
    const OP_DISCARD = 5;
    const OP_ENQUEUE = 6;
    const OP_FLUSH = 7;
    const OP_MENU_ADD = 8;
    const OP_MENU_SELECT = 9;
    const OP_RESTORE = 10;
    const OP_STATUS = 11;
    const OP_MANUAL_SYNC = 12;
    const OP_DIAGNOSTIC = 13;
    const OP_SET_STATUS_CB = 14;

    const STATE_OFF = 0;
    const STATE_UNLINKED = 1;
    const STATE_OK = 2;
    const STATE_PENDING = 3;
    const STATE_PLAN_LIMIT = 4;
    const STATE_RETRY_FAILED = 5;
    const STATE_FORBIDDEN = 6;
    const STATE_OFFLINE = 7;
    const STATE_AUTH_EXPIRED = 8;

    function go(op as Number, a as Object?, b as Object?) as Void {
    }
}
