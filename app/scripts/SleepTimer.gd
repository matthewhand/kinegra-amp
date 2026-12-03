extends Reference
# Session-only sleep timer. The caller supplies a monotonic millisecond clock,
# so the countdown has no wall-clock, background or scheduling dependency.
const OPTIONS = [0, 15, 30, 45, 60, 90]
const MAX_SECONDS = 90 * 60

var minutes = 0
var deadline_ms = -1
var started_ms = -1
var duration_ms = 0
var expired = false

func _valid(value):
    # JSON numbers arrive as floats; accept only an exact listed option.
    if not typeof(value) in [TYPE_INT, TYPE_REAL] or is_nan(float(value)) or is_inf(float(value)):
        return false
    if floor(float(value)) != float(value):
        return false
    return int(value) in OPTIONS

func _now(value):
    return typeof(value) in [TYPE_INT, TYPE_REAL] and not is_nan(float(value)) and not is_inf(float(value)) and value >= 0

func select(value, now_ms):
    if not _valid(value):
        return false
    var chosen = int(value)
    if chosen == 0:
        cancel()
        return true
    if not _now(now_ms):
        return false
    minutes = chosen
    started_ms = int(now_ms)
    duration_ms = chosen * 60000
    deadline_ms = started_ms + duration_ms
    expired = false
    return true

func cancel():
    minutes = 0
    deadline_ms = -1
    started_ms = -1
    duration_ms = 0
    expired = false

func active():
    return deadline_ms >= 0 and not expired

func remaining_seconds(now_ms):
    if not active() or not _now(now_ms):
        return 0
    # A reversed clock can shorten, never extend, the selected span.
    var left = clamp(deadline_ms - int(now_ms), 0, duration_ms)
    # Countdown rounds up so the label reaches 0:00 only at expiry.
    return int(ceil(float(left) / 1000.0))

func step(now_ms):
    if not active() or not _now(now_ms):
        return false
    if int(now_ms) < deadline_ms:
        return false
    expired = true
    deadline_ms = -1
    minutes = 0
    return true

func clock(now_ms):
    var total = remaining_seconds(now_ms)
    return "%d:%02d" % [int(total / 60), total % 60]

func label(now_ms):
    return "TIMER: OFF" if not active() else "TIMER " + clock(now_ms)

func status(now_ms):
    return "" if not active() else "SLEEP IN " + clock(now_ms)
