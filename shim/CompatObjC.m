#import <UIKit/UIKit.h>
// ObjC-side back-fills (compiled with -fno-objc-arc).
#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>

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

- (BOOL)setInputMuted:(BOOL)muted error:(NSError **)outError { return YES; }

@end
#pragma clang diagnostic pop

// Stage-1 diagnostic (simulator only): dump windows / view tree 15 s after launch.
static void cc_dump_ui(void) {
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
        if (![s isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *w in ((UIWindowScene *)s).windows) {
            NSLog(@"[GPTCompat16][ui] window %@ hidden=%d key=%d root=%@", w, w.hidden, w.isKeyWindow,
                  NSStringFromClass(w.rootViewController.class));
            NSString *d = [w performSelector:NSSelectorFromString(@"recursiveDescription")];
            NSArray *lines = [d componentsSeparatedByString:@"\n"];
            for (NSUInteger i = 0; i < lines.count && i < 120; i++) NSLog(@"[GPTCompat16][ui] %@", lines[i]);
            UIViewController *vc = w.rootViewController;
            for (int k = 0; vc && k < 8; k++) {
                NSLog(@"[GPTCompat16][ui] vc %@ presented=%@ children=%lu", vc, vc.presentedViewController,
                      (unsigned long)vc.childViewControllers.count);
                vc = vc.presentedViewController ?: vc.childViewControllers.firstObject;
            }
        }
    }
}

__attribute__((constructor)) static void cc_loaded(void) {
    NSLog(@"[GPTCompat16] loaded");
    if (getenv("SIMULATOR_DEVICE_NAME")) {
        // experiment: force an environment change (dark -> unspecified) to make SwiftUI re-evaluate bodies
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 8 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            for (UIScene *s in UIApplication.sharedApplication.connectedScenes)
                if ([s isKindOfClass:UIWindowScene.class])
                    for (UIWindow *w in ((UIWindowScene *)s).windows) w.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
            NSLog(@"[GPTCompat16][ui] forced dark");
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            for (UIScene *s in UIApplication.sharedApplication.connectedScenes)
                if ([s isKindOfClass:UIWindowScene.class])
                    for (UIWindow *w in ((UIWindowScene *)s).windows) w.overrideUserInterfaceStyle = UIUserInterfaceStyleUnspecified;
            NSLog(@"[GPTCompat16][ui] restored style");
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 15 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ cc_dump_ui(); });
    }
}
