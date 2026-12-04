// Replaces Locking.cpp / ThreadLocal.cpp of the Swift Observation library (they depend on the
// Swift runtime's internal C++ headers). Same entry points, os_unfair_lock + C11 thread_local.
#include <os/lock.h>
#include <stddef.h>

static _Thread_local void *tls_value;

void *_swift_observation_tls_get(void) { return tls_value; }
void _swift_observation_tls_set(void *v) { tls_value = v; }

long _swift_observation_lock_size(void) { return sizeof(os_unfair_lock); }
void _swift_observation_lock_init(void *p) { *(os_unfair_lock *)p = OS_UNFAIR_LOCK_INIT; }
void _swift_observation_lock_lock(void *p) { os_unfair_lock_lock((os_unfair_lock *)p); }
void _swift_observation_lock_unlock(void *p) { os_unfair_lock_unlock((os_unfair_lock *)p); }
