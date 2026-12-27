#include <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#include <mach-o/dyld.h>
#include <mach-o/getsect.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

// Resolve only the selected, complete non-generic-context type references.
// Never load an image, invoke a code offset or read an account object.
const void *cc_space_type(unsigned offset) {
    if (!getenv("SIMULATOR_DEVICE_NAME") || !getenv("CC_SIM_OFFLINE")) return NULL;
    size_t length;
    switch (offset) {
        case 0xae5144a: case 0xae50f12: case 0xae5114e: case 0xae5be30:
        case 0xae62868: case 0xae50f40: case 0xae50f96: case 0xae5767c:
        case 0xaea1f90: case 0xaea4828:
        case 0xae522e0: case 0xae5194a: case 0xae64800: length = 5; break;
        case 0xae5ba5a: case 0xae51794: length = 22; break;
        case 0xae5ba72: case 0xae517ac: length = 21; break;
        case 0xae57682: length = 12; break;
        case 0xaaca6d8: length = 14; break;
        default: return NULL;
    }
    typedef struct { const void *a, *b; } Lookup;
    extern Lookup swift_getTypeByMangledNameInContext2(const char *, size_t, const void *, const void *const *);
    for (uint32_t i = 0; i < _dyld_image_count(); ++i) {
        const char *name = _dyld_get_image_name(i);
        if (!name || !strstr(name, "/ChatGPT.framework/ChatGPT")) continue;
        const struct mach_header_64 *image = (const void *)_dyld_get_image_header(i);
        if (!image || image->magic != MH_MAGIC_64) continue;
        unsigned long size = 0;
        const uint8_t *refs = getsectiondata(image, "__TEXT", "__swift5_typeref", &size);
        const uint8_t *base = (const uint8_t *)image;
        if (!refs || refs != base + 0xa9396b0 || size != 0xb3ab70 ||
            offset < 0xa9396b0 || offset + length >= 0xa9396b0 + size ||
            base[offset + length] != 0 || (base[offset] != 1 && base[offset] != 2)) return NULL;
        return swift_getTypeByMangledNameInContext2((const char *)base + offset, length, NULL, NULL).a;
    }
    return NULL;
}
#endif
