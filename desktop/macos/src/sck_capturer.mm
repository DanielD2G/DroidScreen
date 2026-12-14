/*
 * DroidScreen macOS - ScreenCaptureKit capturer implementation
 */

#import "sck_capturer.h"

#import <ScreenCaptureKit/ScreenCaptureKit.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#import <dispatch/dispatch.h>

#include <algorithm>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <vector>

static int64_t steady_now_us() {
    auto tp = std::chrono::steady_clock::now();
    return std::chrono::duration_cast<std::chrono::microseconds>(
        tp.time_since_epoch()).count();
}

// The per-frame motion score only feeds the [quality] diagnostic log, and it
// locks the IOSurface for a CPU read on every frame. Opt in with
// DROIDSCREEN_MOTION_DIAG=1.
static bool motion_diagnostics_enabled() {
    static const bool enabled = getenv("DROIDSCREEN_MOTION_DIAG") != nullptr;
    return enabled;
}

// Serial, user-interactive queue for SCK sample delivery: frames are handled
// one at a time and in order (a global queue is concurrent).
static dispatch_queue_t sck_output_queue() {
    static dispatch_queue_t queue = dispatch_queue_create(
        "com.droidscreen.sck.output",
        dispatch_queue_attr_make_with_qos_class(
            DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0));
    return queue;
}

static void release_cv_pixel_buffer(void* /*release_ctx*/, void* native_handle) {
    if (!native_handle) return;
    CVPixelBufferRelease(static_cast<CVPixelBufferRef>(native_handle));
}

// ---------------------------------------------------------------------------
// Objective-C delegate that bridges SCStreamOutput to the C++ callback
// ---------------------------------------------------------------------------

@interface SCKCapturerDelegate : NSObject <SCStreamOutput, SCStreamDelegate> {
    std::vector<uint8_t> _motionSample;
    std::vector<uint8_t> _previousMotionSample;
}
@property (nonatomic, assign) droidscreen::SCKCapturer* owner;
@property (nonatomic, strong) id<NSObject> activity;

@end

@implementation SCKCapturerDelegate

- (void)stream:(SCStream *)stream didStopWithError:(NSError *)error {
    (void)stream;
    NSString* message = error.localizedDescription ?: @"ScreenCaptureKit stream stopped";
    // Serialize delegate errors with delivery and owner detachment.
    dispatch_async(sck_output_queue(), ^{
        if (self.owner) self.owner->handle_stream_error(message.UTF8String);
    });
}

- (float)measureMotionScore:(CVPixelBufferRef)pixelBuf {
    if (!pixelBuf || CVPixelBufferGetPlaneCount(pixelBuf) == 0) {
        return 0.0f;
    }

    CVReturn lockStatus =
        CVPixelBufferLockBaseAddress(pixelBuf, kCVPixelBufferLock_ReadOnly);
    if (lockStatus != kCVReturnSuccess) {
        return 0.0f;
    }

    const uint8_t* yPlane =
        static_cast<const uint8_t*>(CVPixelBufferGetBaseAddressOfPlane(pixelBuf, 0));
    size_t yStride = CVPixelBufferGetBytesPerRowOfPlane(pixelBuf, 0);
    size_t yWidth = CVPixelBufferGetWidthOfPlane(pixelBuf, 0);
    size_t yHeight = CVPixelBufferGetHeightOfPlane(pixelBuf, 0);
    if (!yPlane || yWidth == 0 || yHeight == 0 || yStride == 0) {
        CVPixelBufferUnlockBaseAddress(pixelBuf, kCVPixelBufferLock_ReadOnly);
        return 0.0f;
    }

    constexpr size_t kGridW = 64;
    constexpr size_t kGridH = 36;
    _motionSample.resize(kGridW * kGridH);
    for (size_t gy = 0; gy < kGridH; gy++) {
        size_t y = std::min(yHeight - 1, (gy * yHeight) / kGridH);
        const uint8_t* row = yPlane + y * yStride;
        for (size_t gx = 0; gx < kGridW; gx++) {
            size_t x = std::min(yWidth - 1, (gx * yWidth) / kGridW);
            _motionSample[gy * kGridW + gx] = row[x];
        }
    }

    CVPixelBufferUnlockBaseAddress(pixelBuf, kCVPixelBufferLock_ReadOnly);

    float score = 0.0f;
    if (_previousMotionSample.size() == _motionSample.size()) {
        uint64_t totalDiff = 0;
        for (size_t i = 0; i < _motionSample.size(); i++) {
            int diff = (int)_motionSample[i] - (int)_previousMotionSample[i];
            totalDiff += (uint64_t)(diff < 0 ? -diff : diff);
        }
        score = (float)((double)totalDiff / (double)_motionSample.size());
    }

    _previousMotionSample = _motionSample;
    return score;
}

- (void)stream:(SCStream *)stream
    didOutputSampleBuffer:(CMSampleBufferRef)sampleBuffer
                   ofType:(SCStreamOutputType)type {

    if (type != SCStreamOutputTypeScreen) return;
    if (!_owner) return;

    const int64_t arrival_us = steady_now_us();

    // A status describes the compositor update, not the presence of pixels.
    // Forward every usable image. Empty notifications never consume a slot.
    if (!CMSampleBufferIsValid(sampleBuffer) || !CMSampleBufferDataIsReady(sampleBuffer)) return;
    CVPixelBufferRef pixelBuf = CMSampleBufferGetImageBuffer(sampleBuffer);
    if (!pixelBuf) return;
    float motionScore = motion_diagnostics_enabled()
        ? [self measureMotionScore:pixelBuf] : 0.0f;

    // Retain the pixel buffer so it survives beyond this callback.
    // The pipeline must release it after encoding.
    CVPixelBufferRetain(pixelBuf);

    droidscreen::CapturedFrame frame;
    frame.native_handle = pixelBuf;
    frame.release_ctx = nullptr;
    frame.release_fn = release_cv_pixel_buffer;
    frame.width  = (uint32_t)CVPixelBufferGetWidth(pixelBuf);
    frame.height = (uint32_t)CVPixelBufferGetHeight(pixelBuf);
    // Arrival time (taken before any per-frame work) is both the PTS source
    // and the telemetry anchor. SCK's DisplayTime is not usable as an anchor:
    // on the virtual display it lands up to ~13 ms AFTER the frame reaches us
    // (a presentation target, not when the compositor produced the frame).
    frame.timestamp_us = arrival_us;
    frame.display_time_us = arrival_us;
    frame.is_idle = false;
    frame.motion_score = motionScore;

    _owner->deliver_frame(frame);
}

@end

// ---------------------------------------------------------------------------
// C++ implementation
// ---------------------------------------------------------------------------

namespace droidscreen {

void SCKCapturer::deliver_frame(const CapturedFrame& frame) {
    if (running_.load() && on_frame_) {
        on_frame_(frame);
        return;
    }

    if (frame.native_handle && frame.release_fn) {
        CapturedFrame releasable = frame;
        frame.release_fn(releasable.release_ctx, releasable.native_handle);
    }
}

void SCKCapturer::handle_stream_error(const char* message) {
    if (!running_.exchange(false)) {
        return;
    }
    fprintf(stderr, "[sck] stream stopped with error: %s\n",
            message ? message : "unknown");
    fflush(stderr);
    if (on_error_) {
        on_error_(message ? message : "ScreenCaptureKit stream stopped");
    }
}

SCKCapturer::SCKCapturer() = default;

SCKCapturer::~SCKCapturer() {
    stop();
}

bool SCKCapturer::init_with_display_id(uint32_t cg_display_id,
                                       uint32_t capture_width,
                                       uint32_t capture_height,
                                       uint32_t target_fps) {
    return configure(true, cg_display_id, capture_width, capture_height, target_fps);
}

bool SCKCapturer::init(uint32_t display_index) {
    return configure(false, display_index, 0, 0, 60);
}

bool SCKCapturer::configure(bool by_id, uint32_t display, uint32_t width,
                            uint32_t height, uint32_t fps) {
    if (!fps || fps > INT32_MAX / 10) return false;
    stop();
    // Discovery may complete after timeout. Only block-owned state is touched.
    __block SCDisplay* selected = nil;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    [SCShareableContent getShareableContentExcludingDesktopWindows:YES
        onScreenWindowsOnly:YES completionHandler:^(SCShareableContent* content, NSError* error) {
            if (error) {
                fprintf(stderr, "[sck] discovery failed: %s\n", error.localizedDescription.UTF8String);
            } else if (by_id) {
                for (SCDisplay* candidate in content.displays) {
                    if (candidate.displayID == display) {
                        selected = candidate;
                        break;
                    }
                }
            } else if (display < content.displays.count) {
                selected = content.displays[display];
            }
            dispatch_semaphore_signal(done);
        }];
    if (dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 10LL * NSEC_PER_SEC))
        || !selected) {
        fprintf(stderr, "[sck] display %u unavailable (%s)\n", display, by_id ? "ID" : "index");
        return false;
    }

    // Pin the resolved ID on restart even if macOS reorders the displays.
    display_id_ = selected.displayID;
    configured_capture_width_ = width;
    configured_capture_height_ = height;
    configured_target_fps_ = fps;
    width_ = width ? width : selected.width;
    height_ = height ? height : selected.height;

    SCContentFilter* filter = [[SCContentFilter alloc] initWithDisplay:selected
                                              excludingApplications:@[] exceptingWindows:@[]];
    SCStreamConfiguration* config = [SCStreamConfiguration new];
    config.width = width_;
    config.height = height_;
    config.showsCursor = YES;
    config.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange;
    config.colorMatrix = kCVImageBufferYCbCrMatrix_ITU_R_709_2;
    config.colorSpaceName = kCGColorSpaceITUR_709;
    if (@available(macOS 14.0, *)) {
        config.captureResolution = SCCaptureResolutionBest;
        config.preservesAspectRatio = YES;
    }
    // The virtual display runs at least at 120 Hz. Leave 10% between
    // compositor ticks and the SCK limiter so clock jitter cannot skip a tick.
    const uint32_t refresh = std::max(120u, fps);
    config.minimumFrameInterval = CMTimeMake(9, 10 * refresh);
    config.queueDepth = 8; // recyclable surfaces, independent of encode backlog
    delegate_ = [SCKCapturerDelegate new];
    delegate_.owner = this;
    stream_ = [[SCStream alloc] initWithFilter:filter configuration:config delegate:delegate_];
    NSError* error = nil;
    if (![stream_ addStreamOutput:delegate_ type:SCStreamOutputTypeScreen
              sampleHandlerQueue:sck_output_queue() error:&error]) {
        fprintf(stderr, "[sck] cannot attach output: %s\n",
                error ? error.localizedDescription.UTF8String : "no stream");
        stop();
        return false;
    }
    fprintf(stderr, "[sck] display=%u %ux%u NV12 target=%u interval=%.3fms depth=%ld\n",
            display_id_, width_, height_, fps, CMTimeGetSeconds(config.minimumFrameInterval)*1000,
            (long)config.queueDepth);
    return true;
}

bool SCKCapturer::start(std::function<void(const CapturedFrame&)> on_frame) {
    if (!stream_ || !on_frame || running_.load()) return false;
    on_frame_ = std::move(on_frame);
    if (configured_target_fps_ >= 120) {
        delegate_.activity = [NSProcessInfo.processInfo beginActivityWithOptions:
            NSActivityLatencyCritical | NSActivityUserInitiatedAllowingIdleSystemSleep
            reason:@"Streaming a high-refresh display"];
    }
    running_.store(true);

    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    __block bool ok = false;

    [stream_ startCaptureWithCompletionHandler:^(NSError * _Nullable error) {
        if (error) {
            fprintf(stderr, "[sck] startCapture failed: %s\n",
                    [[error localizedDescription] UTF8String]);
        } else {
            ok = true;
        }
        dispatch_semaphore_signal(sem);
    }];

    dispatch_time_t timeout = dispatch_time(DISPATCH_TIME_NOW, 10LL * NSEC_PER_SEC);
    if (dispatch_semaphore_wait(sem, timeout) != 0) {
        fprintf(stderr, "[sck] startCapture timed out (10s)\n");
        stop();
        return false;
    }

    if (!ok || !running_.load()) {
        stop();
        return false;
    }
    fprintf(stderr, "[sck] capture started\n");
    return true;
}

bool SCKCapturer::restart(std::function<void(const CapturedFrame&)> on_frame) {
    return display_id_ && init_with_display_id(display_id_, configured_capture_width_,
                                               configured_capture_height_, configured_target_fps_)
        && start(std::move(on_frame));
}

void SCKCapturer::set_error_callback(std::function<void(const char*)> on_error) {
    on_error_ = std::move(on_error);
}

void SCKCapturer::stop() {
    const bool active = running_.exchange(false);
    if (!delegate_) return;
    // Drain outstanding deliveries before destroying the callback. A late
    // error or sample retains only the detached delegate, never the pipeline.
    SCKCapturerDelegate* output = delegate_;
    dispatch_sync(sck_output_queue(), ^{ output.owner = nullptr; });
    if (output.activity) {
        [NSProcessInfo.processInfo endActivity:output.activity];
        output.activity = nil;
    }
    on_frame_ = nullptr;
    if (active) {
        dispatch_semaphore_t stopped = dispatch_semaphore_create(0);
        [stream_ stopCaptureWithCompletionHandler:^(NSError* error) {
            if (error) fprintf(stderr, "[sck] stop: %s\n", error.localizedDescription.UTF8String);
            dispatch_semaphore_signal(stopped);
        }];
        if (dispatch_semaphore_wait(stopped, dispatch_time(DISPATCH_TIME_NOW, 2LL * NSEC_PER_SEC))) {
            fprintf(stderr, "[sck] stop completion timed out\n");
        }
    }
    stream_ = nil;
    delegate_ = nil;
}

} // namespace droidscreen
