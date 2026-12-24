// Private UIKit selectors that the app calls without first asking whether they exist.
//
// ChatGPT.framework builds two selector names at run time and calls them on its chat list (a
// UICollectionView subclass) through methodForSelector:, with no respondsToSelector: check:
//   -[UIScrollView _setAutomaticContentOffsetAdjustmentEnabled:]    when the chat list is created
//   -[UIScrollView _updateScrollAnimationForChangedTargetOffset:]   while an animated scroll is retargeted
// If UIKit of iOS 16 does not have one of them, the call ends the process. Each is added as a method that
// does nothing, only when UIKit itself has no implementation. The log line says which case applied.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <TargetConditionals.h>
#include "SafetyNet.h"

static void cc_ignore_bool(id me, SEL c, BOOL v) {}
static void cc_ignore_point(id me, SEL c, CGPoint p) {}

static const struct { const char *cls, *sel; IMP imp; const char *types; } kPrivate[] = {
    {"UIScrollView", "_setAutomaticContentOffsetAdjustmentEnabled:", (IMP)cc_ignore_bool, "v@:B"},
    {"UIScrollView", "_updateScrollAnimationForChangedTargetOffset:", (IMP)cc_ignore_point, "v@:{CGPoint=dd}"},
};
static BOOL gSystemHas[sizeof kPrivate / sizeof *kPrivate];

__attribute__((constructor)) static void cc_private16(void) {
    for (size_t i = 0; i < sizeof kPrivate / sizeof *kPrivate; i++) {
        Class c = objc_getClass(kPrivate[i].cls);
        SEL s = sel_registerName(kPrivate[i].sel);
        gSystemHas[i] = c && class_getInstanceMethod(c, s) != NULL;
        if (c && !gSystemHas[i]) class_addMethod(c, s, kPrivate[i].imp, kPrivate[i].types);
        gptc_log("private -[%s %s]: %s", kPrivate[i].cls, kPrivate[i].sel,
                 !c ? "class missing" : gSystemHas[i] ? "provided by the system" : "missing, ignored");
    }
}

#if TARGET_OS_SIMULATOR
// CC_SELFTEST=private16: what the running system has of the private names the app uses without a check.
// The first two must be callable after the constructor above. The rest is a report only ("INFO"): keys the
// app sets with setValue:forKey: and class methods it looks up, where the receiver could not be read from
// the binary; an absent one is a candidate for a back-fill.
static BOOL cc_kvc_settable(Class c, NSString *key) {
    NSString *cap = [[[key substringToIndex:1] uppercaseString] stringByAppendingString:[key substringFromIndex:1]];
    for (NSString *f in @[@"set%@:", @"_set%@:"])
        if ([c instancesRespondToSelector:NSSelectorFromString([NSString stringWithFormat:f, cap])]) return YES;
    for (Class k = c; k; k = class_getSuperclass(k))
        for (NSString *n in @[[@"_" stringByAppendingString:key], [@"_is" stringByAppendingString:cap], key, [@"is" stringByAppendingString:cap]])
            if (class_getInstanceVariable(k, n.UTF8String)) return YES;
    return NO;
}
void cc_selftest_private16(void) {
    NSMutableString *out = [NSMutableString string]; __block int pass = 0, fail = 0;
    void (^line)(NSString *) = ^(NSString *l) { [out appendFormat:@"%@\n", l]; fprintf(stderr, "[GPTCompat16][selftest:private16] %s\n", l.UTF8String); };
    UICollectionView *list = [[UICollectionView alloc] initWithFrame:CGRectMake(0, 0, 320, 480) collectionViewLayout:[UICollectionViewFlowLayout new]];
    for (size_t i = 0; i < sizeof kPrivate / sizeof *kPrivate; i++) {
        SEL s = sel_registerName(kPrivate[i].sel);
        BOOL ok = [list respondsToSelector:s];
        if (ok) {
            IMP imp = [list methodForSelector:s];
            if (i == 0) { ((void (*)(id, SEL, BOOL))imp)(list, s, NO); ((void (*)(id, SEL, BOOL))imp)(list, s, YES); }
            else ((void (*)(id, SEL, CGPoint))imp)(list, s, CGPointMake(0, 10));
        }
        ok ? pass++ : fail++;
        line([NSString stringWithFormat:@"%@ private.%s system=%d", ok ? @"PASS" : @"FAIL", kPrivate[i].sel, gSystemHas[i]]);
    }
    [list release];
    for (NSString *cn in @[@"_UIContextMenuAccessoryView", @"UIContextMenuInteraction", @"UISheetPresentationController", @"_UISheetPresentationController",
                           @"UIPresentationController", @"UIViewController", @"UIKeyboard", @"UIKeyboardImpl"]) {
        Class c = NSClassFromString(cn);
        if (!c) { line([NSString stringWithFormat:@"INFO class %@ absent", cn]); continue; }
        NSMutableArray *a = [NSMutableArray array];
        for (NSString *key in @[@"trackingAxis", @"wantsFullScreen", @"allowsInteractiveDismissWhenFullScreen"])
            [a addObject:[NSString stringWithFormat:@"%@=%d", key, cc_kvc_settable(c, key)]];
        for (NSString *sn in @[@"activeKeyboard", @"usesInputSystemUI", @"setKeyboardAlpha:"])
            [a addObject:[NSString stringWithFormat:@"+%@=%d -%@=%d", sn, class_getClassMethod(c, NSSelectorFromString(sn)) != NULL,
                          sn, class_getInstanceMethod(c, NSSelectorFromString(sn)) != NULL]];
        line([NSString stringWithFormat:@"INFO class %@ %@", cn, [a componentsJoinedByString:@" "]]);
    }
    line([NSString stringWithFormat:@"DONE private16 pass=%d fail=%d", pass, fail]);
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"cc_out"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    [out writeToFile:[dir stringByAppendingPathComponent:@"selftest_private16.txt"] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
}
#endif
