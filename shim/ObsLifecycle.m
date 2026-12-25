#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <dlfcn.h>
#import <limits.h>
#import <string.h>
#import "SafetyNet.h"

// The observation dylib must not link back to this library.
static void reportObservation(int background) {
    void (*report)(int) = (void (*)(int))dlsym(RTLD_DEFAULT, "_cc_obs_report");
    if (report) report(background);
}

// Where main-thread time goes, for the device log. A pass is the stretch between the main run loop waking
// and going back to sleep (CoreAnimation's commit included: this observer runs after it).
extern void cc_link_perf(unsigned long *runs, double *seconds);
static unsigned long gPerfPasses;
static double gPerfWake, gPerfBusy, gPerfMax;
static void perfPass(CFRunLoopObserverRef observer, CFRunLoopActivity activity, void *unused) {
    double t = CACurrentMediaTime();
    if (activity == kCFRunLoopAfterWaiting) { gPerfWake = t; return; }
    if (gPerfWake > 0) {
        double d = t - gPerfWake;
        gPerfBusy += d; if (d > gPerfMax) gPerfMax = d;
        gPerfWake = 0; gPerfPasses++;
    }
}
// One line per 10 s. Values are per interval, except walk_max_ms (since launch).
static void perfLine(void) {
    static unsigned long last[8], lastRuns, lines;
    static double lastSeconds;
    void (*perf)(unsigned long *) = (void (*)(unsigned long *))dlsym(RTLD_DEFAULT, "_cc_obs_perf");
    unsigned long now[8] = {0}, runs = 0;
    double seconds = 0;
    if (perf) perf(now);
    cc_link_perf(&runs, &seconds);
    // The timer's own wake-up is one pass: an idle interval writes nothing.
    BOOL changed = gPerfPasses > 1 || runs != lastRuns || now[1] != last[1] || now[3] != last[3];
    if (changed && lines < 120) {
        lines++;
        gptc_log("perf 10s passes=%lu busy_ms=%.0f max_ms=%.0f link_runs=%lu link_ms=%.1f walks=%lu walk_ms=%.1f walk_max_ms=%.2f views=%lu hosts=%lu unmask=%lu drain=%lu flip=%lu",
                 gPerfPasses, gPerfBusy * 1e3, gPerfMax * 1e3, runs - lastRuns, (seconds - lastSeconds) * 1e3,
                 now[3] - last[3], (double)(now[4] - last[4]) / 1e6, (double)now[5] / 1e6, now[6] - last[6], now[7] - last[7],
                 now[0] - last[0], now[1] - last[1], now[2] - last[2]);
    }
    memcpy(last, now, sizeof last); lastRuns = runs; lastSeconds = seconds;
    gPerfPasses = 0; gPerfBusy = 0; gPerfMax = 0;
}

__attribute__((constructor)) static void startObservationReports(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        CFRunLoopObserverRef o = CFRunLoopObserverCreate(NULL, kCFRunLoopAfterWaiting | kCFRunLoopBeforeWaiting, true, INT_MAX, perfPass, NULL);
        CFRunLoopAddObserver(CFRunLoopGetMain(), o, kCFRunLoopCommonModes);
        [NSTimer scheduledTimerWithTimeInterval:10 repeats:YES block:^(NSTimer *timer) { perfLine(); }];
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidEnterBackgroundNotification
            object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                reportObservation(1);
            }];
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        reportObservation(0);
    });
}
