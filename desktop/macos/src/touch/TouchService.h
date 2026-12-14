#pragma once
#import "../SigningRequirement.h"

#define DS_TOUCH_SERVICE @"com.droidscreen.desktop.touch"

@protocol DSTouchService
- (void)attachDisplay:(NSString*)uuid width:(uint16_t)width height:(uint16_t)height
                reply:(void (^)(BOOL))reply;
- (void)contact:(uint8_t)action pointer:(uint8_t)pointer x:(uint16_t)x y:(uint16_t)y
          major:(uint16_t)major minor:(uint16_t)minor;
@end
