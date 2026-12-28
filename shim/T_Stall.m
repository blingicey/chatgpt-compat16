// Simulator only. When the main thread does not answer for 2 s, tell whether it computes or waits, and where:
// its own CPU time, the load of the whole machine, and a few stack samples (function names only).
#include <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <mach/mach.h>
#include <pthread.h>
#include <stdatomic.h>
#include <time.h>

static _Atomic uint64_t gBeat;
static mach_port_t gMain;
static uint64_t now_ms(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1000000; }
static uint64_t cpu_ms(int *state) {
    struct thread_basic_info i; mach_msg_type_number_t n = THREAD_BASIC_INFO_COUNT;
    if (thread_info(gMain, THREAD_BASIC_INFO, (thread_info_t)&i, &n)) return 0;
    if (state) *state = i.run_state;
    return (uint64_t)(i.user_time.seconds + i.system_time.seconds) * 1000 + (i.user_time.microseconds + i.system_time.microseconds) / 1000;
}
static void machine(uint64_t *busy, uint64_t *all, uint64_t *swap) {
    host_cpu_load_info_data_t c; mach_msg_type_number_t n = HOST_CPU_LOAD_INFO_COUNT; mach_port_t h = mach_host_self();
    if (!host_statistics(h, HOST_CPU_LOAD_INFO, (host_info_t)&c, &n)) {
        *all = 0; for (int k = 0; k < CPU_STATE_MAX; k++) *all += c.cpu_ticks[k];
        *busy = *all - c.cpu_ticks[CPU_STATE_IDLE];
    }
    vm_statistics64_data_t v; n = HOST_VM_INFO64_COUNT;
    if (!host_statistics64(h, HOST_VM_INFO64, (host_info64_t)&v, &n)) *swap = v.swapins + v.pageins;
}
static int stack(uintptr_t *pc, int max) {
#if defined(__arm64__)
    int n = 0;
    if (thread_suspend(gMain)) return 0;     // no allocation and no symbol lookup until it runs again
    arm_thread_state64_t s; mach_msg_type_number_t c = ARM_THREAD_STATE64_COUNT;
    if (!thread_get_state(gMain, ARM_THREAD_STATE64, (thread_state_t)&s, &c)) {
        pc[n++] = arm_thread_state64_get_pc(s);
        uintptr_t fp = arm_thread_state64_get_fp(s);
        while (n < max && fp && !(fp & 7)) {
            uintptr_t f[2]; vm_size_t got = 0;
            if (vm_read_overwrite(mach_task_self(), fp, sizeof f, (vm_address_t)f, &got) || got != sizeof f) break;
            if (f[1]) pc[n++] = f[1] & 0x7fffffffffULL;
            if (f[0] <= fp) break;
            fp = f[0];
        }
    }
    thread_resume(gMain);
    return n;
#else
    return 0;
#endif
}
static void *watch(void *unused) {
    pthread_setname_np("cc-stall");
    for (int reports = 0; reports < 40;) {
        uint64_t sent = now_ms();      // before the block can run: an answer in the same millisecond counts
        dispatch_async(dispatch_get_main_queue(), ^{ atomic_store(&gBeat, now_ms()); });
        uint64_t cpu0 = cpu_ms(NULL), b0 = 0, a0 = 0, p0 = 0; machine(&b0, &a0, &p0);
        int taken = 0;
        while (atomic_load(&gBeat) < sent) {
            usleep(50000);
            uint64_t wall = now_ms() - sent;
            if (wall < 2000 + (uint64_t)taken * 1500 || taken >= 6) continue;
            taken++;
            int state = 0; uint64_t cpu = cpu_ms(&state) - cpu0; uintptr_t pc[60]; int n = stack(pc, 60);
            fprintf(stderr, "[GPTCompat16][stall] wall=%llums main_cpu=%llums state=%s\n", wall, cpu, state == TH_STATE_RUNNING ? "running" : "waiting");
            for (int k = 0; k < n; k++) {
                Dl_info d; if (!dladdr((void *)pc[k], &d)) continue;
                const char *img = d.dli_fname ? strrchr(d.dli_fname, '/') : NULL;
                fprintf(stderr, "[GPTCompat16][stall]  %02d %s %.150s\n", k, img ? img + 1 : "?", d.dli_sname ? d.dli_sname : "?");
            }
        }
        if (taken) {
            uint64_t b1 = 0, a1 = 0, p1 = 0; machine(&b1, &a1, &p1); reports++;
            fprintf(stderr, "[GPTCompat16][stall] over wall=%llums main_cpu=%llums machine_busy=%llu%% pages_in=%llu\n", now_ms() - sent, cpu_ms(NULL) - cpu0,
                    a1 > a0 ? (b1 - b0) * 100 / (a1 - a0) : 0, p1 - p0);
        }
        usleep(250000);
    }
    return NULL;
}
__attribute__((constructor)) static void start_watch(void) {
    if (!getenv("CC_TEST_HOST") && !getenv("CC_STALL_WATCH")) return;
    gMain = pthread_mach_thread_np(pthread_self());   // constructors run on the main thread
    pthread_t t; pthread_create(&t, NULL, watch, NULL); pthread_detach(t);
}
#endif
