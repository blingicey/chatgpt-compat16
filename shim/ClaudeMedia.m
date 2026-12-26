#import <HealthKit/HealthKit.h>
#import <TargetConditionals.h>
#import <objc/runtime.h>

// iOS 16 has no effort-score samples. The unit picker expects a non-null
// object before an unsupported query can fail. This dimensionless placeholder
// is only for configuration. Never convert a reading into or out of it.
static HKUnit *ccEffortConfigurationUnit(id cls, SEL cmd) {
    return [HKUnit countUnit];
}

__attribute__((constructor))
static void ccInstallHealthUnit(void) {
    Class cls = [HKUnit class];
    SEL sel = sel_registerName("appleEffortScoreUnit");
    if (cls && !class_getClassMethod(cls, sel)) {
        class_addMethod(object_getClass(cls), sel, (IMP)ccEffortConfigurationUnit, "@@:");
    }
}

#if TARGET_OS_SIMULATOR
int cc_media_probe_unit(void) {
    Class cls = [HKUnit class];
    SEL sel = sel_registerName("appleEffortScoreUnit");
    if (![cls respondsToSelector:sel]) return 0;
    HKUnit *(*unit)(id, SEL) = (void *)[cls methodForSelector:sel];
    return [unit(cls, sel) isEqual:[HKUnit countUnit]];
}
#endif
