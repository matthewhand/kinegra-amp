extends SceneTree
# Bounded local tag reader regressions. Fixtures are built in memory so the
# suite never needs generated media, network access or a live device.
const LocalTags = preload("res://scripts/LocalTags.gd")
var failures = 0
var checks = 0

func check(ok, name):
    checks += 1
    if not ok:
        failures += 1
        print("FAIL_LOCAL_TAGS ", name)

func utf8(value):
    return value.to_utf8()

func le32(value):
    return PoolByteArray([value & 255, (value >> 8) & 255, (value >> 16) & 255, (value >> 24) & 255])

func be32(value):
    return PoolByteArray([(value >> 24) & 255, (value >> 16) & 255, (value >> 8) & 255, value & 255])

func le64(value):
    var out = PoolByteArray()
    for i in range(8):
        out.append((value >> (8 * i)) & 255)
    return out

func synchsafe(value):
    return PoolByteArray([(value >> 21) & 127, (value >> 14) & 127, (value >> 7) & 127, value & 127])

func utf16(value, little):
    var out = PoolByteArray()
    for i in range(value.length()):
        var code = value.ord_at(i)
        if little:
            out.append(code & 255)
            out.append((code >> 8) & 255)
        else:
            out.append((code >> 8) & 255)
            out.append(code & 255)
    return out

func text_frame(id, encoding, payload, version):
    var body = PoolByteArray([encoding])
    body.append_array(payload)
    return frame(id, body, version)

func frame(id, payload, version):
    var out = id.to_ascii()
    out.append_array(synchsafe(payload.size()) if version == 4 else be32(payload.size()))
    out.append_array(PoolByteArray([0, 0]))
    out.append_array(payload)
    return out

func id3_tag(body, version=3):
    var tag = PoolByteArray([73, 68, 51, version, 0, 0])
    tag.append_array(synchsafe(body.size()))
    tag.append_array(body)
    return tag

func apic(mime, data, picture_type=3, description=""):
    var body = PoolByteArray([0])
    body.append_array(utf8(mime))
    body.append(0)
    body.append(picture_type)
    body.append_array(utf8(description))
    body.append(0)
    body.append_array(data)
    return frame("APIC", body, 3)

func png():
    return PoolByteArray([137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 1])

func ogg_page(payload, granule, header_type, sequence):
    var lacing = PoolByteArray()
    var remaining = payload.size()
    while remaining >= 255:
        lacing.append(255)
        remaining -= 255
    lacing.append(remaining)
    var page = PoolByteArray([79, 103, 103, 83, 0, header_type])
    page.append_array(le64(granule))
    page.append_array(le32(1))
    page.append_array(le32(sequence))
    page.append_array(le32(0))
    page.append(lacing.size())
    page.append_array(lacing)
    page.append_array(payload)
    return page

func ogg_identification(rate=44100):
    var packet = PoolByteArray([1])
    packet.append_array(utf8("vorbis"))
    packet.append_array(le32(0))
    packet.append(2)
    packet.append_array(le32(rate))
    packet.append_array(le32(0))
    packet.append_array(le32(128000))
    packet.append_array(le32(0))
    packet.append(176)
    packet.append(1)
    return packet

func vorbis_comment(values):
    var packet = PoolByteArray([3])
    packet.append_array(utf8("vorbis"))
    packet.append_array(le32(4))
    packet.append_array(utf8("test"))
    packet.append_array(le32(values.size()))
    for value in values:
        packet.append_array(le32(value.length()))
        packet.append_array(utf8(value))
    packet.append(1)
    return packet

func flac_picture(mime, data, picture_type=3):
    var out = be32(picture_type)
    out.append_array(be32(mime.length()))
    out.append_array(utf8(mime))
    out.append_array(be32(0))
    out.append_array(be32(120))
    out.append_array(be32(120))
    out.append_array(be32(24))
    out.append_array(be32(0))
    out.append_array(be32(data.size()))
    out.append_array(data)
    return out

func mp3_frame(frames=1000):
    # MPEG1 Layer III, 128 kb/s, 44.1 kHz, mono. 1152 samples per frame.
    var header = PoolByteArray([255, 251, 144, 192])
    var body = PoolByteArray()
    body.append_array(header)
    while body.size() < 21:
        body.append(0)
    body.append_array(utf8("Xing"))
    body.append_array(be32(1))
    body.append_array(be32(frames))
    while body.size() < 417:
        body.append(0)
    return body

func empty():
    return {"title": "", "artist": "", "album": "", "duration": 0.0, "cover": PoolByteArray(), "cover_mime": ""}

func _init():call_deferred("run")

func run():
    var tags = LocalTags.new()
    check(tags != null, "reader_loads")

    var body = text_frame("TIT2", 0, PoolByteArray([67, 97, 102, 233]), 3) # "Café" in ISO-8859-1
    body.append_array(text_frame("TPE1", 0, PoolByteArray([66, 106, 246, 114, 107]), 3))
    body.append_array(text_frame("TALB", 0, utf8("Homogenic"), 3))
    body.append_array(text_frame("TLEN", 0, utf8("215000"), 3))
    var tag = id3_tag(body)
    var result = tags.read_buffer(tag, PoolByteArray(), tag.size())
    check(result.ok and result.title == "Café" and result.artist == "Björk" and result.album == "Homogenic", "id3v2_3_text_and_latin1")
    check(abs(result.duration - 215.0) < 0.01, "id3v2_tlen_duration")

    body = text_frame("TIT2", 3, utf8("Synchsafe title"), 4)
    body.append_array(text_frame("TPE1", 3, utf8("Artist"), 4))
    var long_title = utf8("x".repeat(300))
    body.append_array(text_frame("TALB", 3, long_title, 4))
    tag = id3_tag(body, 4)
    result = tags.read_buffer(tag, PoolByteArray(), tag.size())
    check(result.ok and result.title == "Synchsafe title" and result.album.length() == 120, "id3v2_4_synchsafe_frame_length")

    body = text_frame("TIT2", 1, PoolByteArray([255, 254]) + utf16("Little", true), 3)
    body.append_array(text_frame("TPE1", 1, PoolByteArray([254, 255]) + utf16("Big", false), 3))
    tag = id3_tag(body)
    result = tags.read_buffer(tag, PoolByteArray(), tag.size())
    check(result.title == "Little" and result.artist == "Big", "utf16_both_byte_orders")
    body = text_frame("TIT2", 2, utf16("No BOM", false), 3)
    tag = id3_tag(body)
    check(tags.read_buffer(tag, PoolByteArray(), tag.size()).title == "No BOM", "utf16be_without_bom")

    var cover = png()
    tag = id3_tag(text_frame("TIT2", 0, utf8("With art"), 3) + apic("image/png", cover))
    result = tags.read_buffer(tag, PoolByteArray(), tag.size())
    check(result.title == "With art" and result.cover == cover and result.cover_mime == "image/png", "id3_apic_front_cover")

    var oversized = PoolByteArray()
    oversized.resize(LocalTags.MAX_COVER_BYTES + 1)
    tag = id3_tag(text_frame("TIT2", 0, utf8("No art"), 3) + apic("image/png", oversized))
    result = tags.read_buffer(tag, PoolByteArray(), tag.size())
    check(result.ok and result.title == "No art" and result.cover.empty(), "oversized_cover_ignored_not_allocated")

    var lying = PoolByteArray()
    lying.append_array(utf8("TIT2"))
    lying.append_array(be32(4096))
    lying.append_array(PoolByteArray([0, 0]))
    lying.append_array(utf8("short"))
    tag = id3_tag(lying)
    result = tags.read_buffer(tag, PoolByteArray(), tag.size())
    check(not result.ok and result.title.empty(), "lying_frame_length_rejected")

    tag = id3_tag(text_frame("TIT2", 0, utf8("Truncated"), 3))
    result = tags.read_buffer(tag.subarray(0, tag.size() - 5), PoolByteArray(), tag.size())
    check(not result.ok and result.title.empty(), "truncated_tag_rejected")

    var huge = PoolByteArray([73, 68, 51, 3, 0, 0])
    huge.append_array(synchsafe(LocalTags.MAX_TAG_BYTES + 1))
    result = tags.read_buffer(huge, PoolByteArray(), huge.size())
    check(not result.ok, "oversized_tag_rejected")

    body = text_frame("TIT2", 9, utf8("Bad encoding"), 3)
    tag = id3_tag(body)
    result = tags.read_buffer(tag, PoolByteArray(), tag.size())
    check(not result.ok and result.title.empty(), "unknown_text_encoding_rejected")

    # ID3v1 is only a fallback: it lives in the last 128 bytes.
    var v1 = PoolByteArray([84, 65, 71])
    var field = utf8("Old title")
    while field.size() < 30: field.append(0)
    v1.append_array(field)
    field = utf8("Old artist")
    while field.size() < 30: field.append(0)
    v1.append_array(field)
    field = utf8("Old album")
    while field.size() < 30: field.append(0)
    v1.append_array(field)
    v1.append_array(utf8("1999"))
    while v1.size() < 128: v1.append(0)
    result = tags.read_buffer(PoolByteArray([255, 251, 144, 192]), v1, 4096)
    check(result.ok and result.title == "Old title" and result.artist == "Old artist" and result.album == "Old album", "id3v1_fallback")

    var comments = vorbis_comment(["TITLE=Ogg title", "ARTIST=Ogg artist", "ALBUM=Ogg album"])
    var pages = ogg_page(ogg_identification(), 0, 2, 0) + ogg_page(comments, 0, 0, 1)
    result = tags.read_buffer(pages, PoolByteArray(), pages.size())
    check(result.ok and result.title == "Ogg title" and result.artist == "Ogg artist" and result.album == "Ogg album", "vorbis_comments")

    var picture = flac_picture("image/png", cover)
    comments = vorbis_comment(["TITLE=Art track", "METADATA_BLOCK_PICTURE=" + Marshalls.raw_to_base64(picture)])
    pages = ogg_page(ogg_identification(), 0, 2, 0) + ogg_page(comments, 0, 0, 1)
    result = tags.read_buffer(pages, PoolByteArray(), pages.size())
    check(result.title == "Art track" and result.cover == cover, "vorbis_front_cover")

    var tail = ogg_page(PoolByteArray([1, 2, 3]), 441000, 4, 2)
    result = tags.read_buffer(pool_ogg_head(), tail, 8192)
    check(abs(result.duration - 10.0) < 0.05, "ogg_granule_duration")

    var mp3 = mp3_frame(1000)
    result = tags.read_buffer(mp3, PoolByteArray(), mp3.size())
    check(abs(result.duration - 26.1224) < 0.1, "mp3_xing_duration")
    result = tags.read_buffer(mp3.subarray(0, 40), PoolByteArray(), 417 * 1000)
    check(result.duration > 20.0 and result.duration < 35.0, "mp3_bitrate_duration_fallback")

    result = tags.read_buffer(PoolByteArray(),
        to_json({}).to_utf8(), 0)
    check(not result.ok and result.title.empty(), "empty_input_has_no_metadata")

    print("LOCAL_TAGS_CHECKS=",checks," FAILURES=",failures)
    quit(0 if failures == 0 else 1)

func pool_ogg_head():
    var head = ogg_page(ogg_identification(), 0, 2, 0)
    head.append_array(ogg_page(vorbis_comment(["TITLE=Duration"]), 0, 0, 1))
    return head
