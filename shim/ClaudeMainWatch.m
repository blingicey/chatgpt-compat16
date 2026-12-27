// Offline simulator diagnostic. Capture only code locations on this
// process's main thread. Do not suspend UIKit or dump stacks/registers.
#import <TargetConditionals.h>
#if TARGET_OS_SIMULATOR && defined(__arm64__)
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <dlfcn.h>
#import <mach/mach.h>
#import <pthread.h>
#import <stdatomic.h>
#import <string.h>

static _Atomic(double) beat;
static thread_t mainThread;
static uintptr_t base, top;

static void sampleMain(double elapsed) {
    arm_thread_state64_t state;
    mach_msg_type_number_t n = ARM_THREAD_STATE64_COUNT;
    if (thread_get_state(mainThread, ARM_THREAD_STATE64, (thread_state_t)&state, &n) != KERN_SUCCESS) return;

    // A non-suspending frame walk is best effort. Stop on any change of
    // stack, alignment or direction. Read only the frame link and saved LR.
    uintptr_t pc[32] = { state.__pc, state.__lr };
    uintptr_t fp = state.__fp;
    unsigned count = 2;
    while (count < 32 && !(fp & 15) && fp >= base && fp <= top - 16) {
        uintptr_t frame[2];
        vm_size_t size = 0;
        if (vm_read_overwrite(mach_task_self(), fp, sizeof frame, (vm_address_t)frame, &size)
            != KERN_SUCCESS || size != sizeof frame || frame[0] <= fp) break;
        fp = frame[0];
        pc[count++] = frame[1];
    }
    // Symbolication itself can block in dyld. It runs off-main after the
    // snapshot and never prints raw addresses, paths or arbitrary values.
    fprintf(stderr, "[GPTCompat16][main-watch] delay_ms=%.0f depth=%u\n", elapsed*1000, count);
    for (unsigned i = 0; i < count; ++i) {
        Dl_info info;
        if (!dladdr((const void *)pc[i], &info) || !info.dli_fname) continue;
        const char *file = strrchr(info.dli_fname, '/');
        const char *name = info.dli_sname ?: "?";
        if (strpbrk(name, "/@\\\n\r")) name = "?";
        fprintf(stderr, "[GPTCompat16][main-watch] #%u %.64s+%lx %.160s\n",
                i, file ? file+1 : info.dli_fname, (unsigned long)(pc[i] - (uintptr_t)info.dli_fbase), name);
    }
}

void cc_watch_fixture_main(void) {
    mainThread = pthread_mach_thread_np(pthread_self());
    top = (uintptr_t)pthread_get_stackaddr_np(pthread_self());
    base = top - pthread_get_stacksize_np(pthread_self());
    atomic_store(&beat, CACurrentMediaTime());
    NSTimer *pulse = [NSTimer timerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *timer) {
        atomic_store(&beat, CACurrentMediaTime());
    }];
    [[NSRunLoop mainRunLoop] addTimer:pulse forMode:NSRunLoopCommonModes];
    static dispatch_source_t watch;
    watch = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0,
                                   dispatch_queue_create("compat.fixture.sample", DISPATCH_QUEUE_SERIAL));
    dispatch_source_set_timer(watch, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC),
                              NSEC_PER_SEC / 4, NSEC_PER_MSEC * 30);
    dispatch_source_set_event_handler(watch, ^{
        static double last;
        static int taken;
        double tick = atomic_load(&beat);
        if (tick != last) {
            last = tick;
            taken = 0;
            fprintf(stderr, "[main-watch] %.3f\n", tick);
        }
        double delay = CACurrentMediaTime() - tick;
        if (taken < 3 && delay >= 1.5 + taken * 6) {
            ++taken;
            sampleMain(delay);
        }
    });
    dispatch_resume(watch);
}
#endif
