// A .tbd establishes the presence of a WC export, not its numeric value.
// Copy the iOS 16 tag at load so enum injection always receives a valid case.
#include <stdint.h>
extern const uint32_t cc_month __asm__("_$s10Foundation8CalendarV9ComponentO5monthyA2EmFWC");
uint32_t cc_leap_month __asm__("_$s10Foundation8CalendarV9ComponentO11isLeapMonthyA2EmFWC");
__attribute__((constructor)) static void cc_calendar_tags(void) { cc_leap_month = cc_month; }
