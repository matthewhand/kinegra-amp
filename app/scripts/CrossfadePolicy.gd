extends Reference
# Bounded local-only crossfade policy. Gains are equal-power (constant power
# through the boundary). The player overlaps two decoders; boundary_gain remains
# the single-player envelope used when no second stream is available.
const OPTIONS = [0, 2, 4, 6, 8, 10, 12]
const MAX_SECONDS = 12

func _number(value):
    return typeof(value) in [TYPE_INT, TYPE_REAL] and not is_nan(float(value)) and not is_inf(float(value))

func valid_seconds(value):
    if not _number(value) or floor(float(value)) != float(value):
        return false
    return int(value) in OPTIONS

func next_option(value):
    var current = int(value) if _number(value) and floor(float(value)) == float(value) else 0
    var index = OPTIONS.find(current)
    return OPTIONS[(index + 1) % OPTIONS.size()] if index >= 0 else 0

func gains(fraction):
    var t = clamp(float(fraction) if _number(fraction) else 0.0, 0.0, 1.0)
    # sin/cos of a quarter turn: squares sum to one.
    return {"in_gain": sin(t * PI * 0.5), "out_gain": cos(t * PI * 0.5)}

func can_fade(rule):
    if typeof(rule) != TYPE_DICTIONARY:
        return false
    var seconds = rule.get("seconds", 0)
    if not valid_seconds(seconds) or int(seconds) == 0:
        return false
    if rule.get("source_local", false) != true or rule.get("manual_seek", false) == true:
        return false
    if rule.get("has_next", false) != true:
        return false
    if not _number(rule.get("duration_ms", -1)) or not _number(rule.get("next_duration_ms", -1)):
        return false
    var span = int(seconds) * 2000
    return float(rule.duration_ms) >= span and float(rule.next_duration_ms) >= span

# Gain for one local player. Fade-in starts at silence; fade-out is applied only
# when the caller has already decided a next track exists.
func boundary_gain(position, seconds, duration, fading_out):
    if not _number(position) or not _number(seconds) or not _number(duration):
        return 1.0
    var fade = float(seconds)
    if fade <= 0.0 or duration < fade * 2.0:
        return 1.0
    if not fading_out:
        if position <= 0.0:
            return 0.0
        if position >= fade:
            return 1.0
        return gains(position / fade).in_gain
    var remaining = duration - position
    if remaining >= fade:
        return 1.0
    if remaining <= 0.0:
        return 0.0
    return gains(1.0 - remaining / fade).out_gain
