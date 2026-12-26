#include <stdatomic.h>
#include <stddef.h>

extern void *swift_unknownObjectRetain(void *);
extern void swift_unknownObjectRelease(void *);

// The storage never changes once non-null and the caller holds a borrow
// of the container until return. The inlined deinit releases that +1.
void *cc_atomic_ref_load(_Atomic(void *) *slot) {
    void *value = atomic_load_explicit(slot, memory_order_acquire);
    return value ? swift_unknownObjectRetain(value) : NULL;
}

void *cc_atomic_ref_store(void *desired, _Atomic(void *) *slot) {
    void *current = NULL;
    if (atomic_compare_exchange_strong_explicit(slot, &current, desired,
                                               memory_order_acq_rel, memory_order_acquire))
        return swift_unknownObjectRetain(desired);
    swift_unknownObjectRelease(desired);
    return swift_unknownObjectRetain(current);
}
