// Give compiler-emitted static arrays a real element type.
//
// Adapted from px86-dev/Encore-Lite shims/mobile/StaticArrays.c at 45d16b3 (GPL-3.0). Changes: tools/patch_bin.py binds the
// class word of these objects to iOS 16's __EmptyArrayStorage, so that is what is looked for; only images that load this
// library are read; only the __DATA_CONST,__const and __DATA,__const / __data sections; pages are made writable once.
//
// Swift 6 emits array literals of constants (["a", "b"], [1, 2, 3]) as statically initialized objects whose class is the
// non-generic __StaticArrayStorage, which iOS 16 lacks. Ordinary array operations never look at the class, but bridging to
// NSArray (JSON, UserDefaults, notifications, ...) asks the storage object itself to bridge its elements, and the empty
// storage has none: the NSArray says it has two elements and ends the app when one is read.
//
// At image load, find each static array object, infer its element type from its contents (String, Int, Double or Float;
// anything else is left alone) and point its class at the matching _ContiguousArrayStorage<Element>.
#include <TargetConditionals.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <mach-o/loader.h>
#include <mach/mach.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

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

static bool isStringArray(const uint64_t *elements, uint64_t count) {
    for (uint64_t i = 0; i < count; i++)
        if (!looksLikeString(elements + 2 * i)) return false;
    return true;
}

static ElementKind numericKind(const uint64_t *elements, uint64_t count) {
    bool anyNonzero = false, allDouble = true, allSmallInt = true;
    for (uint64_t i = 0; i < count; i++) {
        const uint64_t v = elements[i];
        if (!v) continue;
        anyNonzero = true;
        const unsigned exponent = (unsigned)((v >> 52) & 0x7ff);
        if (exponent < 0x3b0 || exponent > 0x440) allDouble = false;
        const int64_t signedValue = (int64_t)v;
        if (signedValue > (1LL << 47) || signedValue < -(1LL << 47)) allSmallInt = false;
    }
    if (anyNonzero && allDouble) return kDouble;
    if (allSmallInt) return kInt;
    return kUnknown;
}

// Elements of 4 bytes, for arrays numericKind does not know. All are plausible Floats, the padding is zero, and a pointer
// follows (the next static object): the elements of an array of points or other structures would go on there.
static bool isFloatArray(const uint64_t *elements, uint64_t count, uint64_t wordsLeft) {
    const uint64_t words = (count + 1) / 2;
    if (words >= wordsLeft) return false;
    const uint32_t *values = (const uint32_t *)elements;
    bool anyNonzero = false;
    for (uint64_t i = 0; i < count; i++) {
        if (!values[i]) continue;
        const unsigned exponent = (values[i] >> 23) & 0xff;
        if (exponent < 0x60 || exponent > 0x98) return false;
        anyNonzero = true;
    }
    if (!anyNonzero || ((count & 1) && values[count])) return false;
    return elements[words] >= 0x100000000ULL && elements[words] < (1ULL << 40);
}

static bool makeWritable(void *address) {
    static uintptr_t last;
    const uintptr_t page = (uintptr_t)address & ~(uintptr_t)(vm_page_size - 1);
    if (page == last) return true;
    if (vm_protect(mach_task_self(), page, vm_page_size, false, VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY)) return false;
    last = page;
    return true;
}

typedef struct { unsigned seen, typed[kKinds]; } Counts;
static void retypeSection(uint64_t *words, size_t nwords, const void *const meta[kKinds], Counts *counts) {
    for (size_t i = 0; i + kHeaderWords <= nwords; i++) {
        if (words[i] != (uint64_t)(uintptr_t)emptyStorage) continue;
        const uint64_t refcount = words[i + 1], count = words[i + 2], capacity = words[i + 3] >> 1;
        if (!isImmortal(refcount) || count == 0 || count > capacity || capacity > (1u << 24)) continue;
        counts->seen++;
        const uint64_t *elements = words + i + kHeaderWords;
        const size_t left = nwords - i - kHeaderWords;
        ElementKind kind = kUnknown;
        if (count * 2 <= left && isStringArray(elements, count)) kind = kString;
        else if (count <= left) kind = numericKind(elements, count);
        if (kind == kUnknown && isFloatArray(elements, count, left)) kind = kFloat;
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
            if (strncmp(sect[s].sectname, "__const", 16) && strncmp(sect[s].sectname, "__data", 16)) continue;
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
}

#if TARGET_OS_SIMULATOR
// For T_Redirect16.swift: the class word of a hand-made static array, before and after.
void cc16_test_empty_class(uint64_t *word) { *word = (uint64_t)(uintptr_t)emptyStorage; }
void cc16_test_retype(uint64_t *words, size_t count) { Counts c = {0}; retypeSection(words, count, storages(), &c); }
#endif
