// Minimal simulator-only host for the compatibility library's built-in tests.
#import <TargetConditionals.h>
#if !TARGET_OS_SIMULATOR
#error This fixture must only be built for the iOS simulator.
#endif
#import <UIKit/UIKit.h>
#import <dlfcn.h>

extern void cc_obs_selftest(const char *);

@interface CCFixtureScene : UIResponder <UIWindowSceneDelegate>
@property(nonatomic, strong) UIWindow *window;
@end

@implementation CCFixtureScene
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session
       options:(UISceneConnectionOptions *)options {
    if (![scene isKindOfClass:UIWindowScene.class]) return;
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    UIViewController *controller = [UIViewController new];
    controller.view.backgroundColor = UIColor.systemBackgroundColor;
    UILabel *label = [[UILabel alloc] initWithFrame:controller.view.bounds];
    label.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    label.textAlignment = NSTextAlignmentCenter;
    label.textColor = UIColor.labelColor;
    label.text = @"Local component tests";
    [controller.view addSubview:label];
    self.window.rootViewController = controller;
    [self.window makeKeyAndVisible];
    NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:@"cc_out"];
    [NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
    // CompatObjC's constructor schedules both self-test entry points, including cc_obs_selftest.
    // The Observation fixtures install CCObsPumpView in their own hosting windows.
    void (*volatile entry)(const char *) = cc_obs_selftest;
    BOOL available = entry && dlsym(RTLD_DEFAULT, "cc_obs_pump");
    NSString *ready = [NSString stringWithFormat:@"standalone simulator scene ready, observation=%d\n", available];
    [ready writeToFile:[folder stringByAppendingPathComponent:@"test_host.txt"] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    fprintf(stderr, "[test-host] %s", ready.UTF8String);
}
@end

@interface CCFixtureDelegate : UIResponder <UIApplicationDelegate>
@end
@implementation CCFixtureDelegate
- (UISceneConfiguration *)application:(UIApplication *)application
       configurationForConnectingSceneSession:(UISceneSession *)session
       options:(UISceneConnectionOptions *)options {
    UISceneConfiguration *config = [[UISceneConfiguration alloc] initWithName:@"Local" sessionRole:session.role];
    config.sceneClass = UIWindowScene.class;
    config.delegateClass = CCFixtureScene.class;
    return config;
}
@end

#include <sys/socket.h>
#include <unistd.h>
#include <errno.h>
int main(int argc, char *argv[]) {
    @autoreleasepool {
        if (!getenv("SIMULATOR_DEVICE_NAME") || !getenv("CC_TEST_HOST")) return 2;
        if (getenv("CC_SIM_OFFLINE")) {
            int denied = 0;
            for (int i = 0; i < 4; i++) {
                int fd = socket(i & 1 ? AF_INET6 : AF_INET, i & 2 ? SOCK_DGRAM : SOCK_STREAM, 0);
                if (fd < 0 && errno == ENETDOWN) ++denied;
                if (fd >= 0) close(fd);
            }
            fprintf(stderr, "[test-host] offline sockets denied=%d/4\n", denied);
            setenv("CC_FIXTURE_SOCKET_DENIED", denied == 4 ? "1" : "0", 1);
        }
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(CCFixtureDelegate.class));
    }
}
