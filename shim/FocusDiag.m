// Diagnostics of the text-input focus / keyboard path. Every wrapped method calls the original with
// the same arguments and returns its answer. The one thing this file changes: keepKeyboardDown below.
// No text content is logged: class names, flags, sizes, image names and offsets only.
// At most 420 lines per launch (plus hooks and one notice per kind).
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <TargetConditionals.h>
#include <dlfcn.h>
#include <execinfo.h>
#include <math.h>
#include <stdatomic.h>
#include <string.h>
#include <time.h>
#include "SafetyNet.h"

enum { kResponder, kKeyboard, kEditing, kDelegate, kWindow, kApp, kTap, kWrite, kKinds };
static const unsigned caps[kKinds] = { 100, 80, 40, 50, 40, 30, 20, 40 };
static const char *const kindNames[kKinds] = { "responder", "keyboard", "editing", "delegate", "window", "app", "tap", "write" };
static atomic_uint used[kKinds];
static atomic_uint sequence, becomes, resigns, keyboardShows;
static atomic_bool acted;            // a touch, a key press or the background since the start
static atomic_bool keyboardVisible;
static uint64_t started;
static double tapDelay = 1.5;       // seconds without a keyboard after a tap
static double tapGap = 3;           // seconds between two snapshots
enum { kPerInput = 3 };             // snapshots for one text view instance

static unsigned long long ms(void) {
    return (unsigned long long)((clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - started) / 1000000ull);
}

static unsigned next(void) { return atomic_fetch_add(&sequence, 1) + 1; }

static BOOL take(int kind) {
    unsigned n = atomic_fetch_add(&used[kind], 1);
    if (n < caps[kind]) return YES;
    if (n == caps[kind]) gptc_log("focus: cap kind=%s lines=%u, later ones are not logged", kindNames[kind], caps[kind]);
    return NO;
}

// Attribute a synchronous mutation to the compat action that is running.
// A subsequent main-queue block is outside this scope. No values are sampled.
static _Thread_local int changeScope;
int gptc_focus_change_scope(int phase) {
    int previous = changeScope;
    changeScope = phase;
    return previous;
}

__attribute__((visibility("default"))) void gptc_focus_write(int named, int hit) {
    if (!take(kWrite)) return;
    gptc_log("focus: #%u t=%llu write=%s source=%s readers=%d", next(), ms(),
             named ? "chatFieldIsFocused" : "composerBoolUnknown",
             changeScope == 2 ? "onChange" : changeScope == 1 ? "initial" : "other", hit);
}

static const char *className(id object) {
    return object ? class_getName(object_getClass(object)) : "nil";
}

static BOOL isInput(id object) {
    return [object isKindOfClass:UITextView.class] || [object isKindOfClass:UITextField.class];
}

static id delegateOf(id input) {
    return isInput(input) ? [(UITextView *)input delegate] : nil;
}

static long appState(void) {
    return NSThread.isMainThread ? (long)UIApplication.sharedApplication.applicationState : -1;
}

// win: in a window; key: that window is key; first: is first responder; edit: isEditable (text view)
// or isEnabled (text field); ui: isUserInteractionEnabled; alpha: alpha > 0.
// Do not access even textStorage: it can change the text system used by a UITextView.
static void describe(UIView *view, char *out, size_t size) {
    if (![view isKindOfClass:UIView.class]) { snprintf(out, size, "win=-1"); return; }
    UIWindow *window = view.window;
    CGSize s = view.bounds.size;
    int edit = [view isKindOfClass:UITextView.class] ? ((UITextView *)view).isEditable :
               [view isKindOfClass:UIControl.class] ? ((UIControl *)view).isEnabled : -1;
    snprintf(out, size, "win=%d key=%d first=%d edit=%d ui=%d hidden=%d alpha=%d size=%.0fx%.0f",
             window != nil, window.isKeyWindow, view.isFirstResponder, edit, view.isUserInteractionEnabled,
             view.isHidden, view.alpha > 0, s.width, s.height);
}

typedef BOOL (*Answer0)(id, SEL);
typedef BOOL (*Answer1)(id, SEL, id);
typedef void (*Call1)(id, SEL, id);

static BOOL answersBool(Method m, unsigned args) {
    if (!m || method_getNumberOfArguments(m) != 2 + args) return NO;
    char type[16];
    method_getReturnType(m, type, sizeof type);
    if (*type != 'B' && *type != 'c') return NO;
    if (args) {
        method_getArgumentType(m, 2, type, sizeof type);
        if (*type != '@') return NO;
    }
    return YES;
}

// Wrap one existing Method once. The key is the Method, so a class and its subclasses share a wrapper.
static BOOL once(Method m, IMP (^replacement)(IMP)) {
    static NSMutableSet *installed;
    static dispatch_once_t token;
    dispatch_once(&token, ^{ installed = [NSMutableSet new]; });
    @synchronized(installed) {
        NSValue *key = [NSValue valueWithPointer:m];
        if (![installed containsObject:key]) {
            IMP hook = replacement(method_getImplementation(m));
            if (!hook) return NO;
            method_setImplementation(m, hook);
            [installed addObject:key];
        }
    }
    return YES;
}

// (4) The delegate's own answer to "should begin editing", for the class that is the delegate at the
// time the input is asked to become first responder. An absent method stays absent.
static void observeDelegate(id input) {
    if (atomic_load(&used[kDelegate]) >= caps[kDelegate]) return;
    id delegate = delegateOf(input);
    if (!delegate) return;
    const char *name = className(delegate);
    if (!strstr(name, "CodexRemoteComposerTextView")) {
#if TARGET_OS_SIMULATOR
        if (!strstr(name, "CFComposerTextView") && strcmp(name, "CCFocusTestDelegate")) return;
#else
        return;
#endif
    }
    SEL sel = [input isKindOfClass:UITextView.class] ? @selector(textViewShouldBeginEditing:)
                                                      : @selector(textFieldShouldBeginEditing:);
    Method m = class_getInstanceMethod(object_getClass(delegate), sel);
    if (!answersBool(m, 1)) return;
    once(m, ^IMP(IMP old) {
        return imp_implementationWithBlock(^BOOL(id receiver, id asked) {
            BOOL answer = ((Answer1)old)(receiver, sel, asked);
            if (take(kDelegate))
                gptc_log("focus: #%u t=%llu shouldBegin dlg=%.80s input=%.80s answer=%d",
                         next(), ms(), className(receiver), className(asked), answer);
            return answer;
        });
    });
}

// Who asked for focus: image names and offsets of the first callers outside UIKit and this library.
// Together with `acted` it tells the app's own focus request from a tap.
static void callers(char *out, size_t size) {
    void *frames[48];
    int count = backtrace(frames, 48), used_ = 0;
    size_t at = 0;
    *out = 0;
    for (int i = 2; i < count && used_ < 6; i++) {
        Dl_info info;
        if (!dladdr(frames[i], &info) || !info.dli_fname) continue;
        const char *image = strrchr(info.dli_fname, '/');
        image = image ? image + 1 : info.dli_fname;
        if (!strncmp(image, "UIKit", 5) || !strncmp(image, "libGPTCompat16", 14) || !strncmp(image, "libdispatch", 11) ||
            !strncmp(image, "CoreFoundation", 14)) continue;
        int n = snprintf(out + at, size - at, "%s%.20s+0x%lx", used_ ? "," : "", image,
                         (unsigned long)((uintptr_t)frames[i] - (uintptr_t)info.dli_fbase));
        if (n < 0 || (size_t)n >= size - at) { out[at] = 0; return; }
        at += (size_t)n;
        used_++;
    }
}

// Starting the app must not raise the keyboard by itself (owner request). The known requests are off in the app
// (code_CGF.tsv); this covers any other: in the first seconds of the process, before the first touch or key, the
// composer gives the focus back, the way a user dismisses the keyboard, so the app's own state follows. Refusing the
// focus instead would leave that state wrong and cost the first tap. The Codex composer is the same class, and coming
// back from the background is a way to get its keyboard, so a return to the foreground never opens this again.
// Twice at most, so it cannot fight an app that insists or an assistive technology that acts without touches.
enum { kHeld = 2 };
static unsigned held;
static unsigned long long entryUntil = 20000;                  // ms after the start
static BOOL entering(void) { return !atomic_load(&acted) && ms() < entryUntil; }
static void keepKeyboardDown(UIView *input) {
    if (!entering() || held >= kHeld || !strstr(className(input), "MessageInputUITextView")) return;
    if (UIAccessibilityIsVoiceOverRunning() || UIAccessibilityIsSwitchControlRunning()) return;
    unsigned n = ++held;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!entering() || !input.isFirstResponder) return;
        BOOL result = [input resignFirstResponder];
        gptc_log("focus: t=%llu entry keyboard kept down %u/%u ret=%d", ms(), n, kHeld, result);
    });
}

// (1) becomeFirstResponder of UITextView, UITextField and subclasses calling super, and resignFirstResponder
// of one that is first responder. was: first responder before the call; the other flags are read after it.
// The number is taken before the original runs, so nested calls made by UIKit carry later numbers.
static BOOL observeResponder(Class cls, BOOL become) {
    SEL sel = become ? @selector(becomeFirstResponder) : @selector(resignFirstResponder);
    Method m = cls ? class_getInstanceMethod(cls, sel) : NULL;
    if (!answersBool(m, 0)) return NO;
    IMP old = method_getImplementation(m);
    IMP hook = imp_implementationWithBlock(^BOOL(UIView *input) {
        if (!NSThread.isMainThread) return ((Answer0)old)(input, sel);
        // UIKit resigns text inputs that hold no focus all the time (twice while a text view is
        // created): such a call goes straight to the original, uncounted.
        BOOL was = input.isFirstResponder;
        if (!become && !was) return ((Answer0)old)(input, sel);
        unsigned n = next();
        atomic_fetch_add(become ? &becomes : &resigns, 1);
        if (become) observeDelegate(input);
        BOOL result = ((Answer0)old)(input, sel);
        if (take(kResponder)) {
            char flags[200];
            describe(input, flags, sizeof flags);
            gptc_log("focus: #%u t=%llu %s cls=%.80s ret=%d was=%d %s kb=%d app=%ld dlg=%.80s",
                     n, ms(), become ? "become" : "resign", className(input), result, was, flags,
                     atomic_load(&keyboardVisible), appState(), className(delegateOf(input)));
            static unsigned traced;
            if (become && !was && traced < 20) {
                traced++;
                char from[240];
                callers(from, sizeof from);
                gptc_log("focus: #%u acted=%d from=%s", n, atomic_load(&acted), from);
            }
        }
        if (become && result && !was) keepKeyboardDown(input);
        return result;
    });
    // An inherited implementation gets an override on this class only; UIResponder itself stays untouched.
    if (m == class_getInstanceMethod(class_getSuperclass(cls), sel))
        return class_addMethod(cls, sel, hook, method_getTypeEncoding(m));
    method_setImplementation(m, hook);
    return YES;
}

// (2) (3) (5) (6) Notifications only: no method of UIWindow, UIScene or the keyboard is wrapped.
enum { fShow = 1, fHide = 2, fLeft = 3 };
typedef struct { NSNotificationName const *name; const char *label; int kind, effect; } Note;
static const Note notes[] = {
    // A request alone is not confirmation. Keep a pending snapshot until didShow.
    { &UIKeyboardWillShowNotification, "keyboard willShow", kKeyboard, 0 },
    { &UIKeyboardDidShowNotification, "keyboard didShow", kKeyboard, fShow },
    { &UIKeyboardWillHideNotification, "keyboard willHide", kKeyboard, fHide },
    { &UIKeyboardDidHideNotification, "keyboard didHide", kKeyboard, fHide },
    { &UITextViewTextDidBeginEditingNotification, "editing begin", kEditing, 0 },
    { &UITextViewTextDidEndEditingNotification, "editing end", kEditing, 0 },
    { &UITextFieldTextDidBeginEditingNotification, "editing begin", kEditing, 0 },
    { &UITextFieldTextDidEndEditingNotification, "editing end", kEditing, 0 },
    { &UIWindowDidBecomeKeyNotification, "window didBecomeKey", kWindow, 0 },
    { &UIWindowDidResignKeyNotification, "window didResignKey", kWindow, 0 },
    { &UIApplicationWillResignActiveNotification, "app willResignActive", kApp, 0 },
    { &UIApplicationDidBecomeActiveNotification, "app didBecomeActive", kApp, 0 },
    { &UIApplicationDidEnterBackgroundNotification, "app didEnterBackground", kApp, fLeft },
    { &UIApplicationWillEnterForegroundNotification, "app willEnterForeground", kApp, 0 },
    { &UISceneWillDeactivateNotification, "scene willDeactivate", kApp, 0 },
    { &UISceneDidActivateNotification, "scene didActivate", kApp, 0 },
    { &UISceneDidEnterBackgroundNotification, "scene didEnterBackground", kApp, 0 },
    { &UISceneWillEnterForegroundNotification, "scene willEnterForeground", kApp, 0 },
};
enum { kNotes = sizeof(notes) / sizeof(*notes) };

static void noted(unsigned index, NSNotification *n) {
    const Note *note = &notes[index];
    if (note->effect == fShow) {
        atomic_fetch_add(&keyboardShows, 1);
        atomic_store(&keyboardVisible, true);
    } else if (note->effect == fHide) {
        atomic_store(&keyboardVisible, false);
    } else if (note->effect == fLeft) {
        atomic_store(&acted, true);                            // the entry rule is for the start only
    }
    if (!take(note->kind)) return;
    id object = n.object;
    if (note->kind == kKeyboard) {
        NSValue *value = n.userInfo[UIKeyboardFrameEndUserInfoKey];
        NSNumber *local = n.userInfo[UIKeyboardIsLocalUserInfoKey];
        if ([value isKindOfClass:NSValue.class]) {
            CGRect r = value.CGRectValue;
            gptc_log("focus: #%u t=%llu %s end=%.0f,%.0f %.0fx%.0f local=%d", next(), ms(), note->label,
                     r.origin.x, r.origin.y, r.size.width, r.size.height,
                     [local isKindOfClass:NSNumber.class] ? local.boolValue : -1);
        } else {
            gptc_log("focus: #%u t=%llu %s end=none", next(), ms(), note->label);
        }
    } else if (note->kind == kEditing) {
        char flags[200];
        describe(object, flags, sizeof flags);
        gptc_log("focus: #%u t=%llu %s cls=%.80s %s", next(), ms(), note->label, className(object), flags);
    } else if (note->kind == kWindow) {
        UIWindow *w = [object isKindOfClass:UIWindow.class] ? object : nil;
        gptc_log("focus: #%u t=%llu %s cls=%.80s level=%.0f hidden=%d scene=%ld", next(), ms(), note->label,
                 className(object), w ? w.windowLevel : -1, w ? w.isHidden : -1,
                 w.windowScene ? (long)w.windowScene.activationState : -2);
    } else if ([object isKindOfClass:UIScene.class]) {
        gptc_log("focus: #%u t=%llu %s cls=%.80s state=%ld app=%ld", next(), ms(), note->label,
                 className(object), (long)[(UIScene *)object activationState], appState());
    } else {
        gptc_log("focus: #%u t=%llu %s app=%ld", next(), ms(), note->label, appState());
    }
}

// (7) One snapshot when a tap is followed by no keyboard while a "MessageInput" text view is on screen.
static UITextView *findInput(UIView *view, unsigned *budget, UITextView **fallback) {
    if (!*budget) return nil;
    --*budget;
    if ([view isKindOfClass:UITextView.class]) {
        // Both composers can be mounted during a transition. Prefer Codex.
        if (strstr(className(delegateOf(view)), "CodexRemoteComposerTextView")) return (UITextView *)view;
        for (Class c = object_getClass(view); c && c != UITextView.class; c = class_getSuperclass(c))
            if (!*fallback && strstr(class_getName(c), "MessageInput")) *fallback = (UITextView *)view;
        return nil;
    }
    for (UIView *child in view.subviews) {
        if (!*budget) break;
        UITextView *found = findInput(child, budget, fallback);
        if (found) return found;
    }
    return nil;
}

static void snapshot(unsigned becameBefore, unsigned resignedBefore, unsigned writesBefore, const char *hit) {
    static id lastInput;            // weak
    static unsigned lastInputCount;
    static unsigned long long lastTime;
    unsigned long long now = ms();
    if (lastTime && now - lastTime < tapGap * 1000) return;
    lastTime = now;                 // also throttle searches that found nothing
    UIWindow *key = nil;
    UITextView *input = nil, *fallback = nil;
    unsigned long windows = 0;
    unsigned budget = 6000;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *w in ((UIWindowScene *)scene).windows) {
            windows++;
            if (w.isKeyWindow) key = w;
        }
    }
    if (key) input = findInput(key, &budget, &fallback);
    if (!input) {
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (![scene isKindOfClass:UIWindowScene.class]) continue;
            for (UIWindow *w in ((UIWindowScene *)scene).windows)
                if (!input && w != key && !w.hidden) input = findInput(w, &budget, &fallback);
        }
    }
    if (!input) input = fallback;
    if (!input) return;
    if (objc_loadWeak(&lastInput) == input) {
        if (lastInputCount >= kPerInput) return;
        lastInputCount++;
    } else {
        objc_storeWeak(&lastInput, input);
        lastInputCount = 1;
    }
    if (!take(kTap)) return;
    BOOL hiddenAbove = NO, clearAbove = NO, disabledAbove = NO;
    for (UIView *p = input.superview; p; p = p.superview) {
        hiddenAbove |= p.isHidden;
        clearAbove |= p.alpha <= 0;
        disabledAbove |= !p.isUserInteractionEnabled;
    }
    char flags[200];
    describe(input, flags, sizeof flags);
    UIWindow *own = input.window;
    CGPoint origin = [input convertPoint:CGPointZero toView:nil];
    gptc_log("focus: tap-no-keyboard n=%u #%u t=%llu state=%s input=%.80s %s above=hidden%d,clear%d,disabled%d "
             "at=%.0f,%.0f keyWindow=%.80s inputWindow=%.80s level=%.0f windows=%lu become=+%u resign=+%u "
             "app=%ld dlg=%.80s hit=%s writes=+%u",
             atomic_load(&used[kTap]), next(), ms(),
             input.isFirstResponder ? "first-responder-no-keyboard" : "not-first-responder",
             className(input), flags,
             hiddenAbove, clearAbove, disabledAbove, origin.x, origin.y,
             className(key), className(own), own ? own.windowLevel : -1, windows,
             atomic_load(&becomes) - becameBefore, atomic_load(&resigns) - resignedBefore,
             appState(), className(delegateOf(input)), hit, atomic_load(&used[kWrite]) - writesBefore);
}

// Cost per event: a type check and, for touch events, three getters. A touch that goes up within
// 20 pt of where it went down counts as a tap. Nothing is retained, no allocation before a tap.
static void observeEvent(UIEvent *event) {
    static CGPoint downAt;
    static BOOL down, pending;
    static unsigned downB, downR, downW;
    static const char *downHit;
    if (event.type == UIEventTypeTouches || event.type == UIEventTypePresses) atomic_store(&acted, true);
    if (event.type != UIEventTypeTouches) return;
    if (atomic_load(&used[kTap]) >= caps[kTap]) return;
    NSSet *touches = event.allTouches;
    if (touches.count != 1) { down = NO; return; }
    UITouch *touch = touches.anyObject;
    UITouchPhase phase = touch.phase;
    if (phase == UITouchPhaseBegan) {
        downAt = [touch locationInView:nil];
        down = YES;
        // Include changes dispatched synchronously on touch-down. Keep a
        // fixed category, never the coordinates, target instance or label.
        downB = atomic_load(&becomes);
        downR = atomic_load(&resigns);
        downW = atomic_load(&used[kWrite]);
        UIView *target = [touch respondsToSelector:@selector(view)] ? touch.view : nil;
        downHit = !target ? "unknown" : isInput(target) ? "input" :
                  [target isKindOfClass:UIControl.class] ? "control" :
                  strstr(className(target), "Hosting") ? "host" : "other";
        return;
    }
    if (phase == UITouchPhaseMoved || phase == UITouchPhaseStationary) return;
    BOOL wasDown = down;
    down = NO;
    if (phase != UITouchPhaseEnded || !wasDown) return;
    CGPoint at = [touch locationInView:nil];
    if (hypot(at.x - downAt.x, at.y - downAt.y) > 20) return;
    if (pending || atomic_load(&keyboardVisible)) return;
    pending = YES;
    unsigned shows = atomic_load(&keyboardShows), b = downB, r = downR, w = downW;
    const char *hit = downHit;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(tapDelay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        pending = NO;
        if (atomic_load(&keyboardShows) != shows || atomic_load(&keyboardVisible)) return;
        snapshot(b, r, w, hit);
    });
}

static BOOL observeEvents(Class cls) {
    SEL sel = @selector(sendEvent:);
    Method m = cls ? class_getInstanceMethod(cls, sel) : NULL;
    if (!m || method_getNumberOfArguments(m) != 3) return NO;
    char type[16];
    method_getReturnType(m, type, sizeof type);
    if (*type != 'v') return NO;
    method_getArgumentType(m, 2, type, sizeof type);
    if (*type != '@') return NO;
    return once(m, ^IMP(IMP old) {
        return imp_implementationWithBlock(^(id app, UIEvent *event) {
            observeEvent(event);
            ((Call1)old)(app, sel, event);
        });
    });
}

__attribute__((constructor)) static void ccFocusStart(void) {
    @autoreleasepool {
#if TARGET_OS_SIMULATOR
        if (getenv("CC_SURVEY") && atoi(getenv("CC_SURVEY"))) return;
#endif
        started = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
        Class view = objc_getClass("UITextView"), field = objc_getClass("UITextField");
        BOOL vb = observeResponder(view, YES), vr = observeResponder(view, NO);
        BOOL fb = observeResponder(field, YES), fr = observeResponder(field, NO);
        BOOL events = observeEvents(objc_getClass("UIApplication"));
        gptc_log("focus: hooks textView=%d/%d textField=%d/%d sendEvent=%d", vb, vr, fb, fr, events);
        for (unsigned i = 0; i < kNotes; i++) {
            [NSNotificationCenter.defaultCenter addObserverForName:*notes[i].name object:nil queue:nil
                                                        usingBlock:^(NSNotification *n) { noted(i, n); }];
        }
    }
}

#if TARGET_OS_SIMULATOR
BOOL gptc_test_focus_events(Class cls) { return observeEvents(cls); }

// The entry rule as after a start (0), after a touch (1) and when its time is over (2).
void gptc_test_focus_entry(int state) {
    held = 0;
    entryUntil = state == 2 ? 0 : ms() + 20000;
    atomic_store(&acted, state == 1);
}
BOOL gptc_test_focus_acted(void) { return atomic_load(&acted); }

void gptc_test_focus_tune(double delay, double gap) { tapDelay = delay; tapGap = gap; }

// The handler of a registered notification, without posting it to other observers.
BOOL gptc_test_focus_note(NSNotification *n) {
    for (unsigned i = 0; i < kNotes; i++)
        if ([n.name isEqualToString:*notes[i].name]) { noted(i, n); return YES; }
    return NO;
}

unsigned gptc_test_focus_used(const char *kind) {
    for (int i = 0; i < kKinds; i++)
        if (!strcmp(kind, kindNames[i])) return atomic_load(&used[i]);
    return 0;
}
#endif
