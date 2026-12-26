#import <Foundation/Foundation.h>
#import <LocalAuthentication/LocalAuthentication.h>
#import <AuthenticationServices/AuthenticationServices.h>
#import <WebKit/WebKit.h>
#import <objc/runtime.h>
#import <objc/message.h>

// There is no provider settings pane on this OS. Complete the caller's
// asynchronous request with an error without opening any settings.
static void ccUnsupportedSettings(void (^completion)(NSError *)) {
    if (completion) dispatch_async(dispatch_get_main_queue(), ^{
        completion([NSError errorWithDomain:NSCocoaErrorDomain code:NSFeatureUnsupportedError userInfo:nil]);
    });
}
#pragma clang diagnostic ignored "-Wincomplete-implementation"
@implementation ASSettingsHelper
+ (void)openCredentialProviderAppSettingsWithCompletionHandler:(void (^)(NSError *))completion {
    ccUnsupportedSettings(completion);
}
@end

// MAIN +0x25d225c queries domainState.companion.availableCompanionTypes.
// Keep both non-optional Objective-C receivers alive until the Swift
// getter supplies the empty set. Do not report any authentication state.
@interface CCUnavailableDomainState : NSObject
@end
@implementation CCUnavailableDomainState
- (id)companion { return self; }
- (NSSet *)availableCompanionTypes { return [NSSet set]; }
@end
static id ccNoDomainState(id receiver, SEL command) {
    return [[[CCUnavailableDomainState alloc] init] autorelease];
}
__attribute__((constructor)) static void ccInstallDomainState(void) {
    Class cls = [LAContext class];
    SEL selector = sel_registerName("domainState");
    if (cls && !class_getInstanceMethod(cls, selector))
        class_addMethod(cls, selector, (IMP)ccNoDomainState, "@@:");
}

// MAIN +0x2996130 and +0x299655c both assign a non-failover SOCKS proxy
// to an ephemeral store before creating the view. Never discard that
// requirement by allowing a direct connection on iOS 16. Only install the
// check after this particular setter is called. Leave other stores alone.
static char ccRestrictedKey;
static id (*ccWebInit)(id, SEL, CGRect, WKWebViewConfiguration *);

static BOOL ccNoWebHosts(WKWebViewConfiguration *config) {
    SEL getter = sel_registerName("_allowedNetworkHosts");
    if (![config respondsToSelector:getter]) return NO;
    id hosts = ((id (*)(id, SEL))objc_msgSend)(config, getter);
    return [hosts isKindOfClass:[NSSet class]] && [hosts count] == 0;
}
static BOOL ccDenyWebHosts(WKWebViewConfiguration *config) {
    SEL setter = sel_registerName("_setAllowedNetworkHosts:");
    if (![config respondsToSelector:setter]) return NO;
    ((void (*)(id, SEL, id))objc_msgSend)(config, setter, [NSSet set]);
    return ccNoWebHosts(config);
}
// A compatible blank view, including a genuine observable scrollView.
// It has no page, cannot load content and never inherits message handlers,
// a user script, data store or navigation delegate from the original.
@interface CCUnavailablePreview : WKWebView <WKNavigationDelegate>
@end
@implementation CCUnavailablePreview
- (WKNavigation *)loadRequest:(NSURLRequest *)request { return nil; }
- (WKNavigation *)loadHTMLString:(NSString *)string baseURL:(NSURL *)url { return nil; }
- (WKNavigation *)loadFileURL:(NSURL *)url allowingReadAccessToURL:(NSURL *)root { return nil; }
- (WKNavigation *)loadData:(NSData *)data MIMEType:(NSString *)mime
 characterEncodingName:(NSString *)encoding baseURL:(NSURL *)url { return nil; }
- (WKNavigation *)loadFileRequest:(NSURLRequest *)request allowingReadAccessToURL:(NSURL *)root { return nil; }
- (WKNavigation *)loadSimulatedRequest:(NSURLRequest *)request response:(NSURLResponse *)response
 responseData:(NSData *)data { return nil; }
- (WKNavigation *)loadSimulatedRequest:(NSURLRequest *)request responseHTMLString:(NSString *)string { return nil; }
- (WKNavigation *)reload { return nil; }
- (WKNavigation *)reloadFromOrigin { return nil; }
- (void)setNavigationDelegate:(id<WKNavigationDelegate>)delegate { [super setNavigationDelegate:self]; }
- (void)webView:(WKWebView *)webView decidePolicyForNavigationAction:(WKNavigationAction *)action
 decisionHandler:(void (^)(WKNavigationActionPolicy))handler { handler(WKNavigationActionPolicyCancel); }
- (void)evaluateJavaScript:(NSString *)script completionHandler:(void (^)(id,NSError *))handler {
    if (handler) dispatch_async(dispatch_get_main_queue(), ^{
        handler(nil,[NSError errorWithDomain:NSCocoaErrorDomain code:NSFeatureUnsupportedError userInfo:nil]);
    });
}
@end

static WKWebView *ccUnavailablePreview(CGRect frame) {
    WKWebViewConfiguration *local=[[[WKWebViewConfiguration alloc] init] autorelease];
    local.websiteDataStore=WKWebsiteDataStore.nonPersistentDataStore;
    local.defaultWebpagePreferences.allowsContentJavaScript=NO;
    CCUnavailablePreview *view=ccWebInit([CCUnavailablePreview alloc],
        @selector(initWithFrame:configuration:),frame,local);
    view.navigationDelegate=view;
    view.userInteractionEnabled=NO;
    UILabel *message=[[[UILabel alloc] initWithFrame:view.bounds] autorelease];
    message.autoresizingMask=UIViewAutoresizingFlexibleWidth|UIViewAutoresizingFlexibleHeight;
    message.text=@"Preview unavailable";
    message.textAlignment=NSTextAlignmentCenter;
    message.textColor=UIColor.secondaryLabelColor;
    message.adjustsFontForContentSizeCategory=YES;
    [view addSubview:message];
    return view;
}

#if TARGET_OS_SIMULATOR
static char ccPreviewFailure;
void cc_preview_force(WKWebsiteDataStore *store,int32_t failure) {
    if (getenv("CC_TEST_HOST")) objc_setAssociatedObject(store,&ccPreviewFailure,@(failure),OBJC_ASSOCIATION_RETAIN);
}
#endif

static id ccRestrictedInit(id view, SEL command, CGRect frame, WKWebViewConfiguration *config) {
    if (!objc_getAssociatedObject(config.websiteDataStore, &ccRestrictedKey))
        return ccWebInit(view, command, frame, config);
    int phase=0;
#if TARGET_OS_SIMULATOR
    phase=[objc_getAssociatedObject(config.websiteDataStore,&ccPreviewFailure) intValue];
#endif
    if (phase==1 || !ccDenyWebHosts(config)) {
        [view release];
        return ccUnavailablePreview(frame);
    }
    WKWebView *result = ccWebInit(view, command, frame, config);
    // The view copies its configuration. Verify the copy before the
    // caller receives the view and can load any content.
    if (!result || phase==2 || !ccNoWebHosts(result.configuration)) {
        [result release];
        return ccUnavailablePreview(frame);
    }
    return result;
}
void cc_restrict_web_store(WKWebsiteDataStore *store) {
    if (!store || store.isPersistent) return;
    objc_setAssociatedObject(store, &ccRestrictedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Method method = class_getInstanceMethod([WKWebView class], @selector(initWithFrame:configuration:));
        ccWebInit = (void *)method_getImplementation(method);
        method_setImplementation(method, (IMP)ccRestrictedInit);
    });
}

#if TARGET_OS_SIMULATOR
// Exercise only the local failure path. No settings or session API is called.
void cc_check_settings_reply(void (^finish)(int32_t)) {
    __block int32_t count = 0;
    ccUnsupportedSettings(^(NSError *error) {
        count += [error.domain isEqual:NSCocoaErrorDomain] &&
            error.code == NSFeatureUnsupportedError && [NSThread isMainThread] ? 1 : -10;
    });
    dispatch_async(dispatch_get_main_queue(), ^{ finish(count); });
}
int cc_check_restricted_store(WKWebsiteDataStore *store, WKWebsiteDataStore *other) {
    if (!getenv("SIMULATOR_DEVICE_NAME") || !ccWebInit) return -1;
    WKWebViewConfiguration *a = [[[WKWebViewConfiguration alloc] init] autorelease];
    WKWebViewConfiguration *b = [[[WKWebViewConfiguration alloc] init] autorelease];
    a.websiteDataStore = store;
    b.websiteDataStore = other;
    if (store == other || !objc_getAssociatedObject(store, &ccRestrictedKey) ||
        objc_getAssociatedObject(b.websiteDataStore, &ccRestrictedKey)) return -2;
    if (![a respondsToSelector:sel_registerName("_setAllowedNetworkHosts:")]) return -3;
    if (![a respondsToSelector:sel_registerName("_allowedNetworkHosts")]) return -4;
    // Exercise the installed initializer and re-read the view's own copy
    // of the configuration. No document, URL or script is ever loaded.
    WKWebView *view = [[[WKWebView alloc] initWithFrame:CGRectZero configuration:a] autorelease];
    if (!view) return -5;
    return ccNoWebHosts(view.configuration) ? 1 : -6;
}
#endif
