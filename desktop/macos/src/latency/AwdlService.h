#pragma once
#import <Foundation/Foundation.h>
#import "../SigningRequirement.h"

#define DS_AWDL_SERVICE @"com.droidscreen.desktop.awdl"

@protocol DSAwdlService
// No interface names, shell commands, paths or timeout values cross XPC.
- (void)renewWithReply:(void (^)(BOOL paused))reply;
@end
