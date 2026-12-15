# Godot 3.6 headless test: drawer/modal focus and TV D-pad reachability
# Runs under xvfb-run with Dummy audio driver; isolated per-test state dir.
# Exits 0 on full pass, 41 with any failure count printed as MODAL_FOCUS_FAILURES.
extends SceneTree

var failures=[]
var background_presses=0
func background_pressed():background_presses+=1
func ck(cond,msg):
    if cond:print("PASS",msg)
    else:
        print("FAIL",msg)
        failures.append(msg)
func direction(app,action):
    for down in [true,false]:
        var event=InputEventAction.new()
        event.action=action;event.pressed=down
        app._input(event)
func tap(key):
    for down in [true,false]:
        var event=InputEventKey.new()
        event.scancode=key;event.pressed=down
        Input.parse_input_event(event)
func focus_visible(control):
    if not is_instance_valid(control) or not control.has_focus() or not control.is_visible_in_tree():return false
    var outline=control.get_stylebox("focus")
    return outline!=null and not outline is StyleBoxEmpty and get_root().get_visible_rect().encloses(control.get_global_rect())
var trace_focus=false
func reach(start,target):
    var visited=[start]
    var pending=[start]
    while not pending.empty():
        var current=pending.pop_front()
        for key in [KEY_LEFT,KEY_RIGHT,KEY_UP,KEY_DOWN]:
            current.grab_focus()
            tap(key)
            Input.flush_buffered_events()
            var next=current.get_focus_owner()
            if trace_focus:
                print("FOCUS_TRACE key=",key," current=",current.text if current is Button else current.get_class()," next=",next.text if next is Button else next.get_class() if next else "null")
            if next==target:return true
            if next!=null and not visited.has(next):
                visited.append(next)
                pending.append(next)
    return false
var ui_ref=null
func navigate(start,target):
    return reach(start,target)
func _init():
    create_timer(15).connect("timeout",self,"deadline")
    call_deferred("run")
func deadline():
    printerr("FAIL modal focus fixture timed out")
    quit(1)
func run():
    var app=load("res://Main.tscn").instance()
    get_root().add_child(app)
    yield(create_timer(.3),"timeout")
    var ui=app.music_ui
    ui_ref=ui
    ui._open_library()
    yield(create_timer(.1),"timeout")
    ck(ui.ma_drawer.is_set_as_toplevel(),"Library is an actual top-level modal")
    ui.library_button.connect("pressed",self,"background_pressed")
    for pressed in [true,false]:
        var click=InputEventMouseButton.new()
        click.position=ui.library_button.get_global_rect().get_center()
        click.button_index=BUTTON_LEFT
        click.pressed=pressed
        Input.parse_input_event(click)
        yield(create_timer(.02),"timeout")
    ck(background_presses==0,"Pointer cannot click controls behind the drawer")
    var panel=app.ma_panel
    panel.list.add_item("Fictional test track")
    panel.list.select(0)
    panel.play_button.disabled=false
    panel.list.grab_focus()
    direction(app,"ui_right")
    ck(panel.play_button.has_focus(),"Right from library list reaches Play inside the drawer")
    ck(not app.offline_music.is_playing(),"Moving focus does not start music")
    for action in ["ui_left","ui_up","ui_right","ui_down"]:
        for i in range(12):
            direction(app,action)
            var focus=ui.root.get_focus_owner()
            ck(focus!=null and ui.ma_drawer.is_a_parent_of(focus),"Library focus stays inside: "+action+str(i))
    ui.library_button.grab_focus()
    ck(ui.ma_drawer.is_a_parent_of(ui.root.get_focus_owner()),"Background cannot take focus while library is open")
    panel._close()
    ck(not ui.ma_drawer.visible and ui.library_button.has_focus(),"Close restores library opener")
    ui._open_offline_collection()
    yield(create_timer(.1),"timeout")
    app.offline_music.playlists.set_availability([true,true,true,true])
    ui._refresh_offline_collection()
    yield(create_timer(.05),"timeout")
    ui._cue_offline_0()
    ck(ui.offline_play_button.has_focus(),"Choosing an offline track highlights Play selected")
    ck(not app.offline_music.is_playing(),"Choosing an offline track stays silent")
    for action in ["ui_left","ui_right","ui_up","ui_down"]:
        for i in range(8):
            direction(app,action)
            ck(ui.offline_drawer.is_a_parent_of(ui.root.get_focus_owner()),"Offline drawer traps "+action+str(i))
    ui._close_offline_collection()
    ck(ui.offline_button.has_focus(),"Offline close restores its opener")
    for size in [Vector2(960,1280),Vector2(1280,720)]:
        set_screen_stretch(SceneTree.STRETCH_MODE_DISABLED,SceneTree.STRETCH_ASPECT_IGNORE,Vector2.ZERO)
        OS.window_size=size
        get_root().size=size
        yield(create_timer(.2),"timeout")
        ui._apply_compact_layout()
        yield(create_timer(.2),"timeout")
        for control in [ui.library_button,ui.offline_button,ui.queue_button,ui.settings_button,ui.play_button,ui.avatar_button,ui.forward_button]:
            var box=control.get_global_rect()
            ck(box.position.x>=0 and box.end.x<=size.x+1 and box.position.y>=0 and box.end.y<=size.y+1,"Stage control fits "+str(size)+": "+control.text+" "+str(box))
        var portrait=size.y>size.x
        var hops=[
            [ui.library_button,ui.fullscreen_button if portrait else ui.previous_button],
            [ui.settings_button,ui.tv_pause_button if portrait else ui.stop_button]
        ]
        for hop in hops:
            hop[0].grab_focus()
            tap(KEY_DOWN)
            Input.flush_buffered_events()
            ck(hop[1].has_focus(),"Down follows the visible column from "+hop[0].text+" "+str(size))
    for large in [false,true]:
        app._set_large_text(large)
        yield(create_timer(.1),"timeout")
        var mode=" (large text)" if large else " (normal text)"
        # Close any library catalog left open by earlier drawer checks so the
        # BFS only traverses stage controls.
        ui._close_library()
        yield(create_timer(.1),"timeout")
        ui._apply_compact_layout()
        # Modal pointer checks earlier in this fixture leave buffered mouse
        # events; flush them before BFS so they cannot reopen the library.
        Input.flush_buffered_events()
        yield(create_timer(.05),"timeout")
        ui._close_library()
        ui.play_button.grab_focus()
        yield(create_timer(.05),"timeout")
        print("STAGE_START large=",large," focus=",ui.root.get_focus_owner().text if ui.root.get_focus_owner() is Button else ui.root.get_focus_owner().get_class() if ui.root.get_focus_owner() else "null"," drawer=",ui.ma_drawer.visible," panel=",app.ma_panel.visible," active=",ui._active_drawer())
        for button in [ui.previous_button,ui.next_button,ui.stop_button,ui.queue_button,ui.settings_button]:
            trace_focus=(button==ui.previous_button and not large)
            var found=navigate(ui.play_button,button)
            ck(found and focus_visible(button),"D-pad reaches visible "+button.text+mode)
            trace_focus=false
        ck(navigate(ui.play_button,ui.queue_button),"D-pad reaches Queue"+mode)
        ui.queue_button.grab_focus()
        tap(KEY_ENTER)
        Input.flush_buffered_events()
        yield(create_timer(.05),"timeout")
        ck(ui.queue_drawer.visible and focus_visible(ui.root.get_focus_owner()),"OK opens Queue with visible focus"+mode)
        if ui.queue_drawer.visible:
            tap(KEY_RIGHT)
            Input.flush_buffered_events()
            yield(create_timer(.05),"timeout")
            ck(ui.queue_drawer.is_a_parent_of(ui.root.get_focus_owner()) and focus_visible(ui.root.get_focus_owner()),"D-pad keeps visible Queue focus"+mode)
            tap(KEY_ESCAPE)
            Input.flush_buffered_events()
            yield(create_timer(.05),"timeout")
            ck(not ui.queue_drawer.visible and focus_visible(ui.queue_button),"Back restores Queue launcher"+mode)
        ck(navigate(ui.play_button,ui.settings_button),"D-pad reaches Settings"+mode)
        ui.settings_button.grab_focus()
        tap(KEY_ENTER)
        Input.flush_buffered_events()
        yield(create_timer(.05),"timeout")
        ck(app.page_scroller.visible and focus_visible(app.app_volume_slider),"OK opens Settings with visible volume focus"+mode)
        if app.page_scroller.visible:
            tap(KEY_DOWN)
            Input.flush_buffered_events()
            yield(create_timer(.05),"timeout")
            ck(app.page_scroller.is_a_parent_of(ui.root.get_focus_owner()) and focus_visible(ui.root.get_focus_owner()),"D-pad keeps visible Settings focus"+mode)
            app._handle_tv_back()
            yield(create_timer(.05),"timeout")
            ck(not app.page_scroller.visible and focus_visible(ui.settings_button),"Back restores Settings launcher"+mode)
    app._stop_all_music()
    print("MODAL_FOCUS_FAILURES=",failures.size())
    quit(0 if failures.empty() else 41)
