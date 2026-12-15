extends SceneTree
class Runtime:
    extends Reference
    var active=true
class Client:
    extends Reference
    var id="own-client"
    func status():return {"paired":true,"client_id":id}
class Facade:
    extends Reference
    var runtime=Runtime.new()
    var client=Client.new()
    var sink=null
    func stop():runtime.active=false
class TestMain:
    extends "res://scripts/Main.gd"
    var sent=[]
    func _sendspin_command(command,argument=null):
        sent.append([command,argument])
        return true
var failures=[]
func check(ok,label):
    print("QUEUE_EDIT_UI_"+("PASS_" if ok else "FAIL_")+label)
    if not ok:failures.append(label)
func _init():call_deferred("run")
func run():
    var app=TestMain.new();get_root().add_child(app)
    yield(create_timer(.2),"timeout")
    app.sendspin_facade=Facade.new();app.ma_panel.sendspin_paired=true;app.ma_panel.sendspin_player_id="own-client"
    app.ma_panel.endpoint_edit.text="https://ma.invalid";app.ma_panel.catalog.endpoint="https://ma.invalid";app.ma_panel.catalog.token="synthetic-credential"
    var ui=app.music_ui;ui.set_playback_context("ma");ui.source_label.text="MUSIC ASSISTANT  •  PLAYING HERE"
    app.tv_queue_timing={"active":true,"state":"playing","current_id":"current","duration":120,"elapsed":20,"elapsed_updated":OS.get_unix_time()}
    app.tv_queue_timing_read_at=OS.get_ticks_msec();ui._sync_transport()
    check(ui.timeline_row.visible and ui.rewind_button.visible and not ui.rewind_button.disabled and not ui.playback_progress.visible,"server_seek_has_controls_without_fabricated_timeline")
    ui._seek_forward();check(app.sent==[["seek_forward",null]],"seek_is_explicit_bounded_action")
    var rows_before=ui.tv_queue_items.duplicate()
    app.tv_queue_timing.state="paused";ui._sync_transport();ui.rewind_button.grab_focus();ui._seek_backward()
    check(ui.rewind_button.visible and not ui.rewind_button.disabled and ui.forward_button.visible and ui.rewind_button.has_focus(),"paused_seek_control_is_available_and_focused")
    check(app.sent.size()==1 and ui.tv_queue_items==rows_before,"paused_seek_does_not_start_playback_or_reorder")
    var hold=app.get("paused_seek_hold")
    check(typeof(hold)==TYPE_DICTIONARY and hold.get("item_id")=="current" and int(hold.get("position",-1))==10,"paused_seek_holds_ten_seconds_back")
    var sent_before=app.sent.size();app._play_music_assistant()
    var played=app.sent.back() if app.sent.size()>sent_before else []
    check(played.size()==2 and played[0]=="play" and typeof(played[1])==TYPE_DICTIONARY and played[1].get("item_id")=="current" and int(played[1].get("position",-1))==10,"play_applies_held_seek_only_after_play")
    check(typeof(app.get("paused_seek_hold"))==TYPE_DICTIONARY and app.paused_seek_hold.empty(),"play_clears_the_held_seek")
    app.tv_queue_timing.media_type="radio";app.tv_queue_timing.elapsed_updated=OS.get_unix_time();app.tv_queue_timing_read_at=OS.get_ticks_msec()
    ui._sync_transport();var radio_sent=app.sent.size();ui._seek_forward()
    check(ui.rewind_button.disabled and app.sent.size()==radio_sent,"radio_paused_seek_is_disabled_and_sends_nothing")
    app.tv_queue_timing.erase("media_type")
    ui.queue_view="tv";ui.queue_drawer.show_modal(true)
    ui.show_tv_queue_items([{"name":"Synthetic upcoming","item_id":"opaque-future-id","index":2}],true,"")
    ui._queue_select_index(0);ui._queue_remove()
    check(app.sent.back()==["remove","opaque-future-id"],"remove_uses_item_identity_not_index")
    var before=app.sent.size();ui._queue_clear()
    check(ui.tv_clear_dialog.visible and app.sent.size()==before,"clear_requires_confirmation")
    ui.tv_clear_dialog.hide();ui._confirm_tv_queue_clear()
    check(app.sent.back()==["clear",null],"confirmed_clear_targets_current_session")
    ui._queue_clear();before=app.sent.size();app.sendspin_facade=Facade.new();ui._confirm_tv_queue_clear()
    check(app.sent.size()==before,"session_change_expires_clear_confirmation")
    var rows=[{"name":"First","item_id":"future-2","index":2},{"name":"Second","item_id":"future-3","index":3}]
    ui.show_tv_queue_items(rows,true,"",true)
    ui._queue_select_index(0)
    check(ui.queue_up_button.disabled and not ui.queue_down_button.disabled,"move_bounds_follow_selection")
    ui.queue_down_button.grab_focus()
    check(ui.queue_down_button.has_focus(),"move_control_can_receive_focus")
    ui._queue_down()
    var sent=app.sent.back()
    check(sent[0]=="move" and sent[1].get("id")=="future-2" and sent[1].get("neighbor")=="future-3" and sent[1].get("direction")==1,"move_uses_stable_adjacent_identities")
    check(ui.tv_queue_items==["First","Second"],"no_optimistic_reorder")
    ui.show_tv_queue_items(rows,true,"")
    check(ui.queue_up_button.disabled and ui.queue_down_button.disabled,"unknown_capability_disables_move")
    ui._close_queue();app.queue_free();print("QUEUE_EDIT_UI_FAILURES=",failures.size());quit(0 if failures.empty() else 1)
