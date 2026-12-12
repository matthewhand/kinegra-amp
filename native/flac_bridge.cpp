// Streaming FLAC bridge: exposes the pinned micro-flac decoder through a C ABI
// so the C tegra codec can treat FLAC like its MP3/Ogg decoders.
#include "micro_flac/flac_decoder.h"

#include <algorithm>
#include <cstddef>
#include <cstdint>
#include <new>
#include <vector>

extern "C" {

struct tm_flac {
    micro_flac::FLACDecoder decoder;
    std::vector<int32_t> output;
    bool header_ready = false;
};

void *tm_flac_create(void) {
    return new (std::nothrow) tm_flac();
}

void tm_flac_destroy(void *handle) {
    delete static_cast<tm_flac *>(handle);
}

void tm_flac_reset(void *handle) {
    if (!handle) return;
    tm_flac *flac = static_cast<tm_flac *>(handle);
    flac->decoder.reset();
    flac->output.clear();
    flac->header_ready = false;
}

size_t tm_flac_context_bytes(const void *handle) {
    if (!handle) return 0;
    const tm_flac *flac = static_cast<const tm_flac *>(handle);
    return sizeof(*flac) + flac->output.capacity() * sizeof(int32_t);
}

// Decode up to one FLAC frame. Samples are delivered MSB-aligned int32 values;
// 24-bit input is reduced to 16-bit by taking the high 16 bits.
// Returns 0 on success, -1 on fatal format/decode error.
int tm_flac_decode(void *handle, const uint8_t *input, size_t input_len, int eof,
                   int16_t *pcm, size_t capacity_frames, size_t *consumed_out,
                   size_t *frames_out, int *rate_out, int *channels_out, int *error_out) {
    if (!handle || !pcm || !consumed_out || !frames_out || !rate_out || !channels_out) {
        if (error_out) *error_out = -1;
        return -1;
    }
    tm_flac *flac = static_cast<tm_flac *>(handle);
    size_t consumed_total = 0;
    size_t frames = 0;
    *consumed_out = 0;
    *frames_out = 0;
    *rate_out = flac->header_ready ? static_cast<int>(flac->decoder.get_stream_info().sample_rate()) : 0;
    *channels_out = flac->header_ready ? static_cast<int>(flac->decoder.get_stream_info().num_channels()) : 0;

    for (int attempt = 0; attempt < 64 && frames == 0; ++attempt) {
        size_t consumed = 0;
        size_t samples = 0;
        const uint8_t *chunk = input ? input + consumed_total : nullptr;
        size_t chunk_len = input_len > consumed_total ? input_len - consumed_total : 0;
        if (!chunk) chunk = reinterpret_cast<const uint8_t *>("");
        size_t out_samples = flac->header_ready ? flac->decoder.get_output_buffer_size_samples() : 0;
        if (flac->output.size() < out_samples) flac->output.resize(out_samples);
        const micro_flac::FLACDecoderResult result = flac->decoder.decode(
            chunk, chunk_len, flac->output.data(), out_samples, consumed, samples);
        consumed_total += consumed;

        if (result == micro_flac::FLAC_DECODER_HEADER_READY) {
            const auto &info = flac->decoder.get_stream_info();
            if (!info.is_valid() || info.num_channels() < 1 || info.num_channels() > 2 ||
                info.sample_rate() < 8000 || info.sample_rate() > 192000) {
                if (error_out) *error_out = -4;
                return -1;
            }
            flac->header_ready = true;
            *rate_out = static_cast<int>(info.sample_rate());
            *channels_out = static_cast<int>(info.num_channels());
            continue;
        }
        if (result == micro_flac::FLAC_DECODER_SUCCESS && samples) {
            const size_t channels = static_cast<size_t>(*channels_out);
            const size_t per_channel = samples / channels;
            if (per_channel == 0 || per_channel > capacity_frames) {
                if (error_out) *error_out = -3;
                return -1;
            }
            for (size_t frame = 0; frame < per_channel; ++frame) {
                for (size_t channel = 0; channel < 2; ++channel) {
                    int32_t sample = flac->output[frame * channels + (channel < channels ? channel : 0)];
                    pcm[frame * 2 + channel] = static_cast<int16_t>(sample >> 16);
                }
            }
            frames = per_channel;
            break;
        }
        if (result == micro_flac::FLAC_DECODER_NEED_MORE_DATA) {
            if (consumed == 0 && chunk_len == 0 && !eof) break;
            if (!consumed && chunk_len == 0) break;
            continue;
        }
        if (result == micro_flac::FLAC_DECODER_END_OF_STREAM) break;
        if (static_cast<int>(result) < 0) {
            if (error_out) *error_out = static_cast<int>(result);
            return -1;
        }
    }
    *consumed_out = consumed_total;
    *frames_out = frames;
    return 0;
}

}  // extern "C"
