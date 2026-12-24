#import <Foundation/Foundation.h>
// Owned return for the Swift allocating initializer. Emit a Swift-ABI
// function, not an ObjC autoreleased result.
__attribute__((swiftcall))
id g16_new_menu_configuration(void) {
    Class cls = NSClassFromString(@"UITextItemMenuConfiguration") ?: [NSObject class];
    return [[cls alloc] init];
}
