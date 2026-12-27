// Resolve only this library's own function names. Read the immutable link
// tables once at startup, then use no allocator, runtime or dyld call in a
// signal handler. Never interpret registers or application data as strings.
#include <dlfcn.h>
#include <mach-o/loader.h>
#include <mach-o/nlist.h>
#include <stdint.h>
#include <string.h>
#include <TargetConditionals.h>

static const struct nlist_64 *symbols;
static const char *strings;
static uint32_t count, length;
static uintptr_t slide, start, limit;
static uint32_t section;

__attribute__((visibility("hidden")))
void cc_prepare_symbols(void) {
    Dl_info info;
    if (!dladdr(cc_prepare_symbols, &info)) return;
    const struct mach_header_64 *mh = info.dli_fbase;
    if (!mh || mh->magic != MH_MAGIC_64) return;
    const struct symtab_command *table = NULL;
    const struct segment_command_64 *link = NULL;
    const struct load_command *lc = (const void *)(mh + 1);
    uint32_t index = 1;
    for (uint32_t i = 0; i < mh->ncmds; ++i) {
        if (lc->cmd == LC_SYMTAB) table = (const void *)lc;
        if (lc->cmd == LC_SEGMENT_64) {
            const struct segment_command_64 *sg = (const void *)lc;
            if (!strcmp(sg->segname, SEG_LINKEDIT)) link = sg;
            if (!strcmp(sg->segname, SEG_TEXT)) {
                slide = (uintptr_t)mh - sg->vmaddr;
                const struct section_64 *sec = (const void *)(sg + 1);
                for (uint32_t j = 0; j < sg->nsects; ++j) {
                    if (strcmp(sec[j].sectname, SECT_TEXT)) continue;
                    section = index + j;
                    start = sec[j].addr + slide;
                    limit = start + sec[j].size;
                }
            }
            index += sg->nsects;
        }
        lc = (const void *)((const char *)lc + lc->cmdsize);
    }
    if (!link || !table || !section) return;
    uint64_t end = link->fileoff + link->filesize;
    if (table->symoff < link->fileoff || table->stroff < link->fileoff ||
        table->symoff + (uint64_t)table->nsyms * sizeof(*symbols) > end ||
        table->stroff + (uint64_t)table->strsize > end) return;
    uintptr_t base = link->vmaddr + slide - link->fileoff;
    strings = (const char *)(base + table->stroff);
    symbols = (const struct nlist_64 *)(base + table->symoff);
    length = table->strsize;
    count = table->nsyms;
}

__attribute__((visibility("hidden")))
const char *cc_nearest_symbol(uintptr_t pc, uintptr_t *delta) {
    if (pc < start || pc >= limit) return NULL;
    uintptr_t address = pc - slide, best = 0;
    const char *name = NULL;
    for (uint32_t i = 0; i < count; ++i) {
        const struct nlist_64 *s = symbols + i;
        if (s->n_sect != section || (s->n_type & (N_STAB | N_TYPE)) != N_SECT ||
            s->n_value > address || s->n_value < best || s->n_un.n_strx >= length) continue;
        const char *candidate = strings + s->n_un.n_strx;
        if (candidate[0] != '_' || (name && s->n_value == best && !(s->n_type & N_EXT))) continue;
        name = candidate;
        best = s->n_value;
    }
    if (name) *delta = address - best;
    return name;
}

#if TARGET_OS_SIMULATOR
__attribute__((noinline))
int cc_check_symbol(void) {
    uintptr_t delta = 0;
    const char *name = cc_nearest_symbol((uintptr_t)cc_check_symbol, &delta);
    return name && !delta && !strcmp(name, "_cc_check_symbol");
}
#endif
