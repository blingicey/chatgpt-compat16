#include <stdint.h>
#include <string.h>
#include <stdio.h>
#include <TargetConditionals.h>

extern const uint32_t g16_shape[] __asm__("_$s7SwiftUI5ShapeMp");
extern const void *const *swift_conformsToProtocol(const void *, const void *);

#if TARGET_OS_SIMULATOR
#include <dlfcn.h>
#include <stdlib.h>

extern const uint32_t g16_animatable[] __asm__("_$s7SwiftUI10AnimatableMp");
extern const uint32_t g16_view[] __asm__("_$s7SwiftUI4ViewMp");
extern const void *cc_border_original_metadata(void);
#endif

#if TARGET_OS_SIMULATOR && defined(CC_BORDER_TEST)
// No manual registration or slot copying. GPTCompat16Conf emits all three
// conformances, including the private storage required for associated types.
const void *const *cc_border_witness(void) {
    return swift_conformsToProtocol(cc_border_original_metadata(), g16_shape);
}

int32_t cc_border_registration(void) {
    const void *original = cc_border_original_metadata();
    const void *const *wt = cc_border_witness();
    if (!wt || !wt[0] || g16_shape[4] != 5) return -1;
    // Verify that the linker's public alias is the very same descriptor Swift
    // uses for dynamic casts, and comes from this image.
    void *mc = dlsym(RTLD_DEFAULT, "$s7SwiftUI17ButtonBorderShapeVAA0E0AAMc");
    Dl_info shim, info;
    if (wt[0] != mc || !dladdr(mc, &info) || !dladdr((const void *)cc_border_witness, &shim) ||
        info.dli_fbase != shim.dli_fbase) return -2;
    for (unsigned i = 1; i <= 5; ++i) if (!wt[i]) return -3;
    if (wt[1] != swift_conformsToProtocol(original, g16_animatable) ||
        wt[2] != swift_conformsToProtocol(original, g16_view)) return -4;
    return 1;
}
#else
extern const void *g16_border_renderer_metadata(void);
extern const void *g16_border_wp[64];
#if TARGET_OS_SIMULATOR
const void *const *cc_border_witness(void) { return g16_border_wp; }
extern const char g16_border_type __asm__("_$s7SwiftUI17ButtonBorderShapeVMn");
typedef void (*RegisterConformances)(const int32_t *, const int32_t *);

// swift_registerProtocolConformances keeps the range alive for subsequent
// lookups. This is intentionally NOT an entry in __swift5_proto. Wait for
// verified metadata and all of the slots before registering this one Mc.
static int32_t g16_border_record;
static int32_t g16_registration;
int32_t cc_border_registration(void) { return g16_registration; }

static int32_t g16_try_register_border(uint32_t n, const void *renderer) {
    const int32_t *mc = g16_border_wp[0];
    if (!mc || mc[3] != 8 || !(mc[0] & 1) || !mc[1] || !mc[2]) return -1;
    const void *const *proto = (const void *)((const char *)&mc[0] + (mc[0] & ~1));
    const void *const *type = (const void *)((const char *)&mc[1] + mc[1]);
    if (*proto != g16_shape || *type != &g16_border_type ||
        (const void *)((const char *)&mc[2] + mc[2]) != g16_border_wp) return -2;
    for (uint32_t i = 1; i <= n; ++i) if (!g16_border_wp[i]) return -3;
    const void *original = cc_border_original_metadata();
    if (!original) return -4;
    const void *const *existing = swift_conformsToProtocol(original, g16_shape);
    if (existing) return existing == g16_border_wp ? 1 : 2;
    const void *const *origAnim = swift_conformsToProtocol(original, g16_animatable);
    const void *const *renderAnim = swift_conformsToProtocol(renderer, g16_animatable);
    const void *const *origView = swift_conformsToProtocol(original, g16_view);
    const void *const *renderView = swift_conformsToProtocol(renderer, g16_view);
    unsigned animSlot = 0, viewSlot = 0;
    for (uint32_t i = 1; i <= n; ++i) {
        if (g16_border_wp[i] == renderAnim) animSlot = i;
        if (g16_border_wp[i] == renderView) viewSlot = i;
    }
    fprintf(stderr, "[GPTCompat16][border] anim=%d slot=%u view=%d slot=%u\n",
            origAnim != NULL, animSlot, origView != NULL, viewSlot);
    if (!origAnim || !animSlot) return -8;
    g16_border_wp[animSlot] = origAnim;
    if (origView && viewSlot) g16_border_wp[viewSlot] = origView;
    RegisterConformances add = (RegisterConformances)dlsym(RTLD_DEFAULT, "swift_registerProtocolConformances");
    if (!add) return -5;
    intptr_t rel = (intptr_t)mc - (intptr_t)&g16_border_record;
    if (!rel || rel < INT32_MIN || rel > INT32_MAX || (rel & 3)) return -6;
    g16_border_record = (int32_t)rel;
    add(&g16_border_record, &g16_border_record + 1);
    return swift_conformsToProtocol(original, g16_shape) == g16_border_wp ? 1 : -7;
}
#endif

__attribute__((constructor)) static void g16_initialize_border(void) {
    const void *md = g16_border_renderer_metadata();
    const void *const *wt = md ? swift_conformsToProtocol(md, g16_shape) : NULL;
    const uint32_t n = g16_shape[4];
    if (!wt || !n || n > 63) {
        fprintf(stderr, "[GPTCompat16] ButtonBorderShape: incompatible Shape table (%u)\n", n);
        return;
    }
    // Preserve our real ButtonBorderShape Mc in slot zero.
    memcpy(g16_border_wp + 1, wt + 1, n * sizeof(void *));
#if TARGET_OS_SIMULATOR
    const char *option = getenv("CC_BORDER_REGISTER");
    if (option && !strcmp(option, "1")) {
        g16_registration = g16_try_register_border(n, md);
        fprintf(stderr, "[GPTCompat16][border] registration=%d slots=%u\n", g16_registration, n);
    }
#endif
}
#endif
