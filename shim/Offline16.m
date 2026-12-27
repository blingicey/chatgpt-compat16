#import <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <stdio.h>
#import <unistd.h>

// Offline compatibility tests only. No request data, success response,
// session state or simulated server. Keep non-network document URLs intact.
@interface CCOffline16 : NSURLProtocol
@end
@implementation CCOffline16
+ (BOOL)canInitWithRequest:(NSURLRequest *)request {
    NSString *scheme = request.URL.scheme.lowercaseString;
    return [scheme isEqual:@"https"] || [scheme isEqual:@"http"] ||
           [scheme isEqual:@"wss"] || [scheme isEqual:@"ws"];
}
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }
- (void)startLoading {
    static dispatch_once_t once;
    dispatch_once(&once, ^{ fputs("[GPTCompat16] offline URL request refused\n", stderr); });
    [self.client URLProtocol:self didFailWithError:
        [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil]];
}
- (void)stopLoading {}
+ (void)load {
    if (!getenv("SIMULATOR_DEVICE_NAME") || !getenv("CC_SIM_OFFLINE")) return;
    // Deny outbound IP sockets for this process as well. Never change the
    // host firewall or network settings of the runner or any other process.
    int (*restrictIP)(const char *, uint64_t, char **) = dlsym(RTLD_DEFAULT, "sandbox_init");
    int applied = restrictIP ? restrictIP("(version 1)(allow default)(deny network-outbound (remote ip \"*:*\"))", 0, NULL) : -1;
    @autoreleasepool {
        Class cls = self;
        Method method = class_getInstanceMethod(NSURLSessionConfiguration.class, @selector(protocolClasses));
        if (!method || ![NSURLProtocol registerClass:cls]) _exit(78);
        NSArray *(*original)(id,SEL) = (void *)method_getImplementation(method);
        method_setImplementation(method, imp_implementationWithBlock(^NSArray *(id config) {
            NSArray *classes = original(config, @selector(protocolClasses));
            if (classes.firstObject == cls) return classes;
            return [@[cls] arrayByAddingObjectsFromArray:classes ?: @[]];
        }));
        fprintf(stderr, "[GPTCompat16] offline URL policy active IP restriction=%d available=%d\n",
                applied == 0, restrictIP != NULL);
        if (applied && !getenv("CC_TEST_HOST")) _exit(78);
    }
}
@end
#endif
