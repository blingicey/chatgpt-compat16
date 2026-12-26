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
    return bits;
}
#endif
