#include <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#include <stddef.h>

// Self-test tabdescriptor: the metadata an opaque type descriptor resolves to for the given generic arguments
// (metadata pointers, then witness tables), the way the runtime does it for a mangled name in the app.
struct cc_metadata_response { const void *metadata; size_t state; };
extern __attribute__((swiftcall)) struct cc_metadata_response
swift_getOpaqueTypeMetadata(size_t request, const void *arguments, const void *descriptor, unsigned index);

const void *cc_test_opaque_metadata(const void *arguments, const void *descriptor) {
    return swift_getOpaqueTypeMetadata(0, arguments, descriptor, 0).metadata;
}
#endif
