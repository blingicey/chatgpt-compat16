// Objective-C compatibility smoke tests. The device build emits no test symbols.
#import <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <AVFoundation/AVFoundation.h>
#import <WebKit/WebKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#pragma clang diagnostic ignored "-Wunguarded-availability-new"

extern int32_t cc_traits_smoke(UIView *view);
extern BOOL gptc_webstore_shim_active(void);
@interface CC16SmokeTrait : NSObject @end
@implementation CC16SmokeTrait @end
static void ccObjCReport(NSString *test, NSString *line, NSMutableString *output) {
    [output appendFormat:@"%@\n", line];
    fprintf(stderr, "[GPTCompat16][selftest:%s] %s\n", test.UTF8String, line.UTF8String);
    NSString *base = [NSTemporaryDirectory() stringByAppendingPathComponent:@"cc_out"];
    [NSFileManager.defaultManager createDirectoryAtPath:base withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *file = [NSString stringWithFormat:@"selftest_%@.txt",test];
    [output writeToFile:[base stringByAppendingPathComponent:file] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
}
static void ccObjCLine(NSString *line, NSMutableString *output) { ccObjCReport(@"objc", line, output); }
static void ccObjCTests(FILE *smoke, void (^check)(NSString *, BOOL)) {
    for (NSString *name in @[@"AVCaptureEventInteraction", @"MXSignpostRecord", @"UIStandardTextCursorView",
          @"UITab", @"UITextItemMenuConfiguration", @"UITextSelectionDisplayInteraction", @"UIUpdateActionPhase",
          @"UIUpdateLink", @"UIViewControllerTransition", @"UIZoomTransitionOptions"]) {
        Class cls = objc_getClass(name.UTF8String);
        Class sym = (Class)dlsym(RTLD_DEFAULT, [@"OBJC_CLASS_$_" stringByAppendingString:name].UTF8String);
        check([@"class." stringByAppendingString:name], cls && cls == sym);
    }
    UITraitCollection *traits = UITraitCollection.currentTraitCollection;
    check(@"traits.imageDynamicRange", [traits respondsToSelector:@selector(imageDynamicRange)]
          && traits.imageDynamicRange == UIImageDynamicRangeUnspecified);
    if (smoke) fprintf(smoke, "traits imageDynamicRange=%ld sceneCaptureState=%ld listEnvironment=%ld\n",
                       (long)traits.imageDynamicRange, (long)traits.sceneCaptureState, (long)traits.listEnvironment);
    UITraitCollection *base = [UITraitCollection traitCollectionWithTraits:^(id<UIMutableTraits> t) {
        t.userInterfaceStyle = UIUserInterfaceStyleDark; t.displayScale = 2;
    }];
    check(@"traits.factory", base.userInterfaceStyle == UIUserInterfaceStyleDark && base.displayScale == 2);
    Class customKey = [CC16SmokeTrait class];
    SEL replace = sel_registerName("traitCollectionByReplacingObject:forTrait:");
    SEL get = sel_registerName("objectForTrait:");
    id updated = ((id (*)(id, SEL, id, Class))objc_msgSend)(base, replace, @"test", customKey);
    id newValue = ((id (*)(id, SEL, Class))objc_msgSend)(updated, get, customKey);
    id oldValue = ((id (*)(id, SEL, Class))objc_msgSend)(base, get, customKey);
    check(@"traits.custom", [newValue isEqual:@"test"] && [updated displayScale] == 2);
    check(@"traits.immutable", updated != base && !oldValue);
    UIImageView *image = [[[UIImageView alloc] init] autorelease];
    check(@"image.range", [image respondsToSelector:@selector(imageDynamicRange)] && image.imageDynamicRange == UIImageDynamicRangeUnspecified);
    AVSampleBufferDisplayLayer *layer = [AVSampleBufferDisplayLayer layer];
    id renderer = layer.sampleBufferRenderer;
    check(@"video.renderer", renderer == layer && [renderer respondsToSelector:@selector(enqueueSampleBuffer:)]
           && [renderer respondsToSelector:@selector(flushWithRemovalOfDisplayedImage:completionHandler:)]);
    UITextView *text = [[[UITextView alloc] initWithFrame:CGRectMake(0, 0, 100, 50)] autorelease];
    text.inlinePredictionType = UITextInlinePredictionTypeNo;
    check(@"text.prediction", text.inlinePredictionType == UITextInlinePredictionTypeNo);
    text.keyboardLayoutGuide.keyboardDismissPadding = 7.25;
    check(@"keyboard.padding", text.keyboardLayoutGuide.keyboardDismissPadding == 7.25);
    CGAffineTransform transform = text.beginningOfDocument ? [text caretTransformForPosition:text.beginningOfDocument] : CGAffineTransformMakeScale(0, 0);
    check(@"text.transform", CGAffineTransformIsIdentity(transform));
    UIView *v = [[[UIView alloc] init] autorelease];
    Class capture = objc_getClass("AVCaptureEventInteraction");
    id<UIInteraction> interaction = [((id (*)(id, SEL, id))objc_msgSend)([capture alloc], sel_registerName("initWithEventHandler:"), ^(id e){}) autorelease];
    if (interaction) [v addInteraction:interaction];
    check(@"capture.attached", interaction.view == v);
    if (interaction) [v removeInteraction:interaction];
    check(@"capture.detached", interaction && !interaction.view);
    id<UIInteraction> selection = [((id (*)(id, SEL, id))objc_msgSend)([objc_getClass("UITextSelectionDisplayInteraction") alloc], sel_registerName("initWithTextInput:"), text) autorelease];
    if (selection) [text addInteraction:selection];
    ((void (*)(id, SEL, BOOL))objc_msgSend)(selection, sel_registerName("setActivated:"), YES);
    id cursor = ((id (*)(id, SEL))objc_msgSend)(selection, sel_registerName("cursorView"));
    check(@"selection.cursor", selection.view == text && [cursor isKindOfClass:objc_getClass("UIStandardTextCursorView")]);
    if (selection) [text removeInteraction:selection];
    id transition = [[[objc_getClass("UIViewControllerTransition") alloc] init] autorelease];
    UIViewController *vc = [[[UIViewController alloc] init] autorelease];
    vc.preferredTransition = transition;
    check(@"transition.stored", transition && vc.preferredTransition == transition);
    __block NSUInteger requested = 0;
    NSMutableArray *tabs = [NSMutableArray array];
    for (NSString *key in @[@"A", @"B", @"C"]) {
        id tab = ((id (*)(id, SEL, id, id, id, id))objc_msgSend)([objc_getClass("UITab") alloc],
            sel_registerName("initWithTitle:image:identifier:viewControllerProvider:"), key, nil, key,
            ^UIViewController *(id item) { requested++; return [[[UIViewController alloc] init] autorelease]; });
        if (tab) [tabs addObject:[tab autorelease]];
    }
    UITabBarController *host = [[[UITabBarController alloc] initWithTabs:tabs] autorelease];
    check(@"tabs.providers", host.viewControllers.count == 3 && requested == 3);
    if (tabs.count == 3) {
        UITab *last = tabs.lastObject;
        host.selectedTab = last;
        last.badgeValue = @"5";
        check(@"tabs.selection", host.selectedIndex == 2 && host.selectedTab == last && requested == 3);
        check(@"tabs.badge", [host.selectedViewController.tabBarItem.badgeValue isEqualToString:@"5"]);
        last.accessibilityIdentifier = @"cc.tab";
        check(@"tabs.accessibility", [host.selectedViewController.tabBarItem.accessibilityIdentifier isEqual:@"cc.tab"]);
        UITab *first = tabs.firstObject;
        first.hidden = YES;
        check(@"tabs.hide", host.viewControllers.count == 2 && first.tabBarController == host && host.selectedTab == last);
        first.hidden = NO;
        check(@"tabs.restore", host.viewControllers.count == 3 && requested == 3 && host.selectedTab == last);
    }
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    __block NSUInteger taps = 0;
    [button addAction:[UIAction actionWithHandler:^(UIAction *a) { taps++; }] forControlEvents:UIControlEventPrimaryActionTriggered];
    button.enabled = NO;
    [button performPrimaryAction];
    button.enabled = YES;
    [button performPrimaryAction];
    check(@"button.disabled", taps == 1);
}
void gptc_objc17_smoke(FILE *output) {
    if (!getenv("SIMULATOR_DEVICE_NAME") || !output) return;
    ccObjCTests(output, ^(NSString *key, BOOL ok) {
        fprintf(output, "%s %s\n", ok ? "PASS" : "FAIL", key.UTF8String); fflush(output);
    });
}

void cc_selftest_objc(void) {
    if (!getenv("SIMULATOR_DEVICE_NAME")) return;
    NSMutableString *output = [NSMutableString string];
    __block unsigned pass = 0, fail = 0;
    void (^check)(NSString *, BOOL) = ^(NSString *key, BOOL ok) {
        if (ok) pass++; else fail++;
        ccObjCLine([NSString stringWithFormat:ok ? @"PASS %@ true" : @"FAIL %@ expected=true got=false", key], output);
    };
    void (^done)(void) = ^{ ccObjCLine([NSString stringWithFormat:@"DONE objc pass=%u fail=%u",pass,fail],output); };
    @try {
        ccObjCTests(NULL, check);
        UIWindowScene *scene = nil;
        for (UIScene *candidate in UIApplication.sharedApplication.connectedScenes)
            if ([candidate isKindOfClass:UIWindowScene.class]) { scene = (UIWindowScene *)candidate; break; }
        if (!scene) { check(@"link.scene", NO); done(); return; }
        UIWindow *window = [[[UIWindow alloc] initWithWindowScene:scene] autorelease];
        window.windowLevel = -10;
        window.rootViewController = [[[UIViewController alloc] init] autorelease];
        window.hidden = NO;
        UIView *probe = [[[UIView alloc] initWithFrame:CGRectMake(0, 0, 10, 10)] autorelease];
        [window.rootViewController.view addSubview:probe];
        check(@"traits.change", cc_traits_smoke(probe) == 1);
        NSHashTable *released = [NSHashTable weakObjectsHashTable];
        __block unsigned orphanTicks = 0;
        @autoreleasepool {
            UIUpdateLink *temporary = [(Class)objc_getClass("UIUpdateLink") updateLinkForWindowScene:scene];
            [temporary addActionWithHandler:^(UIUpdateLink *sender, UIUpdateInfo *info) { orphanTicks++; }];
            temporary.enabled = YES;
            [released addObject:temporary];
        }
        check(@"link.release", !released.anyObject);
        __block unsigned ticks = 0, order = 0;
        __block BOOL bad = NO;
        UIUpdateLink *link = [(Class)objc_getClass("UIUpdateLink") updateLinkForWindowScene:scene];
        NSHashTable *expected = [NSHashTable weakObjectsHashTable];
        [expected addObject:link];
        [link addActionToPhase:[(Class)objc_getClass("UIUpdateActionPhase") afterUpdateComplete]
                       handler:^(UIUpdateLink *sender, UIUpdateInfo *info) {
            if (order != 1 || info.modelTime <= 0 || sender != expected.anyObject || !NSThread.isMainThread) bad = YES;
            order = 0; ticks++;
            if (ticks == 2) sender.enabled = NO;
        }];
        [link addActionToPhase:[(Class)objc_getClass("UIUpdateActionPhase") beforeCATransactionCommit]
                       handler:^(UIUpdateLink *sender, UIUpdateInfo *info) {
            if (order != 0) bad = YES;
            order = 1;
        }];
        link.requiresContinuousUpdates = YES;
        link.enabled = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            // UIKit may need more than one run-loop turn to finish appearance.
            // Retain this test-only window until the frame checks have settled.
            window.hidden = YES;
            check(@"link.clock", !bad && ticks == 2);
            check(@"link.disabled", !link.enabled);
            check(@"link.orphan", orphanTicks == 0);
            link.enabled = NO;
            done();
        });
    } @catch (NSException *exception) {
        check([@"exception." stringByAppendingString:exception.name], NO);
        done();
    }
}

// An independent native frame count distinguishes a stalled simulator from a
// link that has stopped delivering while the native clock keeps advancing.
@interface CC16FrameMeter : NSObject
@property(nonatomic) unsigned frames;
- (void)tick:(CADisplayLink *)sender;
@end
@implementation CC16FrameMeter
- (void)tick:(CADisplayLink *)sender { _frames++; }
@end
static void ccPollFrameProgress(CFTimeInterval deadline, BOOL (^check)(BOOL)) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        BOOL expired = CACurrentMediaTime() >= deadline;
        if (!check(expired) && !expired) ccPollFrameProgress(deadline, check);
    });
}

// Exercise the replacement link's lifetime without a key window or process-wide
// frame observers. These probes depend on the shim's main-queue serialization.
void cc_selftest_objclife(void) {
    if (!getenv("SIMULATOR_DEVICE_NAME")) return;
    NSMutableString *output = [NSMutableString string];
    __block unsigned pass = 0, fail = 0;
    void (^check)(NSString *, BOOL, unsigned) = ^(NSString *key, BOOL ok, unsigned count) {
        if (ok) pass++; else fail++;
        ccObjCReport(@"objclife", [NSString stringWithFormat:@"%@ %@ count=%u",ok ? @"PASS" : @"FAIL",key,count],output);
    };
    void (^done)(void) = ^{
        ccObjCReport(@"objclife", [NSString stringWithFormat:@"DONE objclife pass=%u fail=%u",pass,fail],output);
    };
    UIWindowScene *scene = nil;
    for (UIScene *candidate in UIApplication.sharedApplication.connectedScenes) {
        if ([candidate isKindOfClass:UIWindowScene.class] && candidate.activationState == UISceneActivationStateForegroundActive) {
            scene = (UIWindowScene *)candidate;
            break;
        }
    }
    Class cls = objc_getClass("UIUpdateLink");
    if (!scene || !cls) { check(@"scene", NO, 0); done(); return; }
    CFTimeInterval start = CACurrentMediaTime();
    __block CFTimeInterval queued = 0, firstTick = 0, lastTick = 0;
    __block unsigned stray = 0, primary = 0, late = 0, stoppedAt = 0;
    __block BOOL wrongQueue = NO, wrongPhase = NO;
    NSHashTable *released = [NSHashTable weakObjectsHashTable];
    for (unsigned i = 0; i < 96; i++) {
        @autoreleasepool {
            UIUpdateLink *link = [cls updateLinkForWindowScene:scene];
            [released addObject:link];
            [link addActionWithHandler:^(UIUpdateLink *sender, UIUpdateInfo *info) { stray++; }];
            link.enabled = YES;
            if (i % 2) link.enabled = NO;
        }
    }
    check(@"release96", released.allObjects.count == 0, (unsigned)released.allObjects.count);

    NSHashTable *resources = [NSHashTable weakObjectsHashTable];
    UIUpdateLink *orphan;
    @autoreleasepool {
        UIView *anchor = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 1, 1)];
        NSObject *captured = [[NSObject alloc] init];
        [resources addObject:captured];
        orphan = [[cls updateLinkForView:anchor] retain];
        [orphan addActionWithHandler:^(UIUpdateLink *sender, UIUpdateInfo *info) {
            if ([captured isKindOfClass:NSObject.class]) stray++;
        }];
        orphan.enabled = YES;
        [captured release];
        [anchor release];
        check(@"handlerRetained", resources.anyObject != nil, (unsigned)resources.allObjects.count);
    }
    [orphan autorelease];

    UIUpdateLink *active = [cls updateLinkForWindowScene:scene];
    active.requiresContinuousUpdates = YES;
    CC16FrameMeter *meter = [[[CC16FrameMeter alloc] init] autorelease];
    CADisplayLink *reference = [CADisplayLink displayLinkWithTarget:meter selector:@selector(tick:)];
    reference.preferredFrameRateRange = CAFrameRateRangeMake(15, 30, 30);
    [reference addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        @autoreleasepool {
            active.enabled = NO;
            active.preferredFrameRateRange = CAFrameRateRangeMake(15, 30, 30);
            [active addActionWithHandler:^(UIUpdateLink *sender, UIUpdateInfo *info) {
                if (!NSThread.isMainThread) wrongQueue = YES;
                primary++;
                if (primary != 1) return;
                firstTick = CACurrentMediaTime() - start;
                [sender addActionWithHandler:^(UIUpdateLink *next, UIUpdateInfo *update) {
                    if (!NSThread.isMainThread) wrongQueue = YES;
                    if (primary != late + 2) wrongPhase = YES;
                    if (++late == 2) {
                        lastTick = CACurrentMediaTime() - start;
                        stoppedAt = meter.frames;
                        next.enabled = NO;
                    }
                }];
            }];
            active.enabled = YES;
            dispatch_async(dispatch_get_main_queue(), ^{ queued = CACurrentMediaTime() - start; });
        }
    });
    ccPollFrameProgress(start + 6.5, ^BOOL(BOOL expired) {
        BOOL settled = queued > 0 && late >= 2 && meter.frames >= stoppedAt + 2;
        if (!expired && (!settled || orphan.enabled || resources.anyObject)) return NO;
        [reference invalidate];
        ccObjCReport(@"objclife", [NSString stringWithFormat:
            @"FRAME native=%u stoppedAt=%u primary=%u appended=%u queued=%.3f first=%.3f last=%.3f elapsed=%.3f scene=%ld expired=%d",
            meter.frames, stoppedAt, primary, late, queued, firstTick, lastTick, CACurrentMediaTime() - start,
            (long)scene.activationState, expired],output);
        check(@"orphanStopped", !orphan.enabled, (unsigned)orphan.enabled);
        check(@"handlerReleased", !resources.anyObject, (unsigned)resources.allObjects.count);
        check(@"noStrayFrames", stray == 0, stray);
        check(@"backgroundStart", !expired && settled && primary == 3 && !wrongQueue && !active.enabled, primary);
        check(@"nextFrame", late == 2 && !wrongPhase, late);
        CAFrameRateRange range = active.preferredFrameRateRange;
        check(@"rate", range.minimum == 15 && range.maximum == 30 && range.preferred == 30, (unsigned)range.preferred);
        active.enabled = NO;
        orphan.enabled = NO;
        done();
        return YES;
    });
}


@interface CCTextReply : NSObject @end
@implementation CCTextReply
- (NSInteger)cc_missingSafetyScalar { return 83; }
@end
@interface CCTextFast : UITextField @end
@implementation CCTextFast
- (id)forwardingTargetForSelector:(SEL)s {
    id target = [super forwardingTargetForSelector:s];
    if (!target && s == @selector(cc_missingSafetyScalar)) return [[[CCTextReply alloc] init] autorelease];
    return target;
}
@end
@interface CCTextFull : UITextView @end
@implementation CCTextFull
- (NSMethodSignature *)methodSignatureForSelector:(SEL)s {
    if (s == @selector(cc_missingSafetyScalar)) return [CCTextReply instanceMethodSignatureForSelector:s];
    return [super methodSignatureForSelector:s];
}
- (void)forwardInvocation:(NSInvocation *)inv {
    if (inv.selector == @selector(cc_missingSafetyScalar)) {
        [inv invokeWithTarget:[[[CCTextReply alloc] init] autorelease]];
    } else [super forwardInvocation:inv];
}
@end

// Standalone fixture only. No requests, shared website store or real session.
extern NSString *gptc_test_exception_reason(NSString *);
extern NSString *gptc_test_callback_scheme(NSString *, NSString *, NSString *);
extern int gptc_test_witness_refusal(void);
static NSString *ccProbeLog(void) {
    NSString *path = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/GPTCompat16.log"];
    return [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL] ?: @"";
}

// Record which public forwarding paths a receiver uses without logging private data.
static void ccProbeReceiver(NSString *key, id receiver, SEL missing, NSMutableString *output,
                            void (^check)(NSString *,BOOL)) {
    Class kind = object_getClass(receiver);
    SEL target = @selector(forwardingTargetForSelector:);
    SEL invocation = @selector(forwardInvocation:);
    SEL dnr = @selector(doesNotRecognizeSelector:);
    NSString *(^owner)(SEL) = ^NSString *(SEL s) {
        if (!kind) return @"absent";
        Class cls = kind;
        while (class_getSuperclass(cls) &&
               class_getMethodImplementation(cls,s) == class_getMethodImplementation(class_getSuperclass(cls),s))
            cls = class_getSuperclass(cls);
        return NSStringFromClass(cls);
    };
    [output appendFormat:@"family %@ target=%@ invocation=%@ dnr=%@\n", key, owner(target), owner(invocation), owner(dnr)];
    BOOL ok = NO;
    @try {
        ok = receiver && ![receiver respondsToSelector:missing] &&
             ![receiver forwardingTargetForSelector:missing] &&
             ((NSInteger(*)(id,SEL))objc_msgSend)(receiver,missing) == 0 &&
             ![receiver respondsToSelector:missing] && !class_getInstanceMethod(kind,missing);
    } @catch (NSException *exception) {
        [output appendFormat:@"declined %@ isInvalidArgument=%d\n", key,
             [exception.name isEqual:NSInvalidArgumentException]];
    }
    check(key,ok);
}

void cc_selftest_diagnostics(void) {
    if (!getenv("SIMULATOR_DEVICE_NAME") || ![NSBundle.mainBundle.bundleIdentifier isEqual:@"org.compat16.fixture"]) return;
    NSMutableString *output = [NSMutableString string];
    __block unsigned pass = 0, fail = 0;
    void (^check)(NSString *, BOOL) = ^(NSString *key, BOOL ok) {
        if (ok) pass++; else fail++;
        ccObjCReport(@"diagnostics", [NSString stringWithFormat:@"%@ %@",ok ? @"PASS" : @"FAIL",key],output);
    };
    check(@"instance", [gptc_test_exception_reason(@"-[UIView x:y:]: unrecognized selector sent to instance 0x123")
                         isEqual:@"-[UIView x:y:]"]);
    check(@"class", [gptc_test_exception_reason(@"+[Fixture.Widget methodName]: unrecognized selector sent to class 0x123")
                      isEqual:@"+[Fixture.Widget methodName]"]);
    NSString *oversized = [@"abc" stringByPaddingToLength:220 withString:@"x" startingAtIndex:0];
    NSString *tooLong = [NSString stringWithFormat:@"-[UIView %@]: unrecognized selector", oversized];
    BOOL redacted = [gptc_test_exception_reason(nil) isEqual:@"redacted"];
    for (NSString *bad in @[@"unrecognized selector text", @"arbitrary: unrecognized selector",
                @"-[UIView first\nsecond]: unrecognized selector", @"+[Foo text here]: unrecognized selector",
                @"-[View name] extra: unrecognized selector", @"other reason", tooLong])
        redacted &= [gptc_test_exception_reason(bad) isEqual:@"redacted"];
    check(@"redacted",redacted);

    NSUInteger start = ccProbeLog().length;
    BOOL unchanged = gptc_test_witness_refusal();
    NSString *scheme = gptc_test_callback_scheme(@"example.invalid", @"/sample/path?omitQuery#omitFragment",nil);
    NSString *custom = gptc_test_callback_scheme(@"custom.invalid",@"/custom",@"custom");
    gptc_test_callback_scheme(@"omitUser@example.invalid",@"/sample/omit\nLine",nil);
    NSString *contents = ccProbeLog();
    NSString *delta = contents.length >= start ? [contents substringFromIndex:start] : @"";
    check(@"witness",unchanged && [delta containsString:@"[witness] #-1 unknown slots=0: no conformance descriptor"]);
    check(@"https", !scheme && [delta containsString:@"[callback] unsupported https host=example.invalid path=/sample/path\n"]);
    check(@"privacy", ![delta containsString:@"omit"] && ![delta containsString:@"#omitFragment"] &&
          [custom isEqual:@"custom"] && ![delta containsString:@"custom.invalid"] &&
          [delta componentsSeparatedByString:@"[callback] unsupported https "].count == 3);

    SEL missing = sel_registerName("cc_missingSafetyScalar");
    ccProbeReceiver(@"controller", [[[UIViewController alloc] init] autorelease],missing,output,check);
    ccProbeReceiver(@"field", [[[UITextField alloc] initWithFrame:CGRectZero] autorelease],missing,output,check);
    ccProbeReceiver(@"text", [[[UITextView alloc] initWithFrame:CGRectZero] autorelease],missing,output,check);
    ccProbeReceiver(@"scroll", [[[UIScrollView alloc] initWithFrame:CGRectZero] autorelease],missing,output,check);
    UICollectionViewFlowLayout *layout = [[[UICollectionViewFlowLayout alloc] init] autorelease];
    ccProbeReceiver(@"collection", [[[UICollectionView alloc] initWithFrame:CGRectZero collectionViewLayout:layout] autorelease],
                    missing,output,check);
    WKWebViewConfiguration *config = [[[WKWebViewConfiguration alloc] init] autorelease];
    config.websiteDataStore = WKWebsiteDataStore.nonPersistentDataStore;
    WKWebView *web = [[[WKWebView alloc] initWithFrame:CGRectZero configuration:config] autorelease];
    ccProbeReceiver(@"web",web,missing,output,check);
    ccProbeReceiver(@"layer",[CALayer layer],missing,output,check);
    ccProbeReceiver(@"application",UIApplication.sharedApplication,missing,output,check);
    for (Class c in @[CCTextFast.class, CCTextFull.class]) {
        BOOL ok = NO;
        @try {
            id receiver = [[[c alloc] initWithFrame:CGRectZero] autorelease];
            ok = ((NSInteger(*)(id,SEL))objc_msgSend)(receiver,missing) == 83;
        } @catch (NSException *exc) { ok = NO; }
        check(c == CCTextFast.class ? @"customFast" : @"customFull",ok);
    }
    ccObjCReport(@"diagnostics",[NSString stringWithFormat:@"DONE diagnostics pass=%u fail=%u",pass,fail],output);
}

// Synthetic identifiers only. No web view, requests, website data, cookies,
// shared store or account objects are accessed by this fixture.
void cc_selftest_webstore(void) {
    if (!getenv("SIMULATOR_DEVICE_NAME")) return;
    NSMutableString *output = [NSMutableString string];
    __block unsigned pass = 0, fail = 0;
    void (^check)(NSString *, BOOL) = ^(NSString *key, BOOL ok) {
        if (ok) pass++; else fail++;
        ccObjCReport(@"webstore", [NSString stringWithFormat:@"%@ %@",ok ? @"PASS" : @"FAIL",key],output);
    };
    void (^done)(void) = ^{
        ccObjCReport(@"webstore", [NSString stringWithFormat:@"DONE webstore pass=%u fail=%u",pass,fail],output);
    };
    BOOL installed = gptc_webstore_shim_active() && NSThread.isMainThread;
    check(@"shim", installed);
    if (!installed) { done(); return; }
    NSUInteger initialLength = ccProbeLog().length;
    NSUUID *first = NSUUID.UUID, *second = NSUUID.UUID, *other = NSUUID.UUID;
    NSUUID *equal = [[[NSUUID alloc] initWithUUIDString:first.UUIDString] autorelease];
    WKWebsiteDataStore *a = [WKWebsiteDataStore dataStoreForIdentifier:first];
    WKWebsiteDataStore *b = [WKWebsiteDataStore dataStoreForIdentifier:second];
    check(@"distinct", a && b && a != b);
    check(@"same", a && a == [WKWebsiteDataStore dataStoreForIdentifier:equal]);
    check(@"identifiers", [a.identifier isEqual:first] && [b.identifier isEqual:second]);
    check(@"volatile", a && b && !a.isPersistent && !b.isPersistent);
    __block unsigned calls = 0;
    __block BOOL rejected = NO, offMainRejected = NO;
    [WKWebsiteDataStore removeDataStoreForIdentifier:first completionHandler:^(NSError *error) {
        calls++;
        rejected = NSThread.isMainThread && [error.domain isEqual:NSCocoaErrorDomain] && error.code == NSFeatureUnsupportedError;
    }];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        @autoreleasepool {
            id (*lookup)(id,SEL,id) = (id (*)(id,SEL,id))objc_msgSend;
            SEL selector = @selector(dataStoreForIdentifier:);
            BOOL refused = !NSThread.isMainThread && lookup(WKWebsiteDataStore.class, selector, other) == nil;
            refused &= lookup(WKWebsiteDataStore.class, selector, other) == nil;
            dispatch_async(dispatch_get_main_queue(), ^{ offMainRejected = refused; });
        }
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        check(@"unsupported", calls == 1 && rejected);
        check(@"offMain", offMainRejected);
        check(@"unchanged", a && b && a == [WKWebsiteDataStore dataStoreForIdentifier:first] &&
              b == [WKWebsiteDataStore dataStoreForIdentifier:second]);
        NSString *contents = ccProbeLog();
        NSString *added = contents.length >= initialLength ? [contents substringFromIndex:initialLength] : @"";
        NSMutableSet *entries = [NSMutableSet set];
        NSUInteger count = 0;
        for (NSString *line in [added componentsSeparatedByString:@"\n"]) {
            NSRange tag = [line rangeOfString:@"[webstore] volatile store="];
            if (tag.location == NSNotFound) continue;
            count++;
            NSString *event = [line substringFromIndex:NSMaxRange(tag)];
            if ([event rangeOfString:@"^[1-9][0-9]* main=1$" options:NSRegularExpressionSearch].location != NSNotFound)
                [entries addObject:event];
        }
        check(@"logged", count == 2 && entries.count == 2 &&
              ![added containsString:first.UUIDString] && ![added containsString:second.UUIDString] &&
              ![added containsString:other.UUIDString]);
        check(@"refusalLoggedOnce",
              [added componentsSeparatedByString:@"[webstore] refused new off-main store"].count == 2);
        done();
    });
}
#endif
