#import "AwdlService.h"
#include <net/if.h>
#include <sys/ioctl.h>
#include <sys/sockio.h>
#include <sys/socket.h>
#include <unistd.h>
#include <time.h>

// All interface changes and lease ownership run on the main dispatch queue.
static int control;
static BOOL restoreNeeded;
static dispatch_source_t watchdog;
static NSMutableDictionary<NSUUID *, NSNumber *> *leases;

static BOOL setPaused(BOOL pause) {
    struct ifreq req = { .ifr_name = "awdl0" };
    if (ioctl(control, SIOCGIFFLAGS, &req) < 0) return NO;
    BOOL up = (req.ifr_flags & IFF_UP) != 0;
    if (pause != up) return YES;
    req.ifr_flags ^= IFF_UP;
    if (ioctl(control, SIOCSIFFLAGS, &req) < 0) return NO;
    if (pause) restoreNeeded = YES;
    return YES;
}

static uint64_t now(void) { return clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW); }

static BOOL reconcile(void) {
    uint64_t current = now();
    for (NSUUID *key in leases.allKeys) {
        if (leases[key].unsignedLongLongValue <= current) [leases removeObjectForKey:key];
    }
    if (leases.count) return setPaused(YES);
    if (restoreNeeded && !setPaused(NO)) return NO; // retry on the next tick
    restoreNeeded = NO;
    dispatch_source_set_timer(watchdog, DISPATCH_TIME_FOREVER, DISPATCH_TIME_FOREVER, 0);
    return YES;
}

@interface Session : NSObject <DSAwdlService>
@property(nonatomic, strong) NSUUID *key;
@property(nonatomic) BOOL closed;
@end

@implementation Session
- (void)renewWithReply:(void (^)(BOOL))reply {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.closed) { reply(NO); return; }
        if (!leases.count) {
            dispatch_source_set_timer(watchdog, dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC),
                                      100 * NSEC_PER_MSEC, 5 * NSEC_PER_MSEC);
        }
        leases[self.key] = @(now() + 5 * NSEC_PER_SEC);
        reply(reconcile());
    });
}
@end

@interface Listener : NSObject <NSXPCListenerDelegate>
@property(nonatomic, copy) NSString *requirement;
@end

@implementation Listener
- (BOOL)listener:(NSXPCListener *)listener shouldAcceptNewConnection:(NSXPCConnection *)connection {
    [connection setCodeSigningRequirement:self.requirement];
    Session *session = [Session new];
    session.key = NSUUID.UUID;
    connection.exportedInterface = [NSXPCInterface interfaceWithProtocol:@protocol(DSAwdlService)];
    connection.exportedObject = session;
    connection.invalidationHandler = ^{
        dispatch_async(dispatch_get_main_queue(), ^{
            session.closed = YES;
            [leases removeObjectForKey:session.key];
            reconcile();
        });
    };
    [connection resume];
    return YES;
}
@end

int main(void) {
    @autoreleasepool {
        if (geteuid() != 0) return 1;
        control = socket(AF_INET, SOCK_DGRAM, 0);
        if (control < 0) return 1;
        leases = [NSMutableDictionary new];
        watchdog = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
        dispatch_source_set_event_handler(watchdog, ^{ @autoreleasepool { reconcile(); } });
        dispatch_resume(watchdog);
        signal(SIGTERM, SIG_IGN);
        static dispatch_source_t termination;
        termination = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGTERM, 0, dispatch_get_main_queue());
        dispatch_source_set_event_handler(termination, ^{
            if (restoreNeeded) setPaused(NO);
            exit(0);
        });
        dispatch_resume(termination);
        static Listener *delegate;
        static NSXPCListener *listener;
        delegate = [Listener new];
        delegate.requirement = DSRequirement(@"com.droidscreen.desktop");
        if (!delegate.requirement) return 1;
        listener = [[NSXPCListener alloc] initWithMachServiceName:DS_AWDL_SERVICE];
        listener.delegate = delegate;
        [listener resume];
        dispatch_main();
    }
}
