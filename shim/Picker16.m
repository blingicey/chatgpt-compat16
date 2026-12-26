// iOS 18 picker items backed by iOS 16's native tools. The older picker can
// select a tool, but cannot limit its palette or render a custom accessory.
#import <UIKit/UIKit.h>
#import <PencilKit/PencilKit.h>
#import <objc/runtime.h>

#pragma clang diagnostic ignored "-Wdeprecated-declarations"

__attribute__((objc_runtime_name("PKToolPickerItem")))
@interface CC16PickerItem : NSObject <NSCopying>
@property(nonatomic, readonly, retain) PKTool *tool;
@property(nonatomic, readonly, copy) NSString *identifier;
- (instancetype)initWithNativeTool:(PKTool *)tool identifier:(NSString *)identifier;
@end
@implementation CC16PickerItem
- (instancetype)initWithNativeTool:(PKTool *)tool identifier:(NSString *)identifier {
    if ((self = [super init])) {
        _tool = [tool retain];
        _identifier = [(identifier ?: NSStringFromClass(self.class)) copy];
    }
    return self;
}
- (id)copyWithZone:(NSZone *)zone { return [self retain]; }
- (void)dealloc {
    [_tool release];
    [_identifier release];
    [super dealloc];
}
@end

__attribute__((objc_runtime_name("PKToolPickerInkingItem")))
@interface CC16InkingItem : CC16PickerItem
@end
@implementation CC16InkingItem
- (PKInkingTool *)inkingTool { return (PKInkingTool *)self.tool; }
@end

__attribute__((objc_runtime_name("PKToolPickerEraserItem")))
@interface CC16EraserItem : CC16PickerItem
@end
@implementation CC16EraserItem
- (PKEraserTool *)eraserTool { return (PKEraserTool *)self.tool; }
@end

__attribute__((objc_runtime_name("PKToolPickerLassoItem")))
@interface CC16LassoItem : CC16PickerItem
@end
@implementation CC16LassoItem
- (instancetype)init {
    return [super initWithNativeTool:[[[PKLassoTool alloc] init] autorelease] identifier:nil];
}
- (PKLassoTool *)lassoTool { return (PKLassoTool *)self.tool; }
@end

// The Swift allocating initializers own their result. Both tool and identifier
// are borrowed Swift arguments and outlive this call.
__attribute__((swiftcall))
id cc16_new_pencil_item(PKTool *tool, NSString *identifier) {
    Class cls = [tool isKindOfClass:PKInkingTool.class] ? CC16InkingItem.class : CC16EraserItem.class;
    return [[cls alloc] initWithNativeTool:tool identifier:identifier];
}

static id cc16InitPicker(PKToolPicker *picker, SEL cmd, NSArray *items) {
    picker = [picker init];
    for (CC16PickerItem *item in items) {
        if (![item isKindOfClass:CC16PickerItem.class] || !item.tool) continue;
        picker.selectedTool = item.tool;
        break;
    }
    return picker;
}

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
    SEL init = sel_registerName("initWithToolItems:");
    SEL get = sel_registerName("accessoryItem");
    SEL set = sel_registerName("setAccessoryItem:");
    if (!class_getInstanceMethod(picker, init)) class_addMethod(picker, init, (IMP)cc16InitPicker, "@@:@");
    if (!class_getInstanceMethod(picker, get)) class_addMethod(picker, get, (IMP)cc16Accessory, "@@:");
    if (!class_getInstanceMethod(picker, set)) class_addMethod(picker, set, (IMP)cc16SetAccessory, "v@:@");
}
