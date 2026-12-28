#import <TargetConditionals.h>
#if TARGET_OS_SIMULATOR && defined(__arm64__)
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <dlfcn.h>
#include <mach-o/getsect.h>
#include <stdint.h>
#include <string.h>

// Select the synchronous request parser called by SedimentProtocol at
// +0x65da130, before the asynchronous file lookup. No method replacement,
// URLSession, user data or transport. Reject any other framework build.
const void *cc_sediment_parser(void) {
    Class cls = objc_getClass("_TtC20FileServiceTransport16SedimentProtocol");
    if (!cls || ![cls isSubclassOfClass:NSURLProtocol.class]) return NULL;
    Method accept = class_getClassMethod(cls, @selector(canInitWithRequest:));
    Method start = class_getInstanceMethod(cls, @selector(startLoading));
    Dl_info info;
    if (!accept || !start || !dladdr((const void *)method_getImplementation(accept), &info)
        || !info.dli_fname || !strstr(info.dli_fname, "/ChatGPT.framework/ChatGPT")) return NULL;
    const struct mach_header_64 *h = info.dli_fbase;
    if (!h || h->magic != MH_MAGIC_64) return NULL;
    const uint8_t *base = (const uint8_t *)h, *p = (const uint8_t *)(h + 1);
    const uint8_t *end = p + h->sizeofcmds, *uuid = NULL;
    for (uint32_t i = 0; i < h->ncmds; ++i) {
        const struct load_command *lc = (const struct load_command *)p;
        if ((size_t)(end - p) < sizeof *lc || lc->cmdsize < sizeof *lc ||
            lc->cmdsize > (size_t)(end - p)) return NULL;
        if (lc->cmd == LC_UUID && lc->cmdsize >= sizeof(struct uuid_command))
            uuid = ((const struct uuid_command *)p)->uuid;
        p += lc->cmdsize;
    }
    static const uint8_t expected[] = {
        0x8e,0x3f,0xf3,0x48,0xfd,0xc5,0x34,0xee,0xab,0x17,0x86,0xc7,0x7e,0x0d,0x93,0x0c
    };
    const struct section_64 *code = getsectbynamefromheader_64(h, "__TEXT", "__text");
    if (!uuid || memcmp(uuid, expected, sizeof expected) || !code || code->addr > 0x65d6fa8
        || code->addr + code->size < 0x65e14b4
        || (const uint8_t *)method_getImplementation(accept) != base + 0x65d9a28
        || (const uint8_t *)method_getImplementation(start) != base + 0x65da5cc) return NULL;
    static const uint32_t parser[] = {0xaa1e03e1, 0x966f66ed, 0xaa0103fe, 0xa9057bfd};
    static const uint32_t helper[] = {0xaa1e03e0, 0x966f4b76, 0xaa0003fe, 0xa9057bfd};
    static const uint32_t query[] = {0x52800020, 0x14d7ef11};
    if (memcmp(base + 0x65d6fa8, parser, sizeof parser) ||
        memcmp(base + 0x65ddd84, helper, sizeof helper) ||
        memcmp(base + 0x65e14ac, query, sizeof query) ||
        *(const uint32_t *)(base + 0x65da130) != 0x97fff39e ||
        *(const uint32_t *)(base + 0x65d7000) != 0x94001b61 ||
        *(const uint32_t *)(base + 0x65dddfc) != 0x94000dac) return NULL;
    return base + 0x65d6fa8;
}
#endif
