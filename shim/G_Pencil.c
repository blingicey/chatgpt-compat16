#include <stdint.h>
extern const uint32_t cc_pen __asm__("_$s9PencilKit12PKInkingToolV7InkTypeO3penyA2EmFWC");
uint32_t cc_monoline __asm__("_$s9PencilKit12PKInkingToolV7InkTypeO8monolineyA2EmFWC");
__attribute__((constructor)) static void cc_pencil_tags(void) { cc_monoline = cc_pen; }
