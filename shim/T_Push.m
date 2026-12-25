#import <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#import <UIKit/UIKit.h>
#import <UserNotifications/UserNotifications.h>
#import <objc/runtime.h>
#import <dlfcn.h>

// No call to UIKit registration, authorization, delivery or a real delegate.
// These objects exercise the same IMP installation as the device code.
@interface CCPushTestApp : NSObject
@property(nonatomic, assign) id delegate;
@property(nonatomic) int registrations, cancellations;
@end
@implementation CCPushTestApp
- (void)registerForRemoteNotifications { _registrations++; }
- (void)unregisterForRemoteNotifications { _cancellations++; }
@end

@interface CCPushTestCenter : NSObject
@property(nonatomic, assign) id delegate;
@property(nonatomic) int queries, historyQueries;
@property(nonatomic, assign) NSArray *history;
@end
@implementation CCPushTestCenter
- (NSInteger)authorizationStatus { return UNAuthorizationStatusProvisional; }
- (NSInteger)alertSetting { return UNNotificationSettingDisabled; }
- (NSInteger)soundSetting { return UNNotificationSettingEnabled; }
- (NSInteger)badgeSetting { return UNNotificationSettingEnabled; }
- (NSInteger)lockScreenSetting { return UNNotificationSettingDisabled; }
- (NSInteger)notificationCenterSetting { return UNNotificationSettingEnabled; }
- (void)getNotificationSettingsWithCompletionHandler:(void (^)(id))reply {
    _queries++;
    reply(self);
}
- (void)getDeliveredNotificationsWithCompletionHandler:(void (^)(NSArray *))reply {
    _historyQueries++;
    reply(_history);
}
@end

@interface CCPushTestMessage : NSObject
@property(nonatomic) BOOL remote;
@end
@implementation CCPushTestMessage
- (id)notification { return self; }
- (id)request { return self; }
- (id)trigger { return _remote ? self : nil; }
- (BOOL)isKindOfClass:(Class)c { return c == UNPushNotificationTrigger.class || [super isKindOfClass:c]; }
- (NSString *)description { return @"fixture-payload-must-stay-private"; }
@end

@interface CCPushTestDelegate : NSObject {
@public
    int success, failure, background, foreground, response;
    id expectedApp, expectedCenter, expectedToken, expectedError, expectedMessage, expectedInfo;
}
@end
@implementation CCPushTestDelegate
- (void)application:(id)a didRegisterForRemoteNotificationsWithDeviceToken:(NSData *)t {
    if (a == expectedApp && t == expectedToken && _cmd == @selector(application:didRegisterForRemoteNotificationsWithDeviceToken:)) success++;
}
- (void)application:(id)a didFailToRegisterForRemoteNotificationsWithError:(NSError *)e {
    if (a == expectedApp && e == expectedError) failure++;
}
- (void)application:(id)a didReceiveRemoteNotification:(id)i fetchCompletionHandler:(void (^)(UIBackgroundFetchResult))done {
    if (a == expectedApp && i == expectedInfo) background++;
    done(UIBackgroundFetchResultNewData);
}
- (void)userNotificationCenter:(id)c willPresentNotification:(id)n withCompletionHandler:(void (^)(UNNotificationPresentationOptions))done {
    if (c == expectedCenter && n == expectedMessage) foreground++;
    done(UNNotificationPresentationOptionBanner);
}
- (void)userNotificationCenter:(id)c didReceiveNotificationResponse:(id)n withCompletionHandler:(void (^)(void))done {
    if (c == expectedCenter && n == expectedMessage) response++;
    done();
}
@end
@interface CCPushTestChild : CCPushTestDelegate @end
@implementation CCPushTestChild @end

// A separate target, never registered with the application or center.
@interface CCPushTestFullTarget : NSObject
@property(nonatomic) int calls;
@end
@implementation CCPushTestFullTarget
- (void)application:(id)a didRegisterForRemoteNotificationsWithDeviceToken:(NSData *)t { _calls++; }
@end
@interface CCPushTestFullAdapter : NSObject
@property(nonatomic, assign) id target;
@end
@implementation CCPushTestFullAdapter
- (NSMethodSignature *)methodSignatureForSelector:(SEL)s {
    return [super methodSignatureForSelector:s] ?: [_target methodSignatureForSelector:s];
}
- (void)forwardInvocation:(NSInvocation *)invocation {
    [invocation invokeWithTarget:_target];
}
@end

// Model an adapter which forwards optional delegate messages. The diagnostic
// must not add the method, take over the delegate slot or probe by sending it.
@interface CCPushTestAdapter : NSObject
@property(nonatomic, assign) id target;
@end
@implementation CCPushTestAdapter
- (id)forwardingTargetForSelector:(SEL)s {
    return [_target respondsToSelector:s] ? _target : [super forwardingTargetForSelector:s];
}
@end

static NSString *cc_push_read(void) {
    NSString *f = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/GPTCompat16.log"];
    return [NSString stringWithContentsOfFile:f encoding:NSUTF8StringEncoding error:NULL] ?: @"";
}

void cc_selftest_push(void) {
    if (!getenv("CC_TEST_HOST") || ![NSBundle.mainBundle.bundleIdentifier isEqual:@"org.compat16.fixture"]) return;
    NSMutableString *report = [NSMutableString string];
    __block int pass = 0, fail = 0;
    void (^check)(BOOL, NSString *) = ^(BOOL ok, NSString *name) {
        ok ? pass++ : fail++;
        [report appendFormat:@"%@ push.%@\n", ok ? @"PASS" : @"FAIL", name];
    };
    // Check actual implementations, not successful sends through a fallback.
    for (NSString *name in @[@"UNMutableNotificationContent", @"UNNotification", @"UNNotificationAction",
            @"UNNotificationActionIcon", @"UNNotificationAttachment", @"UNNotificationCategory",
            @"UNNotificationRequest", @"UNNotificationResponse", @"UNNotificationSettings",
            @"UNTextInputNotificationAction", @"UNTextInputNotificationResponse", @"UNUserNotificationCenter"]) {
        check(NSClassFromString(name) != Nil, name);
    }
    Class center = UNUserNotificationCenter.class;
    check(class_getClassMethod(center, @selector(currentNotificationCenter)) != NULL, @"current");
    for (NSString *s in @[@"setDelegate:", @"getNotificationSettingsWithCompletionHandler:",
            @"requestAuthorizationWithOptions:completionHandler:", @"setBadgeCount:withCompletionHandler:",
            @"setNotificationCategories:", @"addNotificationRequest:withCompletionHandler:",
            @"removePendingNotificationRequestsWithIdentifiers:", @"getDeliveredNotificationsWithCompletionHandler:",
            @"removeDeliveredNotificationsWithIdentifiers:"]) {
        check(class_getInstanceMethod(center, NSSelectorFromString(s)) != NULL, s);
    }
    for (NSString *s in @[@"registerForRemoteNotifications", @"unregisterForRemoteNotifications",
            @"isRegisteredForRemoteNotifications", @"applicationIconBadgeNumber"]) {
        check(class_getInstanceMethod(UIApplication.class, NSSelectorFromString(s)) != NULL, s);
    }
    for (NSString *s in @[@"authorizationStatus", @"alertSetting", @"soundSetting", @"lockScreenSetting",
            @"alertStyle", @"notificationCenterSetting", @"badgeSetting"]) {
        check(class_getInstanceMethod(UNNotificationSettings.class, NSSelectorFromString(s)) != NULL, s);
    }
    for (NSArray *pair in @[
            @[@"UNNotificationAction", @"actionWithIdentifier:title:options:icon:"],
            @[@"UNNotificationActionIcon", @"iconWithSystemImageName:"],
            @[@"UNNotificationActionIcon", @"iconWithTemplateImageName:"],
            @[@"UNNotificationCategory", @"categoryWithIdentifier:actions:intentIdentifiers:options:"],
            @[@"UNNotificationAttachment", @"attachmentWithIdentifier:URL:options:error:"],
            @[@"UNNotificationRequest", @"requestWithIdentifier:content:trigger:"]]) {
        check(class_getClassMethod(NSClassFromString(pair[0]), NSSelectorFromString(pair[1])) != NULL, pair[1]);
    }
    NSString *initial = cc_push_read();
    check([initial containsString:@"push: authorization="], @"launchSettings");
    check([initial containsString:@"push: aps-environment="] && ![initial containsString:@"aps-environment=production"],
          @"fixtureNoProductionEntitlement");
    check([initial containsString:@"push: summary register=0 unregister=0 token=0 failure=0 remote=0"],
          @"noImplicitRegistration");
    CCPushTestApp *a = [CCPushTestApp new];
    CCPushTestCenter *c = [CCPushTestCenter new];
    CCPushTestChild *d = [CCPushTestChild new];
    CCPushTestAdapter *adapter = [CCPushTestAdapter new];
    adapter.target = d;
    d->expectedApp = a;
    d->expectedCenter = c;
    d->expectedToken = [NSMutableData dataWithLength:13];
    d->expectedError = [NSError errorWithDomain:@"CCFixtureError" code:-77
                                      userInfo:@{NSLocalizedDescriptionKey: @"fixture-error-must-stay-private"}];
    d->expectedInfo = @{@"fixture-payload-must-stay-private": @YES};
    CCPushTestMessage *msg = [CCPushTestMessage new];
    d->expectedMessage = msg;
    CCPushTestMessage *remote = [CCPushTestMessage new];
    remote.remote = YES;
    c.history = @[msg, remote];
    void (*install)(Class, id) = dlsym(RTLD_DEFAULT, "gptc_test_push_install");
    if (install) install(CCPushTestApp.class, c);
    check(c.queries == 1 && !a.registrations && !a.cancellations && !a.delegate && !c.delegate, @"readOnlySettings");
    check(c.historyQueries == 1 && c.history.count == 2, @"readOnlyHistory");
    a.delegate = adapter;
    [a registerForRemoteNotifications];
    [(CCPushTestDelegate *)a.delegate application:a didRegisterForRemoteNotificationsWithDeviceToken:d->expectedToken];
    check(a.delegate == adapter && d->success == 1 &&
          !class_getInstanceMethod(CCPushTestAdapter.class,@selector(application:didRegisterForRemoteNotificationsWithDeviceToken:)),
          @"fastForwarding");
    check([cc_push_read() containsString:@"push: token length=13"], @"forwardedCallbackLogged");
    a.delegate = nil;
    a.delegate = d;
    a.delegate = d;
    c.delegate = d;
    c.delegate = d;
    [a unregisterForRemoteNotifications];
    [d application:a didRegisterForRemoteNotificationsWithDeviceToken:d->expectedToken];
    [d application:a didFailToRegisterForRemoteNotificationsWithError:d->expectedError];
    __block int fetch = 0, present = 0, reply = 0;
    [d application:a didReceiveRemoteNotification:d->expectedInfo fetchCompletionHandler:^(UIBackgroundFetchResult r) {
        fetch += (r == UIBackgroundFetchResultNewData) ? 1 : 100;
    }];
    for (int i = 0; i < 2; i++) {
        msg.remote = i;
        [d userNotificationCenter:c willPresentNotification:msg withCompletionHandler:^(UNNotificationPresentationOptions o) {
            present += (o == UNNotificationPresentationOptionBanner) ? 1 : 100;
        }];
    }
    [d userNotificationCenter:c didReceiveNotificationResponse:msg withCompletionHandler:^{ reply++; }];
    check(a.registrations == 1 && a.cancellations == 1 && a.delegate == d && c.delegate == d, @"originalCalls");
    check(d->success == 2 && d->failure == 1, @"sameCallbackArguments");
    check(d->background == 1 && fetch == 1, @"fetchCompletion");
    check(d->foreground == 2 && present == 2 && d->response == 1 && reply == 1, @"presentationAndResponse");
    check(![d respondsToSelector:@selector(application:didReceiveRemoteNotification:)], @"optionalStillAbsent");
    NSString *log = cc_push_read();
    NSString *events = log.length >= initial.length ? [log substringFromIndex:initial.length] : @"";
    check([events containsString:@"authorization=provisional alert=1 lock=1 center=2 sound=2 badge=2"], @"displaySettings");
    check([events containsString:@"push: delivered total=2 remote=1"], @"remoteHistory");
    for (NSString *s in @[@"authorization=provisional", @"registerForRemoteNotifications", @"unregisterForRemoteNotifications",
            @"token length=13", @"failure domain=CCFixtureError code=-77", @"remote fetch",
            @"remote foreground", @"local foreground", @"remote response"]) {
        check([events componentsSeparatedByString:[@"push: " stringByAppendingString:s]].count ==
              ([s hasPrefix:@"token"] ? 3 : 2), s);
    }
    check(![events containsString:@"must-stay-private"] && ![events containsString:@"00000000"] &&
          ![events containsString:@"AAAAAAAAAAAAAAAAAA=="], @"noContents");
    CCPushTestFullAdapter *full = [CCPushTestFullAdapter new];
    CCPushTestFullTarget *target = [CCPushTestFullTarget new];
    full.target = target;
    void (*adaptor)(Class, const char *) = dlsym(RTLD_DEFAULT, "gptc_test_push_adaptor");
    SEL token = @selector(application:didRegisterForRemoteNotificationsWithDeviceToken:);
    Method method = class_getInstanceMethod(CCPushTestFullTarget.class, token);
    IMP before = method_getImplementation(method);
    if (adaptor) adaptor(CCPushTestDelegate.class, "CCPushTestFullTarget");
    check(before == method_getImplementation(method), @"directDelegateWins");
    a.delegate = full;
    if (adaptor) adaptor(CCPushTestFullAdapter.class, "CCPushTestFullTarget");
    [(CCPushTestDelegate *)a.delegate application:a didRegisterForRemoteNotificationsWithDeviceToken:[NSMutableData dataWithLength:17]];
    check(target.calls == 1 && a.delegate == full && !class_getInstanceMethod(CCPushTestFullAdapter.class, token),
          @"originalFullForwarding");
    check([cc_push_read() componentsSeparatedByString:@"push: token length=17"].count == 2, @"adaptedCallbackLogged");
    a.delegate = nil;
    c.delegate = nil;
    [target release]; [full release];
    [remote release]; [msg release]; [d release]; [adapter release]; [a release]; [c release];
    [report appendFormat:@"DONE push pass=%d fail=%d\n", pass, fail];
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"cc_out"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    [report writeToFile:[dir stringByAppendingPathComponent:@"selftest_push.txt"] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    fprintf(stderr, "%s", report.UTF8String);
}
#endif
