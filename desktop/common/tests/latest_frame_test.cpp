#include "droidscreen/latest_frame.h"
#include <cassert>

using namespace droidscreen;

static CapturedFrame tracked(int& releases, int64_t timestamp) {
    CapturedFrame frame{};
    frame.timestamp_us = timestamp;
    frame.native_handle = &releases;
    frame.release_fn = [](void*, void* handle) { ++*static_cast<int*>(handle); };
    return frame;
}

int main() {
    int replaced = 0, consumed = 0, stopped = 0;
    {
        LatestFrame slot;
        assert(slot.empty());
        bool dropped = slot.put(tracked(replaced, 1));
        assert(!dropped);
        dropped = slot.put(tracked(consumed, 2));
        assert(dropped && replaced == 1 && slot.timestamp_us() == 2);
        auto live = slot.take();
        slot.clear();
        assert(slot.empty() && consumed == 0);
        live.release_fn(live.release_ctx, live.native_handle);
        slot.put(tracked(stopped, 3));
        slot.clear();
        slot.clear();
        assert(stopped == 1);
        slot.put(tracked(stopped, 4));
    }
    assert(stopped == 2 && replaced == 1 && consumed == 1);
}
