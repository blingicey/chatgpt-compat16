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

__attribute__((constructor)) static void cc_loaded(void) {
    NSLog(@"[GPTCompat16] loaded");
}
