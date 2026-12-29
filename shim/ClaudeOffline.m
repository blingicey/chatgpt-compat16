// Only the logged-out simulator fixture. Fail Foundation network requests
// locally, without recording any address, header, body or response. Never
// link this protocol into the device library or use it on other profiles.
#import <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <stdio.h>
#import <stdlib.h>

@interface CCClaudeOffline : NSURLProtocol
@end
@implementation CCClaudeOffline
+ (BOOL)canInitWithRequest:(NSURLRequest *)request {
    NSString *scheme=request.URL.scheme.lowercaseString;
    return [scheme isEqualToString:@"https"] || [scheme isEqualToString:@"http"];
}
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }
- (void)startLoading {
    NSError *error=[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNotConnectedToInternet userInfo:nil];
    [self.client URLProtocol:self didFailWithError:error];
}
- (void)stopLoading {}
@end

// Global registration also covers legacy clients. URL sessions can supply
// an explicit protocol list, so keep the offline handler first there too.
static NSArray *(*originalProtocols)(id,SEL);
static NSArray *offlineProtocols(id configuration, SEL selector) {
    NSArray *others=originalProtocols(configuration,selector);
    if (others.firstObject==CCClaudeOffline.class) return others;
    return [@[CCClaudeOffline.class] arrayByAddingObjectsFromArray:others ?: @[]];
}

__attribute__((constructor)) static void ccOfflineFixture(void) {
    if (!getenv("CC_CLAUDE_OFFLINE")) return;
    @autoreleasepool {
        // The second one: tools/sim_run.sh, CC_RESIGNED=1.
        if (![@[@"com.anthropic.claude", @"org.compat16.resigned.claude"] containsObject:NSBundle.mainBundle.bundleIdentifier ?: @""]) return;
        Method getter=class_getInstanceMethod(NSURLSessionConfiguration.class,@selector(protocolClasses));
        if (!getter || ![NSURLProtocol registerClass:CCClaudeOffline.class]) abort();
        originalProtocols=(void *)method_getImplementation(getter);
        method_setImplementation(getter,(IMP)offlineProtocols);
        if (NSURLSessionConfiguration.defaultSessionConfiguration.protocolClasses.firstObject!=CCClaudeOffline.class ||
            NSURLSessionConfiguration.ephemeralSessionConfiguration.protocolClasses.firstObject!=CCClaudeOffline.class)
            abort();
        fputs("[GPTCompat16] offline Foundation fixture active\n",stderr);
    }
}
#endif
