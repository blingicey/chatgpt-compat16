#import <Foundation/Foundation.h>
__attribute__((swiftcall))
id g16_new_transition(void) {
    Class cls = NSClassFromString(@"UIViewControllerTransition") ?: [NSObject class];
    return [[cls alloc] init];
}
