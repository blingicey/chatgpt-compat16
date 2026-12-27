#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <dlfcn.h>
#import <limits.h>
#import <string.h>
#import "SafetyNet.h"

// The libraries can be replaced separately. Resolve the optional reporters
// once off-main after launch, and publish and read them only on the main
// queue. In particular the 10 s timer must never scan dyld export tries.
typedef void (*ObsReport)(int);
typedef void (*ObsPerf)(unsigned long *);
typedef int (*ObsPerf2)(unsigned long *, int, char *, int);
static ObsReport report;
static ObsPerf perf;
static ObsPerf2 perf2;

static void resolveReporters(void) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        ObsReport stats = (ObsReport)dlsym(RTLD_DEFAULT, "_cc_obs_report");
        ObsPerf first = (ObsPerf)dlsym(RTLD_DEFAULT, "_cc_obs_perf");
        ObsPerf2 second = (ObsPerf2)dlsym(RTLD_DEFAULT, "_cc_obs_perf2");
        dispatch_async(dispatch_get_main_queue(), ^{
            report = stats;
            perf = first;
            perf2 = second;
        });
    });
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
// Up to three lines per 10 s. Values are per interval, except walk_max_ms (since launch).
//   perf 10s      run-loop passes, update-link runs, hosting-view walks, reads, refreshes (drain), forced bodies
//   perf 10s mut  observable writes: all / reaching a reader (hit) / of those on the main thread / inside a view
//                 body / in the pass of a hosting-view walk (lay) / inside passive update-link handlers (link);
//                 self = writes by the evaluating body, new = bodies forced for the first time (once = of those,
//                 evaluated a single time), held = refreshes postponed after an expensive render and for how long,
//                 rend = renders timed after a refresh, direct = refreshes no SwiftUI action took, bp = setting
//   perf 10s top  the most written properties (type.property:count), names only
// "drain" above zero on a screen nobody touches means something keeps writing by itself; lay or link close to
// hit says where from.
#define CC_PERF2 16
static void perfLine(void) {
    static unsigned long last[8], last2[CC_PERF2], lastRuns, lines;
    static double lastSeconds;
    unsigned long now[8] = {0}, now2[CC_PERF2] = {0}, runs = 0;
    double seconds = 0;
    char top[420] = "";
    if (perf) perf(now);
    int have2 = perf2 ? perf2(now2, CC_PERF2, top, (int)sizeof top) : 0;
    cc_link_perf(&runs, &seconds);
    // The timer's own wake-up is one pass: an idle interval writes nothing.
    BOOL changed = gPerfPasses > 1 || runs != lastRuns || now[1] != last[1] || now[3] != last[3];
    if (changed && lines < 240) {
        lines++;
        gptc_log("perf 10s passes=%lu busy_ms=%.0f max_ms=%.0f link_runs=%lu link_ms=%.1f walks=%lu walk_ms=%.1f walk_max_ms=%.2f views=%lu hosts=%lu unmask=%lu drain=%lu flip=%lu",
                 gPerfPasses, gPerfBusy * 1e3, gPerfMax * 1e3, runs - lastRuns, (seconds - lastSeconds) * 1e3,
                 now[3] - last[3], (double)(now[4] - last[4]) / 1e6, (double)now[5] / 1e6, now[6] - last[6], now[7] - last[7],
                 now[0] - last[0], now[1] - last[1], now[2] - last[2]);
    }
    if (changed && have2 >= CC_PERF2 && lines < 240 && (now2[0] != last2[0] || now2[11] != last2[11] || now2[9] != last2[9])) {
        lines++;
        gptc_log("perf 10s mut=%lu hit=%lu main=%lu body=%lu lay=%lu link=%lu self=%lu new=%lu once=%lu held=%lu held_ms=%.0f rend=%lu rend_ms=%.0f rend_max=%.0f direct=%lu bp=%lu",
                 now2[0] - last2[0], now2[1] - last2[1], now2[2] - last2[2], now2[3] - last2[3], now2[4] - last2[4],
                 now2[5] - last2[5], now2[6] - last2[6], now2[7] - last2[7], now2[8] - last2[8], now2[9] - last2[9],
                 (double)(now2[10] - last2[10]) / 1e6, now2[11] - last2[11], (double)(now2[12] - last2[12]) / 1e6,
                 (double)now2[13] / 1e6, now2[15] - last2[15], now2[14]);
        if (top[0] && lines < 240) { lines++; gptc_log("perf 10s top %s", top); }
    }
    memcpy(last2, now2, sizeof last2);
    memcpy(last, now, sizeof last); lastRuns = runs; lastSeconds = seconds;
    gPerfPasses = 0; gPerfBusy = 0; gPerfMax = 0;
}

__attribute__((constructor)) static void startObservationReports(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
#if TARGET_OS_SIMULATOR && defined(__arm64__)
        extern void cc_watch_fixture_main(void);
        if (getenv("CC_MAIN_WATCH")) cc_watch_fixture_main();
#endif
        resolveReporters();
        CFRunLoopObserverRef o = CFRunLoopObserverCreate(NULL, kCFRunLoopAfterWaiting | kCFRunLoopBeforeWaiting, true, INT_MAX, perfPass, NULL);
        CFRunLoopAddObserver(CFRunLoopGetMain(), o, kCFRunLoopCommonModes);
        [NSTimer scheduledTimerWithTimeInterval:10 repeats:YES block:^(NSTimer *timer) { perfLine(); }];
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidEnterBackgroundNotification
            object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                if (report) report(1);
            }];
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (report) report(0);
    });
}
