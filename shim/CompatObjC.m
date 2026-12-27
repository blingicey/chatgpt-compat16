#import <dlfcn.h>
#import <UIKit/UIKit.h>
#import <TargetConditionals.h>
// ObjC-side back-fills (compiled with -fno-objc-arc).
#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import <objc/message.h>

// UIKit constants added in iOS 17.
NSString *const CCMenuAutoFill __asm__("_UIMenuAutoFill") = @"com.apple.menu.autofill";
NSString *const CCTCTCardName __asm__("_UITextContentTypeCreditCardName") = @"creditCardName";
NSString *const CCTCTCardCode __asm__("_UITextContentTypeCreditCardSecurityCode") = @"creditCardSecurityCode";
NSString *const CCTCTCardExp __asm__("_UITextContentTypeCreditCardExpiration") = @"creditCardExpiration";
// AVFAudio iOS 17 notification constants
NSString *const CCAAMuteNote __asm__("_AVAudioApplicationInputMuteStateChangeNotification") = @"AVAudioApplicationInputMuteStateChangeNotification";
NSString *const CCAAMuteKey __asm__("_AVAudioApplicationMuteStateKey") = @"AVAudioApplicationMuteStateKey";

// AVFAudio: AVAudioApplication (iOS 17) -> AVAudioSession equivalents on iOS 16.
// Record-permission FourCC values ('undt'/'deny'/'grnt') are identical in both enums.
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wunguarded-availability-new"
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
#pragma clang diagnostic ignored "-Wobjc-designated-initializers"
@implementation AVAudioApplication

+ (AVAudioApplication *)sharedInstance {
    static AVAudioApplication *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = (AVAudioApplication *)class_createInstance(self, 0); });
    return shared;
}

- (AVAudioApplicationRecordPermission)recordPermission {
    return (AVAudioApplicationRecordPermission)[[AVAudioSession sharedInstance] recordPermission];
}

+ (void)requestRecordPermissionWithCompletionHandler:(void (^)(BOOL granted))response {
    [[AVAudioSession sharedInstance] requestRecordPermission:response];
}

- (BOOL)isInputMuted { return NO; }

- (BOOL)setInputMuted:(BOOL)muted error:(NSError **)outError {
    // iOS 16 has no process-wide equivalent. Never indicate that a live
    // input was muted when the underlying stream could still be active.
    if (outError) *outError = [NSError errorWithDomain:NSCocoaErrorDomain
                                                 code:NSFeatureUnsupportedError userInfo:nil];
    return NO;
}

+ (void)requestMicrophoneInjectionPermissionWithCompletionHandler:(void (^)(AVAudioApplicationMicrophoneInjectionPermission))response {
    if (response) dispatch_async(dispatch_get_main_queue(), ^{
        response(AVAudioApplicationMicrophoneInjectionPermissionDenied);
    });
}

@end
#pragma clang diagnostic pop

#if TARGET_OS_SIMULATOR
// ---- SwiftUI view-tree dump (sim diagnostic): find _UIHostingView._viewDebugData() and
// _ViewDebug.serializedData(_:) in SwiftUI's symbol table, call them, log the JSON.
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <mach-o/nlist.h>
typedef struct { uintptr_t a, b; } cc_pair;
typedef void *cc_vdd_fn;
extern void *cc_call_swiftself(void *fn, void *self);
typedef cc_pair (*cc_ser_fn)(void *arr);
extern NSData *cc_swift_data_to_nsdata(uintptr_t a, uintptr_t b);

static void *cc_find_swiftui_sym(const char *must1, const char *must2, const char *suffix) {
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        static const void *swiftui_hdr;
        if (!swiftui_hdr) {
            Dl_info di;
            void *p = dlsym(RTLD_DEFAULT, "$s7SwiftUI4ViewMp");
            if (p && dladdr(p, &di)) { swiftui_hdr = di.dli_fbase; NSLog(@"[GPTCompat16][ui] SwiftUI at %s", di.dli_fname); }
        }
        if ((const void *)_dyld_get_image_header(i) != swiftui_hdr) continue;
        const struct mach_header_64 *h = (const void *)_dyld_get_image_header(i);
        intptr_t slide = _dyld_get_image_vmaddr_slide(i);
        const struct load_command *lc = (const void *)(h + 1);
        const struct segment_command_64 *le = NULL; const struct symtab_command *st = NULL;
        for (uint32_t k = 0; k < h->ncmds; k++, lc = (const void *)((const char *)lc + lc->cmdsize)) {
            if (lc->cmd == LC_SEGMENT_64 && strcmp(((const struct segment_command_64 *)lc)->segname, "__LINKEDIT") == 0) le = (const void *)lc;
            else if (lc->cmd == LC_SYMTAB) st = (const void *)lc;
        }
        if (!le || !st) return NULL;
        uintptr_t base = slide + le->vmaddr - le->fileoff;
        const struct nlist_64 *syms = (const void *)(base + st->symoff);
        const char *strs = (const char *)(base + st->stroff);
        for (uint32_t s = 0; s < st->nsyms; s++) {
            if ((syms[s].n_type & N_TYPE) != N_SECT) continue;
            const char *sn = strs + syms[s].n_un.n_strx;
            if (!strstr(sn, must1) || !strstr(sn, must2)) continue;
            size_t sl = strlen(sn), fl = strlen(suffix);
            if (sl < fl || strcmp(sn + sl - fl, suffix) != 0) continue;
            NSLog(@"[GPTCompat16][ui] sym %s", sn);
            return (void *)(syms[s].n_value + slide);
        }
        NSLog(@"[GPTCompat16][ui] sym not found: %s %s", must1, must2);
        return NULL;
    }
    NSLog(@"[GPTCompat16][ui] SwiftUI image not found");
    return NULL;
}

static void cc_dump_swiftui(UIView *host) {
    static cc_vdd_fn vdd; static cc_ser_fn ser;
    if (!vdd) vdd = (cc_vdd_fn)dlsym(RTLD_DEFAULT, "$s7SwiftUI14_UIHostingViewC14_viewDebugDataSayAA01_dF0O0G0VGyF");
    if (!ser) ser = (cc_ser_fn)dlsym(RTLD_DEFAULT, "$s7SwiftUI10_ViewDebugO14serializedDatay10Foundation0F0VSgSayAcFVGFZ");
    NSLog(@"[GPTCompat16][ui] viewdebug fns %p %p", vdd, ser);
    if (!vdd || !ser) return;
    void *arr = cc_call_swiftself(vdd, host);
    cc_pair d = ser(arr);
    NSData *data = cc_swift_data_to_nsdata(d.a, d.b);
    NSLog(@"[GPTCompat16][ui] viewdebug bytes=%lu", (unsigned long)data.length);
    if (!data) return;
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"viewdebug.json"];
    [data writeToFile:path atomically:YES];
    NSLog(@"[GPTCompat16][ui] viewdebug file %@", path);
    NSString *s = [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease];
    for (NSUInteger o = 0; o < s.length && o < 60000; o += 800)
        NSLog(@"[GPTCompat16][vd] %@", [s substringWithRange:NSMakeRange(o, MIN(800, s.length - o))]);
}

static void cc_find_hosts(UIView *v) {
    if (strstr(class_getName(object_getClass(v)), "_UIHostingView")) { cc_dump_swiftui(v); return; }
    for (UIView *c in v.subviews) cc_find_hosts(c);
}

// Diagnostic (simulator): how iOS 16 sees the custom symbol asset that draws only a corner of the logo.
static void cc_dump_symbol(void) {
    NSString *name = @"OpenAI/Symbols/openai-logo-regular-lg";
    NSBundle *fw = nil;
    for (NSBundle *b in NSBundle.allFrameworks) if ([b.bundlePath hasSuffix:@"ChatGPT.framework"]) fw = b;
    NSBundle *assets = [NSBundle bundleWithPath:[fw.bundlePath stringByAppendingPathComponent:@"Assets_Assets.bundle"]];
    UIImage *img = [UIImage imageNamed:name inBundle:assets compatibleWithTraitCollection:nil];
    NSLog(@"[GPTCompat16][sym] bundle=%@ img=%@ symbol=%d size=%@", assets.bundlePath.lastPathComponent, img, img.isSymbolImage, NSStringFromCGSize(img.size));
    NSString *tmp = NSTemporaryDirectory();
    if (img) {
        UIImage *big = [img imageWithConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:120]];
        UIGraphicsImageRenderer *r = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(200, 200)] autorelease];
        NSData *png = [r PNGDataWithActions:^(UIGraphicsImageRendererContext *c) {
            [UIColor.whiteColor setFill]; UIRectFill(CGRectMake(0, 0, 200, 200));
            [[big imageWithTintColor:UIColor.blackColor] drawInRect:CGRectMake(20, 20, 160, 160)];
        }];
        [png writeToFile:[tmp stringByAppendingPathComponent:@"logo_uikit.png"] atomically:YES];
    }
    Class cat = NSClassFromString(@"CUICatalog");
    SEL initSel = NSSelectorFromString(@"initWithName:fromBundle:error:");
    SEL glyphSel = NSSelectorFromString(@"namedVectorGlyphWithName:scaleFactor:deviceIdiom:layoutDirection:glyphSize:glyphWeight:glyphPointSize:appearanceName:");
    if (!cat || !assets) { NSLog(@"[GPTCompat16][sym] no CUICatalog / bundle"); return; }
    NSError *err = nil;
    id c = ((id (*)(id, SEL, id, id, NSError **))objc_msgSend)([cat alloc], initSel, @"Assets", assets, &err);
    NSLog(@"[GPTCompat16][sym] catalog=%@ err=%@ responds=%d", c, err, [c respondsToSelector:glyphSel]);
    if (!c || ![c respondsToSelector:glyphSel]) return;
    id g = ((id (*)(id, SEL, id, double, long, long, long, long, double, id))objc_msgSend)(c, glyphSel, name, 3.0, 1, 0, 2, 4, 120.0, nil);
    NSLog(@"[GPTCompat16][sym] glyph=%@", g);
    if (!g) return;
    unsigned n = 0; Method *ms = class_copyMethodList(object_getClass(g), &n);
    NSMutableArray *names = [NSMutableArray array];
    for (unsigned i = 0; i < n; i++) [names addObject:NSStringFromSelector(method_getName(ms[i]))];
    free(ms);
    NSLog(@"[GPTCompat16][sym] %s methods: %@", class_getName(object_getClass(g)), [names componentsJoinedByString:@" "]);
    for (NSString *k in @[@"templateVersion", @"numberOfTemplateLayers", @"numberOfHierarchyLayers", @"numberOfPaletteLayers", @"numberOfMulticolorLayers",
                          @"glyphWeight", @"glyphSize", @"pointSize", @"scale", @"baselineOffset", @"capHeight", @"isInterpolatable", @"layerNames", @"renditionName"]) {
        if ([g respondsToSelector:NSSelectorFromString(k)]) {
            @try { NSLog(@"[GPTCompat16][sym] %@ = %@", k, [g valueForKey:k]); } @catch (id e) { NSLog(@"[GPTCompat16][sym] %@ threw", k); }
        }
    }
    SEL pathSel = NSSelectorFromString(@"CGPath");
    if ([g respondsToSelector:pathSel]) {
        CGPathRef p = ((CGPathRef (*)(id, SEL))objc_msgSend)(g, pathSel);
        if (p) {
            __block int moves = 0, lines = 0, curves = 0, closes = 0;
            CGPathApplyWithBlock(p, ^(const CGPathElement *e) {
                if (e->type == kCGPathElementMoveToPoint) moves++;
                else if (e->type == kCGPathElementAddLineToPoint) lines++;
                else if (e->type == kCGPathElementCloseSubpath) closes++;
                else curves++;
            });
            NSLog(@"[GPTCompat16][sym] CGPath bbox=%@ moves=%d lines=%d curves=%d closes=%d", NSStringFromCGRect(CGPathGetBoundingBox(p)), moves, lines, curves, closes);
        } else NSLog(@"[GPTCompat16][sym] CGPath = NULL");
    }
    SEL imgSel = NSSelectorFromString(@"image");
    if ([g respondsToSelector:imgSel]) {
        CGImageRef ci = ((CGImageRef (*)(id, SEL))objc_msgSend)(g, imgSel);
        if (ci) {
            NSLog(@"[GPTCompat16][sym] glyph image %zux%zu", CGImageGetWidth(ci), CGImageGetHeight(ci));
            [UIImagePNGRepresentation([UIImage imageWithCGImage:ci]) writeToFile:[tmp stringByAppendingPathComponent:@"logo_coreui.png"] atomically:YES];
        }
    }
}

// Stage-1 diagnostic (simulator only): dump windows / view tree 15 s after launch.
extern void gptc_dump_unimplemented_selectors(void);
static void cc_dump_ui(void) {
    if (getenv("CC_SELCHECK")) @try { gptc_dump_unimplemented_selectors(); } @catch (id e) { NSLog(@"[GPTCompat16] self-check exception %@", e); }
    @try { cc_dump_symbol(); } @catch (id e) { NSLog(@"[GPTCompat16][sym] exception %@", e); }
    void (*st)(unsigned long *, unsigned long *, long *) = dlsym(RTLD_DEFAULT, "_cc_obs_stats");
    if (st) { unsigned long a, i; long l; st(&a, &i, &l); NSLog(@"[GPTCompat16][ui] obs bridge: access=%lu invalidated=%lu live=%ld", a, i, l); }
    else NSLog(@"[GPTCompat16][ui] obs bridge: not found");
    void (*st2)(unsigned long *, unsigned long *, unsigned long *, int *, unsigned *) = dlsym(RTLD_DEFAULT, "_cc_obs_stats2");
    if (st2) { unsigned long c, mn, nl; int s; unsigned ln; st2(&c, &mn, &nl, &s, &ln);
        NSLog(@"[GPTCompat16][ui] obs calls=%lu main=%lu nilattr=%lu agstate=%d lastnil=%u", c, mn, nl, s, ln); }
    Dl_info di; if (dladdr(dlsym(RTLD_DEFAULT, "_cc_obs_stats"), &di)) NSLog(@"[GPTCompat16][ui] obs lib %s", di.dli_fname);
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
        if (![s isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *w in ((UIWindowScene *)s).windows) {
            NSLog(@"[GPTCompat16][ui] window %@ hidden=%d key=%d root=%@", w, w.hidden, w.isKeyWindow,
                  NSStringFromClass(w.rootViewController.class));
            NSString *d = [w performSelector:NSSelectorFromString(@"recursiveDescription")];
            NSArray *lines = [d componentsSeparatedByString:@"\n"];
            for (NSUInteger i = 0; i < lines.count && i < 120; i++) NSLog(@"[GPTCompat16][ui] %@", lines[i]);
            if (!getenv("CC_SKIP_SWIFTUI_VIEWDEBUG")) cc_find_hosts(w);
            UIViewController *vc = w.rootViewController;
            for (int k = 0; vc && k < 8; k++) {
                NSLog(@"[GPTCompat16][ui] vc %@ presented=%@ children=%lu", vc, vc.presentedViewController,
                      (unsigned long)vc.childViewControllers.count);
                vc = vc.presentedViewController ?: vc.childViewControllers.firstObject;
            }
        }
    }
    void (*ld)(void) = dlsym(RTLD_DEFAULT, "cc_lazy_dump");
    if (ld) ld();
}

// Simulator automation: CC_TAPS="12:Skip;25:Message" -> at t seconds activate the first accessibility
// element whose label contains the text (accessibilityActivate, falls back to a synthesized control event).
static id cc_find_ax(id e, NSString *label, int depth, NSMutableArray *seen) {
    if (!e || depth > 40) return nil;
    NSString *l = nil;
    @try { l = [e accessibilityLabel]; } @catch (id x) {}
    if (l.length && seen.count < 200) [seen addObject:l];
    if (l && [l rangeOfString:label options:NSCaseInsensitiveSearch].location != NSNotFound) return e;
    NSArray *kids = nil;
    @try { kids = [e accessibilityElements]; } @catch (id x) {}
    if (!kids.count) {
        NSInteger n = 0; @try { n = [e accessibilityElementCount]; } @catch (id x) {}
        if (n > 0 && n != NSNotFound) { NSMutableArray *a = [NSMutableArray array];
            for (NSInteger i = 0; i < n && i < 500; i++) { id c = [e accessibilityElementAtIndex:i]; if (c) [a addObject:c]; }
            kids = a; }
    }
    for (id c in kids) { id r = cc_find_ax(c, label, depth + 1, seen); if (r) return r; }
    if ([e isKindOfClass:UIView.class])
        for (UIView *c in ((UIView *)e).subviews) { id r = cc_find_ax(c, label, depth + 1, seen); if (r) return r; }
    return nil;
}

static void cc_tap(NSString *label) {
    NSMutableArray *seen = [NSMutableArray array];
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
        if (![s isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *w in ((UIWindowScene *)s).windows) {
            id e = cc_find_ax(w, label, 0, seen);
            if (!e) continue;
            BOOL ok = NO; @try { ok = [e accessibilityActivate]; } @catch (id x) {}
            if (!ok && [e isKindOfClass:UIControl.class]) { [(UIControl *)e sendActionsForControlEvents:UIControlEventTouchUpInside]; ok = YES; }
            NSLog(@"[GPTCompat16][tap] '%@' -> %@ activated=%d", label, NSStringFromClass([e class]), ok);
            return;
        }
    }
    NSLog(@"[GPTCompat16][tap] '%@' not found; labels: %@", label, [seen componentsJoinedByString:@" | "]);
}

// SwiftUI only builds its accessibility tree (buttons etc.) when accessibility/automation is on.
static void cc_enable_ax(void) {
    void *h = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW);
    void (*app)(int) = h ? dlsym(h, "_AXSApplicationAccessibilitySetEnabled") : NULL;
    void (*aut)(int) = h ? dlsym(h, "_AXSSetAutomationEnabled") : NULL;
    if (app) app(1);
    if (aut) aut(1);
    BOOL b = [[NSBundle bundleWithPath:@"/System/Library/PrivateFrameworks/UIAccessibility.framework"] load];
    NSLog(@"[GPTCompat16][tap] ax enable: lib=%p app=%p automation=%p uiax=%d", h, app, aut, b);
}

static void cc_schedule_taps(void) {
    const char *t = getenv("CC_TAPS"); if (!t || !*t) return;
    cc_enable_ax();
    for (NSString *item in [@(t) componentsSeparatedByString:@";"]) {
        NSRange r = [item rangeOfString:@":"]; if (r.location == NSNotFound) continue;
        double sec = [[item substringToIndex:r.location] doubleValue];
        NSString *label = [item substringFromIndex:r.location + 1];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(sec * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ cc_tap(label); });
    }
}

// Sim experiment (CC_FAKE_DC=1): report DeviceCheck / App Attest as supported to see whether they gate no-auth.
static BOOL cc_yes(id self, SEL _cmd) { return YES; }
static void cc_fake_devicecheck(void) {
    dlopen("/System/Library/Frameworks/DeviceCheck.framework/DeviceCheck", RTLD_NOW);
    for (NSString *cn in @[@"DCDevice", @"DCAppAttestService"]) {
        Class c = NSClassFromString(cn);
        Method m = c ? class_getInstanceMethod(c, @selector(isSupported)) : NULL;
        if (m) method_setImplementation(m, (IMP)cc_yes);
        NSLog(@"[GPTCompat16][dc] %@ isSupported -> YES (%d)", cn, m != NULL);
    }
}

// The asynchronous modal suite explicitly releases its slot after teardown.
// A slow synchronous fixture must not run while WebKit is waiting for layout.
static dispatch_block_t after_modal;
void cc_modal_host_done(void) {
    dispatch_block_t next = after_modal;
    after_modal = nil;
    if (next) {
        dispatch_async(dispatch_get_main_queue(), next);
        [next release];
    }
}

// Space tests from the previous actual invocation. Dispatch timers anchored
// to process start can expire together after a slow simulator window attach.
// Each test still has its own deadline and must emit a complete report.
static void cc_run_test(NSArray<NSString *> *names, NSUInteger idx) {
    if (idx>=names.count) return;
    NSString *name=names[idx];
    NSString *symbol=[@"cc_selftest_" stringByAppendingString:name];
    void (*fn)(void)=(void (*)(void))dlsym(RTLD_DEFAULT,symbol.UTF8String);
    if (fn) {
        NSLog(@"[GPTCompat16][selftest:%@] start",name);
        @try {
            if (idx+1<names.count && getenv("CC_TEST_HOST") &&
                ([name isEqualToString:@"claudeauth"] || [name isEqualToString:@"claudepreview"])) {
                after_modal = [^{ cc_run_test(names,idx+1); } copy];
                fn();
                return;
            }
            fn();
        }
        @catch (id e) {
            [after_modal release];
            after_modal = nil;
            NSLog(@"[GPTCompat16][selftest:%@] EXCEPTION %@", name, NSStringFromClass([e class]));
        }
        // Other fixtures continue using the standard spacing.
    } else {
        NSLog(@"[GPTCompat16][selftest:%@] not found",name);
    }
    if (idx+1<names.count)
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,10*NSEC_PER_SEC),dispatch_get_main_queue(),^{
            cc_run_test(names,idx+1);
        });
}

__attribute__((constructor)) static void cc_loaded(void) {
    NSLog(@"[GPTCompat16] loaded");
    if (getenv("SIMULATOR_DEVICE_NAME") && getenv("CC_FAKE_DC") && atoi(getenv("CC_FAKE_DC"))) cc_fake_devicecheck();
    // Simulator self-tests of the compat layer: CC_SELFTEST=a,b runs cc_selftest_a(), cc_selftest_b() (any image,
    // found with dlsym) 10 s apart (after teardown for auth and preview), starting 12 s after launch. Each test reports on stderr
    // as "[GPTCompat16][selftest:<name>] ..." and in <tmp>/cc_out/selftest_<name>.txt (collected by sim_run.sh).
    if (getenv("SIMULATOR_DEVICE_NAME") && getenv("CC_SELFTEST")) {
        @autoreleasepool {
            NSString *list=[NSString stringWithUTF8String:getenv("CC_SELFTEST")];
            NSArray *names=[list componentsSeparatedByString:@","];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,12*NSEC_PER_SEC),dispatch_get_main_queue(),^{
                cc_run_test(names,0);
            });
        }
    }
    if (getenv("SIMULATOR_DEVICE_NAME") && getenv("CC_OBSTEST")) {      // Observation bridge self-test (shim/ObsDyn.swift)
        extern void cc_obs_selftest(const char *);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(12 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ cc_obs_selftest(getenv("CC_OBSTEST")); });
    }
    if (getenv("SIMULATOR_DEVICE_NAME")) {
        double d = getenv("CC_DUMP_AT") ? atof(getenv("CC_DUMP_AT")) : 15;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(d * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ cc_dump_ui(); });
        cc_schedule_taps();
    }
}
#endif
