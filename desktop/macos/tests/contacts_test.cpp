#include "../src/touch/Contacts.h"
#include <cassert>

using namespace droidscreen::touch;

int main() {
    assert(contactExtent(0, 2606) == 1257);
    assert(contactExtent(1800, 2606) == 1800);
    assert(contactExtent(65535, 2606) == 3018);
    assert(contactExtent(0, 1629) == 2012);
    Contacts state;
    Report r;
    auto send = [&](uint8_t action, uint8_t id, uint16_t x = 0, uint16_t y = 0) {
        return state.update(action, id, x, y, 300, 200, r);
    };
    assert(!send(DS_TOUCH_MOVE, 0));
    assert(!send(DS_TOUCH_HOVER, 1));
    assert(send(DS_TOUCH_DOWN, 31, 65535, 32768));
    assert(r.id == inputID && r.count == 1);
    assert(r.contacts[0].flags == touching && r.contacts[0].id == 1);
    assert(r.contacts[0].x == 32767 && r.contacts[0].y == 16384);
    assert(r.contacts[0].width == 150 && r.contacts[0].height == 100);
    assert(!send(DS_TOUCH_DOWN, 31));
    assert(send(DS_TOUCH_DOWN, 0));
    assert(send(DS_TOUCH_MOVE, 0, 100, 200));
    assert(r.count == 2 && r.contacts[0].x == 32767 && r.contacts[1].id == 2);
    assert(send(DS_TOUCH_CANCEL, 31));
    assert(r.contacts[0].flags == confidence && r.contacts[0].x == 32767);
    assert(send(DS_TOUCH_MOVE, 0));
    assert(r.count == 1 && r.contacts[0].id == 2);
    assert(send(DS_TOUCH_UP, 0));
    assert(r.contacts[0].flags == confidence);
    assert(!send(DS_TOUCH_UP, 0));
    for (int i = 0; i < capacity; ++i) assert(send(DS_TOUCH_DOWN, i));
    assert(!send(DS_TOUCH_DOWN, capacity));
    assert(send(DS_TOUCH_CANCEL_ALL, 0));
    assert(r.count == capacity);
    for (auto& c : r.contacts) assert(c.flags == confidence);
    assert(!send(DS_TOUCH_CANCEL_ALL, 0));
    assert(send(DS_TOUCH_DOWN, 0) && r.contacts[0].id == 1);
}
