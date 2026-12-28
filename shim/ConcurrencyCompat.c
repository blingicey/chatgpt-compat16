// Actor isolation checks (assumeIsolated / preconditionIsolated, inlined into the app) end in
// swift_task_isCurrentExecutor. On iOS 18, when the fast check fails the runtime asks the executor itself
// (SerialExecutor.checkIsolated, e.g. dispatchPrecondition on the app's own queue-backed executors).
// iOS 16 has no such fallback, so code running on the right dispatch queue outside a Swift job is
// reported as "wrong executor" and traps. Check main by thread and our queue executors by
// dispatch-specific data. Unknown executors retain the previous permissive fallback.
#include <stdbool.h>
#include <pthread.h>
#include <os/log.h>
#include <dlfcn.h>
#include <stdatomic.h>
#include <stdint.h>
#include <string.h>
#include <dispatch/dispatch.h>
#include "SafetyNet.h"

// The app binaries bind this symbol to the compat library (apps/<app>/data/genuine_*.tsv)
// instead of relying on dyld interposing: on a device dyld applies an
// interpose table only when the code-signing policy allows it, and nothing
// tells us when it does not.
typedef struct { const void *identity; const void *impl; } cc_executor_ref;
extern cc_executor_ref swift_task_getMainExecutor(void);

// Learn the exact implementation of UnownedSerialExecutor(ordinary:)
// from our own final class only. No witness offsets, no object reads.
// The marker is nonretaining. Unlike queue labels it is unique, and
// dispatch_get_specific also sees the serial target of a child queue.
static _Atomic(const void *) cc_queue_impl;
__attribute__((visibility("hidden")))
void cc_mark_queue_executor(dispatch_queue_t queue, void *owner, const void *bits, size_t length) {
    if (!bits) {
        dispatch_queue_set_specific(queue, owner, NULL, NULL);
        return;
    }
    cc_executor_ref e;
    if (length != sizeof e) return;
    memcpy(&e, bits, sizeof e);
    if (e.identity != owner || !e.impl || ((uintptr_t)e.impl & 7)) return;
    dispatch_queue_set_specific(queue, owner, owner, NULL);
    atomic_store_explicit(&cc_queue_impl, e.impl, memory_order_release);
}

typedef bool (*cc_is_current_fn)(cc_executor_ref);
static cc_is_current_fn real_is_current;
static pthread_once_t conc_once = PTHREAD_ONCE_INIT;
static void cc_resolve_conc(void) {
    void *h = dlopen("/usr/lib/swift/libswift_Concurrency.dylib", RTLD_NOLOAD | RTLD_LAZY);
    real_is_current = h ? (cc_is_current_fn)dlsym(h, "swift_task_isCurrentExecutor") : NULL;
    gptc_log("executor check: bound to the compat library, system entry %s", real_is_current ? "found" : "missing");
}

static atomic_ulong n_logged;
__attribute__((visibility("default")))
bool swift_task_isCurrentExecutor(cc_executor_ref e) {
    pthread_once(&conc_once, cc_resolve_conc);
    if (real_is_current && real_is_current(e)) return true;
    cc_executor_ref m = swift_task_getMainExecutor();
    if (e.identity == m.identity) return pthread_main_np() != 0;
    if (e.identity && e.impl && e.impl == atomic_load_explicit(&cc_queue_impl, memory_order_acquire))
        return dispatch_get_specific(e.identity) == e.identity;
    unsigned long n = atomic_fetch_add(&n_logged, 1);
    if (n < 20) os_log(OS_LOG_DEFAULT, "[GPTCompat16] isCurrentExecutor fallback -> true (%p)", e.identity);
    if (n == 0) gptc_log("executor check: first answer taken from the caller's queue");
    return true;
}
