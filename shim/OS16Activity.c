// A client can both compare a case tag and pass it to the enum value
// witness to construct that case. Always use a valid installed tag.
// An activity whose content is out of date is still active on 16.0/16.1.
#include <dlfcn.h>
#include <stdint.h>

extern const uint32_t cc16_activity_active __asm__("_$s11ActivityKit0A5StateO6activeyA2CmFWC");
uint32_t cc16_activity_stale __asm__("_$s11ActivityKit0A5StateO5staleyA2CmFWC");

// The only Claude import of this getter descriptor is the indirect ID
// of a computed key-path component (MAIN +41de764). Swift compares its
// address. The separate getter at +303ae24 calls the bound dispatch thunk.
// Supply a unique local identity, never an Activity class/vtable entry.
// This is not a protocol requirement descriptor.
const uintptr_t cc16_content_identity
    __asm__("_$s11ActivityKit0A0C7contentAA0A7ContentVy0D5StateQzGvgTq") = 0;

__attribute__((constructor))
static void cc16_activity_tags(void) {
    cc16_activity_stale = cc16_activity_active;
    Dl_info image;
    if (!dladdr(&cc16_activity_active, &image) || !image.dli_fname) return;
    void *kit = dlopen(image.dli_fname, RTLD_LAZY | RTLD_FIRST | RTLD_NOLOAD);
    if (!kit) return;
    const uint32_t *tag = dlsym(kit, "$s11ActivityKit0A5StateO5staleyA2CmFWC");
    if (tag) cc16_activity_stale = *tag;
    dlclose(kit);
}

#include <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#include <stdlib.h>
#include <string.h>

extern void *swift_getKeyPath(const void *pattern, const void *arguments);

static uint32_t cc16_word(const char *p) {
    uint32_t n;
    memcpy(&n, p, sizeof n);
    return n;
}

// MAIN +2e21090 passes the pattern and the two-word generic environment to
// swift_getKeyPath. Check both external properties, their separate getters
// and the identity binding before instantiation. No Activity is constructed.
void *cc16_claude_activity_path(const char *base, const void *type, const void *witness) {
    const char *mode = getenv("CC_CLAUDE_PROBE");
    if (!base || !mode || strcmp(mode, "views") || !type || !witness) return NULL;
    const char *k = base + 0x41de738;
    if (cc16_word(k+0x14) != 0x5c || cc16_word(k+0x18) != 2 || cc16_word(k+0x44) != 4 ||
        cc16_word(k+0x28) != 0x2080002 || cc16_word(k+0x5c) != 0x2080002 ||
        cc16_word(k+0x1c) != 0x75710d || cc16_word(k+0x48) != 0x7570e9 ||
        cc16_word(k+0x2c) != 0x86c19c || cc16_word(k+0x60) != 0x86c248 ||
        cc16_word(k+0x30) != 0xfee5c6bc || cc16_word(k+0x64) != 0xfd48656c ||
        *(const void *const *)(base+0x4a4a900) != &cc16_content_identity ||
        !*(const void *const *)(base+0x4935860) || !*(const void *const *)(base+0x4935868) ||
        !*(const void *const *)(base+0x4a4a8f8) || !*(const void *const *)(base+0x4a4a9e0))
        return NULL;
    const void *args[] = {type, witness};
    return swift_getKeyPath(k, args);
}
#endif
