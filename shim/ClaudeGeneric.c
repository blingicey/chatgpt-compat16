// Specializations observed in Claude 1.261223.19. Swift 5.7/5.8 keys the
// generic cache by pointer, and does not copy the contents of pack arrays.
#include "ClaudeGeneric.h"
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <mach-o/getsect.h>
#include <pthread.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

typedef const void *P;
typedef struct { P type; uintptr_t state; } Response;
typedef P (*WitnessFn)(P, P, P);

struct Pack {
    struct Pack *next;
    size_t count;
    P values[];
};
static struct Pack *pool[127];
static pthread_mutex_t poolLock = PTHREAD_MUTEX_INITIALIZER;

P cc_pack_array(size_t count, P array) {
    static P const empty[1] = {NULL};
    if (!count) return empty;
    P const *values = (P const *)((uintptr_t)array & ~(uintptr_t)1);
    if (!values || count > (SIZE_MAX - sizeof(struct Pack)) / sizeof(P)) return NULL;
    size_t bytes = count * sizeof(P);
    size_t bucket = (count + ((uintptr_t)values[0] >> 3) + ((uintptr_t)values[count-1] >> 3)) % 127;
    pthread_mutex_lock(&poolLock);
    struct Pack *entry = pool[bucket];
    while (entry && (entry->count != count || memcmp(entry->values, values, bytes)))
        entry = entry->next;
    if (!entry) {
        entry = malloc(sizeof(*entry) + bytes);
        if (entry) {
            entry->next = pool[bucket];
            entry->count = count;
            memcpy(entry->values, values, bytes);
            pool[bucket] = entry;
        }
    }
    pthread_mutex_unlock(&poolLock);
    return entry ? entry->values : NULL;
}

static P const *query_keys(const char *base, P const *args);

P const *cc_intern_pack(P base, P descriptor, P const *args) {
    if (!base || !args) return args;
    size_t keys;
    switch ((uintptr_t)descriptor - (uintptr_t)base) {
        case 0x425eed8:  // ChatFeatures
        case 0x425ef50:  // ChatFeatures.Item
            keys = 5;
            break;
        case 0x4233dfc:  // ExactlyOne
            keys = 2;
            break;
        case 0x425f138:  // QueryPackCursor
            return query_keys(base, args);
        default:
            return args;
    }
    P words[5] = {args[0]};
    for (size_t i = 1; i < keys; i++) {
        words[i] = cc_pack_array((uintptr_t)args[0], args[i]);
        if (!words[i]) return NULL;
    }
    // Use the address of an interned pointer, never the raw length, as
    // the first cache key. A pointer comparison and a comparison of its
    // first word both distinguish the complete, immutable vector.
    P actual=cc_pack_array(keys, words);
    if (!actual) return NULL;
    words[0]=cc_pack_array(1, &actual);
    return words[0] ? cc_pack_array(keys, words) : NULL;
}

static WitnessFn nativeWitness;
static const char *mainBase;
static pthread_once_t once = PTHREAD_ONCE_INIT;

static void resolve_witness(void) {
    void *h = dlopen("/usr/lib/swift/libswiftCore.dylib", RTLD_LAZY | RTLD_FIRST);
    if (h) nativeWitness = (WitnessFn)dlsym(h, "swift_getWitnessTable");
    const struct mach_header_64 *mh = (const void *)_dyld_get_image_header(0);
    unsigned long size;
    const char *b = (const char *)mh;
    if ((const char *)getsectiondata(mh, "__TEXT", "__constg_swiftt", &size) != b + 0x41e2930 ||
        size != 0x150b94 || *(const uint32_t *)(b+0x4233e24) != 2) return;
    if ((const char *)getsectiondata(mh, "__TEXT", "__lc_records", &size) != b + 0x3efdb08 ||
        size != 0x2e4e28) return;
    mainBase = b;
}

// Both ExactlyOne conformances retain a pointer to the underlying elements'
// Hashable witnesses in the word preceding the returned witness table. The
// client passes a stack-based array to the Hashable instantiation site.
__attribute__((visibility("default")))
P swift_getWitnessTable(P conformance, P metadata, P arguments) {
    pthread_once(&once, resolve_witness);
    if (mainBase && (conformance == mainBase+0x3f3ce28 || conformance == mainBase+0x3f83510) &&
        metadata && arguments && ((P const *)metadata)[1] == mainBase+0x4233dfc) {
        size_t n = (uintptr_t)((P const *)metadata)[2];
        P pack = cc_pack_array(n, *(P const *)arguments);
        if (!pack) return NULL;
        arguments = cc_pack_array(1, &pack);
        if (!arguments) return NULL;
    }
    return nativeWitness(conformance, metadata, arguments);
}

extern P swift_conformsToProtocol(P, P);
extern const char optional_descriptor __asm__("_$sSqMn");

// Several app-local records are present in __lc_records but absent from
// __swift5_proto. Resolve those concrete conformances from the type's own
// nominal descriptor. Use normal runtime lookup for registered types.
static P query_witness(const char *b, P type) {
    P const *md = type;
    if (!md) return NULL;
    uintptr_t kind = (uintptr_t)md[0];
    if (kind == 0x200 || kind == 0x201 || kind == 0x202) {
        if (md[1] == b+0x4209980) return swift_getWitnessTable(b+0x40121d0, type, NULL);
        if (md[1] == b+0x4227094) return swift_getWitnessTable(b+0x4012610, type, NULL);
        if (md[1] == b+0x42944c0) return swift_getWitnessTable(b+0x4150aa8, type, NULL);
        if (md[1] == b+0x41eac8c) return swift_getWitnessTable(b+0x4011d90, type, NULL);
        if (md[1] == &optional_descriptor || md[1] == b+0x42316a0) {
            int optional = md[1] == &optional_descriptor;
            // Optional requires Wrapped: QueryRepresentable. The tagged
            // conditional record at +4012a20 requires Raw: QueryBindable,
            // which refines QueryRepresentable and has a different WT.
            P argument = optional ? query_witness(b, md[2]) :
                                    swift_conformsToProtocol(md[3], b+0x42f5044);
            if (!argument) return NULL;
            return swift_getWitnessTable(b + (optional ? 0x40129d8 : 0x4012a20), type, &argument);
        }
    }
    return swift_conformsToProtocol(type, b+0x42f4fe8);
}

extern Response swift_getAssociatedTypeWitness(uintptr_t, P, P, P, P);
extern Response swift_getTupleTypeMetadata(uintptr_t, size_t, P const *, P, P);

// Direct instantiation passes {count, type array, conformance array}.
// The legacy decoder instead sees a single scalar or a tuple. Rebuild the
// array in that case and compute each QueryRepresentable.QueryOutput.
static P const *query_keys(const char *b, P const *args) {
    enum { MaxQueries = 32 };
    P types[MaxQueries], witnesses[MaxQueries], outputs[MaxQueries];
    size_t n = (uintptr_t)args[0];
    if (n > MaxQueries) {
        if (n < 4096) return NULL;
        P const *metadata = args[0];
        int tuple = (uintptr_t)metadata[0] == 0x301;
        n = tuple ? (uintptr_t)metadata[1] : 1;
        if (n > MaxQueries) return NULL;
        for (size_t i = 0; i < n; ++i) {
            types[i] = tuple ? metadata[3 + 2*i] : metadata;
            witnesses[i] = query_witness(b, types[i]);
        }
    } else if (n) {
        P const *t = (P const *)((uintptr_t)args[1] & ~(uintptr_t)1);
        P const *w = (P const *)((uintptr_t)args[2] & ~(uintptr_t)1);
        if (!t || !w) return NULL;
        memcpy(types, t, n * sizeof(P));
        memcpy(witnesses, w, n * sizeof(P));
    }
    for (size_t i = 0; i < n; ++i) {
        if (!types[i] || !witnesses[i]) return NULL;
        Response r = swift_getAssociatedTypeWitness(0, witnesses[i], types[i], b+0x42f5004, b+0x42f5014);
        if (!r.type || r.state) return NULL;
        outputs[i] = r.type;
    }
    P output = n == 1 ? outputs[0] : swift_getTupleTypeMetadata(0, n, outputs, NULL, NULL).type;
    P words[] = {output, cc_pack_array(n, types), cc_pack_array(n, witnesses), (P)n};
    if (!output || !words[1] || !words[2]) return NULL;
    return cc_pack_array(4, words);
}


#include <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#include <stdio.h>
extern const char cc_int __asm__("_$sSiN");

static int check_query(const char *b, P const *type, size_t n) {
    if (!type || !type[1] || !type[24] || !type[25] || !type[26] ||
        type[27] != (P)n || ((P const *)type[1])[10] != type[24]) return 0;
    // A fresh vector and fresh arrays must yield the very same class.
    P types[8], witnesses[8];
    if (n > 8) return 0;
    memcpy(types, type[25], n * sizeof(P));
    memcpy(witnesses, type[26], n * sizeof(P));
    Response (*get)(uintptr_t, size_t, P, P) = (void *)(b+0x18574);
    Response again = get(0, n, types, witnesses);
    return !again.state && again.type == type;
}

int cc_probe_query(const char *b) {
    if (!b) return 0;
    fprintf(stderr,"[GPTCompat16][query] direct singleton begin\n");
    P type = &cc_int;
    P witness = swift_getWitnessTable(b+0x4012970, type, NULL);
    Response (*get)(uintptr_t, size_t, P, P) = (void *)(b+0x18574);
    Response direct = witness ? get(0, 1, &type, &witness) : (Response){NULL,0};
    int ok = !direct.state && check_query(b, direct.type, 1);
    fprintf(stderr,"[GPTCompat16][query] direct singleton ok=%d\n",ok);
    const uint32_t keys[] = {0x3a75,0x3b1d,0x3a42,0x139e5,0x13a2d,0x13a31,0x3ae6,0x3bf6};
    const size_t counts[] = {1,2,1,4,5,4,2,3};
    P (*lookup)(uintptr_t) = (void *)(b+0x122bc);
    for (int i = 0; i < 8; i++) {
        fprintf(stderr,"[GPTCompat16][query] indexed %x begin\n",keys[i]);
        P result = lookup(keys[i]);
        int valid = check_query(b, result, counts[i]) && (i || result == direct.type);
        fprintf(stderr,"[GPTCompat16][query] indexed %x arity=%zu ok=%d\n",keys[i],counts[i],valid);
        ok &= valid;
    }
    fprintf(stderr,"[GPTCompat16][query] complete=%d\n",ok);
    return ok;
}
#endif
