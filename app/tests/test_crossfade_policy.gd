extends SceneTree
# Local crossfade boundary: equal-power gains, skip rules, bounded persistence
# and a reachable Settings control. No real waits and no Music Assistant.
var failures=[]
var checks=0
func check(ok,label):
    checks+=1
    print("CROSSFADE_"+("PASS_" if ok else "FAIL_")+label)
    if not ok:failures.append(label)
func _init():call_deferred("run")
func run():
    var policy=load("res://scripts/CrossfadePolicy.gd").new()
    check(policy.OPTIONS==[0,2,4,6,8,10,12],"options_span_zero_to_twelve")
    check(not policy.valid_seconds(1) and not policy.valid_seconds(14) and not policy.valid_seconds("6") and not policy.valid_seconds(NAN),"only_listed_seconds_accepted")
    check(policy.valid_seconds(0) and policy.valid_seconds(12) and policy.valid_seconds(6.0),"bounds_and_json_floats_accepted")
    check(policy.next_option(0)==2 and policy.next_option(12)==0 and policy.next_option(99)==0,"next_option_wraps_and_recovers")
    var gains=policy.gains(0.0)
    check(abs(gains.in_gain-0.0)<0.0001 and abs(gains.out_gain-1.0)<0.0001,"fade_starts_silent_and_full")
    gains=policy.gains(1.0)
    check(abs(gains.in_gain-1.0)<0.0001 and abs(gains.out_gain-0.0)<0.0001,"fade_ends_full_and_silent")
    gains=policy.gains(0.5)
    check(abs(gains.in_gain-0.70710678)<0.0001 and abs(gains.out_gain-0.70710678)<0.0001,"equal_power_midpoint")
    check(abs(policy.gains(0.25).in_gain*policy.gains(0.25).in_gain+policy.gains(0.25).out_gain*policy.gains(0.25).out_gain-1.0)<0.0001,"constant_power_across_curve")
    check(policy.gains(-1.0).in_gain==0.0 and policy.gains(2.0).in_gain==1.0,"curve_clamps_out_of_range")

    var local={"seconds":6,"source_local":true,"manual_seek":false,"duration_ms":180000,"next_duration_ms":180000,"has_next":true}
    check(policy.can_fade(local),"long_local_pair_can_fade")
    var skip=local.duplicate(true);skip.seconds=0
    check(not policy.can_fade(skip),"off_never_fades")
    skip=local.duplicate(true);skip.source_local=false
    check(not policy.can_fade(skip),"music_assistant_never_fades")
    skip=local.duplicate(true);skip.manual_seek=true
    check(not policy.can_fade(skip),"manual_seek_skips_fade")
    skip=local.duplicate(true);skip.has_next=false
    check(not policy.can_fade(skip),"last_track_skips_fade")
    skip=local.duplicate(true);skip.duration_ms=11000
    check(not policy.can_fade(skip),"short_track_skips_fade")
    skip=local.duplicate(true);skip.next_duration_ms=11000
    check(not policy.can_fade(skip),"short_next_track_skips_fade")
    skip=local.duplicate(true);skip.duration_ms=12000
    check(policy.can_fade(skip),"exact_twice_fade_length_is_allowed")
    skip=local.duplicate(true);skip.seconds=7
    check(not policy.can_fade(skip),"unlisted_seconds_never_fade")

    check(policy.boundary_gain(0.0,3.0,12.0,false)==0.0,"gain_fades_in_from_silence")
    check(abs(policy.boundary_gain(1.5,3.0,12.0,false)-0.70710678)<0.0001,"gain_fades_in_equal_power")
    check(abs(policy.boundary_gain(6.0,3.0,12.0,false)-1.0)<0.0001,"gain_full_after_fade_in")
    check(abs(policy.boundary_gain(10.5,3.0,12.0,true)-0.70710678)<0.0001,"gain_fades_out_equal_power")
    check(policy.boundary_gain(12.0,3.0,12.0,true)==0.0,"gain_silent_at_track_end")
    check(abs(policy.boundary_gain(1.0,3.0,12.0,true)-1.0)<0.0001,"gain_full_early_in_track")
    check(policy.boundary_gain(10.5,3.0,12.0,false)==1.0,"no_fade_out_without_decision")

    var store=load("res://scripts/CrossfadeStore.gd").new()
    var path="user://test_crossfade_setting.cfg"
    Directory.new().remove(path)
    var missing=store.read(path)
    check(missing.ok and not missing.found and missing.seconds==0,"missing_setting_starts_off")
    check(store.write(path,6),"write_valid_setting")
    var saved=store.read(path)
    check(saved.ok and saved.found and saved.seconds==6,"saved_setting_round_trips")
    check(not store.write(path,7) and store.read(path).seconds==6,"invalid_setting_not_written")
    var file=File.new();file.open(path,File.WRITE);file.store_string("not a config");file.close()
    var corrupt=store.read(path)
    check(not corrupt.ok and corrupt.found and corrupt.seconds==0,"corrupt_setting_falls_back_off")
    var preserved=File.new();preserved.open(path,File.READ);var before=preserved.get_as_text();preserved.close()
    check(not store.write(path,4),"corrupt_setting_refuses_write")
    preserved.open(path,File.READ);var after=preserved.get_as_text();preserved.close()
    check(before==after and File.new().file_exists(path),"corrupt_file_kept_for_repair")
    Directory.new().remove(path)

    var app=load("res://Main.tscn").instance()
    get_root().add_child(app)
    yield(create_timer(.25),"timeout")
    app.set_visuals_enabled(false)
    app.offline_music.crossfade_path="user://test_crossfade_ui.cfg"
    Directory.new().remove(app.offline_music.crossfade_path)
    app.restore_crossfade()
    check(app.offline_music.crossfade_seconds==0,"app_starts_without_crossfade")
    app.music_ui._advanced()
    yield(create_timer(.15),"timeout")
    check(app.crossfade_choice!=null and app.crossfade_choice.is_visible_in_tree() and app.crossfade_choice.focus_mode==Control.FOCUS_ALL,"crossfade_setting_is_dpad_focusable")
    app.crossfade_choice.grab_focus()
    yield(create_timer(.1),"timeout")
    check(app.page_scroller.get_focus_owner()==app.crossfade_choice,"crossfade_setting_takes_focus")
    check(app.crossfade_choice.get_item_count()==7,"setting_lists_every_option")
    app.crossfade_choice.select(3)
    app.crossfade_choice.emit_signal("item_selected",3)
    yield(create_timer(.1),"timeout")
    check(app.offline_music.crossfade_seconds==6,"selection_applies_six_seconds")
    check(app.crossfade_choice.hint_tooltip.find("6")>=0,"setting_explains_selection")
    app.offline_music.crossfade_seconds=0
    app.restore_crossfade()
    check(app.offline_music.crossfade_seconds==6,"app_restore_reads_saved_setting")
    check(app.offline_music.crossfade_save_ok,"saved_setting_reports_success")
    for large in [false,true]:
        app.large_text.set_pressed_no_signal(large)
        app._set_large_text(large)
        for size in [Vector2(960,720),Vector2(480,800)]:
            OS.window_size=size;app._apply_resolution_base()
            yield(create_timer(.12),"timeout")
            check(app.page_scroller.get_global_rect().encloses(app.crossfade_choice.get_global_rect()),"%s_%s_crossfade_setting_visible" % [size,("large" if large else "normal")])
    app.offline_music.crossfade_seconds=4
    check(app.offline_music.crossfade_gain(0.0,12.0,true)==0.0,"offline_gain_silent_at_track_start")
    check(abs(app.offline_music.crossfade_gain(12.0,12.0,true))<0.0001,"offline_gain_silent_at_track_end")
    check(abs(app.offline_music.crossfade_gain(6.0,12.0,true)-1.0)<0.0001,"offline_gain_full_mid_track")
    check(app.offline_music.crossfade_gain(10.5,12.0,false)==1.0,"offline_gain_skips_last_track")
    app.offline_music.crossfade_seconds=0
    check(app.offline_music.crossfade_gain(0.0,12.0,true)==1.0,"offline_gain_neutral_when_off")
    Directory.new().remove("user://test_crossfade_ui.cfg")
    print("CROSSFADE_FAILURES=",failures.size()," CHECKS=",checks);quit(0 if failures.empty() else 1)
