// Only the old-runtime path has to spill registers. Resolve the exact
// system entries once, never through RTLD_DEFAULT (our own exports).
#include <TargetConditionals.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdint.h>

__attribute__((visibility("hidden"))) void *cc_arc16_retain[29];
__attribute__((visibility("hidden"))) void *cc_arc16_release[29];
__attribute__((visibility("hidden"))) void *cc_arc16_abort;

static void *core(void) {
    return dlopen("/usr/lib/swift/libswiftCore.dylib", RTLD_FIRST | RTLD_NOLOAD | RTLD_LAZY);
}
static int valid_register(unsigned i) {
    return (i >= 1 && i <= 15) || (i >= 19 && i <= 28);
}
static void *entry(void *h, int release, unsigned i) {
    char name[32];
    snprintf(name, sizeof name, "swift_%s_x%u", release ? "release" : "retain", i);
    return dlsym(h, name);
}

__attribute__((constructor))
static void resolve_arc16(void) {
    void *h = core();
    if (h) {
        for (unsigned i = 1; i <= 28; i++) {
            if (!valid_register(i)) continue;
            cc_arc16_retain[i] = entry(h, 0, i);
            cc_arc16_release[i] = entry(h, 1, i);
        }
    }
    h = dlopen("/usr/lib/libc++.1.dylib", RTLD_FIRST | RTLD_NOLOAD | RTLD_LAZY);
    if (h) cc_arc16_abort = dlsym(h, "_ZNSt3__122__libcpp_verbose_abortEPKcz");
}

#if TARGET_OS_SIMULATOR
#include <string.h>

// Call the exported Swift stub as the compiler does. x0 carries a
// separate marker object and only xN carries the requested reference.
typedef struct { void *x[30]; uint64_t q[4]; } Registers;
extern uintptr_t swift_retainCount(void *);
extern void cc_arc16_call(void *fn, Registers *r);
__asm__(
    ".text\n.p2align 2\n.private_extern _cc_arc16_call\n_cc_arc16_call:\n"
    "stp x29,x30,[sp,#-112]!\nmov x29,sp\n"
    "stp x19,x20,[sp,#16]\nstp x21,x22,[sp,#32]\nstp x23,x24,[sp,#48]\n"
    "stp x25,x26,[sp,#64]\nstp x27,x28,[sp,#80]\nstr x1,[sp,#96]\n"
    "mov x16,x0\nmov x17,x1\n"
    "ldp x0,x1,[x17]\nldp x2,x3,[x17,#16]\nldp x4,x5,[x17,#32]\nldp x6,x7,[x17,#48]\n"
    "ldp x8,x9,[x17,#64]\nldp x10,x11,[x17,#80]\nldp x12,x13,[x17,#96]\nldp x14,x15,[x17,#112]\n"
    "ldp x19,x20,[x17,#152]\nldp x21,x22,[x17,#168]\nldp x23,x24,[x17,#184]\n"
    "ldp x25,x26,[x17,#200]\nldp x27,x28,[x17,#216]\nldp q0,q31,[x17,#240]\n"
    "blr x16\nldr x17,[sp,#96]\n"
    "stp x0,x1,[x17]\nstp x2,x3,[x17,#16]\nstp x4,x5,[x17,#32]\nstp x6,x7,[x17,#48]\n"
    "stp x8,x9,[x17,#64]\nstp x10,x11,[x17,#80]\nstp x12,x13,[x17,#96]\nstp x14,x15,[x17,#112]\n"
    "stp x19,x20,[x17,#152]\nstp x21,x22,[x17,#168]\nstp x23,x24,[x17,#184]\n"
    "stp x25,x26,[x17,#200]\nstp x27,x28,[x17,#216]\nstp q0,q31,[x17,#240]\n"
    "ldp x19,x20,[sp,#16]\nldp x21,x22,[sp,#32]\nldp x23,x24,[sp,#48]\n"
    "ldp x25,x26,[sp,#64]\nldp x27,x28,[sp,#80]\nldp x29,x30,[sp],#112\nret\n");

int cc_arc16_check(void *object, void *marker, uint64_t *out) {
    Dl_info info;
    if (!dladdr(cc_arc16_check, &info)) return -1;
    void *ours = dlopen(info.dli_fname, RTLD_FIRST | RTLD_NOLOAD | RTLD_LAZY);
    void *sys = core();
    if (!ours || !sys) return -2;
    uintptr_t *empty = dlsym(sys, "_swiftEmptyArrayStorage");
    out[0] = (uintptr_t)dlsym(ours, "_swiftImmortalRefCount");
    out[1] = (uintptr_t)dlsym(sys, "_swiftImmortalRefCount");
    out[2] = empty ? empty[1] : 0;
    out[3] = !!cc_arc16_abort;
    out[4] = !!dlsym(ours, "_ZNSt3__122__libcpp_verbose_abortEPKcz");
    out[5] = 0;
    for (unsigned i = 1; i <= 28; i++) {
        if (!valid_register(i)) continue;
        uintptr_t base = swift_retainCount(object);
        for (int release = 0; release <= 1; release++) {
            void *fn = entry(ours, release, i);
            void *native = entry(sys, release, i);
            if (!fn || fn == native || native != (release ? cc_arc16_release[i] : cc_arc16_retain[i]))
                return 100 + i;
            if (native) out[5]++;
            Registers before = {.q = {11,22,33,44}};
            before.x[0] = marker;
            before.x[i] = object;
            Registers after = before;
            cc_arc16_call(fn, &after);
            if (swift_retainCount(object) != base + !release) return 200 + i;
            // Retain returns the selected object. Release has no result.
            // The old runtime path also preserves the remaining live inputs.
            if (!release) {
                if (after.x[0] != object) return 300 + i;
                before.x[0] = object;
            }
            if (!native && memcmp(&before, &after, sizeof before)) return 400 + i;
        }
    }
    return 0;
}
#endif
