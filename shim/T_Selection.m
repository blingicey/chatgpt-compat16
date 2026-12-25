#import <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>

@interface CCSelectionSample : UITextSelectionRect
@property(nonatomic) CGRect box;
@end
@implementation CCSelectionSample
- (CGRect)rect { return _box; }
@end

// A custom input view with real UITextRange objects and deterministic line
// layout. A native editor owns the text, but is not part of the view tree.
@interface CCSelectionInput : UIView <UITextInput>
@property(nonatomic, retain) UITextView *editor;
@end
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wprotocol"
#pragma clang diagnostic ignored "-Wobjc-property-implementation"
@implementation CCSelectionInput
- (id)forwardingTargetForSelector:(SEL)selector {
    return [_editor respondsToSelector:selector] ? _editor : [super forwardingTargetForSelector:selector];
}
- (UITextRange *)selectedTextRange { return _editor.selectedTextRange; }
- (void)setSelectedTextRange:(UITextRange *)range { _editor.selectedTextRange = range; }
- (CGRect)caretRectForPosition:(UITextPosition *)position { return CGRectMake(12, 6, 2, 18); }
- (NSArray<UITextSelectionRect *> *)selectionRectsForRange:(UITextRange *)range {
    if (!range || range.isEmpty) return @[];
    CCSelectionSample *a = [[[CCSelectionSample alloc] init] autorelease];
    CCSelectionSample *b = [[[CCSelectionSample alloc] init] autorelease];
    a.box = CGRectMake(12, 6, 98, 18);
    b.box = CGRectMake(4, 24, 38, 18);
    return @[a, b, [[[CCSelectionSample alloc] init] autorelease]];
}
- (void)dealloc { [_editor release]; [super dealloc]; }
@end
#pragma clang diagnostic pop

static id<UIInteraction> ccSelectionInstall(UIView *input, UIView *host) {
    Class cls = objc_getClass("UITextSelectionDisplayInteraction");
    id interaction = [((id (*)(id, SEL, id))objc_msgSend)([cls alloc], sel_registerName("initWithTextInput:"), input) autorelease];
    if (interaction) [host addInteraction:interaction];
    ((void (*)(id, SEL, BOOL))objc_msgSend)(interaction, sel_registerName("setActivated:"), YES);
    return interaction;
}
static UIView *ccSelectionPart(id interaction, const char *name) {
    return ((id (*)(id, SEL))objc_msgSend)(interaction, sel_registerName(name));
}
static BOOL ccHasLine(UIView *highlight, UIView *host, CGRect expected) {
    if (!highlight.superview || highlight.hidden || highlight.userInteractionEnabled) return NO;
    for (UIView *line in highlight.subviews) {
        if (!line.hidden && line.backgroundColor && CGColorGetAlpha(line.backgroundColor.CGColor) > 0 &&
            CGRectEqualToRect([line convertRect:line.bounds toView:host], expected)) return YES;
    }
    return NO;
}
void cc_selftest_selection(void) {
    NSMutableString *result = [NSMutableString string];
    __block unsigned pass = 0, fail = 0;
    void (^check)(NSString *, BOOL) = ^(NSString *name, BOOL ok) {
        if (ok) pass++; else fail++;
        [result appendFormat:ok ? @"PASS %@ true\n" : @"FAIL %@ expected=true got=false\n", name];
    };
    UIView *host = [[[UIView alloc] initWithFrame:CGRectMake(0, 0, 300, 200)] autorelease];
    CCSelectionInput *input = [[[CCSelectionInput alloc] initWithFrame:CGRectMake(21, 17, 200, 80)] autorelease];
    [host addSubview:input];
    input.editor = [[[UITextView alloc] initWithFrame:input.bounds] autorelease];
    input.editor.text = @"first\nsecond";
    input.editor.selectedRange = NSMakeRange(1, 8);
    id interaction = ccSelectionInstall(input, host);
    UIView *cursor = ccSelectionPart(interaction, "cursorView");
    UIView *highlight = ccSelectionPart(interaction, "highlightView");
    check(@"range", input.selectedTextRange && !input.selectedTextRange.isEmpty && cursor.hidden);
    check(@"lines", highlight.subviews.count == 2 &&
          ccHasLine(highlight, host, CGRectMake(33, 23, 98, 18)) &&
          ccHasLine(highlight, host, CGRectMake(25, 41, 38, 18)));
    input.editor.selectedRange = NSMakeRange(1, 0);
    ((void (*)(id, SEL))objc_msgSend)(interaction, sel_registerName("setNeedsSelectionUpdate"));
    check(@"caret", (!highlight.superview || highlight.hidden) && !cursor.hidden &&
          cursor.superview == host && CGRectEqualToRect(cursor.frame, CGRectMake(33, 23, 2, 18)));
    input.editor.selectedRange = NSMakeRange(1, 8);
    ((void (*)(id, SEL))objc_msgSend)(interaction, sel_registerName("layoutManagedSubviews"));
    check(@"restore", ccHasLine(highlight, host, CGRectMake(25, 41, 38, 18)));
    ((void (*)(id, SEL, BOOL))objc_msgSend)(interaction, sel_registerName("setActivated:"), NO);
    check(@"deactivate", !highlight.superview && !cursor.superview);
    ((void (*)(id, SEL, BOOL))objc_msgSend)(interaction, sel_registerName("setActivated:"), YES);
    if (interaction) [host removeInteraction:interaction];
    check(@"detach", !highlight.superview && !cursor.superview);
    for (UIView *control in @[input.editor, [[[UITextField alloc] initWithFrame:input.bounds] autorelease]]) {
        id native = ccSelectionInstall(control, control);
        check(NSStringFromClass(control.class), native && !ccSelectionPart(native, "cursorView").superview &&
              !ccSelectionPart(native, "highlightView").superview);
        if (native) [control removeInteraction:native];
    }
    [result appendFormat:@"DONE selection pass=%u fail=%u\n", pass, fail];
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"cc_out"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    [result writeToFile:[dir stringByAppendingPathComponent:@"selftest_selection.txt"]
             atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    for (NSString *line in [result componentsSeparatedByString:@"\n"])
        if (line.length) fprintf(stderr, "[GPTCompat16][selftest:selection] %s\n", line.UTF8String);
}
#endif
