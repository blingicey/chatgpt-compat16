// One concrete Swift parameter pack in the Claude 1.261223.19 root scene.
// Reuse the original app's instantiators, layouts and witness tables. No
// attempt to teach Swift 5.7 how to parse arbitrary Qp associated types.
#include <stdint.h>
#include <string.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <mach-o/getsect.h>
#include <pthread.h>
#include <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#include <stdio.h>
#define TRACE(...) fprintf(stderr, "[GPTCompat16][pack] " __VA_ARGS__)
#else
#define TRACE(...) ((void)0)
#endif

typedef const void *Ptr;
typedef struct { Ptr type; uintptr_t state; } Response;
typedef Response (*Generic)(uintptr_t, Ptr const *, Ptr);
typedef Response (*Accessor)(uintptr_t);
extern Ptr swift_getWitnessTable(Ptr, Ptr, Ptr);
extern const char optional_desc __asm__("_$sSqMn");
static Generic original;
static const char *base;
static pthread_once_t setup = PTHREAD_ONCE_INIT;
static Ptr cards, types[6], witnesses[6], modifiers[6], vector[6];
static pthread_once_t specialize = PTHREAD_ONCE_INIT;

static int32_t rel(const char *s) {
    int32_t d;
    memcpy(&d, s, 4);
    return d;
}
static const uint32_t desc[6] = {0x4245340,0x43261fc,0x41f3cd0,0x41f3fc4,0x423e950,0x423ea7c};
static const uint32_t conf[6] = {0x39ede5c,0x39e9860,0x39f0f68,0x39f454c,0x39e9268,0x39f1370};
static void configure(void) {
    void *core = dlopen("/usr/lib/swift/libswiftCore.dylib", RTLD_NOLOAD | RTLD_LAZY);
    original = (Generic)dlsym(core, "swift_getGenericMetadata");
    const struct mach_header_64 *h = (const void *)_dyld_get_image_header(0);
    unsigned long n = 0;
    const char *b = (const void *)h;
    if ((const char *)getsectiondata(h, "__TEXT", "__swift5_typeref", &n) != b+0x3e11b20 ||
        n != 0xebfe5) return;
    if ((const char *)getsectiondata(h, "__TEXT", "__constg_swiftt", &n) != b+0x41e2930 ||
        n != 0x150b94) return;
    if ((const char *)getsectiondata(h, "__DATA_CONST", "__got", &n) != b+0x4a32b50 ||
        n != 0x1f2d8) return;
    if ((const char *)getsectiondata(h, "__DATA", "__data", &n) != b+0x4c0ddd0 ||
        n < 0x4d213c0-0x4c0ddd0 || *(Ptr const *)(b+0x4d21398) != b+0x39f0bd8) return;
    if (rel(b+0x425eed8) != 0xd1 || rel(b+0x425eefc) != 0x30001 ||
        rel(b+0x425ef00) != 5 || b[0x425ef04] != 0 ||
        b+0x425eee4+rel(b+0x425eee4) != b+0x31a7c0) return;
    // Validate all resolved references used by the old generic cache before
    // calling a metadata accessor or installing the two associated types.
    if ((const char *)getsectiondata(h, "__TEXT", "__text", &n) != b+0x8000 ||
        n != 0x3912c6c) return;
    if ((const char *)getsectiondata(h, "__TEXT", "__const", &n) != b+0x3981680 ||
        n != 0x2fda00) return;
    if ((const char *)getsectiondata(h, "__DATA_CONST", "__const", &n) != b+0x4714000 ||
        n != 0x2eeb38 || *(Ptr const *)(b+0x487b4f0) != b+0x4157ad8) return;
    if (0x39b4764 + rel(b+0x39b4764) != 0x425eed8 ||
        0x39b4768 + rel(b+0x39b4768) != 0x4c98620 ||
        0x425a20c + rel(b+0x425a20c) != 0x31a784) return;
    static const uint32_t access[6] = {0x31cb24,0x3132e34,0x31a39c,0x31a46c,0x31cb44,0x31cb64};
    for (int i=0; i<6; ++i) {
        if (desc[i]+12+rel(b+desc[i]+12) != access[i] ||
            conf[i]+4+rel(b+conf[i]+4) != desc[i]) return;
    }
    base = b;
}

static void materialize(void) {
    TRACE("materialize six feature arguments\n");
    for (int i=0; i<6; ++i) {
        const char *p = base + desc[i] + 12;
        Accessor get = (Accessor)(p + rel(p));
        types[i] = get(0).type;
        if (!types[i]) return;
        witnesses[i] = swift_getWitnessTable(base+conf[i], types[i], NULL);
        if (!witnesses[i]) return;
        modifiers[i] = base+0x487b4f0;
    }
    // Same shape as +0x361c74. Inline construction uses temporary arrays;
    // iOS 16 keys its generic cache by pointer and won't intern their contents.
    // Leave an extra zero word for the old interpretation of the flags word.
    vector[0] = (Ptr)6;
    vector[1] = types;
    vector[2] = witnesses;
    vector[3] = vector[4] = modifiers;
    TRACE("instantiate feature tuple\n");
    Response features = original(0, vector, base+0x425eed8);
    if (!features.type || features.state) return;
    Ptr args[] = {features.type, swift_getWitnessTable(base+0x39b4760, features.type, NULL)};
    if (!args[1]) return;
    TRACE("instantiate enclosing feature\n");
    Response r = original(0, args, base+0x425a200);
    if (r.type && !r.state) cards = r.type;
    TRACE("complete=%d\n", cards != NULL);
}

// Preserve identity between direct compiled accesses and type-name lookups.
Response swift_getGenericMetadata(uintptr_t request, Ptr const *args, Ptr descriptor) {
    pthread_once(&setup, configure);
    if (base && descriptor == base+0x425eed8 && args && args[0] == (Ptr)6) {
        pthread_once(&specialize, materialize);
        if (cards && args[1] && !memcmp((Ptr)((uintptr_t)args[1] & ~(uintptr_t)1), types, sizeof types))
            args = vector;
    }
    return original(request, args, descriptor);
}

__attribute__((visibility("hidden")))
const char *cc_pack_prepare(const char *s, size_t n, Ptr *context, Ptr const **arguments) {
    if (n < 47 || n > 227 || *context || *arguments) return NULL;
    pthread_once(&setup, configure);
    if (!base || (uintptr_t)s-(uintptr_t)base-0x3ed1f52 > 0x2180) return NULL;
    // Cards<ChatFeatures<each Feature>>. Validate the descriptors and every
    // separator, so unrelated names and empty packs pass through unchanged.
    static const uint8_t pos[] = {0,6,12,18,23,28,33,38};
    static const uint32_t slot[] = {0x4a3c1f0,0x4a394d8,0x4a3b628,0x4a373c0,
                                    0x4a3a410,0x4a3c5a8,0x4a38260,0x4a39748};
    for (size_t i=0; i+47<=n; ++i) {
        const char *p = s+i;
        if (*p != 2 || p[5]!='y' || p[11]!='y' || p[17]!='_' || memcmp(p+43,"QPGG",4)) continue;
        int j=0;
        for (; j<8; ++j) {
            const char *q = p+pos[j];
            if (*q != 2 || q+1+rel(q+1) != base+slot[j]) break;
        }
        if (j!=8) continue;
        pthread_once(&specialize, materialize);
        if (!cards) return NULL;
        // A single unconstrained generic parameter x holds the concrete type.
        *context = &optional_desc;
        *arguments = &cards;
        return p;
    }
    return NULL;
}

// Removing two constructors, their six arguments and two bound types
// removes ten substitution slots. The only suffixes with back-references
// are the two RootScene names and a TupleView name. The caller walks
// symbolic references atomically, so bytes inside a rel32 are never edited.
__attribute__((visibility("hidden")))
size_t cc_pack_piece(const char *s, size_t n, const char *pack, char *dst, size_t *k) {
    if (s == pack) { dst[(*k)++] = 'x'; return 47; }
    if (n<2 || s[0]!='A') return 0;
    if (s[1]=='N') { dst[(*k)++] = 'x'; return 2; }
    if (s[1]=='Y') { memcpy(dst+*k,"AO",2); *k+=2; return 2; }
    if (n<3) return 0;
    if (s[1]=='f' && s[2]=='P') { memcpy(dst+*k,"AFx",3); *k+=3; return 3; }
    if ((s[1]=='2' || s[1]=='0') && s[2]=='_') {
        memcpy(dst+*k,s[1]=='2' ? "AT" : "AR",2); *k+=2; return 3;
    }
    return 0;
}

__attribute__((visibility("hidden")))
void cc_pack_result(const char *p, Ptr result) {
    TRACE("binding +0x%lx resolved=%d\n", (unsigned long)(p-base), result!=NULL);
    // LC_MAIN obtains WiredAppScope metadata at +0x8010 before requesting
    // WiredAppScope:AppWiring at +0x8030. That conformance's writable
    // template has two tagged type names. SwiftUI asks the system runtime
    // for them internally, bypassing the app's imported name lookups.
    // Install the same actual types the lookup just returned, never a view
    // placeholder. A later lookup must not overwrite a resolved witness.
    if (p != base+0x3ed1f75 || !result || ((uintptr_t)result & 1)) return;
    Ptr *wp = (Ptr *)(base+0x4d21398);
    Ptr expectCards = base+0x3ed24f9, expectRoot = base+0x3ed1f53;
    __atomic_compare_exchange_n(wp+4, &expectCards, cards, 0, __ATOMIC_RELEASE, __ATOMIC_RELAXED);
    __atomic_compare_exchange_n(wp+3, &expectRoot, result, 0, __ATOMIC_RELEASE, __ATOMIC_RELAXED);
    TRACE("AppWiring root=%d feature=%d\n", wp[3]==result, wp[4]==cards);
}
