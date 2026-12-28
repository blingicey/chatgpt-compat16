// Adapted from px86-dev/Encore-Lite shims/missing/runtime/ClassNames.cpp at af53e2a (GPL-3.0).
// Changes: rewritten in C without the Swift runtime headers (metadata and descriptor fields are read at their
// documented ABI offsets), resilient-superclass generic offsets taken from the already computed bounds, any
// layout this file does not recognise is handed to the original namer, simulator test hook added.
//
// The Objective-C runtime asks Swift for the name of a generic Swift class the first time something needs it
// (NSStringFromClass, which UIKit calls for view controllers). The Swift 5.7/5.8 runtimes of iOS 16 build the
// name from the metadata and do not check the result. Two cases lead to a null pointer access:
//  - a generic argument they cannot spell, such as `any Collection<Int>` (extended existential metadata);
//  - a generic parameter without a key argument and without a same-type requirement that says what it is.
//    The runtime puts an empty tuple in its place that the old remangler cannot walk
//    (Demangle.cpp "put in a placeholder", OldRemangler.cpp mangleTuple). Types with parameter packs that were
//    adapted for these runtimes look like this: their descriptor says one parameter, no key argument.
// Newer runtimes make up an "emergency" name. This namer does the same for such classes only and leaves all
// other names alone.
#include <dlfcn.h>
#include <objc/runtime.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdbool.h>
#include <TargetConditionals.h>

enum {
    kKindStruct = 0x200, kKindEnum = 0x201, kKindOptional = 0x202, kKindForeignClass = 0x203,
    kKindOpaque = 0x300, kKindTuple = 0x301, kKindFunction = 0x302,
    kKindExistential = 0x303, kKindMetatype = 0x304, kKindObjCClass = 0x305, kKindExistentialMetatype = 0x306,
    kMaxKind = 0x7FF,
};
enum { kContextClass = 16, kContextStruct = 17, kContextEnum = 18 };

static const void *ccRelative(const void *field) {
    int32_t offset = *(const int32_t *)field;
    return offset ? (const char *)field + offset : NULL;
}

static bool ccNameable(const uintptr_t *type, unsigned depth);

// Generic arguments of a value or class type, in key-argument order.
static bool ccArgumentsNameable(const uintptr_t *type, const uint8_t *description, bool isClass, unsigned depth) {
    if (!description) return true;
    uint32_t flags = *(const uint32_t *)description;
    unsigned kind = flags & 0x1F;
    if (!(flags & 0x80)) return true;                               // not generic
    size_t base;
    long argumentOffset;
    if (isClass) {
        if (kind != kContextClass) return false;
        base = 44;
        if (flags & (1u << (16 + 13))) {                             // resilient superclass
            const intptr_t *bounds = ccRelative(description + 24);
            if (!bounds || !bounds[0]) return false;                 // not computed
            argumentOffset = bounds[0] / (intptr_t)sizeof(void *);
        } else {
            argumentOffset = (long)*(const uint32_t *)(description + 28) - (long)*(const uint32_t *)(description + 32);
        }
    } else {
        if (kind != kContextStruct && kind != kContextEnum) return false;
        base = 28;
        argumentOffset = 2;
    }
    // TypeGenericContextDescriptorHeader: two relative pointers, then NumParams, NumRequirements,
    // NumKeyArguments and Flags (bit 0 type packs, bit 1 conditional ~Copyable, bit 2 values), then one byte per
    // parameter, padded to 4, and the requirements: flags (low 5 bits: the kind), parameter, type.
    const uint8_t *header = description + base + 8;
    uint16_t params = *(const uint16_t *)header;
    uint16_t headerFlags = *(const uint16_t *)(header + 6);
    if ((headerFlags & 5) || params > 64) return false;
    const uint8_t *param = header + 8;
    const uintptr_t *arguments = type + argumentOffset;
    size_t next = 0;
    unsigned given = 0;                                              // parameters that a requirement can give
    const uint8_t *requirement = param + ((params + 3u) & ~3u);
    for (unsigned i = 0; i < *(const uint16_t *)(header + 2); i++)
        given += (*(const uint32_t *)(requirement + 12 * i) & 0x1F) == 1;
    for (unsigned i = 0; i < params; i++) {
        if ((param[i] & 0x7F) != 0) return false;                    // not a type parameter, or an extra argument
        if (!(param[i] & 0x80)) {
            if (!given--) return false;
            continue;
        }
        if (!ccNameable((const uintptr_t *)arguments[next++], depth + 1)) return false;
    }
    return true;
}

static bool ccIsSwiftClass(const uintptr_t *cls) {
    return (cls[4] & 3) != 0;                                        // rodata pointer marks Swift classes
}

static bool ccNameable(const uintptr_t *type, unsigned depth) {
    if (!type) return false;
    if (depth > 100) return false;                                   // the remangler gives up at 1024 nodes deep
    uintptr_t kind = type[0];
    if (kind > kMaxKind) {                                           // isa pointer: class metadata
        const uintptr_t *cls = type;
        while (cls && ccIsSwiftClass(cls) && !cls[8]) cls = (const uintptr_t *)cls[1];   // artificial subclass
        if (!cls || !ccIsSwiftClass(cls)) return true;
        return ccArgumentsNameable(cls, (const uint8_t *)cls[8], true, depth);
    }
    switch (kind) {
    case kKindStruct: case kKindEnum: case kKindOptional:
        return ccArgumentsNameable(type, (const uint8_t *)type[1], false, depth);
    case kKindMetatype: case kKindExistentialMetatype:
        return ccNameable((const uintptr_t *)type[1], depth + 1);
    case kKindTuple: {
        uintptr_t count = type[1];
        if (count > 256) return false;
        for (uintptr_t i = 0; i < count; i++)
            if (!ccNameable((const uintptr_t *)type[3 + 2 * i], depth + 1)) return false;
        return true;
    }
    case kKindFunction: {
        uintptr_t flags = type[1];
        uintptr_t count = flags & 0xFFFF;
        if (!ccNameable((const uintptr_t *)type[2], depth + 1)) return false;
        if (count > 256) return false;
        for (uintptr_t i = 0; i < count; i++)
            if (!ccNameable((const uintptr_t *)type[3 + i], depth + 1)) return false;
        if (flags & 0x10000000) {                                    // a global actor comes last
            const uintptr_t *next = type + 3 + count;
            if (flags & 0x02000000) next += (count + 1) / 2;         // 32 bits of flags per parameter
            if (flags & 0x08000000) next++;                          // the kind of differentiability
            if (!ccNameable((const uintptr_t *)*next, depth + 1)) return false;
        }
        return true;
    }
    case kKindExistential: {
        // Flags and protocol count, then the superclass if there is one.
        uint32_t flags = (uint32_t)type[1];
        return !(flags & 0x40000000) || ccNameable((const uintptr_t *)type[2], depth + 1);
    }
    case kKindForeignClass: case kKindObjCClass:
        return true;
    case kKindOpaque: {
        // The builtin types are the only opaque ones the runtime can spell. The symbol is at the word before.
        Dl_info info;
        return dladdr(type, &info) && info.dli_sname && !strncmp(info.dli_sname, "$sB", 3) &&
               (const uintptr_t *)info.dli_saddr + 1 == type;
    }
    default:         // extended existential, unknown kinds, and foreign references, which Swift 5.7 does not know
        return false;
    }
}

static objc_hook_lazyClassNamer ccOriginalNamer;

static const char *ccClassNamer(Class cls) {
    const uintptr_t *type = (const uintptr_t *)cls;
    if (!ccIsSwiftClass(type) || !type[8]) return ccOriginalNamer(cls);
    if (ccNameable(type, 0)) {
        // No name is a fatal error for the Objective-C runtime.
        const char *usual = ccOriginalNamer(cls);
        if (usual) return usual;
    }
    const uint8_t *description = (const uint8_t *)type[8];
    const char *name = ccRelative(description + 8);
    char *result = NULL;
    // Keep the class's own name in it: code looks for "HostingController" and similar names.
    if (asprintf(&result, "%s_CCGeneric_%016lx", name ? name : "Class", (unsigned long)(uintptr_t)type) < 0)
        return ccOriginalNamer(cls);
    return result;                                                   // owned by the runtime for good
}

__attribute__((constructor)) static void ccInstallClassNamer(void) {
    if (__builtin_available(iOS 17.0, *)) return;                   // Swift 5.9+ names these itself
    objc_setHook_lazyClassNamer(ccClassNamer, &ccOriginalNamer);
}

#if TARGET_OS_SIMULATOR
// Tests: the namer the Swift runtime installed, and whether a class would be renamed.
const char *cc_names_original(Class cls) { return ccOriginalNamer ? ccOriginalNamer(cls) : NULL; }
int cc_names_nameable(Class cls) { return ccNameable((const uintptr_t *)cls, 0); }
bool cc_type_nameable(const void *type) { return ccNameable(type, 0); }
#endif
