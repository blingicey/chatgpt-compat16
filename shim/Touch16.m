// Two ways a tap gets lost in iOS 16's SwiftUI, and a picture scale it cannot take. MRC.
//
// Adapted from px86-dev/Encore-Lite (GPL-3.0) at 45d16b3: shims/mobile/HostHitTest.m, shims/mobile/ControlTaps.m and
// shims/mobile/ImageAsset.m. Changes: one file, only on iOS 16, manual reference counting, and a switch for the simulator
// tests that shows the original behavior.
#import <TargetConditionals.h>
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <string.h>

#if TARGET_OS_SIMULATOR
BOOL cc16_test_original;                // T_Taps16.swift
#define CC_ORIGINAL cc16_test_original
#else
#define CC_ORIGINAL NO
#endif

// MARK: - A represented view that turns a touch down

// SwiftUI wraps each UIViewRepresentable in a PlatformViewHost. If the represented view turns a touch down (its own
// hitTest: returns nil), iOS 16's wrapper takes the touch itself and whatever is below never sees it; newer versions let
// it through. Claude lays such a view over its send button, for the menu on a long press, so the button did nothing.
//
// Only that case changes. A represented view that does not take part in touches at all (not interactive, hidden, or not
// under the finger) keeps iOS 16's behavior, which SwiftUI gestures attached to it rely on.
static UIView *ccHostHitTest(UIView *self, SEL command, CGPoint point, UIEvent *event) {
    struct objc_super parent = {self, class_getSuperclass(objc_getClass("_UIConstraintBasedLayoutHostingView"))};
    UIView *hit = ((UIView *(*)(struct objc_super *, SEL, CGPoint, UIEvent *))objc_msgSendSuper)(&parent, command, point, event);
    if (hit != self || CC_ORIGINAL || !strstr(object_getClassName(self), "PlatformViewHost")) return hit;
    BOOL declined = NO;
    for (UIView *view in self.subviews) {
        if (view.hidden || view.alpha < 0.01 || !view.userInteractionEnabled) continue;
        if ([view pointInside:[self convertPoint:point toView:view] withEvent:event]) declined = YES;
    }
    if (!declined) return hit;        // the view was asked just now and returned nil, or `hit` would not be self
    // SwiftUI then looks for the touched view in its own tree, where the wrapper counts as long as it is interactive.
    // It does so while this event is delivered.
    self.userInteractionEnabled = NO;
    dispatch_async(dispatch_get_main_queue(), ^{ self.userInteractionEnabled = YES; });
    return nil;
}

// MARK: - A UIKit control under a SwiftUI tap gesture

// iOS 16's SwiftUI recognizes the tap on the hosting view, and that cancels the control's touch: the control does nothing.
// (In a scroll view the control had not even been given the touch yet.) Newer versions let the control have it. In Claude
// the whole transcript has a tap gesture, and the copy and expand buttons of a code block were dead.
//
// Here such a tap leaves the touch alone, if the control has something to do. A gesture that is recognized while the
// finger is still down, such as a drag, goes through "began" and cancels the touch as before.
static BOOL ccHasAction(UIControl *control) {
    __block BOOL found = NO;
    if (control.enabled) [control enumerateEventHandlers:^(UIAction *action, id target, SEL selector, UIControlEvents events, BOOL *stop) {
        found = *stop = YES;
    }];
    return found;
}
static BOOL ccEndsOnControl(UIGestureRecognizer *recognizer) {
    UIView *host = recognizer.view, *view = [host hitTest:[recognizer locationInView:host] withEvent:nil];
    for (; view && view != host; view = view.superview)
        if ([view isKindOfClass:UIControl.class] && ccHasAction((UIControl *)view)) return YES;
    return NO;
}
@interface NSObject (CCGestureAnchor)
- (BOOL)cc16_isHeldTapWith:(UIGestureRecognizer *)source;       // GestureRepresentable.swift
@end
static void ccSetState(UIGestureRecognizer *self, SEL command, UIGestureRecognizerState state) {
    NSMutableArray *held = nil;
    if (!CC_ORIGINAL && self.state == UIGestureRecognizerStatePossible && self.numberOfTouches == 1 &&
        (state == UIGestureRecognizerStateBegan || state == UIGestureRecognizerStateEnded)) {
        for (UIGestureRecognizer *other in self.view.gestureRecognizers) {
            NSObject *anchor = (NSObject *)other.delegate;
            if (![anchor respondsToSelector:@selector(cc16_isHeldTapWith:)] || ![anchor cc16_isHeldTapWith:self]) continue;
            if (!held) held = [NSMutableArray array];
            [held addObject:other];
        }
    }
    BOOL tap = state == UIGestureRecognizerStateEnded && self.state == UIGestureRecognizerStatePossible;
    if (!CC_ORIGINAL && (tap || state == UIGestureRecognizerStateBegan))
        self.cancelsTouchesInView = !(tap && ccEndsOnControl(self));
    struct objc_super parent = {self, class_getSuperclass(objc_getClass("SwiftUI.UIKitGestureRecognizer"))};
    ((void (*)(struct objc_super *, SEL, UIGestureRecognizerState))objc_msgSendSuper)(&parent, command, state);
    if (!held || (self.state != UIGestureRecognizerStateBegan && self.state != UIGestureRecognizerStateEnded)) return;
    for (UIGestureRecognizer *other in held) { other.enabled = NO; other.enabled = YES; }       // drops the current touch only
}

// MARK: - Pictures with a scale below 1

// UIImage.imageAsset registers the image under its scale, which UIKit stores as a whole number, so it raises "scale must
// be > 0" for a scale below 1. An app gets one by choosing the scale that gives a picture a set width. iOS 16's SwiftUI
// asks for the asset of every picture it draws, to find a dark or high-contrast version, and so ended Claude when its
// artifact list appeared. A picture with such a scale did not come from an asset catalog and has no other version: "no
// asset" is the right answer.
static UIImageAsset *(*ccImageAssetOriginal)(UIImage *, SEL);
static UIImageAsset *ccImageAsset(UIImage *self, SEL command) {
    return self.scale < 1 && !CC_ORIGINAL ? nil : ccImageAssetOriginal(self, command);
}

// Adds the method to a class that only inherits it, and leaves one that has its own.
static void ccAdd(const char *name, SEL command, IMP function) {
    Class cls = objc_getClass(name);
    Method inherited = cls ? class_getInstanceMethod(cls, command) : NULL;
    if (inherited) class_addMethod(cls, command, function, method_getTypeEncoding(inherited));
}

__attribute__((constructor)) static void install(void) {
    @autoreleasepool {
        if (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion != 16) return;
        ccAdd("_UIConstraintBasedLayoutHostingView", @selector(hitTest:withEvent:), (IMP)ccHostHitTest);
        // The class of SwiftUI's recognizer is made when it is first asked for.
        dispatch_async(dispatch_get_main_queue(), ^{
            ccAdd("SwiftUI.UIKitGestureRecognizer", @selector(setState:), (IMP)ccSetState);
        });
        Method method = class_getInstanceMethod(UIImage.class, @selector(imageAsset));
        if (method) ccImageAssetOriginal = (void *)method_setImplementation(method, (IMP)ccImageAsset);
    }
}

#if TARGET_OS_SIMULATOR
void cc16_test_set_original(BOOL original) { cc16_test_original = original; }
#endif
