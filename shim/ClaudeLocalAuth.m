// Adapted from px86-dev/Encore-Lite shims/mobile/LocalAuthPolicy.m at af53e2a (GPL-3.0).
// Changes: manual retain/release build, install from the library constructor only (LocalAuthentication is a
// load-time dependency of the app), the recognised failure is limited to the documented unknown-policy
// exception, the evaluation reply is delivered once on the main queue, simulator test hooks added.
//
// MAIN +0x25d1414 loads policy 3 (iOS 18's companion policy) and calls canEvaluatePolicy:error: at +0x25d141c
// with a null error pointer. iOS 16 LocalAuthentication raises NSInvalidArgumentException ("Unknown policy")
// for a policy value it does not know instead of returning NO. The system implementation always runs first.
// Only that documented exception becomes "not available" (LAErrorBiometryNotAvailable). Native answers,
// user denial, other errors and every other exception are passed through unchanged. Authentication is never
// reported as successful by this file.
#import <Foundation/Foundation.h>
#import <LocalAuthentication/LocalAuthentication.h>
#include <objc/runtime.h>
#include <stdatomic.h>

typedef BOOL (*CCCanEvaluateIMP)(id, SEL, NSInteger, NSError **);
typedef void (^CCEvaluateReply)(BOOL, NSError *);
typedef void (*CCEvaluateIMP)(id, SEL, NSInteger, NSString *, CCEvaluateReply);

static _Atomic(CCCanEvaluateIMP) ccOriginalCan = NULL;
static _Atomic(CCEvaluateIMP) ccOriginalEvaluate = NULL;

static NSError *ccPolicyUnavailable(NSInteger policy) {
    NSString *text = [NSString stringWithFormat:@"Authentication policy %ld is not available on this system.", (long)policy];
    return [NSError errorWithDomain:LAErrorDomain code:LAErrorBiometryNotAvailable
                           userInfo:@{NSLocalizedDescriptionKey: text}];
}

// The exception carries the LocalAuthentication error -1001 or the text "Unknown policy".
BOOL cc_la_unknown_policy_exception(NSException *exception) {
    if (![exception.name isEqualToString:NSInvalidArgumentException]) return NO;
    NSString *reason = exception.reason;
    if (!reason) return NO;
    if ([reason rangeOfString:@"Unknown policy"].location != NSNotFound) return YES;
    return [reason rangeOfString:LAErrorDomain].location != NSNotFound &&
           [reason rangeOfString:@"Code=-1001"].location != NSNotFound;
}

static BOOL ccCanEvaluatePolicy(id self, SEL _cmd, NSInteger policy, NSError **error) {
    CCCanEvaluateIMP original = atomic_load_explicit(&ccOriginalCan, memory_order_acquire);
    @try {
        return original(self, _cmd, policy, error);
    } @catch (NSException *exception) {
        if (!cc_la_unknown_policy_exception(exception)) @throw;
        if (error) *error = ccPolicyUnavailable(policy);
        return NO;
    }
}

static void ccEvaluatePolicy(id self, SEL _cmd, NSInteger policy, NSString *reason, CCEvaluateReply reply) {
    CCEvaluateIMP original = atomic_load_explicit(&ccOriginalEvaluate, memory_order_acquire);
    @try {
        original(self, _cmd, policy, reason, reply);
    } @catch (NSException *exception) {
        if (!cc_la_unknown_policy_exception(exception) || !reply) @throw;
        // The system did not accept the request, so it will not call the reply. Answer exactly once.
        CCEvaluateReply copy = [reply copy];
        NSError *failure = [ccPolicyUnavailable(policy) retain];
        dispatch_async(dispatch_get_main_queue(), ^{
            copy(NO, failure);
            [failure release];
            [copy release];
        });
    }
}

static void ccInstallPolicyGuard(void) {
    Class cls = objc_lookUpClass("LAContext");
    if (!cls) return;
    Method can = class_getInstanceMethod(cls, @selector(canEvaluatePolicy:error:));
    Method evaluate = class_getInstanceMethod(cls, @selector(evaluatePolicy:localizedReason:reply:));
    if (can && method_getImplementation(can) != (IMP)ccCanEvaluatePolicy) {
        atomic_store_explicit(&ccOriginalCan, (CCCanEvaluateIMP)method_getImplementation(can), memory_order_release);
        method_setImplementation(can, (IMP)ccCanEvaluatePolicy);
    }
    if (evaluate && method_getImplementation(evaluate) != (IMP)ccEvaluatePolicy) {
        atomic_store_explicit(&ccOriginalEvaluate, (CCEvaluateIMP)method_getImplementation(evaluate), memory_order_release);
        method_setImplementation(evaluate, (IMP)ccEvaluatePolicy);
    }
}

__attribute__((constructor)) static void ccLocalAuthConstructor(void) {
    if (@available(iOS 18.0, *)) return;
    ccInstallPolicyGuard();
}

#if TARGET_OS_SIMULATOR
// Test hooks: the original system answer (did it raise the documented exception?) and the guarded one.
// Results: 1 = YES, 0 = NO, 2 = documented unknown-policy exception, 3 = another exception, -1 = not installed.
int cc_la_test_native(NSInteger policy, long *code) {
    CCCanEvaluateIMP original = atomic_load_explicit(&ccOriginalCan, memory_order_acquire);
    if (!original) return -1;
    LAContext *context = [[LAContext alloc] init];
    NSError *error = nil;
    int result;
    @try {
        result = original(context, @selector(canEvaluatePolicy:error:), policy, &error) ? 1 : 0;
        if (code) *code = error ? error.code : 0;
    } @catch (NSException *exception) {
        result = cc_la_unknown_policy_exception(exception) ? 2 : 3;
    }
    [context release];
    return result;
}
int cc_la_test_guarded(NSInteger policy, BOOL withError, long *code, NSString **domain) {
    LAContext *context = [[LAContext alloc] init];
    NSError *error = nil;
    int result;
    @try {
        result = [context canEvaluatePolicy:policy error:withError ? &error : NULL] ? 1 : 0;
        if (code) *code = error ? error.code : 0;
        if (domain) *domain = error ? [[error.domain copy] autorelease] : nil;
    } @catch (NSException *exception) {
        result = cc_la_unknown_policy_exception(exception) ? 2 : 3;
    }
    [context release];
    return result;
}
// Evaluate an unsupported policy. Every reply is reported with its thread; the caller counts them.
int cc_la_test_evaluate(NSInteger policy, void (^done)(BOOL success, long code, BOOL mainThread)) {
    LAContext *context = [[LAContext alloc] init];
    int raised = 0;
    void (^report)(BOOL, long, BOOL) = [[done copy] autorelease];
    @try {
        [context evaluatePolicy:policy localizedReason:@"Compatibility test" reply:^(BOOL success, NSError *error) {
            report(success, error ? error.code : 0, [NSThread isMainThread]);
        }];
    } @catch (NSException *exception) {
        raised = cc_la_unknown_policy_exception(exception) ? 2 : 3;
    }
    [context release];
    return raised;
}
// Classification only: other names and reasons stay exceptions for the caller.
int cc_la_test_classify(void) {
    NSException *unknown = [NSException exceptionWithName:NSInvalidArgumentException
        reason:@"Error Domain=com.apple.LocalAuthentication Code=-1001 \"Unknown policy: '3'\"" userInfo:nil];
    NSException *other = [NSException exceptionWithName:NSInvalidArgumentException reason:@"reply must not be nil" userInfo:nil];
    NSException *range = [NSException exceptionWithName:NSRangeException reason:@"Unknown policy" userInfo:nil];
    return (cc_la_unknown_policy_exception(unknown) ? 1 : 0) | (cc_la_unknown_policy_exception(other) ? 2 : 0) |
           (cc_la_unknown_policy_exception(range) ? 4 : 0);
}
#endif
