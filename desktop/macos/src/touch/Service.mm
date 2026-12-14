#import "TouchService.h"
#import <IOKit/hidsystem/IOHIDUserDevice.h>
#import <mach/mach_time.h>
#include "Contacts.h"

using namespace droidscreen::touch;

// One digitizer per authenticated connection. HID requests run independently
// of XPC delivery so a feature request can complete during activation.
@interface DSTouchSession : NSObject <DSTouchService>
@property(nonatomic, weak) NSXPCConnection* connection;
- (void)close;
@end

@implementation DSTouchSession {
    IOHIDUserDeviceRef _device;
    Contacts _contacts;
    uint16_t _width, _height;
    BOOL _closed;
    dispatch_queue_t _queue;
}

- (void)attachDisplay:(NSString*)uuid width:(uint16_t)width height:(uint16_t)height
                reply:(void (^)(BOOL))reply {
    @synchronized(self) {
        if (_closed || _device || !width || !height || ![[NSUUID alloc] initWithUUIDString:uuid]) {
            reply(NO);
            return;
        }
        _width = width;
        _height = height;
        auto bytes = descriptor(width, height);
        NSDictionary* props = @{
            @kIOHIDReportDescriptorKey: [NSData dataWithBytes:bytes.data() length:bytes.size()],
            @kIOHIDProductKey: @"DroidScreen Touch",
            @kIOHIDManufacturerKey: @"DroidScreen",
            @kIOHIDVendorIDKey: @0xdcdc, @kIOHIDProductIDKey: @0xd5c1,
            @kIOHIDSerialNumberKey: uuid, @kIOHIDTransportKey: @"Virtual",
            @kIOHIDPrimaryUsagePageKey: @13, @kIOHIDPrimaryUsageKey: @4,
            @"displayUUID": uuid
        };
        _device = IOHIDUserDeviceCreateWithProperties(kCFAllocatorDefault,
                    (__bridge CFDictionaryRef)props, 0);
        if (!_device) {
            NSLog(@"[touch] IOHIDUserDevice rejected the virtual digitizer");
            reply(NO);
            return;
        }
        IOHIDUserDeviceRegisterGetReportBlock(_device, ^IOReturn(IOHIDReportType type,
                uint32_t reportID, uint8_t* buffer, CFIndex* length) {
            if (type != kIOHIDReportTypeFeature || reportID != featureID || *length < 2)
                return kIOReturnUnsupported;
            buffer[0] = featureID;
            buffer[1] = capacity;
            *length = 2;
            return kIOReturnSuccess;
        });
        _queue = dispatch_queue_create("com.droidscreen.touch.hid", DISPATCH_QUEUE_SERIAL);
        // The create reference survives until IOKit finishes cancellation.
        IOHIDUserDeviceRef owned = _device;
        IOHIDUserDeviceSetDispatchQueue(owned, _queue);
        IOHIDUserDeviceSetCancelHandler(owned, ^{ CFRelease(owned); });
        IOHIDUserDeviceActivate(owned);
        reply(YES);
    }
}

- (void)contact:(uint8_t)action pointer:(uint8_t)pointer x:(uint16_t)x y:(uint16_t)y
          major:(uint16_t)major minor:(uint16_t)minor {
    @synchronized(self) {
        Report report;
        if (!_device) return;
        if (action == DS_TOUCH_DOWN || action == DS_TOUCH_MOVE) {
            major = contactExtent(major, _width);
            minor = contactExtent(minor, _height);
        } else {
            major = minor = 0; // Keep the last live footprint on lift.
        }
        if (!_contacts.update(action, pointer, x, y, major, minor, report)) return;
        IOReturn status = IOHIDUserDeviceHandleReportWithTimeStamp(_device, mach_absolute_time(),
            reinterpret_cast<const uint8_t*>(&report), sizeof(report));
        if (status != kIOReturnSuccess) {
            NSLog(@"[touch] HID report failed (0x%x)", status);
            [self.connection invalidate];
        }
    }
}

- (void)close {
    @synchronized(self) {
        _closed = YES;
        if (!_device) return;
        [self contact:DS_TOUCH_CANCEL_ALL pointer:0 x:0 y:0 major:0 minor:0];
        IOHIDUserDeviceCancel(_device);
        _device = nullptr;
    }
}
@end

@interface DSTouchListener : NSObject <NSXPCListenerDelegate>
@end
@implementation DSTouchListener
- (BOOL)listener:(NSXPCListener*)listener shouldAcceptNewConnection:(NSXPCConnection*)connection {
    NSString* requirement = DSRequirement(@"com.droidscreen.desktop");
    if (!requirement.length) return NO;
    [connection setCodeSigningRequirement:requirement];
    DSTouchSession* session = [DSTouchSession new];
    session.connection = connection;
    connection.exportedInterface = [NSXPCInterface interfaceWithProtocol:@protocol(DSTouchService)];
    connection.exportedObject = session;
    connection.invalidationHandler = ^{ [session close]; };
    [connection resume];
    return YES;
}
@end

int main() {
    @autoreleasepool {
        static DSTouchListener* delegate = [DSTouchListener new];
        NSXPCListener* listener = NSXPCListener.serviceListener;
        listener.delegate = delegate;
        [listener resume];
    }
    return 0;
}
