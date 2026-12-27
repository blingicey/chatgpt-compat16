// iOS 16 only. No authentication content belongs in our diagnostics.
#import <AuthenticationServices/AuthenticationServices.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <TargetConditionals.h>
#import <mach-o/dyld.h>
#import <execinfo.h>
#import <dlfcn.h>

extern NSString *ccWebPart(id callback, int index);
typedef void (^CCWebCompletion)(NSURL *, NSError *);
typedef ASWebAuthenticationSession CCSession;
static NSError *failure(NSInteger code) {
    return [NSError errorWithDomain:ASWebAuthenticationSessionErrorDomain code:code userInfo:nil];
}
static NSError *unsupported(void) {
    return [NSError errorWithDomain:NSCocoaErrorDomain code:NSFeatureUnsupportedError userInfo:nil];
}

BOOL cc_web_same_origin(id cb, NSURL *url) {
    NSString *host=ccWebPart(cb,1);
    return host.length && url.host.length && [host caseInsensitiveCompare:url.host]==NSOrderedSame;
}
BOOL cc_web_matches(id cb, NSURL *url) {
    return cb && url && ((BOOL(*)(id,SEL,id))objc_msgSend)(cb,sel_registerName("matchesURL:"),url);
}

static BOOL customScheme(NSString *scheme) {
    if (![scheme isKindOfClass:NSString.class] || !scheme.length ||
        [@[@"http", @"https", @"file", @"data", @"javascript", @"about"] containsObject:scheme.lowercaseString]) return NO;
    for (NSUInteger i=0; i<scheme.length; ++i) {
        unichar c=[scheme characterAtIndex:i];
        if ((c>='a'&&c<='z') || (c>='A'&&c<='Z')) continue;
        if (!i || !((c>='0'&&c<='9') || c=='+' || c=='-' || c=='.')) return NO;
    }
    return YES;
}

// The app passes the same HTTPS matcher to two different parsers. Pin
// the consumer to the callback while its factory is running. Only a small
// enum survives dispatch. Never keep frames, addresses or request contents.
typedef NS_ENUM(int32_t, CCWebRoute) {
    CCUnknown, CCSwiftSSO, CCSwiftApple, CCWindowSSO, CCWindowApple
};
static char fragmentConsumer;
static CCWebRoute windowRoute(uintptr_t image) {
    // Window slot 32 rejects fields, otherwise *awaits slot 24*. In the
    // latter case +2e03e48 stores +2f271e0 as the continuation of slot 24.
    // +285d54 is a shared task-deallocation thunk, not a unique caller.
    // Prefer the actual slot 32 -> slot 24 return or a known dispatch
    // continuation. Async trace boundaries need not be adjacent.
    typedef size_t (*Trace)(void **, size_t, uint32_t *);
    Trace trace=(Trace)dlsym(RTLD_DEFAULT,"backtrace_async");
    if (!trace) return CCUnknown;
    void *frames[48];
    uint32_t task=0;
    size_t n=trace(frames,48,&task);
    CCWebRoute route=CCUnknown;
    BOOL window=NO, witness=NO;
    unsigned shared=0;
    for (size_t i=0; i<n && i<48; ++i) {
        // Async unwinders may add one to mark a synthetic return PC.
        uintptr_t pc=((uintptr_t)frames[i]-image)&~(uintptr_t)3;
        if (pc==0x2f1d8a0) window=YES;
        if (pc==0x285d54) {
            ++shared;
            if (window) witness=YES;
            continue;
        }
        if (pc==0x2f271e0 || pc==0x2f2603c) { route=CCWindowApple; break; }
        if (pc==0x2f1d1bc || pc==0x2f2316c) { route=CCWindowSSO; break; }
    }
#if TARGET_OS_SIMULATOR
    // The isolated probe invokes slot 24 directly. There is no app
    // business continuation in that case. Never infer a device consumer
    // from an unidentified parent or skip a later known continuation.
    if (route==CCUnknown && witness && getenv("CC_CLAUDE_PROBE")) route=CCWindowSSO;
    if (getenv("CC_CLAUDE_PROBE")) {
        static int previous=-1;
        if (previous!=route)
            fprintf(stderr,"[GPTCompat16][pack] window trace shared=%u window=%d witness=%d route=%d\n",
                    shared,window,witness,route);
        previous=route;
    }
#endif
    return route;
}
void ccWebRecordConsumer(id cb) {
    if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.anthropic.claude"]) return;
    extern int32_t cc_authorization_registration(void);
    if (!cc_authorization_registration()) return;
    uintptr_t image=(uintptr_t)_dyld_get_image_header(0);
    void *pcs[16];
    int count=backtrace(pcs,16);
    for (int i=0; i<count; ++i) {
        CCWebRoute route;
        switch ((uintptr_t)pcs[i]-image) {
            case 0x2d6bb70: route=CCSwiftApple; break;
            case 0x2d6bc40: route=CCSwiftSSO; break;
            case 0x1e1c0fc: route=windowRoute(image); break;
            default: continue;
        }
        objc_setAssociatedObject(cb,&fragmentConsumer,@(route),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        break;
    }
}
static CCWebRoute consumer(id cb) {
    return [objc_getAssociatedObject(cb,&fragmentConsumer) intValue];
}
BOOL cc_web_fragment_consumer(id cb) {
    return consumer(cb)==CCSwiftApple || consumer(cb)==CCWindowApple;
}
BOOL cc_web_query_consumer(id cb) {
    return consumer(cb)==CCSwiftSSO || consumer(cb)==CCWindowSSO;
}

BOOL cc_web_https_callback(id cb) {
    NSString *host=ccWebPart(cb,1), *path=ccWebPart(cb,2);
    if (ccWebPart(cb,0) || !host.length) return NO;
#if TARGET_OS_SIMULATOR
    if ([host isEqualToString:@"fixture.invalid"] && [path isEqualToString:@"/return"]) return YES;
#endif
    return [NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.anthropic.claude"] &&
        [host caseInsensitiveCompare:@"claude.ai"]==NSOrderedSame &&
        ([path isEqualToString:@"/sso-callback/ios"] || [path isEqualToString:@"/sso-callback/ios/"]);
}

// Check both the native and legacy completion before delivering the original
// URL. Take the block exactly once before calling code outside this object.
@interface CCWebReply : NSObject {
    CCWebCompletion _block;
    id _callback;
}
- (id)initWithCallback:(id)callback done:(CCWebCompletion)block;
- (void)finish:(NSURL *)url error:(NSError *)error;
@end
@implementation CCWebReply
- (id)initWithCallback:(id)callback done:(CCWebCompletion)block {
    if ((self=[super init])) { _callback=[callback retain]; _block=[block copy]; }
    return self;
}
- (void)finish:(NSURL *)url error:(NSError *)error {
    CCWebCompletion block;
    @synchronized (self) { block=_block; _block=nil; }
    if (!block) return;
    if (error) url=nil;
    else if (!url) error=failure(ASWebAuthenticationSessionErrorCodeCanceledLogin);
    else if (!cc_web_matches(_callback,url)) {
        url=nil;
        error=unsupported();
    }
    block(url,error);
    [block release];
}
- (void)dealloc { [_block release]; [_callback release]; [super dealloc]; }
@end

// The private UI adapter is instantiated only for the audited HTTPS case.
// Keep the AS object as the presentation-context argument on both paths.
@protocol CCWebSheet
- (id)initWithLocation:(NSURL *)location callback:(id)callback completion:(CCWebCompletion)completion;
- (BOOL)presentIn:(UIWindow *)window ephemeral:(BOOL)ephemeral;
- (void)stop;
- (void)invalidPresenter;
- (void)setAdditionalHeaderFields:(NSDictionary *)headers;
- (void)holdSession:(CCSession *)owner;
#if TARGET_OS_SIMULATOR
- (void)setLocalProbe:(BOOL)value;
#endif
@end

@interface CCWebHTTPS : ASWebAuthenticationSession {
    id<CCWebSheet> _sheet;
    BOOL _started, _windowWitness;
}
- (id)initForLocation:(NSURL *)location callback:(id)cb completion:(CCWebCompletion)completion;
@end
@implementation CCWebHTTPS
- (id)initForLocation:(NSURL *)location callback:(id)cb completion:(CCWebCompletion)completion {
    // Never start the superclass with a nil scheme. It supplies only the
    // public provider/ephemeral properties and type identity on iOS 16.
    self=[super initWithURL:location callbackURLScheme:nil completionHandler:^(NSURL *u,NSError *e){}];
    if (self) {
        _windowWitness=consumer(cb)==CCWindowSSO || consumer(cb)==CCWindowApple;
        _sheet=[(id<CCWebSheet>)[NSClassFromString(@"CCWebSheet16") alloc]
            initWithLocation:location callback:cb completion:completion];
    }
    return self;
}
- (void)setAdditionalHeaderFields:(NSDictionary *)fields { [_sheet setAdditionalHeaderFields:fields]; }
- (BOOL)start {
    if (_started || !_sheet || !NSThread.isMainThread) return NO;
    _started=YES;
    UIWindow *window=[self.presentationContextProvider presentationAnchorForWebAuthenticationSession:self];
    if (!window) return NO;
    if (![_sheet presentIn:window ephemeral:self.prefersEphemeralWebBrowserSession]) {
        // MAIN's window bridge translates AS errors on completion. Its
        // synchronous start failure does not preserve the same outer error.
        if (!_windowWitness) return NO;
        dispatch_async(dispatch_get_main_queue(), ^{ [_sheet invalidPresenter]; });
    }
    [_sheet holdSession:self];
    return YES;
}
- (void)cancel {
    if (NSThread.isMainThread) [_sheet stop];
    else dispatch_async(dispatch_get_main_queue(), ^{ [_sheet stop]; });
}
#if TARGET_OS_SIMULATOR
- (BOOL)beginLocalProbe {
    [_sheet setLocalProbe:YES];
    return [self start];
}
#endif
- (void)dealloc { [(id)_sheet release]; [super dealloc]; }
@end

#if TARGET_OS_SIMULATOR
// No network or actual presentation. Exercise the installed ObjC initializer,
// its retained reply, the preference and the Swift task wrapper.
static char testReply;
static BOOL testing;
#endif
static id ccInitWeb(id object, SEL sel, NSURL *url, id cb, CCWebCompletion completion) {
    NSString *scheme=ccWebPart(cb,0);
    BOOL custom=customScheme(scheme) && !ccWebPart(cb,1) && !ccWebPart(cb,2);
#if TARGET_OS_SIMULATOR
    // The app-process fixture may only enter the isolated test sheet.
    const char *mode=getenv("CC_CLAUDE_PROBE");
    if (mode && !strcmp(mode,"web") &&
        (custom || ![ccWebPart(cb,1) isEqual:@"fixture.invalid"])) {
        [object release];
        return nil;
    }
#endif
    // Unsupported HTTPS targets reach the failure completion, never a
    // session for an unrestricted destination. A synchronous NO here would
    // become presentationContextInvalid in WindowWebAuthenticator.
    BOOL https=ccWebPart(cb,1)!=nil;
    if (!url || !cb || !completion || (!custom && !https)) {
        [object release];
        return nil;
    }
    CCWebReply *reply=[[CCWebReply alloc] initWithCallback:cb done:completion];
    CCWebCompletion finish=^(NSURL *location, NSError *error) { [reply finish:location error:error]; };
    CCSession *session;
    if (custom) {
        session=[(CCSession *)object initWithURL:url callbackURLScheme:scheme completionHandler:finish];
    } else {
        [object release];
        session=[[CCWebHTTPS alloc] initForLocation:url callback:cb completion:finish];
    }
#if TARGET_OS_SIMULATOR
    if (testing && session) objc_setAssociatedObject(session,&testReply,reply,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
#endif
    [reply release];
    return session;
}
static SEL initializer(void) { return sel_registerName("initWithURL:callback:completionHandler:"); }
void ccInstallWebSession(void) {
    Class cls=ASWebAuthenticationSession.class;
    if (cls && !class_getInstanceMethod(cls,initializer()))
        class_addMethod(cls,initializer(),(IMP)ccInitWeb,"@@:@@@?");
}
CCSession *cc_web_session_create(NSURL *location, id cb, CCWebCompletion block) {
    typedef id (*Init)(id, SEL, NSURL *, id, CCWebCompletion);
    return ((Init)objc_msgSend)([ASWebAuthenticationSession alloc],initializer(),location,cb,block);
}
id cc_web_scheme_create(NSString *scheme) {
    Class cls=NSClassFromString(@"ASWebAuthenticationSessionCallback");
    return [((id(*)(id,SEL,id))objc_msgSend)(cls,sel_registerName("callbackWithCustomScheme:"),scheme) retain];
}
BOOL cc_web_embedded(CCSession *session) { return [session isMemberOfClass:CCWebHTTPS.class]; }
BOOL cc_web_send_headers(CCSession *session, NSDictionary *fields) {
    if (!fields.count) return YES;
    SEL s=sel_registerName("setAdditionalHeaderFields:");
    if (![session respondsToSelector:s]) return NO;
    ((void(*)(id,SEL,id))objc_msgSend)(session,s,fields);
    return YES;
}

#if TARGET_OS_SIMULATOR
// Verify exact table entries and asynchronous call records before projecting
// the original witnesses. The app's global authenticator is never accessed.
extern int32_t cc_authorization_registration(void);
const void *cc_web_test_table(BOOL window) {
    if (!cc_authorization_registration()) return NULL;
    const char *image=(const void *)_dyld_get_image_header(0);
    const void *const *table=(const void *)(image+(window ? 0x4763cd0 : 0x488b938));
    if (table[0]!=image+(window ? 0x3fa1f88 : 0x409dda8)) return NULL;
    for (int i=0; i<2; ++i) {
        const char *record=table[3+i];
        if (record!=image+(window ? 0x415c198 : 0x4183348)+8*i) return NULL;
        const char *target=record+*(const int32_t *)record;
        if (*(const uint32_t *)(record+4)!=32 ||
            target!=image+(window ? (i ? 0x2b089fc : 0x2e830b0) : (i ? 0x2e8dcf4 : 0x2e8a008)))
            return NULL;
    }
    return table;
}
// Inspect the original error existential the same way the app branches on
// WebAuthSessionError at MAIN+2c6523c. Display names are not an ABI contract.
struct CCWebErrorValue { const void *value, *metadata, *witness; };
extern void swift_getErrorValue(void *, void **, struct CCWebErrorValue *);
int32_t cc_web_test_tag(void *error) {
    if (!error || !cc_authorization_registration()) return -1;
    void *scratch=NULL;
    struct CCWebErrorValue v={};
    swift_getErrorValue(error,&scratch,&v);
    const char *image=(const void *)_dyld_get_image_header(0);
    // The Window slot rejects unsupported fields before opening a session.
    // Return a distinct test sentinel for that empty struct.
    if (v.metadata==image+0x479c088 &&
        *(const uintptr_t *)v.metadata==0x200 &&
        ((const void *const *)v.metadata)[1]==image+0x4263fe8) return 100;
    if (v.metadata!=image+0x47b9ae8 || !v.value ||
        *(const uintptr_t *)v.metadata!=0x201 ||
        ((const void *const *)v.metadata)[1]!=image+0x42a2bc0) return -2;
    return *(const uint8_t *)v.value;
}
extern void *swift_unknownObjectWeakAssign(void *, id);
id cc_web_test_window(UIWindow *window) {
    if (!cc_web_test_table(YES)) return nil;
    const char *image=(const void *)_dyld_get_image_header(0);
    Class cls=NSClassFromString(@"ClaudeCoreUIBase.WindowWebAuthenticator");
    if ((const void *)cls!=image+0x4bcd660) return nil;
    id owner=[[cls alloc] init];
    size_t offset=*(const uintptr_t *)(image+0x4c18b68);
    if (!owner || offset!=24 || class_getInstanceSize(cls)<offset+8) {
        [owner release];
        return nil;
    }
    if (window) swift_unknownObjectWeakAssign((char *)owner+offset,window);
    return owner;
}

int32_t cc_web_test_objc(id callback, NSURL *start, NSURL *target, BOOL userCancelled) {
    if (!testing) return -1;
    __block int calls=0;
    __block BOOL correct=NO;
    NSHashTable *weak=[[NSHashTable weakObjectsHashTable] retain];
    @autoreleasepool {
        CCSession *s=cc_web_session_create(start,callback,^(NSURL *value, NSError *error) {
            ++calls;
            correct=userCancelled ?
                (!value && [error.domain isEqual:ASWebAuthenticationSessionErrorDomain] &&
                 error.code==ASWebAuthenticationSessionErrorCodeCanceledLogin) :
                (!error && [target isEqual:value]);
        });
        if (s) {
            [weak addObject:s];
            CCWebReply *reply=objc_getAssociatedObject(s,&testReply);
            if (userCancelled) [reply finish:nil error:failure(ASWebAuthenticationSessionErrorCodeCanceledLogin)];
            else [reply finish:target error:nil];
            [reply finish:nil error:unsupported()];
            [s release];
        }
    }
    BOOL released=weak.anyObject==nil;
    [weak release];
    return !released ? -2 : !correct ? -3 : calls;
}
// Only the standalone host lacks application witness tables. Never set
// the marker for an application-process test, even on a simulator.
void cc_web_test_route(id cb, BOOL apple) {
    if (testing && !cc_authorization_registration() && [ccWebPart(cb,1) isEqual:@"fixture.invalid"])
        objc_setAssociatedObject(cb,&fragmentConsumer,@(apple ? CCSwiftApple : CCSwiftSSO),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
BOOL cc_web_test_present(CCSession *s) {
    return testing && [s isMemberOfClass:CCWebHTTPS.class] && [(CCWebHTTPS *)s beginLocalProbe];
}
void cc_web_test_enabled(BOOL enabled) { testing=enabled; }
id cc_web_test_https(void) {
    Class cls=NSClassFromString(@"ASWebAuthenticationSessionCallback");
    return [((id(*)(id,SEL,id,id))objc_msgSend)(cls,sel_registerName("callbackWithHTTPSHost:path:"),
        @"fixture.invalid",@"return") retain];
}
void cc_web_test_reply(CCSession *s, NSURL *url, NSError *error) {
    [(CCWebReply *)objc_getAssociatedObject(s,&testReply) finish:url error:error];
}
#endif
