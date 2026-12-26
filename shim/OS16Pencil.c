#include <stdint.h>

// Enum tags for cases of a resilient Swift enum are loaded through data
// symbols. Use the installed PencilKit's bitmap tag, never a guessed index.
extern const uint32_t bitmap __asm__("_$s9PencilKit12PKEraserToolV10EraserTypeO6bitmapyA2EmFWC");
uint32_t fixed_bitmap __asm__("_$s9PencilKit12PKEraserToolV10EraserTypeO16fixedWidthBitmapyA2EmFWC");
__attribute__((constructor)) static void os16_eraser_tag(void) { fixed_bitmap = bitmap; }
