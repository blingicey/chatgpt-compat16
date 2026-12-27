#import <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <dlfcn.h>

// Fixture objects for shim/FocusDiag.m. The text views are real and live in the fixture's key window;
// the application, event and touch are stand-ins, so no real event is synthesized.
static NSString *const kTyped = @"fixture-typed-text-must-stay-private";

@interface CCFocusTestMessageInputTextView : UITextView @end
@implementation CCFocusTestMessageInputTextView @end

@interface CCFocusTestWindow : UIWindow @end
@implementation CCFocusTestWindow @end

@interface CCFocusTestDelegate : NSObject <UITextViewDelegate, UITextFieldDelegate>
@property(nonatomic) BOOL answer;
@property(nonatomic) int asked, wrong;
@property(nonatomic, assign) id expected;
@end
@implementation CCFocusTestDelegate
- (BOOL)textViewShouldBeginEditing:(UITextView *)view {
    _asked++;
    if (view != _expected || _cmd != @selector(textViewShouldBeginEditing:)) _wrong++;
    return _answer;
}
- (BOOL)textFieldShouldBeginEditing:(UITextField *)field {
    _asked++;
    if (field != _expected) _wrong++;
    return _answer;
}
@end

@interface CCFocusTestTouch : NSObject
@property(nonatomic) UITouchPhase phase;
@property(nonatomic) CGPoint point;
@end
@implementation CCFocusTestTouch
- (CGPoint)locationInView:(UIView *)view { return _point; }
@end

@interface CCFocusTestEvent : NSObject
@property(nonatomic) UIEventType type;
@property(nonatomic, retain) NSSet *allTouches;
@end
@implementation CCFocusTestEvent
- (void)dealloc { [_allTouches release]; [super dealloc]; }
@end

@interface CCFocusTestApp : NSObject
@property(nonatomic) int sent, wrong;
@property(nonatomic, assign) id expected;
@end
@implementation CCFocusTestApp
- (void)sendEvent:(id)event {
    _sent++;
    if (event != _expected || _cmd != @selector(sendEvent:)) _wrong++;
}
@end

static NSMutableString *gReport;
static int gPass, gFail, gEvents;
static UIWindow *gKey;
static CCFocusTestMessageInputTextView *gView;
static CCFocusTestDelegate *gDelegate;
static CCFocusTestApp *gApp;
static NSMutableArray *gFresh;

static void expect(BOOL ok, NSString *name, NSString *detail) {
    ok ? gPass++ : gFail++;
    [gReport appendFormat:@"%@ focusdiag.%@%@%@\n", ok ? @"PASS" : @"FAIL", name, detail.length ? @" " : @"", detail ?: @""];
}

static NSString *readLog(void) {
    NSString *f = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/GPTCompat16.log"];
    return [NSString stringWithContentsOfFile:f encoding:NSUTF8StringEncoding error:NULL] ?: @"";
}

static NSUInteger count(NSString *text, NSString *needle) {
    return [text componentsSeparatedByString:needle].count - 1;
}

static NSString *lineWith(NSString *text, NSString *needle) {
    for (NSString *line in [text componentsSeparatedByString:@"\n"])
        if ([line containsString:needle]) {
            NSRange r = [line rangeOfString:@"focus: "];
            return r.length ? [line substringFromIndex:r.location] : line;
        }
    return @"";
}

static NSString *since(NSUInteger mark) {
    NSString *log = readLog();
    return log.length >= mark ? [log substringFromIndex:mark] : @"";
}

static void sendTouch(UITouchPhase phase, CGPoint point) {
    CCFocusTestTouch *touch = [CCFocusTestTouch new];
    touch.phase = phase;
    touch.point = point;
    CCFocusTestEvent *event = [CCFocusTestEvent new];
    event.type = UIEventTypeTouches;
    event.allTouches = [NSSet setWithObject:touch];
    gApp.expected = event;
    [gApp sendEvent:event];
    gEvents++;
    [event release];
    [touch release];
}

static void tap(CGPoint down, CGPoint up) {
    sendTouch(UITouchPhaseBegan, down);
    sendTouch(UITouchPhaseMoved, up);
    sendTouch(UITouchPhaseEnded, up);
}

static void postKeyboard(NSNotificationName name) {
    NSValue *frame = [NSValue valueWithCGRect:CGRectMake(0, 500, 390, 344)];
    [NSNotificationCenter.defaultCenter postNotificationName:name object:nil
        userInfo:@{UIKeyboardFrameEndUserInfoKey: frame, UIKeyboardIsLocalUserInfoKey: @YES}];
}

static void finish(void) {
    BOOL (*note)(NSNotification *) = dlsym(RTLD_DEFAULT, "gptc_test_focus_note");
    unsigned (*usedLines)(const char *) = dlsym(RTLD_DEFAULT, "gptc_test_focus_used");
    void (*writeEvent)(int, int) = dlsym(RTLD_DEFAULT, "gptc_focus_write");
    int (*scope)(int) = dlsym(RTLD_DEFAULT, "gptc_focus_change_scope");
    if (scope && writeEvent) {
        int saved = scope(1);
        writeEvent(1, 0);
        int nested = scope(2);
        writeEvent(1, 1);
        scope(nested);
        writeEvent(1, 1);
        scope(saved);
        writeEvent(1, 0);
        for (int i = 0; i < 50; ++i) writeEvent(0, 1);
    }
    // Caps. Every call below still reaches the original.
    UITextField *loose = [[UITextField alloc] initWithFrame:CGRectMake(0, 0, 50, 20)];
    int answers = 0;
    for (int i = 0; i < 160; i++) {
        answers += [loose becomeFirstResponder];
        answers += [loose resignFirstResponder] ? 100 : 0;
    }
    gDelegate.expected = gView;
    gDelegate.answer = YES;
    int before = gDelegate.asked, yes = 0;
    for (int i = 0; i < 70; i++) yes += [gDelegate textViewShouldBeginEditing:gView];
    expect(gDelegate.asked - before == 70 && yes == 70 && !gDelegate.wrong, @"delegateStillAskedPastCap", nil);
    NSValue *frame = [NSValue valueWithCGRect:CGRectMake(0, 500, 390, 344)];
    for (int i = 0; i < 100 && note; i++) {
        note([NSNotification notificationWithName:UIKeyboardWillHideNotification object:nil
                                         userInfo:@{UIKeyboardFrameEndUserInfoKey: frame}]);
        note([NSNotification notificationWithName:UITextViewTextDidEndEditingNotification object:gView]);
        note([NSNotification notificationWithName:UIWindowDidResignKeyNotification object:gFresh.firstObject]);
        note([NSNotification notificationWithName:UIApplicationWillEnterForegroundNotification object:nil]);
    }
    [gKey addSubview:gView];
    BOOL became = [gView becomeFirstResponder];
    BOOL first = gView.isFirstResponder;
    BOOL resigned = [gView resignFirstResponder];
    expect(became && first && resigned && !gView.isFirstResponder, @"originalsRunPastCap",
          [NSString stringWithFormat:@"become=%d first=%d resign=%d loose=%d", became, first, resigned, answers]);
    NSString *whole = readLog();
    NSMutableString *log = [NSMutableString string];       // this file's lines only
    for (NSString *one in [whole componentsSeparatedByString:@"\n"])
        if ([one containsString:@"focus: "]) [log appendFormat:@"%@\n", one];
    NSUInteger responder = count(log, @" become cls=") + count(log, @" resign cls=");
    NSUInteger keyboard = count(log, @" keyboard "), editing = count(log, @" editing ");
    NSUInteger delegate = count(log, @" shouldBegin "), window = count(log, @" window did");
    NSUInteger app = count(log, @" app will") + count(log, @" app did") + count(log, @" scene will") + count(log, @" scene did");
    NSUInteger taps = count(log, @"focus: tap-no-keyboard");
    NSUInteger notices = count(log, @"focus: cap kind="), total = count(log, @"focus: ");
    expect(responder == 100 && keyboard == 80 && editing == 40 && delegate == 50 && window == 40 && app == 30 && taps == 20,
          @"capPerKind", [NSString stringWithFormat:@"responder=%lu keyboard=%lu editing=%lu delegate=%lu window=%lu app=%lu tap=%lu",
          (unsigned long)responder, (unsigned long)keyboard, (unsigned long)editing, (unsigned long)delegate,
          (unsigned long)window, (unsigned long)app, (unsigned long)taps]);
    expect(count(log, @" write=chatFieldIsFocused source=initial readers=") == 2 &&
           count(log, @" write=chatFieldIsFocused source=onChange readers=1") == 1 &&
           count(log, @" write=chatFieldIsFocused source=other readers=0") == 1 &&
           count(log, @" write=composerBoolUnknown ") == 36, @"writeScopesAndCap", nil);
    NSUInteger origins = count(log, @" from=");                // who asked, for the first requests only
    expect(origins <= 20 && notices == 7 && total == 400 + origins + notices + 1, @"capTotal",
          [NSString stringWithFormat:@"lines=%lu of which cap notices=%lu and 1 hooks line", (unsigned long)total, (unsigned long)notices]);
    expect(usedLines && usedLines("responder") > 140 && usedLines("tap") == 20, @"capCounters",
          [NSString stringWithFormat:@"responder=%u tap=%u", usedLines ? usedLines("responder") : 0, usedLines ? usedLines("tap") : 0]);
    expect(count(log, @"focus: cap kind=responder lines=100") == 1, @"capNoticeOnce", lineWith(log, @"cap kind=responder"));
    expect(![log containsString:@" len="] && ![log containsString:@" touch="], @"noLengthsOrTapCoordinates", nil);
    expect(![whole containsString:kTyped] && ![whole containsString:@"must-stay-private"], @"noTypedText", nil);
    expect(gApp.sent == gEvents && !gApp.wrong, @"everyEventForwarded",
          [NSString stringWithFormat:@"sent=%d forwarded=%d", gEvents, gApp.sent]);
    for (UIView *v in gFresh) [v removeFromSuperview];
    [gView removeFromSuperview];
    gView.delegate = nil;
    [loose release];
    [gReport appendFormat:@"DONE focusdiag pass=%d fail=%d\n", gPass, gFail];
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"cc_out"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    [gReport writeToFile:[dir stringByAppendingPathComponent:@"selftest_focusdiag.txt"] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    fprintf(stderr, "%s", gReport.UTF8String);
}

// Taps. Each step looks at the result of the previous one, then acts; the snapshot of a tap is due
// 0.05 s after it and the next step 0.2 s after it, so a stalled machine keeps the order.
static void step(int i) {
    NSString *log = readLog();
    NSUInteger snaps = count(log, @"focus: tap-no-keyboard");
    CGPoint p = CGPointMake(120, 320);
    if (i == 0) {
        void (*entry)(int) = dlsym(RTLD_DEFAULT, "gptc_test_focus_entry");
        BOOL (*acted)(void) = dlsym(RTLD_DEFAULT, "gptc_test_focus_acted");
        if (entry) entry(0);
        BOOL before = acted && acted();
        tap(p, CGPointMake(123, 322));
        expect(entry && acted && !before && acted(), @"touchEndsEntry", nil);
        postKeyboard(UIKeyboardWillShowNotification);        // a request alone must not suppress the snapshot
    } else if (i == 1) {
        NSString *line = lineWith(log, @"focus: tap-no-keyboard");
        expect(snaps == 1, @"tapSnapshot", line);
        NSString *want = [NSString stringWithFormat:@"keyWindow=%s inputWindow=%s", class_getName(object_getClass(gKey)),
                          class_getName(object_getClass(gKey))];
        expect([line containsString:@"n=1 "] && [line containsString:@"state=not-first-responder"] &&
              [line containsString:@"input=CCFocusTestMessageInputTextView win=1 key=1 first=0 edit=1 ui=1 hidden=0 alpha=1 size=200x40"] &&
              [line containsString:@"above=hidden0,clear0,disabled0 at=20,300 "] && [line containsString:want] &&
              [line containsString:@" windows="] && [line containsString:@"become=+0 resign=+0"] &&
              [line containsString:@"dlg=CCFocusTestDelegate"], @"tapSnapshotFields", nil);
        tap(p, p);
        postKeyboard(UIKeyboardWillShowNotification);
        postKeyboard(UIKeyboardDidShowNotification);
    } else if (i == 2) {
        expect(snaps == 1, @"keyboardShownNoSnapshot", nil);
        tap(p, p);                                           // keyboard up: not even scheduled
    } else if (i == 3) {
        expect(snaps == 1, @"keyboardUpNoSnapshot", nil);
        postKeyboard(UIKeyboardWillHideNotification);
        postKeyboard(UIKeyboardDidHideNotification);
        tap(p, CGPointMake(120, 420));                       // a drag
    } else if (i == 4) {
        expect(snaps == 1, @"dragNoSnapshot", nil);
        sendTouch(UITouchPhaseBegan, p);                     // a cancelled touch
        sendTouch(UITouchPhaseCancelled, p);
    } else if (i <= 10) {
        if (i == 5) expect(snaps == 1, @"cancelNoSnapshot", nil);
        tap(p, p);                                           // six taps on the same text view
    } else if (i == 11) {
        expect(snaps == 3, @"sameInputThreeSnapshots", [NSString stringWithFormat:@"snapshots=%lu", (unsigned long)snaps]);
        [gView removeFromSuperview];
        tap(p, p);                                           // no such text view on screen
    } else {
        if (i == 12) expect(snaps == 3, @"noInputNoSnapshot", nil);
        if (i == 33) {
            expect(snaps == 20, @"tapCap", [NSString stringWithFormat:@"snapshots=%lu after 21 new text views", (unsigned long)snaps]);
            finish();
            return;
        }
        [gFresh.lastObject removeFromSuperview];
        CCFocusTestMessageInputTextView *fresh = [[CCFocusTestMessageInputTextView alloc] initWithFrame:CGRectMake(20, 300, 200, 40)];
        [gKey addSubview:fresh];
        [gFresh addObject:fresh];
        [fresh release];
        tap(p, p);
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ step(i + 1); });
}

void cc_selftest_focusdiag(void) {
    if (!getenv("CC_TEST_HOST") || ![NSBundle.mainBundle.bundleIdentifier isEqual:@"org.compat16.fixture"]) return;
    gReport = [NSMutableString new];
    gFresh = [NSMutableArray new];
    BOOL (*events)(Class) = dlsym(RTLD_DEFAULT, "gptc_test_focus_events");
    void (*tune)(double, double) = dlsym(RTLD_DEFAULT, "gptc_test_focus_tune");
    BOOL (*note)(NSNotification *) = dlsym(RTLD_DEFAULT, "gptc_test_focus_note");
    expect(events && tune && note, @"testEntries", nil);
    if (!events || !tune || !note) { finish(); return; }

    // Lines of the launch itself: the observers are registered and fed by the system.
    NSString *initial = readLog();
    expect([initial containsString:@"focus: hooks textView=1/1 textField=1/1 sendEvent=1"], @"hooksInstalled", lineWith(initial, @"focus: hooks"));
    expect([initial containsString:@" app didBecomeActive app=0"], @"launchActive", lineWith(initial, @" app didBecomeActive"));
    expect([initial containsString:@" scene didActivate cls=UIWindowScene state=0"], @"launchScene", lineWith(initial, @" scene didActivate"));
    expect([initial containsString:@" window didBecomeKey cls=UIWindow level=0 "], @"launchKeyWindow", lineWith(initial, @" window didBecomeKey"));

    UIWindowScene *scene = nil;
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes) {
        if (![s isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *w in ((UIWindowScene *)s).windows)
            if (w.isKeyWindow) { gKey = w; scene = (UIWindowScene *)s; }
    }
    expect(gKey != nil, @"keyWindow", nil);
    if (!gKey) { finish(); return; }

    // (1) (3) (4) a real text view, a delegate that agrees
    gDelegate = [CCFocusTestDelegate new];
    gDelegate.answer = YES;
    NSUInteger mark = readLog().length;
    gView = [[CCFocusTestMessageInputTextView alloc] initWithFrame:CGRectMake(20, 300, 200, 40)];
    gView.text = kTyped;
    gView.delegate = gDelegate;
    gDelegate.expected = gView;
    [gKey addSubview:gView];
    BOOL idle = [gView resignFirstResponder];                // not first responder: the original's answer, no line
    expect(!count(since(mark), @"focus: "), @"idleResignNotLogged", [NSString stringWithFormat:@"ret=%d", idle]);
    mark = readLog().length;
    BOOL became = [gView becomeFirstResponder];
    BOOL first = gView.isFirstResponder;
    NSString *events1 = since(mark);
    expect(became && first, @"becomeOriginal", [NSString stringWithFormat:@"ret=%d first=%d", became, first]);
    NSString *line = lineWith(events1, @" become cls=");
    expect(count(events1, @" become cls=CCFocusTestMessageInputTextView ret=1 was=0 win=1 key=1 first=1 edit=1 ui=1 hidden=0 alpha=1 size=200x40 ") == 1 &&
          [line containsString:@"dlg=CCFocusTestDelegate"] && [line containsString:@" app=0 "], @"becomeLine", line);
    expect(gDelegate.asked >= 1 && !gDelegate.wrong &&
          count(events1, @" shouldBegin dlg=CCFocusTestDelegate input=CCFocusTestMessageInputTextView answer=1") == (NSUInteger)gDelegate.asked,
          @"delegateYes", [NSString stringWithFormat:@"asked=%d %@", gDelegate.asked, lineWith(events1, @" shouldBegin ")]);
    expect(count(events1, @" editing begin cls=CCFocusTestMessageInputTextView win=1 key=1 ") == 1, @"editingBegin", lineWith(events1, @" editing begin"));
    NSScanner *scan = [NSScanner scannerWithString:line];
    int number = 0;
    unsigned long long t = 0;
    BOOL parsed = [scan scanString:@"focus: #" intoString:NULL] && [scan scanInt:&number] &&
                  [scan scanString:@"t=" intoString:NULL] && [scan scanUnsignedLongLong:&t];
    expect(parsed && number > 0 && t > 1000 && t < 3600000, @"numberAndTime", [NSString stringWithFormat:@"#%d t=%llu", number, t]);

    mark = readLog().length;
    BOOL resigned = [gView resignFirstResponder];
    NSString *events2 = since(mark);
    line = lineWith(events2, @" resign cls=");
    int later = 0;
    scan = [NSScanner scannerWithString:line];
    [scan scanString:@"focus: #" intoString:NULL];
    [scan scanInt:&later];
    expect(resigned && !gView.isFirstResponder &&
          count(events2, @" resign cls=CCFocusTestMessageInputTextView ret=1 was=1 win=1 key=1 first=0 ") == 1 && later > number,
          @"resignLine", line);
    expect(count(events2, @" editing end cls=CCFocusTestMessageInputTextView") == 1, @"editingEnd", lineWith(events2, @" editing end"));

    // (4) a delegate that refuses: the answer and the refusal both stay
    gDelegate.answer = NO;
    int asked = gDelegate.asked;
    mark = readLog().length;
    became = [gView becomeFirstResponder];
    NSString *events3 = since(mark);
    expect(!became && !gView.isFirstResponder && gDelegate.asked > asked && !gDelegate.wrong, @"delegateNoKept",
          [NSString stringWithFormat:@"ret=%d first=%d asked=%d", became, gView.isFirstResponder, gDelegate.asked - asked]);
    expect(count(events3, @" shouldBegin dlg=CCFocusTestDelegate input=CCFocusTestMessageInputTextView answer=0") == (NSUInteger)(gDelegate.asked - asked) &&
          count(events3, @" become cls=CCFocusTestMessageInputTextView ret=0 was=0 win=1 key=1 first=0 ") == 1 &&
          !count(events3, @" editing begin"), @"delegateNoLines", lineWith(events3, @" become cls="));
    Method m = class_getInstanceMethod(CCFocusTestDelegate.class, @selector(textViewShouldBeginEditing:));
    expect(![gDelegate respondsToSelector:@selector(textViewDidBeginEditing:)] && m &&
          class_getInstanceMethod(NSObject.class, @selector(textViewShouldBeginEditing:)) == NULL, @"nothingAddedToDelegate", nil);

    // (1) (4) text field
    UITextField *field = [[UITextField alloc] initWithFrame:CGRectMake(20, 360, 200, 30)];
    field.text = kTyped;
    field.delegate = gDelegate;
    gDelegate.expected = field;
    gDelegate.answer = YES;
    [gKey addSubview:field];
    mark = readLog().length;
    became = [field becomeFirstResponder];
    first = field.isFirstResponder;
    resigned = [field resignFirstResponder];
    NSString *events4 = since(mark);
    expect(became && first && resigned && !field.isFirstResponder && !gDelegate.wrong &&
          count(events4, @" become cls=UITextField ret=1 was=0 win=1 key=1 first=1 edit=1 ui=1 hidden=0 alpha=1 size=200x30 ") == 1 &&
          count(events4, @" resign cls=UITextField ret=1 was=1 ") == 1 &&
          count(events4, @" shouldBegin dlg=CCFocusTestDelegate input=UITextField answer=1") >= 1 &&
          count(events4, @" editing begin cls=UITextField") == 1 && count(events4, @" editing end cls=UITextField") == 1,
          @"textField", lineWith(events4, @" become cls="));
    field.delegate = nil;
    [field removeFromSuperview];
    [field release];
    gDelegate.expected = gView;

    // (2) keyboard notifications as posted, with the end frame
    mark = readLog().length;
    for (NSNotificationName name in @[UIKeyboardWillShowNotification, UIKeyboardDidShowNotification,
                                      UIKeyboardWillHideNotification, UIKeyboardDidHideNotification]) postKeyboard(name);
    NSString *events5 = since(mark);
    for (NSString *what in @[@"willShow", @"didShow", @"willHide", @"didHide"]) {
        NSString *needle = [NSString stringWithFormat:@" keyboard %@ end=0,500 390x344 local=1", what];
        expect(count(events5, needle) == 1, [@"keyboard." stringByAppendingString:what], lineWith(events5, [@" keyboard " stringByAppendingString:what]));
    }

    // (5) key window changes made by UIKit
    CCFocusTestWindow *other = [[CCFocusTestWindow alloc] initWithWindowScene:scene];
    other.windowLevel = 7;
    other.hidden = NO;
    mark = readLog().length;
    [other makeKeyWindow];
    BOOL moved = other.isKeyWindow;
    [gKey makeKeyWindow];
    NSString *events6 = since(mark);
    other.hidden = YES;
    expect(moved && gKey.isKeyWindow && count(events6, @" window didBecomeKey cls=CCFocusTestWindow level=7 hidden=0 ") == 1 &&
          count(events6, @" window didResignKey cls=CCFocusTestWindow level=7") == 1 &&
          count(events6, @" window didResignKey cls=UIWindow level=0") == 1 &&
          count(events6, @" window didBecomeKey cls=UIWindow level=0") == 1, @"keyWindowChanges", lineWith(events6, @" window didBecomeKey cls=CCFocusTestWindow"));
    [gFresh addObject:other];                                // kept as the object of later test notifications
    [other release];

    // leaving the app ends the entry rule
    void (*entry)(int) = dlsym(RTLD_DEFAULT, "gptc_test_focus_entry");
    BOOL (*acted)(void) = dlsym(RTLD_DEFAULT, "gptc_test_focus_acted");
    if (entry) entry(0);
    BOOL fresh = acted && !acted();
    // (6) the remaining activation handlers, called directly (posting them would reach other observers)
    mark = readLog().length;
    for (NSNotificationName name in @[UIApplicationWillResignActiveNotification, UIApplicationDidEnterBackgroundNotification,
                                      UIApplicationWillEnterForegroundNotification, UIApplicationDidBecomeActiveNotification])
        note([NSNotification notificationWithName:name object:UIApplication.sharedApplication]);
    for (NSNotificationName name in @[UISceneWillDeactivateNotification, UISceneDidEnterBackgroundNotification,
                                      UISceneWillEnterForegroundNotification, UISceneDidActivateNotification])
        note([NSNotification notificationWithName:name object:scene]);
    NSString *events7 = since(mark);
    for (NSString *what in @[@"app willResignActive app=0", @"app didEnterBackground app=0", @"app willEnterForeground app=0",
                             @"app didBecomeActive app=0", @"scene willDeactivate cls=UIWindowScene state=0",
                             @"scene didEnterBackground cls=UIWindowScene state=0", @"scene willEnterForeground cls=UIWindowScene state=0",
                             @"scene didActivate cls=UIWindowScene state=0"]) {
        NSArray *words = [what componentsSeparatedByString:@" "];
        expect(count(events7, [@" " stringByAppendingString:what]) == 1,
               [NSString stringWithFormat:@"activation.%@.%@", words[0], words[1]], lineWith(events7, [@" " stringByAppendingString:what]));
    }
    expect(fresh && acted(), @"backgroundEndsEntry", nil);
    expect(!note([NSNotification notificationWithName:@"CCFocusTestUnknown" object:nil]), @"unknownNoteIgnored", nil);

    // (7) sendEvent: of a stand-in application class: every event goes on to the original
    gApp = [CCFocusTestApp new];
    Method send = class_getInstanceMethod(CCFocusTestApp.class, @selector(sendEvent:));
    IMP original = method_getImplementation(send);
    BOOL wrapped = events(CCFocusTestApp.class);
    IMP hook = method_getImplementation(send);
    events(CCFocusTestApp.class);
    expect(wrapped && hook != original && method_getImplementation(send) == hook, @"sendEventWrappedOnce", nil);
    CCFocusTestEvent *motion = [CCFocusTestEvent new];
    motion.type = UIEventTypeMotion;
    gApp.expected = motion;
    [gApp sendEvent:motion];
    gEvents++;
    [motion release];
    expect(gApp.sent == 1 && !gApp.wrong, @"otherEventForwarded", nil);

    NSString *all = readLog();
    expect(![all containsString:kTyped], @"noTypedTextSoFar", nil);
    expect(!count(all, @"focus: tap-no-keyboard"), @"noSnapshotBeforeTaps", nil);
    tune(0.05, 0);
    // Let a simulator keyboard that came up for the real first responders settle, then start hidden.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        postKeyboard(UIKeyboardWillHideNotification);
        postKeyboard(UIKeyboardDidHideNotification);
        step(0);
    });
}
#endif
