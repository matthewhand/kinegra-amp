extends SceneTree
class RuntimeFixture:
    extends Reference
    var active=true
    var buffering=false
    func invalidate_buffer_measurement():pass
class ClientFixture:
    extends Reference
    func status():return {"paired":true,"client_id":"own-client","active":true,"generation":1}
class FacadeFixture:
    extends Node
    var client=ClientFixture.new()
    var runtime=RuntimeFixture.new()
    var sink=null
    func stop():runtime.active=false
var failures=[]
var checks=0
func check(ok,label):
    checks+=1
    if not ok:failures.append(label)
    print("OFFLINE_SAVE_"+("PASS_" if ok else "FAIL_")+label)
func _init():call_deferred("run")
func run():
    AudioServer.set_bus_mute(0,true)
    var app=load("res://scripts/Main.gd").new();get_root().add_child(app)
    yield(create_timer(.1),"timeout")
    app.set_process(false);app.music_ui.set_process(false)
    var panel=app.ma_panel
    for timer in [app.tv_queue_timer,app.tv_reconnect_timer,app.tv_audio_wait_timer,panel.sendspin_refresh_timer]:
        if timer!=null:timer.stop()
    panel.library_disconnected=false
    panel.endpoint_edit.text=OS.get_environment("OFFLINE_MA_URL")
    panel.lan_trust.pressed=true
    panel.catalog.configure(panel.endpoint_edit.text,"synthetic-library-token",[],true)
    panel.library_disconnected=false
    app._on_library_credentials_authorized(panel.catalog.token,panel.endpoint_edit.text)
    var facade=FacadeFixture.new();app.add_child(facade);app.sendspin_facade=facade
    panel.sendspin_paired=true;panel.sendspin_player_id="own-client"
    app.music_ui.set_playback_context("ma")
    var saver=app.offline_save
    var mode=OS.get_environment("OFFLINE_MODE")
    var source_key="synthetic-rotated-key-1234567890123456" if mode=="auth-403-resume" else "synthetic-source-key-1234567890123456"
    check(not saver.configure("http://public.invalid","synthetic-source-key-1234567890123456"),"nonprivate_source_rejected")
    check(saver.configure(OS.get_environment("OFFLINE_SOURCE_URL"),source_key) and saver.configured(),"explicit_source_saved")
    if mode=="auth-403-resume":
        check(saver.has_pending() and saver.copied==1 and saver.failed==0 and saver.saved_indices.size()==1,"auth_restart_restores_completed_prefix_and_pending_copy")
        check(saver._length(saver._part_path())==saver.SEGMENT_BYTES,"auth_restart_keeps_completed_download_range")
    if mode=="resume-finish":
        check(saver.has_pending() and saver.copied==1 and saver.saved_indices.size()==1,"restart_restores_completed_prefix_and_pending_copy")
        check(saver._length(saver._part_path())==saver.SEGMENT_BYTES,"restart_keeps_completed_download_range")
        check(saver.configure("http://127.0.0.1:1","synthetic-source-key-1234567890123456") and not saver.begin(),"resume_rejects_changed_file_source")
        check(saver.configure(OS.get_environment("OFFLINE_SOURCE_URL"),"synthetic-source-key-1234567890123456"),"restore_original_source")
        app.sendspin_facade=null
    if mode=="legacy-journal":
        var legacy={"version":1,"binding":saver._binding(panel.endpoint_edit.text,OS.get_environment("OFFLINE_SOURCE_URL")),
            "entries":[{"queue_item_id":"skipped","name":"Unavailable","media":{}},{"queue_item_id":"old","name":"Legacy pending track","media":{"provider":"library","item_id":"0"}}],
            "outcomes":["skipped",""],"download_hash":""}
        check(saver._write_checkpoint_file(saver.checkpoint_path,legacy,saver.MAX_SNAPSHOT_BYTES),"legacy_fixture_written")
        saver._restore_checkpoint()
        check(saver.has_pending(),"prior_version_checkpoint_restored")
    check((saver.begin(2) if mode in ["slice","stalled-pause"] else saver.begin()),"explicit_save_begins")
    print("SAVE_MESSAGE=",saver.message)
    check(not saver.begin(),"second_save_does_not_overlap")
    var deadline=OS.get_ticks_msec()+25000
    var played_during_copy=false
    var paused_during_stall=false
    while saver.active and OS.get_ticks_msec()<deadline:
        if OS.get_environment("OFFLINE_MODE")=="during" and saver.copied>=2 and not played_during_copy:
            check(saver.play_saved(),"completed_prefix_can_play_while_copying")
            played_during_copy=true
        if mode in ["cancel","large"] and saver.copied>=1:saver.cancel()
        if mode=="resume-start" and saver.copied==1 and saver._length(saver._part_path())==saver.SEGMENT_BYTES:
            saver.cancel()
        if mode=="stalled-pause" and not paused_during_stall and File.new().file_exists(OS.get_environment("OFFLINE_STALL_MARKER")):
            paused_during_stall=true
            check(saver.request!=null and saver.copied==1,"pause_targets_an_inflight_range")
            var started=OS.get_ticks_msec()
            saver.cancel()
            var elapsed=OS.get_ticks_msec()-started
            print("OFFLINE_PAUSE_MS=",elapsed)
            check(elapsed<300 and saver.state=="paused" and saver.has_pending() and saver.request==null,"pause_does_not_wait_for_stalled_response")
            check(saver._length(saver._part_path())==saver.SEGMENT_BYTES and not File.new().file_exists(saver._part_path()+".segment"),"pause_keeps_only_the_completed_range")
            check(saver.begin(),"can_resume_immediately_after_stalled_request")
        yield(create_timer(.025),"timeout")
    check(not saver.active,"operation_completes_within_bound")
    if mode.begins_with("auth-"):
        if mode!="auth-403-resume":
            check(saver.state=="paused" and saver.has_pending() and saver.copied==1 and saver.failed==0 and saver.skipped==0,"auth_denial_pauses_without_failing_occurrence")
            check(saver.message.begins_with("File-source access denied.") and saver.request==null and saver.retry_timer.is_stopped(),"auth_denial_clears_request_without_scheduling_retry")
            check(saver._length(saver._part_path())==saver.SEGMENT_BYTES and not File.new().file_exists(saver._part_path()+".segment"),"auth_denial_preserves_only_completed_range")
            var store=app.offline_music.user_library
            check(store.slots.size()==1 and store.available(0) and File.new().get_sha256(store.directory.plus_file(store.slots[0].file))==store.slots[0].sha256,"auth_denial_preserves_completed_verified_file")
            var prefix_hash=File.new().get_sha256(saver._part_path())
            var prior_outcomes=saver.outcomes.duplicate()
            var prior_binding=saver.checkpoint_binding
            yield(create_timer(2.2),"timeout")
            check(not saver.active and saver.state=="paused" and saver.request==null and saver.retry_timer.is_stopped() and saver.outcomes==prior_outcomes and File.new().get_sha256(saver._part_path())==prefix_hash,"auth_denial_waits_for_explicit_resume")
            if mode=="auth-401":
                check(saver.configure(OS.get_environment("OFFLINE_SOURCE_URL"),"synthetic-rotated-key-1234567890123456") and saver.checkpoint_binding==prior_binding,"auth_key_rotation_keeps_source_binding")
                check(saver.begin(),"auth_explicit_resume_after_key_rotation")
                deadline=OS.get_ticks_msec()+15000
                while saver.active and OS.get_ticks_msec()<deadline:yield(create_timer(.025),"timeout")
        if mode!="auth-403":
            check(not saver.active and saver.state=="complete" and saver.copied==4 and saver.failed==0 and saver.skipped==0 and not saver.has_pending(),"auth_resume_finishes_all_original_occurrences")
            check(saver.saved_indices.size()==4 and saver.saved_indices[0]==saver.saved_indices[2] and saver.saved_indices[1]==saver.saved_indices[3] and saver.saved_indices[0]!=saver.saved_indices[1],"auth_resume_preserves_duplicate_order")
            var store=app.offline_music.user_library
            var verified=store.slots.size()==2
            for record in store.slots:
                var target=store.directory.plus_file(record.file)
                var saved_receipt=store._json(target+".meta.json",store.MAX_RECEIPT_BYTES)
                verified=verified and File.new().get_sha256(target)==record.sha256 and typeof(saved_receipt)==TYPE_DICTIONARY and saved_receipt.get("sha256")==record.sha256
            check(verified,"auth_resume_keeps_two_verified_files_and_receipts")
            var saved=saver.queue_store.read(saver.saved_queue_path)
            check(saved.ok and saved.items==saver.saved_indices,"auth_resume_persists_complete_occurrence_order")
            check(not File.new().file_exists(saver._part_path()) and not File.new().file_exists(saver._part_path()+".segment"),"auth_resume_clears_temporary_downloads")
    elif mode=="large":
        check(saver.state=="paused" and saver.source_count==1537 and saver.entries.size()==1537 and saver.copied==1,"captures_queue_over_previous_limit")
        var store=app.offline_music.user_library
        var snapshot=store._json(saver.checkpoint_path,saver.MAX_SNAPSHOT_BYTES)
        var progress=store._json(saver.checkpoint_path+".progress",saver.MAX_PROGRESS_BYTES)
        check(snapshot.version==2 and snapshot.entries.size()==1537 and not snapshot.has("outcomes") and progress.id==snapshot.id and progress.outcomes.size()==1537,"large_snapshot_and_progress_separate")
    elif mode=="slice":
        check(saver.state=="complete" and saver.source_count==9001 and saver.entries.size()==2 and saver.copied==2 and not saver.has_pending(),"copies_selected_prefix_of_large_finished_queue")
        check(app.offline_music.user_library.slots.size()==2 and saver.saved_indices.size()==2,"prefix_keeps_exact_requested_count")
    elif mode=="stalled-pause":
        check(paused_during_stall and saver.state=="complete" and saver.copied==2 and not saver.has_pending(),"stalled_copy_resumes_without_missing_tracks")
        check(app.offline_music.user_library.slots.size()==2 and saver.saved_indices.size()==2,"stalled_copy_keeps_one_file_per_track")
    elif mode=="legacy-journal":
        check(saver.state=="complete" and saver.copied==1 and saver.skipped==1 and not saver.has_pending(),"prior_version_checkpoint_finishes")
        saver._restore_checkpoint()
        check(saver.outcomes[0]=="skipped" and saver.saved_positions==[1] and not saver.has_pending(),"rewritten_legacy_checkpoint_preserves_skip_and_order")
    elif mode in ["cancel","resume-start"]:
        check(saver.state=="paused" and saver.has_pending() and saver.copied>=1,"pause_keeps_completed_files_and_checkpoint")
        if mode=="resume-start":
            check(saver._length(saver._part_path())==saver.SEGMENT_BYTES,"pause_keeps_completed_download_range")
        else:
            check(saver.discard() and not saver.has_pending() and not saver.saved_indices.empty(),"discard_keeps_completed_files")
    elif mode=="corrupt":
        check(saver.failure_reason(0)==saver.FAILURE_MESSAGES.verify and saver.failure_reason(1)==saver.FAILURE_MESSAGES.verify,"corrupt_files_explain_failed_verification")
        check(saver.copied==0 and saver.failed==2 and saver.state=="error" and saver.has_pending() and app.offline_music.user_library.slots.empty(),"corrupt_audio_never_enters_library")
    elif mode=="missing-metadata":
        check(saver.state=="complete" and saver.copied==31 and saver.skipped==4 and saver.failed==0 and not saver.has_pending(),"missing_metadata_skips_only_affected_entries")
        var saved_positions=[]
        for index in range(34):
            if not index in [1,31,32]:saved_positions.append(index)
        check(saver.saved_positions==saved_positions and app.offline_music.user_library.slots.size()==2,"copies_keep_original_order_across_page_boundary")
        saver._restore_checkpoint()
        check(saver.state=="complete" and saver.skipped==4 and saver.saved_positions==saved_positions,"checkpoint_restores_skipped_entries_and_saved_order")
    elif mode=="failed-pair":
        var ui=app.music_ui
        check(saver.failed==2 and saver.saved_positions==[0,2,4],"two_failures_preserve_successful_occurrences")
        saver.failure_reasons.clear()
        saver._restore_checkpoint()
        check(saver.failure_reason(1)==saver.FAILURE_MESSAGES.track and saver.failure_reason(3)==saver.FAILURE_MESSAGES.track,"failure_reasons_recovered_from_disk")
        var progress_path=saver.checkpoint_path+".progress"
        var progress=app.offline_music.user_library._json(progress_path,saver.MAX_PROGRESS_BYTES)
        var evidence=progress.duplicate(true)
        progress.erase("failure_reasons")
        saver._write_checkpoint_file(progress_path,progress,saver.MAX_PROGRESS_BYTES)
        saver._restore_checkpoint()
        check(saver.can_retry_track(3) and saver.failure_reason(3)=="The earlier copy did not finish.","old_checkpoint_failures_stay_retryable")
        progress.failure_reasons={"1":"unrecognized test reply","3":{}}
        saver._write_checkpoint_file(progress_path,progress,saver.MAX_PROGRESS_BYTES)
        saver._restore_checkpoint()
        check(saver.failure_reasons.empty() and saver.failed==2,"untrusted_failure_text_never_displayed")
        saver._write_checkpoint_file(progress_path,evidence,saver.MAX_PROGRESS_BYTES)
        saver._restore_checkpoint()
        ui._open_queue()
        check(ui.queue_failures_button.visible,"failed_tracks_has_queue_entry_point")
        ui.queue_failures_button.emit_signal("pressed")
        check(ui.copy_failures_dialog.visible and ui.copy_failures_list.get_item_count()==2,"review_shows_only_failed_tracks")
        check(ui.copy_failures_list.get_item_text(1)=="4. Fictional 3" and ui.copy_failure_detail.text==saver.FAILURE_MESSAGES.track,"review_identifies_occurrence_and_reason")
        ui._queue_focus_after_read=true
        ui.show_tv_queue_items(["Synthetic upcoming title"],true,"")
        check(ui.copy_failures_list.has_focus(),"late_queue_reply_keeps_focus_in_failed_tracks")
        ui.handle_topmost_back()
        check(not ui.copy_failures_dialog.visible and ui.queue_drawer.visible,"back_returns_to_queue_without_leaving_app")
        ui.queue_failures_button.emit_signal("pressed")
        ui.copy_failures_list.select(1)
        ui.copy_failures_list.emit_signal("item_selected",1)
        ui.copy_failure_retry.emit_signal("pressed")
        check(saver.active and not ui.copy_failures_dialog.visible,"retry_button_starts_selected_copy")
        deadline=OS.get_ticks_msec()+15000
        while saver.active and OS.get_ticks_msec()<deadline:yield(create_timer(.025),"timeout")
        check(saver.failed==1 and saver.saved_positions==[0,2,3,4] and saver.failure_reasons.keys()==["1"],"selected_retry_leaves_other_failure_untouched")
        ui.queue_failures_button.emit_signal("pressed")
        check(ui.copy_failures_list.get_item_text(0)=="2. Fictional 1","remaining_failure_identified")
        ui._close_queue()
        check(not ui.copy_failures_dialog.visible,"leaving_queue_also_closes_its_failure_details")
        ui._open_queue()
        ui.queue_failures_button.emit_signal("pressed")
        ui.copy_failures_list.emit_signal("item_activated",0)
        deadline=OS.get_ticks_msec()+15000
        while saver.active and OS.get_ticks_msec()<deadline:yield(create_timer(.025),"timeout")
        check(saver.saved_positions==[0,1,2,3,4] and saver.state=="complete" and not ui.queue_failures_button.visible,"row_activation_finishes_in_original_order")
        check(app.offline_music.user_library.slots.size()==2 and saver.saved_indices==[4,5,4,5,4],"selective_retry_reuses_files_by_digest")
        ui._close_queue()
    elif mode=="failed-one":
        check(saver.state=="partial" and saver.copied==33 and saver.failed==1 and saver.has_pending(),"exhausted_track_does_not_block_remaining_tracks")
        check(saver.begin(),"retry_failed_track_from_saved_snapshot")
        deadline=OS.get_ticks_msec()+15000
        while saver.active and OS.get_ticks_msec()<deadline:yield(create_timer(.025),"timeout")
        check(saver.state=="complete" and saver.copied==34 and saver.failed==0 and not saver.has_pending(),"retry_fills_failed_entry_without_duplicates")
        check(saver.saved_indices[0]==saver.saved_indices[2] and saver.saved_indices[1]!=saver.saved_indices[0],"retried_track_keeps_original_queue_order")
        check(app.offline_music.user_library.slots.size()==2,"retry_keeps_one_file_per_digest")
    else:
        check(saver.state=="complete" and saver.copied==34 and saver.skipped==1 and saver.failed==0 and not saver.has_pending(),"paged_queue_copied_without_provider_downloads")
        check(saver.saved_indices.size()==34 and saver.saved_indices[0]==saver.saved_indices[2],"snapshot_order_and_duplicates_preserved")
        var stored=saver.queue_store.read(saver.saved_queue_path)
        check(stored.ok and stored.items==saver.saved_indices,"saved_snapshot_order_persists_to_disk")
        check(app.offline_music.user_library.slots.size()==2,"identical_audio_reuses_verified_offline_file")
        if mode=="resume-finish":
            check(app.offline_music.user_library.slots.size()==2 and saver.saved_indices.size()==34,"resumed_batch_has_no_duplicate_files_or_queue_rows")
        check(saver.play_saved() and app.offline_music.upcoming_queue.size()==33 and app.music_ui.playback_context=="offline","explicit_play_saved_switches_to_full_local_queue")
        if OS.get_environment("OFFLINE_MODE")=="during":check(played_during_copy,"copy_finished_after_switch_to_local_audio")
        app.music_ui._open_queue()
        app.music_ui._queue_next_page()
        check(app.music_ui.queue_local_first==32 and app.music_ui.queue_selected==32 and app.music_ui.queue_items[0].text.find("33")>=0,"large_local_queue_has_visible_second_page")
        app.music_ui._queue_select_index(0)
        app.music_ui._queue_remove()
        check(app.offline_music.upcoming_queue.size()==32,"second_page_remove_targets_absolute_index")
        app.music_ui._queue_previous_page()
        check(app.music_ui.queue_local_first==0,"previous_page_returns_to_start")
        app.music_ui._close_queue()
        check(app.offline_music.player.stream!=null and app.offline_music.player.stream.get_length()>0,"saved_audio_decodes_locally")
        app.offline_music.player.seek(.1)
        check(app.offline_music.player.stream!=null,"local_seek_needs_no_network")
    print("OFFLINE_SAVE_STATE=",saver.state," SAVED=",saver.copied," SKIPPED=",saver.skipped," FAILED=",saver.failed)
    saver.cancel();app._stop_all_music();app.queue_free()
    yield(self,"idle_frame")
    print("OFFLINE_SAVE_CHECKS=",checks," FAILURES=",failures.size())
    quit(0 if failures.empty() else 1)
