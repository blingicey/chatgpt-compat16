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
    CCUnknown, CCSwiftSSO, CCSwiftApple, CCWindowSSO, CCWindowApple, CCWindowUnknown
};
static char callbackConsumer;
extern int32_t cc_authorization_registration(void);
static uintptr_t webImage(void) {
    // Checks __text size before inspecting the pinned iOS 16 port's callers.
    if (!cc_authorization_registration() ||
        ![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.anthropic.claude"]) return 0;
    uintptr_t image=(uintptr_t)_dyld_get_image_header(0);
    // callbackWithHTTPSHost:path: inside +295b464, then its three BLs.
    if (*(const uint32_t *)(image+0x295b498)!=0x943f55cd ||
        *(const uint32_t *)(image+0x2d6bb6c)!=0x97efbe3e ||
        *(const uint32_t *)(image+0x2d6bc3c)!=0x97efbe0a ||
        *(const uint32_t *)(image+0x1e1c0f8)!=0x942cfcdb) return 0;
    return image;
}
static CCWebRoute consumer(id cb) {
    return [objc_getAssociatedObject(cb,&callbackConsumer) intValue];
}

// The first four callers load witness slots 24, 24, 32 and 24. Window
// slot 32 rejects fields and otherwise awaits slot 24. The last two are
// the continuations stored just before the SwiftUI authenticate calls.
static const struct {
    uint32_t check, instruction, store, resume;
    CCWebRoute route;
} parents[]={
    {0x2c43e80,0xf9400ee9,0x2c43e8c,0x2f1d1bc,CCWindowSSO},
    {0x2e13e20,0xf9400e69,0x2e13e2c,0x2f2316c,CCWindowSSO},
    {0x2c41994,0xf94012e9,0x2c419a0,0x2f2603c,CCWindowApple},
    {0x2e03e3c,0xf9400d09,0x2e03e48,0x2f271e0,CCWindowApple},
    {0x2d6bcac,0x142ecac9,0x2d6bc80,0x2f20bdc,CCSwiftSSO},
    {0x2d6bbd8,0x142ecafe,0x2d6bbb0,0x2f2076c,CCSwiftApple}
};
static uintptr_t parentPC(uintptr_t image, size_t i) {
    if (*(const uint32_t *)(image+parents[i].check)!=parents[i].instruction) return 0;
    uintptr_t site=image+parents[i].store;
    const uint32_t *insn=(const uint32_t *)site;
    // Decode ADRP/ADD/STR x8,[x0,#8]. All six displacements are positive.
    if ((insn[0]&0x9f80001f)!=0x90000008 || (insn[1]&0xffc003ff)!=0x91000108 ||
        insn[2]!=0xf9000408) return 0;
    uintptr_t pages=((insn[0]>>3)&0x1ffffc) | ((insn[0]>>29)&3);
    uintptr_t pc=(site&~(uintptr_t)4095)+(pages<<12)+((insn[1]>>10)&4095);
    return pc==image+parents[i].resume ? pc : 0;
}
static CCWebRoute parentRoute(uintptr_t image, BOOL window, void *const *frames, size_t count) {
    // +285d54 is a shared task-deallocation thunk, never a unique caller.
    for (size_t i=0; i<count; ++i) {
        // Async unwinders may add one to mark a synthetic return PC.
        uintptr_t pc=(uintptr_t)frames[i]&~(uintptr_t)1;
        for (size_t j=0; j<sizeof(parents)/sizeof(parents[0]); ++j) {
            if (pc!=image+parents[j].resume) continue;
            if (window!=(j<4) || !parentPC(image,j)) return window ? CCWindowUnknown : CCUnknown;
            return parents[j].route;
        }
    }
    return window ? CCWindowUnknown : CCUnknown;
}
static CCWebRoute asyncRoute(uintptr_t image, BOOL window) {
    typedef size_t (*Trace)(void **, size_t, uint32_t *);
    Trace trace=(Trace)dlsym(RTLD_DEFAULT,"backtrace_async");
    if (!trace) return window ? CCWindowUnknown : CCUnknown;
    void *frames[48];
    uint32_t task=0;
    size_t n=trace(frames,48,&task);
    return parentRoute(image,window,frames,MIN(n,48));
}
static CCWebRoute factoryRoute(uintptr_t offset) {
    switch (offset) {
        case 0x2d6bb70: return CCSwiftApple;
        case 0x2d6bc40: return CCSwiftSSO;
        case 0x1e1c0fc: return CCWindowUnknown;
        default: return CCUnknown;
    }
}
static void recordRoute(id cb, CCWebRoute route) {
    if (route!=CCUnknown) objc_setAssociatedObject(cb,&callbackConsumer,@(route),OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
void ccWebRecordConsumer(id cb) {
    uintptr_t image=webImage();
    if (!image) return;
    void *pcs[16];
    int count=backtrace(pcs,16);
    for (int i=0; i<count; ++i) {
        CCWebRoute route=factoryRoute((uintptr_t)pcs[i]-image);
        if (route==CCUnknown) continue;
        recordRoute(cb,route==CCWindowUnknown ? asyncRoute(image,YES) : route);
        return;
    }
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
- (BOOL)cancelTask;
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
        CCWebRoute route=consumer(cb);
        _windowWitness=route==CCWindowSSO || route==CCWindowApple || route==CCWindowUnknown;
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
- (BOOL)cancelTask { return [_sheet cancelTask]; }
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
        // A truncated factory trace gets one more chance at the bridge.
        // Window passes that very callback in x3 to the initializer at
        // +1e1c170. Preserve its error ABI even when no parent is visible.
        CCWebRoute route=consumer(cb);
        if (route==CCUnknown || route==CCWindowUnknown) {
            uintptr_t image=webImage();
            if (image && (uintptr_t)__builtin_return_address(0)==image+0x1e1c174 &&
                *(const uint32_t *)(image+0x1e1c168)==0xaa1a03e3 &&
                *(const uint32_t *)(image+0x1e1c170)==0x946c7058)
                recordRoute(cb,asyncRoute(image,YES));
        }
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
    // The SwiftUI bridge runs in the initiating task. A unique resume
    // record can recover a missed factory without relying on header fields.
    if (cb && consumer(cb)==CCUnknown && ccWebPart(cb,1)) {
        uintptr_t image=webImage();
        if (image) recordRoute(cb,asyncRoute(image,NO));
    }
    typedef id (*Init)(id, SEL, NSURL *, id, CCWebCompletion);
    return ((Init)objc_msgSend)([ASWebAuthenticationSession alloc],initializer(),location,cb,block);
}
id cc_web_scheme_create(NSString *scheme) {
    Class cls=NSClassFromString(@"ASWebAuthenticationSessionCallback");
    return [((id(*)(id,SEL,id))objc_msgSend)(cls,sel_registerName("callbackWithCustomScheme:"),scheme) retain];
}
BOOL cc_web_embedded(CCSession *session) { return [session isMemberOfClass:CCWebHTTPS.class]; }
BOOL cc_web_cancel_task(CCSession *session) {
    return NSThread.isMainThread && cc_web_embedded(session) && [(CCWebHTTPS *)session cancelTask];
}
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
// Test the production frame decision without running a business continuation
// or overriding the route of any application callback.
BOOL cc_web_test_parent(int32_t index) {
    uintptr_t image=webImage();
    if (!image || index<0 || index>7) return NO;
    void *frames[]={(void *)(image+0x285d55),(void *)(image+0x2f1d8a1),(void *)(image+0x285d55),NULL};
    if (index==4) return factoryRoute(0x1e1c0fc)==CCWindowUnknown &&
        parentRoute(image,YES,frames,3)==CCWindowUnknown;
    if (index==7) return factoryRoute(0x295b49c)==CCUnknown && parentRoute(image,NO,frames,3)==CCUnknown;
    BOOL window=index<4;
    uintptr_t pc=parentPC(image,window ? index : index-1);
    if (!pc) return NO;
    frames[3]=(void *)(pc+(index&1));
    CCWebRoute want=window ? (index<2 ? CCWindowSSO : CCWindowApple) :
        (index==5 ? CCSwiftSSO : CCSwiftApple);
    return (window || factoryRoute(index==5 ? 0x2d6bc40 : 0x2d6bb70)==want) &&
        parentRoute(image,window,frames,4)==want &&
        parentRoute(image,!window,frames,4)==(window ? CCUnknown : CCWindowUnknown);
}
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
        recordRoute(cb,apple ? CCSwiftApple : CCSwiftSSO);
}
void cc_web_test_unclassified(id cb) {
    if (testing && !cc_authorization_registration() && [ccWebPart(cb,1) isEqual:@"fixture.invalid"])
        objc_setAssociatedObject(cb,&callbackConsumer,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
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
