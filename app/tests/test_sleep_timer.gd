extends SceneTree
# Sleep timer: pure bounded countdown plus stage reachability. The clock is an
# argument, so no check waits for wall time and no background timer is used.
# D-pad activation is asserted through the control's pressed signal: synthetic
# key events are not delivered by this host's unfocused Xvfb window.
class TestMain:
    extends "res://scripts/Main.gd"
    var sent=[]
    func _sendspin_command(command,argument=null):
        sent.append([command,argument])
        return true
class Runtime:
    extends Reference
    var active=true
class Client:
    extends Reference
    func status():return {"paired":true,"client_id":"own-client"}
class Facade:
    extends Reference
    var runtime=Runtime.new()
    var client=Client.new()
    var sink=null
    func stop():runtime.active=false
var failures=[]
var checks=0
func check(ok,label):
    checks+=1
    print("SLEEP_TIMER_"+("PASS_" if ok else "FAIL_")+label)
    if not ok:failures.append(label)
func _init():call_deferred("run")
func run():
    var timer=load("res://scripts/SleepTimer.gd").new()
    check(timer.OPTIONS==[0,15,30,45,60,90],"options_are_off_15_30_45_60_90")
    check(not timer.active() and timer.label(0)=="TIMER: OFF" and timer.remaining_seconds(0)==0,"starts_off")
    check(timer.select(30,1000),"select_30_minutes")
    check(timer.active() and timer.minutes==30 and timer.remaining_seconds(1000)==1800,"counts_from_selection")
    check(timer.remaining_seconds(1000+1799000)==1 and timer.remaining_seconds(1000+1800000)==0,"remaining_rounds_up_without_going_negative")
    check(not timer.step(1000+1799999) and timer.active(),"does_not_expire_early")
    check(timer.step(1000+1800000) and not timer.active(),"expires_at_deadline")
    check(not timer.step(1000+1800001) and not timer.step(1000+9999999),"expiry_fires_exactly_once")
    check(timer.label(1000+1800000)=="TIMER: OFF","label_returns_off_after_expiry")
    check(timer.select(45,2000) and timer.active(),"expired_timer_can_be_restarted")
    check(timer.minutes==45 and timer.remaining_seconds(2000)==2700,"replacement_starts_a_fresh_countdown")
    timer.select(45,2000)
    check(timer.remaining_seconds(2000+2699000)==1,"replacement_resets_not_extends")
    check(not timer.select(7,3000) and not timer.select(120,3000) and not timer.select("30",3000) and not timer.select(NAN,3000),"only_listed_options_accepted")
    check(timer.minutes==45 and timer.active(),"invalid_selection_keeps_existing_timer")
    check(timer.select(15,3000) and timer.remaining_seconds(2000)==900,"clock_reversal_never_extends_remaining_time")
    timer.cancel()
    check(not timer.active() and not timer.step(99999999),"cancel_prevents_expiry")
    check(timer.select(0,4000) and not timer.active(),"off_option_clears_timer")
    check(timer.label(4000)=="TIMER: OFF","off_option_label")
    timer.select(90,5000)
    check(timer.remaining_seconds(5000)==5400,"ninety_minute_bound")

    var app=TestMain.new();get_root().add_child(app)
    yield(create_timer(.3),"timeout")
    app.set_visuals_enabled(false)
    var ui=app.music_ui
    check(ui.sleep_button!=null and ui.sleep_button.is_visible_in_tree(),"timer_control_visible_on_stage")
    check(ui.sleep_button.focus_mode==Control.FOCUS_ALL,"timer_control_is_dpad_focusable")
    ui.sleep_button.grab_focus()
    yield(create_timer(.1),"timeout")
    check(ui.root.get_focus_owner()==ui.sleep_button,"timer_control_takes_dpad_focus")
    ui.sleep_button.emit_signal("pressed")
    yield(create_timer(.1),"timeout")
    check(app.sleep_timer.active() and app.sleep_timer.minutes==15,"ok_starts_first_option")
    check(ui.sleep_button.text.begins_with("TIMER "),"control_shows_remaining_time")
    check(ui.sleep_label.visible and ui.sleep_label.text.begins_with("SLEEP IN "),"status_area_shows_remaining_without_focus")
    check(ui.sleep_label.focus_mode==Control.FOCUS_NONE,"remaining_label_never_takes_focus")
    ui.sleep_button.emit_signal("pressed")
    yield(create_timer(.1),"timeout")
    check(app.sleep_timer.minutes==30 and ui.sleep_label.text.begins_with("SLEEP IN "),"second_press_replaces_selection")
    ui._stop()
    yield(create_timer(.1),"timeout")
    check(not app.sleep_timer.active() and not ui.sleep_label.visible,"manual_stop_cancels_timer")

    # Expiry during Music Assistant playback stops the remote player and keeps
    # the stage visible with a dismissible notice.
    app.sendspin_facade=Facade.new();ui.playback_context="ma"
    ui._cycle_sleep_timer()
    check(app.sleep_timer.active(),"tv_mode_can_start_timer")
    app.sleep_timer.deadline_ms=OS.get_ticks_msec()-1
    app._sleep_timer_tick(OS.get_ticks_msec())
    yield(create_timer(.15),"timeout")
    check(app.sent.size()>=1 and app.sent.back()[0]=="stop","tv_expiry_sends_bounded_stop")
    check(not app.sleep_timer.active() and not ui.sleep_label.visible,"expiry_clears_timer_state")
    check(ui.sleep_notice.visible and ui.sleep_notice_ok.has_focus(),"expiry_notice_is_dismissible_and_focusable")
    check(ui.visible and ui.status_label.text=="SLEEP TIMER ENDED  •  PLAYBACK STOPPED","stage_remains_visible_with_notice_status")
    ui.sleep_notice_ok.emit_signal("pressed")
    yield(create_timer(.1),"timeout")
    check(not ui.sleep_notice.visible and ui.root.get_focus_owner()==ui.sleep_button,"dismiss_returns_focus_to_timer_control")

    # Remaining-time label and control stay readable in normal and large text.
    for large in [false,true]:
        app.large_text.set_pressed_no_signal(large)
        app._set_large_text(large)
        ui._cycle_sleep_timer()
        for size in [Vector2(960,720),Vector2(1720,720),Vector2(480,800)]:
            OS.window_size=size;app._apply_resolution_base()
            yield(create_timer(.15),"timeout")
            var label="%s_%s" % [size,("large" if large else "normal")]
            check(ui.sleep_button.is_visible_in_tree() and ui.sleep_button.text.begins_with("TIMER "),label+"_control_visible")
            check(ui.sleep_label.visible and ui.sleep_label.get_combined_minimum_size().x<=ui.sleep_label.rect_size.x+1.0,label+"_remaining_label_fits")
            check(ui.player_card.get_global_rect().encloses(ui.sleep_label.get_global_rect()),label+"_remaining_label_inside_dock")
            ui.sleep_button.grab_focus()
            yield(create_timer(.08),"timeout")
            check(ui.root.get_focus_owner()==ui.sleep_button and not app.page_scroller.visible,label+"_control_reachable_without_settings_page")
        app.sleep_timer.cancel()
    print("SLEEP_TIMER_FAILURES=",failures.size()," CHECKS=",checks);quit(0 if failures.empty() else 1)
