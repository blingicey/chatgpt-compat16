// Passive APNs diagnostics. No delegate proxy, synthesized optional methods,
// authorization request, registration, notification or completion of our own.
#import <UIKit/UIKit.h>
#import <UserNotifications/UserNotifications.h>
#import <objc/runtime.h>
#import <TargetConditionals.h>
#include <dlfcn.h>
#include <stdatomic.h>
#include "SafetyNet.h"

static atomic_uint registrations, cancellations, tokens, failures, deliveries;

static void summary(void) {
    gptc_log("push: summary register=%u unregister=%u token=%u failure=%u remote=%u",
             atomic_load(&registrations), atomic_load(&cancellations), atomic_load(&tokens),
             atomic_load(&failures), atomic_load(&deliveries));
}

static const char *statusName(UNAuthorizationStatus s) {
    switch (s) {
        case UNAuthorizationStatusNotDetermined: return "notDetermined";
        case UNAuthorizationStatusDenied: return "denied";
        case UNAuthorizationStatusAuthorized: return "authorized";
        case UNAuthorizationStatusProvisional: return "provisional";
        case UNAuthorizationStatusEphemeral: return "ephemeral";
        default: return "unknown";
    }
}

// The embedded signature alone doesn't establish the effective entitlement.
// Keep the diagnostic optional, scoped to this task and to one public flag.
static const char *apsEnvironment(void) {
    CFTypeRef (*create)(CFAllocatorRef) = dlsym(RTLD_DEFAULT, "SecTaskCreateFromSelf");
    CFTypeRef (*copy)(CFTypeRef, CFStringRef, CFErrorRef *) =
        dlsym(RTLD_DEFAULT, "SecTaskCopyValueForEntitlement");
    CFTypeRef task = (create && copy) ? create(NULL) : NULL;
    if (!task) return "unavailable";
    CFErrorRef error = NULL;
    CFTypeRef value = copy(task, CFSTR("aps-environment"), &error);
    CFRelease(task);
    const char *result = error ? "unreadable" : "absent";
    if (value) {
        result = CFEqual(value, CFSTR("production")) ? "production" :
                 CFEqual(value, CFSTR("development")) ? "development" : "other";
        CFRelease(value);
    }
    if (error) CFRelease(error);
    return result;
}

static void settings(UNUserNotificationCenter *center) {
    [center getNotificationSettingsWithCompletionHandler:^(UNNotificationSettings *s) {
        gptc_log("push: authorization=%s alert=%ld lock=%ld center=%ld sound=%ld badge=%ld",
                 s ? statusName(s.authorizationStatus) : "unavailable", (long)s.alertSetting,
                 (long)s.lockScreenSetting, (long)s.notificationCenterSetting,
                 (long)s.soundSetting, (long)s.badgeSetting);
    }];
    // Alert-only pushes need not wake the process. This is a snapshot of
    // notifications still present, never a count of events this launch.
    [center getDeliveredNotificationsWithCompletionHandler:^(NSArray<UNNotification *> *notes) {
        unsigned long remote = 0;
        for (UNNotification *n in notes)
            if ([n.request.trigger isKindOfClass:UNPushNotificationTrigger.class]) remote++;
        gptc_log("push: delivered total=%lu remote=%lu", (unsigned long)notes.count, remote);
    }];
}

// Wrap each *existing* Method once, including an inherited implementation.
// The blocks capture the IMP and selector only, never the weak delegate.
// Do not replace a global forwarding implementation on NSObject/UIResponder.
typedef void (*Call0)(id, SEL);
typedef void (*Call1)(id, SEL, id);
typedef void (*Call2)(id, SEL, id, id);
typedef void (*Call3)(id, SEL, id, id, id);
typedef id (*Forward)(id, SEL, SEL);

static BOOL wrap(Class cls, SEL sel, unsigned args, IMP (^replacement)(IMP)) {
    if (!cls) return NO;
    Method m = class_getInstanceMethod(cls, sel);
    if (!m || method_getNumberOfArguments(m) != 2 + args) return NO;
    BOOL forward = sel == @selector(forwardingTargetForSelector:);
    if (forward && (m == class_getInstanceMethod(NSObject.class, sel) ||
                    m == class_getInstanceMethod(UIResponder.class, sel) ||
                    m == class_getInstanceMethod(NSProxy.class, sel))) return NO;
    char type[16];
    method_getReturnType(m, type, sizeof type);
    if (*type != (forward ? '@' : 'v')) return NO;
    for (unsigned i = 2; i < args + 2; i++) {
        method_getArgumentType(m, i, type, sizeof type);
        if (*type != (forward ? ':' : '@')) return NO;
    }
    static NSMutableSet *installed;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ installed = [NSMutableSet new]; });
    @synchronized(installed) {
        NSValue *key = [NSValue valueWithPointer:m];
        if (![installed containsObject:key]) {
            IMP next = replacement(method_getImplementation(m));
            if (!next) return NO;
            method_setImplementation(m, next);
            [installed addObject:key];
        }
    }
    return YES;
}

static BOOL appCallback(SEL s) {
    return s == @selector(application:didRegisterForRemoteNotificationsWithDeviceToken:) ||
           s == @selector(application:didFailToRegisterForRemoteNotificationsWithError:) ||
           s == @selector(application:didReceiveRemoteNotification:fetchCompletionHandler:) ||
           s == @selector(application:didReceiveRemoteNotification:);
}

static BOOL centerCallback(SEL s) {
    return s == @selector(userNotificationCenter:willPresentNotification:withCompletionHandler:) ||
           s == @selector(userNotificationCenter:didReceiveNotificationResponse:withCompletionHandler:);
}

static BOOL observeCallback(Class cls, SEL sel) {
    if (sel == @selector(application:didReceiveRemoteNotification:fetchCompletionHandler:)) {
        return wrap(cls, sel, 3, ^IMP(IMP old) {
            return imp_implementationWithBlock(^(id receiver, id app, id info, id completion) {
                atomic_fetch_add(&deliveries, 1);
                gptc_log("push: remote fetch");
                ((Call3)old)(receiver, sel, app, info, completion);
            });
        });
    }
    if (centerCallback(sel)) {
        BOOL isResponse = sel == @selector(userNotificationCenter:didReceiveNotificationResponse:withCompletionHandler:);
        return wrap(cls, sel, 3, ^IMP(IMP old) {
            return imp_implementationWithBlock(^(id receiver, id center, id event, id completion) {
                UNNotification *note = isResponse ? [(UNNotificationResponse *)event notification] : event;
                BOOL remote = [note.request.trigger isKindOfClass:UNPushNotificationTrigger.class];
                if (remote && !isResponse) atomic_fetch_add(&deliveries, 1);
                gptc_log("push: %s %s", remote ? "remote" : "local", isResponse ? "response" : "foreground");
                ((Call3)old)(receiver, sel, center, event, completion);
            });
        });
    }
    return wrap(cls, sel, 2, ^IMP(IMP old) {
        return imp_implementationWithBlock(^(id receiver, id app, id value) {
            if (sel == @selector(application:didRegisterForRemoteNotificationsWithDeviceToken:)) {
                atomic_fetch_add(&tokens, 1);
                gptc_log("push: token length=%lu", (unsigned long)[(NSData *)value length]);
            } else if (sel == @selector(application:didFailToRegisterForRemoteNotificationsWithError:)) {
                atomic_fetch_add(&failures, 1);
                NSError *e = value;
                gptc_log("push: failure domain=%.128s code=%ld", e.domain.UTF8String ?: "?", (long)e.code);
            } else {
                atomic_fetch_add(&deliveries, 1);
                gptc_log("push: remote legacy");
            }
            ((Call2)old)(receiver, sel, app, value);
        });
    });
}

// SwiftUI may forward a selector to its adaptor. Observe the actual result of
// fast forwarding, without calling it speculatively or changing the target.
static BOOL observeForwarding(Class cls) {
    SEL f = @selector(forwardingTargetForSelector:);
    return wrap(cls, f, 1, ^IMP(IMP old) {
        return imp_implementationWithBlock(^id(id receiver, SEL s) {
            id target = ((Forward)old)(receiver, f, s);
            if (target && target != receiver && (appCallback(s) || centerCallback(s))) {
                if (!observeCallback(object_getClass(target), s))
                    observeForwarding(object_getClass(target));
            }
            return target;
        });
    });
}

static void observeDelegate(id delegate, BOOL app) {
    Class cls = object_getClass(delegate);
    if (app) {
        BOOL success = observeCallback(cls, @selector(application:didRegisterForRemoteNotificationsWithDeviceToken:));
        BOOL failure = observeCallback(cls, @selector(application:didFailToRegisterForRemoteNotificationsWithError:));
        BOOL fetch = observeCallback(cls, @selector(application:didReceiveRemoteNotification:fetchCompletionHandler:));
        BOOL legacy = observeCallback(cls, @selector(application:didReceiveRemoteNotification:));
        BOOL forward = (!success || !failure || !fetch) && observeForwarding(cls);
        gptc_log("push: app hooks delegate=%d token=%d failure=%d fetch=%d legacy=%d forward=%d",
                 !!cls, success, failure, fetch, legacy, forward);
    } else {
        BOOL present = observeCallback(cls, @selector(userNotificationCenter:willPresentNotification:withCompletionHandler:));
        BOOL response = observeCallback(cls, @selector(userNotificationCenter:didReceiveNotificationResponse:withCompletionHandler:));
        BOOL forward = (!present || !response) && observeForwarding(cls);
        gptc_log("push: center hooks delegate=%d foreground=%d response=%d forward=%d", !!cls, present, response, forward);
    }
}

// A SwiftUI delegate can instead use full forwarding. Only after launch,
// cover callbacks known to exist on the adaptor but absent on UIKit's object.
// Do not wrap both ends of an explicitly implemented forwarding method.
static void observeAdaptor(Class delegate, const char *name) {
    SEL callbacks[] = { @selector(application:didRegisterForRemoteNotificationsWithDeviceToken:),
                        @selector(application:didFailToRegisterForRemoteNotificationsWithError:),
                        @selector(application:didReceiveRemoteNotification:fetchCompletionHandler:) };
    Class adaptor = Nil;
    unsigned mask = 0;
    for (unsigned i = 0; i < sizeof(callbacks) / sizeof(*callbacks); i++) {
        if (delegate && class_getInstanceMethod(delegate, callbacks[i])) continue;
        if (!adaptor) adaptor = objc_lookUpClass(name);
        if (!adaptor) return;
        if (observeCallback(adaptor, callbacks[i])) mask |= 1u << i;
    }
    if (mask) gptc_log("push: adaptor hooks token=%d failure=%d fetch=%d", !!(mask & 1), !!(mask & 2), !!(mask & 4));
}

static BOOL observeSetter(Class cls, BOOL app) {
    SEL sel = @selector(setDelegate:);
    return wrap(cls, sel, 1, ^IMP(IMP old) {
        return imp_implementationWithBlock(^(id receiver, id delegate) {
            observeDelegate(delegate, app);
            ((Call1)old)(receiver, sel, delegate);
        });
    });
}

static void observeRegistration(Class cls, BOOL cancel) {
    SEL sel = cancel ? @selector(unregisterForRemoteNotifications) : @selector(registerForRemoteNotifications);
    BOOL ok = wrap(cls, sel, 0, ^IMP(IMP old) {
        return imp_implementationWithBlock(^(id app) {
            atomic_fetch_add(cancel ? &cancellations : &registrations, 1);
            gptc_log("push: %s", sel_getName(sel));
            ((Call0)old)(app, sel);
        });
    });
    if (!ok) gptc_log("push: cannot observe %s", sel_getName(sel));
}

static void install(Class app, Class center) {
    observeRegistration(app, NO);
    observeRegistration(app, YES);
    if (!observeSetter(app, YES)) gptc_log("push: app delegate setter unavailable");
    if (!observeSetter(center, NO)) gptc_log("push: center delegate setter unavailable");
}

__attribute__((constructor)) static void ccPushStart(void) {
    @autoreleasepool {
#if TARGET_OS_SIMULATOR
        if (getenv("CC_SURVEY") && atoi(getenv("CC_SURVEY"))) return;
#endif
        install(UIApplication.class, UNUserNotificationCenter.class);
        NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
        [nc addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil queue:nil
                    usingBlock:^(NSNotification *n) {
            UIApplication *app = UIApplication.sharedApplication;
            UNUserNotificationCenter *center = UNUserNotificationCenter.currentNotificationCenter;
            // Also catch delegates set internally, without the public setters.
            observeDelegate(app.delegate, YES);
            observeAdaptor(object_getClass(app.delegate), "_TtC18ChatGPTAppLauncher18ChatGPTAppDelegate");
            observeDelegate(center.delegate, NO);
            gptc_log("push: aps-environment=%s", apsEnvironment());
            if (n.userInfo[UIApplicationLaunchOptionsRemoteNotificationKey])
                gptc_log("push: remote launch");
            settings(center);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 8 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                // The UIKit registration getter can synchronously wait on PushKit.
                // Report only the callbacks already observed by this process.
                summary();
            });
        }];
        [nc addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:nil
                    usingBlock:^(NSNotification *n) {
            settings(UNUserNotificationCenter.currentNotificationCenter);
        }];
        [nc addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:nil
                    usingBlock:^(NSNotification *n) { summary(); }];
    }
}

#if TARGET_OS_SIMULATOR
void gptc_test_push_adaptor(Class delegate, const char *name) {
    observeAdaptor(delegate, name);
}

void gptc_test_push_install(Class appClass, id center) {
    install(appClass, object_getClass(center));
    settings(center);
}
#endif
