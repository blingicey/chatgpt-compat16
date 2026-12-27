#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#include <math.h>
#include <string.h>

// These names are data even if symkind.py lists them as F. The speech
// attribute is retained as an inert key on 16. Do not invent UIKit trait bits.
NSString *const ccSpeechPriorityKey __asm__("_UIAccessibilitySpeechAttributeAnnouncementPriority")
    = @"GPTCompat16.AccessibilityAnnouncementPriority";
NSString *const ccSpeechPriorityHigh __asm__("_UIAccessibilityPriorityHigh") = @"high";
extern UIAccessibilityTraits ccToggleButtonTrait __asm__("_UIAccessibilityTraitToggleButton"); // Data342.m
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

// Metal's performance-gaming profile is unavailable on 16. The client loads
// a signed machine word (iOS 18.6 method encoding B24@0:8q16). Use an inert
// local key for this unsupported query, never an Objective-C object.
const NSInteger ccGamingProfile __asm__("_NSDeviceCertificationiPhonePerformanceGaming") = -1;
static BOOL ccNoProfile(NSProcessInfo *info, SEL selector, NSInteger profile) { return NO; }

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
static void ccSetUndoInfo(NSUndoManager *manager, SEL selector, id value, id key) {}
static NSUInteger ccUndoCount(NSUndoManager *manager, SEL selector) {
    return (selector == sel_registerName("undoCount") ? manager.canUndo : manager.canRedo) ? 1 : 0;
}
static BOOL ccNoKitFlag(id receiver, SEL selector) { return NO; }
static id ccNoKitCoordinator(id receiver, SEL selector) { return nil; }
static double ccDisplayZoom(id receiver, SEL selector) { return 1.0; }
static void ccIgnoreKitFlag(id receiver, SEL selector, BOOL flag) {}
static void ccIgnoreKitMode(id receiver, SEL selector, NSInteger mode) {}
static void ccIgnoreKitOptions(id receiver, SEL selector, NSUInteger options) {}

// Approximate duration with the natural period of the oscillator. Preserve
// the requested initial velocity; avoid zero stiffness or unbounded damping.
static id ccSpringV(UISpringTimingParameters *params, SEL selector, double duration, double bounce, CGVector v) {
    double period = isfinite(duration) ? fmin(60, fmax(0.01, duration)) : 0.5;
    double ratio = isfinite(bounce) ? fmin(2, fmax(0.01, 1 - bounce)) : 1;
    double omega = 2 * M_PI / period;
    return [params initWithMass:1 stiffness:omega * omega damping:2 * ratio * omega initialVelocity:v];
}
static id ccSpring(UISpringTimingParameters *params, SEL selector, double duration, double bounce) {
    return ccSpringV(params, selector, duration, bounce, CGVectorMake(0, 0));
}

// iOS 16 does not consume these lazy providers. Do not evaluate them from
// a setter (the owner may still be under construction). Existing static
// accessibility values and UIKit's own accessibility hit testing remain.
static void ccIgnoreKitBlock(id receiver, SEL selector, id block) {}
static id ccNoKitHit(id receiver, SEL selector, CGPoint point, id event) { return nil; }

static void ccNoWriteOnlyCalendar(id store, SEL selector, void (^done)(BOOL, NSError *)) {
    // 16 can only ask for full permission. Never broaden a write-only request.
    if (done) dispatch_async(dispatch_get_main_queue(), ^{
        done(NO, [NSError errorWithDomain:NSCocoaErrorDomain code:NSFeatureUnsupportedError userInfo:nil]);
    });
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
        ccAddKitMethod(objc_getClass("NSUndoManager"), "redoActionUserInfoValueForKey:", (IMP)ccUndoInfo, "@@:@");
        ccAddKitMethod(objc_getClass("NSUndoManager"), "setActionUserInfoValue:forKey:", (IMP)ccSetUndoInfo, "v@:@@");
        ccAddKitMethod(objc_getClass("NSUndoManager"), "undoCount", (IMP)ccUndoCount, "Q@:");
        ccAddKitMethod(objc_getClass("NSUndoManager"), "redoCount", (IMP)ccUndoCount, "Q@:");
        ccAddKitMethod(objc_getClass("NSProcessInfo"), "isDeviceCertifiedFor:", (IMP)ccNoProfile, "B@:q");
        ccAddKitMethod(objc_getClass("UISpringTimingParameters"), "initWithDuration:bounce:", (IMP)ccSpring, "@@:dd");
        ccAddKitMethod(objc_getClass("UISpringTimingParameters"), "initWithDuration:bounce:initialVelocity:",
                       (IMP)ccSpringV, "@@:dd{CGVector=dd}");
        ccAddKitMethod(objc_getClass("UITextView"), "isWritingToolsActive", (IMP)ccNoKitFlag, "B@:");
        ccAddKitMethod(objc_getClass("WKWebView"), "isWritingToolsActive", (IMP)ccNoKitFlag, "B@:");
        ccAddKitMethod(objc_getClass("UITextView"), "writingToolsCoordinator", (IMP)ccNoKitCoordinator, "@@:");
        Class phase = objc_getMetaClass("UIUpdateActionPhase");
        Method first = phase ? class_getInstanceMethod(phase, sel_registerName("afterUpdateScheduled")) : NULL;
        Method commit = phase ? class_getInstanceMethod(phase, sel_registerName("beforeCATransactionCommit")) : NULL;
        if (first) ccAddKitMethod(phase, "beforeEventDispatch", method_getImplementation(first), "@@:");
        if (commit) ccAddKitMethod(phase, "afterCADisplayLinkDispatch", method_getImplementation(commit), "@@:");
        // Avoid adding generic accessibility selectors to every NSObject.
        for (NSString *name in @[@"UIView", @"UIAccessibilityElement", @"UIViewController", @"UIBarItem"]) {
            Class cls = NSClassFromString(name);
            for (NSString *setter in @[@"setAccessibilityCustomActionsBlock:", @"setAccessibilityElementsBlock:",
                                       @"setAccessibilityFrameBlock:", @"setAccessibilityMagicTapBlock:"]) {
                ccAddKitMethod(cls, setter.UTF8String, (IMP)ccIgnoreKitBlock, "v@:@?");
            }
            ccAddKitMethod(cls, "setAccessibilityDirectTouchOptions:", (IMP)ccIgnoreKitOptions, "v@:Q");
            ccAddKitMethod(cls, "accessibilityHitTest:withEvent:", (IMP)ccNoKitHit, "@@:{CGPoint=dd}@");
        }
        ccAddKitMethod(objc_getClass("AVCaptureDevice"), "displayVideoZoomFactorMultiplier", (IMP)ccDisplayZoom, "d@:");
        ccAddKitMethod(objc_getClass("AVCaptureDeviceInput"), "setMultichannelAudioMode:", (IMP)ccIgnoreKitMode, "v@:q");
        ccAddKitMethod(objc_getClass("AVCapturePhotoOutput"), "isShutterSoundSuppressionSupported", (IMP)ccNoKitFlag, "B@:");
        ccAddKitMethod(objc_getClass("AVCapturePhotoSettings"), "setShutterSoundSuppressionEnabled:", (IMP)ccIgnoreKitFlag, "v@:B");
        ccAddKitMethod(objc_getClass("AVCaptureSession"), "setConfiguresApplicationAudioSessionToMixWithOthers:",
                       (IMP)ccIgnoreKitFlag, "v@:B");
        ccAddKitMethod(objc_getClass("EKEventStore"), "requestWriteOnlyAccessToEventsWithCompletion:",
                       (IMP)ccNoWriteOnlyCalendar, "v@:@?");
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
    NSMethodSignature *sig = [process methodSignatureForSelector:check];
    if (profile == (IMP)ccNoProfile && sig.numberOfArguments == 3 &&
        strcmp([sig getArgumentTypeAtIndex:2], @encode(NSInteger)) == 0 &&
        !((BOOL (*)(id, SEL, NSInteger))profile)(process, check, ccGamingProfile)) bits |= 32;
#define CC_QUANTITY_VALUE(name) ccQuantity##name,
    NSArray *quantities = @[ CC_QUANTITY_FIELDS(CC_QUANTITY_VALUE) ];
#undef CC_QUANTITY_VALUE
    if (quantities.count == 12 && [NSSet setWithArray:quantities].count == 12 &&
        [quantities.firstObject isEqual:@"HKQuantityTypeIdentifierCyclingCadence"] &&
        [quantities.lastObject isEqual:@"HKQuantityTypeIdentifierWorkoutEffortScore"]) bits |= 64;
    Class phases = objc_getClass("UIUpdateActionPhase");
    SEL before = sel_registerName("beforeEventDispatch"), after = sel_registerName("afterCADisplayLinkDispatch");
    if ([phases respondsToSelector:before] && [phases respondsToSelector:after] &&
        [phases performSelector:before] && [phases performSelector:after]) bits |= 128;
    SEL initSpring = sel_registerName("initWithDuration:bounce:initialVelocity:");
    UISpringTimingParameters *raw = [UISpringTimingParameters alloc];
    if ([raw respondsToSelector:initSpring]) {
        id (*make)(id, SEL, double, double, CGVector) = (void *)[raw methodForSelector:initSpring];
        UISpringTimingParameters *spring = [make(raw, initSpring, 0.3, 0.15, CGVectorMake(0.3, 0.4)) autorelease];
        if (spring && fabs(spring.initialVelocity.dx - 0.3) < 1e-6 &&
            fabs(spring.initialVelocity.dy - 0.4) < 1e-6) bits |= 256;
    } else { [raw release]; }
    if ([UITextView instancesRespondToSelector:sel_registerName("isWritingToolsActive")] &&
        [UITextView instancesRespondToSelector:sel_registerName("writingToolsCoordinator")] &&
        [UIView instancesRespondToSelector:sel_registerName("setAccessibilityFrameBlock:")]) bits |= 512;
    if ([NSUndoManager instancesRespondToSelector:sel_registerName("undoCount")] &&
        [NSUndoManager instancesRespondToSelector:sel_registerName("redoCount")] &&
        [NSUndoManager instancesRespondToSelector:sel_registerName("setActionUserInfoValue:forKey:")]) bits |= 1024;
    return bits;
}
#endif
