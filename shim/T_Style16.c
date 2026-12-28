#include <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#include <stdbool.h>
#include <stddef.h>
#include <string.h>
#include <dlfcn.h>

// Pass a real, live UnownedSerialExecutor from Swift through the same two-word
// entry point used by the client. No witness table or object is dereferenced.
typedef struct { const void *identity, *implementation; } cc_probe_executor;
extern bool swift_task_isCurrentExecutor(cc_probe_executor);
int cc_probe_current_executor(const void *value, size_t length) {
    cc_probe_executor e;
    if (!value || length != sizeof e) return -1;
    memcpy(&e, value, sizeof e);
    if (!e.identity) return -1;
    void *lib = dlopen("/usr/lib/swift/libswift_Concurrency.dylib", RTLD_LAZY | RTLD_NOLOAD);
    bool (*system_check)(cc_probe_executor) = lib ? dlsym(lib, "swift_task_isCurrentExecutor") : NULL;
    if (!system_check || system_check == swift_task_isCurrentExecutor) {
        if (lib) dlclose(lib);
        return -1;
    }
    int result = (system_check(e) ? 2 : 0) | (swift_task_isCurrentExecutor(e) ? 1 : 0);
    dlclose(lib);
    return result;
}
#endif
