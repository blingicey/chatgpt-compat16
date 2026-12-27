// Styles written for iOS 17 may supply only ShapeStyle.resolve(in:). iOS 16 has no such requirement and drops it
// while it builds the witness table, but the conformance record in the image still names the function and the type
// it returns. Read both from there. Anything that does not look exactly like that record is left to the system.
#include <dlfcn.h>
#include <os/lock.h>
#include <stddef.h>
#include <stdint.h>

typedef struct { const void *a, *b; } cc_pair;
extern cc_pair swift_getTypeByMangledNameInContext(const char *name, size_t len, const void *ctx, const void *const *args);

// A requirement reference is relative and usually goes through a GOT slot, which is NULL for an unknown one.
static int cc_req_missing(const int32_t *field) {
    int32_t r = *field;
    if (!r) return 1;
    return (r & 1) && *(const void *const *)((const char *)field + (r & ~1)) == NULL;
}

static size_t cc_mangled_length(const char *s) {
    const char *p = s;
    while (*p) {
        unsigned char c = (unsigned char)*p;
        p += c >= 1 && c <= 0x17 ? 5 : c >= 0x18 && c <= 0x1f ? 9 : 1;
    }
    return (size_t)(p - s);
}

static cc_pair cc_find_resolver(const void *const *table) {
    cc_pair none = {0, 0};
    const int32_t *d = table[0];
    if (!d) return none;
    uint32_t flags = (uint32_t)d[3], kind = flags >> 3 & 7;
    // No conditional requirements or packs, and a list of resilient witnesses.
    if (kind > 1 || flags & 0xff00 || flags >> 24 || !(flags >> 16 & 1)) return none;
    const void *context = (const char *)&d[1] + (d[1] & ~1);
    if (kind == 1) context = *(const void *const *)context;
    const int32_t *p = d + 4 + (flags >> 6 & 1);
    uint32_t count = (uint32_t)*p++;
    if (count > 16) return none;
    const char *name = NULL;
    const void *resolve = NULL;
    for (uint32_t i = 0; i < count; i++, p += 2) {
        if (!cc_req_missing(p) || !p[1]) continue;
        uintptr_t at = (uintptr_t)&p[1] + (intptr_t)p[1];
        if (at & 1) {                                   // a type name, or 0xff for an associated conformance
            const char *s = (const char *)(at & ~(uintptr_t)1);
            if ((unsigned char)*s == 0xff) continue;
            if (name) return none;
            name = s;
        } else {
            if (resolve) return none;
            resolve = (const void *)at;
        }
    }
    if (!name || !resolve) return none;
    cc_pair found = { resolve, swift_getTypeByMangledNameInContext(name, cc_mangled_length(name), context, NULL).a };
    return found.b ? found : none;
}

// The resolver of the style with this witness table and, in *result, the type it returns. NULL if there is none.
const void *cc_style_resolver16(const void *const *table, const void **result) {
    static os_unfair_lock lock = OS_UNFAIR_LOCK_INIT;
    static struct { const void *const *table; cc_pair found; } seen[32];
    static unsigned used;
    os_unfair_lock_lock(&lock);
    for (unsigned i = 0; i < used; i++) if (seen[i].table == table) {
        cc_pair f = seen[i].found;
        os_unfair_lock_unlock(&lock);
        *result = f.b;
        return f.a;
    }
    os_unfair_lock_unlock(&lock);
    cc_pair f = cc_find_resolver(table);
    os_unfair_lock_lock(&lock);
    if (used < 32) { seen[used].table = table; seen[used].found = f; used++; }
    os_unfair_lock_unlock(&lock);
    *result = f.b;
    return f.a;
}

typedef __attribute__((swiftcall)) void (*cc_resolve_fn)(void *out __attribute__((swift_indirect_result)), const void *values,
    const void *type, const void *table, const void *self __attribute__((swift_context)));
void cc_style_resolve16(const void *fn, void *out, const void *values, const void *self, const void *type, const void *table) {
    ((cc_resolve_fn)fn)(out, values, type, table, self);
}

// The system's own default, which the exported replacement hides from this library.
typedef __attribute__((swiftcall)) void (*cc_apply_fn)(void *shape, const void *type, const void *table,
    const void *self __attribute__((swift_context)));
void cc_style_default16(void *shape, const void *self, const void *type, const void *table) {
    static cc_apply_fn system_apply;
    static os_unfair_lock lock = OS_UNFAIR_LOCK_INIT;
    os_unfair_lock_lock(&lock);
    if (!system_apply) {
        void *lib = dlopen("/System/Library/Frameworks/SwiftUI.framework/SwiftUI", RTLD_LAZY | RTLD_NOLOAD);
        if (lib) system_apply = (cc_apply_fn)dlsym(lib, "$s7SwiftUI10ShapeStylePAAE6_apply2toyAA01_cd1_C0Vz_tF");
    }
    cc_apply_fn call = system_apply;
    os_unfair_lock_unlock(&lock);
    if (call) call(shape, type, table, self);
}
