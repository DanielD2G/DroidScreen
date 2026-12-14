#pragma once

#include "droidscreen/capturer.h"
#include <optional>

namespace droidscreen {

// Single-owner handoff. Callers serialize access with the capture mutex.
// Taking the frame transfers its release obligation to the encode thread.
class LatestFrame {
    std::optional<CapturedFrame> pending_;
public:
    LatestFrame() = default;
    LatestFrame(const LatestFrame&) = delete;
    LatestFrame& operator=(const LatestFrame&) = delete;
    ~LatestFrame() { clear(); }

    bool put(const CapturedFrame& frame) {
        const bool replaced = pending_.has_value();
        clear();
        pending_ = frame;
        return replaced;
    }
    void clear() {
        if (!pending_) return;
        auto frame = take();
        if (frame.native_handle && frame.release_fn)
            frame.release_fn(frame.release_ctx, frame.native_handle);
    }
    CapturedFrame take() {
        auto frame = pending_.value();
        pending_.reset();
        return frame;
    }
    bool empty() const { return !pending_; }
    int64_t timestamp_us() const { return pending_.value().timestamp_us; }
};

} // namespace droidscreen
