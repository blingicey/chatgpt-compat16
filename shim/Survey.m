// Type-universe survey (iOS Simulator only; nothing of this file is compiled into the device build).
//
// CC_SURVEY=1 in the environment of the simulator process: instead of starting the app, exercise every
// type-level dependency of the app's images against the iOS 16 runtime + this shim and record what fails.
//   S1  every ObjC class of __objc_classlist: realize it (objc_getClass by name, no +initialize)
//   S2  every non-generic nominal type of __swift5_types(2): call its metadata accessor (request 0)
//   S3  every conformance record of __swift5_proto with a non-generic type: swift_conformsToProtocol, then
//       every associated type (swift_getAssociatedTypeWitness) and associated conformance
//       (swift_getAssociatedConformanceWitness) of the protocol
//   S4  every "instantiate concrete type from mangled name" reference: the V1 cache cells in writable data
//       ({rel32 name, -length}) and the V2 records in __TEXT,__const ({rel32 name, +length}), resolved through
//       the entry the app calls (swift_getTypeByMangledNameInContext2 -> shim/mangled.c wrapper); nothing is
//       written back
//   S5  every stored field / enum payload type name of the reflection metadata of the non-generic nominal types
//       (what Mirror and SwiftUI's field walk resolve), in the context of the type
//   S0  dlopen of the bundle's Mach-Os that are not loaded at launch (their S1..S5 follow)
// It starts from +load of this image, i.e. before the initializers of the shim and of the patched app images;
// the shim's own initializers are then run by hand (except the simulator UI driver of CompatObjC.m).
// Each failure is isolated by relaunch. iOS disallows fork, and Swift runtime locks must never be inherited.
// Output (CC_SURVEY_DIR, default $HOME/tmp/cc_out): survey.tsv (one row per failing item), survey_summary.txt
// (items per unit), survey_status.txt, survey_images.txt, survey_log.txt, survey_stderr.txt.
// tools/survey_report.py classifies the rows offline.
#include <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#import <objc/NSObject.h>
#include <objc/runtime.h>
#include <stdint.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdarg.h>
#include <errno.h>
#include <fcntl.h>
#include <unistd.h>
#include <signal.h>
#include <dirent.h>
#include <dlfcn.h>
#include <time.h>
#include <pthread.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <sys/event.h>
#include <sys/time.h>
#include <sys/ucontext.h>
#include <mach/mach.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>

typedef struct { const void *a, *b; } pair2;
// the entries the app itself calls (runtime.s forwards the "2" variants into shim/mangled.c)
extern pair2 swift_getTypeByMangledNameInContext2(const char *, size_t, const void *, const void *const *);
extern pair2 swift_getAssociatedTypeWitness(size_t, void *, const void *, const void *, const void *);
extern pair2 swift_getAssociatedConformanceWitness(void *, const void *, const void *, const void *, const void *);
extern const void *swift_conformsToProtocol(const void *type, const void *proto);
extern const void *swift_getWitnessTable(const void *conformance, const void *type, const void *const *args);
extern const void *swift_getObjCClassMetadata(const void *cls);
extern const char cc_unit_metadata __asm__("_$sytN");                    // type metadata for ()
extern const char cc_int_metadata __asm__("_$sSiN");                     // type metadata for Swift.Int
extern int (*gptc_missing_hook)(const char *sym, pair2 *ret);            // shim/missing.c

// ------------------------------------------------------------------------------------------------ limits
#define MAX_IMG 3072
#define MAX_APP 40
#define MAX_UNITS 260
#define MAX_S0 64
#define NAME_CAP 700
#define AUX_CAP 1600
#define MISS_POOL 6000
#define MAX_NULLCALL 12
#define MAX_BT 24
#define FAILED_MAX 60000
#define MAX_PICK 40000
#define NPHASE 6
#define EXIT_TAINT 40
#define EXIT_MISSING 41
#define EXIT_BUDGET 3

enum { K_NONE = 0, K_SIGNAL = 1, K_MISSING = 2, K_TIMEOUT = 3 };

typedef struct { uint32_t total, ok, fail, skip_gen, skip_other, skip_dep, ms, pad; } Cnt;

typedef struct {
    uint32_t magic, version, cfg;
    uint32_t launches, forks, done;
    uint32_t unit, item;                    // cursor: next item to run
    // the item a worker is running
    uint32_t cur_unit, cur_item, cur_active, extras_tries;
    uint64_t cur_key, cur_err_off;
    char cur_stage[120];
    char cur_name[NAME_CAP];
    char cur_aux[AUX_CAP];
    // record left by a dying worker
    uint32_t f_valid, f_kind, f_sig, f_nbt;
    uint64_t f_pc, f_far, f_lr, f_sp, f_fp, f_bt[MAX_BT], f_x[8];
    // Mapped checkpoint survives ASLR. Store the image and offset for each
    // fault address before exiting, without invoking dladdr in the handler.
    struct RecordedAddress { char tag[44]; uint64_t offset; } frames[MAX_BT+2];
    // trap stubs / NULL function pointers the current item ran into
    uint32_t n_miss, miss_len, n_nullcall, pad0;
    char miss[MISS_POOL];
    uint64_t nullcall[MAX_NULLCALL];
    // S0 results, failed S2 type descriptors (S3/S5 do not re-run those types)
    uint8_t s0_ok[MAX_S0];
    uint32_t nfailed, failed_dropped;
    uint64_t failed[FAILED_MAX];
    uint32_t aconf_done, aconf_skipped, assoc_done, fields_done, max_threads, pad1;
    Cnt cnt[MAX_UNITS];
} State;
#define ST_MAGIC 0x56525553u
#define ST_VERSION 6

typedef struct { uint64_t off; const char *name; } Bind;
typedef struct { uintptr_t lo, hi; const struct mach_header_64 *mh; int app; char tag[44]; } ImgText;
typedef struct {
    const struct mach_header_64 *mh; intptr_t slide; uintptr_t lo, hi; int rank;
    char tag[44]; char rel[220];
    const int32_t *types; size_t ntypes; const int32_t *types2; size_t ntypes2;
    const int32_t *proto; size_t nproto;
    const char *typeref; size_t typeref_sz;
    const void *const *classlist; size_t nclasses;
    const char *tconst; size_t tconst_sz;
    const void **s4; size_t ns4, ns4_v1;
    Bind *binds; size_t nbind;
    int s4_scanned;
} AppImg;
typedef struct { int phase; int app; uint32_t count; } Unit;

static State *st;
static ImgText g_img[MAX_IMG]; static int g_nimg;
static AppImg g_app[MAX_APP]; static int g_napp, g_nlaunch;
static Unit g_units[MAX_UNITS]; static int g_nunits, g_s0_unit = -1;
static char g_s0_path[MAX_S0][600]; static int g_ns0;
static char g_bundle[900]; static size_t g_bundle_len;
static char g_bundle_real[1100]; static size_t g_bundle_real_len;
static char g_out[800];
static int g_logfd = -1, g_tsvfd = -1, g_errfd = -1;
static int g_fork = 1, g_soft = 1, g_aconf = 1, g_verbose, g_skipnullref, g_in_worker, g_extras_loaded;
static unsigned g_phases = 0x3f, g_chunk = 4000, g_timeout = 30, g_limit, g_budget = 1500;
static const char *g_imgfilter;
static uint64_t g_t0;
static uintptr_t g_stk_lo, g_stk_hi;
typedef struct { char phase; char tag[44]; uint32_t idx; } Pick;
static Pick *g_pick; static int g_npick;
static uint32_t *g_upick; static int g_nupick; static int g_upick_unit = -1;

// Use a real, single-parameter generic descriptor (Swift.Array<Element>)
// when resolving inherited Self.A paths. A fabricated module-less context
// makes iOS 16's buildDescriptorPath walk into a NULL parent.
extern const char cc_generic_context __asm__("_$sSaMn");

// ------------------------------------------------------------------------------------------------ utils
static uint64_t now_ms(void) { struct timespec ts; clock_gettime(CLOCK_MONOTONIC, &ts); return (uint64_t)ts.tv_sec * 1000 + (uint64_t)ts.tv_nsec / 1000000; }

static void slog(const char *fmt, ...) {
    char buf[1800]; va_list ap; va_start(ap, fmt);
    int n = vsnprintf(buf, sizeof buf - 2, fmt, ap); va_end(ap);
    if (n < 0) return;
    if (n > (int)sizeof buf - 3) n = (int)sizeof buf - 3;
    buf[n++] = '\n';
    (void)write(2, "[survey] ", 9); (void)write(2, buf, (size_t)n);
    if (g_logfd >= 0) (void)write(g_logfd, buf, (size_t)n);
}

typedef struct { char *p; size_t cap, len; } SB;
static void sb_init(SB *s, char *buf, size_t cap) { s->p = buf; s->cap = cap; s->len = 0; if (cap) buf[0] = 0; }
static void sb_putn(SB *s, const char *t, size_t n) {
    for (size_t i = 0; i < n && s->len + 1 < s->cap; i++) s->p[s->len++] = t[i];
    if (s->cap) s->p[s->len] = 0;
}
static void sb_putz(SB *s, const char *t, size_t mx) { size_t n = 0; while (n < mx && t[n]) n++; sb_putn(s, t, n); }
static void sb_puts(SB *s, const char *t) { sb_putz(s, t, 8192); }
static void sb_printf(SB *s, const char *fmt, ...) {
    if (s->len + 1 >= s->cap) return;
    va_list ap; va_start(ap, fmt);
    int n = vsnprintf(s->p + s->len, s->cap - s->len, fmt, ap); va_end(ap);
    if (n > 0) { s->len += (size_t)n; if (s->len >= s->cap) s->len = s->cap - 1; }
}

static unsigned thread_count(void) {
    thread_act_array_t th; mach_msg_type_number_t n = 0;
    if (task_threads(mach_task_self(), &th, &n) != KERN_SUCCESS) return 0;
    for (mach_msg_type_number_t i = 0; i < n; i++) mach_port_deallocate(mach_task_self(), th[i]);
    vm_deallocate(mach_task_self(), (vm_address_t)th, n * sizeof(thread_act_t));
    return (unsigned)n;
}

static int app_find(uintptr_t a) { for (int i = 0; i < g_napp; i++) if (a >= g_app[i].lo && a < g_app[i].hi) return i; return -1; }
static int img_find(uintptr_t a) { for (int i = 0; i < g_nimg; i++) if (a >= g_img[i].lo && a < g_img[i].hi) return i; return -1; }

// "<image tag>+0x<offset from the mach header>"; system images also get the nearest symbol when sym != 0
static void fmt_addr(SB *s, uintptr_t a, int sym) {
    int k = app_find(a);
    if (k >= 0) { sb_printf(s, "%s+0x%lx", g_app[k].tag, (unsigned long)(a - (uintptr_t)g_app[k].mh)); return; }
    int i = img_find(a);
    if (i < 0) { sb_printf(s, "0x%lx", (unsigned long)a); return; }
    sb_printf(s, "%s+0x%lx", g_img[i].tag, (unsigned long)(a - (uintptr_t)g_img[i].mh));
    if (sym) {
        Dl_info di;
        if (dladdr((const void *)a, &di) && di.dli_sname) { sb_puts(s, "("); sb_putz(s, di.dli_sname, 160); sb_printf(s, "+%lu)", (unsigned long)(a - (uintptr_t)di.dli_saddr)); }
    }
}

// name of the import bound at a pointer slot of an app image (from the chained fixups of the file on disk)
static const char *slot_sym(uintptr_t slot) {
    int k = app_find(slot);
    if (k < 0 || !g_app[k].nbind) return NULL;
    AppImg *a = &g_app[k];
    uint64_t off = slot - (uintptr_t)a->mh; size_t lo = 0, hi = a->nbind;
    while (lo < hi) { size_t m = (lo + hi) / 2; if (a->binds[m].off < off) lo = m + 1; else hi = m; }
    return lo < a->nbind && a->binds[lo].off == off ? a->binds[lo].name : NULL;
}
// add the import behind a NULL slot to a comma separated list (once)
static void null_note(SB *o, uintptr_t slot) {
    char tok[420]; SB t; sb_init(&t, tok, sizeof tok);
    const char *nm = slot_sym(slot);
    if (nm) sb_putz(&t, nm, 400); else fmt_addr(&t, slot, 0);
    size_t n = t.len; const char *p = o->p;
    while (n && (p = strstr(p, tok))) { if ((p == o->p || p[-1] == ',') && (p[n] == 0 || p[n] == ',')) return; p += n; }
    if (o->len) sb_puts(o, ",");
    sb_puts(o, tok);
}

static const void *relp(const int32_t *p) { return *p ? (const void *)((const char *)p + *p) : NULL; }
static const void *relind(const int32_t *p) {
    int32_t o = *p;
    if (!o) return NULL;
    if (o & 1) return *(const void *const *)((const char *)p + (o & ~1));
    return (const char *)p + o;
}

// length of a symbolic mangled name (control bytes 0x01..0x17 carry 4 bytes, 0x18..0x1f carry 8), -1 if no NUL
static long mangled_len(const char *s, const char *end, long mx) {
    long i = 0;
    while (i < mx && s + i < end) {
        unsigned char c = (unsigned char)s[i];
        if (c == 0) return i;
        if (c <= 0x17) i += 5; else if (c <= 0x1f) i += 9; else i += 1;
    }
    return -1;
}

// dotted name of a context descriptor (module / nominal type / protocol / extension / anonymous)
static void ctx_name(SB *s, const int32_t *d, int depth) {
    if (!d) { sb_puts(s, "?"); return; }
    if (depth > 12) { sb_puts(s, ".."); return; }
    uint32_t fl = (uint32_t)d[0]; unsigned k = fl & 0x1f;
    if (k == 0) { const char *n = relp(&d[2]); if (n) sb_putz(s, n, 120); else sb_puts(s, "?"); return; }
    const int32_t *par = relind(&d[1]);
    if (par) { ctx_name(s, par, depth + 1); sb_puts(s, "."); }
    if (k == 1) sb_puts(s, "(ext)");
    else if (k == 2) sb_puts(s, "(anon)");
    else if (k == 4) sb_puts(s, "(opaque)");
    else if (k == 3 || (k >= 16 && k <= 18)) { const char *n = relp(&d[2]); if (n) sb_putz(s, n, 160); else sb_puts(s, "?"); }
    else sb_printf(s, "(kind%u)", k);
}

// readable form of a symbolic mangled name; imports behind indirect references that are NULL go to `nulls`
static void render_mangled(SB *s, const char *name, long len, SB *nulls) {
    for (long i = 0; i < len; ) {
        unsigned char c = (unsigned char)name[i];
        if (c >= 1 && c <= 0x17) {
            int32_t rel; memcpy(&rel, name + i + 1, 4);
            const char *tgt = name + i + 1 + rel;
            if (c == 1) { sb_puts(s, "{"); ctx_name(s, (const int32_t *)tgt, 0); sb_puts(s, "}"); }
            else if (c == 2) {
                const int32_t *d = *(const int32_t *const *)tgt;
                if (!d) { sb_puts(s, "{NULL}"); if (nulls) null_note(nulls, (uintptr_t)tgt); }
                else { sb_puts(s, "{"); ctx_name(s, d, 0); sb_puts(s, "}"); }
            } else sb_printf(s, "{k%x}", c);
            i += 5;
        } else if (c >= 0x18 && c <= 0x1f) { sb_printf(s, "{a%x}", c); i += 9; }
        else { if (c >= 0x20 && c < 0x7f) sb_putn(s, (const char *)&c, 1); else sb_printf(s, "\\x%02x", c); i += 1; }
    }
}

// ------------------------------------------------------------------------------------------------ images
static void tag_of(const char *path, char *out, size_t cap) {
    const char *b = strrchr(path, '/'); b = b ? b + 1 : path;
    size_t n = strlen(b); if (n >= cap) n = cap - 1;
    memcpy(out, b, n); out[n] = 0;
    for (size_t i = 0; i < n; i++) if (out[i] == '\t' || out[i] == ' ' || out[i] == ';' || out[i] == '+' || out[i] == ',') out[i] = '_';
}

static void scan_sections(AppImg *a) {
    const struct mach_header_64 *mh = a->mh;
    const struct load_command *lc = (const void *)(mh + 1);
    a->lo = ~(uintptr_t)0; a->hi = 0;
    for (uint32_t i = 0; i < mh->ncmds; i++, lc = (const void *)((const char *)lc + lc->cmdsize)) {
        if (lc->cmd != LC_SEGMENT_64) continue;
        const struct segment_command_64 *sg = (const void *)lc;
        if (!strncmp(sg->segname, "__PAGEZERO", 16) || !sg->vmsize) continue;
        uintptr_t lo = (uintptr_t)(sg->vmaddr + a->slide), hi = lo + sg->vmsize;
        if (lo < a->lo) a->lo = lo;
        if (hi > a->hi) a->hi = hi;
        const struct section_64 *s = (const void *)(sg + 1);
        for (uint32_t k = 0; k < sg->nsects; k++, s++) {
            const void *p = (const void *)(uintptr_t)(s->addr + a->slide);
            if (!strncmp(s->sectname, "__objc_classlist", 16)) { a->classlist = p; a->nclasses = s->size / 8; }
            if (strncmp(s->segname, "__TEXT", 16)) continue;
            if (!strncmp(s->sectname, "__swift5_types", 16)) { a->types = p; a->ntypes = s->size / 4; }
            else if (!strncmp(s->sectname, "__swift5_types2", 16)) { a->types2 = p; a->ntypes2 = s->size / 4; }
            else if (!strncmp(s->sectname, "__swift5_proto", 16)) { a->proto = p; a->nproto = s->size / 4; }
            else if (!strncmp(s->sectname, "__swift5_typeref", 16)) { a->typeref = p; a->typeref_sz = s->size; }
            else if (!strncmp(s->sectname, "__const", 16)) { a->tconst = p; a->tconst_sz = s->size; }
        }
    }
}

static uint32_t rd32(const uint8_t *p) { uint32_t v; memcpy(&v, p, 4); return v; }
static uint64_t rd64(const uint8_t *p) { uint64_t v; memcpy(&v, p, 8); return v; }
static uint16_t rd16(const uint8_t *p) { uint16_t v; memcpy(&v, p, 2); return v; }
static int bind_cmp(const void *x, const void *y) { uint64_t a = ((const Bind *)x)->off, b = ((const Bind *)y)->off; return a < b ? -1 : a > b; }

// slot -> import name map of an app image, from LC_DYLD_CHAINED_FIXUPS of the file (pointer formats 2 and 6)
static void load_binds(AppImg *a, const char *path) {
    int fd = open(path, O_RDONLY);
    if (fd < 0) return;
    struct stat sb;
    if (fstat(fd, &sb) || sb.st_size < 4096) { close(fd); return; }
    size_t fsz = (size_t)sb.st_size;
    const uint8_t *f = mmap(NULL, fsz, PROT_READ, MAP_PRIVATE, fd, 0);
    close(fd);
    if (f == MAP_FAILED) return;
    const struct mach_header_64 *mh = (const void *)f;
    struct { uint64_t vm, fo, fs; } sg[24]; int nsg = 0; uint64_t textvm = 0; uint32_t fxo = 0, fxs = 0;
    Bind *v = NULL; size_t n = 0, cap = 0;
    if (mh->magic == MH_MAGIC_64 && sizeof *mh + mh->sizeofcmds <= fsz) {
        const struct load_command *lc = (const void *)(mh + 1);
        for (uint32_t i = 0; i < mh->ncmds; i++, lc = (const void *)((const char *)lc + lc->cmdsize)) {
            if (lc->cmd == LC_SEGMENT_64) {
                const struct segment_command_64 *s = (const void *)lc;
                if (nsg < 24) { sg[nsg].vm = s->vmaddr; sg[nsg].fo = s->fileoff; sg[nsg].fs = s->filesize; nsg++; }
                if (!strncmp(s->segname, "__TEXT", 16)) textvm = s->vmaddr;
            } else if (lc->cmd == 0x80000034u /* LC_DYLD_CHAINED_FIXUPS */) {
                const struct linkedit_data_command *ld = (const void *)lc; fxo = ld->dataoff; fxs = ld->datasize;
            }
        }
    }
    if (fxo && fxs >= 28 && (uint64_t)fxo + fxs <= fsz) {
        const uint8_t *fx = f + fxo;
        uint32_t starts = rd32(fx + 4), impo = rd32(fx + 8), symo = rd32(fx + 12), impn = rd32(fx + 16), impf = rd32(fx + 20);
        uint32_t isz = impf == 1 ? 4 : impf == 2 ? 8 : impf == 3 ? 16 : 0;
        if (isz && starts + 4 <= fxs && (uint64_t)impo + (uint64_t)impn * isz <= fxs && symo < fxs) {
            uint32_t nseg = rd32(fx + starts);
            for (uint32_t si = 0; si < nseg && starts + 8 + si * 4 <= fxs; si++) {
                uint32_t so = rd32(fx + starts + 4 + si * 4);
                if (!so || starts + so + 22 > fxs) continue;
                const uint8_t *b = fx + starts + so;
                uint32_t psz = rd16(b + 4), pfmt = rd16(b + 6), pcount = rd16(b + 20);
                uint64_t segoff = rd64(b + 8);
                if ((pfmt != 2 && pfmt != 6) || !psz) continue;
                for (uint32_t p = 0; p < pcount && starts + so + 22 + p * 2 + 2 <= fxs; p++) {
                    uint32_t ps = rd16(b + 22 + p * 2);
                    if (ps == 0xffff || (ps & 0x8000)) continue;
                    uint64_t off = segoff + (uint64_t)p * psz + ps;
                    for (int guard = 0; guard < 4096; guard++) {
                        uint64_t va = textvm + off, fo = 0;
                        for (int k = 0; k < nsg; k++) if (va >= sg[k].vm && va < sg[k].vm + sg[k].fs) fo = sg[k].fo + (va - sg[k].vm);
                        if (!fo || fo + 8 > fsz) break;
                        uint64_t raw = rd64(f + fo);
                        if (raw >> 63) {
                            uint32_t ord = (uint32_t)(raw & 0xffffff);
                            if (ord < impn) {
                                uint64_t no = isz == 16 ? rd64(fx + impo + (uint64_t)ord * 16) >> 32 : rd32(fx + impo + ord * isz) >> 9;
                                if (symo + no < fxs) {
                                    if (n == cap) { cap = cap ? cap * 2 : 8192; v = realloc(v, cap * sizeof *v); }
                                    v[n].off = off; v[n].name = (const char *)fx + symo + no; n++;
                                }
                            }
                        }
                        uint32_t nx = (uint32_t)((raw >> 51) & 0xfff);
                        if (!nx) break;
                        off += (uint64_t)nx * 4;
                    }
                }
            }
        }
    }
    if (!n) { munmap((void *)f, fsz); free(v); return; }     // the mapping stays: the names point into it
    qsort(v, n, sizeof *v, bind_cmp);
    a->binds = v; a->nbind = n;
}

// S4 items of one image: V1 cells in the writable data sections first, then V2 records of __TEXT,__const
static int v2_record(const AppImg *a, uintptr_t p, const char **name, long *len) {
    if (!a->typeref || !a->tconst || (p & 3) || p < (uintptr_t)a->tconst || p + 8 > (uintptr_t)a->tconst + a->tconst_sz) return 0;
    int32_t rel = ((const int32_t *)p)[0], l = ((const int32_t *)p)[1];
    if (l <= 0 || l > 8191) return 0;
    const char *t = (const char *)p + rel, *tr = a->typeref, *tre = a->typeref + a->typeref_sz;
    if (t < tr || t >= tre || mangled_len(t, tre, 8192) != l) return 0;
    *name = t; *len = l;
    return 1;
}
static void scan_s4(AppImg *a) {
    if (a->s4_scanned) return;
    a->s4_scanned = 1;
    if (!a->typeref || !a->typeref_sz) return;
    const char *tr = a->typeref, *tre = a->typeref + a->typeref_sz;
    size_t cap = 4096, n = 0;
    const void **v = malloc(cap * sizeof *v);
    const struct mach_header_64 *mh = a->mh;
    const struct load_command *lc = (const void *)(mh + 1);
    for (uint32_t i = 0; i < mh->ncmds; i++, lc = (const void *)((const char *)lc + lc->cmdsize)) {
        if (lc->cmd != LC_SEGMENT_64) continue;
        const struct segment_command_64 *sg = (const void *)lc;
        if (strncmp(sg->segname, "__DATA", 6) && strncmp(sg->segname, "__AUTH", 6)) continue;
        const struct section_64 *s = (const void *)(sg + 1);
        for (uint32_t k = 0; k < sg->nsects; k++, s++) {
            unsigned ty = s->flags & 0xff;
            if (ty == S_ZEROFILL || ty == S_GB_ZEROFILL || ty == S_THREAD_LOCAL_ZEROFILL || s->size < 8) continue;
            uintptr_t b = (uintptr_t)(s->addr + a->slide), e = b + s->size;
            for (uintptr_t p = (b + 7) & ~(uintptr_t)7; p + 8 <= e; p += 8) {
                int64_t val = *(const int64_t *)p;
                int32_t hi = (int32_t)(val >> 32), lo = (int32_t)val;
                if (hi >= 0 || hi < -8191) continue;
                const char *t = (const char *)p + lo;
                if (t < tr || t >= tre) continue;
                if (mangled_len(t, tre, 8192) != -(long)hi) continue;
                if (n == cap) { cap *= 2; v = realloc(v, cap * sizeof *v); }
                v[n++] = (const void *)p;
            }
        }
    }
    a->ns4_v1 = n;
    if (a->tconst) {
        uintptr_t b = (uintptr_t)a->tconst, e = b + a->tconst_sz;
        const char *nm; long l;
        for (uintptr_t p = (b + 3) & ~(uintptr_t)3; p + 8 <= e; p += 4) {
            if (!v2_record(a, p, &nm, &l)) continue;
            if (n == cap) { cap *= 2; v = realloc(v, cap * sizeof *v); }
            v[n++] = (const void *)p;
            p += 4;
        }
    }
    a->s4 = v; a->ns4 = n;
}

static int rank_of(const char *tag, int is_main) {
    if (is_main) return 0;
    if (!strcmp(tag, "ChatGPT")) return 1;
    if (!strcmp(tag, "OpenAIXPlat")) return 2;
    if (!strncmp(tag, "libGPTCompat16", 14) || !strncmp(tag, "libswift", 8)) return 8;
    return 5;
}

static int in_bundle(const char *path, const char **rel) {
    if (g_bundle_len && !strncmp(path, g_bundle, g_bundle_len) && path[g_bundle_len] == '/') { *rel = path + g_bundle_len + 1; return 1; }
    if (!g_bundle_real_len || strstr(path, "/RuntimeRoot/") || !strncmp(path, "/usr/lib/", 9) || !strncmp(path, "/System/", 8)) return 0;
    static char rp[PATH_MAX + 8];
    if (!realpath(path, rp)) return 0;
    if (!strncmp(rp, g_bundle_real, g_bundle_real_len) && rp[g_bundle_real_len] == '/') { *rel = rp + g_bundle_real_len + 1; return 1; }
    return 0;
}

// (re)build the tables of loaded images; app images found for the first time are appended to g_app
static void images_scan(int first) {
    uint32_t n = _dyld_image_count();
    g_nimg = 0;
    if (first) {
        const char *exe = _dyld_get_image_name(0);
        const char *sl = exe ? strrchr(exe, '/') : NULL;
        g_bundle_len = sl ? (size_t)(sl - exe) : 0;
        if (g_bundle_len >= sizeof g_bundle) g_bundle_len = 0;
        if (g_bundle_len) memcpy(g_bundle, exe, g_bundle_len);
        g_bundle[g_bundle_len] = 0;
        static char rp[PATH_MAX + 8];
        if (g_bundle_len && realpath(g_bundle, rp) && strlen(rp) < sizeof g_bundle_real) { strcpy(g_bundle_real, rp); g_bundle_real_len = strlen(rp); }
    }
    for (uint32_t i = 0; i < n; i++) {
        const struct mach_header_64 *mh = (const void *)_dyld_get_image_header(i);
        const char *path = _dyld_get_image_name(i);
        if (!mh || !path || mh->magic != MH_MAGIC_64) continue;
        intptr_t slide = _dyld_get_image_vmaddr_slide(i);
        int known = -1;
        for (int k = 0; k < g_napp; k++) if (g_app[k].mh == mh) known = k;
        const char *rel = NULL;
        if (known < 0 && in_bundle(path, &rel) && g_napp < MAX_APP) {
            AppImg *a = &g_app[g_napp]; memset(a, 0, sizeof *a);
            a->mh = mh; a->slide = slide;
            snprintf(a->rel, sizeof a->rel, "%s", rel);
            if (i == 0) snprintf(a->tag, sizeof a->tag, "MAIN"); else tag_of(path, a->tag, sizeof a->tag);
            a->rank = rank_of(a->tag, i == 0);
            scan_sections(a);
            load_binds(a, path);
            known = g_napp++;
        }
        if (g_nimg < MAX_IMG) {
            ImgText *t = &g_img[g_nimg];
            const struct load_command *lc = (const void *)(mh + 1);
            t->lo = t->hi = 0;
            for (uint32_t c = 0; c < mh->ncmds; c++, lc = (const void *)((const char *)lc + lc->cmdsize)) {
                if (lc->cmd != LC_SEGMENT_64) continue;
                const struct segment_command_64 *sg = (const void *)lc;
                if (!strncmp(sg->segname, "__TEXT", 16)) { t->lo = (uintptr_t)(sg->vmaddr + slide); t->hi = t->lo + sg->vmsize; break; }
            }
            t->mh = mh; t->app = -1;
            if (known >= 0) snprintf(t->tag, sizeof t->tag, "%s", g_app[known].tag); else tag_of(path, t->tag, sizeof t->tag);
            if (t->hi) g_nimg++;
        }
    }
    if (first) {   // launch images: most important first (stable for equal ranks)
        for (int i = 1; i < g_napp; i++) {
            AppImg t = g_app[i]; int j = i - 1;
            while (j >= 0 && g_app[j].rank > t.rank) { g_app[j + 1] = g_app[j]; j--; }
            g_app[j + 1] = t;
        }
        g_nlaunch = g_napp;
    }
    for (int i = 0; i < g_nimg; i++)
        for (int k = 0; k < g_napp; k++) if (g_app[k].mh == g_img[i].mh) g_img[i].app = k;
}

// ------------------------------------------------------------------------------------------------ rows
static void sanitize(char *s) { for (; *s; s++) if ((unsigned char)*s < 0x20 || *s == 0x7f) *s = ' '; }

static void row(const Unit *u, uint32_t idx, const char *result, const char *name, const char *detail) {
    static char buf[12000];
    static char nm[NAME_CAP + 8], dt[9000];
    snprintf(nm, sizeof nm, "%s", name ? name : ""); sanitize(nm);
    snprintf(dt, sizeof dt, "%s", detail ? detail : ""); sanitize(dt);
    int n = snprintf(buf, sizeof buf, "S%d\t%s\t%u\t%s\t%s\t%s\n", u->phase, u->app >= 0 ? g_app[u->app].tag : "-", idx, result, nm, dt);
    if (n > (int)sizeof buf - 1) { n = (int)sizeof buf - 1; buf[n - 1] = '\n'; }
    if (g_tsvfd >= 0) (void)write(g_tsvfd, buf, (size_t)n);
}

static void status_write(const char *what) {
    char p[900], b[300];
    snprintf(p, sizeof p, "%s/survey_status.txt", g_out);
    int n = snprintf(b, sizeof b, "%s unit=%u/%d item=%u launches=%u forks=%u elapsed_ms=%llu\n", what, st->unit, g_nunits, st->item,
                     st->launches, st->forks, (unsigned long long)(now_ms() - g_t0));
    int fd = open(p, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd >= 0) { (void)write(fd, b, (size_t)n); close(fd); }
}

static void failed_add(uint64_t key) {
    if (!key) return;
    if (st->nfailed < FAILED_MAX) st->failed[st->nfailed++] = key; else st->failed_dropped++;
}
static uint64_t desc_key(const void *d) {
    int k = app_find((uintptr_t)d);
    if (k < 0) return 0;
    return ((uint64_t)(k + 1) << 40) | (uint64_t)((uintptr_t)d - (uintptr_t)g_app[k].mh);
}
#define FH_SIZE 262144
static uint64_t *g_fh;
static void failed_hash_build(void) {
    if (!g_fh) g_fh = calloc(FH_SIZE, sizeof *g_fh); else memset(g_fh, 0, FH_SIZE * sizeof *g_fh);
    for (uint32_t i = 0; i < st->nfailed; i++) {
        uint64_t k = st->failed[i]; size_t h = (size_t)((k * 0x9E3779B97F4A7C15ull) >> 40) & (FH_SIZE - 1);
        while (g_fh[h] && g_fh[h] != k) h = (h + 1) & (FH_SIZE - 1);
        g_fh[h] = k;
    }
}
static int failed_has(uint64_t k) {
    if (!k || !g_fh) return 0;
    size_t h = (size_t)((k * 0x9E3779B97F4A7C15ull) >> 40) & (FH_SIZE - 1);
    while (g_fh[h]) { if (g_fh[h] == k) return 1; h = (h + 1) & (FH_SIZE - 1); }
    return 0;
}

// NULL imports the code just before `at` refers to: GOT loads (adrp+ldr), calls through a stub whose slot is
// NULL, and mangled-name records (adrp+add) that contain a reference to a NULL descriptor
static void scan_code(SB *o, uintptr_t at, int incl) {
    int ii = img_find(at);
    if (ii < 0 || g_img[ii].app < 0) return;
    const AppImg *a = &g_app[g_img[ii].app];
    uintptr_t lo = g_img[ii].lo, hi = g_img[ii].hi;
    uintptr_t end = (at & ~(uintptr_t)3) + (incl ? 4 : 0);
    if (end > hi) end = hi;
    uintptr_t start = end > lo + 0x240 ? end - 0x240 : lo;
    uintptr_t page[32]; uint8_t have[32];
    memset(have, 0, sizeof have);
    for (uintptr_t p = start; p + 4 <= end; p += 4) {
        uint32_t in = *(const uint32_t *)p;
        if ((in & 0x9f000000u) == 0x90000000u) {                       // adrp
            int64_t imm = (int64_t)((((uint64_t)(in >> 5) & 0x7ffff) << 2) | ((in >> 29) & 3));
            imm = (int64_t)((uint64_t)imm << 43) >> 43;
            page[in & 31] = (p & ~(uintptr_t)0xfff) + (uintptr_t)(imm * 4096); have[in & 31] = 1;
        } else if ((in & 0xffc00000u) == 0xf9400000u) {                // ldr xt, [xn, #imm]
            unsigned rn = (in >> 5) & 31;
            if (have[rn]) {
                uintptr_t slot = page[rn] + (((in >> 10) & 0xfff) << 3);
                if (slot_sym(slot) && !*(const void *const *)slot) null_note(o, slot);
            }
            have[in & 31] = 0;
        } else if ((in & 0xffc00000u) == 0x91000000u) {                // add xd, xn, #imm
            unsigned rn = (in >> 5) & 31;
            if (have[rn]) {
                const char *nm; long l;
                if (v2_record(a, page[rn] + ((in >> 10) & 0xfff), &nm, &l)) { char tmp[64]; SB t; sb_init(&t, tmp, sizeof tmp); render_mangled(&t, nm, l, o); }
            }
            have[in & 31] = 0;
        } else if ((in & 0xfc000000u) == 0x94000000u) {                // bl
            int64_t off = (int64_t)((uint64_t)(in & 0x3ffffff) << 38) >> 36;
            uintptr_t t = p + (uintptr_t)off;
            if (t >= lo && t + 12 <= hi) {
                uint32_t i0 = ((const uint32_t *)t)[0], i1 = ((const uint32_t *)t)[1], i2 = ((const uint32_t *)t)[2];
                if ((i0 & 0x9f00001fu) == 0x90000010u && (i1 & 0xffc003ffu) == 0xf9400210u && i2 == 0xd61f0200u) {
                    int64_t imm = (int64_t)((((uint64_t)(i0 >> 5) & 0x7ffff) << 2) | ((i0 >> 29) & 3));
                    imm = (int64_t)((uint64_t)imm << 43) >> 43;
                    uintptr_t slot = (t & ~(uintptr_t)0xfff) + (uintptr_t)(imm * 4096) + (((i1 >> 10) & 0xfff) << 3);
                    if (slot_sym(slot) && !*(const void *const *)slot) null_note(o, slot);
                }
            }
        }
    }
}

// ------------------------------------------------------------------------------------------------ worker
enum { SURVEY_OK = 0, R_FAIL = 1, R_SKIP = 2 };
typedef struct { int r; const char *result; int skipcat; char detail[3000]; } Out;

static void set_stage(const char *fmt, ...) { va_list ap; va_start(ap, fmt); vsnprintf(st->cur_stage, sizeof st->cur_stage, fmt, ap); va_end(ap); }
static void o_fail(Out *o, const char *result, const char *fmt, ...) {
    o->r = R_FAIL; o->result = result;
    va_list ap; va_start(ap, fmt); vsnprintf(o->detail, sizeof o->detail, fmt, ap); va_end(ap);
}
static void o_skip(Out *o, int cat) { o->r = R_SKIP; o->skipcat = cat; }

static void item_s0(uint32_t i, Out *o) {
    snprintf(st->cur_name, sizeof st->cur_name, "%s", g_s0_path[i] + g_bundle_len + 1);
    set_stage("dlopen");
    void *h = dlopen(g_s0_path[i], RTLD_NOW | RTLD_GLOBAL);
    if (!h) { const char *e = dlerror(); o_fail(o, "DLOPEN", "err=%.2500s", e ? e : "?"); return; }
    if (i < MAX_S0) st->s0_ok[i] = 1;
}

static void item_s1(AppImg *a, uint32_t i, Out *o) {
    const void *cls = a->classlist[i];
    SB x; sb_init(&x, st->cur_aux, sizeof st->cur_aux);
    sb_puts(&x, "cls="); fmt_addr(&x, (uintptr_t)cls, 0);
    if (!cls) { o_fail(o, "NILCLASS", "classlist entry is NULL"); return; }
    set_stage("name");
    const char *nm = class_getName((Class)cls);
    snprintf(st->cur_name, sizeof st->cur_name, "%s", nm ? nm : "?");
    set_stage("realize");
    Class c2 = nm ? objc_getClass(nm) : Nil;
    if (!c2) {
        const void *sup = ((const void *const *)cls)[1];
        const char *ss = slot_sym((uintptr_t)cls + 8);
        o_fail(o, "NILCLASS", "objc_getClass=nil;rawsuper=%s;supersym=%.600s", sup ? "set" : "NULL", ss ? ss : "?");
        return;
    }
    if ((const void *)c2 != cls) { set_stage("realize-dup"); class_getInstanceMethod((Class)cls, sel_registerName("class")); }
    set_stage("super");
    int depth = 0;
    for (Class c = c2; c && depth < 100; c = class_getSuperclass(c)) depth++;
}

typedef pair2 (*acc_fn)(size_t);

// type descriptor of item i of __swift5_types / __swift5_types2; 0 = not a non-generic nominal type (o is set)
static const int32_t *type_at(AppImg *a, uint32_t i, Out *o, SB *x) {
    const int32_t *rec = i < a->ntypes ? a->types + i : a->types2 + (i - a->ntypes);
    int32_t v = *rec; const char *t = (const char *)rec + (v & ~3);
    const int32_t *d;
    if ((v & 3) == 0) d = (const int32_t *)t;
    else if ((v & 3) == 1) {
        d = *(const int32_t *const *)t;
        if (!d) { const char *s = slot_sym((uintptr_t)t); sb_printf(x, "nullref=%.600s", s ? s : "?"); o_fail(o, "NULLTYPE", "indirect type record is NULL"); return NULL; }
    } else { o_skip(o, 1); return NULL; }
    sb_puts(x, "desc="); fmt_addr(x, (uintptr_t)d, 0);
    set_stage("name");
    SB nm; sb_init(&nm, st->cur_name, sizeof st->cur_name); ctx_name(&nm, d, 0);
    uint32_t fl = (uint32_t)d[0]; unsigned kind = fl & 0x1f;
    if (kind < 16 || kind > 18) { o_skip(o, 1); return NULL; }
    if (fl & 0x80) { o_skip(o, 0); return NULL; }
    return d;
}

static void item_s2(AppImg *a, uint32_t i, Out *o) {
    SB x; sb_init(&x, st->cur_aux, sizeof st->cur_aux);
    const int32_t *d = type_at(a, i, o, &x);
    if (!d) return;
    if (!d[3]) { o_skip(o, 1); return; }
    st->cur_key = desc_key(d);
    set_stage("accessor");
    acc_fn f = (acc_fn)(uintptr_t)((const char *)&d[3] + d[3]);
    pair2 r = f(0);
    if (!r.a) { o_fail(o, "NULLRESULT", "metadata accessor returned NULL"); return; }
    if (r.b) { o_fail(o, "INCOMPLETE", "state=%lu", (unsigned long)(uintptr_t)r.b); return; }
}

// Compare textual encodings of a single Objective-C protocol reference.
// This diagnostic does not change the runtime result, substitute a protocol,
// or follow unrelated relative references in a copied name.
static void protocol_probe(SB *out, const char *name, size_t len, const void *desc) {
    if (len<5 || len>96) return;
    int index=-1;
    for (int i=0; i<(int)len; i++) {
        unsigned c=(unsigned char)name[i];
        if (c>=32) continue;
        if (c!=12 || index>=0 || (size_t)i+5>len) return;
        index=i; i+=4;
    }
    if (index<0) return;
    int32_t off, delta;
    memcpy(&off, name+index+1, 4);
    const char *entry=name+index+1+off;
    memcpy(&delta, entry, 4);
    Protocol *p=*(Protocol *const *)(entry+(delta&~1));
    if (!p) { sb_puts(out,"[protocol-absent]"); return; }
    const char *raw=protocol_getName(p);
    if (!raw) return;
    size_t n=strlen(raw);
    if (n>400) return;
    char buf[640]; int mask=0;
    for (int attempt=0; attempt<4; attempt++) {
        if (attempt>=2 && (n<6 || strncmp(raw,"_TtP",4) || raw[n-1]!='_')) break;
        memcpy(buf,name,index);
        int wrote=attempt<2 ?
            snprintf(buf+index,sizeof buf-index,"So%zu%s%s",n,raw,attempt==0?"P":"") :
            snprintf(buf+index,sizeof buf-index,"%.*s%s",(int)n-5,raw+4,attempt==2?"P":"");
        if (wrote<=0 || index+wrote+len>=sizeof buf) continue;
        size_t k=index+wrote;
        memcpy(buf+k,name+index+5,len-index-5);
        k+=len-index-5; buf[k]=0;
        if (swift_getTypeByMangledNameInContext2(buf,k,desc,NULL).a) mask|=1<<attempt;
    }
    const char *dot=strchr(raw,'.');
    int identical=-1;
    if (dot && dot!=raw && dot[1] && !strchr(dot+1,'.')) {
        size_t a=(size_t)(dot-raw),b=strlen(dot+1);
        char key[424];
        int count=snprintf(key,sizeof key,"_TtP%zu%.*s%zu%s_",a,(int)a,raw,b,dot+1);
        if (count>=6 && count<(int)sizeof key) {
            identical=objc_getProtocol(key)==p;
            for (int j=0;j<4;++j) {
                memcpy(buf,name,index);
                int wrote=j<2 ? snprintf(buf+index,sizeof buf-index,"%.*s%s",count-5,key+4,j==0?"P":"") :
                                snprintf(buf+index,sizeof buf-index,"So%d%s%s",count,key,j==2?"P":"");
                if (wrote<=0 || index+wrote+len>=sizeof buf) continue;
                size_t k=index+wrote;
                memcpy(buf+k,name+index+5,len-index-5);
                k+=len-index-5; buf[k]=0;
                if (swift_getTypeByMangledNameInContext2(buf,k,desc,NULL).a) mask|=16<<j;
            }
        }
    }
    sb_printf(out,"[protocol=%s,len=%zu,formats=%d,identity=%d]",!strncmp(raw,"_TtP",4)?"swift":dot?"qualified":"objc",n,mask,identical);
}

static void item_s5(AppImg *a, uint32_t i, Out *o) {
    SB x; sb_init(&x, st->cur_aux, sizeof st->cur_aux);
    const int32_t *d = type_at(a, i, o, &x);
    if (!d) return;
    if (failed_has(desc_key(d))) { o_skip(o, 2); return; }
    const int32_t *fd = relp(&d[4]);
    if (!fd) { o_skip(o, 1); return; }
    uint32_t recsz = ((const uint16_t *)fd)[5], nf = (uint32_t)fd[3];
    if (recsz < 12 || nf > 100000) { o_skip(o, 1); return; }
    size_t base = x.len;
    static char nullf[1400], nullsyms[1400]; SB nfb, nsb; sb_init(&nfb, nullf, sizeof nullf); sb_init(&nsb, nullsyms, sizeof nullsyms);
    unsigned nnull = 0, ndone = 0;
    for (uint32_t k = 0; k < nf; k++) {
        const int32_t *r = (const int32_t *)((const char *)fd + 16 + (size_t)k * recsz);
        if (!r[1]) continue;
        const char *tn = (const char *)&r[1] + r[1];
        const char *fname = r[2] ? (const char *)&r[2] + r[2] : "?";
        long len = mangled_len(tn, tn + 8192, 8192);
        if (len <= 0) continue;
        x.len = base; x.p[base] = 0;
        char rn[300], nb[900]; SB rs, nulls; sb_init(&rs, rn, sizeof rn); sb_init(&nulls, nb, sizeof nb);
        set_stage("field-render:%.80s", fname);
        render_mangled(&rs, tn, len, &nulls);
        sb_printf(&x, ";field=%.80s;fty=%s", fname, rn);
        if (nulls.len) { sb_puts(&x, ";nullref="); sb_puts(&x, nb); }
        set_stage("field:%.80s", fname);
        pair2 res = swift_getTypeByMangledNameInContext2(tn, (size_t)len, d, NULL);
        ndone++; st->fields_done++;
        if (!res.a) {
            if (nnull++) sb_puts(&nfb, ",");
            sb_printf(&nfb, "%.60s:%.160s", fname, rn);
            if (getenv("CC_SURVEY_PROTO")) protocol_probe(&nfb,tn,(size_t)len,d);
            for (char *t = nb, *e; *t; t = e) {      // merge the NULL imports of this field
                e = strchr(t, ','); size_t n = e ? (size_t)(e - t) : strlen(t);
                char one[420]; if (n >= sizeof one) n = sizeof one - 1;
                memcpy(one, t, n); one[n] = 0;
                if (!strstr(nullsyms, one)) { if (nsb.len) sb_puts(&nsb, ","); sb_puts(&nsb, one); }
                e = e ? e + 1 : t + strlen(t);
            }
        }
    }
    x.len = base; x.p[base] = 0;
    if (nullsyms[0]) { sb_puts(&x, ";nullref="); sb_puts(&x, nullsyms); }
    if (nnull) o_fail(o, "FIELDNULL", "nullfields=%u/%u;fields=%s", nnull, ndone, nullf);
    else if (!ndone) o_skip(o, 1);
}

typedef struct { uint32_t flags; int32_t defimpl; } PReq;
typedef struct { const uint32_t *pd; uint32_t nsig, nreq; const int32_t *sig; const PReq *reqs; const char *anames; } PInfo;

static int pinfo(const void *proto, PInfo *pi) {
    const uint32_t *pd = proto;
    if (!pd || (pd[0] & 0x1f) != 3) return 0;
    pi->pd = pd; pi->nsig = pd[3]; pi->nreq = pd[4];
    if (pi->nsig > 2048 || pi->nreq > 16384) return 0;
    pi->anames = pd[5] ? (const char *)&pd[5] + (int32_t)pd[5] : "";
    pi->sig = (const int32_t *)&pd[6];
    pi->reqs = (const PReq *)(pi->sig + 3 * (size_t)pi->nsig);
    return 1;
}
static int assoc_name_index(const char *names, const char *nm, size_t n) {
    int k = 0; const char *p = names;
    while (*p) {
        const char *e = p; while (*e && *e != ' ') e++;
        if ((size_t)(e - p) == n && !memcmp(p, nm, n)) return k;
        k++; p = *e ? e + 1 : e;
    }
    return -1;
}
static void assoc_name_at(const char *names, int k, char *out, size_t cap) {
    const char *p = names; out[0] = 0;
    while (*p) {
        const char *e = p; while (*e && *e != ' ') e++;
        if (k-- == 0) { size_t n = (size_t)(e - p); if (n >= cap) n = cap - 1; memcpy(out, p, n); out[n] = 0; return; }
        p = *e ? e + 1 : e;
    }
}

static void item_s3(AppImg *a, uint32_t i, Out *o) {
    const int32_t *rec = a->proto + i;
    const int32_t *cd = (const int32_t *)((const char *)rec + *rec);
    SB x; sb_init(&x, st->cur_aux, sizeof st->cur_aux);
    sb_puts(&x, "cd="); fmt_addr(&x, (uintptr_t)cd, 0);
    set_stage("decode");
    uint32_t flags = (uint32_t)cd[3]; unsigned trk = (flags >> 3) & 7;
    const void *proto = relind(&cd[0]);
    const int32_t *d = NULL; const void *cls = NULL; const void *md = NULL;
    const char *tp = (const char *)&cd[1] + cd[1];
    SB nm; sb_init(&nm, st->cur_name, sizeof st->cur_name);
    int nulltype = 0;
    if (trk == 0) d = (const int32_t *)tp;
    else if (trk == 1) { d = *(const int32_t *const *)tp; if (!d) nulltype = 1; }
    else if (trk == 2) { sb_puts(&nm, "objc:"); sb_putz(&nm, tp, 200); cls = objc_getClass(tp); if (!cls) nulltype = 2; }
    else if (trk == 3) { cls = *(const void *const *)tp; if (cls) { sb_puts(&nm, "objc:"); sb_putz(&nm, class_getName((Class)cls), 200); } else nulltype = 2; }
    else { o_skip(o, 1); return; }
    if (d) ctx_name(&nm, d, 0);
    if (nulltype) sb_puts(&nm, "{NULL}");
    sb_puts(&nm, " : ");
    if (proto) ctx_name(&nm, proto, 0); else sb_puts(&nm, "{NULL}");
    if (nulltype || !proto) {
        char nb[900]; SB nulls; sb_init(&nulls, nb, sizeof nb);
        if (nulltype && trk != 2) null_note(&nulls, (uintptr_t)tp);
        if (!proto) null_note(&nulls, (uintptr_t)((const char *)&cd[0] + (cd[0] & ~1)));
        if (nulls.len) { sb_puts(&x, ";nullref="); sb_puts(&x, nb); }
    }
    if (nulltype) { o_fail(o, nulltype == 1 ? "NULLTYPE" : "NULLCLASS", "conforming type is NULL at run time"); return; }
    if (!proto) { o_fail(o, "NULLPROTO", "protocol descriptor is NULL at run time"); return; }
    if (flags & (1u << 18)) { o_skip(o, 1); return; }
    if (d) {
        uint32_t fl = (uint32_t)d[0]; unsigned kind = fl & 0x1f;
        if (fl & 0x80) { o_skip(o, 0); return; }
        if (kind < 16 || kind > 18 || !d[3]) { o_skip(o, 1); return; }
        if (failed_has(desc_key(d))) { o_skip(o, 2); return; }
        set_stage("accessor");
        md = ((acc_fn)(uintptr_t)((const char *)&d[3] + d[3]))(0).a;
        if (!md) { o_fail(o, "NULLRESULT", "metadata accessor returned NULL"); return; }
    } else {
        set_stage("objcmeta");
        md = swift_getObjCClassMetadata(cls);
        if (!md) { o_fail(o, "NULLRESULT", "swift_getObjCClassMetadata returned NULL"); return; }
    }
    set_stage("conforms");
    void **wt = (void **)swift_conformsToProtocol(md, proto);
    if (!wt) {
        o_fail(o, "CONFNULL", "swift_conformsToProtocol returned NULL");
        if (flags & (1u << 17)) return;          // generic witness table: needs instantiation arguments
        set_stage("getwt");
        wt = (void **)swift_getWitnessTable(cd, md, NULL);
        if (!wt) return;
    }
    PInfo pi;
    if (!pinfo(proto, &pi)) return;
    const void *amd[48]; int nam = 0;
    char an[100];
    for (uint32_t r = 0; r < pi.nreq; r++) {
        if ((pi.reqs[r].flags & 0xf) != 7) continue;
        assoc_name_at(pi.anames, nam, an, sizeof an);
        // A tagged associated-type witness can point into the app's
        // symbolic typeref section. Decode that case only, never heap slots.
        uintptr_t entry = (uintptr_t)wt[r+1];
        uintptr_t ref = entry & ~(uintptr_t)1;
        if ((entry & 1) && a->typeref && ref >= (uintptr_t)a->typeref &&
            ref - (uintptr_t)a->typeref < a->typeref_sz) {
            long len = mangled_len((const char *)ref, a->typeref + a->typeref_sz, 8192);
            if (len > 0) {
                char raw[1200], nullbuf[800]; SB rendered, nulls;
                sb_init(&rendered, raw, sizeof raw); sb_init(&nulls, nullbuf, sizeof nullbuf);
                set_stage("assoc-ref:%s", an);
                render_mangled(&rendered, (const char *)ref, len, &nulls);
                if (nulls.len) { sb_puts(&x, ";nullref="); sb_puts(&x, nullbuf); }
                sb_puts(&x, ";mn="); fmt_addr(&x, ref, 0);
                sb_printf(&x, ";len=%ld;type=%.1100s", len, raw);
            }
        }
        set_stage("assoc:%s", an);
        pair2 t = swift_getAssociatedTypeWitness(0, wt, md, pi.reqs - 1, &pi.reqs[r]);
        st->assoc_done++;
        if (!t.a && o->r == SURVEY_OK) o_fail(o, "ASSOCNULL", "associated type %s resolved to NULL", an);
        if (nam < 48) amd[nam] = t.a;
        nam++;
    }
    if (!g_aconf) return;
    uint32_t ri = 0;
    for (uint32_t e = 0; e < pi.nsig; e++) {
        if (((uint32_t)pi.sig[3 * e] & 0x1f) != 0 || (pi.sig[3 * e + 2] & 2)) continue;
        while (ri < pi.nreq && (pi.reqs[ri].flags & 0xf) != 0 && (pi.reqs[ri].flags & 0xf) != 8) ri++;
        if (ri >= pi.nreq) break;
        uint32_t r = ri++;
        const char *param = relp(&pi.sig[3 * e + 1]);
        if (!param) continue;
        int is_self = param[0] == 'x' && param[1] == 0;
        if (is_self != ((pi.reqs[r].flags & 0xf) == 0)) { st->aconf_skipped++; break; }   // layout assumption broken
        if (is_self) continue;
        long L = mangled_len(param, param + 4096, 4096);
        if (L <= 0) { st->aconf_skipped++; continue; }
        // subject: "Self.Name" declared by this protocol -> the associated type resolved above; anything else
        // (other protocol, nested) -> let the runtime resolve it in a <Self> context
        const void *sub = NULL;
        size_t n = 0; const char *p = param;
        while (*p >= '0' && *p <= '9' && n < 1000) n = n * 10 + (size_t)(*p++ - '0');
        snprintf(an, sizeof an, "%.*s", (int)(n && n < 90 && p != param ? n : 0), p);
        if (p != param && n && (long)(p - param) + (long)n + 2 <= L && param[L - 2] == 'Q' && param[L - 1] == 'z') {
            const char *q = p + n; long ql = L - 2 - (long)(q - param);
            int own = ql == 0;
            if (ql == 5 && (q[0] == 1 || q[0] == 2)) {
                int32_t rel; memcpy(&rel, q + 1, 4);
                const char *tgt = q + 1 + rel;
                own = (q[0] == 1 ? (const void *)tgt : *(const void *const *)tgt) == proto;
            }
            if (own) { int k = assoc_name_index(pi.anames, p, n); if (k >= 0 && k < 48 && k < nam) sub = amd[k]; }
        }
        if (!sub) {
            set_stage("aconf-subject:%.60s", an);
            const void *args[2] = { md, NULL };
            sub = swift_getTypeByMangledNameInContext2(param, (size_t)L, &cc_generic_context, args).a;
        }
        if (!sub) { st->aconf_skipped++; continue; }
        set_stage("aconf:%.60s", an);
        const void *w = swift_getAssociatedConformanceWitness(wt, md, sub, pi.reqs - 1, &pi.reqs[r]).a;
        st->aconf_done++;
        if (!w && o->r == SURVEY_OK) o_fail(o, "ACONFNULL", "associated conformance of %s is NULL", an);
    }
}

static void item_s4(AppImg *a, uint32_t i, Out *o) {
    const void *rec = a->s4[i]; const char *nm; long len;
    SB x; sb_init(&x, st->cur_aux, sizeof st->cur_aux);
    sb_puts(&x, i < a->ns4_v1 ? "cell=" : "rec="); fmt_addr(&x, (uintptr_t)rec, 0);
    if (i < a->ns4_v1) {
        int64_t v = *(const int64_t *)rec;
        if (v >= 0) { o_skip(o, 1); return; }
        nm = (const char *)rec + (int32_t)v; len = -(long)(v >> 32);
    } else { const int32_t *p = rec; nm = (const char *)p + p[0]; len = p[1]; }
    sb_puts(&x, ";mn="); fmt_addr(&x, (uintptr_t)nm, 0); sb_printf(&x, ";len=%ld", len);
    set_stage("render");
    char nb[1000]; SB nulls; sb_init(&nulls, nb, sizeof nb);
    SB s; sb_init(&s, st->cur_name, sizeof st->cur_name);
    render_mangled(&s, nm, len, &nulls);
    if (nulls.len) { sb_puts(&x, ";nullref="); sb_puts(&x, nb); }
    if (nulls.len && g_skipnullref) { o_fail(o, "NULLREF", "not executed (CC_SURVEY_SKIPNULLREF)"); return; }
    set_stage("resolve");
    pair2 r = swift_getTypeByMangledNameInContext2(nm, (size_t)len, NULL, NULL);
    if (!r.a) {
        if (getenv("CC_SURVEY_PROTO")) protocol_probe(&x,nm,(size_t)len,NULL);
        o_fail(o, "NULLRESULT", "swift_getTypeByMangledNameInContext returned NULL");
    }
}

// -------- fatal signals inside a worker
static const char *signame(int s) {
    switch (s) { case SIGSEGV: return "SIGSEGV"; case SIGBUS: return "SIGBUS"; case SIGTRAP: return "SIGTRAP"; case SIGILL: return "SIGILL";
                 case SIGABRT: return "SIGABRT"; case SIGFPE: return "SIGFPE"; case SIGALRM: return "TIMEOUT"; case SIGSYS: return "SIGSYS"; default: return "SIGNAL"; }
}

static void save_address(int index, uintptr_t address) {
    struct RecordedAddress *f = &st->frames[index];
    int i = img_find(address);
    f->tag[0] = 0;
    if (i < 0) return;
    for (size_t k=0; k<sizeof f->tag; ++k)
        if (!(f->tag[k]=g_img[i].tag[k])) break;
    f->offset = address - (uintptr_t)g_img[i].mh;
}
static uintptr_t restored_address(int index) {
    const struct RecordedAddress *f = &st->frames[index];
    if (!f->tag[0]) return 0;
    uintptr_t result = 0;
    for (int i=0;i<g_nimg;++i) {
        if (strcmp(f->tag,g_img[i].tag)) continue;
        uintptr_t addr = (uintptr_t)g_img[i].mh + f->offset;
        if (result || addr < g_img[i].lo || addr >= g_img[i].hi) return 0;
        result = addr;
    }
    return result;
}

static void on_fatal(int sig, siginfo_t *si, void *uctx) {
    (void)si;
    ucontext_t *uc = uctx;
    uint64_t pc = 0, lr = 0, fp = 0, sp = 0, far = 0;
    if (uc && uc->uc_mcontext) {
        pc = uc->uc_mcontext->__ss.__pc; lr = uc->uc_mcontext->__ss.__lr;
        fp = uc->uc_mcontext->__ss.__fp; sp = uc->uc_mcontext->__ss.__sp;
        far = uc->uc_mcontext->__es.__far;
    }
    st->f_kind = sig == SIGALRM ? K_TIMEOUT : K_SIGNAL; st->f_sig = (uint32_t)sig;
    st->f_pc = pc; st->f_lr = lr; st->f_fp = fp; st->f_sp = sp; st->f_far = far;
    if (uc && uc->uc_mcontext) for (int i = 0; i < 8; i++) st->f_x[i] = uc->uc_mcontext->__ss.__x[i];
    st->f_nbt = 0;
    save_address(0,pc); save_address(1,lr);
    st->f_valid = 1;
    uint64_t f = fp; uint32_t n = 0;
    while (n < MAX_BT && g_stk_hi > 16 && f >= g_stk_lo && f <= g_stk_hi - 16 && !(f & 7)) {
        uint64_t nf = ((const uint64_t *)(uintptr_t)f)[0], ra = ((const uint64_t *)(uintptr_t)f)[1];
        save_address(2+n,ra); st->f_bt[n++] = ra; st->f_nbt = n;
        if (nf <= f) break;
        f = nf;
    }
    if (g_logfd >= 0) (void)write(g_logfd, "[survey-exit]\n", 14);
    _exit(100 + sig);
}

static void install_handlers(void) {
    static char alt[1 << 16];
    stack_t ss; ss.ss_sp = alt; ss.ss_size = sizeof alt; ss.ss_flags = 0;
    sigaltstack(&ss, NULL);
    struct sigaction sa; memset(&sa, 0, sizeof sa);
    sa.sa_sigaction = on_fatal; sa.sa_flags = SA_SIGINFO | SA_ONSTACK;
    sigemptyset(&sa.sa_mask);
    int sigs[] = {SIGSEGV, SIGBUS, SIGTRAP, SIGILL, SIGABRT, SIGFPE, SIGSYS, SIGALRM};
    for (size_t i = 0; i < sizeof sigs / sizeof sigs[0]; i++) sigaction(sigs[i], &sa, NULL);
    pthread_t me = pthread_self();
    g_stk_hi = (uintptr_t)pthread_get_stackaddr_np(me);
    g_stk_lo = g_stk_hi - pthread_get_stacksize_np(me);
}

// Record the missing ABI and terminate this item.
static int survey_missing(const char *sym, pair2 *ret) {
    if (!g_in_worker || !st || !st->cur_active) return 0;
    size_t n = strlen(sym);
    if (st->miss_len + n + 2 < MISS_POOL) { memcpy(st->miss + st->miss_len, sym, n + 1); st->miss_len += (uint32_t)n + 1; }
    st->n_miss++;
    st->f_kind = K_MISSING; st->f_sig = 0; st->f_nbt = 0; st->f_pc = st->f_lr = st->f_far = 0;
    st->f_valid = 1;
    if (g_logfd >= 0) (void)write(g_logfd, "[survey-exit]\n", 14);
    _exit(EXIT_MISSING);
}

static void detail_common(SB *d) {
    if (st->cur_aux[0]) { sb_puts(d, ";"); sb_puts(d, st->cur_aux); }
    if (st->n_miss) {
        sb_puts(d, ";miss=");
        const char *p = st->miss; uint32_t k = 0;
        while (p < st->miss + st->miss_len && k < st->n_miss) { if (k++) sb_puts(d, ","); sb_puts(d, p); p += strlen(p) + 1; }
        if (k < st->n_miss) sb_printf(d, ",+%u more", st->n_miss - k);
    }
    if (st->n_nullcall) {
        static char nb[1400]; SB nulls; sb_init(&nulls, nb, sizeof nb);
        sb_puts(d, ";nullcall=");
        for (uint32_t k = 0; k < st->n_nullcall; k++) { if (k) sb_puts(d, ","); fmt_addr(d, (uintptr_t)st->nullcall[k], 0); scan_code(&nulls, (uintptr_t)st->nullcall[k], 0); }
        if (nulls.len) { sb_puts(d, ";nullgot="); sb_puts(d, nb); }
    }
}

static int pick_cmp(const void *a, const void *b) { uint32_t x = *(const uint32_t *)a, y = *(const uint32_t *)b; return x < y ? -1 : x > y; }
static void pick_prepare(int ui) {
    if (!g_npick || g_upick_unit == ui) return;
    Unit *u = &g_units[ui];
    if (!g_upick) g_upick = malloc(MAX_PICK * sizeof *g_upick);
    g_nupick = 0; g_upick_unit = ui;
    const char *tag = u->app >= 0 ? g_app[u->app].tag : "-";
    for (int i = 0; i < g_npick; i++)
        if (g_pick[i].phase == '0' + u->phase && !strcmp(g_pick[i].tag, tag)) g_upick[g_nupick++] = g_pick[i].idx;
    qsort(g_upick, (size_t)g_nupick, sizeof *g_upick, pick_cmp);
}
static int pick_has(uint32_t idx) {
    int lo = 0, hi = g_nupick - 1;
    while (lo <= hi) { int m = (lo + hi) / 2; if (g_upick[m] == idx) return 1; if (g_upick[m] < idx) lo = m + 1; else hi = m - 1; }
    return 0;
}

static void worker(int ui, uint32_t from, uint32_t to) {
    Unit *u = &g_units[ui];
    g_in_worker = 1;
    install_handlers();
    if (g_errfd >= 0) dup2(g_errfd, 2);
    if (u->phase == 3 || u->phase == 5) failed_hash_build();
    pick_prepare(ui);
    Cnt *c = &st->cnt[ui];
    for (uint32_t i = from; i < to; i++) {
        if (g_npick && !pick_has(i)) { st->item = i + 1; continue; }
        st->cur_unit = (uint32_t)ui; st->cur_item = i; st->cur_key = 0;
        st->cur_name[0] = 0; st->cur_aux[0] = 0; set_stage("start");
        st->n_miss = 0; st->miss_len = 0; st->n_nullcall = 0; st->f_valid = 0;
        st->cur_err_off = g_errfd >= 0 ? (uint64_t)lseek(g_errfd, 0, SEEK_END) : 0;
        st->cur_active = 1;
        alarm(g_timeout);
        static Out o; o.r = SURVEY_OK; o.result = "OK"; o.skipcat = 0; o.detail[0] = 0;
        switch (u->phase) {
            case 0: item_s0(i, &o); break;
            case 1: item_s1(&g_app[u->app], i, &o); break;
            case 2: item_s2(&g_app[u->app], i, &o); break;
            case 3: item_s3(&g_app[u->app], i, &o); break;
            case 4: item_s4(&g_app[u->app], i, &o); break;
            case 5: item_s5(&g_app[u->app], i, &o); break;
        }
        alarm(0);
        st->cur_active = 0;
        static char det[8000]; SB d; sb_init(&d, det, sizeof det);
        if (st->n_miss || st->n_nullcall) {   // trap stubs were stepped over: this process is no longer trustworthy
            c->fail++;
            sb_printf(&d, "completed=1;soft=%s;stage=%s", o.r == R_FAIL ? o.result : "OK", st->cur_stage);
            detail_common(&d);
            if (o.detail[0]) { sb_puts(&d, ";note="); sb_puts(&d, o.detail); }
            row(u, i, st->n_miss ? "MISSING" : "NULLCALL", st->cur_name, det);
            if (u->phase == 2) failed_add(st->cur_key);
            st->item = i + 1;
            if (g_logfd >= 0) (void)write(g_logfd, "[survey-exit]\n", 14);
            _exit(EXIT_TAINT);
        }
        if (o.r == SURVEY_OK) { c->ok++; if (g_verbose) { sb_puts(&d, "ok"); row(u, i, "OK", st->cur_name, det); } }
        else if (o.r == R_FAIL) {
            c->fail++;
            sb_printf(&d, "stage=%s;%s", st->cur_stage, o.detail); detail_common(&d);
            row(u, i, o.result, st->cur_name, det);
            if (u->phase == 2) failed_add(st->cur_key);
        } else {
            if (o.skipcat == 0) c->skip_gen++; else if (o.skipcat == 2) c->skip_dep++; else c->skip_other++;
            if (g_verbose && g_npick) row(u, i, o.skipcat == 0 ? "SKIPGENERIC" : o.skipcat == 2 ? "SKIPDEP" : "SKIP", st->cur_name, "");
        }
        st->item = i + 1;
    }
    g_in_worker = 0;
}

// a worker died inside an item (or left a record): write the row, step over the item
static void harvest(int have_status, int status, int killed) {
    if (!st->cur_active && !st->f_valid) return;
    if (st->cur_unit >= (uint32_t)g_nunits) { slog("harvest: stale unit %u", st->cur_unit); st->cur_active = 0; st->f_valid = 0; return; }
    Unit *u = &g_units[st->cur_unit];
    static char det[8000]; SB d; sb_init(&d, det, sizeof det);
    const char *res = "DIED";
    if (st->f_valid) res = st->f_kind == K_MISSING ? "MISSING" : signame((int)st->f_sig);
    else if (killed) res = "HUNG";
    sb_printf(&d, "stage=%s", st->cur_stage);
    static char nb[1800]; SB nulls; sb_init(&nulls, nb, sizeof nb);
    if (st->f_valid && st->f_kind != K_MISSING) {
        st->f_pc = restored_address(0); st->f_lr = restored_address(1);
        for (uint32_t j=0; j<st->f_nbt; j++) st->f_bt[j] = restored_address(2+j);
        sb_puts(&d, ";pc="); fmt_addr(&d, (uintptr_t)st->f_pc, 1);
        sb_printf(&d, ";far=0x%llx;lr=", (unsigned long long)st->f_far); fmt_addr(&d, (uintptr_t)st->f_lr, 1);
        sb_puts(&d, ";bt=");
        int appf = 0;
        scan_code(&nulls, (uintptr_t)st->f_pc, 1);
        if (app_find((uintptr_t)st->f_pc) < 0) scan_code(&nulls, (uintptr_t)st->f_lr, 0);
        for (uint32_t k = 0; k < st->f_nbt; k++) {
            if (k) sb_puts(&d, ",");
            fmt_addr(&d, (uintptr_t)st->f_bt[k], k < 10);
            if (appf < 6 && app_find((uintptr_t)st->f_bt[k]) >= 0) { appf++; scan_code(&nulls, (uintptr_t)st->f_bt[k], 0); }
        }
        sb_printf(&d, ";x0=0x%llx;x1=0x%llx", (unsigned long long)st->f_x[0], (unsigned long long)st->f_x[1]);
    }
    if (have_status) { if (WIFSIGNALED(status)) sb_printf(&d, ";wsig=%d", WTERMSIG(status)); else sb_printf(&d, ";wexit=%d", WEXITSTATUS(status)); }
    detail_common(&d);
    if (nulls.len) { sb_puts(&d, ";nullgot="); sb_puts(&d, nb); }
    if (g_errfd >= 0) {
        char eb[700]; ssize_t n = pread(g_errfd, eb, sizeof eb - 1, (off_t)st->cur_err_off);
        if (n > 0) { eb[n] = 0; sb_puts(&d, ";stderr="); sb_puts(&d, eb); }
    }
    row(u, st->cur_item, res, st->cur_name, det);
    st->cnt[st->cur_unit].fail++;
    if (u->phase == 2) failed_add(st->cur_key);
    if (st->cur_unit == st->unit && st->item <= st->cur_item) st->item = st->cur_item + 1;
    st->cur_active = 0; st->f_valid = 0;
}

// ------------------------------------------------------------------------------------------------ supervisor
static void note_threads(void) { unsigned t = thread_count(); if (t > st->max_threads) st->max_threads = t; }

static void finish(const char *what, int code) {
    char p[900];
    note_threads();
    snprintf(p, sizeof p, "%s/survey_summary.txt", g_out);
    FILE *f = fopen(p, "w");
    if (f) {
        fprintf(f, "survey %s: launches=%u forks=%u elapsed_ms=%llu mode=%s soft=%d aconf=%d chunk=%u timeout=%us limit=%u picks=%d supervisor_max_threads=%u\n", what,
                st->launches, st->forks, (unsigned long long)(now_ms() - g_t0), g_fork ? "fork" : "relaunch", g_soft, g_aconf, g_chunk, g_timeout, g_limit, g_npick, st->max_threads);
        fprintf(f, "unit\tphase\timage\ttotal\tok\tfail\tskip_generic\tskip_other\tskip_type_failed\tnot_run\tms\n");
        Cnt tot[NPHASE]; memset(tot, 0, sizeof tot);
        for (int i = 0; i < g_nunits; i++) {
            Unit *u = &g_units[i]; Cnt *c = &st->cnt[i];
            uint32_t ran = c->ok + c->fail + c->skip_gen + c->skip_other + c->skip_dep;
            uint32_t notrun = u->count > ran ? u->count - ran : 0;
            fprintf(f, "%d\tS%d\t%s\t%u\t%u\t%u\t%u\t%u\t%u\t%u\t%u\n", i, u->phase, u->app >= 0 ? g_app[u->app].tag : "-", u->count, c->ok, c->fail, c->skip_gen, c->skip_other, c->skip_dep, notrun, c->ms);
            Cnt *t = &tot[u->phase]; t->total += u->count; t->ok += c->ok; t->fail += c->fail; t->skip_gen += c->skip_gen; t->skip_other += c->skip_other; t->skip_dep += c->skip_dep; t->pad += notrun; t->ms += c->ms;
        }
        for (int ph = 0; ph < NPHASE; ph++)
            fprintf(f, "total\tS%d\t*\t%u\t%u\t%u\t%u\t%u\t%u\t%u\t%u\n", ph, tot[ph].total, tot[ph].ok, tot[ph].fail, tot[ph].skip_gen, tot[ph].skip_other, tot[ph].skip_dep, tot[ph].pad, tot[ph].ms);
        fprintf(f, "S3 associated types resolved: %u; associated conformances resolved: %u, not attempted (subject could not be resolved): %u\n", st->assoc_done, st->aconf_done, st->aconf_skipped);
        fprintf(f, "S5 field type names resolved: %u\n", st->fields_done);
        fprintf(f, "failed S2 type descriptors remembered: %u (dropped: %u)\n", st->nfailed, st->failed_dropped);
        fclose(f);
    }
    if (!strcmp(what, "DONE")) st->done = 1;
    status_write(what);
    slog("%s: launches=%u forks=%u elapsed=%llus threads(max)=%u", what, st->launches, st->forks, (unsigned long long)((now_ms() - g_t0) / 1000), st->max_threads);
    _exit(code);
}

static void run_units(int last) {
    while ((int)st->unit < last) {
        int ui = (int)st->unit; Unit *u = &g_units[ui];
        uint64_t t0 = now_ms();
        st->cnt[ui].total = u->count;
        slog("unit %d/%d S%d %s: %u items, from %u", ui, g_nunits, u->phase, u->app >= 0 ? g_app[u->app].tag : "-", u->count, st->item);
        while (st->item < u->count) {
            if ((now_ms() - g_t0) / 1000 > g_budget) { st->cnt[ui].ms += (uint32_t)(now_ms() - t0); finish("BUDGET", EXIT_BUDGET); }
            uint32_t from = st->item, to = u->count - from > g_chunk ? from + g_chunk : u->count;
            worker(ui, from, to);
        }
        st->cnt[ui].ms += (uint32_t)(now_ms() - t0);
        Cnt *c = &st->cnt[ui];
        note_threads();
        slog("unit %d done: ok=%u fail=%u skip_generic=%u skip_other=%u skip_type_failed=%u (%llu ms) threads=%u", ui, c->ok, c->fail, c->skip_gen, c->skip_other, c->skip_dep,
             (unsigned long long)(now_ms() - t0), thread_count());
        st->unit = (uint32_t)ui + 1; st->item = 0;
        status_write("RUNNING");
    }
}

static int phase_on(int ph) { return (g_phases >> ph) & 1; }

static void add_units(int app_from, int app_to) {
    static const int order[] = {1, 2, 3, 4, 5};
    for (int k = app_from; k < app_to; k++) {
        AppImg *a = &g_app[k];
        if (g_imgfilter && !strstr(g_imgfilter, a->tag)) continue;
        for (size_t oi = 0; oi < sizeof order / sizeof order[0]; oi++) {
            int ph = order[oi];
            if (!phase_on(ph)) continue;
            uint32_t n = 0;
            if (ph == 1) n = (uint32_t)a->nclasses;
            else if (ph == 2 || ph == 5) n = (uint32_t)(a->ntypes + a->ntypes2);
            else if (ph == 3) n = (uint32_t)a->nproto;
            else { scan_s4(a); n = (uint32_t)a->ns4; }
            if (g_limit && n > g_limit) n = g_limit;
            if (!n || g_nunits >= MAX_UNITS) continue;
            g_units[g_nunits++] = (Unit){ph, k, n};
        }
    }
}

static int s0_filter(const struct dirent *e) { return e->d_name[0] != '.'; }
static void s0_candidates(void) {
    char dir[1000]; snprintf(dir, sizeof dir, "%s/Frameworks", g_bundle);
    struct dirent **list = NULL;
    int n = scandir(dir, &list, s0_filter, alphasort);
    g_ns0 = 0;
    for (int i = 0; i < n; i++) {
        const char *nm = list[i]->d_name; size_t l = strlen(nm); char path[600];
        path[0] = 0;
        if (l > 10 && !strcmp(nm + l - 10, ".framework")) snprintf(path, sizeof path, "%s/%s/%.*s", dir, nm, (int)(l - 10), nm);
        else if (l > 6 && !strcmp(nm + l - 6, ".dylib")) snprintf(path, sizeof path, "%s/%s", dir, nm);
        free(list[i]);
        if (!path[0] || access(path, SURVEY_OK)) continue;
        int loaded = 0;
        for (int k = 0; k < g_nlaunch; k++) if (!strcmp(g_app[k].rel, path + g_bundle_len + 1)) loaded = 1;
        if (!loaded && g_ns0 < MAX_S0) snprintf(g_s0_path[g_ns0++], sizeof g_s0_path[0], "%s", path);
    }
    free(list);
}

static void load_extras(void) {
    if (g_extras_loaded) return;
    g_extras_loaded = 1;
    if (st->extras_tries++ >= 2) { slog("extras: the supervisor died twice while loading them: skipped"); return; }
    for (int i = 0; i < g_ns0; i++) {
        if (!st->s0_ok[i]) continue;
        void *h = dlopen(g_s0_path[i], RTLD_NOW | RTLD_GLOBAL);
        slog("supervisor dlopen %s -> %s (threads=%u)", g_s0_path[i] + g_bundle_len + 1, h ? "ok" : dlerror(), thread_count());
    }
    int before = g_napp;
    images_scan(0);
    add_units(before, g_napp);
    for (int k = before; k < g_napp; k++) slog("extra image %s (%s)", g_app[k].tag, g_app[k].rel);
    st->extras_tries = 0;
}

static uint32_t fnv(uint32_t h, const char *s) { while (s && *s) { h ^= (unsigned char)*s++; h *= 16777619u; } return h; }
static unsigned env_u(const char *k, unsigned def) { const char *v = getenv(k); return v && *v ? (unsigned)strtoul(v, NULL, 0) : def; }

static void pick_load(const char *path) {
    FILE *f = fopen(path, "r");
    if (!f) { slog("pick file %s: cannot open", path); return; }
    g_pick = malloc(MAX_PICK * sizeof *g_pick);
    char line[400];
    while (g_npick < MAX_PICK && fgets(line, sizeof line, f)) {
        char ph[8], tag[44]; unsigned idx;
        if (sscanf(line, "%7s %43s %u", ph, tag, &idx) != 3 || ph[0] != 'S') continue;
        g_pick[g_npick].phase = ph[1]; snprintf(g_pick[g_npick].tag, sizeof g_pick[g_npick].tag, "%s", tag); g_pick[g_npick].idx = idx;
        g_npick++;
    }
    fclose(f);
    slog("pick list: %d items", g_npick);
}

// Run the initializers of this image now: the survey starts from +load (before them) and never returns.
static void survey_boot(void);
static void run_own_initializers(void) {
    Dl_info me;
    if (!dladdr((const void *)&survey_boot, &me) || !me.dli_fbase) { slog("own image not found"); return; }
    const struct mach_header_64 *mh = me.dli_fbase;
    const char *skip = getenv("CC_SURVEY_SKIPINIT");
    if (!skip) skip = "cc_loaded";
    intptr_t slide = 0;
    const struct load_command *lc = (const void *)(mh + 1);
    for (uint32_t i = 0; i < mh->ncmds; i++, lc = (const void *)((const char *)lc + lc->cmdsize))
        if (lc->cmd == LC_SEGMENT_64 && !strncmp(((const struct segment_command_64 *)lc)->segname, "__TEXT", 16))
            slide = (intptr_t)((uintptr_t)mh - ((const struct segment_command_64 *)lc)->vmaddr);
    lc = (const void *)(mh + 1);
    for (uint32_t i = 0; i < mh->ncmds; i++, lc = (const void *)((const char *)lc + lc->cmdsize)) {
        if (lc->cmd != LC_SEGMENT_64) continue;
        const struct segment_command_64 *sg = (const void *)lc;
        const struct section_64 *s = (const void *)(sg + 1);
        for (uint32_t k = 0; k < sg->nsects; k++, s++) {
            unsigned ty = s->flags & 0xff;
            if (ty != S_MOD_INIT_FUNC_POINTERS && ty != 0x16 /* S_INIT_FUNC_OFFSETS */) continue;
            size_t n = ty == 0x16 ? s->size / 4 : s->size / 8;
            for (size_t j = 0; j < n; j++) {
                void (*fn)(void) = ty == 0x16 ? (void (*)(void))((uintptr_t)mh + ((const uint32_t *)(uintptr_t)(s->addr + slide))[j])
                                              : ((void (*const *)(void))(uintptr_t)(s->addr + slide))[j];
                Dl_info di; const char *nm = dladdr((const void *)fn, &di) && di.dli_sname && di.dli_saddr == (void *)fn ? di.dli_sname : "?";
                int sk = !fn || (*skip && strstr(skip, nm[0] == '_' ? nm + 1 : nm) && nm[0] != '?');
                slog("shim initializer %zu/%zu %s: %s", j + 1, n, nm, sk ? "skipped" : "run");
                if (!sk) fn();
            }
        }
    }
}

#include "LibrarySurvey.h"

static void survey_main(int library) {
    g_t0 = now_ms();
    const char *dir = getenv("CC_SURVEY_DIR"), *home = getenv("HOME");
    char statepath[900];
    if (dir && *dir) snprintf(g_out, sizeof g_out, "%s", dir);
    else { snprintf(g_out, sizeof g_out, "%s/tmp", home ? home : "/tmp"); mkdir(g_out, 0755); snprintf(g_out, sizeof g_out, "%s/tmp/cc_out", home ? home : "/tmp"); }
    mkdir(g_out, 0755);
    const char *sp = getenv("CC_SURVEY_STATE");
    if (sp && *sp) snprintf(statepath, sizeof statepath, "%s", sp);
    else if (dir && *dir) snprintf(statepath, sizeof statepath, "%s.state", dir);
    else snprintf(statepath, sizeof statepath, "%s/tmp/cc_survey.state", home ? home : "/tmp");
    char p[900];
    snprintf(p, sizeof p, "%s/survey_log.txt", g_out); g_logfd = open(p, O_WRONLY | O_CREAT | O_APPEND, 0644);
    snprintf(p, sizeof p, "%s/survey.tsv", g_out); g_tsvfd = open(p, O_WRONLY | O_CREAT | O_APPEND, 0644);
    snprintf(p, sizeof p, "%s/survey_stderr.txt", g_out); g_errfd = open(p, O_RDWR | O_CREAT | O_APPEND, 0644);

    g_fork = 0; g_soft = 0; g_aconf = (int)env_u("CC_SURVEY_ACONF", 1);
    g_verbose = (int)env_u("CC_SURVEY_VERBOSE", 0); g_skipnullref = (int)env_u("CC_SURVEY_SKIPNULLREF", 0);
    g_chunk = env_u("CC_SURVEY_CHUNK", 4000); if (!g_chunk) g_chunk = 1;
    g_timeout = env_u("CC_SURVEY_TIMEOUT", 30); g_limit = env_u("CC_SURVEY_LIMIT", 0); g_budget = env_u("CC_SURVEY_BUDGET", 1500);
    const char *ph = getenv("CC_SURVEY_PHASES");
    if (ph && *ph) { g_phases = 0; for (; *ph; ph++) if (*ph >= '0' && *ph < '0' + NPHASE) g_phases |= 1u << (*ph - '0'); }
    g_imgfilter = getenv("CC_SURVEY_IMAGES"); if (g_imgfilter && !*g_imgfilter) g_imgfilter = NULL;
    const char *pick = getenv("CC_SURVEY_PICK");
    char cfgs[500];
    snprintf(cfgs, sizeof cfgs, "v%d fork=%d soft=%d aconf=%d phases=%x limit=%u img=%s pick=%s skipnull=%d", ST_VERSION, g_fork, g_soft, g_aconf, g_phases, g_limit,
             g_imgfilter ? g_imgfilter : "", pick ? pick : "", g_skipnullref);
    uint32_t cfg = fnv(2166136261u, cfgs);

    int fd = open(statepath, O_RDWR | O_CREAT, 0644);
    if (fd < 0) { slog("cannot open state %s (errno %d)", statepath, errno); _exit(2); }
    struct stat sb; fstat(fd, &sb);
    int fresh = sb.st_size != (off_t)sizeof(State);
    if (fresh) { (void)ftruncate(fd, 0); (void)ftruncate(fd, (off_t)sizeof(State)); }
    st = mmap(NULL, sizeof(State), PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    close(fd);
    if (st == MAP_FAILED) { slog("mmap state failed (errno %d)", errno); _exit(2); }
    if (fresh || st->magic != ST_MAGIC || st->version != ST_VERSION || st->cfg != cfg || getenv("CC_SURVEY_RESET")) {
        memset(st, 0, sizeof *st); st->magic = ST_MAGIC; st->version = ST_VERSION; st->cfg = cfg;
    }
    st->launches++;
    slog("launch %u: %s; resume unit=%u item=%u", st->launches, cfgs, st->unit, st->item);
    if (st->done) { slog("already done"); status_write("DONE"); _exit(0); }

    slog("threads before the shim initializers: %u", thread_count());
    run_own_initializers();
    pair2 warm = swift_getTypeByMangledNameInContext2("Si", 2, NULL, NULL);
    slog("runtime check: Si -> %s; threads=%u", warm.a == (const void *)&cc_int_metadata ? "Swift.Int ok" : "UNEXPECTED", thread_count());
    if (warm.a != (const void *)&cc_int_metadata) { status_write("BROKEN"); _exit(4); }

    const void *testargs[] = { &cc_int_metadata, NULL };
    if (swift_getTypeByMangledNameInContext2("x", 1, &cc_generic_context, testargs).a != &cc_int_metadata) {
        slog("Self context did not resolve; turning off inherited subject probing");
        g_aconf = 0;
    }
    images_scan(1);
    note_threads();
    slog("images: %d loaded, %d in the app bundle", g_nimg, g_napp);
    g_nunits = 0;
    if (library) {
        if (!library_selection()) { status_write("BROKEN_SELECTION"); _exit(4); }
    } else {
        if (pick && *pick) pick_load(pick);
        add_units(0, g_nlaunch);
        s0_candidates();
    }
    g_s0_unit = -1;
    if (phase_on(0) && g_ns0 && g_nunits < MAX_UNITS) { g_s0_unit = g_nunits; g_units[g_nunits++] = (Unit){0, -1, (uint32_t)g_ns0}; }
    int stage1_end = g_nunits;
    if ((int)st->unit >= stage1_end && g_s0_unit >= 0) load_extras();

    snprintf(p, sizeof p, "%s/survey_images.txt", g_out);
    FILE *f = fopen(p, "w");
    if (f) {
        for (int k = 0; k < g_napp; k++) {
            AppImg *a = &g_app[k];
            fprintf(f, "%s\t%s\tclasses=%zu\ttypes=%zu\ttypes2=%zu\tconformances=%zu\ts4_v1=%zu\ts4_v2=%zu\ttyperef=%zu\tbinds=%zu\t%s\n", a->tag, a->rel, a->nclasses, a->ntypes, a->ntypes2,
                    a->nproto, a->ns4_v1, a->ns4 - a->ns4_v1, a->typeref_sz, a->nbind, k < g_nlaunch ? "launch" : "dlopen");
        }
        for (int i = 0; i < g_ns0; i++) fprintf(f, "S0\t%s\n", g_s0_path[i] + g_bundle_len + 1);
        fclose(f);
    }
    gptc_missing_hook = survey_missing;
    if (!g_fork && g_errfd >= 0) dup2(g_errfd, 2);
    if (st->launches > 1) harvest(0, 0, 0);      // relaunch mode: the previous process died inside an item
    if (getenv("CC_SURVEY_REPORT_ONLY")) finish("PARTIAL", EXIT_BUDGET);
    status_write("RUNNING");
    run_units(stage1_end);
    if (g_s0_unit >= 0) { load_extras(); run_units(g_nunits); }
    finish("DONE", 0);
}

static void survey_boot(void) {
    const char *e = getenv("CC_SURVEY");
    if (getenv("CC_SURVEY_LIBRARY") && (!e || strcmp(e, "1library"))) _exit(4);
    if (!e || !*e || *e == '0') return;
    survey_main(!strcmp(e, "1library"));
}

@interface GPTCSurveyBoot : NSObject
@end
@implementation GPTCSurveyBoot
+ (void)load { survey_boot(); }
@end
#endif
