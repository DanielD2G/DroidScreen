#import "WifiLatency.h"
#import "AwdlService.h"
#import <ServiceManagement/ServiceManagement.h>

static NSString *const preference = @"DroidScreenLowLatencyWifi";

@implementation DSWifiLatency {
    SMAppService *_service;
    NSXPCConnection *_connection;
    NSTimer *_timer;
    NSString *_requirement;
    NSTimeInterval _lastReply;
}

- (instancetype)init {
    if ((self = [super init])) {
        _service = [SMAppService daemonServiceWithPlistName:DS_AWDL_SERVICE @".plist"];
        _requirement = DSRequirement(DS_AWDL_SERVICE);
        _enabled = [NSUserDefaults.standardUserDefaults boolForKey:preference];
        _status = @"Off";
    }
    return self;
}

- (void)report:(NSString *)message paused:(BOOL)paused approval:(BOOL)approval {
    if ([_status isEqual:message] && _paused == paused && _needsApproval == approval) return;
    _status = message;
    _paused = paused;
    _needsApproval = approval;
    NSLog(@"[WiFiLatency] %@", message);
    if (self.changed) self.changed();
}

- (void)setEnabled:(BOOL)value {
    _enabled = value;
    [NSUserDefaults.standardUserDefaults setBool:value forKey:preference];
    [self refresh];
    if (_needsApproval) [self openApproval];
}

- (void)setStreaming:(BOOL)value {
    _streaming = value;
    [self refresh];
}

- (void)openApproval {
    [SMAppService openSystemSettingsLoginItems];
}

- (void)stop {
    [_timer invalidate];
    _timer = nil;
    [_connection invalidate];
    _connection = nil;
}

- (void)refresh {
    [self stop];
    if (!_enabled) {
        [self report:@"Off" paused:NO approval:NO];
        return;
    }
    if (!_requirement) {
        [self report:@"A signed build is required" paused:NO approval:NO];
        return;
    }
    if (_service.status == SMAppServiceStatusNotRegistered || _service.status == SMAppServiceStatusNotFound) {
        NSError *error = nil;
        if (![_service registerAndReturnError:&error] && _service.status != SMAppServiceStatusRequiresApproval) {
            [self report:error.localizedDescription ?: @"Registration failed" paused:NO approval:NO];
            return;
        }
    }
    if (_service.status == SMAppServiceStatusRequiresApproval) {
        [self report:@"Allow DroidScreen in Login Items" paused:NO approval:YES];
        // The menu-bar app can stay in the background through approval.
        __weak DSWifiLatency *owner = self;
        _timer = [NSTimer scheduledTimerWithTimeInterval:2 repeats:YES block:^(NSTimer *timer) {
            DSWifiLatency *mode = owner;
            if (mode && mode->_service.status == SMAppServiceStatusEnabled) [mode refresh];
        }];
        return;
    }
    if (_service.status != SMAppServiceStatusEnabled) {
        [self report:@"Helper unavailable" paused:NO approval:NO];
        return;
    }
    if (!_streaming) {
        [self report:@"Ready for Wi-Fi streaming" paused:NO approval:NO];
        return;
    }
    [self report:@"Starting…" paused:NO approval:NO];
    __weak DSWifiLatency *weakSelf = self;
    _timer = [NSTimer timerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) {
        [weakSelf renew];
    }];
    [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
    [self renew];
}

- (void)lost:(NSXPCConnection *)link {
    if (!link || _connection != link) return;
    [_connection invalidate];
    _connection = nil;
    [self report:@"Helper disconnected" paused:NO approval:NO];
}

- (void)renew {
    __weak DSWifiLatency *weakSelf = self;
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (!_connection && _service.status != SMAppServiceStatusEnabled) {
        [self refresh];
        return;
    }
    if (_connection && now - _lastReply > 4) [self lost:_connection];
    if (!_connection) {
        _connection = [[NSXPCConnection alloc] initWithMachServiceName:DS_AWDL_SERVICE
                                                              options:NSXPCConnectionPrivileged];
        [_connection setCodeSigningRequirement:_requirement];
        _connection.remoteObjectInterface = [NSXPCInterface interfaceWithProtocol:@protocol(DSAwdlService)];
        __weak NSXPCConnection *link = _connection;
        _connection.interruptionHandler = ^{
            dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf lost:link]; });
        };
        _connection.invalidationHandler = _connection.interruptionHandler;
        [_connection resume];
        _lastReply = now;
    }
    NSXPCConnection *link = _connection;
    id<DSAwdlService> proxy = [link remoteObjectProxyWithErrorHandler:^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf lost:link]; });
    }];
    [proxy renewWithReply:^(BOOL paused) {
        dispatch_async(dispatch_get_main_queue(), ^{
            DSWifiLatency *owner = weakSelf;
            if (!owner || owner->_connection != link) return;
            owner->_lastReply = NSProcessInfo.processInfo.systemUptime;
            [owner report:paused ? @"Active · AWDL paused" : @"Could not pause AWDL"
                   paused:paused approval:NO];
        });
    }];
}
@end
