#include <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#include <stdint.h>
#include <dlfcn.h>

extern const uint32_t g16_shape[] __asm__("_$s7SwiftUI5ShapeMp");
extern const void *const *swift_conformsToProtocol(const void *, const void *);
extern const uint32_t g16_animatable[] __asm__("_$s7SwiftUI10AnimatableMp");
extern const uint32_t g16_view[] __asm__("_$s7SwiftUI4ViewMp");
extern const void *cc_border_original_metadata(void);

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
#endif
