#include <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#include <mach-o/dyld.h>
#include <mach-o/getsect.h>
#include <stdint.h>
#include <string.h>
#include <stdlib.h>

typedef const void *Type;
struct Metadata { Type type; uintptr_t state; };
extern struct Metadata swift_getGenericMetadata(uintptr_t, Type const *, Type);
extern Type swift_getWitnessTable(Type, Type, Type);

static uint32_t word(const char *p) {
    uint32_t n;
    memcpy(&n,p,sizeof n);
    return n;
}
static const char *relative(const char *p) { return p + (int32_t)word(p); }

// Metadata and the actual View conformance. No new class or conformance is
// registered. All four call sites are pure View getters for local content.
// No environment, account, session, closure, State or model is synthesized.
int32_t cc_chat_leaf(int32_t index, Type textType, Type textView, uintptr_t second,
                     Type *outType, Type *outTable) {
    if (!getenv("CC_CLAUDE_PROBE") && !getenv("CC_SCENE_CYCLE")) return 0;
    static const struct {
        uint32_t type, fields, metadata, conformance, getter, code, count;
    } leaves[]={
        // QuestionPreviewMarkdown(String)
        {0x427ad1c,0x44c0968,0x4803e10,0x40a76d0,0x12c6d88,0xa9400680,1},
        // ComposeMessagePlaceholder()
        {0x42685b0,0x44af24c,0x47a1028,0x40a2818,0x132d828,0x1421bcbb,0},
        // IncognitoLabel()
        {0x41e5d78,0x43eb554,0x4719750,0x3fa35b8,0x132acb0,0x141b8f61,0},
        // RecentsSectionHeaderWithTrailing<Text>(Text, Text)
        {0x42364a8,0x4488ce0,0,0x3fb0ef8,0x7b2248,0x140067de,2}
    };
    if (index<0 || (size_t)index>=sizeof leaves/sizeof *leaves) return 0;
    const struct mach_header_64 *h=(const void *)_dyld_get_image_header(0);
    const char *base=(const char *)h;
    unsigned long bytes=0;
    if ((const char *)getsectiondata(h,"__TEXT","__text",&bytes)!=base+0x8000 ||
        bytes!=0x3912c6c ||
        (const char *)getsectiondata(h,"__TEXT","__constg_swiftt",&bytes)!=base+0x41e2930 ||
        bytes!=0x150b94 ||
        (const char *)getsectiondata(h,"__TEXT","__swift5_fieldmd",&bytes)!=base+0x43e9774 ||
        bytes!=1522580 ||
        (const char *)getsectiondata(h,"__DATA_CONST","__const",&bytes)!=base+0x4714000 ||
        bytes!=0x2eeb38) return 0;
    const __typeof__(*leaves) *l=leaves+index;
    const char *d=base+l->type, *f=base+l->fields, *c=base+l->conformance;
    if (word(d)!=(l->metadata ? 0x51 : 0xd1) || relative(d+16)!=f ||
        word(d+20)!=l->count || word(d+24)!=(l->metadata ? 2 : 4) ||
        word(f+8)!=0xc0000 || word(f+12)!=l->count ||
        relative(c+4)!=d || word(c+12)!=0x30000 || word(c+16)!=6 ||
        relative(c+64)!=base+l->getter || word(base+l->getter)!=l->code) return 0;
    Type type;
    if (l->metadata) {
        if (l->count && (relative(f+20)!=base+0x3e11b22 || word(base+0x3e11b22)!=0x5353)) return 0;
        type=base+l->metadata;
    } else {
        // The descriptor has one generic parameter with one View requirement.
        // Only use (Text, Text) if its two field types and offsets all match.
        if (!textType || !textView || word(d+36)!=0x10001 || word(d+40)!=2 ||
            relative(f+20)!=base+0x3e26136 || relative(f+32)!=base+0x3e11b20 ||
            relative(base+0x3e26137)!=base+0x4a42700 || relative(d+56)!=base+0x4968bc1)
            return 0;
        Type args[]={textType,textView};
        struct Metadata r=swift_getGenericMetadata(0,args,d);
        if (!r.type || r.state) return 0;
        type=r.type;
    }
    Type const *meta=type;
    if ((uintptr_t)meta[0]!=0x200 || meta[1]!=d ||
        (l->count && word((const char *)type+word(d+24)*8)!=0) ||
        (!l->metadata && (meta[2]!=textType || meta[3]!=textView ||
                          word((const char *)type+36)!=second))) return 0;
    Type table=swift_getWitnessTable(c,type,NULL);
    if (!table || *(Type const *)table!=c) return 0;
    *outType=type;
    *outTable=table;
    return 1;
}
#endif
