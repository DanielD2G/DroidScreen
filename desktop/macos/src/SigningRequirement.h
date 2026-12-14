#pragma once
#import <Foundation/Foundation.h>
#import <Security/Security.h>

// Bind both directions to the actual signing team, including in development.
// An ad-hoc build has no signing team and cannot use the privileged service.
static inline NSString *DSRequirement(NSString *identifier) {
    SecCodeRef code = NULL;
    CFDictionaryRef info = NULL;
    if (SecCodeCopySelf(kSecCSDefaultFlags, &code) != errSecSuccess) return nil;
    OSStatus status = SecCodeCopySigningInformation(code, kSecCSSigningInformation, &info);
    CFRelease(code);
    if (status != errSecSuccess) return nil;
    NSDictionary *signing = CFBridgingRelease(info);
    NSString *team = signing[(__bridge NSString *)kSecCodeInfoTeamIdentifier];
    if (!team.length) return nil;
    return [NSString stringWithFormat:
        @"anchor apple generic and identifier \"%@\" and certificate leaf[subject.OU] = \"%@\"",
        identifier, team];
}
