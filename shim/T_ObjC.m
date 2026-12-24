// Objective-C compatibility smoke tests. The device build emits no test symbols.
#import <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#pragma clang diagnostic ignored "-Wunguarded-availability-new"

extern int32_t cc_traits_smoke(UIView *view);
@interface CC16SmokeTrait : NSObject @end
@implementation CC16SmokeTrait @end
static void ccObjCLine(NSString *line, NSMutableString *output) {
    [output appendFormat:@"%@\n", line];
    fprintf(stderr, "[GPTCompat16][selftest:objc] %s\n", line.UTF8String);
    NSString *base = [NSTemporaryDirectory() stringByAppendingPathComponent:@"cc_out"];
    [NSFileManager.defaultManager createDirectoryAtPath:base withIntermediateDirectories:YES attributes:nil error:NULL];
    [output writeToFile:[base stringByAppendingPathComponent:@"selftest_objc.txt"] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
}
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
#endif
