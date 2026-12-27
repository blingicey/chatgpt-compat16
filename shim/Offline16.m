#import <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <stdatomic.h>
#import <stdio.h>
#import <unistd.h>
#import <errno.h>
#import <sys/socket.h>

// Restrict Internet sockets in this simulator process only. The test
// executable probes both address families without connecting anywhere.
static int cc_test_socket(int domain, int type, int protocol) {
    if ((domain == AF_INET || domain == AF_INET6) && getenv("CC_SIM_OFFLINE") &&
        getenv("SIMULATOR_DEVICE_NAME")) {
        errno = ENETDOWN;
        return -1;
    }
    return socket(domain, type, protocol);
}
__attribute__((used, section("__DATA,__interpose")))
static const struct { const void *local, *original; } cc_test_network = {
    (const void *)cc_test_socket, (const void *)socket
};

// Offline compatibility tests only. No request data, success response,
// session state or simulated server. Keep non-network document URLs intact.
static _Atomic unsigned denied;
unsigned cc_offline_denied(void) { return atomic_load(&denied); }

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
    atomic_fetch_add(&denied, 1);
    static dispatch_once_t once;
    dispatch_once(&once, ^{ fputs("[GPTCompat16] offline URL request refused\n", stderr); });
    [self.client URLProtocol:self didFailWithError:
        [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil]];
}
- (void)stopLoading {}
+ (void)load {
    if (!getenv("SIMULATOR_DEVICE_NAME") || !getenv("CC_SIM_OFFLINE")) return;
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
        // Prepend the refusal protocol even for custom configurations.
        // Also constrain the fallback HTTP(S) proxy to the local discard
        // endpoint. The standalone fixture tests the real session paths.
        Method proxy = class_getInstanceMethod(NSURLSessionConfiguration.class, @selector(connectionProxyDictionary));
        if (!proxy) _exit(78);
        method_setImplementation(proxy, imp_implementationWithBlock(^NSDictionary *(id config) {
            return @{@"HTTPEnable": @YES, @"HTTPProxy": @"127.0.0.1", @"HTTPPort": @1,
                     @"HTTPSEnable": @YES, @"HTTPSProxy": @"127.0.0.1", @"HTTPSPort": @1};
        }));
        if (NSURLSessionConfiguration.defaultSessionConfiguration.protocolClasses.firstObject != cls ||
            NSURLSessionConfiguration.ephemeralSessionConfiguration.protocolClasses.firstObject != cls)
            _exit(78);
        fputs("[GPTCompat16] offline URL policy active\n", stderr);
    }
}
@end
#endif
