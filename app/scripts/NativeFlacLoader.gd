extends Reference
# Decodes a bounded FLAC file with the pinned native decoder into a standard
# AudioStreamSample. Keeping the result in a regular Godot stream preserves the
# existing offline player's seek, duration, volume and completion behaviour.
# Decoding happens once per load, on the caller's thread; no host transcode.

const CODEC_FLAC = 3
const CHUNK_BYTES = 8192
const PCM_FRAMES = 1024
const MAX_PCM_BYTES = 128 * 1024 * 1024

static func load_file(path):
    var binding = load("res://native/TegraCodec.gdns")
    if binding == null: return null
    var codec = binding.new()
    if codec == null or not codec.open(CODEC_FLAC): return null
    var file = File.new()
    if file.open(path, File.READ) != OK:
        codec.close()
        return null
    var pcm = PoolByteArray()
    var rate = 0
    var channels = 0
    var failed = false
    while true:
        var chunk = file.get_buffer(CHUNK_BYTES)
        var eof = chunk.empty()
        if eof:
            codec.finish()
        elif chunk.size() != codec.push(chunk):
            failed = true
            break
        for _i in range(512):
            var bytes = codec.pull(PCM_FRAMES)
            if bytes.empty(): break
            pcm.append_array(bytes)
            if pcm.size() > MAX_PCM_BYTES:
                failed = true
                break
            if rate == 0:
                rate = codec.rate()
                channels = codec.channels()
        if failed or pcm.size() > MAX_PCM_BYTES:
            failed = true
            break
        if codec.lastError() != 0:
            failed = true
            break
        if eof: break
    file.close()
    codec.close()
    if failed or rate < 8000 or rate > 192000 or channels < 1 or channels > 2 or pcm.empty():
        return null
    var stream = AudioStreamSample.new()
    stream.format = AudioStreamSample.FORMAT_16_BITS
    stream.mix_rate = rate
    # The native bridge always emits interleaved stereo PCM (mono is
    # duplicated to both channels), so the stream must be marked stereo even
    # when the source has one channel; otherwise duration and rate are wrong.
    stream.stereo = true
    stream.data = pcm
    return stream
