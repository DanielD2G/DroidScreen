#include "../../main/cpp/front_buffer_slot.h"
#include <cassert>

int main() {
    FrontBufferSlot slot;
    int64_t pts = -1;
    assert(!slot.complete(0, pts));
    const auto first = slot.reserve(0, 100);
    assert(first == 100000);
    assert(!slot.reserve(1, 200));
    slot.cancel(1);
    assert(slot.complete(first, pts) && pts == 0);
    assert(!slot.complete(first, pts));

    const auto failed = slot.reserve(2, 300);
    slot.cancel(2);
    assert(!slot.complete(failed, pts));
    const auto old = slot.reserve(3, 400);
    const auto fresh = slot.reserve(4, 400 + FrontBufferSlot::timeout_us);
    assert(fresh && !slot.complete(old, pts));
    assert(slot.complete(fresh, pts) && pts == 4);

    const auto previousSession = slot.reserve(0, 2000000);
    slot.reset();
    const auto nextSession = slot.reserve(0, 2000001);
    assert(!slot.complete(previousSession, pts));
    assert(slot.complete(nextSession, pts) && pts == 0);
}
