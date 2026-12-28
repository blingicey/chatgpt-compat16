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
#include <stddef.h>
#include <stdint.h>
#include <string.h>

typedef struct {
    unsigned char uuid[16];
    uint32_t fit, make, dict, setter;
    uint32_t makeStart[4];
} CCEditorImage;

static const CCEditorImage cc_editor_images[] = {
    {{0x41,0xb0,0x78,0x95,0x56,0x08,0x39,0x9f,0x91,0x39,0xfe,0x06,0x45,0xcd,0x5b,0x4f},
     0x76d6cdc, 0x76d475c, 0x76d58dc, 0x76d6118, {0xaa1e03e2,0x971d1e4c,0xaa0203fe,0xa9047bfd}},
    {{0x8e,0x3f,0xf3,0x48,0xfd,0xc5,0x34,0xee,0xab,0x17,0x86,0xc7,0x7e,0x0d,0x93,0x0c},
     0x7d15d70, 0x7d137b4, 0x7d14968, 0x7d151bc, {0xaa1e03e2,0x973bd8d2,0xaa0203fe,0xa9047bfd}}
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

static char cc_fixture_owner;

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
    void *editor = make(CGRectZero, NULL, 1, (void *)cls);
    if (editor) objc_setAssociatedObject((id)editor, &cc_fixture_owner, @YES,
                                         OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return editor;
}

int cc_test_dictation_absent(void *view) {
    if (!view || ![NSThread isMainThread]) return 0;
    Class cls = cc_editor_class();
    if (!cls || ![(id)view isKindOfClass:cls] ||
        !objc_getAssociatedObject((id)view, &cc_fixture_owner)) return 0;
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

// updateUIView conditionally sets this optional via the subclass's Swift setter.
// A zero argument requests nil. The only positive values used by the fixture
// are the two limits in MessageInputPartStyle's default initializer.
int cc_test_editor_maximum(void *view, double height) {
    if (!view || ![NSThread isMainThread] ||
        (height != 0 && height != 100 && height != 200)) return 0;
    Class cls = cc_editor_class();
    if (!cls || ![(id)view isKindOfClass:cls] ||
        !objc_getAssociatedObject((id)view, &cc_fixture_owner)) return 0;
    const uint8_t *base;
    const CCEditorImage *image = cc_editor_image(cls, &base);
    static const uint32_t setterStart[] = {0xd10283ff,0x6d0523e9,0xa9065ff8,0xa90757f6};
    if (!image || image->setter <= image->dict || image->setter + sizeof setterStart >= image->fit ||
        memcmp(base + image->setter, setterStart, sizeof setterStart)) return 0;

    // Readback only. Do not bypass the setter's inset and layout handling.
    Ivar field = class_getInstanceVariable(cls, "maximumVisibleTextHeight");
    if (!field) return 0;
    ptrdiff_t offset = ivar_getOffset(field);
    if (offset < 0 || (size_t)offset + 9 > class_getInstanceSize(cls)) return 0;
    uint64_t bits = 0;
    uint8_t tag = height == 0;
    if (!tag) memcpy(&bits, &height, sizeof bits);
    typedef void (*SetHeight)(uint64_t, uint8_t, void * __attribute__((swift_context)))
        __attribute__((swiftcall));
    SetHeight setHeight = (SetHeight)(base + image->setter);
    setHeight(bits, tag, view);
    const uint8_t *value = (const uint8_t *)view + offset;
    return value[8] == tag && (tag || !memcmp(value, &bits, sizeof bits));
}
#endif
