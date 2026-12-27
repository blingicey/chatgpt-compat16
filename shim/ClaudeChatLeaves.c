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

typedef struct Metadata (*Accessor)(uintptr_t);
typedef void (*Inject)(void *, uint32_t, Type);
extern int32_t cc_chat_label_fields(void *, Type, void *, int32_t);

// TurnStartCaptionRow(TurnStartLabel(DisplayText.verbatim(...), nil), Sender).
// The field offsets and enum tags come from this image. In particular,
// DisplayText has a resilient Foundation payload in *another* case, so use
// the value witness rather than predicting its discriminant's position.
static int32_t caption(const char *b, Type *outType, Type *outTable) {
    static const struct Layout {
        uint32_t descriptor, fields, flags, accessor, code;
    } layouts[]={
        {0x4225c6c,0x446a9f0,0x10051,0xbcdcc0,0xf0020e01},
        {0x4225c44,0x446a9c8,0x10051,0xbcdc98,0xf0020e01},
        {0x422e90c,0x44804f4,0x10052,0x3dcc48,0xf0024b81},
        {0x420e1b0,0x4431e84,0x52,0x5819c8,0xb0020cc0}
    };
    for (int i=0;i<4;++i) {
        const struct Layout *l=layouts+i;
        const char *d=b+l->descriptor, *f=b+l->fields;
        if (word(d)!=l->flags || relative(d+16)!=f || relative(d+12)!=b+l->accessor ||
            word(b+l->accessor)!=l->code || word(f+12)!=2 ||
            word(f+8)!=(i<2 ? 0xc0000 : 0xc0002) ||
            (i<2 && (word(d+20)!=2 || word(d+24)!=2))) return 0;
    }
    const char *c=b+0x3fab2d8;
    if (relative(c+4)!=b+0x4225c6c || word(c+12)!=0x30000 || word(c+16)!=6 ||
        relative(c+64)!=b+0x132bce4 || word(b+0x132bce4)!=0x141b450e ||
        relative(b+0x446a9f0+20)!=b+0x3e1f878 || relative(b+0x3e1f879)!=b+0x4225c44 ||
        relative(b+0x446a9f0+32)!=b+0x3e1ae74 || relative(b+0x3e1ae75)!=b+0x420e1b0 ||
        relative(b+0x446a9c8+20)!=b+0x3e20d2a || relative(b+0x3e20d2b)!=b+0x422e90c ||
        relative(b+0x446a9c8+32)!=b+0x3e27970 || relative(b+0x3e27971)!=b+0x4a33248 ||
        *(Type const *)(b+0x4a33248)!=b+0x41e684c ||
        memcmp(b+0x3e27975,"Sg",3) || relative(b+0x44804f4+32)!=b+0x3e11b22 ||
        word(b+0x3e11b22)!=0x5353 || relative(b+0x44804f4+36)!=b+0x43a2dbe ||
        memcmp(b+0x43a2dbe,"verbatim",9) || memcmp(b+0x43a29b9,"assistant",10) ||
        memcmp(b+0x43a29c3,"human",6) || relative(b+0x4431e84+24)!=b+0x43a29b9 ||
        relative(b+0x4431e84+36)!=b+0x43a29c3) return 0;
    struct Metadata r=((Accessor)(b+0xbcdcc0))(0);
    if (!r.type || r.state || ((Type const *)r.type)[1]!=b+0x4225c6c) return 0;
    Type table=swift_getWitnessTable(c,r.type,NULL);
    if (!table || *(Type const *)table!=c) return 0;
    *outType=r.type;
    *outTable=table;
    return 1;
}

int32_t cc_chat_make_caption(void *value, uintptr_t size, int32_t human) {
    Type row=NULL, table=NULL;
    const char *b=(const void *)_dyld_get_image_header(0);
    unsigned long n=0;
    if ((!getenv("CC_CLAUDE_PROBE") && !getenv("CC_SCENE_CYCLE")) ||
        (const char *)getsectiondata((const void *)b,"__TEXT","__text",&n)!=b+0x8000 ||
        n!=0x3912c6c) return 0;
    if (!caption(b,&row,&table)) return 0;
    struct Metadata label=((Accessor)(b+0xbcdc98))(0);
    struct Metadata text=((Accessor)(b+0x3dcc48))(0);
    Type icon=b+0x4727b58, sender=b+0x471acb0;
    if (!label.type || label.state || ((Type const *)label.type)[1]!=b+0x4225c44 ||
        !text.type || text.state || ((Type const *)text.type)[1]!=b+0x422e90c ||
        ((Type const *)icon)[1]!=b+0x41e684c || ((Type const *)sender)[1]!=b+0x420e1b0 ||
        word((const char *)row+16) || word((const char *)label.type+16)) return 0;
    const uintptr_t *tv=((const uintptr_t *const *)text.type)[-1];
    const uintptr_t *sv=((const uintptr_t *const *)sender)[-1];
    size_t iconAt=word((const char *)label.type+20), senderAt=word((const char *)row+20);
    if (size<17 || size>4096 || iconAt<16 || iconAt>=size || senderAt>=size ||
        iconAt+5>senderAt || (iconAt&3) || ((uintptr_t)value&7) || tv[8]<16 ||
        tv[8]>iconAt || sv[8]!=1 || !(tv[10]&0x200000) || !(sv[10]&0x200000) ||
        !tv[13] || !sv[13] || ((const uintptr_t *const *)icon)[-1][8]!=4) return 0;
    if (!cc_chat_label_fields(value,icon,(char *)value+iconAt,human)) return 0;
    ((Inject)tv[13])(value,1,text.type);
    ((Inject)sv[13])((char *)value+senderAt,human ? 1 : 0,sender);
    return 1;
}

// Empty, nongeneric InlineCodeChips.Mark. Resolve conformance in Swift
// before opening this type. No app object is needed to test the style.
Type cc_chat_code_mark(void) {
    const struct mach_header_64 *h=(const void *)_dyld_get_image_header(0);
    const char *b=(const char *)h;
    unsigned long bytes=0;
    if (!getenv("CC_CLAUDE_PROBE") ||
        (const char *)getsectiondata(h,"__TEXT","__constg_swiftt",&bytes)!=b+0x41e2930 ||
        bytes!=0x150b94 ||
        (const char *)getsectiondata(h,"__DATA_CONST","__const",&bytes)!=b+0x4714000 ||
        bytes!=0x2eeb38) return NULL;
    const char *d=b+0x4264d24, *m=b+0x479cfa8;
    if (word(d)!=0x51 || relative(d+4)!=b+0x4297390 || word(d+20)!=0 ||
        relative(d+16)!=b+0x44ad1fc || word(m)!=0x200 || ((Type const *)m)[1]!=d)
        return NULL;
    return m;
}

// Metadata and the actual View conformance. No new class or conformance is
// registered. These call sites are View getters for local content.
// No environment, account, session, closure, State or model is synthesized.
int32_t cc_chat_leaf(int32_t index, Type content, Type viewTable, uintptr_t second,
                     uintptr_t third, uintptr_t fourth, Type *outType, Type *outTable) {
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
        {0x42364a8,0x4488ce0,0,0x3fb0ef8,0x7b2248,0x140067de,2},
        // The two TurnStartCaptionRow values are initialized below.
        {}, {},
        // UserMessageBubble<Text>(Color, Text, Bool, Bool)
        {0x4238c44,0x448af70,0,0x3fb2de8,0xbd39bc,0x1403b01d,4},
        // UserMessageRow<AnyView>(HorizontalEdge, AnyView)
        {0x42c280c,0x4540204,0,0x40ddcd8,0xbd43c4,0x1403d77b,2}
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
    if (index==4 || index==5) return caption(base,outType,outTable);
    __typeof__(*leaves) *l=leaves+index;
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
        if (!content || !viewTable || word(d+36)!=0x10001 || word(d+40)!=2 ||
            relative(f+32)!=base+0x3e11b20 || relative(d+56)!=base+(index==3 ? 0x4968bc1 : 0x494c511))
            return 0;
        if (index==3 && (relative(f+20)!=base+0x3e26136 ||
                         relative(base+0x3e26137)!=base+0x4a42700)) return 0;
        if (index==6 && (relative(f+20)!=base+0x3e26112 ||
                         relative(base+0x3e26113)!=base+0x4a43708 ||
                         relative(f+44)!=base+0x3e11b26 || relative(f+56)!=base+0x3e11b26 ||
                         word(base+0x3e11b26)!=0x6253)) return 0;
        if (index==7 && (relative(f+20)!=base+0x3e262bc ||
                         relative(base+0x3e262bd)!=base+0x4a3fb40)) return 0;
        Type args[]={content,viewTable};
        struct Metadata r=swift_getGenericMetadata(0,args,d);
        if (!r.type || r.state) return 0;
        type=r.type;
    }
    Type const *meta=type;
    if ((uintptr_t)meta[0]!=0x200 || meta[1]!=d ||
        (l->count && word((const char *)type+word(d+24)*8)!=0) ||
        (!l->metadata && (meta[2]!=content || meta[3]!=viewTable ||
                          word((const char *)type+36)!=second)) ||
        (l->count==4 && (word((const char *)type+40)!=third ||
                         word((const char *)type+44)!=fourth))) return 0;
    Type table=swift_getWitnessTable(c,type,NULL);
    if (!table || *(Type const *)table!=c) return 0;
    *outType=type;
    *outTable=table;
    return 1;
}
#endif
