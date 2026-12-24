#include <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#include <dlfcn.h>
#include <mach-o/loader.h>
#include <mach-o/nlist.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

typedef struct { void *wp; const int32_t *mc; } WPEntry;
extern WPEntry gptc_wp_table[];
extern const void *g16_border_wp[64];

typedef struct { int tables, slots, bad; } Check;
static int in_image(const void *p) {
    Dl_info info;
    return p && dladdr(p, &info) && info.dli_fbase;
}
static void problem(Check *r, const char *name, unsigned slot, const char *why) {
    ++r->bad;
    fprintf(stderr, "[GPTCompat16][selftest:witness] FAIL %s.%u expected=valid got=%s\n",
            name, slot, why);
}

static void inspect(Check *r, const char *name, const void *const *wt, unsigned cap) {
    ++r->tables;
    if (!in_image(wt) || !in_image(wt[0])) return problem(r, name, 0, "header");
    const int32_t *mc = wt[0];
    if (!mc[0]) return problem(r, name, 0, "null protocol");
    const uint32_t *proto = (const uint32_t *)((const char *)mc + (mc[0] & ~1));
    if (!in_image(proto)) return problem(r, name, 0, "protocol reference");
    if (mc[0] & 1) proto = *(const uint32_t *const *)proto;
    if (!in_image(proto) || proto[3] > 512 || proto[4] > cap)
        return problem(r, name, 0, "protocol or count");
    // The six-word protocol header is followed by 12-byte generic requirements
    // and then 8-byte protocol requirements. Only method/accessor slots must
    // point to code. Base protocol tables may be allocated by the runtime.
    const uint32_t *req = proto + 6 + 3 * proto[3];
    for (uint32_t i = 0; i < proto[4]; i++) {
        ++r->slots;
        unsigned kind = req[2*i] & 15;
        if (!wt[i+1]) problem(r, name, i+1, "NULL");
        else if (kind >= 1 && kind <= 6 && !in_image(wt[i+1]))
            problem(r, name, i+1, "function outside images");
    }
}

// Inspect this dylib's own nlist. A dlsym lookup of the public alias in
// RTLD_DEFAULT may resolve a system-image definition instead of our export.
static void exports(Check *r) {
    Dl_info info;
    if (!dladdr(gptc_wp_table, &info)) return;
    const struct mach_header_64 *h = info.dli_fbase;
    if (!h || h->magic != MH_MAGIC_64) return;
    const struct load_command *lc = (const void *)(h + 1);
    const struct symtab_command *syms = NULL;
    const struct segment_command_64 *link = NULL, *text = NULL;
    for (unsigned i = 0; i < h->ncmds; i++) {
        if (lc->cmd == LC_SYMTAB) syms = (const void *)lc;
        if (lc->cmd == LC_SEGMENT_64) {
            const struct segment_command_64 *seg = (const void *)lc;
            if (strcmp(seg->segname, SEG_LINKEDIT) == 0) link = seg;
            if (strcmp(seg->segname, SEG_TEXT) == 0) text = seg;
        }
        lc = (const void *)((const char *)lc + lc->cmdsize);
    }
    if (!syms || !link || !text) return;
    uintptr_t slide = (uintptr_t)h - text->vmaddr;
    uintptr_t base = slide + link->vmaddr - link->fileoff;
    const struct nlist_64 *list = (const void *)(base + syms->symoff);
    const char *str = (const char *)(base + syms->stroff);
    for (unsigned i = 0; i < syms->nsyms; ++i) {
        const struct nlist_64 *s = list + i;
        if ((s->n_type & (N_STAB|N_EXT|N_TYPE)) != (N_EXT|N_SECT) ||
            s->n_un.n_strx >= syms->strsize) continue;
        const char *name = str + s->n_un.n_strx;
        size_t n = strlen(name);
        if (n > 5 && !strncmp(name, "_$s", 3) && !strcmp(name+n-2, "WP"))
            inspect(r, name, (const void *)(slide+s->n_value), 256);
    }
}

int32_t cc_round_witness(int32_t group, int32_t *tables, int32_t *slots) {
    Check r = {0};
    if (group == 0) {
        for (WPEntry *e = gptc_wp_table; e->wp; ++e) {
            Dl_info info = {0};
            dladdr(e->wp, &info);
            inspect(&r, info.dli_sname ?: "generated", e->wp, 63);
        }
    } else if (group == 1) inspect(&r, "ButtonBorderShape", g16_border_wp, 63);
    else exports(&r);
    *tables = r.tables;
    *slots = r.slots;
    return r.bad;
}
#endif
