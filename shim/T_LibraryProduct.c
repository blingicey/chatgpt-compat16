#include <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#include <dlfcn.h>

// StoreKit's own no-argument allocator for the empty lazy data cache.
// Supply the installed concrete class metatype as Swift's self.
typedef void *(*CCCacheInit)(void * __attribute__((swift_context))) __attribute__((swiftcall));
void *cc_test_library_cache(void *metadata) {
    CCCacheInit init = dlsym(RTLD_DEFAULT, "$s7Atomics26ManagedAtomicLazyReferenceCACyxGycfC");
    return init ? init(metadata) : 0;
}
#endif
