/*
 * DroidScreen - H.264/HEVC hardware decoder using Android NDK MediaCodec
 *
 * Two operation modes, chosen per codec (never mixed):
 *   - Sync (Qualcomm): the feed thread dequeues input buffers; a dedicated
 *     output thread owned by the decoder is the only caller of
 *     dequeueOutputBuffer/releaseOutputBuffer.
 *   - Async (others): MediaCodec callbacks; the decode thread drains outputs.
 */

#ifndef DROIDSCREEN_DECODER_H
#define DROIDSCREEN_DECODER_H

#include <android/native_window.h>
#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

/*
 * Callback invoked when the decoder has work to do (input or output ready).
 * Used to wake the decode thread from its wait instead of polling.
 */
typedef void (*decoder_wakeup_fn)(void *userdata);

// Reserve the SurfaceTexture slot before release. Zero means discard.
// A rejected release cancels its reservation with submit=false.
typedef int64_t (*decoder_output_fn)(int64_t pts_us, bool submit);

typedef struct DecoderContext DecoderContext;

typedef struct {
    int  codec_id;
    bool direct_submit;
    bool has_android_low_latency;
    bool is_qcom_c2;
    bool is_qcom_omx;
} DecoderVendorHints;

/*
 * Create a decoder context. Does NOT configure the codec yet.
 * The window is retained (ref-counted by caller).
 * Returns NULL on failure.
 */
DecoderContext* decoder_create(ANativeWindow *window,
                               const char *mime,
                               const char *codec_name,
                               const DecoderVendorHints *hints);

/*
 * Set a wakeup callback. Must be called BEFORE decoder_configure.
 * The callback is invoked from MediaCodec's internal thread when
 * input or output buffers become available (async mode only).
 */
void decoder_set_wakeup(DecoderContext *ctx, decoder_wakeup_fn fn, void *userdata);

void decoder_set_output(DecoderContext *ctx, decoder_output_fn output);

/*
 * Configure and start the codec for the given resolution. Async callbacks
 * for non-Qualcomm codecs; sync mode starts the output thread.
 * Returns 0 on success, -1 on error.
 */
int decoder_configure(DecoderContext *ctx, int width, int height, int fps);

/*
 * Returns true if the decoder is operating in async callback mode.
 */
bool decoder_is_async(DecoderContext *ctx);

/*
 * Sync mode: dequeue an input buffer, waiting up to timeout_us (the output
 * thread frees buffers concurrently). Blocking MediaCodec call: never call it
 * while holding a lock other threads need.
 * Returns the index, or -1 if none became available.
 */
int32_t decoder_dequeue_input(DecoderContext *ctx, int64_t timeout_us);

/*
 * Copy a NAL unit into a dequeued input buffer and queue it (both modes;
 * async indices come from onAsyncInputAvailable via decoder_pop_input).
 * Returns 0 on success, -1 on error.
 */
int decoder_feed_index(DecoderContext *ctx, int32_t index,
                       const uint8_t *nal_data, size_t nal_len,
                       int64_t timestamp_us, uint32_t flags);

/*
 * Pop an available input buffer index (async mode).
 * Returns a valid index >= 0, or -1 if none available.
 */
int32_t decoder_pop_input(DecoderContext *ctx);

/*
 * Async mode only: drain the output queue filled by the callbacks.
 * Offer only the latest output to the front buffer. Returns 1 when the
 * queue was drained, even if the texture slot was busy.
 * Sync mode returns 0 (the output thread owns the outputs).
 */
int decoder_drain(DecoderContext *ctx);

/*
 * Stop and destroy the decoder. Stops, wakes and joins the sync output thread
 * first, then stops and deletes the codec. The caller must make sure no other
 * thread is still inside a decoder_* call.
 */
void decoder_destroy(DecoderContext *ctx);

#ifdef __cplusplus
}
#endif

#endif /* DROIDSCREEN_DECODER_H */
