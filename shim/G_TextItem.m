#import <UIKit/UIKit.h>

@protocol CCMenuPayload
@property(nonatomic, retain) UIMenu *menu;
@property(nonatomic, retain) id preview;
@end

// Owned return for the Swift allocating initializer. Emit a Swift-ABI
// function, not an ObjC autoreleased result.
__attribute__((swiftcall))
id g16_new_menu_configuration(UIMenu *menu, UIView *preview) {
    Class cls = NSClassFromString(@"UITextItemMenuConfiguration") ?: [NSObject class];
    id<CCMenuPayload, NSObject> result = [[cls alloc] init];
    if ([result respondsToSelector:@selector(setMenu:)]) result.menu = menu;
    if (preview && [result respondsToSelector:@selector(setPreview:)]) result.preview = preview;
    return result;
}
