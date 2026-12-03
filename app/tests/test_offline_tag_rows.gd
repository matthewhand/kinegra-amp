extends SceneTree
# TV/library regression for issue #15: a tagged import shows artist, album and
# duration in its row and its embedded cover on the stage; an untagged import
# keeps the picker title and can still be selected and played.
var checks = 0
var failures = []
var base = "user://offline_tag_rows_" + str(OS.get_ticks_msec())
const SILENT_MP3 = "SUQzBAAAAAAAI1RTU0UAAAAPAAADTGF2ZjYwLjE2LjEwMAAAAAAAAAAAAAAA//MgxAAAAANIAAAAAExBTUUzLjEwMFVVVVVVVVVVVVVVTEFNRTMuMTAwVVVVVVVVVVVVVf/zIsQnAAADSAAAAABVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVV//MgxE8AAANIAAAAAFVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVf/zIMR2AAADSAAAAABVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVX/8yDEnQAAA0gAAAAAVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVV//MixMQAAANIAAAAAFVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVX/8yDE2AAAA0gAAAAAVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVV"

func ck(ok, label):
    checks += 1
    if not ok: failures.append(label)

func _init():
    create_timer(25.0).connect("timeout", self, "deadline")
    call_deferred("run")

func deadline():
    printerr("FAIL offline tag rows exceeded its deadline")
    quit(1)

func utf8(value): return value.to_utf8()
func be32(value): return PoolByteArray([(value >> 24) & 255, (value >> 16) & 255, (value >> 8) & 255, value & 255])
func synchsafe(value): return PoolByteArray([(value >> 21) & 127, (value >> 14) & 127, (value >> 7) & 127, value & 127])

func id3_frame(id, payload):
    var out = id.to_ascii()
    out.append_array(be32(payload.size()))
    out.append_array(PoolByteArray([0, 0]))
    out.append_array(payload)
    return out

func id3_text(id, value): return id3_frame(id, PoolByteArray([0]) + utf8(value))

func pixel_png():
    var image = Image.new()
    image.create(4, 4, false, Image.FORMAT_RGBA8)
    image.lock()
    image.fill(Color(0.15, 0.55, 0.85))
    image.unlock()
    var path = base + "_art.png"
    if image.save_png(path) != OK: return PoolByteArray()
    var f = File.new()
    if f.open(path, File.READ) != OK: return PoolByteArray()
    var data = f.get_buffer(f.get_len())
    f.close()
    Directory.new().remove(path)
    return data

func mp3_audio():
    var data = Marshalls.base64_to_raw(SILENT_MP3)
    var tag_size = (data[6] << 21) + (data[7] << 14) + (data[8] << 7) + data[9]
    var start = 10 + tag_size
    return data.subarray(start, data.size() - 1) if start < data.size() else data

func tagged_mp3(art):
    var body = PoolByteArray()
    body.append_array(id3_text("TIT2", "Tagged row title"))
    body.append_array(id3_text("TPE1", "Row artist"))
    body.append_array(id3_text("TALB", "Row album"))
    body.append_array(id3_text("TLEN", "215000"))
    var picture = PoolByteArray([0])
    picture.append_array(utf8("image/png"))
    picture.append(0)
    picture.append(3)
    picture.append(0)
    picture.append_array(art)
    body.append_array(id3_frame("APIC", picture))
    var tag = PoolByteArray([73, 68, 51, 3, 0, 0])
    tag.append_array(synchsafe(body.size()))
    tag.append_array(body)
    tag.append_array(mp3_audio())
    return tag

func sha256(data):
    var context = HashingContext.new()
    context.start(HashingContext.HASH_SHA256)
    context.update(data)
    return context.finish().hex_encode()

func add_import(directory, audio, title):
    var digest = sha256(audio)
    var name = "import_" + digest + ".mp3"
    var f = File.new()
    f.open(directory.plus_file(name), File.WRITE)
    f.store_buffer(audio)
    f.close()
    f.open(directory.plus_file(name + ".meta.json"), File.WRITE)
    f.store_string(to_json({"version":1,"file":name,"title":title,"bytes":audio.size(),"sha256":digest}))
    f.close()

func run():
    var scene = load("res://Main.tscn")
    if scene == null:
        ck(false, "main_scene_loads")
        quit(1)
        return
    var app = scene.instance()
    get_root().add_child(app)
    app.set_visuals_enabled(false)
    yield(create_timer(0.2), "timeout")
    var music = app.offline_music
    var ui = app.music_ui
    music.user_library.directory = base
    ck(music.user_library.initialize(), "isolated_catalog")
    var art = pixel_png()
    ck(not art.empty(), "synthetic_cover_png")
    add_import(base, tagged_mp3(art), "Picker display name")
    add_import(base, Marshalls.base64_to_raw(SILENT_MP3), "Untagged picker title")
    ck(music.refresh_user_library() and music.track_count() == 6, "two_imports_adopted")
    var tagged_index = 4
    var untagged_index = 5
    ck(music.get_artist(tagged_index) == "Row artist" and music.get_album(tagged_index) == "Row album", "tag_metadata_exposed")
    ck(abs(music.get_duration(tagged_index) - 215.0) < 0.01, "tag_duration_exposed")
    ck(music.get_artist(untagged_index).empty() and music.get_duration(untagged_index) == 0.0, "untagged_has_no_metadata")

    ui._open_offline_collection()
    yield(create_timer(0.1), "timeout")
    var tagged_row_index = ui._offline_page_indices.find(tagged_index)
    var untagged_row_index = ui._offline_page_indices.find(untagged_index)
    ck(tagged_row_index >= 0 and untagged_row_index >= 0 and ui.offline_list.get_item_count() == ui._offline_page_indices.size(), "row_per_import")
    var tagged_row = ui.offline_list.get_item_text(tagged_row_index)
    ck(tagged_row.find("Tagged row title") >= 0 and tagged_row.find("Row artist") >= 0 and tagged_row.find("Row album") >= 0, "row_shows_artist_and_album")
    ck(tagged_row.find("3:35") >= 0, "row_shows_duration")
    var untagged_row = ui.offline_list.get_item_text(untagged_row_index)
    ck(untagged_row == "Untagged picker title", "untagged_row_keeps_picker_title")

    ck(music.select_track(tagged_index), "tagged_track_selects")
    ui._sync_offline_art()
    ck(ui.artwork.texture != null and ui.artwork_caption.text == "COVER", "embedded_cover_on_stage")
    ck(ui.fullscreen_art_caption.text == "COVER" and ui.fullscreen_art.texture == ui.artwork.texture, "embedded_cover_fullscreen")

    ck(music.select_track(untagged_index), "untagged_track_selects")
    ui._sync_offline_art()
    ck(ui.artwork_caption.text == "BRAND ART", "untagged_uses_brand_art")
    ck(music.play() and music.is_playing(), "untagged_track_plays")
    music.stop()
    ck(not music.is_playing(), "playback_stopped_cleanly")

    print("OFFLINE_TAG_ROWS_CHECKS=", checks, " FAILURES=", failures.size())
    for failure in failures: print("FAIL_OFFLINE_TAG_ROWS ", failure)
    quit(0 if failures.empty() else 1)
