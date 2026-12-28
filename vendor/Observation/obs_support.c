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

// ---- SwiftUI bridge for iOS 16 (GPTCompat16)
// iOS 17 SwiftUI evaluates every view body inside observation tracking and invalidates that body's
// AttributeGraph attribute when a tracked property changes. iOS 16 SwiftUI knows nothing about
// Observation, so we do it here: access() remembers the attribute being evaluated (weakly), didSet()
// invalidates the attributes that read that property and asks the hosting views to render again.
#include <stdint.h>
#include <stdbool.h>
#include <TargetConditionals.h>
#include <CoreFoundation/CoreFoundation.h>
#include <stdlib.h>
#include <dlfcn.h>
#include <pthread.h>
#include <string.h>
#include <dispatch/dispatch.h>
#include <objc/runtime.h>
#include <objc/message.h>
#include <execinfo.h>
#include <stdio.h>
#include <time.h>
#include <stdatomic.h>

typedef uint32_t ag_attr;
typedef uint64_t ag_weak;                     // AGWeakAttribute {uint32 attribute, uint32 subgraph seed}
static ag_attr (*ag_current)(void);
static ag_weak (*ag_make_weak)(ag_attr);
static ag_attr (*ag_weak_get)(ag_weak);
static void (*ag_invalidate)(ag_attr);
// DynamicBody forcing (see force_body)
typedef struct { const void *type; void *body; } ag_info_t;          // AGAttributeInfo
typedef struct { const void *value; long changed; } ag_value_t;      // AGValue {const void *, bool}
static ag_info_t (*ag_get_info)(ag_attr);                            // AGGraphGetAttributeInfo
static ag_attr (*ag_create_indirect)(ag_attr);                       // AGGraphCreateIndirectAttribute
static void (*ag_set_indirect)(ag_attr, ag_attr);                    // AGGraphSetIndirectAttribute
static void *(*ag_attr_subgraph)(ag_attr);                           // AGGraphGetAttributeSubgraph
static void *(*ag_sub_current)(void);                                // AGSubgraphGetCurrent
static void (*ag_sub_set_current)(void *);                           // AGSubgraphSetCurrent
static ag_value_t (*ag_get_value)(ag_attr, uint32_t, const void *);  // AGGraphGetValue
static _Atomic int dyn_mode = 1;                      // 0 = plain invalidation, 1 = retarget an indirect container
#if TARGET_OS_SIMULATOR
int _cc_obs_set_dyn_mode(int m) {
    int previous = dyn_mode;
    if (getenv("SIMULATOR_DEVICE_NAME") && (m == 0 || m == 1)) dyn_mode = m;
    return previous;
}
#endif
static const void *(*ag_clear_update)(void);  // AGGraphClearUpdate: returns the thread's update pointer, tags a live one "cleared"
static void (*ag_set_update)(const void *);   // AGGraphSetUpdate
static _Atomic int ag_state;                          // 0 unresolved, 1 ok, -1 unavailable

static _Atomic int use_pump = 1;
static int use_render = 1;                    // 0 = never walk the hosting views after a delivery (experiments only)
static _Atomic int use_bp = 1;                // 0 = never postpone a refresh after an expensive render
#if TARGET_OS_SIMULATOR
static int use_once = 1;                      // CC_OBS_ONCE=0: the first forced update always flips as well
#else
enum { use_once = 1 };
#endif
// Identity of this build of the library, printed by the shim's launch line: a library left over from an
// earlier install (a process the system kept prewarmed) then shows a different value than the shim's own.
#ifndef CC_BUILD_ID
#define CC_BUILD_ID "local"
#endif
const char *_cc_obs_build(void) { return CC_BUILD_ID " " __DATE__ " " __TIME__; }
static int obs_option(CFStringRef key, const char *name) {
    const char *override = getenv(name);
    if (override) return atoi(override) != 0;
    CFBundleRef app = CFBundleGetMainBundle();
    CFTypeRef raw = app ? CFBundleGetValueForInfoDictionaryKey(app, key) : NULL;
    if (raw && CFGetTypeID(raw) == CFBooleanGetTypeID()) return CFBooleanGetValue(raw);
    int value;
    if (raw && CFGetTypeID(raw) == CFNumberGetTypeID() &&
        CFNumberGetValue(raw, kCFNumberIntType, &value)) return value != 0;
    return 1;
}
typedef void (*obs_log_fn)(const char *, ...);
static obs_log_fn obs_log(void) {
    return (obs_log_fn)dlsym(RTLD_DEFAULT, "gptc_log");
}

// Published with ag_state after dispatch_once initialization.
static obs_log_fn report_log;

static void resolve_symbols(void *unused) {
    ag_current = (ag_attr (*)(void))dlsym(RTLD_DEFAULT, "AGGraphGetCurrentAttribute");
    ag_make_weak = (ag_weak (*)(ag_attr))dlsym(RTLD_DEFAULT, "AGCreateWeakAttribute");
    ag_weak_get = (ag_attr (*)(ag_weak))dlsym(RTLD_DEFAULT, "AGWeakAttributeGetAttribute");
    ag_invalidate = (void (*)(ag_attr))dlsym(RTLD_DEFAULT, "AGGraphInvalidateValue");
    ag_get_info = (ag_info_t (*)(ag_attr))dlsym(RTLD_DEFAULT, "AGGraphGetAttributeInfo");
    ag_create_indirect = (ag_attr (*)(ag_attr))dlsym(RTLD_DEFAULT, "AGGraphCreateIndirectAttribute");
    ag_set_indirect = (void (*)(ag_attr, ag_attr))dlsym(RTLD_DEFAULT, "AGGraphSetIndirectAttribute");
    ag_attr_subgraph = (void *(*)(ag_attr))dlsym(RTLD_DEFAULT, "AGGraphGetAttributeSubgraph");
    ag_sub_current = (void *(*)(void))dlsym(RTLD_DEFAULT, "AGSubgraphGetCurrent");
    ag_sub_set_current = (void (*)(void *))dlsym(RTLD_DEFAULT, "AGSubgraphSetCurrent");
    ag_get_value = (ag_value_t (*)(ag_attr, uint32_t, const void *))dlsym(RTLD_DEFAULT, "AGGraphGetValue");
    dyn_mode = obs_option(CFSTR("GPTCompat16ObsDyn"), "CC_OBS_DYN");
    if (getenv("SIMULATOR_DEVICE_NAME"))
        fprintf(stderr, "[GPTCompat16][obs] AG: info=%d indirect=%d setind=%d subgraph=%d cur=%d setcur=%d getvalue=%d wasmod=%d addinput=%d mutate=%d setdep=%d update=%d dyn_mode=%d\n",
                !!ag_get_info, !!ag_create_indirect, !!ag_set_indirect, !!ag_attr_subgraph, !!ag_sub_current, !!ag_sub_set_current,
                !!ag_get_value, !!dlsym(RTLD_DEFAULT, "AGGraphCurrentAttributeWasModified"), !!dlsym(RTLD_DEFAULT, "AGGraphAddInput"),
                !!dlsym(RTLD_DEFAULT, "AGGraphMutateAttribute"), !!dlsym(RTLD_DEFAULT, "AGGraphSetIndirectDependency"),
                !!dlsym(RTLD_DEFAULT, "AGGraphUpdateValue"), dyn_mode);
    ag_clear_update = (const void *(*)(void))dlsym(RTLD_DEFAULT, "AGGraphClearUpdate");
    ag_set_update = (void (*)(const void *))dlsym(RTLD_DEFAULT, "AGGraphSetUpdate");
    int unmask = obs_option(CFSTR("GPTCompat16ObsUnmask"), "CC_OBS_UNMASK");
    use_pump = obs_option(CFSTR("GPTCompat16ObsPump"), "CC_OBS_PUMP");
    use_render = obs_option(CFSTR("GPTCompat16ObsRender"), "CC_OBS_RENDER");
    use_bp = obs_option(CFSTR("GPTCompat16ObsBackpressure"), "CC_OBS_BACKPRESSURE");
#if TARGET_OS_SIMULATOR
    if (getenv("CC_OBS_ONCE")) use_once = atoi(getenv("CC_OBS_ONCE")) != 0;
#endif
    obs_log_fn log = obs_log();
    report_log = log;
    if (log) log("obs resolve base=%d%d%d%d update=%d%d dynamic=%d%d%d%d%d%d%d dyn_mode=%d unmask=%d pump=%d backpressure=%d",
        !!ag_current, !!ag_make_weak, !!ag_weak_get, !!ag_invalidate, !!ag_clear_update, !!ag_set_update,
        !!ag_get_info, !!ag_create_indirect, !!ag_set_indirect, !!ag_attr_subgraph, !!ag_sub_current,
        !!ag_sub_set_current, !!ag_get_value, dyn_mode, unmask, use_pump, use_bp);
    if (!unmask) ag_clear_update = NULL;
    ag_state = (ag_current && ag_make_weak && ag_weak_get && ag_invalidate) ? 1 : -1;
}

static int ag_resolve(void) {
    static dispatch_once_t once;
    dispatch_once_f(&once, NULL, resolve_symbols);
    return ag_state > 0;
}

static inline int AG_NIL(ag_attr a) { return a == 0 || a == 2; }

// The attribute being updated on this thread. SwiftUI calls a view's `body` inside Graph.withoutUpdate
// (AGGraphClearUpdate ... AGGraphSetUpdate): the thread's update pointer is then only TAGGED as cleared
// (low bit) and AGGraphGetCurrentAttribute answers nil, although the frame stack is intact. Untag it for the
// query and put the pointer back exactly as it was: a read inside `body` then maps to that body's own
// attribute, which is what iOS 17 SwiftUI records for Observation.
// *in_update: 1 = an update is in progress on this thread, 0 = none, -1 = unknown (symbols missing).
static _Atomic unsigned long stat_unmask, stat_unmask_fail, stat_noupdate;
void _cc_obs_log_stats(void);
static ag_attr cc_current(int *in_update) {
    ag_attr a = ag_current();
    if (!AG_NIL(a)) { if (in_update) *in_update = 1; return a; }
    if (!ag_clear_update || !ag_set_update) { if (in_update) *in_update = -1; return a; }
    const void *u = ag_clear_update();
    if (!u) { stat_noupdate++; if (in_update) *in_update = 0; return a; }
    if ((uintptr_t)u & 1) {
        ag_set_update((const void *)((uintptr_t)u & ~(uintptr_t)1));
        a = ag_current();
    }
    ag_set_update(u);
    if (AG_NIL(a)) stat_unmask_fail++;
    else if (stat_unmask++ < 4 && getenv("SIMULATOR_DEVICE_NAME"))
        fprintf(stderr, "[GPTCompat16][obs] unmasked update %p -> attribute %u\n", u, a);
    if (in_update) *in_update = 1;
    return a;
}

enum target { OBS_ATTRIBUTE, OBS_WINDOW, OBS_ROOT };
struct ent {
    uintptr_t ctx; intptr_t kp; ag_weak w; struct ent *next; enum target kind;
    unsigned batch; struct ent *peer;        // main-thread representable reads only
};
#define NB 4096
static struct ent *buckets[NB];
static _Atomic long nentries;                 // read without the lock by _cc_obs_has_any (any thread)
static os_unfair_lock reg_lock = OS_UNFAIR_LOCK_INIT;
static _Atomic unsigned long stat_access;
static unsigned long stat_inval;
static _Atomic unsigned long worker_reads, worker_owners, worker_registered;
#if TARGET_OS_SIMULATOR
void _cc_obs_test_workers(unsigned long *out) {
    out[0] = worker_reads;
    out[1] = worker_owners;
    out[2] = worker_registered;
}
#endif

// Entries are bucketed by registrar and key path: a read only walks the readers of that one property.
// So that a registrar's destruction can retire all its subscriptions without walking the entire registry,
// the key paths seen per registrar are kept in a second table (bucketed by registrar alone).
static inline size_t bidx(uintptr_t c) { return (size_t)((c >> 4) * 31u) % NB; }
static inline size_t bidx2(uintptr_t c, intptr_t kp) {
    uint64_t h = ((uint64_t)(c >> 4) ^ ((uint64_t)kp * 0x9E3779B97F4A7C15ull)) * 0xFF51AFD7ED558CCDull;
    return (size_t)(h >> 40) % NB;
}

// Main thread, outside reg_lock. The same qualified adaptor and _view
// validation as force_body. Cache both answers by exact rule metadata.
static int adaptor_rule(ag_attr a) {
    if (!dyn_mode || (a & 3) || !ag_get_info) return 0;
    static int (*check)(const void *);
    static struct { const void *meta; int adaptor; } cache[256];
    ag_info_t info = ag_get_info(a);
    const void *meta = info.type ? *(const void *const *)info.type : NULL;
    if (!meta) return 0;
    size_t i = ((uintptr_t)meta >> 4) & 255;
    if (cache[i].meta != meta) {
        if (!check) check = dlsym(RTLD_DEFAULT, "cc_obs_adaptor_rule");
        if (!check) return 0;
        cache[i].adaptor = check(meta);
        cache[i].meta = meta;
    }
    return cache[i].adaptor;
}

// A reused representable can read the same property from a new registrar
// while the old one remains alive. Keep a reverse index of just these
// readers by full weak identity and key path. All links are under reg_lock.
static struct ent *peers[NB];
static void unlink_peer(struct ent *e) {
    if (!e->batch) return;
    struct ent **p = &peers[bidx2(e->w, e->kp)];
    while (*p && *p != e) p = &(*p)->peer;
    if (*p) *p = e->peer;
    e->peer = NULL;
    e->batch = 0;
}

// Main-queue reads in one synchronous pass belong together. Merge multiple
// evaluations before the queue yields conservatively: both models might be
// read. Only retire an older read if this very owner read that property from
// a replacement. Never clear unrelated keys on a partial property update.
static unsigned read_batch = 1;
static int closing_reads;
static void close_reads(ag_weak w, intptr_t kp, unsigned batch) {
    size_t b = bidx2(w, kp);
    os_unfair_lock_lock(&reg_lock);
    struct ent *latest = peers[b];
    while (latest && !(latest->w == w && latest->kp == kp && latest->batch == batch))
        latest = latest->peer;
    if (latest) {
        for (struct ent **pp = &peers[b], *e; (e = *pp); ) {
            if (e->w != w || e->kp != kp || e->batch == batch || e->batch == read_batch) {
                pp = &e->peer;
                continue;
            }
            struct ent **slot = &buckets[bidx2(e->ctx, kp)];
            while (*slot && *slot != e) slot = &(*slot)->next;
            *pp = e->peer;
            if (*slot) { *slot = e->next; free(e); nentries--; }
        }
    }
    os_unfair_lock_unlock(&reg_lock);
}
static void note_adaptor_read(struct ent *e) { // main thread, under reg_lock
    if (e->batch == read_batch) return;
    if (!closing_reads) {
        closing_reads = 1;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!++read_batch) ++read_batch;
            closing_reads = 0;
        });
    }
    ag_weak w = e->w;
    intptr_t kp = e->kp;
    size_t b = bidx2(w, kp);
    if (!e->batch) { e->peer = peers[b]; peers[b] = e; }
    unsigned batch = e->batch = read_batch;
    for (struct ent *p = peers[b]; p; p = p->peer) {
        if (p == e || p->w != w || p->kp != kp) continue;
        // The first reader in this pass schedules reconciliation. Capture
        // identifiers only: a concurrent write or deinit can unlink entries.
        if (p->batch == batch) return;
        dispatch_async(dispatch_get_main_queue(), ^{ close_reads(w, kp, batch); });
        return;
    }
}
struct cx { uintptr_t ctx; struct cx *next; unsigned n, cap; intptr_t *kps; };
static struct cx *cxb[NB];                    // under reg_lock
static _Atomic long ncx;                      // read without the lock by _cc_obs_forget
static int cx_incomplete;                     // under reg_lock: an entry was linked without its note (out of memory)
static int cx_note(uintptr_t ctx, intptr_t kp) {      // under reg_lock; 0 = out of memory
    size_t b = bidx(ctx);
    struct cx *c = cxb[b];
    while (c && c->ctx != ctx) c = c->next;
    if (!c) {
        if (!(c = calloc(1, sizeof *c))) return 0;
        c->ctx = ctx; c->next = cxb[b]; cxb[b] = c; ncx++;
    }
    for (unsigned i = 0; i < c->n; i++) if (c->kps[i] == kp) return 1;
    if (c->n == c->cap) {
        unsigned cap = c->cap ? c->cap * 2 : 4;
        intptr_t *p = realloc(c->kps, cap * sizeof *p);
        if (!p) return 0;
        c->kps = p; c->cap = cap;
    }
    c->kps[c->n++] = kp;
    return 1;
}

// Only the reading thread can recover its current graph attribute.
static _Atomic unsigned long stat_calls;
static unsigned long stat_main, stat_nil;
// WindowGroup lazy content (GPTCompat16 shim): reads while a token is active are recorded against the token,
// a later change calls back into the shim (cc_lazy_refresh) to re-evaluate the content.
static _Thread_local uint32_t lazy_token;
// Reads inside an AttributeGraph update whose current attribute is nil (iOS 16 evaluates some bodies that
// way) cannot be tied to an attribute: they are recorded as ROOT dependencies and a change rebuilds the
// window content (cc_root_rebuild in the shim). Coarse, but correct.
static _Thread_local int root_read;
static const void *ag_base;
static int inside_ag_update(void) {
    if (!ag_base) { Dl_info di; if (dladdr((void *)ag_current, &di)) ag_base = di.dli_fbase; else return 0; }
    void *bt[48]; int n = backtrace(bt, 48);
    for (int i = 2; i < n; i++) { Dl_info di; if (dladdr(bt[i], &di) && di.dli_fbase == ag_base) return 1; }
    return 0;
}
static unsigned long stat_root;
void _cc_obs_lazy_begin(uint32_t t) { lazy_token = t; }
void _cc_obs_lazy_end(void) { lazy_token = 0; }
static ag_attr stat_last_nil;
// The attribute _cc_obs_active found, for the _cc_obs_access that follows it on the same thread (the
// registrar calls them back to back): the second lookup would give the same answer. Consumed once.
static _Thread_local ag_attr hint_attr;
int _cc_obs_active(void) {
    stat_calls++;
    if (!ag_resolve()) return 0;
    if (!pthread_main_np()) {
        // Rendering can evaluate Shape.path or Canvas on a worker. Never
        // turn an ordinary background read into a whole-window dependency.
        worker_reads++;
        ag_attr wa = cc_current(NULL);
        if (AG_NIL(wa)) return 0;
        worker_owners++;
        hint_attr = wa;
        return 1;
    }
    stat_main++;
    if (lazy_token) return 1;
    int in_update = 0;
    ag_attr a = cc_current(&in_update);
    if (stat_calls % 250 == 0 && getenv("SIMULATOR_DEVICE_NAME"))
        _cc_obs_log_stats();
    if (AG_NIL(a)) {
        stat_nil++; stat_last_nil = a;
        if (in_update > 0 || (in_update < 0 && inside_ag_update())) { root_read = 1; stat_root++; return 1; }
        if (stat_nil <= 12 && getenv("SIMULATOR_DEVICE_NAME")) {   // sim diagnostic: who reads observables outside a rule
            void *bt[14]; int n = backtrace(bt, 14);
            char line[1024]; int k = snprintf(line, sizeof line, "[GPTCompat16][obsbt] #%lu", stat_nil);
            for (int i = 2; i < n && k < 1000; i++) {
                Dl_info di;
                if (dladdr(bt[i], &di) && di.dli_fname) {
                    const char *s = strrchr(di.dli_fname, '/');
                    k += snprintf(line + k, sizeof line - k, " %s+0x%lx", s ? s + 1 : di.dli_fname,
                                  (unsigned long)((char *)bt[i] - (char *)di.dli_fbase));
                }
            }
            fprintf(stderr, "%s\n", line);
        }
        return 0;
    }
    hint_attr = a;
    return 1;
}

void _cc_obs_stats2(unsigned long *calls, unsigned long *mainc, unsigned long *nilc, int *state, unsigned *lastnil) {
    *calls = stat_calls; *mainc = stat_main; *nilc = stat_nil - stat_root; *state = ag_state; *lastnil = stat_last_nil;
}

// sim diagnostic: name the key paths that end up as ROOT dependencies / trigger ROOT rebuilds.
// Observation passes keyPath.hashValue; the Swift side reports hash -> name for root reads.
#define KPSEEN 512
static intptr_t kp_seen[KPSEEN]; static int n_kpseen;
static unsigned long n_mutlog;
static int kp_first(intptr_t kp) {           // 1 the first time a key path hash is reported
    for (int i = 0; i < n_kpseen; i++) if (kp_seen[i] == kp) return 0;
    if (n_kpseen < KPSEEN) kp_seen[n_kpseen++] = kp;
    return 1;
}
static int sim(void) { static int s = -1; if (s < 0) s = getenv("SIMULATOR_DEVICE_NAME") != NULL; return s; }
static void log_kp(const char *what, uintptr_t ctx, intptr_t kp) {
    if (!sim()) return;
    if (what[5] == 'm') { if (n_mutlog++ >= 80) return; }      // "root-mutated": every one (capped)
    else return;                                                // root reads: named once via the Swift side
    fprintf(stderr, "[GPTCompat16][kp] %s ctx=%p kp=%lx\n", what, (void *)ctx, (unsigned long)kp);
}
int _cc_obs_root_pending(void) { return root_read && sim() && n_kpseen < KPSEEN; }
void _cc_obs_log_kp_name(intptr_t kp, const char *name) {
    if (!kp_first(kp)) return;
    fprintf(stderr, "[GPTCompat16][kp] root-read kp=%lx %s\n", (unsigned long)kp, name);
}
// Throttle only this registrar+property, not all instances sharing its
// key path. Keep the subscription while cooling down, so a later write
// can still refresh the UI without needing a prior re-read.
#define LOOPN 64
struct throttle { uintptr_t ctx; intptr_t kp; int n, pending; double t0, until, fired; };
static struct throttle loopt[LOOPN];
static _Atomic int has_roots;
static _Atomic unsigned long stat_root_suppressed;
static double now_s(void) { return (double)clock_gettime_nsec_np(CLOCK_MONOTONIC) / 1e9; }
// One outstanding timer covers all windows. No registrar, key path or
// graph object is retained by the timer. Protected by reg_lock.
static double trailing_due;
static uint64_t trailing_id;
static unsigned long stat_trailing;
// A rebuild gives the whole content a new identity, so every onAppear and
// task in it runs again. The per-key rule cannot see a loop in which the
// rebuilt content owns a new object each time. More rebuilds than this in a
// few seconds is such a loop: stale content is better than a frozen app.
#define ROOT_RING 20
#define ROOT_RING_SECONDS 5.0
static double root_ring[ROOT_RING];           // main thread
static int root_ring_next;
static void rebuild_windows(void) {
    static bool (*rebuild)(void);
    if (!rebuild) rebuild = (bool (*)(void))dlsym(RTLD_DEFAULT, "cc_root_rebuild");
    if (!rebuild) return;
    // Every root rebuild covers all writes suppressed up to this point.
    // Leave each cooldown in place: a later write can arm a fresh timer.
    os_unfair_lock_lock(&reg_lock);
    if (trailing_due) {
        for (int i = 0; i < LOOPN; i++) loopt[i].pending = 0;
        trailing_due = 0;
    }
    os_unfair_lock_unlock(&reg_lock);
    double t = now_s(), oldest = root_ring[root_ring_next];
    if (oldest && t - oldest < ROOT_RING_SECONDS) {
        static double last_note;
        obs_log_fn log = t - last_note > 60 ? obs_log() : NULL;
        if (log) { last_note = t; log("obs: %d whole-window rebuilds in %.1f s, the next ones are skipped", ROOT_RING, t - oldest); }
        return;
    }
    // Several keys of one batch ask for the same rebuild: count rebuilds, not requests.
    if (!rebuild()) return;
    root_ring[root_ring_next] = t;
    root_ring_next = (root_ring_next + 1) % ROOT_RING;
}
static void schedule_trailing(double delay, uint64_t ticket) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        os_unfair_lock_lock(&reg_lock);
        if (!trailing_due || ticket != trailing_id) {
            os_unfair_lock_unlock(&reg_lock);
            return;
        }
        double now = now_s(), remaining = trailing_due - now;
        if (remaining <= 0)
            for (int i = 0; i < LOOPN; i++) if (loopt[i].pending) loopt[i].fired = now;
        os_unfair_lock_unlock(&reg_lock);
        if (remaining > 0) { schedule_trailing(remaining, ticket); return; }
        stat_trailing++;
        rebuild_windows();
    });
}
static void suppress_root(struct throttle *slot) {
    stat_root_suppressed++;
    // The delayed rebuild made for this key ran, and the burst being cut
    // short now began right after it: the rebuilt content wrote the key
    // again. Another delayed rebuild would repeat that for ever, so this
    // burst ends here. The subscription stays, a later write is shown.
    if (slot->fired && slot->t0 - slot->fired < 3.0) return;
    slot->pending = 1;
    int armed = trailing_due != 0;
    if (slot->until > trailing_due) trailing_due = slot->until;
    if (!armed) schedule_trailing(trailing_due - now_s(), ++trailing_id);
}
static int root_rebuild_allowed(struct throttle *table, uintptr_t ctx, intptr_t kp, double t) {
    int i = 0, oldest = 0;
    for (; i < LOOPN; i++) {
        if (table[i].ctx == ctx && table[i].kp == kp) break;
        if (table[i].t0 < table[oldest].t0) oldest = i;
    }
    if (i == LOOPN) {
        i = oldest;
        table[i] = (struct throttle){.ctx = ctx, .kp = kp, .t0 = t};
    }
    if (t < table[i].until) {
        if (table == loopt) suppress_root(&table[i]);
        return 0;
    }
    if (t - table[i].t0 >= 3.0) { table[i].t0 = t; table[i].n = 0; }
    if (++table[i].n >= 3) {
        table[i].until = t + 3.0;
        if (table == loopt) suppress_root(&table[i]);
        return 0;
    }
    return 1;
}

// The hosting-view walk (request_render): count, time, views visited, hosting views marked. Main thread.
static unsigned long max_walk_ns, total_walk_ns, walks, walk_views, walk_hosts;
#if TARGET_OS_SIMULATOR
static _Atomic unsigned long peak_chain;
void _cc_obs_test_metrics(unsigned long *out) {
    if (out) {
        out[0] = peak_chain; out[1] = walks; out[2] = total_walk_ns; out[3] = max_walk_ns;
    } else {
        peak_chain = walks = total_walk_ns = max_walk_ns = 0;
    }
}
#endif

static long sweep_at = 8192;
static void sweep_dead(void);
// force_body watches one attribute while it updates it: a read registered for that attribute in the meantime
// proves that the update evaluated the body.
static _Thread_local ag_attr watch_attr;
static _Thread_local int watch_hit;
void _cc_obs_access(uintptr_t ctx, intptr_t kp) {
    ag_weak w;
    // The entire high word of an AGWeakAttribute belongs to its seed.
    // Store target kind separately, including for long sessions with high seeds.
    enum target kind = OBS_ATTRIBUTE;
    ag_attr a = hint_attr;
    hint_attr = 0;
    if (lazy_token) { kind = OBS_WINDOW; w = lazy_token; }
    else if (root_read) { root_read = 0; kind = OBS_ROOT; w = 0; }
    else {
        if (AG_NIL(a)) a = cc_current(NULL);
        if (AG_NIL(a)) return;
        if (a == watch_attr) watch_hit = 1;
        w = ag_make_weak(a);
    }
    const int worker = !pthread_main_np();
    const int adaptor = !worker && kind == OBS_ATTRIBUTE && kp && adaptor_rule(a);
    size_t b = bidx2(ctx, kp);
    os_unfair_lock_lock(&reg_lock);
#if TARGET_OS_SIMULATOR
    unsigned long chain = 0;
#endif
    for (struct ent *e = buckets[b]; e; e = e->next) {
#if TARGET_OS_SIMULATOR
        if (++chain > peak_chain) peak_chain = chain;
#endif
        if (e->ctx == ctx && e->kp == kp && e->w == w && e->kind == kind) {
            if (adaptor) note_adaptor_read(e);
            // Read again off the main thread: no longer the main pass's to retire.
            if (worker) { unlink_peer(e); worker_registered++; }
            os_unfair_lock_unlock(&reg_lock);
            return;
        }
    }
    struct ent *e = malloc(sizeof *e);
    if (!e) { os_unfair_lock_unlock(&reg_lock); return; }
    // Without its note the entry is still linked (no update is lost); forget() then scans every bucket.
    if (!cx_note(ctx, kp)) cx_incomplete = 1;
    *e = (struct ent){ctx, kp, w, buckets[b], kind};
    buckets[b] = e; long live = ++nentries; stat_access++;
    if (adaptor) note_adaptor_read(e);
    os_unfair_lock_unlock(&reg_lock);
    if (worker) worker_registered++;
    else if (live > sweep_at) sweep_dead();
    if (kind == OBS_ROOT) log_kp("root-read", ctx, kp);
}

int _cc_obs_has_any(void) { return nentries > 0; }

void _cc_obs_forget(uintptr_t ctx) {          // registrar deinit, any thread
    if (!nentries && !has_roots && !ncx) return;
    os_unfair_lock_lock(&reg_lock);
    struct cx **cp = &cxb[bidx(ctx)];
    while (*cp && (*cp)->ctx != ctx) cp = &(*cp)->next;
    struct cx *c = *cp;
    if (c) { *cp = c->next; ncx--; }
    // Every bucket this registrar's entries can be in; all of them when a note is missing.
    size_t count = cx_incomplete ? NB : c ? c->n : 0;
    for (size_t i = 0; i < count; i++)
        for (struct ent **pp = &buckets[cx_incomplete ? i : bidx2(ctx, c->kps[i])]; *pp;) {
            struct ent *e = *pp;
            if (e->ctx == ctx) { *pp = e->next; unlink_peer(e); free(e); nentries--; }
            else pp = &e->next;
        }
    if (c) { free(c->kps); free(c); }
    if (has_roots) {
        int remaining = 0, pending = 0;
        for (int i = 0; i < LOOPN; i++) {
            if (loopt[i].ctx == ctx) loopt[i] = (struct throttle){0};
            remaining |= loopt[i].ctx != 0;
            pending |= loopt[i].pending;
        }
        has_roots = remaining;
        if (!pending) trailing_due = 0;
    }
    os_unfair_lock_unlock(&reg_lock);
}

// An entry lives until its property changes. Views that went away (scrolled-off rows, closed sheets) leave
// entries whose weak attribute is dead, for properties that may never change again: sweep them out when the
// table has doubled since the last sweep. Main thread only (asks AttributeGraph about each attribute).
static unsigned long stat_sweeps, stat_swept;
static void sweep_dead(void) {
    struct ent *dead = NULL; long kept = 0;
    os_unfair_lock_lock(&reg_lock);
    for (size_t b = 0; b < NB; b++)
        for (struct ent **pp = &buckets[b]; *pp;) {
            struct ent *e = *pp;
            if (e->kind == OBS_ATTRIBUTE && AG_NIL(ag_weak_get(e->w))) { *pp = e->next; unlink_peer(e); e->next = dead; dead = e; nentries--; }
            else { pp = &e->next; kept++; }
        }
    os_unfair_lock_unlock(&reg_lock);
    for (struct ent *n; dead; dead = n) { n = dead->next; free(dead); stat_swept++; }
    stat_sweeps++;
    sweep_at = kept * 2 > 8192 ? kept * 2 : 8192;
}

static SEL s_subviews, s_layout, s_count, s_at;
// Whether a class is a hosting view, remembered per class. A slot is trusted only for the class stored in
// it, so a collision costs one more name check and never gives a wrong answer. Main thread only.
#define HCN 256
static struct { Class cls; int host; } hcache[HCN];
static int is_hosting(Class c) {
    size_t i = ((uintptr_t)c >> 4) & (HCN - 1);
    if (hcache[i].cls != c) {
        // UIHostingConfiguration owns a separate graph in a table/collection
        // cell. Laying out the surrounding controller does not flush that graph.
        const char *name = class_getName(c);
        hcache[i].host = strstr(name, "_UIHostingView") != NULL ||
            (strncmp(name, "_TtGC7SwiftUI", 13) == 0 && strstr(name, "20UIHostingContentView") != NULL);
        hcache[i].cls = c;
    }
    return hcache[i].host;
}
static void walk_hosting(id v, int depth) {
    if (!v || depth > 64) return;
    walk_views++;
    if (is_hosting(object_getClass(v))) { walk_hosts++; ((void (*)(id, SEL))objc_msgSend)(v, s_layout); }
    id subs = ((id (*)(id, SEL))objc_msgSend)(v, s_subviews);
    long cnt = ((long (*)(id, SEL))objc_msgSend)(subs, s_count);
    for (long i = 0; i < cnt; i++)
        walk_hosting(((id (*)(id, SEL, long))objc_msgSend)(subs, s_at, i), depth + 1);
}

static int render_pending;                    // main thread
static double last_walk;                      // main thread

// Back-pressure. A refresh (drain) is followed by a render: the hosting views are laid out in the walk's run-loop
// pass and SwiftUI evaluates the forced bodies in that pass's CoreAnimation commit. When writes keep arriving
// and each render is expensive, refreshes would otherwise follow each other with no idle time in between and
// touches wait. So the render after a refresh is timed, and after an expensive one the next refresh is not
// requested before the render's end plus the render's own duration (at most BP_MAX). Writes that arrive in the
// meantime stay in the pending list in order; nothing is dropped. Renders shorter than BP_MIN (one frame) cause
// no wait: they fit in a frame anyway. Everything here is main-thread state except bp_held.
#define BP_MIN 0.016
#define BP_MAX 0.100
#define BP_CAP 0.350                          // a refresh is never held longer than this, whatever was measured
static int bp_open, bp_wait_walk;             // a render is being timed; a walk it asked for has not run yet
static int bp_walked;                         // a walk has run in the render being timed
static double bp_t0, bp_mark, bp_acc;         // window start; start of the timed stretch of this pass; longest stretch
static double bp_last;                        // when the latest refresh began
static double bp_cost, bp_end;                // duration and end of the last timed render
static uint64_t bp_ticket;                    // the ticket bp_first belongs to
static double bp_first;                       // when that ticket was first held, 0 = not held
static _Atomic uint64_t bp_held;              // ticket waiting for the timer, 0 = none (read by enqueue on any thread)
static CFRunLoopTimerRef bp_timer;
static int in_layout, in_link;                // between a walk and the end of its pass; inside update-link handlers
static unsigned long stat_bp_delayed, stat_bp_delay_ns, stat_renders, stat_render_ns, stat_render_max_ns;
static void attempt_pump(uint64_t ticket, unsigned attempt);
static void bp_arm(double due) {
    double wait = due - now_s();
    CFRunLoopTimerSetNextFireDate(bp_timer, CFAbsoluteTimeGetCurrent() + (wait > 0 ? wait : 0));
}
// After CoreAnimation's commit (order 2000000) of every main run-loop pass.
static void pass_end(CFRunLoopObserverRef observer, CFRunLoopActivity activity, void *unused) {
    in_layout = 0;
    if (!bp_open) { bp_mark = 0; return; }
    double t = now_s();
    if (bp_mark) { if (t - bp_mark > bp_acc) bp_acc = t - bp_mark; bp_mark = 0; }
    if (bp_wait_walk && !bp_walked) return;   // the layout this refresh asked for comes in a later pass
    // The walk of this render has run and its pass is over: the render ends here. When another refresh was
    // delivered after the walk in the same pass (several hot properties: every pass has a walk and a refresh),
    // that refresh asked for a walk of its own; waiting for a pass without one would never end the render.
    // Its render is timed next, starting with what this pass spent from that refresh on.
    int again = bp_wait_walk;
    bp_open = 0; bp_walked = 0; bp_cost = bp_acc; bp_acc = 0; bp_end = t;
    unsigned long ns = (unsigned long)(bp_cost * 1e9);
    stat_renders++; stat_render_ns += ns; if (ns > stat_render_max_ns) stat_render_max_ns = ns;
    if (again) { bp_open = 1; bp_t0 = t; if (bp_last && t > bp_last && t - bp_last < 0.5) bp_acc = t - bp_last; }
    if (bp_held) {
        double due = bp_cost >= BP_MIN ? bp_end + (bp_cost < BP_MAX ? bp_cost : BP_MAX) : t;
        if (bp_first && due > bp_first + BP_CAP) due = bp_first + BP_CAP;
        bp_arm(due);
    }
}
static void bp_install(void) {                // main thread
    if (bp_timer) return;
    // A timer of the main run loop in the common modes: it also fires while a scroll is being tracked.
    bp_timer = CFRunLoopTimerCreateWithHandler(NULL, CFAbsoluteTimeGetCurrent() + 1e9, 1e9, 0, 0, ^(CFRunLoopTimerRef timer) {
        uint64_t ticket = atomic_exchange(&bp_held, 0);
        if (ticket) attempt_pump(ticket, 0);
    });
    CFRunLoopAddTimer(CFRunLoopGetMain(), bp_timer, kCFRunLoopCommonModes);
    CFRunLoopObserverRef o = CFRunLoopObserverCreate(NULL, kCFRunLoopBeforeWaiting | kCFRunLoopExit, true, 2100000, pass_end, NULL);
    CFRunLoopAddObserver(CFRunLoopGetMain(), o, kCFRunLoopCommonModes);
}
// A refresh that began at t was just delivered: time the render it causes. Timed are this pass from the
// refresh on (a body forced for the first time is evaluated inside the refresh) and, when a walk was requested,
// the pass of that walk from the walk on; the longer of the two is the render's cost. What ran in this pass
// before the refresh is not counted.
static void bp_begin(double t) {              // main thread
    bp_install();
    if (!bp_open) { bp_open = 1; bp_walked = 0; bp_acc = 0; bp_t0 = t; }
    if (!bp_mark) bp_mark = t;
    bp_last = t;
    bp_wait_walk = render_pending;
}
// Whether the refresh for this ticket has to wait. 1 = the timer will call attempt_pump(ticket, 0) again.
static int bp_hold(uint64_t ticket) {         // main thread
    if (!use_bp) return 0;
    bp_install();
    double t = now_s(), due;
    if (bp_ticket != ticket) { bp_ticket = ticket; bp_first = 0; }
    // A render that never ended: keep what was measured of it.
    if (bp_open && t - bp_t0 > 0.5) { bp_open = 0; bp_walked = 0; bp_wait_walk = 0; bp_cost = bp_acc; bp_acc = 0; bp_mark = 0; }
    if (bp_cost < BP_MIN) return 0;           // the last render was cheap (or none was timed): never wait
    if (bp_open) due = t + BP_CAP;            // still rendering: pass_end moves the timer to the real time
    else due = bp_end + (bp_cost < BP_MAX ? bp_cost : BP_MAX);
    if (bp_first && due > bp_first + BP_CAP) due = bp_first + BP_CAP;
    if (due <= t + 0.0005) {                  // also the first refresh after an idle period
        if (bp_first) { stat_bp_delay_ns += (unsigned long)((t - bp_first) * 1e9); bp_first = 0; }
        return 0;
    }
    if (!bp_first) { bp_first = t; stat_bp_delayed++; }
    atomic_store(&bp_held, ticket);
    bp_arm(due);
    return 1;
}
void _cc_obs_in_link(int on) { if (pthread_main_np()) in_link = on; }   // the shim's update-link stand-in, around its handlers

static void render_walk(void) {
    render_pending = 0;
    last_walk = now_s();
    bp_install();
    in_layout = 1;
    if (bp_open) { if (!bp_mark) bp_mark = last_walk; bp_wait_walk = 0; bp_walked = 1; }
    uint64_t start = clock_gettime_nsec_np(CLOCK_UPTIME_RAW);
    if (!s_count) {
        s_subviews = sel_registerName("subviews"); s_layout = sel_registerName("setNeedsLayout");
        s_at = sel_registerName("objectAtIndex:"); s_count = sel_registerName("count");
    }
    id app = ((id (*)(id, SEL))objc_msgSend)((id)objc_getClass("UIApplication"), sel_registerName("sharedApplication"));
    id wins = ((id (*)(id, SEL))objc_msgSend)(app, sel_registerName("windows"));
    long cnt = ((long (*)(id, SEL))objc_msgSend)(wins, s_count);
    for (long i = 0; i < cnt; i++)
        walk_hosting(((id (*)(id, SEL, long))objc_msgSend)(wins, s_at, i), 0);
    unsigned long ns = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - start;
    walks++; total_walk_ns += ns; if (ns > max_walk_ns) max_walk_ns = ns;
}
static void request_render(void) {
    if (!use_render || render_pending) return;
    render_pending = 1;
    // At most one walk per frame. The first after an idle period is immediate, a later one is delayed, never dropped.
    double wait = last_walk + 0.016 - now_s();
    if (wait > 0)
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{ render_walk(); });
    else
        dispatch_async(dispatch_get_main_queue(), ^{ render_walk(); });
}

// iOS 16 SwiftUI re-evaluates a view's `body` only when the DynamicBody rule sees its container (the view value)
// or one of its dynamic properties change; a bare AGGraphInvalidateValue runs the rule and stops there. The
// rule reads the container through one Attribute<Container> field. We point that field at an indirect
// attribute of the same value and retarget the indirect (between the real container and a second indirect of
// it) whenever an observed property changes: AttributeGraph then reports the container as changed and the
// body runs, with the view's identity and state untouched.
struct dynrec {
    struct dynrec *next;
    ag_weak owner;
    ag_attr orig, ind, alt;
    int flip;
    ag_weak ind_check, alt_check;   // weak lifetime probes, only populated during simulator tests
};
#define DNB 1024
static struct dynrec *dynb[DNB];
static unsigned long stat_dyn_new, stat_dyn_flip, stat_dyn_log, stat_dyn_once;
static unsigned long stat_dyn_live, stat_dyn_freed, stat_dyn_checked, stat_dyn_orphans;
static void dyn_sweep(void) {
    if (!stat_dyn_live) return;
    for (size_t b = 0; b < DNB; b++) {
        for (struct dynrec **pp = &dynb[b]; *pp;) {
            struct dynrec *r = *pp;
            if (!AG_NIL(ag_weak_get(r->owner))) { pp = &r->next; continue; }
            if (r->ind_check && r->alt_check) {
                stat_dyn_checked++;
                if (!AG_NIL(ag_weak_get(r->ind_check)) || !AG_NIL(ag_weak_get(r->alt_check))) stat_dyn_orphans++;
            }
            *pp = r->next;
            free(r);
            stat_dyn_live--; stat_dyn_freed++;
        }
    }
}
static long (*dyn_off_fn)(const void *);      // cc_dynbody_container_offset(rule metadata), -1 = no known input
static struct dynrec *dyn_get(ag_weak w) {
    size_t b = (size_t)((w * 0x9E3779B97F4A7C15ull) >> 54) % DNB;
    for (struct dynrec *r = dynb[b]; r; r = r->next) if (r->owner == w) return r;
    struct dynrec *r = calloc(1, sizeof *r);
    if (!r) return NULL;
    r->owner = w; r->next = dynb[b]; dynb[b] = r;
    stat_dyn_live++;
    return r;
}
static void force_body(ag_attr a, ag_weak w) {
    // AGGraphGetAttributeInfo expects a direct owner, not an indirect reference.
    if (dyn_mode == 1 && !(a & 3) && ag_get_info && ag_create_indirect && ag_set_indirect && ag_attr_subgraph && ag_sub_current
        && ag_sub_set_current && ag_get_value) {
        if (!dyn_off_fn) dyn_off_fn = (long (*)(const void *))dlsym(RTLD_DEFAULT, "cc_dynbody_container_offset");
        ag_info_t info = ag_get_info(a);
        const void *meta = info.type ? *(const void *const *)info.type : NULL;      // AGAttributeType.selfType
        long off = (meta && dyn_off_fn) ? dyn_off_fn(meta) : -1;
        if (off >= 0 && info.body && ((const void *const *)info.type)[1]) {
            ag_attr *slot = (ag_attr *)((char *)info.body + off);
            if (AG_NIL(*slot) || *slot == a || (*slot & 2)) { ag_invalidate(a); return; }
            struct dynrec *r = dyn_get(w);
            if (!r) { ag_invalidate(a); return; }
            int fresh = 0;
            if (!r->ind || *slot != r->ind) {
                ag_attr c = *slot;
                void *sub = ag_attr_subgraph(a), *prev = ag_sub_current();
                if (!sub) { ag_invalidate(a); return; }
                ag_sub_set_current(sub);
                r->orig = c; r->ind = ag_create_indirect(c); r->alt = ag_create_indirect(c); r->flip = 0;
                ag_sub_set_current(prev);
                if (AG_NIL(r->ind) || AG_NIL(r->alt)) { r->ind = 0; ag_invalidate(a); return; }
                if (sim() && getenv("CC_OBSTEST")) {
                    r->ind_check = ag_make_weak(r->ind);
                    r->alt_check = ag_make_weak(r->alt);
                }
                *slot = r->ind;
                ag_invalidate(a);
                ag_attr outer = watch_attr; int outer_hit = watch_hit;
                watch_attr = a; watch_hit = 0;
                ag_get_value(a, 0, ((const void *const *)info.type)[1]);   // update once: the rule now has r->ind as an input
                int evaluated = watch_hit;
                watch_attr = outer; watch_hit = outer_hit;
                if (ag_weak_get(w) != a) return;                          // may have been removed by the update
                stat_dyn_new++; fresh = 1;
                // That update already evaluated the body with the new value (the body registered a read for
                // this attribute while it ran): retargeting and invalidating again would only run it a second
                // time. When no read was seen, go on as for an attribute that is already set up.
                if (evaluated && use_once) {
                    stat_dyn_once++;
                    if (stat_dyn_log++ < 12 && getenv("SIMULATOR_DEVICE_NAME"))
                        fprintf(stderr, "[GPTCompat16][obs] force body attr=%u off=%ld container=%u ind=%u alt=%u flip=%d fresh=1 once=1\n",
                                a, off, r->orig, r->ind, r->alt, r->flip);
                    return;
                }
            }
            r->flip ^= 1;
            ag_set_indirect(r->ind, r->flip ? r->alt : r->orig);
            stat_dyn_flip++;
            if (stat_dyn_log++ < 12 && getenv("SIMULATOR_DEVICE_NAME"))
                fprintf(stderr, "[GPTCompat16][obs] force body attr=%u off=%ld container=%u ind=%u alt=%u flip=%d fresh=%d\n",
                        a, off, r->orig, r->ind, r->alt, r->flip, fresh);
        }
    }
    ag_invalidate(a);
}

static void invalidate_list(struct ent *list) {
    // A single view may read several keys that are then changed in the
    // same run loop. Retargeting twice before body runs can undo the first
    // flip. Combine duplicate targets, preserving the full weak identity.
    ag_weak local[32] = {0}, *seen = local;
    size_t n = 0, size = 32;
    for (struct ent *e = list; e; e = e->next) n++;
    while (size / 2 < n) size *= 2;
    if (size > 32 && !(seen = calloc(size, sizeof *seen))) size = 0;
    for (struct ent *e = list, *n; e; e = n) {
        n = e->next;
        if (e->kind == OBS_WINDOW) {
            static void (*refresh)(uint32_t);
            if (!refresh) refresh = (void (*)(uint32_t))dlsym(RTLD_DEFAULT, "cc_lazy_refresh");
            if (refresh) refresh((uint32_t)e->w);
            free(e); continue;
        }
        if (e->kind == OBS_ROOT) {
            log_kp("root-mutated", e->ctx, e->kp);
            rebuild_windows();
            free(e); continue;
        }
        if (size) {
            size_t i = (size_t)((e->w * 0x9E3779B97F4A7C15ull) >> 16) & (size - 1);
            while (seen[i] && seen[i] != e->w) i = (i + 1) & (size - 1);
            if (seen[i]) { free(e); continue; }
            seen[i] = e->w;
        }
        ag_attr a = ag_weak_get(e->w);
        if (!AG_NIL(a)) { force_body(a, e->w); stat_inval++; }
        free(e);
    }
    if (seen != local) free(seen);
    request_render();
}

// Delivery. AttributeGraph is not thread safe; SwiftUI serialises every access with its own (private) update
// lock, also against its render thread. So the attributes to refresh are queued and handled where SwiftUI itself
// would do it: in an action it runs on the main thread with that lock held. The shim's pump (cc_obs_pump, a tiny
// view observing a counter) calls _cc_obs_drain from such an action. When
// unavailable keep the batch queued and request another action.
static struct ent *pend_head;                 // under reg_lock
static uint64_t drain_id, next_id;           // under reg_lock; 0 = idle
static unsigned long stat_drain_pump, stat_drain_direct;
static unsigned long stat_retries, stat_self, stat_window;
static int pump_stuck;                        // main thread: batches in a row that no SwiftUI action took (0..3)
// Window-content and root entries only call back into the shim (a published counter, a root view assignment):
// no graph storage is touched, so they need no SwiftUI action and are handed over at once. Waiting for the
// pump here delayed the first screen after launch, because the pump view itself is part of that content.
static void deliver_plain(void) {            // main thread
    struct ent *take = NULL, **tail = &take;
    os_unfair_lock_lock(&reg_lock);
    for (struct ent **pp = &pend_head, *e; (e = *pp); ) {
        if (e->kind == OBS_ATTRIBUTE) { pp = &e->next; continue; }
        *pp = e->next; e->next = NULL; *tail = e; tail = &e->next;
    }
    if (!pend_head) drain_id = 0;
    os_unfair_lock_unlock(&reg_lock);
    if (take) { stat_window++; invalidate_list(take); }
}
static void drain(uint64_t ticket) {         // main thread
    os_unfair_lock_lock(&reg_lock);
    if (ticket && drain_id != ticket) { os_unfair_lock_unlock(&reg_lock); return; }
    struct ent *list = pend_head; pend_head = NULL; drain_id = 0;
    os_unfair_lock_unlock(&reg_lock);
    if (list) {
        if (ticket) { stat_drain_direct++; if (pump_stuck < 3) pump_stuck++; } else { stat_drain_pump++; pump_stuck = 0; }
        static double next_sweep;
        double t = now_s();
        if (t >= next_sweep) {
            dyn_sweep();
            if (nentries > sweep_at) sweep_dead();
            next_sweep = t + 1;
        }
        invalidate_list(list);
        bp_begin(t);
    }
}
void _cc_obs_drain(void) { drain(0); }
static void attempt_pump(uint64_t ticket, unsigned attempt) {
    static int (*pump)(void);
    os_unfair_lock_lock(&reg_lock);
    int current = drain_id == ticket;
    os_unfair_lock_unlock(&reg_lock);
    if (!current) return;
    if (!use_pump) { drain(ticket); return; } // explicit compatibility switch only
    if (!attempt) {
        deliver_plain();
        os_unfair_lock_lock(&reg_lock);
        current = drain_id == ticket;
        os_unfair_lock_unlock(&reg_lock);
        if (!current) return;
        // After an expensive render the request to SwiftUI waits; the ticket stays the current one, so
        // later writes join its batch. The timer comes back here with the same ticket and attempt 0.
        // A window or root entry queued while the timer had taken the held ticket and this call had not
        // stored it again saw no hold and did not ask for its own delivery: hand it over now.
        if (bp_hold(ticket)) { deliver_plain(); return; }
    }
    // Last resort. Six tries (about 0.9 s) and no SwiftUI action has taken the batch: the pump is not being
    // run (app in the background, or the pump view does not work on this OS). A screen that stops updating is
    // worse than the unlocked delivery this path avoids, so hand the batch over directly. After three such
    // batches in a row wait only one period (150 ms) until a SwiftUI action takes a batch again.
    if (attempt >= (pump_stuck >= 3 ? 1u : 6u)) {
        static double last_note;
        double t = now_s();
        obs_log_fn log = t - last_note > 60 ? obs_log() : NULL;
        if (log) { last_note = t; log("obs: no SwiftUI action took a refresh after %u tries; delivered directly (in a row: %d)", attempt, pump_stuck + 1); }
        drain(ticket);
        return;
    }
    if (attempt) stat_retries++;
    if (!pump) pump = (int (*)(void))dlsym(RTLD_DEFAULT, "cc_obs_pump");
    if (pump) pump();
    // Retry only the original ticket. Never touch graph storage here.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 150 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        attempt_pump(ticket, attempt + 1);
    });
}
static void request_drain(uint64_t ticket) {
    dispatch_async(dispatch_get_main_queue(), ^{ attempt_pump(ticket, 0); });
}
static void enqueue(struct ent *list) {       // any thread; takes ownership of the list
    int plain = list->kind != OBS_ATTRIBUTE;
    struct ent *last = list;
    while (last->next) { last = last->next; plain |= last->kind != OBS_ATTRIBUTE; }
    os_unfair_lock_lock(&reg_lock);
    last->next = pend_head; pend_head = list;
    uint64_t ticket = 0;
    if (!drain_id) ticket = drain_id = ++next_id;
    os_unfair_lock_unlock(&reg_lock);
    if (ticket) request_drain(ticket);
    // Window and root entries are never held back by back-pressure.
    else if (plain && atomic_load(&bp_held)) dispatch_async(dispatch_get_main_queue(), ^{ deliver_plain(); });
}

// Which properties are written most, for the periodic device log line. Keyed by the key path's hash (one
// property of one type, whatever the instance); counts are per reporting interval. Own lock, never held
// together with reg_lock and never across a call out of this file.
#define TOPN 64
struct top { intptr_t kp; unsigned long count; char *name; unsigned char used, asked; };
static struct top topt[TOPN];
static os_unfair_lock top_lock = OS_UNFAIR_LOCK_INIT;
static int top_asked;                         // names asked for in this interval
static unsigned long top_other;               // writes that found no free slot
static struct top *top_find(intptr_t kp, int insert) {      // under top_lock
    size_t h = (size_t)(((uint64_t)kp * 0x9E3779B97F4A7C15ull) >> 58);
    struct top *empty = NULL;
    for (int i = 0; i < 8; i++) {
        struct top *c = &topt[(h + i) % TOPN];
        if (c->used) { if (c->kp == kp) return c; }
        else if (!empty) empty = c;
    }
    if (insert && empty) *empty = (struct top){.kp = kp, .used = 1};
    return insert ? empty : NULL;
}
// 1 = the caller should report this property's name (_cc_obs_name_kp): at most four per interval, and only
// for a property written often.
static int top_note(intptr_t kp) {            // any thread
    int want = 0;
    os_unfair_lock_lock(&top_lock);
    struct top *s = top_find(kp, 1);
    if (!s) top_other++;
    else if (++s->count >= 16 && kp && !s->name && !s->asked && top_asked < 4) { s->asked = 1; top_asked++; want = 1; }
    os_unfair_lock_unlock(&top_lock);
    return want;
}
void _cc_obs_name_kp(intptr_t kp, const char *name) {       // any thread; type and property names only
    if (!name) return;
    char *copy = strndup(name, 72);
    for (char *c = copy; c && *c; c++) if (*c == ' ') *c = '_';   // the log line separates entries with spaces
    os_unfair_lock_lock(&top_lock);
    struct top *s = top_find(kp, 0);
    if (s && !s->name) { s->name = copy; copy = NULL; }
    os_unfair_lock_unlock(&top_lock);
    free(copy);
}
// "name:count name:count ..." for the five most written properties of the interval, then starts a new interval.
static void top_report(char *out, int size) {
    struct top *best[5] = {0};
    int k = 0;
    os_unfair_lock_lock(&top_lock);
    for (int i = 0; i < TOPN; i++) {
        struct top *c = &topt[i];
        if (!c->used || !c->count) continue;
        int j = 0;
        while (j < 5 && best[j] && best[j]->count >= c->count) j++;
        if (j == 5) continue;
        for (int m = 4; m > j; m--) best[m] = best[m - 1];
        best[j] = c;
    }
    if (out && size > 0) {
        out[0] = 0;
        for (int j = 0; j < 5 && best[j] && k < size - 1; j++) {
            if (best[j]->name) k += snprintf(out + k, size - k, "%s%s:%lu", k ? " " : "", best[j]->name, best[j]->count);
            else if (!best[j]->kp) k += snprintf(out + k, size - k, "%sLazyState:%lu", k ? " " : "", best[j]->count);
            else k += snprintf(out + k, size - k, "%skp%lx:%lu", k ? " " : "", (unsigned long)best[j]->kp, best[j]->count);
        }
        if (top_other && k < size - 1) snprintf(out + k, size - k, "%sother:%lu", k ? " " : "", top_other);
    }
    for (int i = 0; i < TOPN; i++) {
        struct top *c = &topt[i];
        if (!c->used) continue;
        if (!c->count) { free(c->name); *c = (struct top){0}; }     // not written in this interval: free the slot
        else { c->count = 0; c->asked = 0; }
    }
    top_asked = 0; top_other = 0;
    os_unfair_lock_unlock(&top_lock);
}
// Writes that reached a reader (hit), and where they came from. Any thread.
static _Atomic unsigned long stat_mut, stat_mut_hit, stat_mut_main, stat_mut_body, stat_mut_layout, stat_mut_link;

// Only inspect key path names for this one model on the main thread. The shim
// is optional, as for the other reporters. No model, key path or value escapes.
static unsigned focus_reports;
int _cc_obs_focus_subject(Class cls) {
    if (!pthread_main_np() || focus_reports >= 40) return 0;
    const char *name = class_getName(cls);
#if TARGET_OS_SIMULATOR
    if (strstr(name, "CFModel")) return 1;  // codexfocus fixture
#endif
    return strstr(name, "CodexHomeComposerViewModel") != NULL;
}
void _cc_obs_focus_write(int named, int hit) {
    static void (*report)(int, int);
    if (focus_reports++ == 0) report = dlsym(RTLD_DEFAULT, "gptc_focus_write");
    if (report) report(named, hit);
}

int _cc_obs_mutated(uintptr_t ctx, intptr_t kp) {   // bit 0: request name (top_note), bit 1: enqueued readers
    size_t b = bidx2(ctx, kp);
    struct ent *hit = NULL;
    const int on_main = pthread_main_np();
    ag_attr evaluating = on_main && ag_state > 0 ? cc_current(NULL) : 0;
    os_unfair_lock_lock(&reg_lock);
    for (struct ent **pp = &buckets[b]; *pp;) {
        struct ent *e = *pp;
        if (e->ctx == ctx && e->kp == kp) {
            if (!AG_NIL(evaluating) && e->kind == OBS_ATTRIBUTE && ag_weak_get(e->w) == evaluating) {
                // Retain this subscription for the next external write. Other
                // views that read the same model still get this mutation.
                stat_self++;
                pp = &e->next;
                continue;
            }
            if (e->kind == OBS_ROOT) {
                has_roots = 1;
                if (!root_rebuild_allowed(loopt, ctx, kp, now_s())) {
                    pp = &e->next;
                    continue;
                }
            }
            *pp = e->next; unlink_peer(e); e->next = hit; hit = e; nentries--;
        }
        else pp = &e->next;
    }
    os_unfair_lock_unlock(&reg_lock);
    stat_mut++;
    if (!hit) return 0;
    stat_mut_hit++;
    if (on_main) {
        stat_mut_main++;
        if (!AG_NIL(evaluating)) stat_mut_body++;
        if (in_layout) stat_mut_layout++;
        if (in_link) stat_mut_link++;
    }
    int want = top_note(kp);
    enqueue(hit);
    return want | 2;
}

// A LazyState location can be shared by several child bodies. The Swift
// box itself provides a unique context for its lifetime. Register exactly
// the current weak graph owner when read. A button action or a binding
// write outside a graph must never fall back to a whole-window rebuild.
void _cc_obs_lazy_event(uintptr_t box, int event) {
    if (!box) return;
    switch (event) {
    case 0: // read
        if (pthread_main_np() && !lazy_token && !root_read && ag_resolve())
            _cc_obs_access(box, 0);
        break;
    case 1: // write
        if (nentries) _cc_obs_mutated(box, 0);
        break;
    case 2: // deinit
        _cc_obs_forget(box);
        break;
    }
}

void _cc_obs_stats(unsigned long *acc, unsigned long *inv, long *live) {
    *acc = stat_access; *inv = stat_inval; *live = nentries;
}

// Retained for compatibility with callers of the original weak-attribute helpers.
uint64_t _cc_obs_current_weak(void) {
    if (!pthread_main_np() || !ag_resolve()) return 0;
    ag_attr a = cc_current(NULL);
    return AG_NIL(a) ? 0 : ag_make_weak(a);
}
void _cc_obs_invalidate_weak(uint64_t w) {
    if (!w) return;
    struct ent *e = malloc(sizeof *e);
    if (!e) return;
    *e = (struct ent){0, 0, w, NULL, OBS_ATTRIBUTE};
    enqueue(e);
}

// Only main-queue callbacks read the graph counters. No object or key names.
void _cc_obs_report(int background) {
    if (!pthread_main_np()) return;
    // A cold simulator may spend seconds walking the system export tries.
    // Reporting an idle process must not make UIKit initialize the bridge.
    // Real readers can already initialize it from any thread via ag_resolve.
    if (!ag_state) {
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            ag_resolve();
            dispatch_async(dispatch_get_main_queue(), ^{ _cc_obs_report(background); });
        });
        return;
    }
    obs_log_fn log = report_log;
    // Registry size: live entries, the longest bucket chain and the buckets in use.
    long longest = 0, used = 0;
    os_unfair_lock_lock(&reg_lock);
    for (size_t b = 0; b < NB; b++) {
        long n = 0;
        for (struct ent *e = buckets[b]; e; e = e->next) n++;
        if (n) used++;
        if (n > longest) longest = n;
    }
    os_unfair_lock_unlock(&reg_lock);
    if (log) log("obs stats %s unmask=%lu unmask_fail=%lu root=%lu suppressed=%lu trailing=%lu self=%lu "
                 "dyn_new=%lu dyn_flip=%lu plain=%lu drain_pump=%lu drain_direct=%lu retries=%lu "
                 "worker=%lu graph=%lu registered=%lu window=%lu live=%ld chain=%ld buckets=%ld calls=%lu",
                 background ? "background" : "launch", stat_unmask, stat_unmask_fail, stat_root,
                 (unsigned long)stat_root_suppressed, stat_trailing, stat_self, stat_dyn_new, stat_dyn_flip,
                 stat_inval >= stat_dyn_flip ? stat_inval - stat_dyn_flip : 0,
                 stat_drain_pump, stat_drain_direct, stat_retries, worker_reads, worker_owners, worker_registered, stat_window,
                 (long)nentries, longest, used, (unsigned long)stat_calls);
}

// Cumulative counters for the periodic device log line (8 slots). Main thread.
void _cc_obs_perf(unsigned long *out) {
    if (!out || !pthread_main_np()) return;
    out[0] = stat_unmask; out[1] = stat_drain_pump; out[2] = stat_dyn_flip; out[3] = walks;
    out[4] = total_walk_ns; out[5] = max_walk_ns; out[6] = walk_views; out[7] = walk_hosts;
}

// More counters for the same log line family. The caller says how many slots its buffer has and gets the
// number filled, so a shim and a library from different builds cannot overrun each other. All values are
// cumulative except [13] (longest render since the previous call). top (may be NULL) receives the most
// written properties since the previous call. Main thread.
//  0 writes  1 writes that reached a reader  2 of those: on the main thread  3 inside a view body
//  4 between a hosting-view walk and the end of its pass  5 inside update-link handlers
//  6 writes by the evaluating body itself  7 first forces  8 first forces that needed no second evaluation
//  9 refreshes held back  10 time held, ns  11 renders timed  12 their time, ns  13 the longest, ns
//  14 back-pressure enabled  15 refreshes delivered without a SwiftUI action
int _cc_obs_perf2(unsigned long *out, int count, char *top, int top_size) {
    if (!out || count <= 0 || !pthread_main_np()) return 0;
    unsigned long v[16] = {
        stat_mut, stat_mut_hit, stat_mut_main, stat_mut_body, stat_mut_layout, stat_mut_link,
        stat_self, stat_dyn_new, stat_dyn_once, stat_bp_delayed, stat_bp_delay_ns,
        stat_renders, stat_render_ns, stat_render_max_ns, (unsigned long)use_bp, stat_drain_direct };
    int n = count < 16 ? count : 16;
    memcpy(out, v, (size_t)n * sizeof *v);
    stat_render_max_ns = 0;
    if (top) top_report(top, top_size);
    return n;
}

#if TARGET_OS_SIMULATOR
// Back-pressure state for the simulator self-test: refreshes held, time held (ns), renders timed, the last
// render's cost (ns), whether back-pressure is enabled, first forces, first forces evaluated once.
void _cc_obs_test_pressure(unsigned long *out) {
    if (!out || !pthread_main_np()) return;
    out[0] = stat_bp_delayed; out[1] = stat_bp_delay_ns; out[2] = stat_renders;
    out[3] = (unsigned long)(bp_cost * 1e9); out[4] = (unsigned long)use_bp;
    out[5] = stat_dyn_new; out[6] = stat_dyn_once;
}
#endif

#if TARGET_OS_SIMULATOR
// For the simulator self-test codexfocus: whether a refresh is being held right now, and the two switches.
void _cc_obs_test_focus(unsigned long *out) {
    if (!out) return;
    out[0] = atomic_load(&bp_held) != 0; out[1] = (unsigned long)use_bp; out[2] = (unsigned long)use_once;
}
#endif

void _cc_obs_log_stats(void) {
    fprintf(stderr, "[GPTCompat16][obs] calls=%lu unmasked=%lu unmask_fail=%lu no_update=%lu root=%lu live=%ld sweeps=%lu swept=%lu "
            "dyn_new=%lu dyn_flip=%lu drain_pump=%lu drain_direct=%lu dyn_live=%lu dyn_freed=%lu checked=%lu orphan=%lu suppressed=%lu\n", stat_calls, stat_unmask, stat_unmask_fail, stat_noupdate,
            stat_root, (long)nentries, stat_sweeps, stat_swept, stat_dyn_new, stat_dyn_flip, stat_drain_pump, stat_drain_direct,
            stat_dyn_live, stat_dyn_freed, stat_dyn_checked, stat_dyn_orphans, stat_root_suppressed);
}


#if TARGET_OS_SIMULATOR
// Issue an actual mutation against a synthetic ROOT subscription. The Swift
// fixture measures visible rebuild generations, not private timer state.
void _cc_obs_test_root(int op) {
    static char slots[2];
    if (!pthread_main_np() || !sim() || !ag_resolve()) return;
    if (op < 0) {
        _cc_obs_forget((uintptr_t)&slots[0]);
        if (op != -2) _cc_obs_forget((uintptr_t)&slots[1]);
        return;
    }
    uintptr_t ctx = (uintptr_t)&slots[op & 1];
    root_read = 1;
    _cc_obs_access(ctx, 7);
    _cc_obs_mutated(ctx, 7);
}
#endif

#if TARGET_OS_SIMULATOR
// Whether a delayed whole-window rebuild is waiting.
int _cc_obs_test_trailing(void) {
    os_unfair_lock_lock(&reg_lock);
    int armed = trailing_due != 0;
    os_unfair_lock_unlock(&reg_lock);
    return armed;
}
#endif

#if TARGET_OS_SIMULATOR
// Called by the simulator after the test window was removed. No pointer
// leaves this library and no graph is kept alive by a test probe.
void _cc_obs_test_stats(unsigned long *values, int sweep) {
    if (!values || !pthread_main_np() || !sim()) return;
    if (sweep) dyn_sweep();
    values[0] = stat_drain_pump;
    values[1] = stat_drain_direct;
    values[2] = stat_dyn_checked;
    values[3] = stat_dyn_orphans;
    values[4] = stat_root;
    values[5] = stat_dyn_flip;
    _cc_obs_log_stats();
}

const void *_cc_obs_test_rule(void) {
    if (!pthread_main_np() || !sim() || !ag_resolve() || !ag_get_info) return NULL;
    ag_attr attr = cc_current(NULL);
    if (AG_NIL(attr) || (attr & 1)) return NULL;
    ag_info_t info = ag_get_info(attr);
    return info.type ? *(const void *const *)info.type : NULL;
}

// Exercise duplicate reads against a real current graph attribute, but
// isolate the count from any unrelated writes to other models on screen.
static int test_lazy_entries(uintptr_t ctx) {
    int count = 0;
    os_unfair_lock_lock(&reg_lock);
    for (struct ent *e = buckets[bidx2(ctx, 0)]; e; e = e->next) {   // the LazyState path reads with key path 0
        if (e->ctx == ctx) count++;
    }
    os_unfair_lock_unlock(&reg_lock);
    return count;
}
int _cc_obs_test_lazy_entries(void) {
    if (!pthread_main_np() || !sim() || !ag_resolve() || AG_NIL(cc_current(NULL))) return -1;
    static char test_context;
    uintptr_t ctx = (uintptr_t)&test_context;
    for (int i = 0; i < 128; i++) _cc_obs_lazy_event(ctx, 0);
    int count = test_lazy_entries(ctx);
    _cc_obs_lazy_event(ctx, 2);
    return test_lazy_entries(ctx) == 0 ? count : -2;
}

int _cc_obs_test_throttle(void) {
    if (!pthread_main_np() || !sim()) return 0;
    struct throttle temp[LOOPN] = {0};
    return root_rebuild_allowed(temp, 1, 7, 1.0) &&
           root_rebuild_allowed(temp, 1, 7, 1.1) &&
          !root_rebuild_allowed(temp, 1, 7, 1.2) &&
           root_rebuild_allowed(temp, 2, 7, 1.3) &&
           root_rebuild_allowed(temp, 1, 8, 1.3) &&
          !root_rebuild_allowed(temp, 1, 7, 4.1) &&
           root_rebuild_allowed(temp, 1, 7, 4.3);
}
#endif
