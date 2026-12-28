// Simulator-only sweep of the types Claude can reach on an old Swift runtime.
//
// Every type name the application can look up, and every non-generic type it declares, is resolved in the real
// application process. From each of them the sweep follows generic arguments, stored fields and the associated
// types of system protocols (View.Body, UIViewControllerRepresentable.UIViewControllerType, ...), and does what
// the system does with them on iOS 16:
//   name    ask the Objective-C runtime for the name of a class generic over the type (UIKit does, setView:)
//   assoc   resolve associated types with the system runtime, not with this library's lookups
//   spell   ask for the type's name and mangled name (_typeName, _mangledTypeName; SwiftUI does for identities)
//   layout  where AttributeGraph exports it, work out how to compare values of the type (as for every view value)
//   dynamic look for conformances to DynamicProperty and Equatable
//   field   resolve the types of stored properties with the system runtime (SwiftUI does, for dynamic properties)
// Only metadata is touched. No value of an application type is created here and nothing is called on one.
// The work runs in forked children: a type that brings the process down is reported and skipped.
#include <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#include <dispatch/dispatch.h>
#include <dlfcn.h>
#include <errno.h>
#include <mach/mach.h>
#include <mach-o/dyld.h>
#include <mach-o/getsect.h>
#include <objc/runtime.h>
#include <pthread.h>
#include <signal.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

typedef const void *Ptr;
typedef struct { Ptr type; uintptr_t state; } Response;
#define LOG(...) fprintf(stderr, "[GPTCompat16][pack] " __VA_ARGS__)

static const char *base, *self_image;
static size_t base_size, self_size;
static Ptr (*sys_conforms)(Ptr, Ptr);
static Response (*sys_assoc)(uintptr_t, Ptr, Ptr, Ptr, Ptr);
static Ptr (*sys_assoc_conf)(Ptr, Ptr, Ptr, Ptr, Ptr);
static Ptr (*sys_type)(const char *, size_t, Ptr, Ptr const *);
static Response (*array_storage)(uintptr_t, Ptr);
static Response (*sys_state)(uintptr_t, Ptr);
typedef struct { const char *text; size_t length; } Text;
static Text (*sys_name)(Ptr, bool);
static Text (*sys_mangled)(Ptr);
static Ptr (*ag_layout)(Ptr, uint32_t, uint32_t);
static Ptr dynamic_property, equatable;
static Ptr hosting_descriptor;
extern Ptr swift_getTypeByMangledNameInContext(const char *, size_t, Ptr, Ptr const *);   // this library's

enum { SeenBits = 21, SeenCount = 1 << SeenBits, MaxSkip = 2048, MaxName = 1500 };
typedef struct {
    uint64_t seen[SeenCount];
    uint64_t skip[MaxSkip];
    int skips;
    volatile uint64_t beat, current;
    volatile int seed, stage;
    volatile long tables, spelledNames, unspellable, layouts, types, names, renamed, assocs, fields, nulls, badFields, badAssocs, hosts;
    char spelled[MaxName];
} Shared;
static Shared *S;
static const char *const stageName[] = {"walk", "name", "class-name", "assoc", "assoc-conformance", "field", "seed", "spell", "layout", "dynamic"};

static int32_t rel(Ptr p) { int32_t v; memcpy(&v, p, 4); return v; }
static uint32_t u32(Ptr p) { uint32_t v; memcpy(&v, p, 4); return v; }
static uint16_t u16(Ptr p) { uint16_t v; memcpy(&v, p, 2); return v; }
static const char *near(Ptr p) { int32_t v = rel(p); return v ? (const char *)p + v : NULL; }
static const char *near_indirect(Ptr p) {
    int32_t v = rel(p);
    if (!v) return NULL;
    const char *t = (const char *)p + (v & ~1);
    return v & 1 ? *(const char *const *)t : t;
}
static int in(Ptr p, const char *b, size_t n) { return (const char *)p >= b && (const char *)p < b + n; }
static size_t mangled_length(const char *s) {
    size_t n = 0;
    while (s[n]) { uint8_t c = s[n]; n += c >= 1 && c <= 0x17 ? 5 : c >= 0x18 && c <= 0x1F ? 9 : 1; }
    return n;
}
static int ours(Ptr descriptor) { return in(descriptor, base, base_size) || in(descriptor, self_image, self_size); }

// ---- metadata

static int is_class(Ptr type) { return *(const uintptr_t *)type > 0x7FF; }
static Ptr descriptor_of(Ptr type) {
    const uintptr_t *t = type;
    if (is_class(type)) {
        while (t && (t[4] & 3) && !t[8]) t = (const uintptr_t *)t[1];
        return t && (t[4] & 3) ? (Ptr)t[8] : NULL;
    }
    switch (t[0]) {
    case 0x200: case 0x201: case 0x202: case 0x203: case 0x204: return (Ptr)t[1];
    default: return NULL;
    }
}
static Ptr const *arguments_of(Ptr type, const uint8_t *d) {
    if (!d || !(u32(d) & 0x80)) return NULL;
    unsigned kind = u32(d) & 31;
    if (kind == 16) {
        long at;
        if (u32(d) & (1u << 29)) {
            const intptr_t *bounds = (const void *)near(d + 24);
            if (!bounds || !bounds[0]) return NULL;
            at = bounds[0] / 8;
        } else at = (long)u32(d + 28) - (long)u32(d + 32);
        return (Ptr const *)type + at;
    }
    return kind == 17 || kind == 18 ? (Ptr const *)type + 2 : NULL;
}
// Calls back once per generic argument that is a type. The pack elements of the adapted feature types follow.
static void each_argument(Ptr type, void (*visit)(Ptr, void *), void *context) {
    const uint8_t *d = descriptor_of(type);
    Ptr const *args = arguments_of(type, d);
    if (args) {
        const uint8_t *h = d + ((u32(d) & 31) == 16 ? 52 : 36);
        unsigned params = u16(h), next = 0, plain = !(u16(h + 6) & 3);
        for (unsigned i = 0; plain && i < params && i < 64; i++) {
            if ((h[8 + i] & 0x3F) || !(h[8 + i] & 0x80)) { plain = 0; break; }
            visit(args[next++], context);
        }
        if (!plain && (uintptr_t)args[0] <= 6 && in(d, base, base_size)) {   // {count, elements, ...}
            Ptr const *list = (Ptr const *)((uintptr_t)args[1] & ~(uintptr_t)1);
            for (uintptr_t i = 0; i < (uintptr_t)args[0]; i++) visit(list[i], context);
        }
        return;
    }
    const uintptr_t *t = type;
    if (is_class(type)) return;
    if (t[0] == 0x301) for (uintptr_t i = 0; i < t[1] && i < 256; i++) visit((Ptr)t[3 + 2 * i], context);
    else if (t[0] == 0x302) {
        visit((Ptr)t[2], context);
        for (uintptr_t i = 0; i < (t[1] & 0xFFFF) && i < 64; i++) visit((Ptr)t[3 + i], context);
    } else if (t[0] == 0x304 || t[0] == 0x306) visit((Ptr)t[1], context);
}

// ChatFeatures, its Item, and ExactlyOne: the types with a parameter pack that were adapted, or a type made of them.
static void look_for_adapted(Ptr type, void *found);
static int has_adapted(Ptr type) { int found = 0; look_for_adapted(type, &found); return found; }
static void look_for_adapted(Ptr type, void *found) {
    Ptr d = descriptor_of(type);
    if (d == base + 0x425eed8 || d == base + 0x425ef50 || d == base + 0x4233dfc) *(int *)found = 1;
    if (!*(int *)found) each_argument(type, look_for_adapted, found);
}

// iOS 16 has no spelling for a constrained existential (any P<T>, kind 0x307) and reads through null when one is an
// element of a tuple or part of a function type: _swift_buildDemanglingForMetadata uses the element's node unchecked.
// That is the system's own limit for every application there. Such a type conforms to nothing, so only an
// unconstrained generic function could ask for its name. Everything else must be spelled.
static void look_for_unspellable(Ptr type, void *found) {
    const uintptr_t *t = type;
    if (is_class(type) || (t[0] != 0x301 && t[0] != 0x302)) { each_argument(type, look_for_unspellable, found); return; }
    uintptr_t count = t[0] == 0x301 ? t[1] : t[1] & 0xFFFF;
    for (uintptr_t i = 0; i < count && i < 256; i++)
        if (*(const uintptr_t *)t[t[0] == 0x301 ? 3 + 2 * i : 3 + i] == 0x307) *(int *)found = 1;
    if (t[0] == 0x302 && *(const uintptr_t *)t[2] == 0x307) *(int *)found = 1;
    if (!*(int *)found) each_argument(type, look_for_unspellable, found);
}
static int unspellable(Ptr type) { int found = 0; look_for_unspellable(type, &found); return found; }

// ---- identity that is the same in every child

enum { MemoCount = 1 << 20 };
static Ptr *memoKey;
static uint64_t *memoValue;
static uint64_t mix(uint64_t h, uint64_t v) { h ^= v + 0x9E3779B97F4A7C15ull + (h << 6) + (h >> 2); return h * 0xff51afd7ed558ccdull; }
static uint64_t identity(Ptr type);
static void mix_argument(Ptr type, void *h) { *(uint64_t *)h = mix(*(uint64_t *)h, identity(type)); }
static uint64_t identity(Ptr type) {
    if (!type) return 1;
    size_t slot = ((uintptr_t)type >> 3) * 0x9E3779B1u & (MemoCount - 1);
    for (int i = 0; i < 64; i++, slot = (slot + 1) & (MemoCount - 1)) {
        if (memoKey[slot] == type) return memoValue[slot];
        if (!memoKey[slot]) break;
    }
    const uintptr_t *t = type;
    Ptr d = descriptor_of(type);
    uint64_t h = mix(is_class(type) ? 7 : t[0], (uintptr_t)d);
    if (!d) {
        if (is_class(type) || t[0] == 0x300) h = mix(h, (uintptr_t)type);
        else if (t[0] == 0x305) h = mix(h, t[1]);
        else if (t[0] == 0x303) {
            uint32_t flags = u32(t + 1), count = u32((const char *)t + 12);
            h = mix(h, flags);
            unsigned extra = (flags & 0x40000000) != 0;
            for (uint32_t i = 0; i < count + extra && i < 64; i++) h = mix(h, t[2 + i]);
        } else h = mix(h, t[1]);
    }
    each_argument(type, mix_argument, &h);
    h |= 2;
    if (!memoKey[slot]) { memoKey[slot] = type; memoValue[slot] = h; }
    return h;
}
static int insert(uint64_t *set, uint64_t h) {                          // 1 when it was not there
    size_t slot = h & (SeenCount - 1);
    for (int i = 0; i < 256; i++, slot = (slot + 1) & (SeenCount - 1)) {
        if (set[slot] == h) return 0;
        if (!set[slot]) { set[slot] = h; return 1; }
    }
    return 0;
}
static int contains(const uint64_t *set, uint64_t h) {
    size_t slot = h & (SeenCount - 1);
    for (int i = 0; i < 256 && set[slot]; i++, slot = (slot + 1) & (SeenCount - 1)) if (set[slot] == h) return 1;
    return 0;
}

// ---- spelling, for the report only

typedef struct { char *out; size_t n; int depth, first; } Spell;
static void add(Spell *s, const char *text) {
    while (*text && s->n < MaxName - 8) s->out[s->n++] = *text++;
    s->out[s->n] = 0;
}
static void spell(Ptr type, void *context);
static void spell_argument(Ptr type, void *context) {
    Spell *s = context;
    if (!s->first) add(s, ", ");
    s->first = 0;
    spell(type, s);
    s->first = 0;
}
static void spell(Ptr type, void *context) {
    Spell *s = context;
    if (!type) { add(s, "null"); return; }
    if (s->depth > 14 || s->n > MaxName - 64) { add(s, "."); return; }
    const uint8_t *d = descriptor_of(type);
    if (d) add(s, near(d + 8));
    else if (is_class(type)) add(s, "objc-class");
    else {
        char kind[24];
        snprintf(kind, sizeof kind, "kind-%lx", (unsigned long)*(const uintptr_t *)type);
        add(s, kind);
    }
    size_t mark = s->n;
    add(s, "<");
    s->depth++;
    int first = s->first;
    s->first = 1;
    each_argument(type, spell_argument, s);
    s->depth--;
    if (s->first) { s->n = mark; s->out[mark] = 0; } else add(s, ">");
    s->first = first;
}

// ---- conformances the application declares to system protocols

typedef struct { const char *descriptor, *protocol; } Conformance;
static Conformance *table;
static size_t tableCount;
static int by_descriptor(const void *a, const void *b) {
    const Conformance *x = a, *y = b;
    if (x->descriptor != y->descriptor) return x->descriptor < y->descriptor ? -1 : 1;
    return x->protocol < y->protocol ? -1 : x->protocol > y->protocol;
}
static void load_conformances(const void *header) {
    unsigned long n = 0;
    const char *p = (const char *)getsectiondata(header, "__TEXT", "__swift5_proto", &n);
    table = realloc(table, (tableCount + n / 4) * sizeof *table);
    for (unsigned long i = 0; i + 4 <= n; i += 4) {
        const char *c = p + i + rel(p + i);
        const char *protocol = near_indirect(c);
        unsigned kind = (u32(c + 12) >> 3) & 7;
        const char *type = kind == 0 ? near(c + 4) : kind == 1 ? *(const char *const *)near(c + 4) : NULL;
        if (!protocol || !type || ours(protocol)) continue;
        table[tableCount++] = (Conformance){type, protocol};
    }
}

// ---- the walk

// A type counts as done (shared by all children) once it has been checked and its neighbours are queued. The
// queue itself dies with a child, so the next one walks the seed it died in again: `again` passes through types
// that are done, without checking or counting them twice.
typedef struct { Ptr *item; uint64_t *queued; size_t count, room; int again, quiet; } Work;
static void push(Ptr type, void *context) {
    Work *w = context;
    if (!type || !insert(w->queued, identity(type))) return;
    if (w->count == w->room) w->item = realloc(w->item, (w->room = w->room ? w->room * 2 : 4096) * sizeof(Ptr));
    w->item[w->count++] = type;
}
static int skipped(uint64_t h, int stage) {
    uint64_t key = mix(h, (uint64_t)stage + 100);
    for (int i = 0; i < S->skips; i++) if (S->skip[i] == key) return 1;
    return 0;
}
static int enter(uint64_t h, int stage) {
    if (skipped(h, stage)) return 0;
    S->current = h;
    S->stage = stage;
    S->beat++;
    return 1;
}
static int once(Ptr a, uint64_t b) { return insert(S->seen, mix(mix(3, (uintptr_t)a), b) | 2); }

static void check_associated(Ptr type, const uint8_t *d, uint64_t h, Work *w) {
    Conformance key = {(const char *)d, NULL};
    size_t lo = 0, hi = tableCount;
    while (lo < hi) { size_t m = (lo + hi) / 2; if (table[m].descriptor < key.descriptor) lo = m + 1; else hi = m; }
    for (size_t i = lo; i < tableCount && table[i].descriptor == key.descriptor; i++) {
        const char *protocol = table[i].protocol;
        if (i > lo && protocol == table[i - 1].protocol) continue;
        uint32_t signature = u32(protocol + 12), count = u32(protocol + 16);
        const char *requirement = protocol + 24 + 12 * signature, *requirements = requirement - 8;
        int types = 0;
        for (uint32_t r = 0; r < count; r++) types += (u32(requirement + 8 * r) & 15) == 7;
        if (!types || !enter(h ^ (uintptr_t)protocol, 3)) continue;
        Ptr witness = sys_conforms(type, protocol);
        if (!witness) continue;                                        // conditional
        Ptr single = NULL;
        for (uint32_t r = 0; r < count; r++) {
            if ((u32(requirement + 8 * r) & 15) != 7) continue;
            Response got = sys_assoc(0, witness, type, requirements, requirement + 8 * r);
            S->assocs += !w->quiet;
            if (!got.type || got.state) {
                if (w->quiet) continue;
                S->badAssocs++;
                LOG("sweep NULL associated type of %s in %s\n", near(protocol + 8), S->spelled);
                continue;
            }
            single = got.type;
            push(got.type, w);
        }
        if (types != 1 || !single || !enter(h ^ (uintptr_t)protocol, 4)) continue;
        for (uint32_t r = 0; r < count; r++) {
            if ((u32(requirement + 8 * r) & 15) != 8) continue;
            if (!sys_assoc_conf(witness, type, single, requirements, requirement + 8 * r) && !w->quiet) {
                S->badAssocs++;
                LOG("sweep NULL associated conformance of %s in %s\n", near(protocol + 8), S->spelled);
            }
        }
    }
}

static void check_fields(Ptr type, const uint8_t *d, uint64_t h, Work *w) {
    const char *f = near(d + 16);
    if (!f || !enter(h, 5)) return;
    Ptr const *args = arguments_of(type, d);
    uint32_t count = u32(f + 12), size = u16(f + 10);
    for (uint32_t i = 0; i < count && size == 12; i++) {
        const char *record = f + 16 + 12 * i, *name = near(record + 4);
        if (!name) continue;                                           // enum case without a payload
        Ptr t = sys_type(name, mangled_length(name), d, args);
        S->fields += !w->quiet;
        if (t) { push(t, w); continue; }
        // What this library's own lookup finds, the application can use. The system still cannot see it.
        t = swift_getTypeByMangledNameInContext(name, mangled_length(name), d, args);
        if (t) push(t, w);
        if (!w->quiet && once(d, i)) {
            S->badFields++;
            LOG("sweep NULL field %s.%s name=+0x%lx app=%d in %s\n", near(d + 8), near(record + 8),
                (unsigned long)(name - base), t != NULL, S->spelled);
        }
    }
}

extern int cc_names_nameable(Class);
static void visit(Ptr type, Work *w) {
    uint64_t h = identity(type);
    const uint8_t *d = descriptor_of(type);
    int done = contains(S->seen, h);
    if (done && !w->again) return;
    w->quiet = done;
    if (!done) {
        S->types++;
        Spell s = {S->spelled, 0, 0, 1};
        spell(type, &s);
        if (enter(h, 1)) {
            Class c = (Class)array_storage(0, type).type;
            S->names++;
            S->renamed += !cc_names_nameable(c);
            if (!class_getName(c)) LOG("sweep NULL name for %s\n", S->spelled);
        }
        if (d && is_class(type) && (u32(d) & 0x80) && enter(h, 2)) class_getName((Class)type);
        S->hosts += d == hosting_descriptor;
        if (unspellable(type)) S->unspellable++;
        else if (enter(h, 7)) { S->spelledNames += sys_name(type, true).length > 0; sys_mangled(type); }
        if (ag_layout && enter(h, 8)) S->layouts += ag_layout(type, 0x203, 0) != NULL;   // equatable always, on this thread
        if (enter(h, 9)) { sys_conforms(type, dynamic_property); sys_conforms(type, equatable); }
    }
    enter(h, 0);
    each_argument(type, push, w);
    if (d && ours(d)) {
        check_associated(type, d, h, w);
        check_fields(type, d, h, w);
    }
    if (!done) insert(S->seen, h);
}

// ---- records that need something newer than iOS 18
//
// The application was built for iOS 18 and up. Its lookup table also has records for iOS 26, behind availability
// checks: they refer to weak symbols that are null on iOS 18 as well, and the lookup dies on them there, too.
// `newer` follows a record and the records it refers to. The format is that of the decoder at +0x2c684:
//   mangled type          bytes 0..2: another key; 0x0b.. and 0x80..: a symbol; the rest is text
//   0x10 symbol length    0x11 symbol args    0x12, 0x13 symbol index args    0x14 arg    0x15 symbol
//   arg                   0..4: key; 5: length, record; 6..8, 0x0f: two bytes; 9, 0x0a: symbol; else a symbol

static uint8_t newerState[0x17a9c];                                    // 1 no, 2 yes, 3 being looked at
static long newerCount;
static uint32_t number(const uint8_t **p) {
    uint32_t n = 0, shift = 0, c;
    do { c = *(*p)++; n |= (c & 127) << shift; shift += 7; } while (c & 128);
    return n;
}
static int null_symbol(const uint8_t **p) {
    const uint8_t *q = *p;
    uint32_t index;
    if (q[0] < 0x80) {                                                 // in the application
        *p = q + 3;
        return q[0] == 0x0B && q[1] == 0x2A && q[2] == 0xA0;           // stores an Observations.Iterator (iOS 26)
    }
    if (q[0] >= 0xF0) { index = ((q[0] & 15) << 16 | q[1] << 8 | q[2]) + 0x1060; *p = q + 3; }
    else if (q[0] >= 0xE0) { index = ((q[0] & 15) << 8 | q[1]) + 0x60; *p = q + 2; }
    else { index = q[0] & 0x7F; *p = q + 1; }
    return index < 0x1347 && !((Ptr const *)(base + 0x49a2430))[index];
}
static int newer(size_t i);
static int newer_record(const uint8_t *p, size_t n, size_t i) {
    const uint8_t *end = p + n;
    int kind = p[0], found = 0;
    if (kind >= 0x10 && kind <= 0x15) {
        p++;
        if (kind != 0x14) found |= null_symbol(&p);
        if (kind == 0x10 || kind == 0x12 || kind == 0x13) number(&p);
        if (kind == 0x10 || kind == 0x15) return found;
        while (p < end && !found) {
            int c = *p;
            if (c < 5) { p++; uint32_t k = number(&p); found |= newer(c & 1 ? i - k : k); }
            else if (c == 5) { p++; uint32_t k = number(&p); found |= newer_record(p, k, i); p += k; }
            else if (c <= 8 || c == 0x0F) p += 3;
            else { p += c <= 0x0A; found |= null_symbol(&p); }
        }
        return found;
    }
    while (p < end && !found) {
        int c = *p;
        if (c < 3) { p++; uint32_t k = number(&p); found |= newer(c & 1 ? i - k : k); }
        else if (c < 0x20 || c >= 0x80) found |= null_symbol(&p);
        else p++;
    }
    return found;
}
static int newer(size_t i) {
    if (i >= sizeof newerState) return 0;
    if (newerState[i]) return newerState[i] == 2;
    newerState[i] = 3;
    Response name = ((Response (*)(uintptr_t))(base + 0x2c570))(i);
    int found = newer_record(name.type, name.state, i);
    newerState[i] = found ? 2 : 1;
    newerCount += found;
    return found;
}
static void find_newer(void) {
    // Not visible from the record itself:
    newerState[0xb2dc] = 2;                                            // a conformance to an AlarmKit protocol (iOS 26)
    newerState[0x5750] = 2;    // Atomic<UInt>, for reflection only, after a check for runtime support (+0x9034e0)
    newerState[0x203] = 2;     // the descriptor takes two arguments, the record has none; nothing in the code uses it
    newerCount = 3;
    for (size_t i = 0; i < sizeof newerState; i++) newer(i);
}

// The table behind the application's lookup holds mangled types and, marked by the first byte, things that are
// not types: witness tables (0x11, 0x15) and conformances of opaque types (0x12). 0x14 0..4 names another key.
static int key_is_type(size_t i) {
    const uint8_t *p = ((Response (*)(uintptr_t))(base + 0x2c570))(i).type;
    return !(p[0] == 0x11 || p[0] == 0x12 || p[0] == 0x15 || (p[0] == 0x14 && p[1] < 5));
}
static size_t seeds, keys, declared;
// The names of the main screen's types, with the application's chat features in them (RootScene and what it is
// made of). The application looks them up by name, and this library supplies the features.
static const uint32_t screens[] = {
    0x3ed1f52, 0x3ed210a, 0x3ed2196, 0x3ed22ca, 0x3ed23a4, 0x3ed23fc, 0x3ed244e, 0x3ed24f8,
    0x3ed2568, 0x3ed25b8, 0x3ed2620, 0x3ed26a0, 0x3ed26e6, 0x3ed2744, 0x3ed279a, 0x3ed27e6,
    0x3ed282a, 0x3ed28b2, 0x3ed28ee, 0x3ed2934, 0x3ed296c, 0x3ed29fc, 0x3ed2a42, 0x3ed2a7a,
    0x3ed2ae2, 0x3ed409a, 0x3ed40d2,
};
// Declared types that only work on iOS 26: AskCardReplyIntent (its result type is an empty name in the original
// application as well) and ExtensionProcess (stores an AppExtensionProcess).
static int newer_declared(size_t i) { return i == keys + 0x4e62 || i == keys + 0x6dcf; }
static const char *types_section;
static Ptr seed_type(size_t i) {
    if (i < keys) return ((Ptr (*)(uintptr_t))(base + 0x122e0))(i);    // the application's own lookup, no trap
    if (i >= keys + declared) {
        const char *name = base + screens[i - keys - declared];
        return swift_getTypeByMangledNameInContext(name, mangled_length(name), NULL, NULL);
    }
    const char *p = types_section + 4 * (i - keys);
    const char *d = near_indirect(p);
    unsigned kind = d ? u32(d) & 31 : 0;
    if (kind < 16 || kind > 18 || (u32(d) & 0x80)) return NULL;
    Ptr type = ((Response (*)(uintptr_t))near(d + 12))(0).type;
    if (!type) LOG("sweep NULL type %s\n", near(d + 8));
    return type;
}

static void child(size_t from, size_t to, int again) {
    for (int s = 1; s < 32; s++) if (s != SIGKILL && s != SIGSTOP) signal(s, SIG_DFL);
    task_set_exception_ports(mach_task_self(), EXC_MASK_ALL & ~EXC_MASK_RESOURCE, MACH_PORT_NULL,
                             EXCEPTION_DEFAULT, THREAD_STATE_NONE);
    memoKey = calloc(MemoCount, sizeof *memoKey);
    memoValue = calloc(MemoCount, sizeof *memoValue);
    Work w = {0};
    w.queued = calloc(SeenCount, sizeof *w.queued);
    for (size_t i = from; i < to; i++) {
        w.again = again && i == from;
        S->seed = (int)i;
        if ((i < keys ? newerState[i] == 2 : newer_declared(i)) || !enter(i + 1, 6)) continue;
        S->spelled[0] = 0;
        Ptr type = seed_type(i);
        if (!type) {
            if (i >= keys + declared) {
                S->nulls++;
                LOG("sweep NULL screen +0x%x\n", screens[i - keys - declared]);
            } else if (i < keys) {
                S->nulls++;
                Response name = ((Response (*)(uintptr_t))(base + 0x2c570))(i);
                LOG("sweep NULL key %zx name=+0x%lx len=%lu\n", i, (unsigned long)((const char *)name.type - base),
                    (unsigned long)name.state);
            }
            continue;
        }
        if (i < keys && !key_is_type(i)) { S->tables++; continue; }
        type = sys_state(0, type).type;                                // the lookup accepts unfinished metadata
        push(type, &w);
        while (w.count) visit(w.item[--w.count], &w);
    }
    _exit(0);
}

extern int cc_mount_empty_host(Ptr);
typedef struct { Ptr *item; size_t count; } Hosts;
static Hosts hosts;
static void remember_host(Ptr type, void *unused) {
    const uintptr_t *t = type;
    if (!is_class(type) && t[0] == 0x202) type = (Ptr)t[2];            // the hosted Optional's payload
    for (size_t i = 0; i < hosts.count; i++) if (hosts.item[i] == type) return;
    if (hosts.count < 4000) hosts.item[hosts.count++] = type;
}
static void finish(int deaths) {
    LOG("sweep seeds=%zu keys=%zu declared=%zu tables=%ld types=%ld names=%ld renamed=%ld assoc=%ld fields=%ld hosts=%ld\n",
        seeds, keys, declared, S->tables, S->types, S->names, S->renamed, S->assocs, S->fields, S->hosts);
    LOG("sweep spelled=%ld unspellable-on-16=%ld layouts=%ld\n", S->spelledNames, S->unspellable, S->layouts);
    LOG("sweep deaths=%d null-keys=%ld null-fields=%ld null-assoc=%ld\n", deaths, S->nulls, S->badFields, S->badAssocs);
    LOG("test sweep.deaths %s\n", deaths ? "FAIL" : "PASS");
    LOG("test sweep.lookup %s\n", S->nulls ? "FAIL" : "PASS");
    LOG("test sweep.assoc %s\n", S->badAssocs ? "FAIL" : "PASS");
    LOG("test sweep.size %s\n", S->names > 20000 && S->hosts > 0 ? "PASS" : "FAIL");
    int failed = (deaths != 0) + (S->nulls != 0) + (S->badAssocs != 0) + !(S->names > 20000 && S->hosts > 0);
    // Second walk in this process, without the checks, to have the hosted types here. Then load the view of a
    // real UIHostingController<View?> with nil for each of them: no application value, no body.
    memoKey = calloc(MemoCount, sizeof *memoKey);
    memoValue = calloc(MemoCount, sizeof *memoValue);
    hosts.item = calloc(4000, sizeof(Ptr));
    Work w = {0};
    w.queued = calloc(SeenCount, sizeof *w.queued);
    w.again = 1;
    for (size_t i = 0; i < seeds; i++) {
        if ((i < keys ? newerState[i] == 2 : newer_declared(i)) || skipped(i + 1, 6)) continue;
        Ptr type = seed_type(i);
        if (type && (i >= keys || key_is_type(i))) push(sys_state(0, type).type, &w);
        while (w.count) {
            Ptr t = w.item[--w.count];
            Ptr d = descriptor_of(t);
            if (d == hosting_descriptor) each_argument(t, remember_host, NULL);
            // The view that is hosted when the drawer opens after sign-in, and what else has the adapted types.
            else if (d == base + 0x424ceac || (d && !is_class(t) && has_adapted(t))) remember_host(t, NULL);
            visit(t, &w);
        }
    }
    LOG("sweep hosted types here: %zu\n", hosts.count);
    dispatch_async(dispatch_get_main_queue(), ^{
        int mounted = 0, views = 0, failed_drawer = 0;
        for (size_t i = 0; i < hosts.count; i++) {
            char text[MaxName];
            Spell s = {text, 0, 0, 1};
            spell(hosts.item[i], &s);
            LOG("mount %zu %s\n", i, text);
            int result = cc_mount_empty_host(hosts.item[i]);           // -1: not a view
            LOG("mount %zu -> %d\n", i, result);
            views += result >= 0;
            mounted += result > 0;
        }
        LOG("mounted %d of %d views, %zu types\n", mounted, views, hosts.count);
        // What opens after sign-in: the drawer hosts a SidebarPaneRoot<Sidebar>? (+0x44b550), and the sidebar's
        // type has the adapted feature types in it. UIKit asks for the controller's class name there.
        const char *root = base + 0x424ceac;
        Ptr view = dlsym(RTLD_DEFAULT, "$s7SwiftUI4ViewMp");
        int panes = 0, opened = 0;
        for (size_t i = 0; i < hosts.count && panes < 20; i++) {
            Ptr witness = has_adapted(hosts.item[i]) ? sys_conforms(hosts.item[i], view) : NULL;
            if (!witness) continue;
            Response pane = ((Response (*)(uintptr_t, Ptr, Ptr))near(root + 12))(0, hosts.item[i], witness);
            char text[MaxName];
            Spell s = {text, 0, 0, 1};
            spell(pane.type, &s);
            LOG("open drawer pane %s\n", text);
            panes++;
            opened += cc_mount_empty_host(pane.type) > 0;
        }
        LOG("test sweep.drawer %s %d of %d\n", panes && opened == panes ? "PASS" : "FAIL", opened, panes);
        failed_drawer = !(panes && opened == panes);
        int ok = views && mounted == views;
        LOG("test sweep.mount %s\n", ok ? "PASS" : "FAIL");
        LOG("DONE types fail=%d\n", failed + !ok + failed_drawer);
    });
}

static void *sweep(void *unused) {
    size_t from = 0;
    int deaths = 0, stalls = 0, again = 0;
    double begin = (double)time(NULL);
    while (from < seeds && deaths < MaxSkip - 1) {
        size_t to = from + 6000 < seeds ? from + 6000 : seeds;
        S->seed = (int)from;
        S->stage = 6;
        S->current = from + 1;
        pid_t pid = fork();
        if (pid == 0) child(from, to, again);
        if (pid < 0) { LOG("fork failed %d\n", errno); break; }
        int status = 0;
        uint64_t beat = S->beat;
        double quiet = (double)time(NULL);
        int stalled = 0;
        while (waitpid(pid, &status, WNOHANG) == 0) {
            usleep(20000);
            if (S->beat != beat) { beat = S->beat; quiet = (double)time(NULL); }
            else if ((double)time(NULL) - quiet > 40) { kill(pid, SIGKILL); waitpid(pid, &status, 0); stalled = 1; break; }
        }
        LOG("sweep child %zu-%zu seed=%d types=%ld t=%.0f\n", from, to, S->seed, S->types, (double)time(NULL) - begin);
        if (!stalled && WIFEXITED(status) && WEXITSTATUS(status) == 0) { from = to; stalls = again = 0; continue; }
        if (stalled && stalls++ < 1) { from = (size_t)S->seed; again = 1; continue; }   // maybe a lock taken at fork time
        stalls = 0;
        deaths++;
        LOG("sweep DIED signal=%d stage=%s seed=%x type=%s\n", WIFSIGNALED(status) ? WTERMSIG(status) : -1,
            stageName[S->stage], S->seed, S->spelled);
        S->skip[S->skips++] = mix(S->current, (uint64_t)S->stage + 100);
        from = (size_t)S->seed;
        again = 1;
    }
    finish(deaths);
    return NULL;
}

__attribute__((visibility("hidden"))) void cc_sweep_types(void) {
    base = (const char *)_dyld_get_image_header(0);
    Dl_info me;
    dladdr((void *)cc_sweep_types, &me);
    self_image = me.dli_fbase;
    getsegmentdata((const void *)base, "__TEXT", (unsigned long *)&base_size);
    getsegmentdata((const void *)self_image, "__TEXT", (unsigned long *)&self_size);
    void *core = dlopen("/usr/lib/swift/libswiftCore.dylib", RTLD_NOLOAD | RTLD_LAZY);
    sys_conforms = dlsym(core, "swift_conformsToProtocol");
    sys_assoc = dlsym(core, "swift_getAssociatedTypeWitness");
    sys_assoc_conf = dlsym(core, "swift_getAssociatedConformanceWitness");
    sys_type = dlsym(core, "swift_getTypeByMangledNameInContext");
    sys_state = dlsym(core, "swift_checkMetadataState");
    sys_name = dlsym(core, "swift_getTypeName");
    sys_mangled = dlsym(core, "swift_getMangledTypeName");
    equatable = dlsym(core, "$sSQMp");
    ag_layout = dlsym(RTLD_DEFAULT, "AGPrefetchCompareValues");
    dynamic_property = dlsym(RTLD_DEFAULT, "$s7SwiftUI15DynamicPropertyMp");
    if (!sys_name || !sys_mangled || !equatable || !dynamic_property) {
        LOG("sweep setup name=%d mangled=%d equatable=%d layout=%d dynamic=%d\n", sys_name != NULL, sys_mangled != NULL,
            equatable != NULL, ag_layout != NULL, dynamic_property != NULL);
        LOG("DONE types fail=1\n");
        return;
    }
    array_storage = dlsym(core, "$ss23_ContiguousArrayStorageCMa");
    hosting_descriptor = dlsym(RTLD_DEFAULT, "$s7SwiftUI19UIHostingControllerCMn");
    unsigned long n = 0;
    types_section = (const char *)getsectiondata((const void *)base, "__TEXT", "__swift5_types", &n);
    if (!core || !sys_conforms || !sys_assoc || !sys_assoc_conf || !sys_type || !array_storage || !sys_state || !hosting_descriptor ||
        u32(base + 0x3b79e9c) != 0x17a9c || u32(base + 0x122e0) != 0xd0026e08) {
        LOG("sweep setup core=%d conforms=%d assoc=%d type=%d storage=%d host=%d count=%x code=%x\n", core != NULL,
            sys_conforms != NULL, sys_assoc != NULL, sys_type != NULL, array_storage != NULL, hosting_descriptor != NULL,
            u32(base + 0x3b79e9c), u32(base + 0x122e0));
        LOG("DONE types fail=1\n");
        return;
    }
    keys = 0x17a9c;
    declared = n / 4;
    seeds = keys + declared + sizeof screens / sizeof *screens;
    load_conformances(base);
    load_conformances(self_image);
    qsort(table, tableCount, sizeof *table, by_descriptor);
    S = mmap(NULL, sizeof *S, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_ANON, -1, 0);
    find_newer();
    LOG("sweep start keys=%zu newer=%ld declared=%zu conformances=%zu\n", keys, newerCount, declared, tableCount);
    pthread_attr_t a;
    pthread_attr_init(&a);
    pthread_attr_setstacksize(&a, 16 << 20);
    pthread_t t;
    pthread_create(&t, &a, sweep, NULL);
}
#endif
