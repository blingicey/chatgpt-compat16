// These imports are NSString * slots, not code. No attribution calls.
// Use the platform strings themselves when present, preserving identity.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <dlfcn.h>

NSString *SKAdNetworkCoarseConversionValueLow = @"low";
NSString *SKAdNetworkCoarseConversionValueMedium = @"medium";
NSString *SKAdNetworkCoarseConversionValueHigh = @"high";

static int install_values(void) {
    void *h = dlopen("/System/Library/Frameworks/StoreKit.framework/StoreKit",
                     RTLD_NOLOAD | RTLD_LAZY | RTLD_FIRST);
    if (!h) return 0;
    int count = 0;
#define NATIVE(name) do { \
    NSString *const *p = dlsym(h, #name); \
    if (p && *p) { name = *p; ++count; } \
} while (0)
    NATIVE(SKAdNetworkCoarseConversionValueLow);
    NATIVE(SKAdNetworkCoarseConversionValueMedium);
    NATIVE(SKAdNetworkCoarseConversionValueHigh);
#undef NATIVE
    dlclose(h);
    return count;
}

// Both CGFs can send the 16.1 selector at launch. Returning zero from
// forwarding never resumes a Swift checked continuation. 16.0 cannot
// represent a coarse value or lock a window. Complete with an explicit
// unsupported-feature error, without attempting a different postback.
typedef void (^CCPostbackCompletion)(NSError *);
static void unsupported_postback(Class cls, SEL cmd, NSInteger fine, NSString *coarse,
                                 BOOL lock, CCPostbackCompletion complete) {
    if (complete) complete([NSError errorWithDomain:NSCocoaErrorDomain
                                              code:NSFeatureUnsupportedError userInfo:nil]);
}

static SEL coarse_selector(void) {
    return sel_registerName("updatePostbackConversionValue:coarseValue:lockWindow:completionHandler:");
}

#if TARGET_OS_SIMULATOR
static BOOL absent_before;
#endif

static void install_postback(void) {
    if (@available(iOS 16.1, *)) return;
    Class cls = objc_getClass("SKAdNetwork");
    if (!cls || class_getClassMethod(cls, coarse_selector())) return;
#if TARGET_OS_SIMULATOR
    absent_before = YES;
#endif
    class_addMethod(object_getClass(cls), coarse_selector(), (IMP)unsupported_postback, "v@:q@B@?");
}

#if TARGET_OS_SIMULATOR
static int matches;
int cc_coarse_postback_check(void) {
    Class cls = objc_getClass("SKAdNetwork");
    SEL sel = coarse_selector();
    Method method = cls ? class_getClassMethod(cls, sel) : NULL;
    if (!method || method_getNumberOfArguments(method) != 6) return -1;
    IMP imp = method_getImplementation(method);
    // Do not message StoreKit. Only exercise the locally installed IMP.
    if (imp != (IMP)unsupported_postback) return 1;
    __block int calls = 0;
    __block BOOL unsupported = NO;
    ((__typeof__(&unsupported_postback))imp)(cls, sel, 0, SKAdNetworkCoarseConversionValueLow, NO,
        ^(NSError *error) {
            calls++;
            unsupported = [error.domain isEqualToString:NSCocoaErrorDomain] &&
                          error.code == NSFeatureUnsupportedError;
        });
    return absent_before && calls == 1 && unsupported ? 0 : -2;
}

int cc_coarse_values_check(void) {
    if (![SKAdNetworkCoarseConversionValueLow isEqualToString:@"low"] ||
        ![SKAdNetworkCoarseConversionValueMedium isEqualToString:@"medium"] ||
        ![SKAdNetworkCoarseConversionValueHigh isEqualToString:@"high"]) return -1;
    return matches;
}
#endif

__attribute__((constructor))
static void cc_install_coarse(void) {
    install_postback();
#if TARGET_OS_SIMULATOR
    matches = install_values();
#else
    install_values();
#endif
}
