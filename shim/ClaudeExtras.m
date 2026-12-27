#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <TargetConditionals.h>

@protocol CCSelectableItem
- (void)ccSelectOnPicker:(id)picker;
#if TARGET_OS_SIMULATOR
- (BOOL)ccSelectionMatches:(id)picker;
#endif
@end

static char itemsKey;
static id ccPickerInit(id picker, SEL sel, NSArray *items) {
    picker = [picker init];
    if (!picker) return nil;
    objc_setAssociatedObject(picker, &itemsKey, items, OBJC_ASSOCIATION_COPY_NONATOMIC);
    for (id item in items) {
        if (![item respondsToSelector:@selector(ccSelectOnPicker:)]) continue;
        [(id<CCSelectableItem>)item ccSelectOnPicker:picker];
        break;
    }
    return picker;
}
static NSArray *ccPickerItems(id picker, SEL sel) {
    return objc_getAssociatedObject(picker, &itemsKey) ?: @[];
}
static void ccPickerSelect(id picker, SEL sel, id item) {
    if ([item respondsToSelector:@selector(ccSelectOnPicker:)])
        [(id<CCSelectableItem>)item ccSelectOnPicker:picker];
}

// iOS 16 cannot resume uploads. Cancel as requested, and tell the caller
// explicitly that no resume data was produced.
static void ccCancelUpload(NSURLSessionUploadTask *task, SEL sel, void (^reply)(NSData *)) {
    [task cancel];
    if (reply) dispatch_async(dispatch_get_main_queue(), ^{ reply(nil); });
}
// JavaScript inspection was first provided in 16.4. Preserve the old
// default (off), including on web views that have no such setter.
static void ccNoInspection(id receiver, SEL sel, BOOL enabled) {}
static void ccAddAbsent(Class cls, const char *name, IMP imp, const char *types) {
    SEL sel = sel_registerName(name);
    if (cls && !class_getInstanceMethod(cls, sel)) class_addMethod(cls, sel, imp, types);
}
__attribute__((constructor))
static void ccInstallExtras(void) {
    ccAddAbsent(objc_getClass("WKWebView"), "setInspectable:", (IMP)ccNoInspection, "v@:B");
    ccAddAbsent(objc_getClass("JSContext"), "setInspectable:", (IMP)ccNoInspection, "v@:B");
    Class picker = objc_getClass("PKToolPicker");
    ccAddAbsent(picker, "initWithToolItems:", (IMP)ccPickerInit, "@@:@");
    ccAddAbsent(picker, "toolItems", (IMP)ccPickerItems, "@@:");
    ccAddAbsent(picker, "setSelectedToolItem:", (IMP)ccPickerSelect, "v@:@");
    ccAddAbsent(objc_getClass("NSURLSessionUploadTask"), "cancelByProducingResumeData:", (IMP)ccCancelUpload, "v@:@?");
}

#if TARGET_OS_SIMULATOR
int cc_picker_test(id item) {
    Class picker = objc_getClass("PKToolPicker");
    SEL make = sel_registerName("initWithToolItems:");
    if (![item isKindOfClass:objc_getClass("PKToolPickerInkingItem")] ||
        ![picker instancesRespondToSelector:make]) return 0;
    id (*init)(id, SEL, NSArray *) = (void *)[picker instanceMethodForSelector:make];
    id instance = [init([picker alloc], make, @[item]) autorelease];
    NSArray *items = [instance performSelector:sel_registerName("toolItems")];
    [instance performSelector:sel_registerName("setSelectedToolItem:") withObject:item];
    return items.count == 1 && items.firstObject == item &&
        [(id<CCSelectableItem>)item ccSelectionMatches:instance];
}
#endif
