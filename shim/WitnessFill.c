// Fill exported copies of SwiftUI protocol witness tables (WP) at load time.
// The app references e.g. "protocol witness table for TabBarOnlyTabViewStyle : TabViewStyle" as a static
// table. Our stand-in conformance (to a protocol of another, resilient module) only has a runtime-instantiated
// table, so build/wp.s (from tools/aliases.py) exports a 512-byte buffer under the target name and lists
// { buffer, our conformance descriptor } in gptc_wp_table. We look up the runtime table and copy it in.
#include <stdint.h>
#include <stddef.h>
#include <string.h>
#include <stdio.h>
#include <dlfcn.h>
#include <TargetConditionals.h>
#include "SafetyNet.h"

typedef struct { void *wp; const int32_t *mc; } WPEntry;
extern WPEntry gptc_wp_table[];

extern const void *const *swift_conformsToProtocol(const void *type, const void *proto);

static const void *rel(const int32_t *p) { return *p ? (const char *)p + *p : NULL; }
static const void *relind(const int32_t *p) {
    int32_t o = *p;
    if (!o) return NULL;
    if (o & 1) return *(const void *const *)((const char *)p + (o & ~1));
    return (const char *)p + o;
}

typedef struct { const void *md; uintptr_t state; } MetadataResponse;

static const char *fill(WPEntry *e, uint32_t *slots) {
    const int32_t *mc = e->mc;
    if (!mc) return "no conformance descriptor";
    const uint32_t *proto = relind(&mc[0]);
    if (!proto) return "no protocol descriptor";
    uint32_t kind = ((uint32_t)mc[3] >> 3) & 7;
    const int32_t *desc = rel(&mc[1]);
    if (kind > 1) return "unsupported type reference";
    if (desc && kind == 1) desc = *(const int32_t *const *)desc;
    if (!desc) return "no type descriptor";
    if ((uint32_t)desc[0] & 0x80) return "generic metadata requires arguments";
    *slots = proto[4];
    if (*slots > 63) return "table exceeds 512-byte buffer";
    MetadataResponse (*acc)(uintptr_t) = (MetadataResponse (*)(uintptr_t))rel(&desc[3]);
    if (!acc) return "no metadata accessor";
    MetadataResponse result = acc(0);
    if (!result.md || result.state != 0) return "incomplete metadata";
    const void *const *wt = swift_conformsToProtocol(result.md, proto);
    if (!wt || !wt[0]) return "unresolved conformance";
    memcpy(e->wp, wt, (*slots + 1) * sizeof(void *));
    for (uint32_t j = 1; j <= *slots; ++j) {
        if (!wt[j]) return "null witness slot";
    }
    return NULL;
}

static void fill_entry(WPEntry *e, ptrdiff_t index) {
    uint32_t slots = 0;
    const char *problem = fill(e, &slots);
    if (problem) {
        Dl_info info = {0};
        dladdr(e->wp, &info);
        // Also mirrored to stderr by the consolidated log.
        gptc_log("[witness] #%td %s slots=%u: %s",
                 index, info.dli_sname ?: "unknown", slots, problem);
    }
}

#if TARGET_OS_SIMULATOR
// Reject an isolated descriptor without touching any exported table.
int gptc_test_witness_refusal(void) {
    uintptr_t scratch[64] = { 0 };
    WPEntry invalid = { scratch, NULL };
    fill_entry(&invalid, -1);
    for (unsigned i=0; i<64; ++i) if (scratch[i] != 0) return 0;
    return 1;
}
#endif

__attribute__((constructor)) static void gptc_fill_witness_tables(void) {
    for (WPEntry *e = gptc_wp_table; e->wp; e++) {
        fill_entry(e, e - gptc_wp_table);
    }
}
