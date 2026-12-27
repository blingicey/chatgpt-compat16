// ClaudeExtras.m owns picker initialization and selection for all profiles.
// iOS 16 stores the requested accessory but has no custom palette slot.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>

static char kPickerAccessory;
static id cc16Accessory(id picker, SEL cmd) {
    return objc_getAssociatedObject(picker, &kPickerAccessory);
}
static void cc16SetAccessory(id picker, SEL cmd, id item) {
    objc_setAssociatedObject(picker, &kPickerAccessory, item, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

__attribute__((constructor)) static void cc16InstallPicker(void) {
    Class picker = objc_getClass("PKToolPicker");
    if (!picker) return;
    SEL get = sel_registerName("accessoryItem");
    SEL set = sel_registerName("setAccessoryItem:");
    if (!class_getInstanceMethod(picker, get)) class_addMethod(picker, get, (IMP)cc16Accessory, "@@:");
    if (!class_getInstanceMethod(picker, set)) class_addMethod(picker, set, (IMP)cc16SetAccessory, "v@:@");
}
