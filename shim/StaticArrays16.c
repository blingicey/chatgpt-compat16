// Give compiler-emitted static arrays a real element type.
//
// Adapted from px86-dev/Encore-Lite shims/mobile/StaticArrays.c at 45d16b3 (GPL-3.0). Changes: tools/patch_bin.py binds the
// class word of these objects to iOS 16's __EmptyArrayStorage, so that is what is looked for; only images that load this
// library are read; only the __const sections; the check of the
// size, and addresses are not taken for numbers; pages are made writable once.
//
// The elements have to fit before the next such object: most arrays here hold smaller things (enumerations, Int32) or
// structures, and with a wrong type an NSArray would read past them. An array that is not recognized stays as it was.
//
// Swift 6 emits array literals of constants (["a", "b"], [1, 2, 3]) as statically initialized objects whose class is the
// non-generic __StaticArrayStorage, which iOS 16 lacks. Ordinary array operations never look at the class, but bridging to
// NSArray (JSON, UserDefaults, notifications, ...) asks the storage object itself to bridge its elements, and the empty
// storage has none: the NSArray says it has two elements and ends the app when one is read.
//
// At image load, find each static array object, infer its element type from its contents (String, Int, Double or Float;
// anything else is left alone) and point its class at the matching _ContiguousArrayStorage<Element>.
#include <TargetConditionals.h>
#include <dispatch/dispatch.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <mach/mach.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include "SafetyNet.h"

typedef struct { const void *value; size_t state; } MetadataResponse;
extern const char emptyStorage[] __asm__("_$ss19__EmptyArrayStorageCN");
extern const char storageOf[] __asm__("_$ss23_ContiguousArrayStorageCMn");
extern const char stringType[] __asm__("_$sSSN"), intType[] __asm__("_$sSiN"),
                  doubleType[] __asm__("_$sSdN"), floatType[] __asm__("_$sSfN");

enum { kHeaderWords = 4 };
// See __swiftImmortalRefCount in OS16Arc.s; newer compilers write the first form themselves.
static bool isImmortal(uint64_t refcount) { return refcount >> 32 == 0xe0000004 || refcount >> 32 == 0x80000004; }

// Straight from the system: ClaudePack.c has a function of this name for the apps.
static const void *typedStorage(const void *element) {
    void *core = dlopen("/usr/lib/swift/libswiftCore.dylib", RTLD_LAZY | RTLD_NOLOAD);
    MetadataResponse (*generic)(size_t, const void *const *, const void *) __attribute__((swiftcall)) =
        core ? dlsym(core, "swift_getGenericMetadata") : NULL;
    const void *args[1] = {element};
    return generic ? generic(0, args, storageOf).value : NULL;
}

// Swift String literal bits: immortal large (top nibble 8) or small (top nibble 0xE).
static bool looksLikeString(const uint64_t *e) {
    const uint64_t countAndFlags = e[0], object = e[1];
    const unsigned discriminator = (unsigned)(object >> 60);
    if (discriminator == 0x8) {
        const uint64_t pointer = object & 0x0fffffffffffffffULL, count = countAndFlags & 0x0000ffffffffffffULL;
        return pointer > 0x100000000ULL && (countAndFlags >> 60) >= 0x8 && count > 0 && count < (1u << 24);
    }
    return discriminator == 0xE;
}

typedef enum { kUnknown, kString, kInt, kDouble, kFloat, kKinds } ElementKind;

static bool isAddress(uint64_t v) { return v >= 0x100000000ULL && v < (1ULL << 40); }

// The words up to the next static array hold `count` structures of the same size, larger than the `width` words an element
// was taken for: an address then stands at the same place in each of them (or nothing, if it may be missing).
static bool isStructures(const uint64_t *elements, uint64_t count, size_t width, size_t room) {
    const size_t stride = room / count;
    if (count < 2 || room % count || stride <= width) return false;
    for (size_t field = 0; field < stride; field++) {
        bool address = false, other = false;
        for (uint64_t i = 0; i < count; i++) {
            const uint64_t v = elements[i * stride + field];
            if (isAddress(v)) address = true; else if (v) other = true;
        }
        if (address && other) return false;
    }
    return true;
}

// Behind the strings comes the next array, an address, or a description of a closure's context (0, its offset, an address).
// Anything else there belongs to a pair, as in ["timeout": 120000].
static bool isStringArray(const uint64_t *elements, uint64_t count, size_t room) {
    if (count * 2 > room) return false;
    for (uint64_t i = 0; i < count; i++)
        if (!looksLikeString(elements + 2 * i)) return false;
    const uint64_t *next = elements + count * 2;
    const size_t left = room - count * 2;
    return !left || isAddress(next[0]) || (left > 2 && !next[0] && next[1] < 0x1000 && isAddress(next[2]));
}

// A Float someone wrote down, in a word of its own: 20 is 0x41a00000, which nobody means as an Int.
static bool looksLikeFloat(uint64_t v) {
    const unsigned exponent = (unsigned)(v >> 23);
    return exponent >= 0x70 && exponent <= 0x90 && !(v & 0xfff);
}

// `exact`: the elements end where the next static array begins. Without that the words after the first may belong to
// something else, behind an array of smaller elements: then all of those have to look like numbers someone wrote down, and
// an address has to follow. More numbers would be the rest of an array of structures.
static ElementKind numericKind(const uint64_t *elements, uint64_t count, bool exact) {
    bool anyNonzero = false, allDouble = true, allInt = true;
    if (!exact && (count == 1 || !isAddress(elements[count]))) return kUnknown;
    for (uint64_t i = 0; i < count; i++) {
        const uint64_t v = elements[i], fraction = v & ((1ULL << 52) - 1);
        const unsigned exponent = (unsigned)((v >> 52) & 0x7ff);
        const int64_t signedValue = (int64_t)v;
        // An address is above 4 GB, and so is a word with two smaller numbers in it unless the second is zero.
        const int64_t limit = i && !exact ? 1LL << 20 : 1LL << 31;
        if (signedValue >= limit || signedValue < -limit || looksLikeFloat(v)) allInt = false;
        if (!v) { if (i && !exact) allDouble = allInt = false; continue; }
        anyNonzero = true;
        // The top bits with a small number below them are the case of an enumeration, not 2.0000000000000004.
        if (exponent < 0x3b0 || exponent > 0x440 || (fraction && fraction < 1 << 20)) allDouble = false;
    }
    if (anyNonzero && allDouble) return kDouble;
    return allInt ? kInt : kUnknown;
}

// Elements of 4 bytes, for arrays numericKind does not know. All are plausible Floats and the padding is zero. After them
// comes the next array, or an address: the elements of an array of points or other structures would go on there.
static bool isFloatArray(const uint64_t *elements, uint64_t count, size_t room) {
    const uint64_t words = (count + 1) / 2;
    if (words > room) return false;
    const uint32_t *values = (const uint32_t *)elements;
    bool anyNonzero = false;
    for (uint64_t i = 0; i < count; i++) {
        if (!values[i]) continue;
        const unsigned exponent = (values[i] >> 23) & 0xff;
        if (exponent < 0x60 || exponent > 0x98) return false;
        anyNonzero = true;
    }
    if (!anyNonzero || ((count & 1) && values[count])) return false;
    return words == room || (words + 1 == room && !elements[words]) || isAddress(elements[words]);
}

// `room`: words up to the next static array, or to the end of the section.
static ElementKind kindOf(const uint64_t *elements, uint64_t count, size_t room) {
    if (isStringArray(elements, count, room)) return isStructures(elements, count, 2, room) ? kUnknown : kString;
    if (count <= room) {
        const bool exact = room == count || (room == count + 1 && !elements[count]);
        const ElementKind kind = numericKind(elements, count, exact);
        if (kind != kUnknown) return isStructures(elements, count, 1, room) ? kUnknown : kind;
    }
    return isFloatArray(elements, count, room) ? kFloat : kUnknown;
}

// A page that stays read-only leaves its arrays as they were, and the app ends when it hands one to NSArray.
static kern_return_t refusedWhy;
static uintptr_t refusedPage;
static bool installed;
static void sayRefused(void) { gptc_log("static arrays: a page could not be changed (%d, %#lx)", refusedWhy, (unsigned long)refusedPage); }

static bool makeWritable(void *address) {
    static uintptr_t last;
    const uintptr_t page = (uintptr_t)address & ~(uintptr_t)(vm_page_size - 1);
    if (page == last) return true;
    const kern_return_t why = vm_protect(mach_task_self(), page, vm_page_size, false, VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY);
    if (why) {
        if (refusedWhy) return false;
        refusedWhy = why; refusedPage = page;
        // dyld holds its lock here. Of the images that come with the app the constructor below tells as soon as that is over.
        if (installed) dispatch_async(dispatch_get_main_queue(), ^{ sayRefused(); });
        return false;
    }
    last = page;
    return true;
}

typedef struct { unsigned seen, typed[kKinds]; } Counts;
static void retypeSection(uint64_t *words, size_t nwords, const void *const meta[kKinds], Counts *counts) {
    const uint64_t empty = (uint64_t)(uintptr_t)emptyStorage;
    size_t next;
    for (size_t i = 0; i + kHeaderWords < nwords; i = next) {
        if (words[i] != empty) { next = i + 1; continue; }
        for (next = i + kHeaderWords; next < nwords && words[next] != empty; ) next++;
        const uint64_t refcount = words[i + 1], count = words[i + 2], capacity = words[i + 3] >> 1;
        if (!isImmortal(refcount) || count == 0 || count > capacity || capacity > (1u << 24)) { next = i + 1; continue; }
        counts->seen++;
        const ElementKind kind = kindOf(words + i + kHeaderWords, count, next - i - kHeaderWords);
        if (kind == kUnknown || !meta[kind] || !makeWritable(&words[i])) continue;
        words[i] = (uint64_t)(uintptr_t)meta[kind];
        counts->typed[kind]++;
    }
}

static const void *const *storages(void) {
    static const void *meta[kKinds];
    if (!meta[kString]) {
        meta[kInt] = typedStorage(intType);
        meta[kDouble] = typedStorage(doubleType);
        meta[kFloat] = typedStorage(floatType);
        meta[kString] = typedStorage(stringType);
    }
    return meta;
}

static bool loadsThisLibrary(const struct mach_header_64 *mh) {
    const struct load_command *lc = (const void *)(mh + 1);
    for (uint32_t i = 0; i < mh->ncmds; i++, lc = (const void *)((const char *)lc + lc->cmdsize)) {
        if (lc->cmd != LC_LOAD_DYLIB && lc->cmd != LC_LOAD_WEAK_DYLIB) continue;
        const struct dylib_command *dl = (const void *)lc;
        const char *name = strrchr((const char *)lc + dl->dylib.name.offset, '/');
        if (name && !strcmp(name, "/libGPTCompat16.dylib")) return true;
    }
    return false;
}

static void retypeStaticArrays(const struct mach_header *header, intptr_t slide) {
    if (header->magic != MH_MAGIC_64 || header->flags & MH_DYLIB_IN_CACHE) return;
    const struct mach_header_64 *mh = (const void *)header;
    if (!loadsThisLibrary(mh)) return;
    Counts counts = {0};
    const struct load_command *lc = (const void *)(mh + 1);
    for (uint32_t i = 0; i < mh->ncmds; i++, lc = (const void *)((const char *)lc + lc->cmdsize)) {
        if (lc->cmd != LC_SEGMENT_64) continue;
        const struct segment_command_64 *seg = (const void *)lc;
        if (strncmp(seg->segname, "__DATA", 6)) continue;
        const struct section_64 *sect = (const void *)(seg + 1);
        for (uint32_t s = 0; s < seg->nsects; s++) {
            if (strncmp(sect[s].sectname, "__const", 16)) continue;     // where compilers put them
            retypeSection((uint64_t *)(sect[s].addr + slide), sect[s].size / 8, storages(), &counts);
        }
    }
#if TARGET_OS_SIMULATOR
    if (counts.seen) fprintf(stderr, "[GPTCompat16] static arrays=%u string=%u int=%u double=%u float=%u\n",
                             counts.seen, counts.typed[kString], counts.typed[kInt], counts.typed[kDouble], counts.typed[kFloat]);
#endif
}

__attribute__((constructor)) static void installStaticArrayRetyping(void) {
    _dyld_register_func_for_add_image(retypeStaticArrays);
    if (refusedWhy) sayRefused();
    installed = true;
}

#if TARGET_OS_SIMULATOR
// For T_Redirect16.swift: the class word of a hand-made static array, before and after.
void cc16_test_empty_class(uint64_t *word) { *word = (uint64_t)(uintptr_t)emptyStorage; }
void cc16_test_retype(uint64_t *words, size_t count) { Counts c = {0}; retypeSection(words, count, storages(), &c); }
#endif
