extends SceneTree
var failures = 0
var checks = 0
var base = "user://test_user_library_" + str(OS.get_ticks_msec())
const Store = preload("res://scripts/UserLibraryStore.gd")
class FailingStore extends "res://scripts/UserLibraryStore.gd":
    func _write_manifest(_records): return false

func check(ok, name):
    checks += 1
    if not ok:
        failures += 1
        print("FAIL_USER_LIBRARY ", name)

func utf8(value): return value.to_utf8()

func put(path, bytes):
    var f = File.new()
    if f.open(path, File.WRITE) != OK: return false
    f.store_buffer(bytes)
    f.close()
    return true

func receipt(store, digest, title="Synthetic song", extension="ogg"):
    var file = "import_" + digest + "." + extension
    var audio = load("res://assets/music/track_01.ogg").data
    if extension == "mp3": audio = Marshalls.base64_to_raw("SUQzBAAAAAAAI1RTU0UAAAAPAAADTGF2ZjYwLjE2LjEwMAAAAAAAAAAAAAAA//MgxAAAAANIAAAAAExBTUUzLjEwMFVVVVVVVVVVVVVVTEFNRTMuMTAwVVVVVVVVVVVVVf/zIsQnAAADSAAAAABVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVV//MgxE8AAANIAAAAAFVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVf/zIMR2AAADSAAAAABVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVX/8yDEnQAAA0gAAAAAVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVV//MixMQAAANIAAAAAFVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVX/8yDE2AAAA0gAAAAAVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVVV")
    put(store.directory.plus_file(file), audio)
    put(store.directory.plus_file(file + ".meta.json"), to_json({"version":1,"file":file,"title":title,"bytes":audio.size(),"sha256":digest}).to_utf8())
    return file

func sha256(data):
    var context = HashingContext.new()
    context.start(HashingContext.HASH_SHA256)
    context.update(data)
    return context.finish().hex_encode()

func be32(value):
    return PoolByteArray([(value >> 24) & 255, (value >> 16) & 255, (value >> 8) & 255, value & 255])

func synchsafe(value):
    return PoolByteArray([(value >> 21) & 127, (value >> 14) & 127, (value >> 7) & 127, value & 127])

func id3_frame(id, payload):
    var out = id.to_ascii()
    out.append_array(be32(payload.size()))
    out.append_array(PoolByteArray([0, 0]))
    out.append_array(payload)
    return out

func id3_text(id, value):
    return id3_frame(id, PoolByteArray([0]) + utf8(value))

func png_pixel():
    var image = Image.new()
    image.create(2, 2, false, Image.FORMAT_RGBA8)
    image.lock()
    image.set_pixel(0, 0, Color(0.2, 0.6, 0.9))
    image.set_pixel(1, 0, Color(0.9, 0.4, 0.1))
    image.set_pixel(0, 1, Color(0.1, 0.9, 0.4))
    image.set_pixel(1, 1, Color(0.7, 0.2, 0.7))
    image.unlock()
    var path = base + "_pixel.png"
    if image.save_png(path) != OK: return PoolByteArray()
    var f = File.new()
    if f.open(path, File.READ) != OK: return PoolByteArray()
    var data = f.get_buffer(f.get_len())
    f.close()
    Directory.new().remove(path)
    return data

# A container-valid MP3: ID3v2.3 text frames followed by one real frame header.
func tagged_mp3(title, artist, album, milliseconds, art):
    var body = PoolByteArray()
    body.append_array(id3_text("TIT2", title))
    body.append_array(id3_text("TPE1", artist))
    body.append_array(id3_text("TALB", album))
    body.append_array(id3_text("TLEN", str(milliseconds)))
    if not art.empty():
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
    tag.append_array(PoolByteArray([255, 251, 144, 192]))
    while tag.size() < body.size() + 10 + 417: tag.append(0)
    return tag

func tagged_receipt(store, audio, title="Picker title"):
    var digest = sha256(audio)
    var file = "import_" + digest + ".mp3"
    put(store.directory.plus_file(file), audio)
    put(store.directory.plus_file(file + ".meta.json"), to_json({"version":1,"file":file,"title":title,"bytes":audio.size(),"sha256":digest}).to_utf8())
    return {"digest":digest,"file":file}

func clean(directory):
    var dir = Directory.new()
    if dir.open(directory) != OK: return
    dir.list_dir_begin(true, true)
    var name = dir.get_next()
    var names = []
    while not name.empty():
        names.append(name)
        name = dir.get_next()
    dir.list_dir_end()
    for item in names: dir.remove(item)
    Directory.new().remove(directory)

func _init():
    call_deferred("run")

func run():
    var store = Store.new()
    store.directory = base
    check(store.initialize() and store.slots.empty(), "empty_initialize")
    var hash_a = "a".repeat(64)
    var hash_b = "b".repeat(64)
    var name_a = receipt(store, hash_a)
    check(store.refresh() and store.slots.size() == 1 and store.available(0), "receipt_adopted")
    check(store.load_track(0) is AudioStreamOGGVorbis, "actual_ogg_decodes")
    check(store.refresh() and store.slots.size() == 1, "duplicate_receipt_no_slot")
    var stable = Store.new()
    stable.directory = base
    check(stable.initialize() and stable.slots[0].sha256 == hash_a, "stable_restart")
    var outside = base + "_outside.ogg"
    put(outside, PoolByteArray([1,2,3,4]))
    put(base.plus_file("bad.meta.json"), to_json({"version":1,"file":"../outside.ogg","title":"bad","bytes":4,"sha256":hash_b}).to_utf8())
    check(store.refresh() and store.slots.size() == 1, "path_traversal_receipt_ignored")
    var failing = FailingStore.new()
    failing.directory = base
    failing.slots = store.slots.duplicate(true)
    check(not failing.remove_track(0) and File.new().file_exists(base.plus_file(name_a)) and File.new().file_exists(base.plus_file(name_a + ".meta.json")), "delete_write_failure_rolls_back_files")
    check(store.remove_track(0) and store.slots.size() == 1 and store.slots[0].deleted and not store.available(0), "tombstone_keeps_slot")
    check(File.new().file_exists(outside), "delete_never_touches_source")
    receipt(store, hash_b, "Second song")
    check(store.refresh() and store.slots.size() == 2 and store.slots[0].deleted and store.slots[1].sha256 == hash_b, "different_content_appends")
    receipt(store, hash_a, "Reimport same song")
    check(store.refresh() and store.slots.size() == 2 and store.available(0) and store.slots[0].sha256 == hash_a, "same_hash_restores_original_slot")
    receipt(store, "c".repeat(64), "Synthetic MP3", "mp3")
    check(store.refresh() and store.load_track(2) is AudioStreamMP3, "actual_mp3_decodes")
    var dir = Directory.new()
    dir.rename(base.plus_file(name_a), base.plus_file(name_a + ".delete"))
    dir.rename(base.plus_file(name_a + ".meta.json"), base.plus_file(name_a + ".meta.json.delete"))
    check(stable.initialize() and stable.available(0), "crash_before_commit_restores_staged_files")
    var removed = stable.slots.duplicate(true)
    removed[0].deleted = true
    stable._write_manifest(removed)
    dir.rename(base.plus_file(name_a), base.plus_file(name_a + ".delete"))
    dir.rename(base.plus_file(name_a + ".meta.json"), base.plus_file(name_a + ".meta.json.delete"))
    check(stable.initialize() and stable.slots[0].deleted and not File.new().file_exists(base.plus_file(name_a + ".delete")), "crash_after_commit_finishes_delete")
    var bad = {"version":9,"slots":[]}
    put(base.plus_file("catalog-v1.json"), to_json(bad).to_utf8())
    check(not stable.initialize() and stable.blocked and not stable.refresh() and not stable.remove_track(0), "future_manifest_fails_closed")
    check(stable._json(base.plus_file("catalog-v1.json"),1000).version == 9, "future_manifest_not_overwritten")
    put(base.plus_file("catalog-v1.json"), to_json({"version":1,"slots":[null]}).to_utf8())
    check(not stable.initialize() and stable.blocked, "corrupt_manifest_fails_closed")
    dir.remove(base.plus_file("catalog-v1.json"))
    dir.remove(base.plus_file("slots-assigned-v1"))
    put(base.plus_file("huge.meta.json"), "x".repeat(4096).to_utf8())
    check(stable.initialize() and stable.slots.size() == 2, "oversize_receipt_ignored")
    var record = stable.slots[0].duplicate()
    record.bytes = Store.MAX_FILE_BYTES + 1
    check(stable._record(record,true).empty(), "oversize_audio_record_rejected")
    record = stable.slots[0].duplicate()
    record.file = "import_" + hash_b + ".flac"
    check(stable._record(record,true).empty(), "unsupported_format_rejected")
    record = stable.slots[0].duplicate()
    record.bytes += 1
    check(not stable._audio_valid(record), "size_mismatch_unavailable")
    check(stable._title("  bad/\\name\n" + "x".repeat(200)).length() == 120, "bounded_sanitized_title")
    var maximum = []
    for i in range(stable.MAX_IMPORTS):
        var digest = ("%064x" % i)
        maximum.append({"sha256":digest,"file":"import_"+digest+".ogg","title":"Synthetic","bytes":4,"deleted":true})
    check(stable._decode({"version":1,"slots":maximum}) != null, "maximum_stable_slots_valid")
    var full = Store.new()
    full.directory = base + "_full"
    full.initialize()
    full._write_manifest(maximum)
    full.slots = maximum.duplicate(true)
    receipt(full,"f".repeat(64))
    check(not full.refresh() and full.slots.size() == stable.MAX_IMPORTS and not full.last_error.empty(),"overflow_not_reported_as_available")
    clean(full.directory)
    maximum.append(maximum[0].duplicate())
    check(stable._decode({"version":1,"slots":maximum}) == null, "slot_limit_enforced")
    check(stable._decode({"version":1,"slots":[record,record]}) == null, "duplicate_hash_manifest_rejected")
    dir.remove(base.plus_file("catalog-v1.json"))
    check(not stable.initialize() and stable.blocked, "missing_assigned_manifest_cannot_reindex")

    # Manifest v2: tags are read once from the app-owned copy, the cover blob is
    # cached by digest, and a restart keeps both without re-reading the audio.
    var tagbase = base + "_tags"
    var tagged = Store.new()
    tagged.directory = tagbase
    check(tagged.initialize(), "tag_store_initialize")
    var art = png_pixel()
    var first = tagged_receipt(tagged, tagged_mp3("Tagged title", "Tag artist", "Tag album", 215000, art))
    check(tagged.refresh() and tagged.slots.size() == 1, "tagged_receipt_adopted")
    var slot = tagged.slots[0]
    check(slot.title == "Tagged title" and slot.artist == "Tag artist" and slot.album == "Tag album", "tags_replace_picker_title")
    check(abs(slot.duration - 215.0) < 0.01 and slot.tagged, "tag_duration_and_flag")
    check(not slot.cover.empty() and slot.cover_mime == "image/png" and File.new().file_exists(tagged._cover_path(slot.cover)), "cover_blob_cached")
    check(tagged.cover_bytes(0) == art, "cover_blob_roundtrip")
    var reused = Store.new()
    reused.directory = tagbase
    check(reused.initialize() and reused.slots[0].artist == "Tag artist" and reused.slots[0].cover == slot.cover, "tagged_metadata_survives_restart")
    check(reused._json(tagbase.plus_file("catalog-v1.json"), Store.MAX_MANIFEST_BYTES).version == 2, "manifest_written_as_v2")
    var second = tagged_receipt(reused, tagged_mp3("Second title", "Tag artist", "Tag album", 60000, art))
    check(reused.refresh() and reused.slots.size() == 2 and reused.slots[1].cover == reused.slots[0].cover, "identical_art_deduplicated")
    var cover_files = 0
    var covers = Directory.new()
    if covers.open(tagbase.plus_file("covers")) == OK:
        covers.list_dir_begin(true, true)
        var entry = covers.get_next()
        while not entry.empty():
            if entry.ends_with(".bin"): cover_files += 1
            entry = covers.get_next()
        covers.list_dir_end()
    check(cover_files == 1, "single_cover_blob_for_duplicate_art")
    check(reused.remove_track(0) and File.new().file_exists(reused._cover_path(reused.slots[0].cover)), "cover_kept_while_still_referenced")
    check(reused.remove_track(1) and not File.new().file_exists(reused._cover_path(reused.slots[1].cover)), "last_reference_removes_cover")

    # A missing cover blob is dropped from the record, not fatal to the catalog.
    var missing = Store.new()
    missing.directory = tagbase
    missing.initialize()
    var tagged_record = tagged.slots[0].duplicate(true)
    tagged_record.deleted = false
    missing.slots = [tagged_record]
    missing._write_manifest(missing.slots)
    Directory.new().remove(missing._cover_path(tagged_record.cover))
    check(missing.initialize() and missing.slots.size() == 1 and missing.slots[0].cover.empty() and missing.slots[0].artist == "Tag artist", "missing_cover_dropped_track_kept")
    check(missing._json(tagbase.plus_file("catalog-v1.json"), Store.MAX_MANIFEST_BYTES).version == 2, "missing_cover_manifest_still_v2")

    # v1 catalogs migrate losslessly: order, identity and tombstone state survive,
    # and metadata is filled lazily on the next access.
    var legacybase = base + "_legacy_v1"
    var legacy = Store.new()
    legacy.directory = legacybase
    legacy.initialize()
    var legacy_audio = tagged_mp3("Legacy tagged", "Legacy artist", "Legacy album", 90000, art)
    var legacy_name = "import_" + sha256(legacy_audio) + ".mp3"
    put(legacybase.plus_file(legacy_name), legacy_audio)
    put(legacybase.plus_file("catalog-v1.json"), to_json({"version":1,"slots":[
        {"sha256":sha256(legacy_audio),"file":legacy_name,"bytes":legacy_audio.size(),"title":"Picker legacy","deleted":false},
        {"sha256":"d".repeat(64),"file":"import_" + "d".repeat(64) + ".mp3","bytes":4,"title":"Removed legacy","deleted":true}
    ]}).to_utf8())
    put(legacybase.plus_file("slots-assigned-v1"), "stable-slots-v1\n".to_utf8())
    var migrated = Store.new()
    migrated.directory = legacybase
    check(migrated.initialize() and migrated.slots.size() == 2 and migrated.slots[0].title == "Picker legacy" and migrated.slots[1].deleted, "v1_order_and_tombstone_preserved")
    check(not migrated.slots[0].tagged and migrated.slots[0].artist.empty(), "v1_has_no_metadata")
    check(migrated.ensure_tags(0) and migrated.slots[0].artist == "Legacy artist" and migrated.slots[0].duration > 89.0, "lazy_v1_metadata_enrichment")
    check(migrated._json(legacybase.plus_file("catalog-v1.json"), Store.MAX_MANIFEST_BYTES).version == 2, "v1_upgraded_to_v2_on_write")
    check(migrated.slots[1].title == "Removed legacy" and migrated.slots[1].deleted, "v1_tombstone_unchanged_by_migration")
    var malformed = {"version":2,"slots":[{"sha256":"e".repeat(64),"file":"import_" + "e".repeat(64) + ".mp3","bytes":4,"title":"Bad cover","deleted":true,"artist":"","album":"","duration":0,"cover":"not-a-digest","cover_mime":"image/png","tagged":true}]}
    check(migrated._decode(malformed) == null, "malformed_cover_digest_rejected")
    malformed.slots[0].cover = "f".repeat(64)
    malformed.slots[0].cover_mime = ""
    check(migrated._decode(malformed) == null, "cover_without_mime_rejected")
    clean(tagbase)
    clean(legacybase)
    clean(base)
    Directory.new().remove(outside)
    print("USER_LIBRARY_CHECKS=",checks," FAILURES=",failures)
    quit(0 if failures == 0 else 1)
