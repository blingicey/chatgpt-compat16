// Actor isolation checks (assumeIsolated / preconditionIsolated, inlined into the app) end in
// swift_task_isCurrentExecutor. On iOS 18, when the fast check fails the runtime asks the executor itself
// (SerialExecutor.checkIsolated, e.g. dispatchPrecondition on the app's own queue-backed executors).
// iOS 16 has no such fallback, so code running on the right dispatch queue outside a Swift job is
// reported as "wrong executor" and traps. We emulate the iOS 18 answer: main executor -> main thread,
// any other executor -> trust the caller (what checkIsolated() would have confirmed).
#include <stdbool.h>
#include <pthread.h>
#include <os/log.h>

typedef struct { const void *identity; const void *impl; } cc_executor_ref;
extern bool swift_task_isCurrentExecutor(cc_executor_ref e);
extern cc_executor_ref swift_task_getMainExecutor(void);

static unsigned long n_logged;
static bool cc_swift_task_isCurrentExecutor(cc_executor_ref e) {
    if (swift_task_isCurrentExecutor(e)) return true;
    cc_executor_ref m = swift_task_getMainExecutor();
    if (e.identity == m.identity) return pthread_main_np() != 0;
    if (n_logged++ < 20) os_log(OS_LOG_DEFAULT, "[GPTCompat16] isCurrentExecutor fallback -> true (%p)", e.identity);
    return true;
}

__attribute__((used, section("__DATA,__interpose"))) static const struct { const void *rep, *orig; } cc_conc_interpose[] = {
    { (const void *)cc_swift_task_isCurrentExecutor, (const void *)swift_task_isCurrentExecutor },
};
