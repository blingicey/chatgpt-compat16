// Offline arm64 simulator fixture only. No hooks or changes to the app's own views.
// The allocating Swift initializer is required. The ObjC frame/coder initializers
// are not supported by this subclass. The Swift caller takes the retained result.
#import <TargetConditionals.h>
#if TARGET_OS_SIMULATOR && defined(__arm64__)
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#include <dlfcn.h>
#include <mach-o/loader.h>
#include <mach-o/getsect.h>
#include <stdint.h>
#include <string.h>

typedef struct {
    unsigned char uuid[16];
    uint32_t fit, make, dict;
    uint32_t makeStart[4];
} CCEditorImage;

static const CCEditorImage cc_editor_images[] = {
    {{0x41,0xb0,0x78,0x95,0x56,0x08,0x39,0x9f,0x91,0x39,0xfe,0x06,0x45,0xcd,0x5b,0x4f},
     0x76d6cdc, 0x76d475c, 0x76d58dc, {0xaa1e03e2,0x971d1e4c,0xaa0203fe,0xa9047bfd}},
    {{0x8e,0x3f,0xf3,0x48,0xfd,0xc5,0x34,0xee,0xab,0x17,0x86,0xc7,0x7e,0x0d,0x93,0x0c},
     0x7d15d70, 0x7d137b4, 0x7d14968, {0xaa1e03e2,0x973bd8d2,0xaa0203fe,0xa9047bfd}}
};

static const CCEditorImage *cc_editor_image(Class cls, const uint8_t **base) {
    if (!cls || ![cls isSubclassOfClass:UITextView.class]) return NULL;
    IMP fit = class_getMethodImplementation(cls, @selector(sizeThatFits:));
    Dl_info d;
    if (!fit || !dladdr((const void *)fit, &d) || !d.dli_fname ||
        !strstr(d.dli_fname, "/ChatGPT.framework/ChatGPT")) return NULL;
    const struct mach_header_64 *h = d.dli_fbase;
    if (!h || h->magic != MH_MAGIC_64) return NULL;
    const uint8_t *b = (const uint8_t *)h;
    const uint8_t *p = (const uint8_t *)(h+1), *end = p + h->sizeofcmds;
    const uint8_t *uuid = NULL;
    for (uint32_t i = 0; i < h->ncmds; ++i) {
        const struct load_command *lc = (const struct load_command *)p;
        if ((size_t)(end-p) < sizeof *lc || lc->cmdsize < sizeof *lc ||
            lc->cmdsize > (size_t)(end-p)) return NULL;
        if (lc->cmd == LC_UUID && lc->cmdsize >= sizeof(struct uuid_command))
            uuid = ((const struct uuid_command *)p)->uuid;
        p += lc->cmdsize;
    }
    const struct section_64 *text = getsectbynamefromheader_64(h, "__TEXT", "__text");
    if (!uuid || !text) return NULL;
    static const uint32_t dictStart[] = {0xd10143ff,0xa9034ff4,0xa9047bfd,0x910103fd};
    for (size_t i = 0; i < sizeof cc_editor_images / sizeof *cc_editor_images; i++) {
        const CCEditorImage *entry = &cc_editor_images[i];
        // Both CGF images have __TEXT vmaddr zero and make < dict < fit.
        if (!memcmp(uuid, entry->uuid, 16) && text->addr <= entry->make &&
            text->addr + text->size >= entry->fit + 4 &&
            (const uint8_t *)fit == b + entry->fit &&
            !memcmp(b + entry->make, entry->makeStart, sizeof entry->makeStart) &&
            !memcmp(b + entry->dict, dictStart, sizeof dictStart)) {
            *base = b;
            return entry;
        }
    }
    return NULL;
}

static Class cc_editor_class(void) {
    return NSClassFromString(@"ChatGPTMessageInputUI.MessageInputUITextView")
        ?: objc_getClass("_TtC21ChatGPTMessageInputUI22MessageInputUITextView");
}

void *cc_test_create_editor(void) {
    if (![NSThread isMainThread]) return NULL;
    Class cls = cc_editor_class();
    const uint8_t *base;
    const CCEditorImage *image = cc_editor_image(cls, &base);
    if (!image) return NULL;
    // makeUIView passes zero frame, x0=0, x1=1 to the initializing entry.
    // The allocating thunk takes the same arguments plus the metatype in x20.
    typedef void *(*Make)(CGRect, void *, uintptr_t, void * __attribute__((swift_context)))
        __attribute__((swiftcall));
    Make make = (Make)(base + image->make);
    return make(CGRectZero, NULL, 1, (void *)cls);
}

int cc_test_dictation_absent(void *view) {
    if (!view || ![NSThread isMainThread]) return 0;
    Class cls = cc_editor_class();
    if (!cls || ![(id)view isKindOfClass:cls]) return 0;
    const uint8_t *base;
    const CCEditorImage *image = cc_editor_image(cls, &base);
    if (!image) return 0;
    // This getter belongs to the text view, not the representable's Coordinator.
    // Optional<CGFloat> is returned in x0 (payload bits), w1 (low-byte tag).
    typedef struct { uint64_t bits; uint8_t tag; } OptionalHeight;
    typedef OptionalHeight (*Read)(void * __attribute__((swift_context)))
        __attribute__((swiftcall));
    Read read = (Read)(base + image->dict);
    return read(view).tag == 1;
}
#endif
