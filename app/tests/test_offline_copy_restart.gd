extends SceneTree
var checks = 0
var failures = []
func ck(ok, name):
    checks += 1
    if not ok:
        failures.append(name)
        printerr("FAIL ", name)

func _init():
    call_deferred("run")

func run():
    var app = load("res://Main.tscn").instance()
    get_root().add_child(app)
    yield(create_timer(0.2), "timeout")
    var music = app.offline_music
    var ui = app.music_ui
    
    # === Positive scenario ===
    ck(not music.is_playing(), "no startup autoplay")
    
    # Set up 4 synthetic fixture tracks in test mode
    music.playlists.set_availability([true,true,true,true,true])
    music.refresh_user_library()
    yield(create_timer(0.1), "timeout")
    
    ck(music.track_count() >= 4, "track count includes fixture tracks")
    ck(music.available(0), "first track available")
    ck(music.cue_track(0), "cue track 0")
    ck(not music.is_playing(), "cue remains silent")
    
    # Select track 0
    music.select_track(0)
    ck(music.current_title() != "Unavailable track", "track has title")
    ck(music.is_playing() == false, "not playing after select")
    
    # === Negative fixture: queue empty after restart ===
    # Simulate app restart
    app.queue_free()
    yield(create_timer(0.1), "timeout")
    
    var app2 = load("res://Main.tscn").instance()
    get_root().add_child(app2)
    yield(create_timer(0.2), "timeout")
    var music2 = app2.offline_music
    
    # Verify availability restored even with empty queue
    ck(music2.track_count() >= 4, "track count restored")
    ck(music2.available(0), "first track available after restart")
    
    # Negative: play with bad index
    ck(not music2.cue_track(-1), "cue with negative index denied")
    ck(not music2.is_playing(), "cue with negative index stays silent")
    
    # Negative: seek beyond track duration
    ck(not music2.seek_relative(999999.0), "seek beyond duration denied")
    ck(not music2.is_playing(), "seek beyond duration stays silent")
    
    # Negative: select non-existent track
    ck(not music2.select_track(999), "cannot select non-existent track")
    ck(music2.track_index != 999, "track index unchanged")
    
    app2._stop_all_music()
    app2.queue_free()
    
    # === Positive scenario verification ===
    var app3 = load("res://Main.tscn").instance()
    get_root().add_child(app3)
    yield(create_timer(0.2), "timeout")
    var music3 = app3.offline_music
    
    ck(music3.track_count() >= 4, "track count preserved after multiple restarts")
    ck(music3.available(0), "first track available after multiple restarts")
    ck(music3.cue_track(0) and music3.current_title() != "Unavailable track", "track cue preserved")
    
    app3._stop_all_music()
    app3.queue_free()
    
    print("METHEXIS_COPY_RESTART_CHECKS=", checks, " FAILURES=", failures)
    quit(0 if failures.empty() else 1)
