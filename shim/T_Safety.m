#import <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import "SafetyNet.h"

@interface CCForwardProbe : NSProxy
@end
@implementation CCForwardProbe
- (NSMethodSignature *)methodSignatureForSelector:(SEL)s {
    return [NSMethodSignature signatureWithObjCTypes:"q@:"];
}
- (void)forwardInvocation:(NSInvocation *)inv {
    NSInteger n = 47; [inv setReturnValue:&n];
}
@end
@interface CCContainmentProbe : UIView
@end
@implementation CCContainmentProbe
@end
@interface CCUndoProbe : NSObject
@property(nonatomic) NSInteger value;
@end
@implementation CCUndoProbe
@end

void cc_selftest_safety(void) {
    if (!getenv("SIMULATOR_DEVICE_NAME")) return;
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"cc_out"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *file = [dir stringByAppendingPathComponent:@"safety_test.txt"];
    NSMutableString *text = [NSMutableString string];
    __block int passed = 0, failed = 0;
    void (^check)(NSString *, BOOL) = ^(NSString *name, BOOL ok) {
        if (ok) passed++; else failed++;
        [text appendFormat:@"%@ %@\n", ok ? @"PASS" : @"FAIL", name];
        [text writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    };
#define CHECK(label, ...) @try { check(@label, (__VA_ARGS__)); } @catch (id exc) { check(@label, NO); }
    SEL s = sel_registerName("cc_missingSafetyScalar");
    NSInteger (*integer)(id,SEL) = (void *)objc_msgSend;
    id a = [[[NSObject alloc] init] autorelease];
    CHECK("direct-query", [a forwardingTargetForSelector:s] == nil)
    CHECK("object", integer(a,s) == 0 && integer(a,s) == 0)
    CHECK("class", integer([NSObject class],s) == 0)
    CHECK("string", integer(@"ab",s) == 0)
    CHECK("null", integer(NSNull.null,s) == 0)
    CHECK("view", integer([[[UIView alloc] init] autorelease],s) == 0)
    CHECK("double", ((double(*)(id,SEL))objc_msgSend)(a,sel_registerName("cc_missingDouble")) == 0)
    CHECK("rect", CGRectEqualToRect(((CGRect(*)(id,SEL))objc_msgSend)(a,sel_registerName("cc_missingRect")),CGRectZero))
    CHECK("introspection", ![a respondsToSelector:s] && ![NSObject instancesRespondToSelector:s] &&
          ![NSObject respondsToSelector:s] && !class_getInstanceMethod(NSObject.class,s))
    CHECK("perform", [a performSelector:s] == nil)
    BOOL kvc = NO;
    @try { [a valueForKey:@"cc_missingKVC"]; } @catch(NSException *e) { kvc = [e.name isEqualToString:NSUndefinedKeyException]; }
    check(@"kvc", kvc);
    CCForwardProbe *probe = [CCForwardProbe alloc];
    CHECK("proxy", integer(probe,s) == 47)
    [probe release];
    @try {
        NSUndoManager *u = [[[NSUndoManager alloc] init] autorelease];
        CCUndoProbe *p = [[[CCUndoProbe alloc] init] autorelease];
        [u setGroupsByEvent:NO]; [u beginUndoGrouping];
        [(CCUndoProbe *)[u prepareWithInvocationTarget:p] setValue:61];
        [u endUndoGrouping]; [u undo]; check(@"undo",p.value==61);
    } @catch(id exc) { check(@"undo",NO); }
    @try {
        // Limit the appearance test to an otherwise unused containment class.
        [[UILabel appearanceWhenContainedInInstancesOfClasses:@[CCContainmentProbe.class]] setTextColor:UIColor.redColor];
        check(@"appearance", YES);
    } @catch(id exc) { check(@"appearance",NO); }
    NSString *log = [NSString stringWithContentsOfFile:[NSHomeDirectory() stringByAppendingPathComponent:@"Documents/GPTCompat16.log"]
                                              encoding:NSUTF8StringEncoding error:NULL];
    check(@"logged-once", [log componentsSeparatedByString:@"missing selector -[NSObject cc_missingSafetyScalar]"].count == 2);
    [text appendFormat:@"DONE safety pass=%d fail=%d\n",passed,failed];
    [text writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    fprintf(stderr,"[GPTCompat16][selftest:safety] %s",text.UTF8String);
}
#endif
