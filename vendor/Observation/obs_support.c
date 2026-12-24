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
static const void *(*ag_clear_update)(void);  // AGGraphClearUpdate: returns the thread's update pointer, tags a live one "cleared"
static void (*ag_set_update)(const void *);   // AGGraphSetUpdate
static int ag_state;                          // 0 unresolved, 1 ok, -1 unavailable

static int ag_resolve(void) {
    if (ag_state) return ag_state > 0;
    ag_current = (ag_attr (*)(void))dlsym(RTLD_DEFAULT, "AGGraphGetCurrentAttribute");
    ag_make_weak = (ag_weak (*)(ag_attr))dlsym(RTLD_DEFAULT, "AGCreateWeakAttribute");
    ag_weak_get = (ag_attr (*)(ag_weak))dlsym(RTLD_DEFAULT, "AGWeakAttributeGetAttribute");
    ag_invalidate = (void (*)(ag_attr))dlsym(RTLD_DEFAULT, "AGGraphInvalidateValue");
    ag_clear_update = (const void *(*)(void))dlsym(RTLD_DEFAULT, "AGGraphClearUpdate");
    ag_set_update = (void (*)(const void *))dlsym(RTLD_DEFAULT, "AGGraphSetUpdate");
    if (getenv("CC_OBS_UNMASK") && !atoi(getenv("CC_OBS_UNMASK"))) ag_clear_update = NULL;   // kill switch
    ag_state = (ag_current && ag_make_weak && ag_weak_get && ag_invalidate) ? 1 : -1;
    return ag_state > 0;
}

#define AG_NIL(a) ((a) == 0 || (a) == 2)

// The attribute being updated on this thread. SwiftUI calls a view's `body` inside Graph.withoutUpdate
// (AGGraphClearUpdate ... AGGraphSetUpdate): the thread's update pointer is then only TAGGED as cleared
// (low bit) and AGGraphGetCurrentAttribute answers nil, although the frame stack is intact. Untag it for the
// query and put the pointer back exactly as it was: a read inside `body` then maps to that body's own
// attribute, which is what iOS 17 SwiftUI records for Observation.
// *in_update: 1 = an update is in progress on this thread, 0 = none, -1 = unknown (symbols missing).
static unsigned long stat_unmask, stat_unmask_fail, stat_noupdate;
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

struct ent { uintptr_t ctx; intptr_t kp; ag_weak w; struct ent *next; };
#define NB 4096
static struct ent *buckets[NB];
static _Atomic long nentries;                 // read without the lock by _cc_obs_has_any (any thread)
static os_unfair_lock reg_lock = OS_UNFAIR_LOCK_INIT;
static unsigned long stat_access, stat_inval;

static inline size_t bidx(uintptr_t c, intptr_t k) { return (size_t)((c >> 4) * 31u + (uintptr_t)k) % NB; }

// 1 if the caller should report this access (main thread, inside an AttributeGraph rule evaluation)
static unsigned long stat_calls, stat_main, stat_nil;
// WindowGroup lazy content (GPTCompat16 shim): reads while a token is active are recorded against the token,
// a later change calls back into the shim (cc_lazy_refresh) to re-evaluate the content.
static _Thread_local uint32_t lazy_token;
#define LAZY_TAG (1ull << 63)
// Reads inside an AttributeGraph update whose current attribute is nil (iOS 16 evaluates some bodies that
// way) cannot be tied to an attribute: they are recorded as ROOT dependencies and a change rebuilds the
// window content (cc_root_rebuild in the shim). Coarse, but correct.
#define ROOT_TAG (1ull << 62)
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
int _cc_obs_active(void) {
    stat_calls++;
    if (!pthread_main_np()) return 0;
    stat_main++;
    if (!ag_resolve()) return 0;
    if (lazy_token) return 1;
    int in_update = 0;
    ag_attr a = cc_current(&in_update);
    if (stat_calls % 250 == 0 && getenv("SIMULATOR_DEVICE_NAME"))
        fprintf(stderr, "[GPTCompat16][obs] calls=%lu unmasked=%lu unmask_fail=%lu no_update=%lu root=%lu\n",
                stat_calls, stat_unmask, stat_unmask_fail, stat_noupdate, stat_root);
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
// Loop breaker for ROOT dependencies. A key path that keeps triggering root rebuilds (3 within 3 s) is
// read+written by code that runs again after each rebuild (task/onAppear actions, which iOS 17 does not
// track either): it is dropped from ROOT tracking for good.
#define LOOPN 64
static struct { intptr_t kp; int n; double t0; int banned; } loopt[LOOPN];
static int nloop;
static double now_s(void) { return (double)clock_gettime_nsec_np(CLOCK_MONOTONIC) / 1e9; }
static int root_banned(intptr_t kp) {
    for (int i = 0; i < nloop; i++) if (loopt[i].kp == kp) return loopt[i].banned;
    return 0;
}
static int root_rebuild_allowed(intptr_t kp) {
    int i = 0;
    for (; i < nloop; i++) if (loopt[i].kp == kp) break;
    if (i == nloop) { if (nloop == LOOPN) return 1; loopt[nloop++].kp = kp; loopt[i].n = 0; loopt[i].t0 = 0; }
    if (loopt[i].banned) return 0;
    double t = now_s();
    if (t - loopt[i].t0 > 3.0) { loopt[i].t0 = t; loopt[i].n = 0; }
    if (++loopt[i].n >= 3) {
        loopt[i].banned = 1;
        if (sim()) fprintf(stderr, "[GPTCompat16][kp] root loop -> ban kp=%lx\n", (unsigned long)kp);
        return 0;
    }
    return 1;
}

static void sweep_dead(void);
void _cc_obs_access(uintptr_t ctx, intptr_t kp) {
    ag_weak w;
    if (lazy_token) w = LAZY_TAG | lazy_token;
    else if (root_read) { root_read = 0; if (root_banned(kp)) return; w = ROOT_TAG; }
    else {
        ag_attr a = cc_current(NULL);
        if (AG_NIL(a)) return;
        w = ag_make_weak(a);
    }
    size_t b = bidx(ctx, kp);
    os_unfair_lock_lock(&reg_lock);
    for (struct ent *e = buckets[b]; e; e = e->next)
        if (e->ctx == ctx && e->kp == kp && e->w == w) { os_unfair_lock_unlock(&reg_lock); return; }
    struct ent *e = malloc(sizeof *e);
    *e = (struct ent){ctx, kp, w, buckets[b]};
    buckets[b] = e; long live = ++nentries; stat_access++;
    os_unfair_lock_unlock(&reg_lock);
    if (live > sweep_at) sweep_dead();
    if (w == ROOT_TAG) log_kp("root-read", ctx, kp);
}

int _cc_obs_has_any(void) { return nentries > 0; }

// An entry lives until its property changes. Views that went away (scrolled-off rows, closed sheets) leave
// entries whose weak attribute is dead, for properties that may never change again: sweep them out when the
// table has doubled since the last sweep. Main thread only (asks AttributeGraph about each attribute).
static long sweep_at = 8192;
static unsigned long stat_sweeps, stat_swept;
static void sweep_dead(void) {
    struct ent *dead = NULL; long kept = 0;
    os_unfair_lock_lock(&reg_lock);
    for (size_t b = 0; b < NB; b++)
        for (struct ent **pp = &buckets[b]; *pp;) {
            struct ent *e = *pp;
            if (!(e->w & (LAZY_TAG | ROOT_TAG)) && AG_NIL(ag_weak_get(e->w))) { *pp = e->next; e->next = dead; dead = e; nentries--; }
            else { pp = &e->next; kept++; }
        }
    os_unfair_lock_unlock(&reg_lock);
    for (struct ent *n; dead; dead = n) { n = dead->next; free(dead); stat_swept++; }
    stat_sweeps++;
    sweep_at = kept * 2 > 8192 ? kept * 2 : 8192;
}

static void walk_hosting(id v, SEL sub, SEL lay, int depth) {
    if (!v || depth > 64) return;
    const char *n = class_getName(object_getClass(v));
    if (strstr(n, "_UIHostingView")) ((void (*)(id, SEL))objc_msgSend)(v, lay);
    id subs = ((id (*)(id, SEL))objc_msgSend)(v, sub);
    long cnt = ((long (*)(id, SEL))objc_msgSend)(subs, sel_registerName("count"));
    for (long i = 0; i < cnt; i++)
        walk_hosting(((id (*)(id, SEL, long))objc_msgSend)(subs, sel_registerName("objectAtIndex:"), i), sub, lay, depth + 1);
}

static int render_pending;
static void request_render(void) {
    if (render_pending) return;
    render_pending = 1;
    dispatch_async(dispatch_get_main_queue(), ^{
        render_pending = 0;
        id app = ((id (*)(id, SEL))objc_msgSend)((id)objc_getClass("UIApplication"), sel_registerName("sharedApplication"));
        id wins = ((id (*)(id, SEL))objc_msgSend)(app, sel_registerName("windows"));
        long cnt = ((long (*)(id, SEL))objc_msgSend)(wins, sel_registerName("count"));
        for (long i = 0; i < cnt; i++)
            walk_hosting(((id (*)(id, SEL, long))objc_msgSend)(wins, sel_registerName("objectAtIndex:"), i),
                         sel_registerName("subviews"), sel_registerName("setNeedsLayout"), 0);
    });
}

static void invalidate_list(struct ent *list) {
    for (struct ent *e = list, *n; e; e = n) {
        n = e->next;
        if (e->w & LAZY_TAG) {
            static void (*refresh)(uint32_t);
            if (!refresh) refresh = (void (*)(uint32_t))dlsym(RTLD_DEFAULT, "cc_lazy_refresh");
            if (refresh) refresh((uint32_t)e->w);
            free(e); continue;
        }
        if (e->w == ROOT_TAG) {
            log_kp("root-mutated", e->ctx, e->kp);
            static void (*rebuild)(void);
            if (!rebuild) rebuild = (void (*)(void))dlsym(RTLD_DEFAULT, "cc_root_rebuild");
            if (rebuild && root_rebuild_allowed(e->kp)) rebuild();
            free(e); continue;
        }
        ag_attr a = ag_weak_get(e->w);
        if (!AG_NIL(a)) { ag_invalidate(a); stat_inval++; }
        free(e);
    }
    request_render();
}

void _cc_obs_mutated(uintptr_t ctx, intptr_t kp) {
    size_t b = bidx(ctx, kp);
    struct ent *hit = NULL;
    os_unfair_lock_lock(&reg_lock);
    for (struct ent **pp = &buckets[b]; *pp;) {
        struct ent *e = *pp;
        if (e->ctx == ctx && e->kp == kp) { *pp = e->next; e->next = hit; hit = e; nentries--; }
        else pp = &e->next;
    }
    os_unfair_lock_unlock(&reg_lock);
    if (!hit) return;
    if (pthread_main_np()) invalidate_list(hit);
    else dispatch_async(dispatch_get_main_queue(), ^{ invalidate_list(hit); });
}

void _cc_obs_stats(unsigned long *acc, unsigned long *inv, long *live) {
    *acc = stat_access; *inv = stat_inval; *live = nentries;
}

// for GPTCompat16's LazyState stand-in: identify the attribute being updated, invalidate it later
uint64_t _cc_obs_current_weak(void) {
    if (!ag_resolve()) return 0;
    ag_attr a = cc_current(NULL);
    return AG_NIL(a) ? 0 : ag_make_weak(a);
}
void _cc_obs_invalidate_weak(uint64_t w) {
    if (!w || !ag_resolve()) return;
    struct ent *e = malloc(sizeof *e);
    *e = (struct ent){0, 0, w, NULL};
    if (pthread_main_np()) invalidate_list(e);
    else dispatch_async(dispatch_get_main_queue(), ^{ invalidate_list(e); });
}
