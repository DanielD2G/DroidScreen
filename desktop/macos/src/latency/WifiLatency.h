#pragma once
#import <Foundation/Foundation.h>

@interface DSWifiLatency : NSObject
@property(nonatomic) BOOL streaming;
@property(nonatomic) BOOL enabled;
@property(nonatomic, readonly) BOOL paused;
@property(nonatomic, readonly) BOOL needsApproval;
@property(nonatomic, readonly) NSString *status;
@property(nonatomic, copy) void (^changed)(void);
- (void)openApproval;
- (void)refresh;
@end
