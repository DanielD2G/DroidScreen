#import "touch/TouchService.h"
#import "touch_injector_mac.h"

#import <AppKit/AppKit.h>

extern "C" {
#include "droidscreen/touch.h"
}

#include <algorithm>
#include <cmath>
#include <cstdio>

static constexpr uint8_t kTouchDown       = 0;
static constexpr uint8_t kTouchMove       = 1;
static constexpr uint8_t kTouchUp         = 2;
static constexpr uint8_t kTouchCancel     = 3;
static constexpr uint8_t kTouchHover      = 4;
static constexpr uint8_t kTouchHoverLeave = 5;
static constexpr uint8_t kTouchButtonOnly = 6;
static constexpr uint8_t kTouchCancelAll  = 7;
namespace droidscreen {

struct MacTouchInjector::NativeTouch {
    uint32_t maxWidth = 0, maxHeight = 0;
    uint32_t pixelsWide = 0, pixelsHigh = 0;
    NSXPCConnection* link = nil;
    std::shared_ptr<std::atomic_bool> alive = std::make_shared<std::atomic_bool>(true);
    ~NativeTouch() { [link invalidate]; }
};

// Called on the stream queue. WindowServer binds the digitizer asynchronously.
bool MacTouchInjector::init(uint32_t maxWidth, uint32_t maxHeight, int32_t, int32_t) {
    std::lock_guard<std::mutex> lock(mutex_);
    native_.reset();
    if (@available(macOS 27.0, *)) {
        const auto display = display_id_;
        NSString* requirement = DSRequirement(DS_TOUCH_SERVICE);
        if (!maxWidth || !maxHeight || !display || !requirement.length || NSThread.isMainThread) return false;
        CFUUIDRef uuid = CGDisplayCreateUUIDFromDisplayID(display);
        if (!uuid) return false;
        NSString* identifier = CFBridgingRelease(CFUUIDCreateString(nullptr, uuid));
        CFRelease(uuid);
        CGSize mm = CGDisplayScreenSize(display);
        auto span = [](double value) { return uint16_t(std::clamp(round(value * 10), 1., 32767.)); };

        auto session = std::make_unique<NativeTouch>();
        session->maxWidth = maxWidth;
        session->maxHeight = maxHeight;
        mode_dirty_.store(true);
        auto alive = session->alive;
        NSXPCConnection* link = [[NSXPCConnection alloc] initWithServiceName:DS_TOUCH_SERVICE];
        session->link = link;
        [link setCodeSigningRequirement:requirement];
        link.remoteObjectInterface = [NSXPCInterface interfaceWithProtocol:@protocol(DSTouchService)];
        link.invalidationHandler = ^{ alive->store(false); };
        __weak NSXPCConnection* weakLink = link;
        link.interruptionHandler = ^{
            alive->store(false);
            [weakLink invalidate];
        };
        [link resume];
        auto ready = dispatch_semaphore_create(0);
        __block BOOL attached = NO;
        id<DSTouchService> service = [link remoteObjectProxyWithErrorHandler:^(NSError* error) {
            NSLog(@"[touch] Cannot attach digitizer: %@", error);
            dispatch_semaphore_signal(ready);
        }];
        [service attachDisplay:identifier width:span(mm.width) height:span(mm.height) reply:^(BOOL ok) {
            attached = ok;
            dispatch_semaphore_signal(ready);
        }];
        if (dispatch_semaphore_wait(ready, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC))
            || !attached) return false;

        auto deadline = dispatch_time(DISPATCH_TIME_NOW, 1500 * NSEC_PER_MSEC);
        while (alive->load()) {
            __block BOOL bound = NO;
            dispatch_async(dispatch_get_main_queue(), ^{
                for (NSScreen* screen in NSScreen.screens) {
                    if ([screen.deviceDescription[@"NSScreenNumber"] unsignedIntValue] == display) {
                        bound = (screen.touchCapabilities & NSScreenTouchCapabilitiesMultiTouch) != 0;
                        break;
                    }
                }
                dispatch_semaphore_signal(ready);
            });
            if (dispatch_semaphore_wait(ready, deadline)) break;
            if (bound) {
                native_ = std::move(session);
                NSLog(@"[touch] Native multitouch ready on display %u", display);
                return true;
            }
            std::this_thread::sleep_for(std::chrono::milliseconds(50));
        }
        NSLog(@"[touch] WindowServer did not bind digitizer to %@", identifier);
    }
    return false;
}

bool MacTouchInjector::inject_touch(uint8_t action, uint8_t pointer, uint16_t x, uint16_t y,
                                    uint16_t, uint16_t major, uint16_t minor, uint16_t, uint32_t) {
    std::lock_guard<std::mutex> lock(mutex_);
    if (!native_ || !native_->alive->load()) return false;
    @autoreleasepool {
        // WindowServer interprets the active mode as a subrectangle of the
        // virtual panel's maximum framebuffer, even on a Retina display.
        auto& panel = *native_;
        if (mode_dirty_.exchange(false)) {
            CGDisplayModeRef mode = CGDisplayCopyDisplayMode(display_id_);
            if (!mode) {
                mode_dirty_.store(true);
                return false;
            }
            panel.pixelsWide = CGDisplayModeGetPixelWidth(mode);
            panel.pixelsHigh = CGDisplayModeGetPixelHeight(mode);
            CGDisplayModeRelease(mode);
        }
        auto scale = [](uint16_t value, uint32_t active, uint32_t maximum) {
            return uint16_t(uint64_t(value) * std::min(active, maximum) / maximum);
        };
        x = scale(x, panel.pixelsWide, panel.maxWidth);
        y = scale(y, panel.pixelsHigh, panel.maxHeight);
        // Width and height describe physical contact, independent of the mode.
        id<DSTouchService> service = native_->link.remoteObjectProxy;
        [service contact:action pointer:pointer x:x y:y major:major minor:minor];
    }
    return true;
}

MacTouchInjector::MacTouchInjector() = default;

MacTouchInjector::~MacTouchInjector() {
    shutdown();
}

bool MacTouchInjector::init_pen() {
    std::lock_guard<std::mutex> lock(mutex_);

    pen_in_proximity_ = false;
    pen_down_ = false;
    pen_tool_type_ = DS_TOUCH_TOOL_UNKNOWN;
    last_proximity_time_ = std::chrono::steady_clock::now();

    if (event_source_) {
        CFRelease(event_source_);
    }
    event_source_ = CGEventSourceCreate(kCGEventSourceStatePrivate);
    if (!event_source_) {
        fprintf(stderr, "[touch] CGEventSourceCreate failed\n");
        return false;
    }

    cursor_saved_.store(false, std::memory_order_relaxed);
    input_busy_.store(false, std::memory_order_relaxed);
    if (!cursor_tap_thread_.joinable()) {
        std::promise<CFRunLoopRef> ready;
        std::future<CFRunLoopRef> loop = ready.get_future();
        cursor_tap_thread_ = std::thread(&MacTouchInjector::cursor_tap_loop, this, &ready);
        cursor_tap_loop_ = loop.get();
        if (!cursor_tap_loop_) {
            cursor_tap_thread_.join();
        }
    }

    fprintf(stderr, "[touch] injector initialized (display_id=%u)\n", display_id_);
    return true;
}

void MacTouchInjector::display_reconfigured(CGDirectDisplayID /*display*/,
                                     CGDisplayChangeSummaryFlags /*flags*/,
                                     void* user_info) {
    static_cast<MacTouchInjector*>(user_info)->mode_dirty_.store(true);
    static_cast<MacTouchInjector*>(user_info)->bounds_valid_.store(false, std::memory_order_release);
}

void MacTouchInjector::set_display_id(CGDirectDisplayID did) {
    std::lock_guard<std::mutex> lock(mutex_);
    display_id_ = did;
    bounds_valid_.store(false, std::memory_order_release);
    if (!reconfig_registered_) {
        CGDisplayRegisterReconfigurationCallback(&MacTouchInjector::display_reconfigured, this);
        reconfig_registered_ = true;
    }

    CGRect bounds = CGDisplayBounds(did);
    fprintf(stderr, "[touch] display %u bounds: origin=(%.0f,%.0f) size=%.0fx%.0f\n",
            did, bounds.origin.x, bounds.origin.y,
            bounds.size.width, bounds.size.height);
}

// ---------------------------------------------------------------------------
// Coordinate mapping
// ---------------------------------------------------------------------------

CGPoint MacTouchInjector::map_to_screen(uint16_t x_frac, uint16_t y_frac) const {
    // Cleared by display_reconfigured(); clear the flag before reading so a
    // reconfiguration landing mid-read forces another read on the next event.
    if (!bounds_valid_.exchange(true, std::memory_order_acq_rel)) {
        bounds_cache_ = CGDisplayBounds(display_id_);
    }
    const CGRect bounds = bounds_cache_;

    double screen_x = bounds.origin.x +
                      (static_cast<double>(x_frac) / 65535.0) * bounds.size.width;
    double screen_y = bounds.origin.y +
                      (static_cast<double>(y_frac) / 65535.0) * bounds.size.height;

    return CGPointMake(screen_x, screen_y);
}

// ---------------------------------------------------------------------------
// Cursor return
// ---------------------------------------------------------------------------

void MacTouchInjector::save_cursor_locked() {
    if (cursor_saved_.load(std::memory_order_relaxed)) return;
    CGEventRef now = CGEventCreate(nullptr);
    if (!now) return;
    saved_cursor_ = CGEventGetLocation(now);
    CFRelease(now);
    cursor_saved_.store(true, std::memory_order_release);
}

void MacTouchInjector::update_busy_locked() {
    input_busy_.store(pen_down_,
                      std::memory_order_relaxed);
}

void MacTouchInjector::restore_cursor(CGEventRef ev, bool has_delta) {
    if (input_busy_.load(std::memory_order_relaxed)) return;
    bool expected = true;
    if (!cursor_saved_.compare_exchange_strong(expected, false,
                                               std::memory_order_acq_rel)) {
        return;
    }

    CGPoint target = saved_cursor_;
    if (has_delta) {
        target.x += CGEventGetIntegerValueField(ev, kCGMouseEventDeltaX);
        target.y += CGEventGetIntegerValueField(ev, kCGMouseEventDeltaY);
    }

    // Keep the cursor on the display it was saved on.
    CGDirectDisplayID did = 0;
    uint32_t count = 0;
    if (CGGetDisplaysWithPoint(saved_cursor_, 1, &did, &count) == kCGErrorSuccess &&
        count == 1) {
        const CGRect b = CGDisplayBounds(did);
        target.x = std::clamp(target.x, CGRectGetMinX(b), CGRectGetMaxX(b) - 1.0);
        target.y = std::clamp(target.y, CGRectGetMinY(b), CGRectGetMaxY(b) - 1.0);
    }

    CGWarpMouseCursorPosition(target);
    // A warp freezes the hardware cursor for ~250 ms unless re-associated.
    CGAssociateMouseAndMouseCursorPosition(true);
    CGEventSetLocation(ev, target);
}

CGEventRef MacTouchInjector::cursor_tap_callback(CGEventTapProxy /*proxy*/,
                                                 CGEventType type,
                                                 CGEventRef event,
                                                 void* user_info) {
    auto* self = static_cast<MacTouchInjector*>(user_info);

    if (type == kCGEventTapDisabledByTimeout ||
        type == kCGEventTapDisabledByUserInput) {
        CGEventTapEnable(self->cursor_tap_, true);
        return event;
    }

    // Only hardware events: injected touch/pen/mouse events carry the state
    // ID of their own private event source.
    if (CGEventGetIntegerValueField(event, kCGEventSourceStateID) !=
        kCGEventSourceStateHIDSystemState) {
        return event;
    }

    const bool has_delta = type == kCGEventMouseMoved ||
                           type == kCGEventLeftMouseDragged ||
                           type == kCGEventRightMouseDragged ||
                           type == kCGEventOtherMouseDragged;
    self->restore_cursor(event, has_delta);
    return event;
}

void MacTouchInjector::cursor_tap_loop(std::promise<CFRunLoopRef>* ready) {
    const CGEventMask mask =
        CGEventMaskBit(kCGEventMouseMoved) |
        CGEventMaskBit(kCGEventLeftMouseDown) |
        CGEventMaskBit(kCGEventRightMouseDown) |
        CGEventMaskBit(kCGEventOtherMouseDown) |
        CGEventMaskBit(kCGEventLeftMouseDragged) |
        CGEventMaskBit(kCGEventRightMouseDragged) |
        CGEventMaskBit(kCGEventOtherMouseDragged) |
        CGEventMaskBit(kCGEventScrollWheel);

    cursor_tap_ = CGEventTapCreate(kCGSessionEventTap, kCGHeadInsertEventTap,
                                   kCGEventTapOptionDefault, mask,
                                   &MacTouchInjector::cursor_tap_callback, this);
    if (!cursor_tap_) {
        fprintf(stderr, "[touch] cursor-return event tap creation failed\n");
        ready->set_value(nullptr);
        return;
    }

    CFRunLoopSourceRef source = CFMachPortCreateRunLoopSource(nullptr, cursor_tap_, 0);
    CFRunLoopAddSource(CFRunLoopGetCurrent(), source, kCFRunLoopCommonModes);
    CGEventTapEnable(cursor_tap_, true);
    ready->set_value(CFRunLoopGetCurrent());

    CFRunLoopRun();

    CFRunLoopRemoveSource(CFRunLoopGetCurrent(), source, kCFRunLoopCommonModes);
    CFRelease(source);
    CFMachPortInvalidate(cursor_tap_);
    CFRelease(cursor_tap_);
    cursor_tap_ = nullptr;
}

// ---------------------------------------------------------------------------
// Proximity events (Wacom-compatible)
// ---------------------------------------------------------------------------

void MacTouchInjector::post_proximity_event(bool entering, uint8_t tool_type) {
    CGEventRef ev = CGEventCreate(event_source_);
    if (!ev) return;

    CGEventSetType(ev, kCGEventTabletProximity);

    // Pointer type: 1 = pen, 3 = eraser (NSPointingDeviceType enum).
    int64_t pointer_type = 1; // pen
    if (tool_type == DS_TOUCH_TOOL_ERASER) {
        pointer_type = 3; // eraser
    }

    CGEventSetIntegerValueField(ev, kCGTabletProximityEventEnterProximity,
                                entering ? 1 : 0);
    CGEventSetIntegerValueField(ev, kCGTabletProximityEventPointerType,
                                pointer_type);
    CGEventSetIntegerValueField(ev, kCGTabletProximityEventCapabilityMask,
                                kCapabilityMask);
    CGEventSetIntegerValueField(ev, kCGTabletProximityEventDeviceID,
                                kDeviceId);
    CGEventSetIntegerValueField(ev, kCGTabletProximityEventVendorPointerType,
                                kVendorPointerType);

    CGEventPost(kCGHIDEventTap, ev);
    CFRelease(ev);

    last_proximity_time_ = std::chrono::steady_clock::now();
}

// ---------------------------------------------------------------------------
// Tablet mouse events (pressure, tilt, rotation)
// ---------------------------------------------------------------------------

void MacTouchInjector::post_tablet_mouse_event(CGEventType type, CGPoint pos,
                                               double pressure,
                                               double tilt_x, double tilt_y,
                                               double rotation,
                                               int buttons) {
    CGEventRef ev = CGEventCreateMouseEvent(event_source_, type, pos,
                                            kCGMouseButtonLeft);
    if (!ev) return;

    // Subtype MUST be set BEFORE tablet fields (CGEvent stores fields
    // in a union keyed by type).
    CGEventSetIntegerValueField(ev, kCGMouseEventSubtype,
                                kCGEventMouseSubtypeTabletPoint);

    // Pressure in both mouse and tablet fields (some apps read one, some the other).
    CGEventSetDoubleValueField(ev, kCGMouseEventPressure, pressure);
    CGEventSetDoubleValueField(ev, kCGTabletEventPointPressure, pressure);

    // Tablet point fields.
    CGEventSetIntegerValueField(ev, kCGTabletEventPointButtons, buttons);
    CGEventSetIntegerValueField(ev, kCGTabletEventDeviceID, kDeviceId);

    // Tilt: macOS range is 0..1 (normalized).  TiltY is INVERTED.
    CGEventSetDoubleValueField(ev, kCGTabletEventTiltX, tilt_x);
    CGEventSetDoubleValueField(ev, kCGTabletEventTiltY, -tilt_y);

    // Rotation in degrees.
    CGEventSetDoubleValueField(ev, kCGTabletEventRotation, rotation);

    CGEventPost(kCGHIDEventTap, ev);
    CFRelease(ev);  // NEVER reuse — fields are a union per event type.
}
// ---------------------------------------------------------------------------
// inject_pen  —  stylus → Wacom-like tablet events
// ---------------------------------------------------------------------------

bool MacTouchInjector::inject_pen(uint8_t action, uint8_t /*ptr_id*/,
                                  uint8_t tool_type, uint32_t buttons,
                                  uint16_t x, uint16_t y, uint16_t pressure,
                                  uint16_t distance, uint16_t tilt,
                                  uint16_t rotation) {
    (void)distance;

    std::lock_guard<std::mutex> lock(mutex_);
    if (!event_source_) return false;

    // Cancel-all: force-release everything.
    if (action == kTouchCancelAll) {
        release_all_pen_locked();
        update_busy_locked();
        return true;
    }

    if (action == kTouchHover || action == kTouchDown || action == kTouchMove) {
        save_cursor_locked();
    }

    CGPoint pos = map_to_screen(x, y);

    // ---- Pressure normalization ----
    double pressure_norm = static_cast<double>(pressure) / 65535.0;

    // ---- Tilt decomposition ----
    // Protocol: tilt = 0..90° from vertical, rotation = 0..359°.
    // macOS:    tiltX/Y = 0.0..1.0 (normalized by ~45°).
    //           tiltY is INVERTED (confirmed by Chromium).
    double tilt_x = 0.0;
    double tilt_y = 0.0;
    if (tilt != DS_TOUCH_TILT_UNKNOWN && rotation != DS_TOUCH_ORIENTATION_UNKNOWN) {
        double tilt_rad = static_cast<double>(tilt) * M_PI / 180.0;
        double rot_rad  = static_cast<double>(rotation) * M_PI / 180.0;
        double r = std::sin(tilt_rad);
        double z = std::cos(tilt_rad);

        // Decompose tilt into X/Y components, normalized so 45° ≈ 1.0.
        tilt_x = std::clamp(std::atan2(std::sin(-rot_rad) * r, z) / (M_PI / 4.0),
                            -1.0, 1.0);
        // NOTE: tilt_y inversion is applied inside post_tablet_mouse_event.
        tilt_y = std::clamp(std::atan2(std::cos(-rot_rad) * r, z) / (M_PI / 4.0),
                            -1.0, 1.0);
    }

    // ---- Rotation ----
    double rot_deg = (rotation != DS_TOUCH_ORIENTATION_UNKNOWN)
                         ? static_cast<double>(rotation % 360)
                         : 0.0;

    // ---- Button mapping ----
    // Protocol buttons → tablet point buttons (bit 0 = primary).
    int tablet_buttons = 0;
    if (buttons & 0x02) tablet_buttons |= 2; // right / barrel
    if (buttons & 0x04) tablet_buttons |= 4; // middle

    // ---- Tool type change detection ----
    if (pen_in_proximity_ && tool_type != pen_tool_type_ &&
        tool_type != DS_TOUCH_TOOL_UNKNOWN) {
        // Tool switched (e.g. pen ↔ eraser): exit old, enter new.
        post_proximity_event(false, pen_tool_type_);
        pen_in_proximity_ = false;
    }

    // ---- Action dispatch ----
    switch (action) {
        case kTouchHover: {
            // Ensure proximity.
            if (!pen_in_proximity_) {
                pen_tool_type_ = tool_type;
                post_proximity_event(true, pen_tool_type_);
                pen_in_proximity_ = true;
            } else {
                // Re-send proximity if idle >200ms.
                auto now = std::chrono::steady_clock::now();
                auto elapsed = std::chrono::duration_cast<std::chrono::milliseconds>(
                    now - last_proximity_time_).count();
                if (elapsed > kProximityRefreshMs) {
                    post_proximity_event(true, pen_tool_type_);
                }
            }
            last_pen_pos_ = pos;
            post_tablet_mouse_event(kCGEventMouseMoved, pos,
                                    pressure_norm, tilt_x, tilt_y,
                                    rot_deg, tablet_buttons);
            break;
        }

        case kTouchDown: {
            if (!pen_in_proximity_) {
                pen_tool_type_ = tool_type;
                post_proximity_event(true, pen_tool_type_);
                pen_in_proximity_ = true;
            }
            pen_down_ = true;
            last_pen_pos_ = pos;

            // Add tip-down to buttons.
            tablet_buttons |= 1;

            post_tablet_mouse_event(kCGEventLeftMouseDown, pos,
                                    pressure_norm, tilt_x, tilt_y,
                                    rot_deg, tablet_buttons);
            break;
        }

        case kTouchMove: {
            last_pen_pos_ = pos;

            // Re-send proximity if idle >200ms.
            if (pen_in_proximity_) {
                auto now = std::chrono::steady_clock::now();
                auto elapsed = std::chrono::duration_cast<std::chrono::milliseconds>(
                    now - last_proximity_time_).count();
                if (elapsed > kProximityRefreshMs) {
                    post_proximity_event(true, pen_tool_type_);
                }
            }

            if (pen_down_) {
                tablet_buttons |= 1;
                post_tablet_mouse_event(kCGEventLeftMouseDragged, pos,
                                        pressure_norm, tilt_x, tilt_y,
                                        rot_deg, tablet_buttons);
            } else {
                post_tablet_mouse_event(kCGEventMouseMoved, pos,
                                        pressure_norm, tilt_x, tilt_y,
                                        rot_deg, tablet_buttons);
            }
            break;
        }

        case kTouchUp:
        case kTouchCancel: {
            if (pen_down_) {
                last_pen_pos_ = pos;
                post_tablet_mouse_event(kCGEventLeftMouseUp, pos,
                                        0.0, tilt_x, tilt_y,
                                        rot_deg, 0);
                pen_down_ = false;
            }
            break;
        }

        case kTouchHoverLeave: {
            if (pen_down_) {
                // Force mouse-up before leaving proximity.
                post_tablet_mouse_event(kCGEventLeftMouseUp, last_pen_pos_,
                                        0.0, 0.0, 0.0, 0.0, 0);
                pen_down_ = false;
            }
            if (pen_in_proximity_) {
                post_proximity_event(false, pen_tool_type_);
                pen_in_proximity_ = false;
            }
            break;
        }

        case kTouchButtonOnly: {
            // Button change without movement.
            if (pen_down_) {
                tablet_buttons |= 1;
                post_tablet_mouse_event(kCGEventLeftMouseDragged, last_pen_pos_,
                                        pressure_norm, tilt_x, tilt_y,
                                        rot_deg, tablet_buttons);
            }
            break;
        }

        default:
            break;
    }

    update_busy_locked();
    return true;
}

// ---------------------------------------------------------------------------
// Cleanup helpers
// ---------------------------------------------------------------------------

void MacTouchInjector::release_all_pen_locked() {
    if (pen_down_ && event_source_) {
        post_tablet_mouse_event(kCGEventLeftMouseUp, last_pen_pos_,
                                0.0, 0.0, 0.0, 0.0, 0);
        pen_down_ = false;
    }
    if (pen_in_proximity_) {
        post_proximity_event(false, pen_tool_type_);
        pen_in_proximity_ = false;
    }
}

void MacTouchInjector::shutdown() {
    {
        std::lock_guard<std::mutex> lock(mutex_);
        native_.reset();
        release_all_pen_locked();
    }

    if (cursor_tap_thread_.joinable()) {
        CFRunLoopStop(cursor_tap_loop_);
        cursor_tap_thread_.join();
        cursor_tap_loop_ = nullptr;
    }
    // The tablet display is going away: put the cursor back on the Mac.
    if (cursor_saved_.exchange(false, std::memory_order_acq_rel)) {
        CGWarpMouseCursorPosition(saved_cursor_);
        CGAssociateMouseAndMouseCursorPosition(true);
    }

    std::lock_guard<std::mutex> lock(mutex_);

    if (reconfig_registered_) {
        CGDisplayRemoveReconfigurationCallback(&MacTouchInjector::display_reconfigured, this);
        reconfig_registered_ = false;
        bounds_valid_.store(false, std::memory_order_release);
    }

    if (event_source_) {
        CFRelease(event_source_);
        event_source_ = nullptr;
        fprintf(stderr, "[touch] injector shut down\n");
    }
}

} // namespace droidscreen
