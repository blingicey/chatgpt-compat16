// ObjC methods added in iOS 17.0 - 18.0 that the app calls without an availability check (its minimum is
// iOS 18). On iOS 16 they are unrecognized selectors -> abort. Found by intersecting the SDK headers
// (tools/objc_new_api.py, CI job objc-api-scan) with the app's selector names.
// Every entry is added only when the class does not already respond (iOS 16 has some of them as SPI).
// Compiled with -fno-objc-arc.
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <AuthenticationServices/AuthenticationServices.h>
#import <EventKit/EventKit.h>
#import <WebKit/WebKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <mach-o/dyld.h>
#import <mach-o/getsect.h>
#pragma clang diagnostic ignored "-Wunguarded-availability-new"
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
#pragma clang diagnostic ignored "-Wobjc-designated-initializers"
#pragma clang diagnostic ignored "-Wobjc-property-implementation"
#pragma clang diagnostic ignored "-Wincomplete-implementation"
#pragma clang diagnostic ignored "-Wobjc-missing-super-calls"

// ---- classes that do not exist on iOS 16

static char kScheme, kHost;
@implementation ASWebAuthenticationSessionCallback
+ (instancetype)callbackWithCustomScheme:(NSString *)customScheme {
    id c = [class_createInstance(self, 0) autorelease];
    objc_setAssociatedObject(c, &kScheme, customScheme, OBJC_ASSOCIATION_COPY);
    return c;
}
+ (instancetype)callbackWithHTTPSHost:(NSString *)host path:(NSString *)path {
    id c = [class_createInstance(self, 0) autorelease];
    objc_setAssociatedObject(c, &kHost, host, OBJC_ASSOCIATION_COPY);
    return c;
}
- (BOOL)matchesURL:(NSURL *)url {
    NSString *s = objc_getAssociatedObject(self, &kScheme), *h = objc_getAssociatedObject(self, &kHost);
    return s ? [url.scheme caseInsensitiveCompare:s] == NSOrderedSame : (h && [url.host isEqualToString:h]);
}
@end

// iOS 16 has no rotation coordinator: the app is used in portrait -> 90 degrees.
@implementation AVCaptureDeviceRotationCoordinator
- (instancetype)initWithDevice:(AVCaptureDevice *)device previewLayer:(CALayer *)previewLayer { return [super init]; }
- (AVCaptureDevice *)device { return nil; }
- (CALayer *)previewLayer { return nil; }
- (CGFloat)videoRotationAngleForHorizonLevelPreview { return 90; }
- (CGFloat)videoRotationAngleForHorizonLevelCapture { return 90; }
@end

// ---- generic implementations

static id r_nil(id s, SEL c) { return nil; }
static NSInteger r_0(id s, SEL c) { return 0; }
static NSInteger r_m1(id s, SEL c) { return -1; }
static CGFloat r_f0(id s, SEL c) { return 0; }
static BOOL r_yes(id s, SEL c) { return YES; }
static id r_arr(id s, SEL c) { return @[]; }
static void v_0(id s, SEL c) {}
static void v_i(id s, SEL c, NSInteger v) {}      // also objects / BOOL
static void v_f(id s, SEL c, CGFloat v) {}

typedef struct { const char *cls, *sel; IMP imp; const char *types; } Entry;
#define G0(c, s) {c, s, (IMP)r_0, "q@:"}
#define GB(c, s) {c, s, (IMP)r_0, "B@:"}
#define GN(c, s) {c, s, (IMP)r_nil, "@@:"}
#define GF(c, s) {c, s, (IMP)r_f0, "d@:"}
#define SI(c, s) {c, s, (IMP)v_i, "v@:q"}
#define SO(c, s) {c, s, (IMP)v_i, "v@:@"}
#define SB(c, s) {c, s, (IMP)v_i, "v@:B"}
#define SF(c, s) {c, s, (IMP)v_f, "v@:d"}
#define V0(c, s) {c, s, (IMP)v_0, "v@:"}
#define TRAITS(c) \
    G0(c, "allowedWritingToolsResultOptions"), SI(c, "setAllowedWritingToolsResultOptions:"), \
    G0(c, "writingToolsBehavior"), SI(c, "setWritingToolsBehavior:"), \
    G0(c, "inlinePredictionType"), SI(c, "setInlinePredictionType:"), \
    G0(c, "mathExpressionCompletionType"), SI(c, "setMathExpressionCompletionType:"), \
    GB(c, "supportsAdaptiveImageGlyph"), SB(c, "setSupportsAdaptiveImageGlyph:")

static const Entry kSimple[] = {
    {"UITraitCollection", "imageDynamicRange", (IMP)r_m1, "q@:"},      // unspecified = -1
    {"UITraitCollection", "sceneCaptureState", (IMP)r_m1, "q@:"},      // unspecified = -1
    G0("UITraitCollection", "listEnvironment"), GN("UITraitCollection", "typesettingLanguage"),
    TRAITS("UITextView"), TRAITS("UITextField"), TRAITS("UISearchBar"),
    G0("UITextView", "borderStyle"), SI("UITextView", "setBorderStyle:"),
    G0("WKWebViewConfiguration", "writingToolsBehavior"), SI("WKWebViewConfiguration", "setWritingToolsBehavior:"),
    GB("WKWebViewConfiguration", "supportsAdaptiveImageGlyph"), SB("WKWebViewConfiguration", "setSupportsAdaptiveImageGlyph:"),
    GN("WKWebsiteDataStore", "identifier"),
    GB("UIScrollView", "isScrollAnimating"), GB("UIScrollView", "isZoomAnimating"),
    SB("UIScrollView", "setBouncesHorizontally:"), SB("UIScrollView", "setBouncesVertically:"),
    SB("UIScrollView", "setTransfersHorizontalScrollingToParent:"), SB("UIScrollView", "setTransfersVerticalScrollingToParent:"),
    GF("UIKeyboardLayoutGuide", "keyboardDismissPadding"), SF("UIKeyboardLayoutGuide", "setKeyboardDismissPadding:"),
    SB("UIKeyboardLayoutGuide", "setUsesBottomSafeArea:"),
    GN("UIPageControl", "progress"), SO("UIPageControl", "setProgress:"),
    SO("UIViewController", "setPreferredTransition:"), V0("UIViewController", "updateTraitsIfNeeded"), V0("UIView", "updateTraitsIfNeeded"),
    {"UITabBarController", "tabs", (IMP)r_arr, "@@:"}, GN("UITabBarController", "selectedTab"),
    G0("UITabBarController", "mode"), SI("UITabBarController", "setMode:"),
    GN("UIImageConfiguration", "locale"),
    GN("UIAccessibilityCustomAction", "category"), SO("UIAccessibilityCustomAction", "setCategory:"),
    GN("UIMenuElement", "selectedImage"), SO("UIMenuElement", "setSelectedImage:"),
    GN("UIWindowSceneActivationRequestOptions", "placement"),
    GN("PKToolPicker", "delegate"), SO("PKToolPicker", "setDelegate:"),
    G0("NSObject", "accessibilityExpandedStatus"),
    G0("AVAudioSession", "renderingMode"),
    V0("AVAudioFile", "close"), {"AVAudioFile", "isOpen", (IMP)r_yes, "B@:"},
    GB("AVCapturePhotoOutput", "isFastCapturePrioritizationSupported"), GB("AVCapturePhotoOutput", "isResponsiveCaptureSupported"),
    GB("AVCapturePhotoOutput", "isZeroShutterLagSupported"), SB("AVCapturePhotoOutput", "setFastCapturePrioritizationEnabled:"),
    SB("AVCapturePhotoOutput", "setResponsiveCaptureEnabled:"), SB("AVCapturePhotoOutput", "setZeroShutterLagEnabled:"),
    {"AVCaptureSession", "controls", (IMP)r_arr, "@@:"},
    G0("PHPickerConfiguration", "mode"), SI("PHPickerConfiguration", "setMode:"),
    SI("PHPickerConfiguration", "setDisabledCapabilities:"), SI("PHPickerConfiguration", "setEdgesWithoutContentMargins:"),
    GN("MKMapItem", "identifier"),
    GB("MXMetaData", "isTestFlightApp"), GB("MXMetaData", "lowPowerModeEnabled"), {"MXMetaData", "pid", (IMP)r_0, "i@:"},
    GN("MXCrashDiagnostic", "exceptionReason"), GN("MXDiagnostic", "signpostData"),
};

// ---- implementations with behaviour (blocks: self first)

static void add(const char *cls, const char *sel, BOOL meta, const char *types, id block) {
    Class c = objc_getClass(cls); if (!c) return;
    if (meta) c = object_getClass(c);
    SEL s = sel_registerName(sel);
    if (!class_getInstanceMethod(c, s)) class_addMethod(c, s, imp_implementationWithBlock(block), types);
}

static AVCaptureVideoOrientation cc_orientation(CGFloat a) {
    switch (((int)a % 360 + 360) % 360) {
        case 0: return AVCaptureVideoOrientationLandscapeRight;
        case 180: return AVCaptureVideoOrientationLandscapeLeft;
        case 270: return AVCaptureVideoOrientationPortraitUpsideDown;
        default: return AVCaptureVideoOrientationPortrait;
    }
}

__attribute__((constructor)) static void gptc_add_objc17(void) {
    @autoreleasepool {
    for (size_t i = 0; i < sizeof kSimple / sizeof *kSimple; i++) {
        Class c = objc_getClass(kSimple[i].cls); if (!c) continue;
        SEL s = sel_registerName(kSimple[i].sel);
        if (!class_getInstanceMethod(c, s)) class_addMethod(c, s, kSimple[i].imp, kSimple[i].types);
    }
    add("ASWebAuthenticationSession", "initWithURL:callback:completionHandler:", NO, "@@:@@@?", ^id(ASWebAuthenticationSession *me, NSURL *url, id cb, id done) {
        NSString *scheme = cb ? objc_getAssociatedObject(cb, &kScheme) : nil;
        if (!scheme) NSLog(@"[GPTCompat16] ASWebAuthenticationSession: https callback is not supported on iOS 16");
        return [me initWithURL:url callbackURLScheme:scheme completionHandler:done];
    });
    add("ASAuthorizationPlatformPublicKeyCredentialProvider", "createCredentialRegistrationRequestWithChallenge:name:userID:requestStyle:", NO, "@@:@@@q",
        ^id(ASAuthorizationPlatformPublicKeyCredentialProvider *me, NSData *ch, NSString *name, NSData *uid, NSInteger style) {
        return [me createCredentialRegistrationRequestWithChallenge:ch name:name userID:uid];
    });
    add("CASpringAnimation", "initWithPerceptualDuration:bounce:", NO, "@@:dd", ^id(CASpringAnimation *me, CFTimeInterval d, CGFloat b) {
        me = [me init]; if (d <= 0) d = 0.01;
        me.mass = 1; me.stiffness = pow(2 * M_PI / d, 2);
        me.damping = b >= 0 ? 4 * M_PI * (1 - MIN(b, 1)) / d : 4 * M_PI / (d * (1 + MAX(b, -0.99)));
        me.duration = me.settlingDuration;
        return me;
    });
    add("AVCaptureConnection", "isVideoRotationAngleSupported:", NO, "B@:d", ^BOOL(AVCaptureConnection *me, CGFloat a) {
        return me.isVideoOrientationSupported && fmod(a, 90) == 0;
    });
    add("AVCaptureConnection", "setVideoRotationAngle:", NO, "v@:d", ^(AVCaptureConnection *me, CGFloat a) {
        if (me.isVideoOrientationSupported) me.videoOrientation = cc_orientation(a);
    });
    add("AVCaptureConnection", "videoRotationAngle", NO, "d@:", ^CGFloat(AVCaptureConnection *me) {
        switch (me.videoOrientation) {
            case AVCaptureVideoOrientationLandscapeRight: return 0;
            case AVCaptureVideoOrientationLandscapeLeft: return 180;
            case AVCaptureVideoOrientationPortraitUpsideDown: return 270;
            default: return 90;
        }
    });
    add("EKEventStore", "requestFullAccessToRemindersWithCompletion:", NO, "v@:@?", ^(EKEventStore *me, EKEventStoreRequestAccessCompletionHandler h) {
        [me requestAccessToEntityType:EKEntityTypeReminder completion:h];
    });
    add("EKEventStore", "requestFullAccessToEventsWithCompletion:", NO, "v@:@?", ^(EKEventStore *me, EKEventStoreRequestAccessCompletionHandler h) {
        [me requestAccessToEntityType:EKEntityTypeEvent completion:h];
    });
    add("NSAttributedString", "attributedStringWithAttachment:attributes:", YES, "@@:@@", ^id(Class me, NSTextAttachment *a, NSDictionary *attrs) {
        NSMutableAttributedString *m = [[[NSAttributedString attributedStringWithAttachment:a] mutableCopy] autorelease];
        if (attrs) [m addAttributes:attrs range:NSMakeRange(0, m.length)];
        return [[[me alloc] initWithAttributedString:m] autorelease];
    });
    add("UIFeedbackGenerator", "feedbackGeneratorForView:", YES, "@@:@", ^id(Class me, UIView *v) { return [[[me alloc] init] autorelease]; });
    add("UIImpactFeedbackGenerator", "feedbackGeneratorWithStyle:forView:", YES, "@@:q@", ^id(Class me, NSInteger st, UIView *v) {
        return [[[me alloc] initWithStyle:st] autorelease];
    });
    add("UIPencilInteraction", "initWithDelegate:", NO, "@@:@", ^id(UIPencilInteraction *me, id<UIPencilInteractionDelegate> d) {
        me = [me init]; me.delegate = d; return me;
    });
    add("WKWebsiteDataStore", "dataStoreForIdentifier:", YES, "@@:@", ^id(Class me, NSUUID *u) { return [WKWebsiteDataStore defaultDataStore]; });
    add("WKWebsiteDataStore", "removeDataStoreForIdentifier:completionHandler:", YES, "v@:@@?", ^(Class me, NSUUID *u, void (^h)(NSError *)) {
        h = [h copy]; dispatch_async(dispatch_get_main_queue(), ^{ if (h) h(nil); [h release]; });
    });
    add("UIScrollView", "stopScrollingAndZooming", NO, "v@:", ^(UIScrollView *me) { [me setContentOffset:me.contentOffset animated:NO]; });
    add("UIControl", "performPrimaryAction", NO, "v@:", ^(UIControl *me) { [me sendActionsForControlEvents:UIControlEventPrimaryActionTriggered]; });
    add("UITabBarController", "initWithTabs:", NO, "@@:@", ^id(UITabBarController *me, NSArray *tabs) { return [me init]; });
    add("UITabBarController", "isTabBarHidden", NO, "B@:", ^BOOL(UITabBarController *me) { return me.tabBar.hidden; });
    add("UITabBarController", "setTabBarHidden:animated:", NO, "v@:BB", ^(UITabBarController *me, BOOL h, BOOL a) { me.tabBar.hidden = h; });
    add("PHLivePhotoView", "contentsRect", NO, "{CGRect={CGPoint=dd}{CGSize=dd}}@:", ^CGRect(id me) { return CGRectMake(0, 0, 1, 1); });
    add("PHLivePhotoView", "setContentsRect:", NO, "v@:{CGRect={CGPoint=dd}{CGSize=dd}}", ^(id me, CGRect r) {});
    for (NSString *c in @[@"UITextView", @"UITextField"])
        add(c.UTF8String, "caretTransformForPosition:", NO, "{CGAffineTransform=dddddd}@:@", ^CGAffineTransform(id me, UITextPosition *p) { return CGAffineTransformIdentity; });
    add("UITextSelectionRect", "transform", NO, "{CGAffineTransform=dddddd}@:", ^CGAffineTransform(id me) { return CGAffineTransformIdentity; });
    for (NSString *c in @[@"UIView", @"UIBarButtonItem"])
        add(c.UTF8String, "frameInView:", NO, "{CGRect={CGPoint=dd}{CGSize=dd}}@:@", ^CGRect(id me, UIView *ref) {
            UIView *v = [me isKindOfClass:UIView.class] ? me : [me valueForKey:@"view"];
            return v ? [v convertRect:v.bounds toView:ref] : CGRectNull;
        });
    }
}

// ---- simulator self-check: selectors the app references that no loaded class implements on this iOS

static void cc_collect(Class c, CFMutableSetRef set) {
    unsigned n = 0; Method *m = class_copyMethodList(c, &n);
    for (unsigned i = 0; i < n; i++) CFSetAddValue(set, method_getName(m[i]));
    free(m);
}

void gptc_dump_unimplemented_selectors(void) {
    CFMutableSetRef have = CFSetCreateMutable(NULL, 0, NULL);
    unsigned n = 0; Class *cl = objc_copyClassList(&n);
    for (unsigned i = 0; i < n; i++) { cc_collect(cl[i], have); cc_collect(object_getClass((id)cl[i]), have); }
    free(cl);
    NSMutableSet *miss = [NSMutableSet set]; NSUInteger total = 0;
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        const char *p = _dyld_get_image_name(i);
        if (!strstr(p, "/ChatGPT.app/")) continue;
        const struct mach_header_64 *mh = (const void *)_dyld_get_image_header(i);
        for (int k = 0; k < 2; k++) {
            unsigned long sz = 0; SEL *r = (SEL *)getsectiondata(mh, k ? "__DATA_CONST" : "__DATA", "__objc_selrefs", &sz);
            for (unsigned long j = 0; r && j < sz / sizeof(SEL); j++) {
                total++;
                if (!CFSetContainsValue(have, r[j])) [miss addObject:[NSString stringWithFormat:@"%s\t%s", sel_getName(r[j]), strrchr(p, '/') + 1]];
            }
        }
    }
    CFRelease(have);
    NSString *out = [[miss.allObjects sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@"\n"];
    [out writeToFile:[NSTemporaryDirectory() stringByAppendingPathComponent:@"unimplemented_sels.txt"] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    NSLog(@"[GPTCompat16] selector self-check: %lu refs, %lu unimplemented", (unsigned long)total, (unsigned long)miss.count);
    // the crash seen on device (2026-12-24): these must all answer now
    UITraitCollection *t = UITraitCollection.currentTraitCollection;
    NSLog(@"[GPTCompat16] traits: idr=%ld scs=%ld le=%ld", (long)t.imageDynamicRange, (long)t.sceneCaptureState, (long)t.listEnvironment);
}
