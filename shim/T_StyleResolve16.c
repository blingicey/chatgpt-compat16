#include <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#include <mach-o/dyld.h>
#include <mach-o/getsect.h>
#include <stdint.h>
#include <string.h>

typedef struct { const void *a, *b; } cc_pair;
extern const char cc_shape_style __asm__("_$s7SwiftUI10ShapeStyleMp");

// The app's own types that conform to ShapeStyle. -1 without the app's framework.
int cc_probe_app_styles(const void **types, int cap) {
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        const char *n = _dyld_get_image_name(i), *tail = "/ChatGPT.framework/ChatGPT";
        size_t l = n ? strlen(n) : 0, t = strlen(tail);
        if (l < t || strcmp(n + l - t, tail)) continue;
        unsigned long size = 0;
        const int32_t *rec = (const int32_t *)getsectiondata((const struct mach_header_64 *)_dyld_get_image_header(i),
                                                             "__TEXT", "__swift5_proto", &size);
        int found = 0;
        for (unsigned long k = 0; rec && k < size / 4; k++) {
            const int32_t *d = (const int32_t *)((const char *)&rec[k] + rec[k]);
            if (!(d[0] & 1) || *(const void *const *)((const char *)d + (d[0] & ~1)) != &cc_shape_style) continue;
            const int32_t *type = (const int32_t *)((const char *)&d[1] + (d[1] & ~1));
            if (d[3] >> 3 & 7) type = *(const int32_t *const *)type;
            if (type[0] & 0x80) continue;                        // generic
            __attribute__((swiftcall)) cc_pair (*accessor)(uintptr_t) = (void *)((const char *)&type[3] + type[3]);
            if (found < cap) types[found] = accessor(0).a;
            found++;
        }
        return found;
    }
    return -1;
}
#endif
