#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

// These names are data even if symkind.py lists them as F. The speech
// attribute is retained as an inert key on 16. Do not invent UIKit trait bits.
NSString *const ccSpeechPriorityKey __asm__("_UIAccessibilitySpeechAttributeAnnouncementPriority")
    = @"GPTCompat16.AccessibilityAnnouncementPriority";
NSString *const ccSpeechPriorityHigh __asm__("_UIAccessibilityPriorityHigh") = @"high";
const uint64_t ccToggleButtonTrait __asm__("_UIAccessibilityTraitToggleButton") = 1ULL; // button
NSString *const ccExternalDeviceType __asm__("_AVCaptureDeviceTypeExternal") = @"AVCaptureDeviceTypeExternal";

// Identifier strings are lookup keys only. The existing quantity initializer
// asks HealthKit, and an unavailable measurement remains nil. Never map a
// type to another measurement, register a type, or request any Health data.
#define CC_QUANTITY_FIELDS(X) \
    X(CyclingCadence) X(CyclingFunctionalThresholdPower) X(CyclingPower) X(CyclingSpeed) \
    X(DistanceCrossCountrySkiing) X(DistancePaddleSports) X(DistanceRowing) X(DistanceSkatingSports) \
    X(EstimatedWorkoutEffortScore) X(PhysicalEffort) X(TimeInDaylight) X(WorkoutEffortScore)
#define CC_QUANTITY(name) NSString *const ccQuantity##name __asm__("_HKQuantityTypeIdentifier" #name) \
    = @"HKQuantityTypeIdentifier" #name;
CC_QUANTITY_FIELDS(CC_QUANTITY)
#undef CC_QUANTITY

// Metal's performance-gaming profile is not available on iOS 16.
NSString *const ccGamingProfile __asm__("_NSDeviceCertificationiPhonePerformanceGaming")
    = @"NSDeviceCertificationiPhonePerformanceGaming";
static BOOL ccNoProfile(NSProcessInfo *info, SEL selector, id profile) { return NO; }

// The shared ObjC17.m implementation records these three timestamps on
// display-link ticks. Outside a link, supply a fresh monotonic approximation.
@interface CC16UpdateInfo : NSObject
@property(nonatomic) CFTimeInterval modelTime, estimatedPresentationTime, completionDeadlineTime;
@end

static id ccInfoForView(Class cls, SEL selector, UIView *view) {
    if (![NSThread isMainThread] || !view.window) return nil;
    NSInteger fps = view.window.screen.maximumFramesPerSecond;
    CC16UpdateInfo *info = [[[cls alloc] init] autorelease];
    info.modelTime = CACurrentMediaTime();
    info.estimatedPresentationTime = info.modelTime + 1.0 / (fps > 0 ? fps : 60);
    info.completionDeadlineTime = info.estimatedPresentationTime;
    return info;
}

static id ccRegionCode(NSLocale *locale, SEL selector) {
    return [locale objectForKey:NSLocaleCountryCode];
}

static BOOL ccMultichannelSupported(id input, SEL selector, NSInteger mode) {
    return NO;
}

static id ccUndoInfo(NSUndoManager *manager, SEL selector, id key) {
    return nil; // iOS 16 has no per-action user info.
}

static void ccAddKitMethod(Class cls, const char *name, IMP imp, const char *types) {
    SEL sel = sel_registerName(name);
    if (cls && !class_getInstanceMethod(cls, sel)) class_addMethod(cls, sel, imp, types);
}

__attribute__((constructor))
static void ccInstallKit(void) {
    @autoreleasepool {
        ccAddKitMethod(objc_getMetaClass("UIUpdateInfo"), "currentUpdateInfoForView:", (IMP)ccInfoForView, "@@:@");
        ccAddKitMethod(objc_getClass("NSLocale"), "regionCode", (IMP)ccRegionCode, "@@:");
        ccAddKitMethod(objc_getClass("AVCaptureDeviceInput"), "isMultichannelAudioModeSupported:",
                       (IMP)ccMultichannelSupported, "B@:q");
        ccAddKitMethod(objc_getClass("NSUndoManager"), "undoActionUserInfoValueForKey:", (IMP)ccUndoInfo, "@@:@");
        ccAddKitMethod(objc_getClass("NSProcessInfo"), "isDeviceCertifiedFor:", (IMP)ccNoProfile, "B@:@");
    }
}

#if TARGET_OS_SIMULATOR
int cc_claudekit_methods(void) {
    int bits = 0;
    Class cls = objc_getClass("UIUpdateInfo");
    SEL sel = sel_registerName("currentUpdateInfoForView:");
    if (cls && [cls respondsToSelector:sel]) {
        id (*get)(Class, SEL, UIView *) = (void *)[cls methodForSelector:sel];
        UIView *view = [[[UIView alloc] initWithFrame:CGRectZero] autorelease];
        if (!get(cls, sel, view)) bits |= 1;
        UIWindow *window = [[[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 40, 40)] autorelease];
        [window addSubview:view];
        CC16UpdateInfo *info = get(cls, sel, view);
        if (info.modelTime > 0 && info.estimatedPresentationTime > info.modelTime) bits |= 2;
        [view removeFromSuperview];
    }
    NSLocale *locale = [[[NSLocale alloc] initWithLocaleIdentifier:@"en_US"] autorelease];
    SEL region = sel_registerName("regionCode");
    if ([locale respondsToSelector:region] && [[locale performSelector:region] isEqual:@"US"]) bits |= 4;
    if ([NSUndoManager instancesRespondToSelector:sel_registerName("undoActionUserInfoValueForKey:")]) bits |= 8;
    if (ccToggleButtonTrait == UIAccessibilityTraitButton && ccSpeechPriorityKey.length &&
        ccSpeechPriorityHigh.length && ccExternalDeviceType.length) bits |= 16;
    NSProcessInfo *process = [NSProcessInfo processInfo];
    SEL check = sel_registerName("isDeviceCertifiedFor:");
    IMP profile = [process respondsToSelector:check] ? [process methodForSelector:check] : NULL;
    if (profile == (IMP)ccNoProfile &&
        !((BOOL (*)(id, SEL, id))profile)(process, check, ccGamingProfile)) bits |= 32;
#define CC_QUANTITY_VALUE(name) ccQuantity##name,
    NSArray *quantities = @[ CC_QUANTITY_FIELDS(CC_QUANTITY_VALUE) ];
#undef CC_QUANTITY_VALUE
    if (quantities.count == 12 && [NSSet setWithArray:quantities].count == 12 &&
        [quantities.firstObject isEqual:@"HKQuantityTypeIdentifierCyclingCadence"] &&
        [quantities.lastObject isEqual:@"HKQuantityTypeIdentifierWorkoutEffortScore"]) bits |= 64;
    return bits;
}
#endif
