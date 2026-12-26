#import <AuthenticationServices/AuthenticationServices.h>
#import <mach-o/dyld.h>
#import <mach-o/getsect.h>
#import <objc/runtime.h>

// Claude 1.261223.19 sends setExcludedCredentials: at +0x25b2a3c,
// then sets the PRF hint on that same request at +0x25b2a68. The sole
// caller submits it via the SwiftUI single-request bridge at +0x2d9d0e8.
// Avoid adding this setter to a process without that matching bridge.
static int32_t ccClaudeRegistration;
static char ccCannotExclude;

static void ccRequireExclusions(id request, SEL command, NSArray *excluded) {
    // The system cannot enforce a non-empty exclusion list. Retain no list
    // or identifiers. Refuse the request at the bridge before presenting UI.
    BOOL blocked = excluded && (![excluded isKindOfClass:NSArray.class] || excluded.count != 0);
    objc_setAssociatedObject(request, &ccCannotExclude, blocked ? @YES : nil, OBJC_ASSOCIATION_RETAIN);
}

int32_t cc_authorization_excluded(id request) {
    return objc_getAssociatedObject(request, &ccCannotExclude) != nil;
}

int32_t cc_authorization_registration(void) { return ccClaudeRegistration; }

static void ccAddExclusionSetter(Class type, SEL setter) {
    if (type && !class_getInstanceMethod(type, setter))
        class_addMethod(type, setter, (IMP)ccRequireExclusions, "v@:@");
}

__attribute__((constructor)) static void ccConfigureClaudeRegistration(void) {
    const struct mach_header_64 *header = (const void *)_dyld_get_image_header(0);
    const uint8_t *base = (const void *)header;
    unsigned long size = 0;
    if (getsectiondata(header, "__TEXT", "__text", &size) != base + 0x8000 ||
        size != 0x3912c6c ||
        *(const uint32_t *)(base + 0x25b2a3c) != 0x944e389f ||
        *(const uint32_t *)(base + 0x25b2a68) != 0x944dd54f ||
        *(const uint32_t *)(base + 0x2d9d0e8) != 0x142e05c6) return;
    ccClaudeRegistration = 1;
    ccAddExclusionSetter(ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest.class,
                         sel_registerName("setExcludedCredentials:"));
}

#if TARGET_OS_SIMULATOR
#import <objc/message.h>
int cc_authorization_ready(void) {
    return ccClaudeRegistration &&
        class_getInstanceMethod(ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest.class,
                                sel_registerName("setExcludedCredentials:")) != NULL;
}
@interface CCExclusionFixture : NSObject
@end
@implementation CCExclusionFixture
@end

int32_t cc_check_authorization_excluded(id request) {
    SEL setter = sel_registerName("setExcludedCredentials:");
    Class fixtureClass = CCExclusionFixture.class;
    ccAddExclusionSetter(fixtureClass, setter);
    CCExclusionFixture *fixture = [[[CCExclusionFixture alloc] init] autorelease];
    if (![fixture respondsToSelector:setter]) return -1;
    void (*send)(id, SEL, NSArray *) = (void *)objc_msgSend;
    send(fixture, setter, @[[NSNull null]]);
    if (!cc_authorization_excluded(fixture)) return -2;
    send(fixture, setter, @[]);
    if (cc_authorization_excluded(fixture)) return -3;
    // Mark the offline double's own request, without touching an OS setter.
    ccRequireExclusions(request, setter, @[[NSNull null]]);
    return class_getInstanceMethod(ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest.class,
                                   setter) ? 1 : 0;
}
#endif
