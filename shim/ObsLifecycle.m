#import <UIKit/UIKit.h>
#import <dlfcn.h>

// The observation dylib must not link back to this library.
static void reportObservation(int background) {
    void (*report)(int) = (void (*)(int))dlsym(RTLD_DEFAULT, "_cc_obs_report");
    if (report) report(background);
}

__attribute__((constructor)) static void startObservationReports(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidEnterBackgroundNotification
            object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                reportObservation(1);
            }];
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        reportObservation(0);
    });
}
