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
#import <JavaScriptCore/JavaScriptCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <ctype.h>
#import <dlfcn.h>
#import "SafetyNet.h"

#pragma clang diagnostic ignored "-Wunguarded-availability-new"
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
#pragma clang diagnostic ignored "-Wobjc-designated-initializers"
#pragma clang diagnostic ignored "-Wobjc-property-implementation"
#pragma clang diagnostic ignored "-Wincomplete-implementation"
#pragma clang diagnostic ignored "-Wobjc-missing-super-calls"

// ---- classes that do not exist on iOS 16

static char kScheme, kHost, kCallbackPath;
@implementation ASWebAuthenticationSessionCallback
+ (instancetype)callbackWithCustomScheme:(NSString *)customScheme {
    id c = [class_createInstance(self, 0) autorelease];
    objc_setAssociatedObject(c, &kScheme, customScheme, OBJC_ASSOCIATION_COPY);
    return c;
}
+ (instancetype)callbackWithHTTPSHost:(NSString *)host path:(NSString *)path {
    id c = [class_createInstance(self, 0) autorelease];
    objc_setAssociatedObject(c, &kHost, host, OBJC_ASSOCIATION_COPY);
    objc_setAssociatedObject(c, &kCallbackPath, path, OBJC_ASSOCIATION_COPY);
    return c;
}
- (BOOL)matchesURL:(NSURL *)url {
    NSString *s = objc_getAssociatedObject(self, &kScheme), *h = objc_getAssociatedObject(self, &kHost);
    if (!url.scheme.length) return NO;
    if (s.length) return [url.scheme caseInsensitiveCompare:s] == NSOrderedSame;
    NSString *path = objc_getAssociatedObject(self, &kCallbackPath);
    return h.length && path && url.host.length && [url.scheme caseInsensitiveCompare:@"https"] == NSOrderedSame
        && [url.host caseInsensitiveCompare:h] == NSOrderedSame && [url.path isEqualToString:path];
}
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeObject:objc_getAssociatedObject(self, &kScheme) forKey:@"scheme"];
    [coder encodeObject:objc_getAssociatedObject(self, &kHost) forKey:@"host"];
    [coder encodeObject:objc_getAssociatedObject(self, &kCallbackPath) forKey:@"path"];
}
- (id)initWithCoder:(NSCoder *)coder {
    self = [super init];
    if (self) {
        objc_setAssociatedObject(self, &kScheme, [coder decodeObjectOfClass:NSString.class forKey:@"scheme"], OBJC_ASSOCIATION_COPY);
        objc_setAssociatedObject(self, &kHost, [coder decodeObjectOfClass:NSString.class forKey:@"host"], OBJC_ASSOCIATION_COPY);
        objc_setAssociatedObject(self, &kCallbackPath, [coder decodeObjectOfClass:NSString.class forKey:@"path"], OBJC_ASSOCIATION_COPY);
    }
    return self;
}
@end

// iOS 16 has no rotation coordinator: the app is used in portrait -> 90 degrees.
static NSHashTable *ccWeak(id value);
@implementation AVCaptureDeviceRotationCoordinator
- (instancetype)initWithDevice:(AVCaptureDevice *)device previewLayer:(CALayer *)previewLayer {
    self = [super init];
    if (self) {
        objc_setAssociatedObject(self, @selector(device), ccWeak(device), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(self, @selector(previewLayer), ccWeak(previewLayer), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return self;
}
- (AVCaptureDevice *)device { return [objc_getAssociatedObject(self, _cmd) anyObject]; }
- (CALayer *)previewLayer { return [objc_getAssociatedObject(self, _cmd) anyObject]; }
- (CGFloat)videoRotationAngleForHorizonLevelPreview { return 90; }
- (CGFloat)videoRotationAngleForHorizonLevelCapture { return 90; }
@end


// Use local type names with explicit runtime names. This emits both _OBJC_CLASS_$_ and
// _OBJC_METACLASS_$_ definitions without referencing SDK-only protocol descriptors.
// This compatibility library targets iOS 16 exclusively.
static NSHashTable *ccWeak(id value) {
    NSHashTable *result = [NSHashTable hashTableWithOptions:NSPointerFunctionsWeakMemory | NSPointerFunctionsObjectPointerPersonality];
    if (value) [result addObject:value];
    return result;
}

__attribute__((objc_runtime_name("AVCaptureEventInteraction")))
@interface CC16CaptureInteraction : NSObject <UIInteraction> {
    NSHashTable *_weakView;
}
@property(nonatomic, getter=isEnabled) BOOL enabled;
@end
@implementation CC16CaptureInteraction
// iOS 16 has no shutter-event delivery. Do not consume the volume buttons.
- (id)initWithEventHandler:(void (^)(id))handler { self = [super init]; if (self) _enabled = YES; return self; }
- (id)initWithPrimaryEventHandler:(void (^)(id))primary secondaryEventHandler:(void (^)(id))secondary {
    return [self initWithEventHandler:primary];
}
- (UIView *)view { return [_weakView anyObject]; }
- (void)willMoveToView:(UIView *)view {}
- (void)didMoveToView:(UIView *)view { [_weakView release]; _weakView = [ccWeak(view) retain]; }
- (void)dealloc { [_weakView release]; [super dealloc]; }
@end

// No MXDiagnostic.signpostData is produced on iOS 16.
__attribute__((objc_runtime_name("MXSignpostRecord")))
@interface CC16Signpost : NSObject <NSSecureCoding>
@end
@implementation CC16Signpost
+ (BOOL)supportsSecureCoding { return YES; }
- (id)initWithCoder:(NSCoder *)coder { return [super init]; }
- (void)encodeWithCoder:(NSCoder *)coder {}
- (NSString *)name { return @""; }
- (NSString *)category { return @""; }
- (NSString *)subsystem { return @""; }
- (NSDate *)beginTimeStamp { return [NSDate distantPast]; }
- (NSDate *)endTimeStamp { return [NSDate distantPast]; }
- (NSMeasurement *)duration { return [[[NSMeasurement alloc] initWithDoubleValue:0 unit:NSUnitDuration.seconds] autorelease]; }
- (BOOL)isInterval { return NO; }
- (NSDictionary *)dictionaryRepresentation { return @{}; }
- (NSData *)JSONRepresentation { return [@"{}" dataUsingEncoding:NSUTF8StringEncoding]; }
@end

__attribute__((objc_runtime_name("UIStandardTextCursorView")))
@interface CC16Cursor : UIView
@property(nonatomic, getter=isBlinking) BOOL blinking;
@end
@implementation CC16Cursor
- (id)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.userInteractionEnabled = NO;
        self.backgroundColor = self.tintColor;
        self.isAccessibilityElement = NO;
    }
    return self;
}
- (void)tintColorDidChange { [super tintColorDidChange]; self.backgroundColor = self.tintColor; }
- (void)resetBlinkAnimation {} // steady cursor
@end

static BOOL ccValidSelectionRect(CGRect r) {
    return isfinite(r.origin.x) && isfinite(r.origin.y) &&
           isfinite(r.size.width) && isfinite(r.size.height) &&
           r.size.width > 0 && r.size.height > 0 && !CGRectIsInfinite(r);
}

__attribute__((objc_runtime_name("UITextSelectionDisplayInteraction")))
@interface CC16Selection : NSObject <UIInteraction> {
    NSHashTable *_weakView, *_weakInput, *_weakDelegate;
    UIView *_cursor, *_defaultHighlight;
    NSMutableArray<UIView *> *_lines;
    BOOL _updating;
}
@property(nonatomic, getter=isActivated) BOOL activated;
@property(nonatomic, retain) UIView *highlightView;
@property(nonatomic, copy) NSArray *handleViews;
@end
@implementation CC16Selection
- (id)initWithTextInput:(id)input delegate:(id)delegate {
    self = [super init];
    if (self) {
        _weakInput = [ccWeak(input) retain]; _weakDelegate = [ccWeak(delegate) retain];
        _cursor = [[CC16Cursor alloc] initWithFrame:CGRectZero];
        _handleViews = [@[] copy];
        _defaultHighlight = [[UIView alloc] initWithFrame:CGRectZero];
        _defaultHighlight.userInteractionEnabled = NO;
        _defaultHighlight.accessibilityElementsHidden = YES;
        _highlightView = [_defaultHighlight retain];
        _lines = [[NSMutableArray alloc] init];
    }
    return self;
}
- (id)initWithTextInput:(id)input { return [self initWithTextInput:input delegate:nil]; }
- (id)textInput { return [_weakInput anyObject]; }
- (id)delegate { return [_weakDelegate anyObject]; }
- (UIView *)view { return [_weakView anyObject]; }
- (void)willMoveToView:(UIView *)view {
    [_cursor removeFromSuperview];
    [_defaultHighlight removeFromSuperview];
}
- (void)didMoveToView:(UIView *)view {
    [_weakView release]; _weakView = [ccWeak(view) retain];
    [self setNeedsSelectionUpdate];
}
- (UIView *)cursorView { return _cursor; }
- (void)layoutManagedSubviews { [self setNeedsSelectionUpdate]; }
- (void)setHighlightView:(UIView *)highlight {
    if (highlight == _highlightView) return;
    [_defaultHighlight removeFromSuperview];
    [highlight retain];
    [_highlightView release]; _highlightView = highlight;
    [self setNeedsSelectionUpdate];
}
- (void)setCursorView:(UIView *)cursor {
    if (cursor == _cursor) return;
    [_cursor removeFromSuperview]; [_cursor release]; _cursor = [cursor retain];
    [self setNeedsSelectionUpdate];
}
- (void)setActivated:(BOOL)active {
    _activated = active;
    [self setNeedsSelectionUpdate];
}
- (void)setNeedsSelectionUpdate {
    if (_updating) return;
    _updating = YES;
    @try { [self ccRefreshCursor]; }
    @finally { _updating = NO; }
}
- (void)ccHighlight:(UITextRange *)selection input:(UIView<UITextInput> *)input inView:(UIView *)view {
    // Only manage the default overlay. A custom highlight may have its own
    // parent, constraints and subviews. Never infer a range from caret boxes.
    if (_highlightView != _defaultHighlight) return;
    UIView *source = [input respondsToSelector:@selector(textInputView)] ? input.textInputView : nil;
    if (!source || ![source isDescendantOfView:input]) source = input;
    NSArray *rects = [input respondsToSelector:@selector(selectionRectsForRange:)]
        ? [input selectionRectsForRange:selection] : nil;
    if (!_activated || self.view != view || _highlightView != _defaultHighlight) return;
    CGRect bounds = view.bounds;
    UIColor *color = [(input.tintColor ?: UIColor.systemBlueColor) colorWithAlphaComponent:0.24];
    NSUInteger count = 0;
    for (UITextSelectionRect *part in rects) {
        CGRect r = part.rect;
        if (!ccValidSelectionRect(r)) continue;
        r = [source convertRect:r toView:view];
        if (!ccValidSelectionRect(r)) continue;
        r = CGRectIntersection(r, bounds);
        if (!ccValidSelectionRect(r)) continue;
        if (count == _lines.count) {
            UIView *line = [[[UIView alloc] initWithFrame:CGRectZero] autorelease];
            line.userInteractionEnabled = NO;
            [_lines addObject:line];
            [_defaultHighlight addSubview:line];
        }
        UIView *line = _lines[count++];
        line.frame = CGRectOffset(r, -bounds.origin.x, -bounds.origin.y);
        line.backgroundColor = color;
    }
    while (_lines.count > count) {
        [_lines.lastObject removeFromSuperview];
        [_lines removeLastObject];
    }
    if (!count) { [_defaultHighlight removeFromSuperview]; return; }
    _defaultHighlight.frame = bounds;
    if (_defaultHighlight.superview != view) [view addSubview:_defaultHighlight];
}
- (void)ccRefreshCursor {
    // UITextView and UITextField already supply an insertion point.
    UIView *view = self.view; id<UITextInput> input = self.textInput;
    if (!_activated || !view || !input || ![input isKindOfClass:[UIView class]] ||
        [input isKindOfClass:[UITextView class]] || [input isKindOfClass:[UITextField class]]) {
        [_defaultHighlight removeFromSuperview];
        [_cursor removeFromSuperview]; return;
    }
    UITextRange *selection = input.selectedTextRange;
    _cursor.hidden = !selection || !selection.isEmpty;
    if (selection && !selection.isEmpty) {
        [self ccHighlight:selection input:(UIView<UITextInput> *)input inView:view];
        return;
    }
    [_defaultHighlight removeFromSuperview];
    if (_cursor && !_cursor.hidden) {
        CGRect r = [input caretRectForPosition:selection.start];
        if (!isfinite(r.origin.x) || !isfinite(r.origin.y) ||
            !isfinite(r.size.width) || !isfinite(r.size.height)) { _cursor.hidden = YES; return; }
        _cursor.frame = [(UIView *)input convertRect:r toView:view];
        if (_cursor.superview != view) [view addSubview:_cursor];
    }
}
- (void)dealloc {
    [_cursor removeFromSuperview]; [_cursor release];
    [_defaultHighlight removeFromSuperview]; [_defaultHighlight release]; [_lines release];
    [_highlightView release]; [_handleViews release];
    [_weakInput release]; [_weakView release]; [_weakDelegate release]; [super dealloc];
}
@end

__attribute__((objc_runtime_name("UITextItemMenuConfiguration")))
@interface CC16MenuConfiguration : NSObject
@property(nonatomic, retain) UIMenu *menu;
@property(nonatomic, retain) id preview;
@end
@implementation CC16MenuConfiguration
+ (instancetype)configurationWithPreview:(id)preview menu:(UIMenu *)menu {
    CC16MenuConfiguration *result = [[[self alloc] init] autorelease]; result.menu = menu; result.preview = preview; return result;
}
+ (instancetype)configurationWithMenu:(UIMenu *)menu { return [self configurationWithPreview:nil menu:menu]; }
- (void)dealloc { [_menu release]; [_preview release]; [super dealloc]; }
@end

// UIKit 16 presents the standard transition. No invented zoom context is sent to the provider.
__attribute__((objc_runtime_name("UIZoomTransitionOptions")))
@interface CC16ZoomOptions : NSObject <NSCopying>
@property(nonatomic, retain) UIColor *dimmingColor;
@property(nonatomic, retain) UIBlurEffect *dimmingVisualEffect;
@property(nonatomic, copy) BOOL (^interactiveDismissShouldBegin)(id);
@property(nonatomic, copy) CGRect (^alignmentRectProvider)(id);
@end
@implementation CC16ZoomOptions
- (id)copyWithZone:(NSZone *)zone {
    CC16ZoomOptions *copy = [[CC16ZoomOptions allocWithZone:zone] init];
    copy.dimmingColor = self.dimmingColor;
    copy.dimmingVisualEffect = self.dimmingVisualEffect;
    copy.interactiveDismissShouldBegin = self.interactiveDismissShouldBegin;
    copy.alignmentRectProvider = self.alignmentRectProvider;
    return copy;
}
- (void)dealloc {
    [_dimmingColor release]; [_dimmingVisualEffect release]; [_interactiveDismissShouldBegin release]; [_alignmentRectProvider release];
    [super dealloc];
}
@end

__attribute__((objc_runtime_name("UIViewControllerTransition")))
@interface CC16Transition : NSObject <NSCopying>
@end
@implementation CC16Transition
+ (instancetype)zoomWithOptions:(id)options sourceViewProvider:(UIView *(^)(id))provider { return [[[self alloc] init] autorelease]; }
- (id)copyWithZone:(NSZone *)zone { return [self retain]; }
@end

static NSArray *ccTabs(UITabBarController *host);
static void ccSetTabs(UITabBarController *host, NSArray *tabs, BOOL animated);
static char ccTabsUpdatingKey;
__attribute__((objc_runtime_name("UITab")))
@interface CC16Tab : NSObject <UIAccessibilityIdentification> {
    UIViewController *(^_provider)(id);
    UIViewController *_controller;
    NSHashTable *_weakHost;
    BOOL _loading;
}
@property(nonatomic, copy) NSString *identifier, *title, *subtitle, *badgeValue, *accessibilityIdentifier;
@property(nonatomic, retain) id userInfo;
@property(nonatomic, getter=isHiddenByDefault) BOOL hiddenByDefault;
@property(nonatomic, retain) UIImage *image;
@property(nonatomic, getter=isHidden) BOOL hidden;
@property(nonatomic, getter=isEnabled) BOOL enabled;
@property(nonatomic) BOOL allowsHiding;
@property(nonatomic) NSInteger preferredPlacement;
@property(nonatomic, readonly) UIViewController *viewController;
- (void)ccBindHost:(UITabBarController *)host;
@end
@implementation CC16Tab
- (id)initWithTitle:(NSString *)title image:(UIImage *)image identifier:(NSString *)identifier
    viewControllerProvider:(UIViewController *(^)(id))provider {
    self = [super init];
    if (self) {
        _title = [title copy]; _image = [image retain]; _identifier = [identifier copy];
        _provider = [provider copy]; _enabled = YES;
    }
    return self;
}
- (UIViewController *)viewController {
    if (!_controller && !_loading && _provider) {
        _loading = YES;
        @try { _controller = [_provider(self) retain]; }
        @finally { _loading = NO; }
        if (_controller) {
            [_provider release]; _provider = nil;
            UITabBarItem *item = _controller.tabBarItem;
            item.title = _title; item.image = _image; item.badgeValue = _badgeValue; item.enabled = _enabled;
            if (_accessibilityIdentifier) item.accessibilityIdentifier = _accessibilityIdentifier;
        }
    }
    return _controller;
}
- (void)setBadgeValue:(NSString *)v {
    if (v != _badgeValue) { [_badgeValue release]; _badgeValue = [v copy]; }
    _controller.tabBarItem.badgeValue = v;
}
- (void)setEnabled:(BOOL)enabled { _enabled = enabled; _controller.tabBarItem.enabled = enabled; }
- (void)setAccessibilityIdentifier:(NSString *)value {
    if (value != _accessibilityIdentifier) { [_accessibilityIdentifier release]; _accessibilityIdentifier = [value copy]; }
    _controller.tabBarItem.accessibilityIdentifier = value;
}
- (void)ccBindHost:(UITabBarController *)host {
    if ([_weakHost anyObject] == host) return;
    [_weakHost release]; _weakHost = host ? [ccWeak(host) retain] : nil;
}
- (UITabBarController *)tabBarController { return [_weakHost anyObject]; }
- (void)setHidden:(BOOL)hidden {
    if (_hidden == hidden) return;
    _hidden = hidden;
    UITabBarController *host = self.tabBarController;
    if (host && !_loading && !objc_getAssociatedObject(host, &ccTabsUpdatingKey))
        ccSetTabs(host, ccTabs(host), NO);
}
- (id)parent { return nil; }
- (id)managingTabGroup { return nil; }
- (BOOL)hasVisiblePlacement { return !_hidden && _controller.tabBarController != nil; }
- (CGRect)frameInView:(UIView *)reference { return CGRectNull; }
- (void)setTitle:(NSString *)v {
    if (v != _title) { [_title release]; _title = [v copy]; }
    _controller.tabBarItem.title = v;
}
- (void)setImage:(UIImage *)v {
    if (v != _image) { [_image release]; _image = [v retain]; }
    _controller.tabBarItem.image = v;
}
- (void)dealloc {
    [_title release]; [_badgeValue release]; [_image release]; [_identifier release];
    [_weakHost release]; [_provider release]; [_controller release]; [_subtitle release]; [_userInfo release];
    [_accessibilityIdentifier release]; [super dealloc];
}
@end

static char ccTabsKey;
static NSArray *ccTabs(UITabBarController *host) { return objc_getAssociatedObject(host, &ccTabsKey) ?: @[]; }
static void ccSetTabs(UITabBarController *host, NSArray *tabs, BOOL animated) {
    if (!host || objc_getAssociatedObject(host, &ccTabsUpdatingKey)) return;
    objc_setAssociatedObject(host, &ccTabsUpdatingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    @try {
        NSArray *snapshot = [[tabs copy] autorelease] ?: @[];
        UIViewController *old = [[host.selectedViewController retain] autorelease];
        for (CC16Tab *tab in ccTabs(host)) {
            if ([tab isKindOfClass:[CC16Tab class]] && tab.tabBarController == host &&
                [snapshot indexOfObjectIdenticalTo:tab] == NSNotFound) [tab ccBindHost:nil];
        }
        objc_setAssociatedObject(host, &ccTabsKey, snapshot, OBJC_ASSOCIATION_COPY_NONATOMIC);
        NSMutableArray *controllers = [NSMutableArray array];
        for (CC16Tab *tab in snapshot) {
            if (![tab isKindOfClass:[CC16Tab class]]) continue;
            [tab ccBindHost:host];
            if (tab.hidden) continue;
            UIViewController *vc = tab.viewController;
            if (!tab.hidden && vc && [controllers indexOfObjectIdenticalTo:vc] == NSNotFound) [controllers addObject:vc];
        }
        [host setViewControllers:controllers animated:animated];
        if (old && [controllers indexOfObjectIdenticalTo:old] != NSNotFound) host.selectedViewController = old;
    } @finally {
        objc_setAssociatedObject(host, &ccTabsUpdatingKey, nil, OBJC_ASSOCIATION_ASSIGN);
    }
}


__attribute__((objc_runtime_name("UIUpdateActionPhase")))
@interface CC16Phase : NSObject <NSCopying>
@property(nonatomic) NSInteger order;
@end
@implementation CC16Phase
+ (instancetype)ccPhase:(NSInteger)index {
    static CC16Phase *phases[4];
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        for (NSInteger i=0; i<4; i++) { phases[i] = [[CC16Phase alloc] init]; phases[i].order = i; }
    });
    return phases[index];
}
+ (instancetype)afterUpdateScheduled { return [self ccPhase:0]; }
+ (instancetype)beforeCATransactionCommit { return [self ccPhase:1]; }
+ (instancetype)afterCATransactionCommit { return [self ccPhase:2]; }
+ (instancetype)afterUpdateComplete { return [self ccPhase:3]; }
- (id)copyWithZone:(NSZone *)zone { return [self retain]; }
@end

__attribute__((objc_runtime_name("UIUpdateInfo")))
@interface CC16UpdateInfo : NSObject
@property(nonatomic) CFTimeInterval modelTime, estimatedPresentationTime, completionDeadlineTime;
@end
@implementation CC16UpdateInfo
@end

@interface CC16FrameProxy : NSObject
@property(nonatomic, retain) NSHashTable *target;
- (void)tick:(CADisplayLink *)sender;
@end
typedef void (^CC16FrameAction)(id, CC16UpdateInfo *);
__attribute__((objc_runtime_name("UIUpdateLink")))
@interface CC16UpdateLink : NSObject {
    NSMutableArray *_groups[4];
    NSHashTable *_anchor;
    CADisplayLink *_displayLink;
    CC16UpdateInfo *_current;
}
@property(nonatomic, getter=isEnabled) BOOL enabled;
@property(nonatomic) BOOL requiresContinuousUpdates, wantsLowLatencyEventDispatch, wantsImmediatePresentation;
@property(nonatomic) CAFrameRateRange preferredFrameRateRange;
- (void)addActionWithHandler:(CC16FrameAction)handler;
- (void)tick:(CADisplayLink *)sender;
- (void)ccRun:(CADisplayLink *)sender now:(CFTimeInterval)now target:(CFTimeInterval)target;
@end

@implementation CC16FrameProxy
- (void)tick:(CADisplayLink *)sender {
    CC16UpdateLink *target = [[_target anyObject] retain];
    @try { if (target) [target tick:sender]; else [sender invalidate]; }
    @finally { [target release]; }
}
- (void)dealloc { [_target release]; [super dealloc]; }
@end

// Links with requiresContinuousUpdates == NO ("passive"). UIKit runs their actions only when a UI update
// happens for another reason. Here one run-loop observer runs them, at most once per frame, right before
// CoreAnimation's commit observer (order 2000000). Main thread only; entries are weak.
static NSHashTable *gCCPassive;
static CFTimeInterval gCCPassiveLast;
static BOOL gCCPassiveTrailing, gCCPassiveBusy;
static unsigned long gCCLinkRuns;      // runs that reached the handlers, and the time spent in them
static double gCCLinkSeconds;
void cc_link_perf(unsigned long *runs, double *seconds);
void cc_link_perf(unsigned long *runs, double *seconds) { *runs = gCCLinkRuns; *seconds = gCCLinkSeconds; }
static void ccPassivePass(CFRunLoopObserverRef observer, CFRunLoopActivity activity, void *unused) {
    if (gCCPassiveBusy || !gCCPassive.count) return;      // busy: a handler is spinning the run loop
    CFTimeInterval now = CACurrentMediaTime(), wait = gCCPassiveLast + 1.0/60 - 0.002 - now;
    if (wait > 0) {
        if (!gCCPassiveTrailing) {
            gCCPassiveTrailing = YES;      // the block only has to wake the loop; this observer then runs the actions
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((wait + 0.002) * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{ gCCPassiveTrailing = NO; });
        }
        return;
    }
    gCCPassiveBusy = YES;
    @autoreleasepool {
        NSArray *links = gCCPassive.allObjects;   // retains every live link for this pass
        if (!links.count) [gCCPassive removeAllObjects]; else gCCPassiveLast = now;
        @try { for (CC16UpdateLink *link in links) [link ccRun:nil now:now target:now + 1.0/60]; }
        @finally { gCCPassiveBusy = NO; }
    }
}

@implementation CC16UpdateLink
@synthesize enabled = _enabled, preferredFrameRateRange = _preferredFrameRateRange;
+ (instancetype)ccLink:(id)anchor handler:(CC16FrameAction)handler {
    CC16UpdateLink *link = [[[self alloc] init] autorelease];
    link->_anchor = [ccWeak(anchor) retain];
    if (handler) [link addActionWithHandler:handler];
    return link;
}
+ (instancetype)updateLinkForView:(UIView *)view { return [self ccLink:view handler:nil]; }
+ (instancetype)updateLinkForWindowScene:(UIWindowScene *)scene { return [self ccLink:scene handler:nil]; }
+ (instancetype)updateLinkForView:(UIView *)view actionHandler:(CC16FrameAction)handler {
    return [self ccLink:view handler:handler];
}
+ (instancetype)updateLinkForWindowScene:(UIWindowScene *)scene actionHandler:(CC16FrameAction)handler {
    return [self ccLink:scene handler:handler];
}
- (void)ccConfigureDisplayLink {
    // The display link and phase lists belong to the main run loop. The proxy
    // never owns this link. It retains it only for the duration of one tick.
    // Only a continuous link owns a display link; a passive one is run by ccPassivePass.
    BOOL any = NO;
    for (int i=0; i<4; i++) if (_groups[i].count) any = YES;
    BOOL run = _enabled && any && _anchor.anyObject;
    if (run && !_requiresContinuousUpdates) {
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            gCCPassive = [[NSHashTable weakObjectsHashTable] retain];
            CFRunLoopObserverRef o = CFRunLoopObserverCreate(NULL, kCFRunLoopBeforeWaiting | kCFRunLoopExit, true, 1999000, ccPassivePass, NULL);
            CFRunLoopAddObserver(CFRunLoopGetMain(), o, kCFRunLoopCommonModes);
        });
        [gCCPassive addObject:self];
    } else {
        [gCCPassive removeObject:self];
    }
    if (!run || !_requiresContinuousUpdates) {
        [_displayLink invalidate]; [_displayLink release]; _displayLink = nil;
    } else if (!_displayLink) {
        CC16FrameProxy *proxy = [[[CC16FrameProxy alloc] init] autorelease];
        proxy.target = ccWeak(self);
        _displayLink = [[CADisplayLink displayLinkWithTarget:proxy selector:@selector(tick:)] retain];
        _displayLink.preferredFrameRateRange = _preferredFrameRateRange;
        [_displayLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    }
}
- (BOOL)isEnabled { @synchronized(self) { return _enabled; } }
- (void)setEnabled:(BOOL)enabled {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ self.enabled = enabled; });
        return;
    }
    @synchronized(self) { _enabled = enabled; }
    [self ccConfigureDisplayLink];
}
- (void)setRequiresContinuousUpdates:(BOOL)value {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ self.requiresContinuousUpdates = value; });
        return;
    }
    if (_requiresContinuousUpdates == value) return;
    _requiresContinuousUpdates = value;
    static int logged;
    if (logged < 8) { logged++; gptc_log("update link %p continuous=%d enabled=%d", self, (int)value, (int)_enabled); }
    [self ccConfigureDisplayLink];
}
- (CAFrameRateRange)preferredFrameRateRange { @synchronized(self) { return _preferredFrameRateRange; } }
- (void)setPreferredFrameRateRange:(CAFrameRateRange)range {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ self.preferredFrameRateRange = range; });
        return;
    }
    if (!isfinite(range.minimum) || !isfinite(range.maximum) || !isfinite(range.preferred) ||
        range.minimum < 0 || range.minimum > range.maximum || range.preferred < 0 ||
        (range.preferred != 0 && (range.preferred < range.minimum || range.preferred > range.maximum))) {
        range = CAFrameRateRangeDefault;
    }
    @synchronized(self) { _preferredFrameRateRange = range; }
    _displayLink.preferredFrameRateRange = range;
}
- (void)addActionToPhase:(CC16Phase *)phase handler:(CC16FrameAction)handler {
    if (!handler) return;
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self addActionToPhase:phase handler:handler]; });
        return;
    }
    NSInteger i = phase ? phase.order : 1;
    if (i < 0 || i >= 4) return;
    if (!_groups[i]) _groups[i] = [[NSMutableArray alloc] init];
    [_groups[i] addObject:[[handler copy] autorelease]];
    [self ccConfigureDisplayLink];
}
- (void)addActionWithHandler:(CC16FrameAction)handler { [self addActionToPhase:nil handler:handler]; }
- (CC16UpdateInfo *)currentUpdateInfo { return [NSThread isMainThread] ? _current : nil; }
- (void)tick:(CADisplayLink *)sender { [self ccRun:sender now:sender.timestamp target:sender.targetTimestamp]; }
- (void)ccRun:(CADisplayLink *)sender now:(CFTimeInterval)now target:(CFTimeInterval)target {
    // sender is nil for a passive run; _displayLink is nil exactly while the link is passive.
    if (!_enabled || _current || sender != _displayLink) return;
    id anchor = _anchor.anyObject;
    if (!anchor) {
        self.enabled = NO;
        // A link cannot acquire another anchor. Drop callbacks that could
        // otherwise keep the owner alive after its view has gone away.
        for (int i=0; i<4; i++) [_groups[i] removeAllObjects];
        return;
    }
    if ([anchor isKindOfClass:[UIView class]] && ![(UIView *)anchor window]) return;
    if ([anchor isKindOfClass:[UIWindowScene class]] && [(UIWindowScene *)anchor activationState] == UISceneActivationStateBackground) return;
    CC16UpdateInfo *info = [[[CC16UpdateInfo alloc] init] autorelease];
    info.modelTime = now; info.estimatedPresentationTime = target;
    info.completionDeadlineTime = target;
    // All phases occur in order at display-link time. There is no public iOS 16 equivalent of
    // the post-commit hooks. Snapshot every group so handlers added from a callback start next frame.
    NSArray *groups[4];
    for (int i=0; i<4; i++) groups[i] = [[_groups[i] copy] autorelease];
    _current = info;
    CFTimeInterval began = CACurrentMediaTime();
    // The Observation bridge counts the observable writes made by these handlers. Only for a passive link
    // (sender == nil): those are the ones run from the run-loop observer instead of a display link.
    static void (*inLink)(int);
    static dispatch_once_t once;
    dispatch_once(&once, ^{ inLink = (void (*)(int))dlsym(RTLD_DEFAULT, "_cc_obs_in_link"); });
    BOOL mark = !sender && inLink;
    if (mark) inLink(1);
    @try {
        for (int i=0; i<4; i++) for (CC16FrameAction handler in groups[i]) {
            if (!_enabled || sender != _displayLink) return;
            handler(self, info);
        }
    } @finally {
        if (mark) inLink(0);
        _current = nil; gCCLinkRuns++; gCCLinkSeconds += CACurrentMediaTime() - began;
    }
}
- (void)dealloc {
    CADisplayLink *display = _displayLink;
    if (display && ![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [display invalidate]; });
    } else {
        [display invalidate];
    }
    [display release]; [_anchor release];
    for (int i=0; i<4; i++) [_groups[i] release];
    [super dealloc];
}
@end


// ---- generic implementations


// Mutable object passed through the Objective-C trait factory. Keep iOS 16-representable
// values in real collections, and preserve newer values alongside the merged collection.
static char ccTraitValues;
static NSDictionary *ccValues(id owner) { return objc_getAssociatedObject(owner, &ccTraitValues) ?: @{}; }
static id ccTraitValue(id owner, Class key) {
    return key ? ccValues(owner)[NSStringFromClass(key)] : nil;
}
static void ccWriteTrait(id owner, Class key, id value) {
    if (!owner || !key) return;
    NSMutableDictionary *values = [[ccValues(owner) mutableCopy] autorelease];
    values[NSStringFromClass(key)] = value;
    objc_setAssociatedObject(owner, &ccTraitValues, values, OBJC_ASSOCIATION_COPY_NONATOMIC);
}
@interface GPTCMutableTraits : NSObject {
    NSMutableDictionary *_parts;
}
@property(nonatomic, retain) UITraitCollection *base;
@property(nonatomic) NSInteger imageDynamicRange, sceneCaptureState, listEnvironment, activeAppearance;
@property(nonatomic) NSInteger toolbarItemPresentationSize;
@property(nonatomic, copy) id typesettingLanguage;
- (UITraitCollection *)collection;
@end
@implementation GPTCMutableTraits
- (id)init {
    self = [super init];
    if (self) {
        _parts = [[NSMutableDictionary alloc] init];
        _base = [[UITraitCollection traitCollectionWithTraitsFromCollections:@[]] retain];
        _imageDynamicRange = -1; _sceneCaptureState = -1;
    }
    return self;
}
#define CCTRAIT(name, cap, type) \
- (type)name { UITraitCollection *traits = _parts[@#name] ?: _base; return traits.name; } \
- (void)set##cap:(type)value { if (value || !__builtin_types_compatible_p(type, UIContentSizeCategory)) \
    _parts[@#name] = [UITraitCollection traitCollectionWith##cap:value]; }
CCTRAIT(userInterfaceStyle, UserInterfaceStyle, UIUserInterfaceStyle)
CCTRAIT(userInterfaceIdiom, UserInterfaceIdiom, UIUserInterfaceIdiom)
CCTRAIT(displayScale, DisplayScale, CGFloat)
CCTRAIT(displayGamut, DisplayGamut, UIDisplayGamut)
CCTRAIT(horizontalSizeClass, HorizontalSizeClass, UIUserInterfaceSizeClass)
CCTRAIT(verticalSizeClass, VerticalSizeClass, UIUserInterfaceSizeClass)
CCTRAIT(userInterfaceLevel, UserInterfaceLevel, UIUserInterfaceLevel)
CCTRAIT(layoutDirection, LayoutDirection, UITraitEnvironmentLayoutDirection)
CCTRAIT(accessibilityContrast, AccessibilityContrast, UIAccessibilityContrast)
CCTRAIT(legibilityWeight, LegibilityWeight, UILegibilityWeight)
CCTRAIT(forceTouchCapability, ForceTouchCapability, UIForceTouchCapability)
CCTRAIT(preferredContentSizeCategory, PreferredContentSizeCategory, UIContentSizeCategory)
#undef CCTRAIT
- (id)objectForTrait:(Class)key { return ccTraitValue(self, key); }
- (CGFloat)valueForCGFloatTrait:(Class)key { return [ccTraitValue(self, key) doubleValue]; }
- (NSInteger)valueForNSIntegerTrait:(Class)key { return [ccTraitValue(self, key) integerValue]; }
- (void)setObject:(id)value forTrait:(Class)key { ccWriteTrait(self, key, value); }
- (void)setCGFloatValue:(CGFloat)value forTrait:(Class)key { ccWriteTrait(self, key, @(value)); }
- (void)setNSIntegerValue:(NSInteger)value forTrait:(Class)key { ccWriteTrait(self, key, @(value)); }
- (UITraitCollection *)collection {
    // UIKit can return the input of a one-element merge unchanged. Include an
    // empty collection when only the side-table traits changed, so writing an
    // association cannot mutate a caller's existing collection.
    NSArray *parts = _parts.count ? [@[_base] arrayByAddingObjectsFromArray:_parts.allValues]
        : @[[UITraitCollection traitCollectionWithTraitsFromCollections:@[]], _base];
    UITraitCollection *tc = [UITraitCollection traitCollectionWithTraitsFromCollections:parts];
    if (tc == _base) {
        NSData *data = [NSKeyedArchiver archivedDataWithRootObject:_base requiringSecureCoding:YES error:NULL];
        UITraitCollection *copy = data ? [NSKeyedUnarchiver unarchivedObjectOfClass:UITraitCollection.class fromData:data error:NULL] : nil;
        if (!copy || copy == _base) return _base;
        tc = copy;
    }
    objc_setAssociatedObject(tc, &ccTraitValues, ccValues(self), OBJC_ASSOCIATION_COPY_NONATOMIC);
    objc_setAssociatedObject(tc, @selector(imageDynamicRange), @(_imageDynamicRange), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(tc, @selector(sceneCaptureState), @(_sceneCaptureState), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(tc, @selector(listEnvironment), @(_listEnvironment), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(tc, @selector(activeAppearance), @(_activeAppearance), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(tc, @selector(typesettingLanguage), _typesettingLanguage, OBJC_ASSOCIATION_COPY_NONATOMIC);
    return tc;
}
- (void)dealloc { [_parts release]; [_base release]; [_typesettingLanguage release]; [super dealloc]; }
@end

static GPTCMutableTraits *ccMutableTraits(UITraitCollection *base) {
    GPTCMutableTraits *mutable = [[[GPTCMutableTraits alloc] init] autorelease];
    if (base) {
        mutable.base = base;
        mutable.imageDynamicRange = base.imageDynamicRange;
        mutable.sceneCaptureState = base.sceneCaptureState;
        mutable.listEnvironment = base.listEnvironment;
        mutable.activeAppearance = base.activeAppearance;
        mutable.typesettingLanguage = base.typesettingLanguage;
        objc_setAssociatedObject(mutable, &ccTraitValues, ccValues(base), OBJC_ASSOCIATION_COPY_NONATOMIC);
    }
    return mutable;
}

static id r_nil(id s, SEL c) { return objc_getAssociatedObject(s, c); }
static NSUInteger r_u0(id s, SEL c) { return [objc_getAssociatedObject(s, c) unsignedIntegerValue]; }
static CGFloat r_f1(id s, SEL c) { NSNumber *n = objc_getAssociatedObject(s, c); return n ? n.doubleValue : 1; }
static NSInteger r_0(id s, SEL c) { return [objc_getAssociatedObject(s, c) integerValue]; }
static NSInteger r_m1(id s, SEL c) { NSNumber *n = objc_getAssociatedObject(s, c); return n ? n.integerValue : -1; }
static CGFloat r_f0(id s, SEL c) { return [objc_getAssociatedObject(s, c) doubleValue]; }
static BOOL r_no(id s, SEL c) { return [objc_getAssociatedObject(s, c) boolValue]; }
static BOOL r_yes(id s, SEL c) { NSNumber *n = objc_getAssociatedObject(s, c); return n ? n.boolValue : YES; }
static id r_arr(id s, SEL c) { return @[]; }
static void v_0(id s, SEL c) {}
static void storeProperty(id s, SEL c, id value) {
    const char *name = sel_getName(c);
    size_t len = strlen(name);
    if (len < 5 || len > 128) return;
    char key[128];
    memcpy(key, name + 3, len - 4);
    key[len - 4] = 0;
    key[0] = (char)tolower((unsigned char)key[0]);
    // This helper also handles media and HealthKit objects outside UIKit's
    // main-thread isolation. Keep getters alive through a concurrent setter.
    objc_setAssociatedObject(s, sel_registerName(key), value, OBJC_ASSOCIATION_RETAIN);
}
static void v_i(id s, SEL c, NSInteger v) { storeProperty(s, c, @(v)); }
static void v_u(id s, SEL c, NSUInteger v) { storeProperty(s, c, @(v)); }
static void v_b(id s, SEL c, BOOL v) { storeProperty(s, c, @(v)); }
static void v_f(id s, SEL c, CGFloat v) { storeProperty(s, c, @(v)); }
static void v_o(id s, SEL c, id v) { storeProperty(s, c, v); }
static int r_pid(id s, SEL c) { return 0; }
static BOOL ccScrollAnimating(UIScrollView *s, SEL c) {
    if (s.isDragging || s.isTracking) return NO;
    CALayer *p = s.layer.presentationLayer;
    return s.isDecelerating || (p && !CGPointEqualToPoint(p.bounds.origin, s.layer.bounds.origin));
}
static BOOL ccZoomAnimating(UIScrollView *s, SEL c) {
    return s.isZoomBouncing || (s.isZooming && s.pinchGestureRecognizer.state != UIGestureRecognizerStateChanged);
}

typedef struct { const char *cls, *sel; IMP imp; const char *types; } Entry;
#define G0(c, s) {c, s, (IMP)r_0, "q@:"}
#define GB(c, s) {c, s, (IMP)r_no, "B@:"}
#define GN(c, s) {c, s, (IMP)r_nil, "@@:"}
#define GF(c, s) {c, s, (IMP)r_f0, "d@:"}
#define SI(c, s) {c, s, (IMP)v_i, "v@:q"}
#define GU(c, s) {c, s, (IMP)r_u0, "Q@:"}
#define SU(c, s) {c, s, (IMP)v_u, "v@:Q"}
#define SO(c, s) {c, s, (IMP)v_o, "v@:@"}
#define SB(c, s) {c, s, (IMP)v_b, "v@:B"}
#define SF(c, s) {c, s, (IMP)v_f, "v@:d"}
#define V0(c, s) {c, s, (IMP)v_0, "v@:"}
#define TRAITS(c) \
    GU(c, "allowedWritingToolsResultOptions"), SU(c, "setAllowedWritingToolsResultOptions:"), \
    G0(c, "writingToolsBehavior"), SI(c, "setWritingToolsBehavior:"), \
    G0(c, "inlinePredictionType"), SI(c, "setInlinePredictionType:"), \
    G0(c, "mathExpressionCompletionType"), SI(c, "setMathExpressionCompletionType:"), \
    GB(c, "supportsAdaptiveImageGlyph"), SB(c, "setSupportsAdaptiveImageGlyph:")

static const Entry kSimple[] = {
    {"UIImageView", "imageDynamicRange", (IMP)r_m1, "q@:"},
    {"UIListContentConfiguration", "alpha", (IMP)r_f1, "d@:"}, SF("UIListContentConfiguration", "setAlpha:"),
    GN("UIListContentImageProperties", "strokeColor"), SO("UIListContentImageProperties", "setStrokeColor:"),
    G0("ASAuthorizationPlatformPublicKeyCredentialAssertion", "attachment"),
    G0("ASAuthorizationPlatformPublicKeyCredentialRegistration", "attachment"),
    GN("AVPlayer", "videoOutput"), SO("AVPlayer", "setVideoOutput:"),
    G0("HKWorkoutSession", "type"),
    G0("UIContentUnavailableConfiguration", "alignment"), SI("UIContentUnavailableConfiguration", "setAlignment:"),
    GN("UIContentUnavailableConfiguration", "background"), SO("UIContentUnavailableConfiguration", "setBackground:"),
    {"UITraitCollection", "imageDynamicRange", (IMP)r_m1, "q@:"},      // unspecified = -1
    {"UITraitCollection", "sceneCaptureState", (IMP)r_m1, "q@:"},      // unspecified = -1
    G0("UITraitCollection", "activeAppearance"), G0("UITraitCollection", "listEnvironment"), GN("UITraitCollection", "typesettingLanguage"),
    TRAITS("UITextInputTraits"), TRAITS("UITextView"), TRAITS("UITextField"), TRAITS("UISearchBar"),
    GU("WKWebView", "allowedWritingToolsResultOptions"), G0("WKWebView", "writingToolsBehavior"),
    G0("UITextView", "borderStyle"), SI("UITextView", "setBorderStyle:"),
    G0("WKWebViewConfiguration", "writingToolsBehavior"), SI("WKWebViewConfiguration", "setWritingToolsBehavior:"),
    GB("WKWebViewConfiguration", "supportsAdaptiveImageGlyph"), SB("WKWebViewConfiguration", "setSupportsAdaptiveImageGlyph:"),
    {"UIScrollView", "isScrollAnimating", (IMP)ccScrollAnimating, "B@:"}, {"UIScrollView", "isZoomAnimating", (IMP)ccZoomAnimating, "B@:"},
    {"UIScrollView", "bouncesHorizontally", (IMP)r_yes, "B@:"}, {"UIScrollView", "bouncesVertically", (IMP)r_yes, "B@:"},
    SB("UIScrollView", "setBouncesHorizontally:"), SB("UIScrollView", "setBouncesVertically:"),
    GB("UIScrollView", "transfersHorizontalScrollingToParent"), GB("UIScrollView", "transfersVerticalScrollingToParent"),
    SB("UIScrollView", "setTransfersHorizontalScrollingToParent:"), SB("UIScrollView", "setTransfersVerticalScrollingToParent:"),
    GF("UIKeyboardLayoutGuide", "keyboardDismissPadding"), SF("UIKeyboardLayoutGuide", "setKeyboardDismissPadding:"),
    {"UIKeyboardLayoutGuide", "usesBottomSafeArea", (IMP)r_yes, "B@:"}, SB("UIKeyboardLayoutGuide", "setUsesBottomSafeArea:"),
    GN("UIPageControl", "progress"), SO("UIPageControl", "setProgress:"),
    V0("UIViewController", "updateTraitsIfNeeded"), V0("UIView", "updateTraitsIfNeeded"),
    G0("UITabBarController", "mode"), SI("UITabBarController", "setMode:"),
    GN("UIImageConfiguration", "locale"),
    GN("UIAccessibilityCustomAction", "category"), SO("UIAccessibilityCustomAction", "setCategory:"),
    GN("UIMenuElement", "selectedImage"), SO("UIMenuElement", "setSelectedImage:"),
    GN("UIWindowSceneActivationRequestOptions", "placement"),

    G0("NSObject", "accessibilityExpandedStatus"),
    G0("AVAudioSession", "renderingMode"),
    V0("AVAudioFile", "close"), {"AVAudioFile", "isOpen", (IMP)r_yes, "B@:"},
    GB("AVCapturePhotoOutput", "isFastCapturePrioritizationSupported"), GB("AVCapturePhotoOutput", "isResponsiveCaptureSupported"),
    GB("AVCapturePhotoOutput", "isZeroShutterLagSupported"), SB("AVCapturePhotoOutput", "setFastCapturePrioritizationEnabled:"),
    SB("AVCapturePhotoOutput", "setResponsiveCaptureEnabled:"), SB("AVCapturePhotoOutput", "setZeroShutterLagEnabled:"),
    {"AVCaptureSession", "controls", (IMP)r_arr, "@@:"},
    G0("PHPickerConfiguration", "mode"), SI("PHPickerConfiguration", "setMode:"),
    SU("PHPickerConfiguration", "setDisabledCapabilities:"), SU("PHPickerConfiguration", "setEdgesWithoutContentMargins:"),
    GN("MKMapItem", "identifier"),
    GB("MXMetaData", "isTestFlightApp"), GB("MXMetaData", "lowPowerModeEnabled"), {"MXMetaData", "pid", (IMP)r_pid, "i@:"},
    GN("MXCrashDiagnostic", "exceptionReason"), GN("MXDiagnostic", "signpostData"),
};

// ---- implementations with behaviour (blocks: self first)

static void add(const char *cls, const char *sel, BOOL meta, const char *types, id block) {
    Class c = objc_getClass(cls); if (!c) return;
    if (meta) c = object_getClass(c);
    SEL s = sel_registerName(sel);
    if (!class_getInstanceMethod(c, s)) class_addMethod(c, s, imp_implementationWithBlock(block), types);
}

static void ccBoolProperty(const char *cls, const char *getter, const char *setter, BOOL fallback) {
    SEL key = sel_registerName(getter);
    add(cls, getter, NO, "B@:", ^BOOL(id me) {
        NSNumber *number = objc_getAssociatedObject(me, key); return number ? number.boolValue : fallback;
    });
    add(cls, setter, NO, "v@:B", ^(id me, BOOL value) {
        objc_setAssociatedObject(me, key, @(value), OBJC_ASSOCIATION_RETAIN);
    });
}

// Match only simple callback routes. Never emit the request URL, userinfo,
// encoded components, query values, fragments or free-form text to the log.
static NSString *ccCallbackComponent(NSString *input, BOOL path) {
    if (![input isKindOfClass:NSString.class] || !input.length) return @"redacted";
    if (path && ![input hasPrefix:@"/"]) return @"redacted";
    NSUInteger i=0;
    for (; i<input.length; i++) {
        unichar ch = [input characterAtIndex:i];
        if (path && (ch == '?' || ch == '#' || ch == ';')) break;
        if (i >= 253) return @"redacted";
        if ((ch >= 'a' && ch <= 'z') || (ch >= 'A' && ch <= 'Z') ||
            (ch >= '0' && ch <= '9') || ch == '-' || ch == '.' ||
            (path && (ch == '/' || ch == '_' || ch == '~'))) continue;
        return @"redacted";
    }
    return [input substringToIndex:i];
}
static NSString *ccCallbackScheme(id cb) {
    NSString *scheme = cb ? objc_getAssociatedObject(cb, &kScheme) : nil;
    if (cb && !scheme) {
        NSString *host = ccCallbackComponent(objc_getAssociatedObject(cb, &kHost), NO);
        NSString *path = ccCallbackComponent(objc_getAssociatedObject(cb, &kCallbackPath), YES);
        gptc_log("[callback] unsupported https host=%s path=%s", host.UTF8String, path.UTF8String);
    }
    return scheme;
}
#if TARGET_OS_SIMULATOR
// Test only the choice of diagnostic. Never construct or start a session.
NSString *gptc_test_callback_scheme(NSString *host, NSString *path, NSString *scheme) {
    NSObject *cb = [[[NSObject alloc] init] autorelease];
    objc_setAssociatedObject(cb, &kScheme, scheme, OBJC_ASSOCIATION_COPY);
    objc_setAssociatedObject(cb, &kHost, host, OBJC_ASSOCIATION_COPY);
    objc_setAssociatedObject(cb, &kCallbackPath, path, OBJC_ASSOCIATION_COPY);
    return ccCallbackScheme(cb);
}
#endif

// UIKit-hosted WebKit expects store creation on the main thread. Do not wait
// synchronously for that thread or substitute a shared persistent profile.
static char ccStoreIdentifierKey;
static id ccStoreIdentifier(id store, SEL command) {
    return objc_getAssociatedObject(store, &ccStoreIdentifierKey);
}
static WKWebsiteDataStore *ccStoreForIdentifier(Class cls, SEL command, NSUUID *identifier) {
    if (![identifier isKindOfClass:NSUUID.class]) return nil;
    static NSMutableDictionary *stores;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ stores = [[NSMutableDictionary alloc] init]; });
    @synchronized(stores) {
        WKWebsiteDataStore *known = stores[identifier];
        if (known) return known;
    }
    if (![NSThread isMainThread]) {
        // Only misses require WebKit creation. Never log the workspace ID.
        static _Atomic unsigned long refused;
        if (++refused == 1) gptc_log("[webstore] refused new off-main store");
        return nil;
    }
    WKWebsiteDataStore *store = [WKWebsiteDataStore nonPersistentDataStore];
    if (!store || store.isPersistent || ccStoreIdentifier(store, NULL)) return nil;
    objc_setAssociatedObject(store, &ccStoreIdentifierKey, identifier, OBJC_ASSOCIATION_COPY);
    // The same UUID must keep its identity for the lifetime of this process.
    // No WebKit method is called with the cache lock held.
    NSUInteger ordinal;
    @synchronized(stores) {
        WKWebsiteDataStore *known = stores[identifier];
        if (known) return known;
        stores[identifier] = store;
        ordinal = stores.count;
    }
    // No persistent or shared profile is touched. Never log the identifier.
    gptc_log("[webstore] volatile store=%lu main=%d", (unsigned long)ordinal, (int)NSThread.isMainThread);
    return store;
}
static void ccRejectStoreRemoval(Class cls, SEL command, NSUUID *identifier, void (^completion)(NSError *)) {
    if (!completion) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        completion([NSError errorWithDomain:NSCocoaErrorDomain code:NSFeatureUnsupportedError userInfo:nil]);
    });
}
static void ccInstallIsolatedStores(void) {
    if (@available(iOS 17, *)) return;
    Class cls = objc_getClass("WKWebsiteDataStore");
    if (!cls || class_getClassMethod(cls, @selector(dataStoreForIdentifier:)) ||
        class_getClassMethod(cls, @selector(removeDataStoreForIdentifier:completionHandler:)) ||
        class_getInstanceMethod(cls, @selector(identifier))) return;
    Class meta = object_getClass(cls);
    if (!class_addMethod(cls, @selector(identifier), (IMP)ccStoreIdentifier, "@@:")) return;
    if (!class_addMethod(meta, @selector(removeDataStoreForIdentifier:completionHandler:), (IMP)ccRejectStoreRemoval, "v@:@@?")) return;
    class_addMethod(meta, @selector(dataStoreForIdentifier:), (IMP)ccStoreForIdentifier, "@@:@");
}
#if TARGET_OS_SIMULATOR
// Do not let a fixture issue a removal request to a system implementation.
BOOL gptc_webstore_shim_active(void) {
    Class cls = objc_getClass("WKWebsiteDataStore");
    if (!cls || !getenv("SIMULATOR_DEVICE_NAME")) return NO;
    Class meta = object_getClass(cls);
    return class_getMethodImplementation(cls, @selector(identifier)) == (IMP)ccStoreIdentifier &&
        class_getMethodImplementation(meta, @selector(dataStoreForIdentifier:)) == (IMP)ccStoreForIdentifier &&
        class_getMethodImplementation(meta, @selector(removeDataStoreForIdentifier:completionHandler:)) == (IMP)ccRejectStoreRemoval;
}
#endif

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
    ccBoolProperty("HKActivitySummary", "isPaused", "setPaused:", NO);
    ccBoolProperty("UIContentUnavailableView", "isScrollEnabled", "setScrollEnabled:", YES);
    ccBoolProperty("GCVirtualControllerConfiguration", "isHidden", "setHidden:", NO);
    add("UIContentUnavailableConfiguration", "setDirectionalLayoutMargins:", NO, "v@:{NSDirectionalEdgeInsets=dddd}",
        ^(id me, NSDirectionalEdgeInsets margins) {
        NSValue *value = [NSValue valueWithBytes:&margins objCType:@encode(NSDirectionalEdgeInsets)];
        objc_setAssociatedObject(me, @selector(directionalLayoutMargins), value, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    });
    add("UIContentUnavailableConfiguration", "directionalLayoutMargins", NO, "{NSDirectionalEdgeInsets=dddd}@:",
        ^NSDirectionalEdgeInsets(id me) {
        NSDirectionalEdgeInsets margins = NSDirectionalEdgeInsetsZero;
        [objc_getAssociatedObject(me, @selector(directionalLayoutMargins)) getValue:&margins size:sizeof(margins)];
        return margins;
    });
    add("CMOdometerData", "speed", NO, "d@:", ^double(id me) { return -1; });
    add("CSUserQuery", "prepare", YES, "v@:", ^(Class me) {});
    add("CPTabBarTemplate", "selectTemplate:", NO, "v@:@", ^(id me, id item) {});
    add("CPTabBarTemplate", "selectTemplateAtIndex:", NO, "v@:q", ^(id me, NSInteger index) {});
    add("AVAudioInputNode", "setMutedSpeechActivityEventListener:", NO, "B@:@?", ^BOOL(id me, id handler) { return NO; });
    add("AVAudioInputNode", "setVoiceProcessingOtherAudioDuckingConfiguration:", NO,
        "v@:{AVAudioVoiceProcessingOtherAudioDuckingConfiguration=Bq}", ^(id me, AVAudioVoiceProcessingOtherAudioDuckingConfiguration config) {
        // No advanced ducking control on iOS 16. Retain the engine's default behavior.
    });
    // iOS 16 already implements AVQueuedSampleBufferRendering on the layer itself.
    add("AVSampleBufferDisplayLayer", "sampleBufferRenderer", NO, "@@:", ^id(id me) { return me; });
    add("AVSampleBufferDisplayLayer", "flushWithRemovalOfDisplayedImage:completionHandler:", NO, "v@:B@?",
        ^(AVSampleBufferDisplayLayer *me, BOOL remove, void (^completion)(void)) {
        if (remove) [me flushAndRemoveImage]; else [me flush];
        if (completion) dispatch_async(dispatch_get_main_queue(), completion);
    });
    add("JSValue", "toInt64", NO, "q@:", ^int64_t(JSValue *me) {
        JSValueRef exception = NULL;
        int64_t number = JSValueToInt64(me.context.JSGlobalContextRef, me.JSValueRef, &exception);
        if (exception) me.context.exception = [JSValue valueWithJSValueRef:exception inContext:me.context];
        return number;
    });
    for (NSString *name in @[@"UITextView", @"UITextField"]) {
        add(name.UTF8String, "insertAdaptiveImageGlyph:replacementRange:", NO, "v@:@@",
            ^(id<UITextInput> me, id glyph, UITextRange *range) {
            if (![glyph respondsToSelector:@selector(contentDescription)]) return;
            NSString *text = ((id (*)(id, SEL))objc_msgSend)(glyph, @selector(contentDescription));
            if (range && text.length) [me replaceRange:range withText:text];
        });
    }
    add("UITraitCollection", "traitCollectionWithTraits:", YES, "@@:@?", ^id(Class me, void (^mutate)(id)) {
        GPTCMutableTraits *mutable = [[[GPTCMutableTraits alloc] init] autorelease];
        if (mutate) mutate(mutable);
        return mutable.collection;
    });
    add("UITraitCollection", "traitCollectionByModifyingTraits:", NO, "@@:@?", ^id(UITraitCollection *me, void (^mutate)(id)) {
        GPTCMutableTraits *mutable = ccMutableTraits(me);
        if (mutate) mutate(mutable);
        return mutable.collection;
    });
    add("UITraitCollection", "objectForTrait:", NO, "@@:#", ^id(id me, Class key) { return ccTraitValue(me, key); });
    add("UITraitCollection", "valueForCGFloatTrait:", NO, "d@:#", ^CGFloat(id me, Class key) { return [ccTraitValue(me, key) doubleValue]; });
    add("UITraitCollection", "valueForNSIntegerTrait:", NO, "q@:#", ^NSInteger(id me, Class key) { return [ccTraitValue(me, key) integerValue]; });
    add("UITraitCollection", "traitCollectionByReplacingObject:forTrait:", NO, "@@:@#", ^id(UITraitCollection *me, id value, Class key) {
        GPTCMutableTraits *mutable = ccMutableTraits(me);
        [mutable setObject:value forTrait:key];
        return mutable.collection;
    });
    add("UITraitCollection", "changedTraitsFromTraitCollection:", NO, "@@:@", ^id(UITraitCollection *me, UITraitCollection *old) {
        NSDictionary *left = ccValues(me), *right = old ? ccValues(old) : @{};
        NSMutableSet *keys = [NSMutableSet setWithArray:left.allKeys];
        [keys addObjectsFromArray:right.allKeys];
        NSMutableSet *changes = [NSMutableSet set];
        for (NSString *name in keys) {
            Class key = NSClassFromString(name);
            if (key && ![left[name] isEqual:right[name]]) [changes addObject:key];
        }
        return [NSSet setWithSet:changes];
    });
    add("PKToolPicker", "delegate", NO, "@@:", ^id(id me) {
        return [objc_getAssociatedObject(me, @selector(delegate)) anyObject];
    });
    add("PKToolPicker", "setDelegate:", NO, "v@:@", ^(id me, id delegate) {
        objc_setAssociatedObject(me, @selector(delegate), ccWeak(delegate), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    });
    add("ASWebAuthenticationSession", "initWithURL:callback:completionHandler:", NO, "@@:@@@?", ^id(ASWebAuthenticationSession *me, NSURL *url, id cb, id done) {
        NSString *scheme = ccCallbackScheme(cb);
        // The legacy initializer cannot enforce an HTTPS host and path.
        // Never substitute an unspecified callback. MAIN +0x1e1c1bc
        // already handles a failed start. Do not also fire its completion.
        if (cb && (!scheme.length || objc_getAssociatedObject(cb, &kHost) ||
                   [scheme caseInsensitiveCompare:@"https"] == NSOrderedSame)) {
            [me release];
            return nil;
        }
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
        if (me.isVideoOrientationSupported && isfinite(a) && fmod(a, 90) == 0) me.videoOrientation = cc_orientation(fmod(a, 360));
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
    ccInstallIsolatedStores();
    add("UIScrollView", "stopScrollingAndZooming", NO, "v@:", ^(UIScrollView *me) { [me setContentOffset:me.contentOffset animated:NO]; });
    add("UIControl", "performPrimaryAction", NO, "v@:", ^(UIControl *me) {
        if (me.enabled) [me sendActionsForControlEvents:UIControlEventPrimaryActionTriggered];
    });
    add("UIViewController", "setPreferredTransition:", NO, "v@:@", ^(UIViewController *me, id transition) {
        objc_setAssociatedObject(me, @selector(preferredTransition), transition, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    });
    add("UIViewController", "preferredTransition", NO, "@@:", ^id(UIViewController *me) {
        return objc_getAssociatedObject(me, @selector(preferredTransition));
    });
    add("UITabBarController", "initWithTabs:", NO, "@@:@", ^id(UITabBarController *me, NSArray *tabs) {
        me = [me init]; if (me) ccSetTabs(me, tabs, NO); return me;
    });
    add("UITabBarController", "tabs", NO, "@@:", ^id(UITabBarController *me) { return ccTabs(me); });
    add("UITabBarController", "setTabs:", NO, "v@:@", ^(UITabBarController *me, NSArray *tabs) { ccSetTabs(me, tabs, NO); });
    add("UITabBarController", "setTabs:animated:", NO, "v@:@B", ^(UITabBarController *me, NSArray *tabs, BOOL animated) { ccSetTabs(me, tabs, animated); });
    add("UITabBarController", "selectedTab", NO, "@@:", ^id(UITabBarController *me) {
        UIViewController *selected = me.selectedViewController;
        for (CC16Tab *tab in ccTabs(me)) if (selected && !tab.hidden && tab.viewController == selected) return tab;
        return nil;
    });
    add("UITabBarController", "setSelectedTab:", NO, "v@:@", ^(UITabBarController *me, CC16Tab *tab) {
        if (!tab || [ccTabs(me) indexOfObjectIdenticalTo:tab] == NSNotFound) return;
        UIViewController *vc = tab.viewController;
        if (vc && [me.viewControllers indexOfObjectIdenticalTo:vc] != NSNotFound) me.selectedViewController = vc;
    });
    add("UITabBarController", "tabForIdentifier:", NO, "@@:@", ^id(UITabBarController *me, NSString *identifier) {
        for (CC16Tab *tab in ccTabs(me)) if ([tab.identifier isEqual:identifier]) return tab;
        return nil;
    });
    add("UITabBarController", "isTabBarHidden", NO, "B@:", ^BOOL(UITabBarController *me) { return me.tabBar.hidden; });
    add("UITabBarController", "setTabBarHidden:animated:", NO, "v@:BB", ^(UITabBarController *me, BOOL h, BOOL a) { me.tabBar.hidden = h; });
    add("PHLivePhotoView", "contentsRect", NO, "{CGRect={CGPoint=dd}{CGSize=dd}}@:", ^CGRect(id me) { NSValue *rect = objc_getAssociatedObject(me, @selector(contentsRect)); return rect ? rect.CGRectValue : CGRectMake(0, 0, 1, 1); });
    add("PHLivePhotoView", "setContentsRect:", NO, "v@:{CGRect={CGPoint=dd}{CGSize=dd}}", ^(id me, CGRect r) { objc_setAssociatedObject(me, @selector(contentsRect), [NSValue valueWithCGRect:r], OBJC_ASSOCIATION_RETAIN_NONATOMIC); });
    for (NSString *c in @[@"UITextView", @"UITextField"])
        add(c.UTF8String, "caretTransformForPosition:", NO, "{CGAffineTransform=dddddd}@:@", ^CGAffineTransform(id me, UITextPosition *p) { return CGAffineTransformIdentity; });
    add("UITextSelectionRect", "transform", NO, "{CGAffineTransform=dddddd}@:", ^CGAffineTransform(id me) { return CGAffineTransformIdentity; });
    add("UILayoutGuide", "frameInView:", NO, "{CGRect={CGPoint=dd}{CGSize=dd}}@:@", ^CGRect(UILayoutGuide *me, UIView *ref) {
        return me.owningView ? [me.owningView convertRect:me.layoutFrame toView:ref] : CGRectNull;
    });
    for (NSString *c in @[@"UIView", @"UIBarButtonItem", @"UITabBarItem"])
        add(c.UTF8String, "frameInView:", NO, "{CGRect={CGPoint=dd}{CGSize=dd}}@:@", ^CGRect(id me, UIView *ref) {
            UIView *v = [me isKindOfClass:UIView.class] ? me : [me respondsToSelector:@selector(view)] ? [me view] : nil;
            if (!v && [me isKindOfClass:UIBarButtonItem.class]) v = [(UIBarButtonItem *)me customView];
            return v ? [v convertRect:v.bounds toView:ref] : CGRectNull;
        });
    }
}
