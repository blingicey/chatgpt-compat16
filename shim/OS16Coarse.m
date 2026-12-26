// These imports are NSString * slots, not code. No attribution calls.
// Use the platform strings themselves when present, preserving identity.
#import <Foundation/Foundation.h>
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

#if TARGET_OS_SIMULATOR
static int matches;
int cc_coarse_values_check(void) {
    if (![SKAdNetworkCoarseConversionValueLow isEqualToString:@"low"] ||
        ![SKAdNetworkCoarseConversionValueMedium isEqualToString:@"medium"] ||
        ![SKAdNetworkCoarseConversionValueHigh isEqualToString:@"high"]) return -1;
    return matches;
}
#endif

__attribute__((constructor))
static void cc_install_coarse(void) {
#if TARGET_OS_SIMULATOR
    matches = install_values();
#else
    install_values();
#endif
}
