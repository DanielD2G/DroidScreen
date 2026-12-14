#pragma once

#include <stdint.h>

// Serialized by the telemetry lock. The PTS starts over on reconnect, so
// only the monotonic SurfaceTexture timestamp can acknowledge a submission.
class FrontBufferSlot {
public:
    static constexpr int64_t timeout_us = 1000000;

    int64_t reserve(int64_t pts, int64_t now_us) {
        if (timestamp_ns_ && now_us - timestamp_ns_ / 1000 < timeout_us) return 0;
        pts_ = pts;
        timestamp_ns_ = now_us * 1000;
        return timestamp_ns_;
    }

    void cancel(int64_t pts) {
        if (pts_ == pts) reset();
    }

    bool complete(int64_t timestamp_ns, int64_t& pts) {
        if (!timestamp_ns_ || timestamp_ns != timestamp_ns_) return false;
        pts = pts_;
        reset();
        return true;
    }

    void reset() { timestamp_ns_ = 0; }

private:
    int64_t pts_ = 0;
    int64_t timestamp_ns_ = 0;
};
