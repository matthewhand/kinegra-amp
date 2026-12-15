extends Node
# User-owned offline music; the distribution contains no bundled songs.
# Four unavailable legacy slots preserve imported-track and saved-queue indices.
signal track_changed(title)
signal music_state_changed(playing)
signal local_playback_failed
signal playlist_changed(name)
signal favorite_changed(is_favorite)
signal repeat_changed(mode)
signal shuffle_changed(enabled)
signal library_changed
signal queue_changed
const MAX_QUEUE = preload("res://scripts/QueueStore.gd").MAX_QUEUE
var upcoming_queue = []
var queue_store = preload("res://scripts/QueueStore.gd").new()
var queue_path = "user://methexis_up_next.cfg"
var queue_save_ok = true
var queue_load_blocked = false
const TITLES = ["Legacy track 1", "Legacy track 2", "Legacy track 3", "Legacy track 4"]
const SOURCES = []
var player = null
var android_playback = null
var _native_token = 0
var _token_counter = 0
var _native_state = {}
var _native_deadline = 0
var _native_queue_dirty = false
var _stopping_native_token = 0
var _stopping_native_deadline = 0
var _native_poll = 0.0
var _native_analysis_after = 0
var _native_analysis = {}
var _queue_occurrences = []
var _next_occurrence = 0
var track_index = 0
var sample_store = null
var user_library = preload("res://scripts/UserLibraryStore.gd").new()
var cover_cache = {}
# Guard against delayed AudioStreamPlayer.finished after an explicit Stop or
# focus loss. Only a user-started/unpaused track may auto-advance.
var _advance_on_natural_finish = false
var _pending_play_until_ms = 0
# Reserve a queued item until the backend confirms audio actually started.
var _pending_queue_index = -1
var crossfade_store = preload("res://scripts/CrossfadeStore.gd").new()
var crossfade_policy = preload("res://scripts/CrossfadePolicy.gd").new()
var crossfade_path = "user://methexis_crossfade.cfg"
var crossfade_seconds = 0
var crossfade_save_ok = true
var _fade_base_db = -9.0
var _fade_active = false
var _fade_suppressed = false
# True two-stream overlap: the incoming track plays on its own player while
# the outgoing one drains. Both use the shared Milkdrop bus for volume.
var next_player = null
var _overlap_active = false
var _overlap_index = -1
var _overlap_seconds = 0.0
var _overlap_start_position = 0.0
var _overlap_base_db = 0.0
var _test_fixture_streams = false  # set only by the overlap host fixture
var _boundary_in = false
const BASE_VOLUME_DB = -9.0
var playlists = preload("res://scripts/LocalPlaylists.gd").new()
var playlist_store = preload("res://scripts/PlaylistStore.gd").new()
var playlist_path = "user://methexis_omega_playlists.cfg"
var last_save_ok = true
# A corrupt or unsupported saved file must never be overwritten by casual
# UI edits; the owner can repair/replace that file outside this app.
var preferences_load_blocked = false

func _read_preferences():
    var result = playlist_store.read(playlist_path)
    # Never discard preferences for slots missing from this library.
    if result.ok and result.found and result.state.favorites.size() > track_count():
        result.ok = false
    return result

func restore_preferences():
    # Offline suites opt out explicitly; never read or write real preferences.
    if OS.get_environment("METHEXIS_SOURCE_TEST") == "1" and playlist_path == "user://methexis_omega_playlists.cfg":
        return true
    var result = _read_preferences()
    preferences_load_blocked = not result.ok or (result.found and not playlists.restore(result.state))
    last_save_ok = not preferences_load_blocked
    if preferences_load_blocked or not result.found:
        return last_save_ok
    # A saved collection may exclude the default first track. Move the silent
    # selection to a member before creating/loading the audio player.
    var allowed = playlists.indices()
    # A selected legacy mix may contain only songs absent from this distribution.
    # Keep imports/favorites/repeat/shuffle; do not rewrite the saved file at boot.
    if allowed.empty() and true in playlists.available_tracks:
        playlists.playlist_index = 0
        allowed = playlists.indices()
    if not track_index in allowed and not allowed.empty():
        track_index = allowed[0]
    # Valid legacy states are applied without autoplay; next successful edit writes v4.
    return true

func persist_preferences():
    if OS.get_environment("METHEXIS_SOURCE_TEST") == "1" and playlist_path == "user://methexis_omega_playlists.cfg":
        return true
    if preferences_load_blocked:
        last_save_ok = false
        return false
    # A different process/app version may have changed the file since this
    # player started. Revalidate before replacing it, especially to avoid
    # silently clobbering future-version preferences with older state.
    var disk = _read_preferences()
    if not disk["ok"]:
        preferences_load_blocked = true
        last_save_ok = false
        return false
    last_save_ok = playlist_store.write(playlist_path, playlists.snapshot())
    return last_save_ok


func _ready():
    if OS.get_environment("METHEXIS_SOURCE_TEST") != "1" and SOURCES.size() == 4:
        sample_store = load("res://scripts/BundledSampleStore.gd").new()
        sample_store.initialize(SOURCES)
        playlists.set_availability(sample_store.availability())
    if OS.get_environment("METHEXIS_SOURCE_TEST") != "1": user_library.initialize()
    _refresh_availability()
    restore_preferences()
    restore_queue()
    var available = playlists.indices()
    if not track_index in available and not available.empty():
        track_index = available[0]
    player = AudioStreamPlayer.new()
    player.name = "OfflineMusicPlayer"
    player.bus = "Milkdrop"
    player.volume_db = BASE_VOLUME_DB
    _fade_base_db = BASE_VOLUME_DB
    add_child(player)
    player.connect("finished", self, "_on_finished")
    next_player = AudioStreamPlayer.new()
    next_player.name = "OfflineCrossfadePlayer"
    next_player.bus = "Milkdrop"
    next_player.volume_db = BASE_VOLUME_DB
    add_child(next_player)
    next_player.connect("finished", self, "_on_finished")
    restore_crossfade()
    # No autoplay. Importing or selecting music never starts it.
    _load_track()

# Bounded local-only crossfade preference. Corrupt files stay untouched.
func restore_crossfade():
    if OS.get_environment("METHEXIS_SOURCE_TEST") == "1" and crossfade_path == "user://methexis_crossfade.cfg":
        return true
    var result = crossfade_store.read(crossfade_path)
    crossfade_save_ok = result.ok
    crossfade_seconds = int(result.seconds) if result.ok else 0
    return result.ok

func set_crossfade(seconds):
    if not crossfade_policy.valid_seconds(seconds):
        return false
    if OS.get_environment("METHEXIS_SOURCE_TEST") == "1" and crossfade_path == "user://methexis_crossfade.cfg":
        crossfade_seconds = int(seconds)
        return true
    if not crossfade_save_ok or not crossfade_store.write(crossfade_path, int(seconds)):
        crossfade_save_ok = false
        return false
    crossfade_seconds = int(seconds)
    return true

func cycle_crossfade():
    return set_crossfade(crossfade_policy.next_option(crossfade_seconds))

func _next_fade_index():
    for index in upcoming_queue:
        if available(index):
            return index
    return playlists.step_track(track_index, 1, true)

# Stream for a local index without changing the selected track. Test mode uses
# the generated fixture tones so host overlap regressions need no import.
func _stream_for(index):
    if not available(index) or _uses_android_file(index):
        return null
    if _test_fixture_streams and index < 4:
        var fixture = load("res://assets/music/track_%02d.ogg" % (index + 1))
        return fixture.duplicate() if fixture != null else null
    if index >= 4:
        return user_library.load_track(index - 4)
    if sample_store != null:
        return sample_store.load_track(index)
    if index < SOURCES.size():
        var original = load(SOURCES[index])
        return original.duplicate() if original != null else null
    return null

func _cancel_overlap():
    if next_player != null:
        next_player.stop()
        next_player.stream = null
    if _overlap_active and player != null:
        player.volume_db = _overlap_base_db
    _overlap_active = false
    _overlap_index = -1
    _overlap_seconds = 0.0

func _promote_overlap():
    if not _overlap_active or next_player == null:
        return
    var older = player
    player = next_player
    next_player = older
    next_player.stop()
    next_player.stream = null
    next_player.volume_db = _overlap_base_db
    player.volume_db = _overlap_base_db
    track_index = _overlap_index
    _overlap_active = false
    _overlap_index = -1
    _overlap_seconds = 0.0
    _boundary_in = false
    _advance_on_natural_finish = true
    emit_signal("track_changed", current_title())

# Combined gain for the local player at a position. Last tracks and manual
# seeks stay at unity; equal-power fade-in/out applies at audible boundaries.
func crossfade_gain(position, duration, has_next):
    var span = crossfade_seconds
    if not crossfade_policy.valid_seconds(span) or int(span) <= 0:
        return 1.0
    if not has_next or _fade_suppressed:
        return 1.0
    var seconds = float(span)
    if not typeof(duration) in [TYPE_INT, TYPE_REAL] or is_nan(float(duration)) or duration < seconds * 2.0:
        return 1.0
    var fading_out = float(position) + seconds >= float(duration)
    return crossfade_policy.boundary_gain(float(position), seconds, float(duration), fading_out)

func _finish_boundary_fade():
    _boundary_in = false
    if _fade_active:
        player.volume_db = _fade_base_db
        _fade_active = false

func _apply_local_fade():
    if player == null or player.stream == null or next_player == null:
        return
    var seconds = float(crossfade_seconds)
    if _overlap_active:
        if not player.playing or not next_player.playing:
            if player.stream_paused or next_player.stream_paused:
                return
            _promote_overlap()
            return
        var elapsed = player.get_playback_position() - _overlap_start_position
        var mix = crossfade_policy.gains(elapsed / _overlap_seconds)
        player.volume_db = clamp(_overlap_base_db + linear2db(max(mix.out_gain, 0.0001)), -80.0, 0.0)
        next_player.volume_db = clamp(_overlap_base_db + linear2db(max(mix.in_gain, 0.0001)), -80.0, 0.0)
        if elapsed >= _overlap_seconds:
            _promote_overlap()
        return
    if not player.playing or player.stream_paused or _fade_suppressed:
        return
    var duration = duration_seconds()
    if seconds <= 0.0 or duration < seconds * 2.0:
        _finish_boundary_fade()
        return
    var position = progress_seconds()
    if _boundary_in:
        if position < seconds:
            var gain = crossfade_policy.boundary_gain(position, seconds, duration, false)
            _fade_active = true
            player.volume_db = clamp(_fade_base_db + linear2db(max(gain, 0.0001)), -80.0, 0.0)
            return
        _finish_boundary_fade()
    if position + seconds < duration:
        return
    var next = _next_fade_index()
    if next < 0 or next == track_index:
        return
    var stream = _stream_for(next)
    if stream == null or stream.get_length() < seconds * 2.0:
        return
    _overlap_base_db = player.volume_db
    next_player.stream = stream
    next_player.stream.loop = false
    next_player.volume_db = clamp(_overlap_base_db + linear2db(0.0001), -80.0, 0.0)
    next_player.play()
    _overlap_active = true
    _overlap_index = next
    _overlap_seconds = seconds
    _overlap_start_position = position

func _load_track():
    if player == null:
        return
    _advance_on_natural_finish = false
    _pending_play_until_ms = 0
    _pending_queue_index = -1
    _cancel_overlap()
    if _fade_active:
        player.volume_db = _fade_base_db
    _fade_suppressed = false
    _fade_active = false
    # Imported Ogg resources loop by default. Never mutate the shared asset.
    # Completion and shuffle/repeat are controlled by this player instead.
    player.stream = null
    player.stream = _stream_for(track_index)
    if player.stream != null:
        player.stream.loop = false

func track_count():
    return 4 + user_library.slots.size()

func get_title(index):
    if typeof(index) != TYPE_INT or index < 0 or index >= track_count(): return "Unavailable track"
    return TITLES[index] if index < 4 else user_library.slots[index - 4].title

func get_artist(index):
    if typeof(index) != TYPE_INT or index < 4 or index >= track_count(): return ""
    var slot = index - 4
    user_library.ensure_tags(slot)
    return user_library.slots[slot].artist

func get_album(index):
    if typeof(index) != TYPE_INT or index < 4 or index >= track_count(): return ""
    var slot = index - 4
    user_library.ensure_tags(slot)
    return user_library.slots[slot].album

func get_duration(index):
    if typeof(index) != TYPE_INT or index < 4 or index >= track_count(): return 0.0
    var slot = index - 4
    user_library.ensure_tags(slot)
    return float(user_library.slots[slot].duration)

func _clock(seconds):
    var total = int(round(seconds))
    return "%d:%02d" % [int(total / 60), total % 60]

# Secondary line for a library row: "Artist · Album · 3:45", with absent
# fields simply omitted so untagged imports still read as a clean filename row.
func track_description(index):
    var parts = PoolStringArray()
    var artist = get_artist(index)
    var album = get_album(index)
    if not artist.empty() and not album.empty(): parts.append(artist + " · " + album)
    elif not artist.empty(): parts.append(artist)
    elif not album.empty(): parts.append(album)
    var duration = get_duration(index)
    if duration > 0.5: parts.append(_clock(duration))
    return parts.join("  ·  ")

func row_text(index):
    var description = track_description(index)
    return get_title(index) + ("   " + description if not description.empty() else "")

# Returns a texture only when the tag reader stored real embedded artwork.
# Callers keep their existing bundled/brand fallback when this returns null.
func cover_texture(index):
    if typeof(index) != TYPE_INT or index < 4 or index >= track_count(): return null
    var slot = index - 4
    user_library.ensure_tags(slot)
    var digest = user_library.slots[slot].cover
    if digest.empty(): return null
    if cover_cache.has(digest): return cover_cache[digest]
    var data = user_library.cover_bytes(slot)
    if data.empty(): return null
    var image = Image.new()
    var loaded = image.load_jpg_from_buffer(data) if user_library.slots[slot].cover_mime != "image/png" else image.load_png_from_buffer(data)
    if loaded != OK:
        if user_library.slots[slot].cover_mime == "image/png": return null
        loaded = image.load_png_from_buffer(data)
    if loaded != OK: return null
    var texture = ImageTexture.new()
    texture.create_from_image(image, Texture.FLAG_MIPMAPS)
    if cover_cache.size() >= 8: cover_cache.clear()
    cover_cache[digest] = texture
    return texture

func available(index):
    return typeof(index) == TYPE_INT and index >= 0 and index < playlists.available_tracks.size() and playlists.available_tracks[index]

func _refresh_availability():
    var values = sample_store.availability() if sample_store != null else ([true,true,true,true] if OS.get_environment("METHEXIS_SOURCE_TEST") == "1" else ([true,true,true,true] if SOURCES.size() == 4 else [false,false,false,false]))
    values.append_array(user_library.availability())
    playlists.set_availability(values)

func refresh_user_library():
    var result = user_library.refresh()
    _refresh_availability()
    _update_native_queue()
    emit_signal("library_changed")
    return result

func adopt_verified_queue_copy(record):
    var index=user_library.adopt_verified_copy(record)
    if index<0:return -1
    var track=4+index
    var values=playlists.available_tracks.duplicate()
    while values.size()<track_count():values.append(false)
    values[track]=true
    playlists.set_availability(values)
    emit_signal("library_changed")
    return index

func remove_library_track(index):
    if typeof(index) != TYPE_INT or index < 0 or index >= track_count(): return false
    var ok = sample_store != null and sample_store.remove_track(index) if index < 4 else user_library.remove_track(index - 4)
    if not ok: return false
    if index == track_index:
        stop()
        _refresh_availability()
        var remaining = playlists.indices()
        if not remaining.empty(): track_index = remaining[0]
        _load_track()
    else:
        _refresh_availability()
    _update_native_queue()
    emit_signal("library_changed")
    return true

func remove_bundled_track(index):
    return remove_library_track(index) if typeof(index) == TYPE_INT and index >= 0 and index < 4 else false

func restore_bundled_tracks():
    if sample_store == null: return false
    var restored = sample_store.restore(SOURCES)
    _refresh_availability()
    if player != null and player.stream == null and available(track_index): _load_track()
    emit_signal("library_changed")
    return restored

func has_selected_track():
    return _uses_android_file(track_index) or (player != null and player.stream != null)

func _uses_android_file(index):
    return android_playback != null and index >= 4 and available(index)

func is_android_playback():
    return _native_token != 0

func _queue_entry_id():
    _next_occurrence += 1
    return _next_occurrence

func _sync_occurrences():
    while _queue_occurrences.size() < upcoming_queue.size():
        _queue_occurrences.append(_queue_entry_id())

func _plan(selected_occurrence = 0):
    _sync_occurrences()
    var files = []
    for index in range(4, track_count()):
        if available(index): files.append([index,user_library.slots[index - 4].file])
    var queue = []
    for at in range(upcoming_queue.size()):
        if _uses_android_file(upcoming_queue[at]):
            queue.append([_queue_occurrences[at],upcoming_queue[at]])
    var order = []
    for index in playlists.playback_order(track_index):
        if _uses_android_file(index): order.append(index)
    return JSON.print({"token":_native_token,"selected":track_index,"selected_occurrence":selected_occurrence,
        "files":files,"queue":queue,"order":order,"repeat":playlists.repeat_name(),"shuffle":playlists.shuffle_enabled})

func _native_command(command, argument = 0):
    return _native_token != 0 and android_playback.backgroundLocalCommand(_native_token,command,argument) == true

func _update_native_queue():
    if _native_token == 0:return
    _native_queue_dirty = true
    if _native_deadline == 0:
        _native_queue_dirty = android_playback.updateBackgroundLocal(_plan()) != true

func _start_native(occurrence = 0):
    _token_counter += 1
    _native_token = _token_counter
    _native_deadline = OS.get_ticks_msec() + 5000
    _native_queue_dirty = false
    _native_state = {}
    _native_analysis_after = 0
    _native_analysis = {}
    _native_poll = 0.0
    if android_playback.playBackgroundLocal(_plan(occurrence)) != true:
        _native_token = 0
        emit_signal("local_playback_failed")
        return false
    emit_signal("track_changed",current_title())
    return true

func _refresh_native():
    if _native_token == 0: return
    var raw = android_playback.backgroundLocalSnapshot()
    var decoded = JSON.parse(raw) if typeof(raw) == TYPE_STRING and raw.length() <= 120000 else null
    var state = decoded.result if decoded != null and decoded.error == OK and typeof(decoded.result) == TYPE_DICTIONARY else {}
    if state.get("source") != "local" or state.get("token") != _native_token:
        if _native_deadline != 0 and OS.get_ticks_msec() >= _native_deadline:
            stop()
            emit_signal("local_playback_failed")
        return
    _native_deadline = 0
    var previous = is_playing()
    _native_state = state
    _consume_native_queue(state)
    var index = int(state.get("track",-1))
    if index != track_index and _uses_android_file(index):
        track_index = index
        emit_signal("track_changed",current_title())
        emit_signal("favorite_changed",playlists.is_favorite(index))
    var terminal = state.get("state") in ["stopped","error"]
    if terminal: _native_token = 0
    elif _native_queue_dirty: _update_native_queue()
    if previous != is_playing() or terminal:
        emit_signal("music_state_changed",is_playing())
    if state.get("state") == "error": emit_signal("local_playback_failed")

func _consume_native_queue(state):
    var consumed = {}
    for serial in state.get("consumed",[]):
        consumed[int(serial)] = true
    var changed = false
    for at in range(_queue_occurrences.size()-1,-1,-1):
        if consumed.has(_queue_occurrences[at]):
            upcoming_queue.remove(at)
            _queue_occurrences.remove(at)
            changed = true
    if changed:
        _changed_queue()
        if _native_token != 0 and state.get("token") != _native_token: _update_native_queue()

func _refresh_stopping_native():
    if _stopping_native_token == 0: return
    var raw = android_playback.backgroundLocalSnapshot()
    var decoded = JSON.parse(raw) if typeof(raw) == TYPE_STRING and raw.length() <= 120000 else null
    var state = decoded.result if decoded != null and decoded.error == OK and typeof(decoded.result) == TYPE_DICTIONARY else {}
    if state.get("source") == "local" and state.get("token") == _stopping_native_token:
        _consume_native_queue(state)
        if state.get("state") in ["stopped","error"]: _stopping_native_token = 0
    if OS.get_ticks_msec() >= _stopping_native_deadline: _stopping_native_token = 0

func android_analysis_sample(now_ms):
    if not is_android_playback() or not is_playing(): return {}
    var generation = _native_state.get("generation")
    if now_ms >= _native_analysis_after:
        _native_analysis_after = now_ms + 50
        _native_analysis = preload("res://scripts/AndroidPlaybackAnalysis.gd").read(
            android_playback.backgroundPlaybackAnalysis(), generation, now_ms)
    if _native_analysis.get("generation") != generation or now_ms - _native_analysis.get("sample_at",-1000) > 500:
        return {}
    return _native_analysis

func play():
    if _uses_android_file(track_index):
        if is_android_playback(): return _native_command("play")
        return _start_native()
    if player == null or player.stream == null:
        return false
    if _overlap_active and next_player != null and next_player.stream_paused:
        next_player.stream_paused = false
    if player.playing:
        if player.stream_paused:
            player.stream_paused = false
    else:
        player.play()
    _advance_on_natural_finish = is_playing()
    # Immediately after Stop/Play, the audio backend can report playing=false
    # for a frame. Do not permanently disarm real completion in that case.
    _pending_play_until_ms = 0 if _advance_on_natural_finish else OS.get_ticks_msec() + 700
    emit_signal("track_changed", current_title())
    emit_signal("music_state_changed", is_playing())
    return is_playing()

func _process(delta):
    _refresh_stopping_native()
    if _native_token != 0:
        _native_poll -= delta
        if _native_poll <= 0:
            _native_poll = 0.2
            _refresh_native()
        return
    _apply_local_fade()
    if _pending_play_until_ms == 0:
        return
    if is_playing():
        _pending_play_until_ms = 0
        _advance_on_natural_finish = true
        if _pending_queue_index >= 0 and not upcoming_queue.empty() and upcoming_queue[0] == _pending_queue_index:
            _pop_queue()
            _changed_queue()
        _pending_queue_index = -1
        emit_signal("music_state_changed", true)
    elif OS.get_ticks_msec() >= _pending_play_until_ms:
        # An unsuccessful Play request must not arm a later unrelated source.
        _pending_play_until_ms = 0
        _pending_queue_index = -1

func is_playing():
    if is_android_playback(): return _native_state.get("state") == "playing"
    return player != null and player.playing and not player.stream_paused

func toggle():
    if is_android_playback() and is_playing():
        _native_command("pause")
        return false
    if is_playing():
        _advance_on_natural_finish = false
        _pending_play_until_ms = 0
        player.stream_paused = true
        if _overlap_active and next_player != null:
            next_player.stream_paused = true
        emit_signal("music_state_changed", false)
        return false
    return play()

func stop():
    if is_android_playback():
        _refresh_stopping_native()
        if _native_command("stop"):
            _stopping_native_token = _native_token
            _stopping_native_deadline = OS.get_ticks_msec() + 1000
        _native_token = 0
        _native_state = {}
    _advance_on_natural_finish = false
    _pending_play_until_ms = 0
    _pending_queue_index = -1
    _finish_boundary_fade()
    _cancel_overlap()
    if player == null:
        return
    player.stop()
    emit_signal("music_state_changed", false)

func select_track(index):
    if typeof(index) != TYPE_INT or index < 0 or index >= track_count() or player == null:
        return false
    if not available(index):
        return false
    if is_android_playback(): stop()
    _advance_on_natural_finish = false
    player.stop()
    track_index = index
    _load_track()
    emit_signal("favorite_changed", playlists.is_favorite(track_index))
    return play()

# Explicitly cue a local track without starting it. This never
# starts audio and never changes preferences or Music Assistant state.
func cue_track(index):
    if typeof(index) != TYPE_INT or index < 0 or index >= track_count():
        return false
    if not index in playlists.indices() or player == null:
        return false
    stop()
    track_index = index
    _load_track()
    if playlists.shuffle_enabled:
        playlists.set_shuffle(true, track_index)
    emit_signal("track_changed", current_title())
    emit_signal("favorite_changed", playlists.is_favorite(track_index))
    return true

# Queue stores local library indices only, never MA commands.
func restore_queue():
    if OS.get_environment("METHEXIS_SOURCE_TEST")=="1" and queue_path=="user://methexis_up_next.cfg": return true
    var data=queue_store.read(queue_path)
    queue_load_blocked=not data["ok"]
    queue_save_ok=data["ok"]
    if not data["ok"]: return false
    for index in data["items"]:
        if index >= track_count():
            queue_load_blocked = true
            queue_save_ok = false
            return false
    upcoming_queue=data["items"].duplicate()
    _queue_occurrences.clear()
    _sync_occurrences()
    return true

func _save_queue():
    if OS.get_environment("METHEXIS_SOURCE_TEST")=="1" and queue_path=="user://methexis_up_next.cfg": return true
    if queue_load_blocked:
        queue_save_ok=false
        return false
    queue_save_ok=queue_store.write(queue_path,upcoming_queue)
    return queue_save_ok

func _changed_queue():
    _save_queue()
    emit_signal("queue_changed")
func _pop_queue():
    upcoming_queue.pop_front()
    if not _queue_occurrences.empty(): _queue_occurrences.pop_front()

func queue_track(index):
    if typeof(index)!=TYPE_INT or index<0 or index>=track_count() or not available(index) or upcoming_queue.size()>=MAX_QUEUE:
        return false
    _pending_queue_index = -1 # An edit invalidates a pending reservation.
    _sync_occurrences()
    upcoming_queue.append(index)
    _queue_occurrences.append(_queue_entry_id())
    _changed_queue()
    _update_native_queue()
    return true

func replace_queue(items):
    if queue_load_blocked or not queue_store.valid(items,track_count()):return false
    for index in items:
        if not available(index):return false
    if not queue_store.write(queue_path,items):
        queue_save_ok=false
        return false
    upcoming_queue=items.duplicate()
    _queue_occurrences.clear()
    _sync_occurrences()
    _update_native_queue()
    _pending_queue_index=-1
    queue_save_ok=true
    emit_signal("queue_changed")
    return true

func queue_remove(position):
    if typeof(position)!=TYPE_INT or position<0 or position>=upcoming_queue.size():
        return false
    _pending_queue_index = -1
    _sync_occurrences()
    upcoming_queue.remove(position)
    _queue_occurrences.remove(position)
    _changed_queue()
    _update_native_queue()
    return true

func queue_move(position,direction):
    if typeof(position)!=TYPE_INT or not direction in [-1,1] or position<0 or position>=upcoming_queue.size():
        return false
    var dest=position+direction
    if dest<0 or dest>=upcoming_queue.size():
        return false
    _pending_queue_index = -1
    var item=upcoming_queue[position]
    upcoming_queue[position]=upcoming_queue[dest]
    upcoming_queue[dest]=item
    _sync_occurrences()
    var occurrence = _queue_occurrences[position]
    _queue_occurrences[position] = _queue_occurrences[dest]
    _queue_occurrences[dest] = occurrence
    _changed_queue()
    _update_native_queue()
    return true

func queue_clear():
    _pending_queue_index = -1
    upcoming_queue.clear()
    _queue_occurrences.clear()
    _changed_queue()
    _update_native_queue()

# 0: empty, 1: started or pending, -1: audio failed (keep queued item).
func _play_queued():
    if _pending_queue_index >= 0 and _pending_play_until_ms > 0:
        return 1 # A delayed start is already in flight.
    while not upcoming_queue.empty():
        var index=upcoming_queue[0]
        if not available(index):
            _pop_queue()
            _changed_queue()
            continue
        if _uses_android_file(index):
            _sync_occurrences()
            track_index = index
            _load_track()
            return 1 if _start_native(_queue_occurrences[0]) else -1
        if select_track(index):
            _pop_queue()
            _changed_queue()
            return 1
        if _pending_play_until_ms > 0:
            _pending_queue_index = index
            return 1
        return -1
    return 0

func next_track():
    if is_android_playback(): return _native_command("next")
    var queued=_play_queued()
    if queued!=0:
        return queued>0
    var index = playlists.step_track(track_index, 1)
    return select_track(index) if index >= 0 else false

func previous_track():
    if is_android_playback(): return _native_command("previous")
    var index = playlists.step_track(track_index, -1)
    return select_track(index) if index >= 0 else false

func choose_playlist(index):
    var chosen = playlists.choose_playlist(index, track_index)
    if chosen < 0 or player == null:
        return false
    # Switching collections never starts audio without an explicit Play.
    stop()
    track_index = chosen
    _load_track()
    persist_preferences()
    emit_signal("playlist_changed", playlists.playlist_name())
    emit_signal("track_changed", current_title())
    emit_signal("favorite_changed", playlists.is_favorite(track_index))
    return true

func cycle_playlist():
    var chosen = playlists.cycle_playlist(track_index)
    if chosen < 0:
        return false
    return choose_playlist(playlists.playlist_index)

func toggle_favorite():
    var favorite = playlists.toggle_favorite(track_index)
    # Removing the selected favourite must never leave an empty playable
    # collection or an out-of-list current track. No implicit playback.
    if playlists.playlist_index == 3 and not favorite:
        var allowed = playlists.indices()
        if allowed.empty():
            playlists.choose_playlist(0, track_index)
        elif not track_index in allowed:
            stop()
            track_index = allowed[0]
            _load_track()
            emit_signal("track_changed", current_title())
            emit_signal("favorite_changed", playlists.is_favorite(track_index))
    persist_preferences()
    emit_signal("favorite_changed", playlists.is_favorite(track_index))
    emit_signal("playlist_changed", playlists.playlist_name())
    _update_native_queue()
    return favorite

func toggle_shuffle():
    if not playlists.set_shuffle(not playlists.shuffle_enabled, track_index):
        return false
    persist_preferences()
    _update_native_queue()
    emit_signal("shuffle_changed", playlists.shuffle_enabled)
    return playlists.shuffle_enabled

func cycle_repeat():
    var mode = playlists.cycle_repeat()
    persist_preferences()
    _update_native_queue()
    emit_signal("repeat_changed", mode)
    return mode

func duration_seconds():
    if is_android_playback(): return max(0.0,float(_native_state.get("duration_ms",0))/1000.0)
    if player == null or player.stream == null:
        return 0.0
    return max(0.0, float(player.stream.get_length()))

func progress_seconds():
    if is_android_playback(): return max(0.0,float(_native_state.get("position_ms",0))/1000.0)
    if player == null or not player.playing:
        return 0.0
    return clamp(float(player.get_playback_position()), 0.0, duration_seconds())

func progress_fraction():
    var length = duration_seconds()
    return clamp(progress_seconds() / length, 0.0, 1.0) if length > 0.001 else 0.0

func current_title():
    return get_title(track_index) if available(track_index) else "No local track selected"

func set_volume(value):
    if typeof(value) in [TYPE_INT, TYPE_REAL] and player != null:
        if not is_nan(float(value)) and not is_inf(float(value)):
            var db=clamp(float(value), -60.0, 0.0)
            # All app-owned playback routes share this bus, including the
            # Sendspin player created later. Keep per-player gain neutral so
            # offline playback is attenuated exactly once.
            var bus=AudioServer.get_bus_index("Milkdrop")
            if bus>=0:
                AudioServer.set_bus_volume_db(bus,db)
                player.volume_db=0.0
                if next_player != null: next_player.volume_db=0.0
            else:
                player.volume_db=db
                if next_player != null: next_player.volume_db=db
            if _overlap_active: _overlap_base_db=player.volume_db
            if _boundary_in: _fade_base_db=player.volume_db

func _on_finished():
    if _overlap_active:
        # The overlap owns the boundary; promote the incoming stream rather
        # than starting a separate next track here.
        if player == null or not player.playing:
            _promote_overlap()
        return
    # Some audio backends surface finished after stop. Never interpret that
    # late event as a natural end-of-track and start new audio.
    if not _advance_on_natural_finish or player == null or player.playing:
        return
    _advance_on_natural_finish = false
    _fade_base_db = player.volume_db
    _boundary_in = true
    if _play_queued()!=0:
        return
    var upcoming = playlists.step_track(track_index, 1, true)
    if upcoming < 0:
        _boundary_in = false
        stop()
        return
    select_track(upcoming)

func suspend_for_background():
    # The Android service owns the current background preference.
    _native_analysis = {}
    _native_analysis_after = 0
    if not is_android_playback(): stop()

func _notification(what):
    if what==MainLoop.NOTIFICATION_APP_PAUSED:
        suspend_for_background()
    elif what==MainLoop.NOTIFICATION_APP_RESUMED:
        _refresh_native()

# Offline position controls are explicitly guarded against autoplay.
func seek_relative(offset_seconds):
    if not typeof(offset_seconds) in [TYPE_INT, TYPE_REAL]:
        return false
    var delta = float(offset_seconds)
    if is_nan(delta) or is_inf(delta):
        return false
    if is_android_playback():
        var length = duration_seconds()
        if length <= 0.5: return false
        return _native_command("seek",int(clamp(progress_seconds()+delta,0.0,length-0.5)*1000.0))
    if player == null or player.stream == null or not player.playing:
        return false
    var duration = duration_seconds()
    if is_nan(duration) or is_inf(duration) or duration <= 0.5:
        return false
    var was_paused = player.stream_paused
    var target = clamp(progress_seconds() + delta, 0.0, duration - 0.5)
    _cancel_overlap()
    player.seek(target)
    player.stream_paused = was_paused
    # A manual seek must not be dressed up as a natural track boundary.
    _fade_suppressed = true
    _finish_boundary_fade()
    return player.playing and player.stream_paused == was_paused
