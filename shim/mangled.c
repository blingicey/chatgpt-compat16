// Swift 5.9+ compilers emit "\x0c" symbolic references (relative ref -> ObjC protocol ref) inside mangled
// type names, e.g. `any NSURLSessionDelegate.Type`. The iOS 16 runtime's demangler doesn't know kind 0x0c
// and returns NULL metadata. We wrap the name-lookup entry points the app imports, rewrite every 0x0c
// reference to its textual form (So<len><name>P, or <module><name>P for Swift @objc protocols) and pass the
// rewritten copy on. A fully textual result needs no nearby address. Copies
// with other relative symbolic references must be within ±2 GB of each target.
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <pthread.h>
#include <limits.h>
#include <stdlib.h>
#include <dlfcn.h>
#include <mach/mach.h>
#include <os/lock.h>
#include <objc/runtime.h>

typedef struct { const void *a, *b; } pair2;   // keep x0 and x1 intact whatever the callee returns
typedef pair2 (*getty_fn)(const char *, size_t, const void *, const void *const *);
typedef pair2 (*getty_state_fn)(size_t, const char *, size_t, const void *, const void *const *);

static getty_fn real_getty;
static getty_state_fn real_getty_state;

static pthread_once_t types_once = PTHREAD_ONCE_INIT;
static void cc_resolve_real(void) {
    void *h = dlopen("/usr/lib/swift/libswiftCore.dylib", RTLD_NOLOAD | RTLD_LAZY);
    real_getty_state = (getty_state_fn)dlsym(h, "swift_getTypeByMangledNameInContextInMetadataState");
    real_getty = (getty_fn)dlsym(h, "swift_getTypeByMangledNameInContext");
}

static int cc_has_objc_proto_ref(const char *s, size_t n) {
    for (size_t i = 0; i < n; i++) {
        unsigned char c = (unsigned char)s[i];
        if (c == 0x0c) return 1;
        if (c >= 0x01 && c <= 0x17) i += 4;
        else if (c >= 0x18 && c <= 0x1f) i += 8;
    }
    return 0;
}

// ---- arenas near the originals
#define ARENA_SIZE (1u << 20)
struct arena { uintptr_t base, used; };
static struct arena arenas[64];
static int narenas;

static char *cc_alloc_near(const void *near, size_t len, intptr_t lo, intptr_t hi) {
    if (len > ARENA_SIZE) return NULL;
    uintptr_t p = (uintptr_t)near;
    for (int i = 0; i < narenas; i++) {
        struct arena *a = &arenas[i];
        intptr_t dst = (intptr_t)(a->base + a->used);
        if (dst >= lo && dst <= hi && a->used + len <= ARENA_SIZE) {
            char *r = (char *)(a->base + a->used);
            a->used += (len + 7) & ~7ul;
            return r;
        }
    }
    if (narenas == 64) return NULL;
    for (int k = 1; k < 256; k++) {
        for (int sgn = 1; sgn >= -1; sgn -= 2) {
            vm_address_t addr = ((p & ~0xffffful) + (intptr_t)sgn * (intptr_t)k * 0x800000);
            if ((intptr_t)addr < lo || (intptr_t)addr > hi) continue;
            if (vm_allocate(mach_task_self(), &addr, ARENA_SIZE, VM_FLAGS_FIXED) == KERN_SUCCESS) {
                arenas[narenas++] = (struct arena){addr, 0};
                return cc_alloc_near(near, len, lo, hi);
            }
        }
    }
    return NULL;
}

// ---- cache: original ptr -> rewritten (ptr, len)
struct entry { const char *orig; const char *out; size_t outlen, inlen; };
#define CACHE_N 8192
static struct entry cache[CACHE_N];
static os_unfair_lock lock = OS_UNFAIR_LOCK_INIT;

// protocol_getName also presents Swift @objc protocols as "Module.Name".
// Reconstruct only an unambiguous ASCII pair. Resolve its ObjC spelling
// back to the very same protocol before emitting a Swift protocol type.
static size_t cc_qualified_proto(char *out, const char *nm, Protocol *protocol) {
    const char *dot = strchr(nm, '.');
    if (!dot || dot == nm || !dot[1] || !protocol) return 0;
    for (const char *c = nm; *c; ++c) {
        if (c == dot) continue;
        if (*c == '_' || (*c >= 'A' && *c <= 'Z') || (*c >= 'a' && *c <= 'z')) continue;
        if (c != nm && c != dot + 1 && *c >= '0' && *c <= '9') continue;
        return 0;
    }
    size_t a = (size_t)(dot - nm), b = strlen(dot + 1);
    if (a + b > 400) return 0;
    char name[424];
    int n = snprintf(name, sizeof name, "_TtP%zu%.*s%zu%s_", a, (int)a, nm, b, dot + 1);
    if (n < 6 || n >= (int)sizeof name || objc_getProtocol(name) != protocol) return 0;
    memcpy(out, name + 4, n - 5);
    out[n - 5] = 'P';
    return n - 4;
}

static size_t cc_emit_proto(char *o, const char *nm, Protocol *protocol) {
    size_t qualified = cc_qualified_proto(o, nm, protocol);
    if (qualified) return qualified;
    size_t n = strlen(nm);
    if (n > 5 && memcmp(nm, "_TtP", 4) == 0 && nm[n - 1] == '_') {   // Swift @objc protocol: _TtP<mod><name>_
        memcpy(o, nm + 4, n - 5);
        o[n - 5] = 'P';
        return n - 4;
    }
    size_t k = 0;
    o[k++] = 'S'; o[k++] = 'o';
    char num[16]; int nl = 0; size_t t = n;
    do { num[nl++] = (char)('0' + t % 10); t /= 10; } while (t);
    while (nl) o[k++] = num[--nl];
    memcpy(o + k, nm, n); k += n;
    o[k++] = 'P';
    return k;
}

// An app-specific concrete pack can be resolved before parsing its enclosing
// name. The common copier still owns all relative offsets and the arena.
extern const char *cc_pack_prepare(const char *, size_t, const void **, const void *const **);
extern size_t cc_pack_piece(const char *, size_t, const char *, char *, size_t *);
extern void cc_pack_result(const char *, const void *);
static const char *cc_rewrite(const char *s, size_t n, size_t *outlen, const char *pack) {
    // The Arena only holds image-owned typerefs. Keep the original name
    // on unsupported or incomplete input, without partially rebasing it.
    *outlen = n;
    if (n == 0 || n >= ARENA_SIZE) return s;
    os_unfair_lock_lock(&lock);
    size_t h = ((uintptr_t)s >> 2) % CACHE_N;
    for (size_t j = 0; j < CACHE_N; j++) {
        struct entry *e = &cache[(h + j) % CACHE_N];
        if (e->orig == s && e->inlen == n) { *outlen = e->outlen; os_unfair_lock_unlock(&lock); return e->out; }
        if (!e->orig) break;
        if (j + 1 == CACHE_N) {
            // A rewritten typeref has process lifetime. Never keep allocating
            // an uncacheable name on every request after the cache is full.
            os_unfair_lock_unlock(&lock);
            return s;
        }
    }
    // pass 1: textual pieces into a temp buffer, remember positions of relative refs
    size_t cap = n + 128;
    char *tmp = malloc(cap);
    struct cc_ref { size_t at; uintptr_t target; };
    struct cc_ref *refs = malloc((n/5 + 1) * sizeof *refs);
    if (!tmp || !refs) goto unchanged;
    int nrefs = 0; size_t k = 0;
    for (size_t i = 0; i < n; i++) {
        unsigned char c = (unsigned char)s[i];
        if (c && c <= 0x1f && (c <= 0x17 ? 5 : 9) > n - i) goto unchanged;
        if (pack && s+i >= pack) {
            size_t used = cc_pack_piece(s+i, n-i, pack, tmp, &k);
            if (used) { i += used-1; continue; }
        }
        if (c == 0x0c) {
            int32_t r; memcpy(&r, s + i + 1, 4);
            const char *T = s + i + 1 + r;
            int32_t r2; memcpy(&r2, T, 4);
            Protocol *p = *(Protocol *const *)(T + (r2 & ~1));
            const char *nm = p ? protocol_getName(p) : "NSObject";
            if (!nm) goto unchanged;
            size_t len = strlen(nm);
            if (len > ARENA_SIZE || len + 24 + k + n - i > ARENA_SIZE) goto unchanged;
            // Leave space for every unconsumed input byte as well.
            size_t need = k + len + 24 + n - i;
            if (cap < need) {
                char *larger = realloc(tmp, need);
                if (!larger) goto unchanged;
                tmp = larger;
                cap = need;
            }
            k += cc_emit_proto(tmp + k, nm, p);
            i += 4;
        } else if (c >= 0x01 && c <= 0x17) {
            int32_t r; memcpy(&r, s + i + 1, 4);
            refs[nrefs++] = (struct cc_ref){k, (uintptr_t)(s + i + 1) + r};
            memcpy(tmp + k, s + i, 5); k += 5; i += 4;
        } else if (c >= 0x18 && c <= 0x1f) {
            memcpy(tmp + k, s + i, 9); k += 9; i += 8;
        } else {
            tmp[k++] = (char)c;
        }
    }
    // A module can be outside the address range of every existing arena.
    // Fully textual names have no remaining relative offsets to rebase.
    intptr_t lo = 0, hi = INTPTR_MAX;
    for (int j = 0; j < nrefs; ++j) {
        // All original relative targets are within int32 range of this
        // user-space image. Intersect the valid ranges *after* expansion.
        intptr_t anchor = (intptr_t)refs[j].target - (intptr_t)refs[j].at - 1;
        if (anchor - INT32_MAX > lo) lo = anchor - INT32_MAX;
        if (anchor - INT32_MIN < hi) hi = anchor - INT32_MIN;
    }
    if (lo > hi) goto unchanged;
    char *dst = nrefs ? cc_alloc_near(s, k + 1, lo, hi) : malloc(k + 1);
    if (!dst) goto unchanged;
    const char *res = s; size_t reslen = n;
    {
        memcpy(dst, tmp, k); dst[k] = 0;
        for (int j = 0; j < nrefs; j++) {
            intptr_t delta = (intptr_t)refs[j].target - (intptr_t)(dst + refs[j].at + 1);
            if (delta < INT32_MIN || delta > INT32_MAX) goto unchanged;
            int32_t nr = (int32_t)delta;
            memcpy(dst + refs[j].at + 1, &nr, 4);
        }
        res = dst; reslen = k;
    }
    free(refs);
    free(tmp);
    for (size_t j = 0; j < CACHE_N; j++) {
        struct entry *e = &cache[(h + j) % CACHE_N];
        if (!e->orig) { *e = (struct entry){s, res, reslen, n}; break; }
    }
    os_unfair_lock_unlock(&lock);
    *outlen = reslen;
    return res;
unchanged:
    free(refs);
    free(tmp);
    os_unfair_lock_unlock(&lock);
    return s;
}

__attribute__((visibility("default")))
pair2 swift_getTypeByMangledNameInContext(const char *name, size_t len, const void *ctx, const void *const *args) {
    pthread_once(&types_once, cc_resolve_real);
    const char *pack = cc_pack_prepare(name, len, &ctx, &args);
    if (pack || cc_has_objc_proto_ref(name, len)) name = cc_rewrite(name, len, &len, pack);
    pair2 result = real_getty(name, len, ctx, args);
    if (pack) cc_pack_result(pack, result.a);
    return result;
}

__attribute__((visibility("default")))
pair2 swift_getTypeByMangledNameInContextInMetadataState(size_t state, const char *name, size_t len,
                                                               const void *ctx, const void *const *args) {
    pthread_once(&types_once, cc_resolve_real);
    const char *pack = cc_pack_prepare(name, len, &ctx, &args);
    if (pack || cc_has_objc_proto_ref(name, len)) name = cc_rewrite(name, len, &len, pack);
    pair2 result = real_getty_state(state, name, len, ctx, args);
    if (pack) cc_pack_result(pack, result.a);
    return result;
}

// ---- associated-type lookups for requirements that don't exist on iOS 16 (see AsyncIter.swift)
// The Failure descriptors stay NULL (weak, absent on iOS 16) so the runtime keeps skipping those resilient
// witnesses; a lookup with a NULL descriptor against the AsyncIteratorProtocol / AsyncSequence requirement
// base can only be for Failure (the only iOS 18 associated type there).
extern const char cc_baseI __asm__("_$sScITL");
extern const char cc_baseS __asm__("_$sSciTL");
extern const char cc_errorSelfConf __asm__("_$ss5ErrorWS") __attribute__((weak_import));
extern const void *cc_any_error_metadata(void);

typedef pair2 (*assoc_ty_fn)(size_t, void *, const void *, const void *, const void *);
typedef pair2 (*assoc_conf_fn)(void *, const void *, const void *, const void *, const void *);
static assoc_ty_fn real_assoc_ty;
static assoc_conf_fn real_assoc_conf;
static pthread_once_t assoc_once = PTHREAD_ONCE_INIT;
static void cc_resolve_assoc(void) {
    void *h = dlopen("/usr/lib/swift/libswiftCore.dylib", RTLD_NOLOAD | RTLD_LAZY);
    real_assoc_ty = (assoc_ty_fn)dlsym(h, "swift_getAssociatedTypeWitness");
    real_assoc_conf = (assoc_conf_fn)dlsym(h, "swift_getAssociatedConformanceWitness");
}

__attribute__((visibility("default")))
pair2 swift_getAssociatedTypeWitness(size_t req, void *wt, const void *T, const void *base, const void *assoc) {
    if (!assoc && (base == &cc_baseI || base == &cc_baseS)) return (pair2){cc_any_error_metadata(), 0};
    pthread_once(&assoc_once, cc_resolve_assoc);
    return real_assoc_ty(req, wt, T, base, assoc);
}

__attribute__((visibility("default")))
pair2 swift_getAssociatedConformanceWitness(void *wt, const void *T, const void *A, const void *base, const void *conf) {
    if (!conf && (base == &cc_baseI || base == &cc_baseS)) return (pair2){&cc_errorSelfConf, 0};
    pthread_once(&assoc_once, cc_resolve_assoc);
    return real_assoc_conf(wt, T, A, base, conf);
}
