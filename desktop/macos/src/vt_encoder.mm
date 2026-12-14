// Hardware H.264 / HEVC with asynchronous NV12 input and Annex B output.
#import "vt_encoder.h"
#include "annex_b.h"

#import <VideoToolbox/VideoToolbox.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>

#include <algorithm>
#include <cstdio>
#include <cstring>
#include <memory>
#include <vector>

namespace droidscreen {

static const uint8_t kAnnexBStartCode[4] = {0x00, 0x00, 0x00, 0x01};

// The Media Engine timeline controls its work budget. Wire timestamps always
// use actual capture time, including after a pause or a dropped frame.
#if defined(__arm64__)
static constexpr int kClockScale = 2;
#else
static constexpr int kClockScale = 1;
#endif

struct VTEncodeContext {
    int64_t capture_us;
    std::function<void(const EncodedPacket&)> on_packet;
};

VTEncoder::VTEncoder() = default;

VTEncoder::~VTEncoder() {
    shutdown();
}

bool VTEncoder::init(uint32_t width, uint32_t height,
                     uint32_t fps, uint32_t bitrate_kbps,
                     ds_codec_t codec) {
    width_  = width;
    height_ = height;
    if (!width || !height || !fps || fps > INT32_MAX / kClockScale ||
        !bitrate_kbps || bitrate_kbps > INT32_MAX / (1000 * kClockScale)) return false;
    session_hz_ = fps * kClockScale;
    frame_index_ = 0;
    codec_  = codec;
    CMVideoCodecType vt_codec =
        (codec_ == DS_CODEC_HEVC) ? kCMVideoCodecType_HEVC
                                  : kCMVideoCodecType_H264;

    // Standard hardware rate control allows adjacent frames to overlap.
    NSDictionary* spec = @{
        (__bridge NSString*)kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder: @YES
    };
    NSDictionary* source = @{
        (__bridge NSString*)kCVPixelBufferPixelFormatTypeKey:
            @(kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange),
        (__bridge NSString*)kCVPixelBufferIOSurfacePropertiesKey: @{}
    };
    OSStatus status = VTCompressionSessionCreate(
        kCFAllocatorDefault,
        (int32_t)width, (int32_t)height,
        vt_codec,
        (__bridge CFDictionaryRef)spec,
        (__bridge CFDictionaryRef)source,
        nullptr,   // compressedDataAllocator
        &VTEncoder::output_callback,
        this,
        &session_);


    if (status != noErr || !session_) {
        fprintf(stderr, "[vt] VTCompressionSessionCreate failed: %d\n",
                (int)status);
        return false;
    }

    // Verify hardware encoder is active.
    {
        CFBooleanRef using_hw = nullptr;
        OSStatus s = VTSessionCopyProperty(session_,
            kVTCompressionPropertyKey_UsingHardwareAcceleratedVideoEncoder,
            kCFAllocatorDefault, &using_hw);
        if (s == noErr && using_hw) {
            fprintf(stderr, "[vt] hardware encoder: %s\n",
                    CFBooleanGetValue(using_hw) ? "YES" : "NO");
            CFRelease(using_hw);
        }
    }

    // ---- Session properties for ultra-low-latency ----

    // Real-time encoding priority.
    VTSessionSetProperty(session_,
        kVTCompressionPropertyKey_RealTime, kCFBooleanTrue);

    // Main/Baseline profile with no B-frames. HEVC gets Main, H.264 gets
    // Constrained Baseline to avoid decoder reordering.
    VTSessionSetProperty(session_,
        kVTCompressionPropertyKey_ProfileLevel,
        codec_ == DS_CODEC_HEVC
            ? kVTProfileLevel_HEVC_Main_AutoLevel
            : kVTProfileLevel_H264_ConstrainedBaseline_AutoLevel);

    if (codec_ == DS_CODEC_H264) {
        // Baseline should already imply CAVLC, but Qualcomm decoders are less
        // likely to add reorder/entropy overhead when the bitstream is explicit.
        VTSessionSetProperty(session_,
            kVTCompressionPropertyKey_H264EntropyMode,
            kVTH264EntropyMode_CAVLC);
    }

    // No B-frames — already implied by Baseline but be explicit.
    VTSessionSetProperty(session_,
        kVTCompressionPropertyKey_AllowFrameReordering, kCFBooleanFalse);
    VTSessionSetProperty(session_,
        kVTCompressionPropertyKey_AllowTemporalCompression, kCFBooleanTrue);

    // Keep references short and signal the same SDR matrix used by SCK.
    VTSessionSetProperty(session_, kVTCompressionPropertyKey_EnableLTR, kCFBooleanFalse);
    VTSessionSetProperty(session_, kVTCompressionPropertyKey_ColorPrimaries,
                         kCVImageBufferColorPrimaries_ITU_R_709_2);
    VTSessionSetProperty(session_, kVTCompressionPropertyKey_TransferFunction,
                         kCVImageBufferTransferFunction_ITU_R_709_2);
    VTSessionSetProperty(session_, kVTCompressionPropertyKey_YCbCrMatrix,
                         kCVImageBufferYCbCrMatrix_ITU_R_709_2);

    // Zero forces EncodeFrame to block until its own frame completes.
    // Allow exactly one prior input while submitting its successor.
    VTSessionSetProperty(session_, kVTCompressionPropertyKey_MaxFrameDelayCount,
                         (__bridge CFNumberRef)@1);

    // Prioritize speed over quality (may not be supported on all devices).
    VTSessionSetProperty(session_,
        CFSTR("PrioritizeEncodingSpeedOverQuality"), kCFBooleanTrue);

    // Avoid spending the full Wi-Fi budget on nearly lossless static areas.
    OSStatus qp = VTSessionSetProperty(session_, kVTCompressionPropertyKey_MinAllowedFrameQP,
                                       (__bridge CFNumberRef)@16);
    if (qp != noErr) fprintf(stderr, "[vt] MinAllowedFrameQP: %d\n", (int)qp);

    // Target bitrate.
    int32_t bitrate_bps = (int32_t)(bitrate_kbps * 1000 * kClockScale);
    CFNumberRef br = CFNumberCreate(kCFAllocatorDefault,
                                     kCFNumberSInt32Type, &bitrate_bps);
    VTSessionSetProperty(session_,
        kVTCompressionPropertyKey_AverageBitRate, br);
    CFRelease(br);

    apply_data_rate_limits(bitrate_bps);

    // Expected frame rate hint.
    int32_t fps_val = session_hz_;
    if (codec_ == DS_CODEC_H264) {
        // AVC level 5.2, in 16x16 macroblocks per second.
        const int64_t blocks = ((width + 15LL) / 16) * ((height + 15LL) / 16);
        fps_val = std::min<int32_t>(fps_val, std::max<int64_t>(1, 2073600 / blocks));
    }
    CFNumberRef fr = CFNumberCreate(kCFAllocatorDefault,
                                     kCFNumberSInt32Type, &fps_val);
    VTSessionSetProperty(session_,
        kVTCompressionPropertyKey_ExpectedFrameRate, fr);

#if defined(__MAC_15_0) && __MAC_OS_X_VERSION_MAX_ALLOWED >= __MAC_15_0
    if (@available(macOS 15.0, *)) {
        VTSessionSetProperty(session_,
            kVTCompressionPropertyKey_MaximumRealTimeFrameRate, fr);
    }
#endif
    CFRelease(fr);

    // No periodic keyframes. At 2560x1600 a keyframe is 20-40x a normal frame
    // and the old 2 s interval caused a visible hitch every 2 s on Wi-Fi. TCP
    // doesn't lose data; the tablet requests a keyframe (DS_CTRL_REQUEST_KEYFRAME)
    // whenever its decoder needs one (session start, a dropped/failed packet),
    // retries, and reconnects if recovery doesn't complete. A large positive
    // maximum (not 0, which only means "encoder chooses") removes the cadence;
    // VT may still pick an occasional keyframe on its own, which is harmless.
    int32_t kf_interval = INT32_MAX;
    CFNumberRef kfi = CFNumberCreate(kCFAllocatorDefault,
                                      kCFNumberSInt32Type, &kf_interval);
    OSStatus kf_status = VTSessionSetProperty(session_,
        kVTCompressionPropertyKey_MaxKeyFrameInterval, kfi);
    CFRelease(kfi);
    double kf_duration = 0.0;  // 0 = no time-based limit
    CFNumberRef kfd = CFNumberCreate(kCFAllocatorDefault,
                                      kCFNumberFloat64Type, &kf_duration);
    OSStatus kfd_status = VTSessionSetProperty(session_,
        kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration, kfd);
    CFRelease(kfd);
    // Keyframes must be clean decoder entry points (HEVC defaults to open GOP).
    OSStatus gop_status = noErr;
    if (codec_ == DS_CODEC_HEVC) {
        gop_status = VTSessionSetProperty(session_,
            kVTCompressionPropertyKey_AllowOpenGOP, kCFBooleanFalse);
    }
    if (kf_status != noErr || kfd_status != noErr) {
        fprintf(stderr, "[vt] keyframe interval not applied: interval=%d duration=%d\n",
                (int)kf_status, (int)kfd_status);
    }
    if (gop_status != noErr) {
        fprintf(stderr, "[vt] AllowOpenGOP not supported by this encoder (%d); fine without B-frames\n",
                (int)gop_status);
    }

    status = VTCompressionSessionPrepareToEncodeFrames(session_);
    if (status != noErr) {
        fprintf(stderr, "[vt] prepare failed: %d\n", (int)status);
        shutdown();
        return false;
    }

    config_sent_ = false;
    // The first frame of every session is a keyframe (with parameter sets).
    keyframe_pending_.store(true);

    fprintf(stderr, "[vt] encoder initialized: %ux%u@%u, %u kbps "
            "(HW, clock=%d, expected=%d, codec=%s)\n",
            width, height, fps, bitrate_kbps, session_hz_, fps_val,
            codec_ == DS_CODEC_HEVC ? "hevc-main" : "h264-baseline");
    return true;
}

bool VTEncoder::encode(void* native_frame, int64_t timestamp_us,
                       std::function<void(const EncodedPacket&)> on_packet) {
    if (!session_) return false;

    CVPixelBufferRef pixel_buf = static_cast<CVPixelBufferRef>(native_frame);
    if (!pixel_buf) return false;

    auto* ctx = new VTEncodeContext{timestamp_us, std::move(on_packet)};

    CMTime pts = CMTimeMake(frame_index_++, session_hz_);

    // Force keyframe if requested.
    CFDictionaryRef frame_props = nullptr;
    const bool forced = keyframe_pending_.exchange(false);
    if (forced) {
        const void* keys[] = { kVTEncodeFrameOptionKey_ForceKeyFrame };
        const void* vals[] = { kCFBooleanTrue };
        frame_props = CFDictionaryCreate(
            kCFAllocatorDefault, keys, vals, 1,
            &kCFTypeDictionaryKeyCallBacks,
            &kCFTypeDictionaryValueCallBacks);
    }

    // Do NOT retain pixel_buf for sourceFrameRefcon — retaining it prevents
    // ScreenCaptureKit from recycling the buffer (queueDepth exhaustion).
    // VT internally retains what it needs for the hardware encode.
    OSStatus status = VTCompressionSessionEncodeFrame(
        session_, pixel_buf, pts, kCMTimeInvalid,
        frame_props, ctx, nullptr);

    if (frame_props) CFRelease(frame_props);

    if (status != noErr) {
        fprintf(stderr, "[vt] EncodeFrame failed: %d\n", (int)status);
        // Don't lose a keyframe request: the next frame carries it.
        if (forced) keyframe_pending_.store(true);
        delete ctx;
        return false;
    }

    return true;
}

void VTEncoder::output_callback(void* refcon,
                                void* source_frame_refcon,
                                OSStatus status,
                                VTEncodeInfoFlags /*info_flags*/,
                                CMSampleBufferRef sample_buf) {
    std::unique_ptr<VTEncodeContext> ctx(
        static_cast<VTEncodeContext*>(source_frame_refcon));

    auto* self = static_cast<VTEncoder*>(refcon);
    if (status != noErr || !sample_buf || !ctx || !ctx->on_packet) {
        fprintf(stderr, "[vt] output unavailable: %d\n", (int)status);
        self->keyframe_pending_.store(true);
        return;
    }

    // Keep config and picture together even when two submissions overlap.
    std::lock_guard<std::mutex> lock(self->encode_mutex_);
    auto& bytes = self->annex_b_buf_;
    CMBlockBufferRef block = CMSampleBufferGetDataBuffer(sample_buf);
    bytes.resize(block ? CMBlockBufferGetDataLength(block) : 0);
    bool key = false;
    if (bytes.empty() ||
        CMBlockBufferCopyDataBytes(block, 0, bytes.size(), bytes.data()) != noErr ||
        !convert_access_unit(bytes, self->codec_ == DS_CODEC_HEVC, key)) {
        fprintf(stderr, "[vt] invalid access unit\n");
        self->keyframe_pending_.store(true);
        return;
    }
    if (key || !self->config_sent_) {
        auto fmt = CMSampleBufferGetFormatDescription(sample_buf);
        if (!key || !fmt || !self->emit_config(fmt, ctx->capture_us, ctx->on_packet)) {
            self->keyframe_pending_.store(true);
            return;
        }
        self->config_sent_ = true;
    }
    ctx->on_packet({bytes.data(), bytes.size(), key, false, ctx->capture_us});
}

bool VTEncoder::emit_config(CMFormatDescriptionRef fmt,
                            int64_t timestamp_us,
                            const std::function<void(const EncodedPacket&)>& on_packet) {
    std::vector<uint8_t> config_data;

    int param_count = codec_ == DS_CODEC_HEVC ? 3 : 2;
    int extracted = 0;
    for (int i = 0; i < param_count; i++) {
        const uint8_t* param_ptr = nullptr;
        size_t param_len = 0;
        OSStatus status = noErr;
        if (codec_ == DS_CODEC_HEVC) {
            status = CMVideoFormatDescriptionGetHEVCParameterSetAtIndex(
                fmt, i, &param_ptr, &param_len, nullptr, nullptr);
        } else {
            status = CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
                fmt, i, &param_ptr, &param_len, nullptr, nullptr);
        }
        if (status == noErr && param_ptr && param_len > 0) {
            extracted++;
            config_data.insert(config_data.end(),
                               kAnnexBStartCode, kAnnexBStartCode + 4);
            config_data.insert(config_data.end(),
                               param_ptr, param_ptr + param_len);
        }
    }

    if (config_data.empty() || extracted < param_count) {
        // Incomplete parameter sets would leave the decoder unable to use the
        // keyframe that follows: skip it and make the next frame a keyframe.
        fprintf(stderr, "[vt] incomplete parameter sets (%d/%d), retrying on next frame\n",
                extracted, param_count);
        keyframe_pending_.store(true);
        return false;
    }

    EncodedPacket pkt;
    pkt.data         = config_data.data();
    pkt.size         = config_data.size();
    pkt.is_keyframe  = false;
    pkt.is_config    = true;
    pkt.timestamp_us = timestamp_us;
    on_packet(pkt);
    return true;
}

bool VTEncoder::set_bitrate(uint32_t bitrate_kbps) {
    if (!session_ || !bitrate_kbps || bitrate_kbps > INT32_MAX / (1000 * kClockScale)) return false;

    int32_t bitrate_bps = (int32_t)(bitrate_kbps * 1000 * kClockScale);
    CFNumberRef br = CFNumberCreate(kCFAllocatorDefault,
                                     kCFNumberSInt32Type, &bitrate_bps);
    OSStatus status = VTSessionSetProperty(session_,
        kVTCompressionPropertyKey_AverageBitRate, br);
    CFRelease(br);
    // Keep the burst budget in step with the bitrate the AIMD controller chose.
    apply_data_rate_limits(bitrate_bps);

    fprintf(stderr, "[vt] bitrate -> %u kbps%s\n", bitrate_kbps,
            status == noErr ? "" : " (rejected)");
    return status == noErr;
}

void VTEncoder::apply_data_rate_limits(int32_t bitrate_bps) {
    // 100 ms of real video spans 100 / kClockScale ms on the VT timeline.
    int64_t byte_limit = (int64_t)(bitrate_bps * 1.5 * 0.1 / (8 * kClockScale));
    double duration_s = 0.1 / kClockScale;
    CFNumberRef limit_bytes = CFNumberCreate(kCFAllocatorDefault,
        kCFNumberSInt64Type, &byte_limit);
    CFNumberRef limit_dur = CFNumberCreate(kCFAllocatorDefault,
        kCFNumberFloat64Type, &duration_s);
    CFNumberRef limits[] = { limit_bytes, limit_dur };
    CFArrayRef limit_array = CFArrayCreate(kCFAllocatorDefault,
        (const void**)limits, 2, &kCFTypeArrayCallBacks);
    VTSessionSetProperty(session_,
        kVTCompressionPropertyKey_DataRateLimits, limit_array);
    CFRelease(limit_array);
    CFRelease(limit_bytes);
    CFRelease(limit_dur);
}

bool VTEncoder::force_keyframe() {
    keyframe_pending_.store(true);
    return true;
}

void VTEncoder::shutdown() {
    if (session_) {
        VTCompressionSessionCompleteFrames(session_, kCMTimeInvalid);
        VTCompressionSessionInvalidate(session_);
        CFRelease(session_);
        session_ = nullptr;
        fprintf(stderr, "[vt] encoder shut down\n");
    }
}

} // namespace droidscreen
