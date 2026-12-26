/* iOS 18 os_sync: the app uses process-local waits on four-byte words.
 * Each waiter owns one condition, allowing wake-any to signal one waiter
 * without stealing a wake intended for a different address. Checking the
 * value and enqueuing under the wake lock avoids the lost-wakeup window. */
#include <errno.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <time.h>
#include <TargetConditionals.h>

typedef struct cc_waiter {
    void *address;
    size_t width;
    bool notified;
    pthread_cond_t cond;
    struct cc_waiter *next;
} cc_waiter;

static pthread_mutex_t cc_wait_lock = PTHREAD_MUTEX_INITIALIZER;
static cc_waiter *cc_wait_head;

static int cc_wait_error(int reason) {
    errno = reason;
    return -1;
}

static bool cc_wait_valid(void *address, size_t width, unsigned flags) {
    return address && (width == 4 || width == 8)
        && !((uintptr_t)address & (width - 1)) && !flags;
}

static void cc_remove_waiter(void *context) {
    cc_waiter *waiter = context;
    cc_waiter **link = &cc_wait_head;
    while (*link && *link != waiter) link = &(*link)->next;
    if (*link) *link = waiter->next;
    pthread_mutex_unlock(&cc_wait_lock);
    pthread_cond_destroy(&waiter->cond);
}

static int cc_wait_internal(void *address, uint64_t expected, size_t width, unsigned flags,
                            bool timed, uint64_t timeout) {
    if (!cc_wait_valid(address, width, flags)) return cc_wait_error(EINVAL);
    uint64_t start = timed ? clock_gettime_nsec_np(CLOCK_UPTIME_RAW) : 0;
    cc_waiter waiter = { .address = address, .width = width, .cond = PTHREAD_COND_INITIALIZER };
    int status = 0;
    int remaining = 0;
    pthread_mutex_lock(&cc_wait_lock);
    bool matches = width == 4
        ? __atomic_load_n((uint32_t *)address, __ATOMIC_ACQUIRE) == (uint32_t)expected
        : __atomic_load_n((uint64_t *)address, __ATOMIC_ACQUIRE) == expected;
    if (!matches) {
        pthread_mutex_unlock(&cc_wait_lock);
        pthread_cond_destroy(&waiter.cond);
        return 0;
    }
    waiter.next = cc_wait_head;
    cc_wait_head = &waiter;
    pthread_cleanup_push(cc_remove_waiter, &waiter);
    while (!waiter.notified && !status) {
        if (!timed) status = pthread_cond_wait(&waiter.cond, &cc_wait_lock);
        else {
            uint64_t elapsed = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - start;
            if (elapsed >= timeout) { status = ETIMEDOUT; break; }
            uint64_t left = timeout - elapsed;
            struct timespec limit = { (time_t)(left / 1000000000), (long)(left % 1000000000) };
            status = pthread_cond_timedwait_relative_np(&waiter.cond, &cc_wait_lock, &limit);
        }
    }
    if (waiter.notified) status = 0;
    for (cc_waiter *p = cc_wait_head; p; p = p->next)
        if (p != &waiter && !p->notified && p->address == address && p->width == width)
            remaining++;
    pthread_cleanup_pop(1);
    return status ? cc_wait_error(status) : remaining;
}

static int cc_wake_internal(void *address, size_t width, unsigned flags, bool all) {
    if (!cc_wait_valid(address, width, flags)) return cc_wait_error(EINVAL);
    bool found = false;
    pthread_mutex_lock(&cc_wait_lock);
    for (cc_waiter *p = cc_wait_head; p; p = p->next) {
        if (p->address != address || p->width != width || p->notified) continue;
        p->notified = true;
        found = true;
        pthread_cond_signal(&p->cond);
        if (!all) break;
    }
    pthread_mutex_unlock(&cc_wait_lock);
    return found ? 0 : cc_wait_error(ENOENT);
}

// Use separate C names to avoid inheriting SDK availability attributes.
int cc_os_wait(void *, uint64_t, size_t, unsigned) __asm__("_os_sync_wait_on_address");
int cc_os_wait(void *address, uint64_t expected, size_t width, unsigned flags) {
    return cc_wait_internal(address, expected, width, flags, false, 0);
}

int cc_os_timedwait(void *, uint64_t, size_t, unsigned, unsigned, uint64_t)
    __asm__("_os_sync_wait_on_address_with_timeout");
int cc_os_timedwait(void *address, uint64_t expected, size_t width, unsigned flags,
                    unsigned clock, uint64_t timeout) {
    // The only timed call site uses clock 32 (relative uptime, in ns).
    if (clock != 32) return cc_wait_error(EINVAL);
    return cc_wait_internal(address, expected, width, flags, true, timeout);
}

int cc_os_wake_any(void *, size_t, unsigned) __asm__("_os_sync_wake_by_address_any");
int cc_os_wake_any(void *address, size_t width, unsigned flags) {
    return cc_wake_internal(address, width, flags, false);
}

int cc_os_wake_all(void *, size_t, unsigned) __asm__("_os_sync_wake_by_address_all");
int cc_os_wake_all(void *address, size_t width, unsigned flags) {
    return cc_wake_internal(address, width, flags, true);
}

#if TARGET_OS_SIMULATOR
#include <unistd.h>

static void *cc_sync_thread(void *address) {
    return (void *)(intptr_t)(cc_os_timedwait(address, 7, 4, 0, 32, 2000000000) < 0);
}

static int cc_sync_count(void *address) {
    int count = 0;
    pthread_mutex_lock(&cc_wait_lock);
    for (cc_waiter *p = cc_wait_head; p; p = p->next)
        if (p->address == address && !p->notified) count++;
    pthread_mutex_unlock(&cc_wait_lock);
    return count;
}

int cc_runtime_sync_probe(void) {
    uint32_t word = 7, unrelated = 7;
    if (cc_os_wait(&word, 6, 4, 0) < 0) return 1;
    if (cc_os_timedwait(&word, 7, 4, 0, 32, 1000000) >= 0 || errno != ETIMEDOUT) return 2;
    pthread_t threads[3];
    int started = 0, status = 0;
    while (started < 3 && pthread_create(&threads[started], NULL, cc_sync_thread, &word) == 0)
        started++;
    for (int i = 0; i < 500 && cc_sync_count(&word) < 3; ++i) usleep(1000);
    if (cc_sync_count(&word) != 3) status = 3;
    if (cc_os_wake_all(&unrelated, 4, 0) >= 0 || errno != ENOENT) status = 4;
    if (cc_os_wake_any(&word, 4, 0) != 0 || cc_sync_count(&word) != 2) status = 5;
    if (cc_os_wake_all(&word, 4, 0) != 0 || cc_sync_count(&word) != 0) status = 6;
    for (int i = 0; i < started; ++i) {
        void *result = NULL;
        if (pthread_join(threads[i], &result) || result) status = 7;
    }
    return status;
}
#endif
