// The markdown UIView draws TextKit 2 fragments directly.
// Scope work to those draws. A normal UITextView (including an editor) must
// neither be inspected nor have its layout invalidated by this code.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <pthread.h>
#import "SafetyNet.h"

typedef struct {
    unsigned sets, removes, clear, partial, opaque;
} CCInkChanges;

@interface CCMarkdownStats : NSObject {
@public
    unsigned serial, layouts, draws, fragments, lines, paints;
    CGRect extent, dirty;
    CGFloat containerWidth;
    CCInkChanges changes;
    CGFloat maxLine;
    unsigned writesAtDraw;
    const char *last;
    BOOL watching;
    NSHashTable *owner;
    CFTimeInterval lastSample;
}
@end
@implementation CCMarkdownStats
- (void)dealloc { [owner release]; [super dealloc]; }
@end

static char ccViewKey, ccManagerKey;
static unsigned ccSerial, ccSamples, ccWatches, ccStaticSamples, ccDrawBudget = 12000;
static unsigned ccWriteBudget = 60000;
static CCMarkdownStats *ccDrawing; // main thread only, restored across nested drawing

static CCMarkdownStats *ccStats(UIView *view) {
    CCMarkdownStats *s = objc_getAssociatedObject(view, &ccViewKey);
    if (!s) {
        s = [[[CCMarkdownStats alloc] init] autorelease];
        s->serial = ++ccSerial;
        s->owner = [[NSHashTable weakObjectsHashTable] retain];
        [s->owner addObject:view];
        objc_setAssociatedObject(view, &ccViewKey, s, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return s;
}

// Only natural layout/draw activity. No text, range offsets, attribute values,
// accessibility data, object addresses, screenshots or forced layout here.
static void ccSample(UIView *view, CCMarkdownStats *s, const char *event) {
    if (ccSamples >= 240) return;
    // Reserve capacity for streaming after static history is mounted.
    if (!s->changes.sets && !s->changes.removes && ccStaticSamples++ >= 72) return;
    ccSamples++;
    s->lastSample = CACurrentMediaTime();
    CGRect b = view.bounds, visible = b;
    CGFloat alpha = 1, presented = 1;
    BOOL cellHost = NO, inCell = NO;
    BOOL hidden = NO, mask = NO;
    UIView *p = view;
    for (int i = 0; p && i < 32; i++, p = p.superview) {
        hidden |= p.hidden;
        CALayer *layer = p.layer;
        alpha *= layer.opacity;
        presented *= (layer.presentationLayer ?: layer).opacity;
        const char *name = object_getClassName(p);
        cellHost |= strncmp(name, "_TtGC7SwiftUI", 13) == 0 && strstr(name, "20UIHostingContentView") != NULL;
        inCell |= [p isKindOfClass:UICollectionViewCell.class];
        mask |= p.layer.mask != nil;
        if (p.clipsToBounds || p == view.window) {
            visible = CGRectIntersection(visible, [view convertRect:p.bounds fromView:p]);
        }
    }
    CGRect ink = s->extent;
    CCInkChanges c = s->changes;
    gptc_log("text: v=%u %s layout=%u draw=%u win=%d box=%.1fx%.1f parent=%.1f visible=%.1fx%.1f "
             "alpha=%.2f pres=%.2f cellHost=%d inCell=%d hidden=%d mask=%d dirty=%.1f,%.1f,%.1fx%.1f width=%.1f frag=%u lines=%u "
             "paint=%u extent=%.1f,%.1f,%.1fx%.1f set=%u clear=%u mid=%u full=%u remove=%u last=%s pending=%u lineW=%.1f",
             s->serial, event, s->layouts, s->draws, !!view.window, b.size.width, b.size.height,
             view.superview.bounds.size.width, visible.size.width, visible.size.height,
             alpha, presented, cellHost, inCell, hidden, mask, s->dirty.origin.x, s->dirty.origin.y, s->dirty.size.width, s->dirty.size.height,
             s->containerWidth, s->fragments, s->lines, s->paints,
             ink.origin.x, ink.origin.y, ink.size.width, ink.size.height,
             c.sets, c.clear, c.partial, c.opaque, c.removes, s->last ?: "-", c.sets + c.removes - s->writesAtDraw, s->maxLine);
    if (ccSamples == 240) gptc_log("text: sample limit 240");
}

static void ccWatch(CCMarkdownStats *s) {
    if (s->watching || ccWatches >= 100 || (!s->changes.sets && ccWatches >= 24) || ccSamples >= 240) return;
    if (++ccWatches == 100) gptc_log("text: delayed sample limit 100");
    s->watching = YES;
    NSHashTable *owner = s->owner;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1200 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        UIView *live = owner.anyObject;
        if (!live) return;
        CCMarkdownStats *sample = ccStats(live);
        sample->watching = NO;
        ccSample(live, sample, "later");
    });
}

typedef void (*CCMarkdownDraw)(UIView *, SEL, CGRect);
typedef void (*CCMarkdownLayout)(UIView *, SEL);
static CCMarkdownDraw ccOldDraw;
static CCMarkdownLayout ccOldLayout;

static void ccLayout(UIView *view, SEL sel) {
    ccOldLayout(view, sel);
    if (!pthread_main_np() || ccSamples >= 240) return;
    CCMarkdownStats *s = ccStats(view);
    if (++s->layouts == 1) ccSample(view, s, "layout");
    ccWatch(s);
}

static void ccDraw(UIView *view, SEL sel, CGRect rect) {
    if (!pthread_main_np() || ccSamples >= 240 || !ccDrawBudget) { ccOldDraw(view, sel, rect); return; }
    CCMarkdownStats *s = ccStats(view), *previous = ccDrawing;
    if (--ccDrawBudget == 0) gptc_log("text: draw limit 12000");
    s->dirty = rect;
    s->draws++;
    s->fragments = s->lines = s->paints = 0;
    s->extent = CGRectZero;
    s->maxLine = s->containerWidth = 0;
    ccDrawing = s;
    @try { ccOldDraw(view, sel, rect); }
    @finally { ccDrawing = previous; }
    s->writesAtDraw = s->changes.sets + s->changes.removes;
    if (ccSamples < 240) {
        if (s->draws == 1 || CACurrentMediaTime() - s->lastSample >= 0.75)
            ccSample(view, s, "draw");
        ccWatch(s);
    }
}

// The manager can be updated by a display link in between draws. Only
// managers encountered inside the markdown view's drawRect: are tagged.
static CCMarkdownStats *ccInkOwner(NSTextLayoutManager *lm) {
    if (!pthread_main_np() || ccSamples >= 240 || !ccWriteBudget) return nil;
    return ccDrawing ?: objc_getAssociatedObject(lm, &ccManagerKey);
}

static void ccChanged(CCMarkdownStats *s, id foreground) {
    if (--ccWriteBudget == 0) gptc_log("text: foreground limit 60000");
    if (!foreground) {
        ++s->changes.removes;
        s->last = "remove";
    } else {
        ++s->changes.sets;
        s->last = "set";
        if ([foreground isKindOfClass:UIColor.class]) {
            CGFloat a = CGColorGetAlpha([(UIColor *)foreground CGColor]);
            if (a <= .01) { ++s->changes.clear; s->last = "clear"; }
            else if (a >= .99) { ++s->changes.opaque; s->last = "full"; }
            else { ++s->changes.partial; s->last = "mid"; }
        }
    }
    // Catch a late display-link change even if it never caused another draw.
    ccWatch(s);
}

typedef void (*CCSetInk)(NSTextLayoutManager *, SEL, NSDictionary *, NSTextRange *);
typedef void (*CCRemoveInk)(NSTextLayoutManager *, SEL, NSString *, NSTextRange *);
static CCSetInk ccOldSet;
static CCRemoveInk ccOldRemove;

static void ccSetInk(NSTextLayoutManager *lm, SEL sel, NSDictionary *attributes, NSTextRange *span) {
    ccOldSet(lm, sel, attributes, span);
    CCMarkdownStats *s = ccInkOwner(lm);
    if (!s) return;
    id foreground = attributes[NSForegroundColorAttributeName];
    if (foreground) ccChanged(s, foreground);
}

static void ccRemoveInk(NSTextLayoutManager *lm, SEL sel, NSString *key, NSTextRange *span) {
    ccOldRemove(lm, sel, key, span);
    CCMarkdownStats *s = ccInkOwner(lm);
    if (s && [key isEqualToString:NSForegroundColorAttributeName]) ccChanged(s, nil);
}

typedef BOOL (^CCFragmentBlock)(NSTextLayoutFragment *);
typedef id (*CCEnumerateInk)(NSTextLayoutManager *, SEL, id, NSUInteger, CCFragmentBlock);
typedef void (*CCPaintInk)(NSTextLayoutFragment *, SEL, CGPoint, CGContextRef);
static CCEnumerateInk ccOldEnumerate;
static CCPaintInk ccOldPaint;

static id ccEnumerateInk(NSTextLayoutManager *lm, SEL sel, id start, NSUInteger options, CCFragmentBlock body) {
    if (!pthread_main_np() || !ccDrawing || !body) return ccOldEnumerate(lm, sel, start, options, body);
    CCMarkdownStats *s = ccDrawing;
    if (objc_getAssociatedObject(lm, &ccManagerKey) != s)
        objc_setAssociatedObject(lm, &ccManagerKey, s, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    s->containerWidth = lm.textContainer.size.width;
    return ccOldEnumerate(lm, sel, start, options, ^BOOL(NSTextLayoutFragment *fragment) {
        CGRect box = fragment.layoutFragmentFrame;
        s->extent = s->fragments ? CGRectUnion(s->extent, box) : box;
        ++s->fragments;
        return body(fragment);
    });
}

static void ccPaintInk(NSTextLayoutFragment *fragment, SEL sel, CGPoint at, CGContextRef context) {
    ccOldPaint(fragment, sel, at, context);
    if (!pthread_main_np() || !ccDrawing) return;
    CCMarkdownStats *s = ccDrawing;
    if (++s->paints > 128) return;
    // Inspect only fragments the app has just drawn. Leave all deferred
    // layout and viewport rejection to the unmodified TextKit call.
    NSArray<NSTextLineFragment *> *lines = fragment.textLineFragments;
    for (NSUInteger i = 0; s->lines + i < 128 && i < lines.count; i++)
        s->maxLine = MAX(s->maxLine, lines[i].typographicBounds.size.width);
    s->lines += (unsigned)lines.count;
}

static Method ccOwnMethod(Class cls, SEL sel, unsigned nargs) {
    Method method = class_getInstanceMethod(cls, sel);
    return method && method != class_getInstanceMethod(class_getSuperclass(cls), sel) &&
           method_getNumberOfArguments(method) == nargs ? method : NULL;
}

static void ccInstallMarkdown(void) {
    if (@available(iOS 17, *)) return;
    Class view = objc_lookUpClass("_TtC13OAIMarkdownUI21MarkdownTextBlockView");
#if TARGET_OS_SIMULATOR
    if (!view && getenv("CC_TEST_HOST")) {
        const char *test = getenv("CC_SELFTEST");
        if (!test || !strstr(test, "reply")) return;
        view = objc_lookUpClass("CCReplyBlockView");
    }
#endif
    Class lm = NSTextLayoutManager.class;
    if (![view isSubclassOfClass:UIView.class]) { gptc_log("text: hooks=0 view=0"); return; }
    Method draw = ccOwnMethod(view, @selector(drawRect:), 3);
    Method layout = class_getInstanceMethod(view, @selector(layoutSubviews));
    Method set = ccOwnMethod(lm, @selector(setRenderingAttributes:forTextRange:), 4);
    Method remove = ccOwnMethod(lm, @selector(removeRenderingAttribute:forTextRange:), 4);
    Method enumerate = ccOwnMethod(lm, @selector(enumerateTextLayoutFragmentsFromLocation:options:usingBlock:), 5);
    Method paint = ccOwnMethod(NSTextLayoutFragment.class, @selector(drawAtPoint:inContext:), 4);
    BOOL ready = draw && layout && set && remove && enumerate && paint;
    gptc_log("text: hooks=%d draw=%d layout=%d set=%d remove=%d enum=%d paint=%d",
             ready, !!draw, !!layout, !!set, !!remove, !!enumerate, !!paint);
    if (!ready) return;
    ccOldLayout = (CCMarkdownLayout)method_getImplementation(layout);
    if (!class_addMethod(view, @selector(layoutSubviews), (IMP)ccLayout, method_getTypeEncoding(layout)))
        method_setImplementation(class_getInstanceMethod(view, @selector(layoutSubviews)), (IMP)ccLayout);
    ccOldSet = (CCSetInk)method_getImplementation(set);
    method_setImplementation(set, (IMP)ccSetInk);
    ccOldRemove = (CCRemoveInk)method_getImplementation(remove);
    method_setImplementation(remove, (IMP)ccRemoveInk);
    ccOldEnumerate = (CCEnumerateInk)method_getImplementation(enumerate);
    method_setImplementation(enumerate, (IMP)ccEnumerateInk);
    ccOldPaint = (CCPaintInk)method_getImplementation(paint);
    method_setImplementation(paint, (IMP)ccPaintInk);
    ccOldDraw = (CCMarkdownDraw)method_getImplementation(draw);
    method_setImplementation(draw, (IMP)ccDraw);
}

__attribute__((constructor)) static void ccMarkdownStart(void) {
    @autoreleasepool {
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidFinishLaunchingNotification
                                                       object:nil queue:nil usingBlock:^(NSNotification *n) {
            static dispatch_once_t once;
            dispatch_once(&once, ^{ ccInstallMarkdown(); });
        }];
    }
}
