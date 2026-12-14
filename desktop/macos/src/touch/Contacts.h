#pragma once
#include "droidscreen/touch.h"
#include <array>
#include <algorithm>
#include <cstdint>
#include <vector>

namespace droidscreen::touch {

// Keep HID identifiers stable and small even when Android recycles arbitrary
// pointer IDs. The report contains every current contact, including liftoffs.
constexpr uint8_t capacity = 10;
constexpr uint8_t inputID = 1, featureID = 2;
constexpr uint8_t confidence = 4, touching = confidence | 3;
#pragma pack(push, 1)
struct Contact {
    uint8_t flags, id;
    uint16_t x, y, width, height;
};
struct Report {
    uint8_t id = inputID;
    Contact contacts[capacity]{};
    uint8_t count = 0;
};
#pragma pack(pop)
static_assert(sizeof(Contact) == 10 && sizeof(Report) == 102);

// Normalize the footprint in the HID descriptor's physical units (0.1 mm).
// Bound tiny or missing Android axes and overreported touch diameters.
inline uint16_t contactExtent(uint16_t fraction, uint16_t panelTenths) {
    const auto normalized = [=](unsigned tenths) {
        return (tenths * 65535u + panelTenths / 2) / panelTenths;
    };
    return static_cast<uint16_t>(std::min(65535u,
        std::clamp<unsigned>(fraction, normalized(50), normalized(120))));
}

class Contacts {
    struct Slot {
        bool active;
        uint8_t pointer;
        Contact contact;
    };
    std::array<Slot, capacity> slots_{};
public:
    bool update(uint8_t action, uint8_t pointer, uint16_t x, uint16_t y,
                uint16_t major, uint16_t minor, Report& out) {
        out = Report{};
        const bool cancel = action == DS_TOUCH_CANCEL_ALL;
        if (!cancel) {
            if (action > DS_TOUCH_CANCEL) return false;
            Slot* slot = nullptr;
            Slot* free = nullptr;
            for (auto& s : slots_) {
                if (s.active && s.pointer == pointer) slot = &s;
                if (!s.active && !free) free = &s;
            }
            if (action == DS_TOUCH_DOWN) {
                if (slot || !free) return false;
                slot = free;
                slot->pointer = pointer;
                slot->active = true;
                slot->contact.id = static_cast<uint8_t>(slot - slots_.data() + 1);
            }
            if (!slot) return false;
            auto& finger = slot->contact;
            if (action != DS_TOUCH_CANCEL) {
                finger.x = x >> 1;
                finger.y = y >> 1;
                if (major) finger.width = major >> 1;
                if (minor) finger.height = minor >> 1;
            }
            finger.flags = action == DS_TOUCH_UP || action == DS_TOUCH_CANCEL
                ? confidence : touching;
        }
        for (auto& s : slots_) {
            if (!s.active) continue;
            if (cancel) s.contact.flags = confidence;
            out.contacts[out.count++] = s.contact;
            if (s.contact.flags == confidence) s = {};
        }
        return out.count != 0;
    }
};

// USB HID Digitizers / Touch Screen. Each logical Finger has three switches,
// a contact identifier, and four absolute fields in tenths of a millimetre.
inline std::vector<uint8_t> descriptor(uint16_t width, uint16_t height) {
    std::vector<uint8_t> data;
    auto emit = [&](std::initializer_list<uint8_t> items) {
        data.insert(data.end(), items);
    };
    emit({0x05, 0x0d, 0x09, 0x04, 0xa1, 0x01, 0x85, inputID, 0x15, 0x00});
    for (unsigned i = 0; i < capacity; ++i) {
        emit({0x09, 0x22, 0xa1, 0x02, 0xa4, // Finger, save global state
              0x09, 0x42, 0x09, 0x32, 0x09, 0x47, // tip, range, confidence
              0x25, 1, 0x75, 1, 0x95, 3, 0x81, 2,
              0x95, 5, 0x81, 3, // reserved bits
              0x09, 0x51, 0x25, capacity, 0x75, 8, 0x95, 1, 0x81, 2,
              0x75, 16, 0x26, 0xff, 0x7f, 0x65, 0x11, 0x55, 0x0e});
        auto axis = [&](uint8_t page, uint8_t usage, uint16_t span) {
            emit({0x05, page, 0x09, usage, 0x46, uint8_t(span), uint8_t(span >> 8), 0x81, 2});
        };
        axis(1, 0x30, width);
        axis(1, 0x31, height);
        axis(0x0d, 0x48, width);
        axis(0x0d, 0x49, height);
        emit({0xb4, 0xc0}); // restore global state, end Finger
    }
    emit({0x75, 8, 0x95, 1, 0x25, capacity, 0x09, 0x54, 0x81, 2,
          0x85, featureID, 0x09, 0x55, 0xb1, 2, 0xc0});
    return data;
}
} // namespace droidscreen::touch
