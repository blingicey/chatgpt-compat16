// The app sets iOS 17 UIAccessibility block properties on button and table
// elements. Preserve each block and, where the old setter exists, sample it
// once at assignment. iOS 16 will not re-evaluate it on every VoiceOver query.
// Leave the native accessibility getters and their layout behavior alone.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>

static char kAXFrameBlock, kAXHeaderBlock, kAXOldFrame;
static id cc16FrameBlock(id element, SEL cmd) {
    return objc_getAssociatedObject(element, &kAXFrameBlock);
}
static void cc16SetFrameBlock(id element, SEL cmd, CGRect (^frame)(void)) {
    objc_setAssociatedObject(element, &kAXFrameBlock, frame, OBJC_ASSOCIATION_COPY_NONATOMIC);
    if (![element respondsToSelector:@selector(setAccessibilityFrame:)]) return;
    NSValue *old = objc_getAssociatedObject(element, &kAXOldFrame);
    if (!frame) {
        if (old) {
            [element setAccessibilityFrame:old.CGRectValue];
            objc_setAssociatedObject(element, &kAXOldFrame, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    CGRect value = frame();
    if (CGRectIsEmpty(value) || CGRectIsInfinite(value)) return;
    if (!old && [element respondsToSelector:@selector(accessibilityFrame)]) {
        NSValue *current = [NSValue valueWithCGRect:[element accessibilityFrame]];
        objc_setAssociatedObject(element, &kAXOldFrame, current, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [element setAccessibilityFrame:value];
}
static id cc16HeaderBlock(id element, SEL cmd) {
    return objc_getAssociatedObject(element, &kAXHeaderBlock);
}
static void cc16SetHeaderBlock(id element, SEL cmd, NSArray *(^headers)(void)) {
    objc_setAssociatedObject(element, &kAXHeaderBlock, headers, OBJC_ASSOCIATION_COPY_NONATOMIC);
    SEL legacy = sel_registerName("setAccessibilityHeaderElements:");
    if ([element respondsToSelector:legacy]) {
        ((void (*)(id, SEL, id))objc_msgSend)(element, legacy, headers ? headers() : nil);
    }
}

static void cc16AddAXBlock(const char *name, IMP method, const char *encoding) {
    SEL sel = sel_registerName(name);
    if (!class_getInstanceMethod(NSObject.class, sel))
        class_addMethod(NSObject.class, sel, method, encoding);
}

__attribute__((constructor)) static void cc16InstallAXBlocks(void) {
    cc16AddAXBlock("accessibilityFrameBlock", (IMP)cc16FrameBlock, "@?@:");
    cc16AddAXBlock("setAccessibilityFrameBlock:", (IMP)cc16SetFrameBlock, "v@:@?");
    cc16AddAXBlock("accessibilityHeaderElementsBlock", (IMP)cc16HeaderBlock, "@?@:");
    cc16AddAXBlock("setAccessibilityHeaderElementsBlock:", (IMP)cc16SetHeaderBlock, "v@:@?");
}
