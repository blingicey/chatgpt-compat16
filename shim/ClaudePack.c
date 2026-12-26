// Build-specific Swift 5.7/5.8 adapters for Claude 1.261223.19.
// Reuse the original metadata instantiators and protocol requirements.
#include <stdint.h>
#include <string.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <mach-o/getsect.h>
#include <pthread.h>
#include <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#include <stdio.h>
#include <stdlib.h>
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
    if (rel(b+0x39b4770)!=0x10019 || rel(b+0x39f483c)!=0x10019 ||
        rel(b+0x425ef78)!=5 || rel(b+0x4233e24)!=2 ||
        rel(b+0x42ffe54)!=7 || rel(b+0x42ffe74)!=7 ||
        0x42e8548+rel(b+0x42e8548)!=0x3e4e2d8 ||
        0x42e85b8+rel(b+0x42e85b8)!=0x3e51e7c) return;
    if (rel(b+0x7300)!=0xd1 || rel(b+0x7380)!=0xd1 || rel(b+0x7400)!=0xd1 ||
        0x7320+rel(b+0x7320)!=0x39b48a8 || 0x73a0+rel(b+0x73a0)!=0x39b48b8 ||
        rel(b+0x7480)!=0xd1 || 0x74a0+rel(b+0x74a0)!=0x39b4938 ||
        0x7420+rel(b+0x7420)!=0x39b4938 || 0x7384+rel(b+0x7384)!=0x7300) return;
    if (rel(b+0x7580)!=0xd1 || 0x75a0+rel(b+0x75a0)!=0x39b4938) return;
    if (0x7500+rel(b+0x7500)!=0x42ffdd8 || 0x7504+rel(b+0x7504)!=0x7300 ||
        0x7508+rel(b+0x7508)!=0x4c98620 || rel(b+0x750c)!=0x20000 ||
        rel(b+0x7510)!=0x10019 || rel(b+0x7520)!=-32) return;
    base = b;
}

#include "ClaudeGeneric.h"

extern Response swift_getAssociatedTypeWitness(uintptr_t, Ptr, Ptr, Ptr, Ptr);
extern Ptr swift_getAssociatedConformanceWitness(Ptr, Ptr, Ptr, Ptr, Ptr);
extern Response swift_getTupleTypeMetadata(uintptr_t, size_t, Ptr const *, Ptr, Ptr);
// _$sytN denotes the full metadata record. The app itself uses the
// address point one word later (+0x27758..60, +0x27e08..10).
extern const uintptr_t void_type[] __asm__("_$sytN");

// The runtime reconstitutes keys from the metadata during
// swift_checkMetadataState. Keep the true length in both places. Use
// separate generic caches for the zero shape, which has no elements.
static uint32_t empty_offset(uint32_t offset) {
    switch (offset) {
        case 0x425eed8: return 0x7300;
        case 0x425ef50: return 0x7380;
        case 0x4233dfc: return 0x7400;
        default: return 0;
    }
}
extern Response optional_type(uintptr_t, Ptr) __asm__("_$sSqMa");
extern Response tuple_view(uintptr_t, Ptr) __asm__("_$s7SwiftUI9TupleViewVMa");
extern const char tuple_view_mc __asm__("_$s7SwiftUI9TupleViewVyxGAA0D0AAMc");
extern Response swift_getOpaqueTypeMetadata(uintptr_t, Ptr const *, Ptr, uintptr_t);
extern Ptr swift_getOpaqueTypeConformance(Ptr const *, Ptr, uintptr_t);

enum { Item, ItemView, Action, Destination, DestinationView, NTypes };
typedef struct {
    Ptr features, table, associated[NTypes], view[2], hash, equatable, conditional;
} FeatureSet;
static FeatureSet six, empty;
static pthread_once_t empty_once = PTHREAD_ONCE_INIT;

// Follow MAIN +0x6235cc: TupleView<(each Element.View?)>. The zero-length
// tuple is (), not Optional<EmptyView> and not the six-element specialization.
static Ptr make_view(size_t count, Ptr *optional, Ptr *witness) {
    Ptr tuple = !count ? (Ptr)(void_type+1) : count == 1 ? optional[0] :
        swift_getTupleTypeMetadata(0, count, optional, NULL, NULL).type;
    if (!tuple) return NULL;
    Ptr view = tuple_view(0, tuple).type;
    if (view) *witness = swift_getWitnessTable(&tuple_view_mc, view, NULL);
    return view;
}

// The six Action and Destination vectors may share their first element.
// Swift 5.7 can otherwise coalesce both as equivalent witness arguments.
static Ptr action_vector, destination_vector;
static Ptr descriptor_for(Ptr d, Ptr const *args) {
    if (d==base+0x4233dfc && args[0]==(Ptr)6 &&
        args[1]==__atomic_load_n(&action_vector,__ATOMIC_ACQUIRE)) return base+0x7480;
    if (d==base+0x4233dfc && args[0]==(Ptr)6 &&
        args[1]==__atomic_load_n(&destination_vector,__ATOMIC_ACQUIRE)) return base+0x7580;
    return d;
}

static Ptr instantiate(Ptr const *args, uint32_t offset) {
    Ptr descriptor = base + offset;
    args=cc_intern_pack(base, descriptor, args);
    if (!args) return NULL;
    if (!args[0] && empty_offset(offset)) descriptor=base+empty_offset(offset);
    descriptor=descriptor_for(descriptor,args);
    TRACE("instantiate +0x%x start\n",offset);
    Response r = original(0, args, descriptor);
    TRACE("instantiate +0x%x state=%zu type=%d\n",offset,(size_t)r.state,r.type!=NULL);
    return r.state ? NULL : r.type;
}

static Ptr exactly_one(size_t count, Ptr *elements) {
    Ptr args[] = {(Ptr)count, elements};
    return instantiate(args, 0x4233dfc);
}

static Ptr associated(Ptr table, Ptr type, int slot) {
    Response r = swift_getAssociatedTypeWitness(0, table, type, base+0x42ffe24,
                                               base+0x42ffe54+slot*8);
    return r.state ? NULL : r.type;
}

static Ptr conformance(Ptr table, Ptr type, Ptr result, int slot) {
    return swift_getAssociatedConformanceWitness(table, type, result, base+0x42ffe24,
                                                 base+0x42ffe24+slot*8);
}

// Only two dedicated descriptors can reach this registration. The old
// scalar requirement would read a pack length as metadata. Publish fixed
// witnesses after specialization, preserving the WT[-1] argument. No
// interception of other conformances or process-wide runtime calls.
extern void swift_registerProtocolConformances(const int32_t *, const int32_t *);
typedef struct {
    int32_t protocol, nominal, pattern, flags;
    Ptr protocolRef, nominalRef, arguments;
    Ptr table[5];
} ConcreteConformance;
typedef struct {
    int32_t entries[2];
    ConcreteConformance pair[2];
} ConcreteRecords;
static ConcreteRecords concrete[2];

static void publish_destination(FeatureSet *set, size_t count) {
    Ptr const *type=set->associated[Destination];
    if (type[1]!=base+(count ? 0x7580 : 0x7400)) return;
    ConcreteRecords *r=&concrete[count!=0];
    for (int i=0; i<2; ++i) {
        ConcreteConformance *c=&r->pair[i];
        Ptr const *w=i ? set->hash : set->equatable;
        c->protocolRef=*(Ptr const *)(base+(i ? 0x49b6520 : 0x49b4d60));
        c->nominalRef=type[1];
        c->protocol=(int32_t)((char *)&c->protocolRef-(char *)&c->protocol)+1;
        c->nominal=(int32_t)((char *)&c->nominalRef-(char *)&c->nominal);
        c->flags=8; // indirect nominal descriptor
        c->pattern=(int32_t)((char *)c->table-(char *)&c->pattern);
        c->arguments=set->conditional;
        c->table[0]=c;
        if (i) {
            c->table[1]=r->pair[0].table;
            memcpy(c->table+2,w+2,3*sizeof(Ptr));
        } else c->table[1]=w[1];
        r->entries[i]=(int32_t)((char *)c-(char *)&r->entries[i]);
    }
    swift_registerProtocolConformances(r->entries,r->entries+2);
}

#if TARGET_OS_SIMULATOR
static int first_specialization;
#endif
static int populate(FeatureSet *set, size_t count, Ptr const *args) {
#if TARGET_OS_SIMULATOR
    int zero=0;
    __atomic_compare_exchange_n(&first_specialization,&zero,count ? 6 : -1,0,
                                __ATOMIC_RELEASE,__ATOMIC_RELAXED);
#endif
    Ptr itemViews[6], actions[6], destinations[6], destinationViews[6], hashable[6];
    for (size_t i=0; i<count; ++i) {
        Ptr t=types[i], w=witnesses[i];
        TRACE("element %zu: resolve associated types\n", i);
        Ptr iv=associated(w,t,ItemView), dv=associated(w,t,DestinationView);
        actions[i]=associated(w,t,Action);
        destinations[i]=associated(w,t,Destination);
        if (!iv || !dv || !actions[i] || !destinations[i] || !associated(w,t,Item)) return 0;
        itemViews[i]=optional_type(0,iv).type;
        destinationViews[i]=optional_type(0,dv).type;
        hashable[i]=conformance(w,t,destinations[i],2);
        if (!itemViews[i] || !destinationViews[i] || !hashable[i]) return 0;
    }
    TRACE("pack=%zu: resolve item and tuple views\n", count);
    Ptr *a=set->associated;
    a[Item]=instantiate(args,0x425ef50);
    TRACE("pack=%zu: item=%d, building TupleView\n",count,a[Item]!=NULL);
    a[ItemView]=make_view(count,itemViews,&set->view[0]);
    a[DestinationView]=make_view(count,destinationViews,&set->view[1]);
    TRACE("pack=%zu: resolve action and destination\n", count);
    if (count && memcmp(actions,destinations,count*sizeof(Ptr))) {
        Ptr v=cc_pack_array(count,actions);
        if (!v) return 0;
        __atomic_store_n(&action_vector,v,__ATOMIC_RELEASE);
        v=cc_pack_array(count,destinations);
        if (!v) return 0;
        __atomic_store_n(&destination_vector,v,__ATOMIC_RELEASE);
    }
    a[Action]=exactly_one(count,actions);
    a[Destination]=count ? exactly_one(count,destinations) : a[Action];
    for (int i=0; i<NTypes; ++i) if (!a[i]) return 0;
    if (count) {
        int same=!memcmp(actions,destinations,count*sizeof(Ptr));
        TRACE("action/destination equal types=%d metadata=%d\n",same,a[Action]==a[Destination]);
        if (same!=(a[Action]==a[Destination])) return 0;
    }
    if (!set->view[0] || !set->view[1]) return 0;
    set->conditional=cc_pack_array(count,hashable);
    if (!set->conditional) return 0;
    Ptr conditional[] = {set->conditional};
    TRACE("pack=%zu: resolve conditional witnesses\n", count);
    set->equatable=swift_getWitnessTable(base+0x3f3ce28,a[Destination],conditional);
    set->hash=swift_getWitnessTable(base+0x3f83510,a[Destination],conditional);
    if (!set->hash || !set->equatable) return 0;

    // The generic conformance requires instantiation (0x10019). Fill only
    // its private specialization, never the shared template. This also covers
    // SwiftUI's runtime-internal associated-type queries via the Cards witness.
    Ptr features=instantiate(args,0x425eed8);
    if (!features) return 0;
    Ptr mc=base+(count ? 0x39b4760 : 0x7500);
    Ptr *wp=(Ptr *)swift_getWitnessTable(mc,features,NULL);
    if (!wp || (Ptr)wp==base+0x4c98620 || (wp[0]!=base+0x39b4760 && wp[0]!=mc)) return 0;
    static const uint32_t expected[] = {0x3e90e23,0x3e4e2d9,0x3e9f8a7,0x3ea293b,0x3e51e7d};
    for (int i=0; i<NTypes; ++i)
        if (wp[6+i] != base+expected[i] && wp[6+i] != a[i]) return 0;
    if (wp[0]!=mc) wp[0]=mc;
    wp[2]=set->hash;
    wp[3]=set->view[1];
    wp[4]=set->view[0];
    for (int i=0; i<NTypes; ++i) wp[6+i]=a[i];
    publish_destination(set,count);
    set->table=wp;
    set->features=features;
    TRACE("pack=%zu: specialized types=5 witnesses=3\n", count);
    return 1;
}

extern Ptr swift_conformsToProtocol(Ptr,Ptr);
static void make_empty(void) {
    Ptr args[5]={0};
    if (!populate(&empty,0,args)) {
        TRACE("empty specialization failed\n");
        return;
    }
    // The shim is entered from the empty name accessor. Publish the
    // conformance only after filling the concrete witness, before the
    // caller resolves any enclosing generic requirements.
    const int32_t *record=(const int32_t *)(base+0x7520);
    swift_registerProtocolConformances(record,record+1);
    TRACE("empty conformance registered\n");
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
    vector[0]=(Ptr)6;
    vector[1]=types;
    vector[2]=witnesses;
    vector[3]=vector[4]=modifiers;
    if (!populate(&six,6,vector)) return;
    Ptr args[] = {six.features, six.table};
    Response r=original(0,args,base+0x425a200);
    if (r.type && !r.state) cards=r.type;
    TRACE("complete=%d\n", cards != NULL);
}

static int matches(Ptr tagged) {
    return tagged && !memcmp((Ptr)((uintptr_t)tagged & ~(uintptr_t)1), types, sizeof types);
}

Response swift_getGenericMetadata(uintptr_t request, Ptr const *args, Ptr descriptor) {
    pthread_once(&setup, configure);
    if (base && args) {
        uintptr_t offset=(uintptr_t)descriptor-(uintptr_t)base;
        if (offset<=UINT32_MAX && empty_offset((uint32_t)offset) && !args[0]) {
            pthread_once(&empty_once,make_empty);
            Ptr result=descriptor==base+0x425eed8 ? empty.features :
                       empty.associated[descriptor==base+0x425ef50 ? Item : Action];
            return (Response){result,0};
        }
        if (descriptor == base+0x425eed8) {
            if (args[0] == (Ptr)6) {
                pthread_once(&specialize,materialize);
                if (cards && matches(args[1])) return (Response){six.features,0};
            }
        }
        args=cc_intern_pack(base,descriptor,args);
        if (!args) return (Response){NULL,0};
        descriptor=descriptor_for(descriptor,args);
    }
    return original(request, args, descriptor);
}

// The two opaque results have no dependency on the additional View
// argument. Match only MAIN's two descriptor addresses and known packs.
static FeatureSet *opaque_set(Ptr const *args, Ptr descriptor, int *kind) {
    pthread_once(&setup,configure);
    if (!base || !args || (descriptor!=base+0x42e84e0 && descriptor!=base+0x42e8550)) return NULL;
    *kind=descriptor==base+0x42e8550;
    if (!args[0]) {
        pthread_once(&empty_once,make_empty);
        return empty.features ? &empty : NULL;
    }
    if (args[0]!=(Ptr)6) return NULL;
    pthread_once(&specialize,materialize);
    return cards && matches(args[1]) ? &six : NULL;
}

__attribute__((visibility("hidden")))
Response cc_claude_opaque_metadata(uintptr_t req, Ptr const *args, Ptr desc, uintptr_t index) {
    int i;
    FeatureSet *set=opaque_set(args,desc,&i);
    if (set) return (Response){set->associated[i ? DestinationView : ItemView],0};
    return swift_getOpaqueTypeMetadata(req,args,desc,index);
}
__attribute__((visibility("hidden")))
Ptr cc_claude_opaque_conformance(Ptr const *args, Ptr desc, uintptr_t index) {
    int i;
    FeatureSet *set=opaque_set(args,desc,&i);
    if (set) return set->view[i];
    return swift_getOpaqueTypeConformance(args,desc,index);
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
#if TARGET_OS_SIMULATOR
        // Exercise empty-first before LC_MAIN can prime the six-element cache.
        if (!cards && getenv("CC_CLAUDE_PROBE") &&
            !strcmp(getenv("CC_CLAUDE_PROBE"),"empty")) {
            pthread_once(&empty_once,make_empty);
        }
#endif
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

#include "ClaudePackTests.h"
