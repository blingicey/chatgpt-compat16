// Fill exported copies of SwiftUI protocol witness tables (WP) at load time.
// The app references e.g. "protocol witness table for TabBarOnlyTabViewStyle : TabViewStyle" as a static
// table. Our stand-in conformance (to a protocol of another, resilient module) only has a runtime-instantiated
// table, so build/wp.s (from tools/aliases.py) exports a 512-byte buffer under the target name and lists
// { buffer, our conformance descriptor } in gptc_wp_table. We look up the runtime table and copy it in.
#include <stdint.h>
#include <string.h>

typedef struct { void *wp; const int32_t *mc; } WPEntry;
__attribute__((weak)) WPEntry gptc_wp_table[1] = {{0, 0}};

extern const void *const *swift_conformsToProtocol(const void *type, const void *proto);

static const void *rel(const int32_t *p) { return (const char *)p + *p; }
static const void *relind(const int32_t *p) {
    int32_t o = *p;
    if (o & 1) return *(const void *const *)((const char *)p + (o & ~1));
    return (const char *)p + o;
}

typedef struct { const void *md; uintptr_t state; } MetadataResponse;

__attribute__((constructor)) static void gptc_fill_witness_tables(void) {
    for (WPEntry *e = gptc_wp_table; e->wp; e++) {
        const int32_t *mc = e->mc;
        const void *proto = relind(&mc[0]);
        uint32_t kind = ((uint32_t)mc[3] >> 3) & 7;     // ConformanceFlags.TypeReferenceKind
        const int32_t *desc;
        if (kind == 0) desc = rel(&mc[1]);
        else if (kind == 1) desc = *(const int32_t *const *)rel(&mc[1]);
        else continue;
        if ((uint32_t)desc[0] & 0x80) continue;             // generic type: accessor needs arguments
        MetadataResponse (*acc)(uintptr_t) = (MetadataResponse (*)(uintptr_t))rel(&desc[3]);
        const void *md = acc(0).md;
        const void *const *wt = swift_conformsToProtocol(md, proto);
        if (!wt) continue;
        uint32_t n = *(const uint32_t *)((const char *)proto + 16);   // ProtocolDescriptor.NumRequirements
        if (n > 63) n = 63;
        memcpy(e->wp, wt, (n + 1) * sizeof(void *));
    }
}
