#include <stdint.h>
#include <string.h>
#include <stdio.h>

extern const void *g16_border_renderer_metadata(void);
extern const void *g16_border_wp[64];
extern const uint32_t g16_shape[] __asm__("_$s7SwiftUI5ShapeMp");
extern const void *const *swift_conformsToProtocol(const void *, const void *);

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
}
