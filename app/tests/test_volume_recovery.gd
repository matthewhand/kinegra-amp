extends SceneTree
var failures=[]
var checks=0
func check(ok,label):
    checks+=1
    print("VOLUME_RECOVERY_"+("PASS_" if ok else "FAIL_")+label)
    if not ok:failures.append(label)
func put(path,text):
    var file=File.new()
    if file.open(path,File.WRITE)!=OK:return false
    file.store_string(text);file.close();return true
func text(path):
    var file=File.new()
    if file.open(path,File.READ)!=OK:return ""
    var data=file.get_as_text();file.close();return data
func _init():call_deferred("run")
func run():
    var path="user://synthetic_gain_recovery_"+str(OS.get_ticks_usec())+".cfg"
    var bad="[volume]\nversion=1\ndb=\"broken\"\n"
    check(put(path,bad),"corrupt_fixture_written")
    var store=preload("res://scripts/VolumeStore.gd").new()
    check(not store.read(path).ok and not store.write(path,-12),"ordinary_write_preserves_unreadable_record")
    check(text(path)==bad,"original_bytes_preserved_before_explicit_repair")
    var master_gain=AudioServer.get_bus_volume_db(0)
    var master_mute=AudioServer.is_bus_mute(0)
    var app=load("res://Main.tscn").instance();app.volume_path=path
    get_root().add_child(app);yield(create_timer(.25),"timeout")
    app.set_process(false)
    check(app.app_volume_percent==0 and AudioServer.is_bus_mute(AudioServer.get_bus_index("Milkdrop")),"corrupt_saved_gain_starts_amp_muted")
    check(app.volume_load_blocked and not app.volume_save_ok and app.music_ui.volume_tag.visible,"unsaved_warning_visible_immediately")
    app.music_ui._advanced();yield(create_timer(.1),"timeout")
    check(app.app_volume_repair_button.visible and app.app_volume_recovery_notice.visible,"explicit_repair_control_explains_failure")
    app.set_app_volume(100);app._flush_app_volume()
    check(app.music_ui.volume_tag.visible and "NOT SAVED" in app.music_ui.volume_tag.text,"unity_gain_does_not_hide_unsaved_warning")
    app.set_app_volume(25);app._flush_app_volume()
    check(app.app_volume_percent==25 and text(path)==bad and not app.volume_save_ok,"session_adjustment_does_not_silently_replace_bad_store")
    app.app_volume_repair_button.emit_signal("pressed")
    yield(self,"idle_frame")
    check(app.volume_save_ok and not app.volume_load_blocked and not app.volume_dirty,"explicit_repair_commits_selected_gain")
    check(text(path+".invalid")==bad and store.read(path).ok,"repair_preserves_original_and_writes_valid_store")
    check(not app.app_volume_repair_button.visible and app.app_volume_slider.has_focus(),"successful_repair_restores_slider_focus")
    app._restore_app_volume()
    check(app.app_volume_percent==25 and app.volume_save_ok,"repaired_volume_survives_restore")
    check(AudioServer.get_bus_volume_db(0)==master_gain and AudioServer.is_bus_mute(0)==master_mute,"system_master_bus_is_unchanged")
    app.free()
    check(put(path,bad) and store.recover(path,-18),"second_repair_does_not_overwrite_existing_backup")
    check(text(path+".invalid")==bad and text(path+".invalid.1")==bad,"both_recovery_backups_preserved")
    check(not store.recover(path,NAN),"nonfinite_recovery_is_rejected")
    Directory.new().remove(path)
    Directory.new().make_dir(path)
    check(not store.read(path).ok and store.read(path).found,"directory_cannot_masquerade_as_missing_setting")
    check(not store.recover(path,-20) and Directory.new().dir_exists(path),"repair_never_removes_a_directory")
    var blocked=load("res://Main.tscn").instance();blocked.volume_path=path;get_root().add_child(blocked)
    yield(create_timer(.2),"timeout")
    blocked.music_ui._advanced();blocked.app_volume_repair_button.emit_signal("pressed")
    check(not blocked.volume_save_ok and blocked.volume_load_blocked and "Could not repair" in blocked.app_volume_recovery_notice.text,"failed_repair_keeps_data_and_reports_storage_error")
    blocked.free()
    Directory.new().remove(path)
    Directory.new().remove(path+".invalid")
    Directory.new().remove(path+".invalid.1")
    print("VOLUME_RECOVERY_CHECKS=",checks," FAILURES=",failures.size())
    quit(0 if failures.empty() else 1)
