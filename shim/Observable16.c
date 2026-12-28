// Whether a class is followed by views through what they read of it, for Redirect16.swift. Swift does not let code for
// iOS 16 name the protocol without a check of the system's version, which would say no.
#include <stdbool.h>
extern const void *swift_conformsToProtocol(const void *type, const void *protocol);
extern const char observable[] __asm__("_$s11Observation10ObservableMp");
bool cc16_is_observable(const void *type) { return swift_conformsToProtocol(type, observable) != 0; }
