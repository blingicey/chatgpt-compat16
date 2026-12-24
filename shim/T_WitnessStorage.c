// Pass 0 links before tools/aliases.py generates wp.s. Keep this weak terminator
// in its own translation unit so the optimizer cannot infer a one-element bound
// in the traversal code. wp.s supplies the strong definition at final link.
#include <stdint.h>
typedef struct { void *wp; const int32_t *mc; } WPEntry;
__attribute__((weak)) WPEntry gptc_wp_table[] = {{0, 0}};
