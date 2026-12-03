extends Reference
# Bounded reader for the tags that ship inside imported MP3/Ogg copies.
# Only container headers are inspected: the file is read as a 256 KiB head plus
# a 64 KiB tail, never decoded, and every declared length is checked before use.
const MAX_TAG_BYTES = 262144
const MAX_TAIL_BYTES = 65536
const MAX_TEXT_BYTES = 4096
const MAX_COMMENT_BYTES = 262144
const MAX_COVER_BYTES = 196608
const MAX_FRAMES = 128
const MAX_COMMENTS = 256
const MAX_PAGES = 16
const MAX_STRING = 120

func _empty(ok=false):
    return {"ok":ok,"title":"","artist":"","album":"","duration":0.0,"cover":PoolByteArray(),"cover_mime":""}

func _u32(data, at):
    if at < 0 or at + 4 > data.size(): return -1
    return data[at] + (data[at + 1] << 8) + (data[at + 2] << 16) + (data[at + 3] << 24)

func _be32(data, at):
    if at < 0 or at + 4 > data.size(): return -1
    return (data[at] << 24) + (data[at + 1] << 16) + (data[at + 2] << 8) + data[at + 3]

func _u64(data, at):
    if at < 0 or at + 8 > data.size(): return -1
    var value = 0
    for i in range(7, -1, -1): value = (value << 8) + data[at + i]
    return value

func _synchsafe(data, at):
    if at < 0 or at + 4 > data.size(): return -1
    if data[at] & 128 or data[at + 1] & 128 or data[at + 2] & 128 or data[at + 3] & 128: return -1
    return (data[at] << 21) + (data[at + 1] << 14) + (data[at + 2] << 7) + data[at + 3]

func _latin1(data, at=0, length=-1):
    var end = data.size() if length < 0 else min(data.size(), at + length)
    var text = ""
    for i in range(at, end):
        if data[i] == 0: break
        text += char(data[i])
    return text

func _clean(value, limit=MAX_STRING):
    if typeof(value) != TYPE_STRING: return ""
    var out = ""
    for c in value.substr(0, limit * 4):
        var code = c.ord_at(0)
        if code >= 32 and code != 127 and c != "\\" and c != "/": out += c
    return out.strip_edges().substr(0, limit)

func _utf16(data, at, length, little):
    var end = min(data.size(), at + length)
    var text = ""
    var i = at
    while i + 1 < end and text.length() < MAX_TEXT_BYTES:
        var code = data[i] + (data[i + 1] << 8) if little else (data[i] << 8) + data[i + 1]
        i += 2
        if code == 0: break
        if code >= 55296 and code <= 56319 and i + 1 < end:
            var low = data[i] + (data[i + 1] << 8) if little else (data[i] << 8) + data[i + 1]
            if low >= 56320 and low <= 57343:
                code = 65536 + ((code - 55296) << 10) + (low - 56320)
                i += 2
        text += char(code)
    return text

func _text(payload):
    if payload.size() <= 1: return ""
    var encoding = payload[0]
    var data = payload.subarray(1, payload.size() - 1)
    if data.size() > MAX_TEXT_BYTES * 2: data = data.subarray(0, MAX_TEXT_BYTES * 2 - 1)
    match encoding:
        0: return _latin1(data)
        1:
            var text = ""
            if data.size() >= 2 and data[0] == 255 and data[1] == 254: text = _utf16(data, 2, data.size() - 2, true)
            elif data.size() >= 2 and data[0] == 254 and data[1] == 255: text = _utf16(data, 2, data.size() - 2, false)
            else: text = _utf16(data, 0, data.size(), true)
            return text
        2: return _utf16(data, 0, data.size(), false)
        3: return data.get_string_from_utf8()
    return null

func _terminator(data, at, wide):
    if wide:
        var i = at
        while i + 1 < data.size():
            if data[i] == 0 and data[i + 1] == 0: return i
            i += 2
    else:
        for i in range(at, data.size()):
            if data[i] == 0: return i
    return -1

func _cover_mime(value):
    if value in ["image/jpeg", "image/jpg", "image/png", "image/webp"]:
        return "image/jpeg" if value == "image/jpg" else value
    return ""

func _sniff_cover(data):
    if data.size() >= 3 and data[0] == 255 and data[1] == 216 and data[2] == 255: return "image/jpeg"
    if data.size() >= 8 and data[0] == 137 and data[1] == 80 and data[2] == 78 and data[3] == 71: return "image/png"
    if data.size() >= 12 and _latin1(data, 0, 4) == "RIFF" and _latin1(data, 8, 4) == "WEBP": return "image/webp"
    return ""

func _apic(payload, out):
    if payload.size() < 5: return
    var encoding = payload[0]
    var wide = encoding == 1 or encoding == 2
    var mime_end = _terminator(payload, 1, false)
    if mime_end < 0 or mime_end + 2 > payload.size(): return
    var mime = _cover_mime(_latin1(payload, 1, mime_end - 1))
    var at = mime_end + 1
    var picture_type = payload[at]
    at += 1
    var description_end = _terminator(payload, at, wide)
    if description_end < 0: return
    at = description_end + (2 if wide else 1)
    if at >= payload.size() or picture_type != 3: return
    var data = payload.subarray(at, payload.size() - 1)
    if data.size() < 8 or data.size() > MAX_COVER_BYTES: return
    var sniffed = _sniff_cover(data)
    if sniffed.empty(): return
    if mime.empty(): mime = sniffed
    out.cover = data
    out.cover_mime = mime

func _deunsync(data):
    var out = PoolByteArray()
    var i = 0
    while i < data.size():
        out.append(data[i])
        if data[i] == 255 and i + 1 < data.size() and data[i + 1] == 0: i += 2
        else: i += 1
    return out

func _id3v2(head, out):
    if head.size() < 10 or not head[3] in [3, 4]: return false
    var total = 10 + _synchsafe(head, 6)
    if total < 10 or total > MAX_TAG_BYTES or total > head.size(): return false
    var footer = (head[5] & 16) != 0 and head[3] == 4
    if footer and total + 10 > head.size(): return false
    var body = head.subarray(10, total - 1)
    if head[5] & 128: body = _deunsync(body)
    var at = 0
    if head[5] & 64:
        var extended = _be32(body, 0) if head[3] == 3 else _synchsafe(body, 0)
        if extended < 0: return false
        at = 4 + extended if head[3] == 3 else extended
        if at < 0 or at >= body.size(): return false
    var frames = 0
    while at + 10 <= body.size() and frames < MAX_FRAMES:
        if body[at] == 0: break
        var id = _latin1(body, at, 4)
        if id.length() != 4: return false
        for c in id:
            if not (c >= "A" and c <= "Z") and not (c >= "0" and c <= "9"): return false
        var size = _synchsafe(body, at + 4) if head[3] == 4 else _be32(body, at + 4)
        if size < 0 or at + 10 + size > body.size(): return false
        frames += 1
        var flags = body[at + 9]
        var compressed = ((body[at + 8] & 128) != 0 and head[3] == 3) or ((body[at + 8] & 8) != 0 and head[3] == 4)
        var encrypted = ((body[at + 8] & 64) != 0 and head[3] == 3) or ((body[at + 8] & 4) != 0 and head[3] == 4)
        if not compressed and not encrypted:
            var payload = body.subarray(at + 10, at + 9 + size)
            match id:
                "TIT2": out.title = _text(payload)
                "TPE1": out.artist = _text(payload)
                "TALB": out.album = _text(payload)
                "TLEN":
                    var length = _text(payload)
                    if length != null and length.strip_edges().is_valid_integer() and int(length) > 0:
                        out.duration = int(length) / 1000.0
                "APIC": _apic(payload, out)
        at += 10 + size
    if out.title == null or out.artist == null or out.album == null: return false
    return true

func _id3v1(tail, out):
    if tail.size() < 128 or _latin1(tail, tail.size() - 128, 3) != "TAG": return false
    var at = tail.size() - 125
    if out.title.empty(): out.title = _latin1(tail, at, 30)
    if out.artist.empty(): out.artist = _latin1(tail, at + 30, 30)
    if out.album.empty(): out.album = _latin1(tail, at + 60, 30)
    return true

func _flac_picture(data, out):
    if data.size() < 32 or _be32(data, 0) != 3: return
    var mime_length = _be32(data, 4)
    if mime_length < 0 or mime_length > 64 or 8 + mime_length + 4 > data.size(): return
    var mime = _cover_mime(_latin1(data, 8, mime_length))
    var at = 8 + mime_length + 4
    var description_length = _be32(data, at - 4)
    if description_length < 0 or at + description_length + 20 > data.size(): return
    at += description_length + 16
    var length = _be32(data, at)
    if length < 8 or length > MAX_COVER_BYTES or at + 4 + length > data.size(): return
    var cover = data.subarray(at + 4, at + 3 + length)
    var sniffed = _sniff_cover(cover)
    if sniffed.empty(): return
    out.cover = cover
    out.cover_mime = mime if not mime.empty() else sniffed

func _vorbis_comment(packet, out):
    if packet.size() < 7 or packet[0] != 3 or _latin1(packet, 1, 6) != "vorbis": return false
    var at = 7
    var vendor = _u32(packet, at)
    if vendor < 0 or at + 4 + vendor + 4 > packet.size(): return false
    at += 4 + vendor
    var count = _u32(packet, at)
    if count < 0 or count > MAX_COMMENTS: return false
    at += 4
    var consumed = 0
    for i in range(count):
        var length = _u32(packet, at)
        if length < 0 or at + 4 + length > packet.size() or consumed + length > MAX_COMMENT_BYTES: return false
        var comment = packet.subarray(at + 4, at + 3 + length).get_string_from_utf8()
        at += 4 + length
        consumed += length
        var split = comment.find("=")
        if split <= 0: continue
        var key = comment.substr(0, split).to_upper()
        var value = comment.substr(split + 1)
        match key:
            "TITLE": out.title = value
            "ARTIST": out.artist = value
            "ALBUM": out.album = value
            "METADATA_BLOCK_PICTURE":
                if out.cover.empty() and value.length() < MAX_COMMENT_BYTES:
                    _flac_picture(Marshalls.base64_to_raw(value), out)
    return true

func _vorbis(head, out):
    var packets = []
    var at = 0
    var pages = 0
    while at + 27 <= head.size() and packets.size() < 3 and pages < MAX_PAGES:
        if _latin1(head, at, 4) != "OggS": return false
        var segments = head[at + 26]
        if segments <= 0 or at + 27 + segments > head.size(): return false
        var payload = at + 27 + segments
        var packet = PoolByteArray()
        var start = payload
        for i in range(segments):
            var size = head[at + 27 + i]
            if start + size > head.size(): return false
            if size > 0: packet.append_array(head.subarray(start, start + size - 1))
            start += size
            if size < 255:
                packets.append(packet)
                packet = PoolByteArray()
                if packets.size() >= 3: break
        at = start
        pages += 1
    if packets.empty() or packets[0].size() < 16 or packets[0][0] != 1: return false
    var rate = _u32(packets[0], 12)
    for i in range(1, packets.size()):
        if _vorbis_comment(packets[i], out): break
    if out.duration <= 0.0 and rate > 0: out["_rate"] = rate
    if out.title == null or out.artist == null or out.album == null: return false
    return true

func _ogg_duration(tail, rate):
    if rate <= 0 or tail.size() < 27: return 0.0
    for at in range(tail.size() - 27, -1, -1):
        if tail[at] != 79 or tail[at + 1] != 103 or tail[at + 2] != 103 or tail[at + 3] != 83: continue
        var segments = tail[at + 26]
        if at + 27 + segments > tail.size(): continue
        var granule = _u64(tail, at + 6)
        if granule > 0 and granule < 9223372036854775807: return float(granule) / rate
    return 0.0

func _mp3_frame_at(data, at):
    if at + 4 > data.size(): return null
    if data[at] != 255 or (data[at + 1] & 224) != 224: return null
    var version = (data[at + 1] >> 3) & 3
    var layer = (data[at + 1] >> 1) & 3
    var bitrate_index = (data[at + 2] >> 4) & 15
    var rate_index = (data[at + 2] >> 2) & 3
    if version == 1 or layer == 0 or bitrate_index in [0, 15] or rate_index == 3: return null
    var rates = [44100, 48000, 32000]
    var rate = rates[rate_index]
    if version == 2: rate = int(rate / 2)
    elif version == 0: rate = int(rate / 4)
    var bitrates = [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320]
    if version != 3: bitrates = [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160]
    var bitrate = bitrates[bitrate_index]
    var padding = (data[at + 2] >> 1) & 1
    var samples = 1152
    if layer == 1 and version != 3: samples = 576
    var length = 0
    if layer == 3: length = int(12.0 * bitrate * 1000 / rate + padding) * 4
    elif layer == 2: length = int(144.0 * bitrate * 1000 / rate) + padding
    else:
        length = int((144.0 if version == 3 else 72.0) * bitrate * 1000 / rate) + padding
    return {"rate":rate,"bitrate":bitrate,"samples":samples,"length":length,"mono":(data[at + 3] >> 6) == 3,"version":version}

func _mp3_duration(head, file_size):
    for at in range(0, min(head.size() - 4, 8192)):
        var frame = _mp3_frame_at(head, at)
        if frame == null: continue
        var side = 17 if frame.mono else 32
        if frame.version != 3: side = 9 if frame.mono else 17
        var xing = at + 4 + side
        var tag = _latin1(head, xing, 4)
        if tag in ["Xing", "Info"] and xing + 12 <= head.size():
            var flags = _be32(head, xing + 4)
            if flags >= 0 and (flags & 1) != 0:
                var frames = _be32(head, xing + 8)
                if frames > 0: return float(frames) * frame.samples / frame.rate
        if frame.bitrate > 0 and file_size > at: return float(file_size - at) * 8.0 / (frame.bitrate * 1000.0)
    return 0.0

func read_buffer(head, tail, file_size):
    var out = _empty()
    if typeof(head) != TYPE_RAW_ARRAY or head.size() < 4 or file_size < 4: return out
    var rate = 0
    if _latin1(head, 0, 3) == "ID3":
        if not _id3v2(head, out): return _empty(false)
        out.ok = true
    elif head.size() >= 4 and _latin1(head, 0, 4) == "OggS":
        if not _vorbis(head, out): return _empty(false)
        rate = out.get("_rate", 0)
        out.ok = true
    else:
        out.ok = true
        if out.duration <= 0.0: out.duration = _mp3_duration(head, file_size)
    if typeof(tail) == TYPE_RAW_ARRAY and not tail.empty():
        _id3v1(tail, out)
        if rate > 0: out.duration = _ogg_duration(tail, rate)
    if out.duration < 0.0 or out.duration > 86400.0: out.duration = 0.0
    out.erase("_rate")
    out.title = _clean(out.title)
    out.artist = _clean(out.artist)
    out.album = _clean(out.album)
    if out.cover.size() > MAX_COVER_BYTES:
        out.cover = PoolByteArray()
        out.cover_mime = ""
    return out

func read(path):
    var out = _empty()
    var f = File.new()
    if f.open(path, File.READ) != OK: return out
    var size = f.get_len()
    if size < 4:
        f.close()
        return out
    var head = f.get_buffer(min(size, MAX_TAG_BYTES))
    var tail = PoolByteArray()
    if size > head.size():
        f.seek(max(0, size - MAX_TAIL_BYTES))
        tail = f.get_buffer(size - max(0, size - MAX_TAIL_BYTES))
    f.close()
    return read_buffer(head, tail, size)
