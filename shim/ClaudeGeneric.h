#ifndef CC_CLAUDE_GENERIC_H
#define CC_CLAUDE_GENERIC_H
#include <stddef.h>

// Canonical storage outlives both the accessor's stack and every metadata
// instance keyed on it. A NULL result signals malformed inputs or allocation
// failure. Unrelated descriptors pass through unchanged.
__attribute__((visibility("hidden")))
const void *cc_pack_array(size_t count, const void *array);
__attribute__((visibility("hidden")))
const void *const *cc_intern_pack(const void *base, const void *descriptor, const void *const *args);
__attribute__((visibility("hidden")))
void cc_probe_query(const char *base);
#endif
