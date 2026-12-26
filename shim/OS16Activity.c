// A client can both compare a case tag and pass it to the enum value
// witness to construct that case. Always use a valid installed tag.
// An activity whose content is out of date is still active on 16.0/16.1.
#include <dlfcn.h>
#include <stdint.h>

extern const uint32_t cc16_activity_active __asm__("_$s11ActivityKit0A5StateO6activeyA2CmFWC");
uint32_t cc16_activity_stale __asm__("_$s11ActivityKit0A5StateO5staleyA2CmFWC");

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
