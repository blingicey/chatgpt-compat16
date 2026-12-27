// Only for the isolated CompatFixture executable. Do not compile into a shim.
// Opt in at build time with -DCC_FIXTURE_LOCAL_TOUCH=1 and -fobjc-arc.
// Runtime opt-in: CC_TEST_HOST=1 CC_SELFTEST=codexlocaltap. The fresh
// CFEntryWindow must have accessibilityIdentifier cc_fixture_codex_local.
// Call once, from baseline() after installing the real SwiftUI tap handler.
// 0 means only that a began event was sent and an end was scheduled.
// Require the fixture's independent window, action, responder and keyboard
// checks. If any check fails this is inconclusive. No automated retry.
#import <TargetConditionals.h>
#if !TARGET_OS_SIMULATOR || !TARGET_OS_IOS || !defined(CC_FIXTURE_LOCAL_TOUCH) || CC_FIXTURE_LOCAL_TOUCH != 1
#error "This experiment is only for an explicitly opted-in iOS Simulator test host."
#endif
#if !__has_feature(objc_arc)
#error "Build only in the ARC test executable."
#endif
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#include <stdio.h>

// Simulator private interfaces are version dependent. Use UIKit's own
// touch/event objects and the test window's normal gesture dispatch.
// No device event services, external actions, or responder/model writes.
@protocol CCFixtureTouch <NSObject>
- (void)setWindow:(UIWindow *)window;
- (void)setView:(UIView *)view;
- (void)setTapCount:(NSUInteger)count;
- (void)setPhase:(UITouchPhase)phase;
- (void)setTimestamp:(NSTimeInterval)time;
- (void)_setLocationInWindow:(CGPoint)point resetPrevious:(BOOL)reset;
- (void)setIsTap:(BOOL)isTap;
- (void)_setIsFirstTouchForView:(BOOL)first;
@end
@protocol CCFixtureEvent <NSObject>
- (void)_addTouch:(UITouch *)touch forDelayedDelivery:(BOOL)delayed;
- (void)_clearTouches;
- (void)_setTimestamp:(NSTimeInterval)time;
@end
@protocol CCFixtureApp <NSObject>
- (UIEvent *)_touchesEvent;
@end

static const CGPoint ccPoint = {39,788};
static char ccUsed;
static BOOL ccHostOnly(void) {
    if (!NSThread.isMainThread) return NO;
    NSBundle *bundle = NSBundle.mainBundle;
    NSDictionary *env = NSProcessInfo.processInfo.environment;
    return [bundle.bundleIdentifier isEqualToString:@"org.compat16.fixture"]
        && [bundle.executableURL.lastPathComponent isEqualToString:@"CompatFixture"]
        && [env[@"SIMULATOR_DEVICE_NAME"] length] > 0
        && [env[@"CC_TEST_HOST"] isEqualToString:@"1"]
        && [env[@"CC_SELFTEST"] isEqualToString:@"codexlocaltap"];
}
static BOOL ccWindowOnly(UIWindow *w) {
    if (!ccHostOnly() || ![w isKindOfClass:UIWindow.class] ||
        ![w.accessibilityIdentifier isEqualToString:@"cc_fixture_codex_local"] ||
        ![NSStringFromClass(w.class) containsString:@"CFEntryWindow"] ||
        !w.windowScene || w.windowScene.activationState != UISceneActivationStateForegroundActive ||
        !w.isKeyWindow || w.isHidden || w.alpha < 0.99 || w.rootViewController.presentedViewController ||
        !CGRectEqualToRect(w.bounds, CGRectMake(0,0,390,844))) return NO;
    CGRect row = UIEdgeInsetsInsetRect(w.bounds,w.safeAreaInsets);
    row.origin.y = CGRectGetMaxY(row) - 44;
    row.size.height = 44;
    return CGRectContainsPoint(row,ccPoint);
}

static BOOL ccContainsOnly(UIEvent *event, UIWindow *w, UITouch *touch) {
    return event.type == UIEventTypeTouches && event.allTouches.count == 1 &&
           [event.allTouches containsObject:touch] && [[event touchesForWindow:w] containsObject:touch];
}

__attribute__((visibility("default"),used))
int32_t cc_fixture_tap_compact(void *unretainedWindow) {
    if (!ccHostOnly()) return 1;
    UIWindow *w = (__bridge UIWindow *)unretainedWindow;
    if (!ccWindowOnly(w) || objc_getAssociatedObject(w, &ccUsed)) return 2;
    UIView *hit = [w hitTest:ccPoint withEvent:nil];
    if (!hit || hit == w || hit.window != w || ![hit isDescendantOfView:w.rootViewController.view]) return 3;
    objc_setAssociatedObject(w, &ccUsed, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    @try {
        id<CCFixtureApp> app = (id)UIApplication.sharedApplication;
        if (![app respondsToSelector:@selector(_touchesEvent)]) return 4;
        UIEvent<CCFixtureEvent> *event = (id)[app _touchesEvent];
        if (![event isKindOfClass:UIEvent.class] || event.type != UIEventTypeTouches ||
            event.allTouches.count != 0 || ![event respondsToSelector:@selector(_clearTouches)] ||
            ![event respondsToSelector:@selector(_addTouch:forDelayedDelivery:)]) return 5;
        Class touchClass = UITouch.class;
        UITouch<CCFixtureTouch> *t = (id)[touchClass new];
        SEL setters[] = {@selector(setWindow:), @selector(setView:), @selector(setTapCount:),
            @selector(setPhase:), @selector(setTimestamp:), @selector(_setLocationInWindow:resetPrevious:)};
        for (unsigned i=0; i<sizeof setters/sizeof *setters; ++i) {
            if (![t respondsToSelector:setters[i]]) return (int32_t)i + 10;
        }
        [t setWindow:w];
        [t setTapCount:1];
        [t _setLocationInWindow:ccPoint resetPrevious:YES];
        [t setView:hit];
        [t setPhase:UITouchPhaseBegan];
        [t setTimestamp:NSProcessInfo.processInfo.systemUptime];
        if ([t respondsToSelector:@selector(setIsTap:)]) [t setIsTap:YES];
        if ([t respondsToSelector:@selector(_setIsFirstTouchForView:)]) [t _setIsFirstTouchForView:YES];
        if (t.view != hit || t.window != w || t.phase != UITouchPhaseBegan ||
            !CGPointEqualToPoint([t locationInView:w], ccPoint)) return 16;
        if ([event respondsToSelector:@selector(_setTimestamp:)]) [event _setTimestamp:t.timestamp];
        [event _addTouch:t forDelayedDelivery:NO];
        if (!ccContainsOnly(event,w,t)) {
            if (event.allTouches.count == 1 && [event.allTouches containsObject:t]) [event _clearTouches];
            return 17;
        }
        [w sendEvent:event];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 45 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            @try {
                if (!ccWindowOnly(w) || t.window != w || t.view != hit ||
                    !ccContainsOnly(event,w,t)) {
                    fputs("fixtureTap: lost test window or touch\n",stderr);
                    return;
                }
                [t setTimestamp:NSProcessInfo.processInfo.systemUptime];
                [t setPhase:UITouchPhaseEnded];
                if ([event respondsToSelector:@selector(_setTimestamp:)]) [event _setTimestamp:t.timestamp];
                [w sendEvent:event];
                fputs("fixtureTap: ended dispatched\n",stderr);
            } @catch (NSException *ignored) {
                fputs("fixtureTap: end rejected\n",stderr);
            } @finally {
                if (event.allTouches.count == 1 && [event.allTouches containsObject:t]) [event _clearTouches];
            }
        });
        return 0;
    } @catch (NSException *ignored) {
        return 18;
    }
}
