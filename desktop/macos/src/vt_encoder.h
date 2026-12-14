/*
 * DroidScreen macOS - VideoToolbox H.264 / HEVC encoder
 *
 * Hardware-accelerated H.264 encoding using VTCompressionSession.
 * Outputs Annex B format NAL units suitable for Android MediaCodec.
 */

#pragma once

#include "droidscreen/encoder.h"

#include <atomic>
#include <functional>
#include <mutex>
#include <vector>

#ifdef __OBJC__
#import <VideoToolbox/VideoToolbox.h>
#else
typedef struct OpaqueVTCompressionSession* VTCompressionSessionRef;
#endif

namespace droidscreen {

class VTEncoder : public Encoder {
public:
    VTEncoder();
    ~VTEncoder() override;

    bool init(uint32_t width, uint32_t height,
              uint32_t fps, uint32_t bitrate_kbps,
              ds_codec_t codec = DS_CODEC_H264) override;
    bool encode(void* native_frame, int64_t timestamp_us,
                std::function<void(const EncodedPacket&)> on_packet) override;
    bool set_bitrate(uint32_t bitrate_kbps) override;
    bool force_keyframe() override;
    void shutdown() override;

private:
    VTCompressionSessionRef session_ = nullptr;
    uint32_t width_  = 0;
    uint32_t height_ = 0;
    int32_t session_hz_ = 0;
    int64_t frame_index_ = 0;
    ds_codec_t codec_ = DS_CODEC_H264;

    std::atomic<bool> keyframe_pending_{false};
    bool config_sent_ = false;

    // Mutex to protect one-time config emission and Annex B scratch storage.
    std::mutex encode_mutex_;

    /// Burst budget (DataRateLimits) for the given average bitrate.
    void apply_data_rate_limits(int32_t bitrate_bps);
    /// Sends VPS/SPS/PPS. False (and a keyframe re-armed) if any set is missing.
    bool emit_config(CMFormatDescriptionRef fmt, int64_t timestamp_us,
                     const std::function<void(const EncodedPacket&)>& on_packet);

    /// Static VTCompressionSession output callback.
    static void output_callback(void* refcon,
                                void* source_frame_refcon,
                                OSStatus status,
                                VTEncodeInfoFlags info_flags,
                                CMSampleBufferRef sample_buf);

    /// Pre-allocated buffer for AVCC→Annex B conversion (avoids per-frame malloc).
    std::vector<uint8_t> annex_b_buf_;
};

} // namespace droidscreen
