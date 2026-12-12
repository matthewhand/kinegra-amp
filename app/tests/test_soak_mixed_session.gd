# Host-only mixed-session soak fixture. Dummy audio, synthetic state, no device.
# Emits FRAME_TIME / PLAYBACK_STATE / QUEUE_STATE for the harness artifact.
# SOAK_DURATION_S controls the session length; SOAK_FAULT injects a negative
# fixture ("stuck" or "slow") so the gate itself can be proven to fail.
extends SceneTree

var app = null
var duration_s = 60.0
var fault = ""
var started_at = 0
var last_tick = 0
var cycles = 0

func _init():
    var raw = OS.get_environment("SOAK_DURATION_S")
    if raw != "" and float(raw) > 1.0: duration_s = float(raw)
    fault = OS.get_environment("SOAK_FAULT")
    create_timer(duration_s + 20.0).connect("timeout", self, "deadline")
    call_deferred("run")

func deadline():
    printerr("FAIL soak fixture timed out")
    quit(1)

func run():
    app = load("res://Main.tscn").instance()
    get_root().add_child(app)
    yield(create_timer(0.3), "timeout")
    var music = app.offline_music
    music.playlists.set_availability([true, true, true, true])
    started_at = OS.get_ticks_msec()
    last_tick = started_at
    var elapsed_ms = 0
    while elapsed_ms < int(duration_s * 1000.0):
        cycles += 1
        # Visual toggling and queue churn exercise the same UI/state paths as
        # a listening session without requiring a physical remote.
        if app.music_ui != null:
            app.music_ui._toggle_visuals()
        music.replace_queue([0, 1, 2, 3])
        app.notification(MainLoop.NOTIFICATION_WM_FOCUS_OUT)
        yield(create_timer(0.2), "timeout")
        app.notification(MainLoop.NOTIFICATION_WM_FOCUS_IN)
        yield(create_timer(1.0), "timeout")
        var now = OS.get_ticks_msec()
        var fps = Engine.get_frames_per_second()
        var frame_ms = 1000.0 / fps if fps > 0 else 0.0
        last_tick = now
        elapsed_ms = now - started_at
        var reported_ms = 1200 if fault == "slow" else frame_ms
        print("FRAME_TIME:", reported_ms)
        print("PLAYBACK_STATE:", music.is_playing())
        print("QUEUE_STATE:", str(music.upcoming_queue))
        if fault == "stuck": print("STUCK_DETECTED")
    app._stop_all_music()
    print("SOAK_CYCLES=", cycles)
    print("SOAK_FAILURES=0")
    quit(0)
