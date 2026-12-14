// Native HID touchscreen and Wacom-compatible pen input.
#pragma once

#include "droidscreen/touch_injector.h"

#include <CoreGraphics/CoreGraphics.h>

#include <atomic>
#include <chrono>
#include <memory>
#include <cstdint>
#include <future>
#include <mutex>
#include <thread>

namespace droidscreen {

class MacTouchInjector : public TouchInjector {
public:
    MacTouchInjector();
    ~MacTouchInjector() override;

    bool init(uint32_t w, uint32_t h,
              int32_t ox = 0, int32_t oy = 0) override;

    bool init_pen();

    /// Set the target display.  map_to_screen() uses its CGDisplayBounds,
    /// cached and refreshed after every display reconfiguration (HiDPI,
    /// scaling, resolution or arrangement changes).
    void set_display_id(CGDirectDisplayID did);

    bool inject_touch(uint8_t action, uint8_t ptr_id,
                      uint16_t x, uint16_t y, uint16_t pressure,
                      uint16_t touch_major, uint16_t touch_minor,
                      uint16_t orientation, uint32_t timestamp_ms) override;
    bool inject_pen(uint8_t action, uint8_t ptr_id,
                    uint8_t tool_type, uint32_t buttons,
                    uint16_t x, uint16_t y, uint16_t pressure,
                    uint16_t distance, uint16_t tilt,
                    uint16_t rotation) override;
    void shutdown() override;

private:
    // ------- Wacom-compatible constants (for Adobe interop) -------
    // Capability mask tells apps which tablet fields are valid.
    // Derived from Wacom SDK Wacom.h kTransducer*BitMask values.
    static constexpr int64_t kCapabilityMask =
        0x001 /* deviceId */ | 0x002 /* absX */ | 0x004 /* absY */ |
        0x040 /* buttons */ | 0x080 /* tiltX */ | 0x100 /* tiltY */ |
        0x400 /* pressure */;  // = 0x5C7

    static constexpr int64_t kVendorPointerType = 0x0802; // General Stylus
    static constexpr int64_t kDeviceId = 0xD50D;          // "DroidScreen"

    static constexpr int kProximityRefreshMs = 200;

    // ------- Display -------
    CGDirectDisplayID display_id_ = 0;

    // CGDisplayBounds of display_id_, read under mutex_. The reconfiguration
    // callback only clears bounds_valid_; the next event re-reads the bounds.
    mutable CGRect bounds_cache_ = CGRectZero;
    mutable std::atomic<bool> bounds_valid_{false};
    std::atomic<bool> mode_dirty_{true};
    bool reconfig_registered_ = false;
    static void display_reconfigured(CGDirectDisplayID display,
                                     CGDisplayChangeSummaryFlags flags,
                                     void* user_info);

    struct NativeTouch;
    std::unique_ptr<NativeTouch> native_;

    // ------- Pen state -------
    bool pen_in_proximity_ = false;
    bool pen_down_ = false;
    uint8_t pen_tool_type_ = 0;
    CGPoint last_pen_pos_ = {0, 0};
    std::chrono::steady_clock::time_point last_proximity_time_;

    // ------- Cursor return -------
    // saved_cursor_ is written before cursor_saved_ is set (release) and
    // read after it is cleared (acquire), so the tap never takes mutex_.
    CGPoint saved_cursor_ = {0, 0};
    std::atomic<bool> cursor_saved_{false};
    // The pen tip is down: the physical mouse must not yank
    // the cursor out of a gesture in progress.
    std::atomic<bool> input_busy_{false};
    CFMachPortRef cursor_tap_ = nullptr;
    CFRunLoopRef cursor_tap_loop_ = nullptr;
    std::thread cursor_tap_thread_;

    void save_cursor_locked();
    void update_busy_locked();
    void restore_cursor(CGEventRef ev, bool has_delta);
    void cursor_tap_loop(std::promise<CFRunLoopRef>* ready);
    static CGEventRef cursor_tap_callback(CGEventTapProxy proxy,
                                          CGEventType type,
                                          CGEventRef event, void* user_info);

    // ------- Shared -------
    CGEventSourceRef event_source_ = nullptr;
    std::mutex mutex_;

    CGPoint map_to_screen(uint16_t x_frac, uint16_t y_frac) const;

    void post_proximity_event(bool entering, uint8_t tool_type);
    void post_tablet_mouse_event(CGEventType type, CGPoint pos,
                                 double pressure, double tilt_x,
                                 double tilt_y, double rotation,
                                 int buttons);

    void release_all_pen_locked();
};

} // namespace droidscreen
