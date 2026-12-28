#if TARGET_OS_SIMULATOR
// Runs only in an explicitly requested, logged-out simulator process.
// Resolve metadata and load images. Never construct a session or call a UI action.
#include <stdlib.h>
#include <dispatch/dispatch.h>
extern Ptr swift_getTypeByMangledNameInContext(const char *, size_t, Ptr, Ptr const *);
extern void *swift_allocObject(Ptr, size_t, size_t);
extern void swift_release(void *);
static int failures;
static void check_case(const char *name, int success) {
    TRACE("test %s %s\n", name, success ? "PASS" : "FAIL");
    failures+=!success;
}
static void probe_feature(FeatureSet *s, Ptr type, Ptr wt) {
    static const int order[]={ItemView,Item,Action,Destination,DestinationView};
    int ok=((Ptr const *)s->hash)[-1]==s->conditional &&
           ((Ptr const *)s->equatable)[-1]==s->conditional;
    check_case("conditional-witness-storage",ok);
    for (int i=0; i<NTypes; ++i) {
        int k=order[i];
        TRACE("asking %s slot=%d\n",type==cards ? "Cards" : type==six.features ? "six" : "empty",k+6);
        Ptr t=associated(wt,type,k);
        if (!t || t!=s->associated[k]) { ok=0; continue; }
        const uintptr_t *vw=((const uintptr_t *const *)t)[-1];
        TRACE("slot=%d size=%zu stride=%zu identity=1\n",k+6,(size_t)vw[8],(size_t)vw[9]);
        if (!vw[9] || vw[8]>vw[9]) ok=0;
        if (k==ItemView && !optional_type(0,t).type) ok=0;
        int index=k==ItemView ? 4 : k==Destination ? 2 : k==DestinationView ? 3 : 0;
        if (index && conformance(wt,type,t,index)!=(index==2 ? s->hash : s->view[index==3])) ok=0;
    }
    check_case(type==cards ? "Cards" : type==six.features ? "six" : "empty",ok);
}
static void probe_body(const char *name, Ptr type, uint32_t mc, uint32_t requirement, int modifier) {
    TRACE("asking Body %s\n",name);
    Ptr tl=dlsym(RTLD_DEFAULT,modifier ? "$s7SwiftUI12ViewModifierTL" : "$s7SwiftUI4ViewTL");
    Ptr req=*(Ptr const *)(base+requirement);
    Ptr w=type ? swift_getWitnessTable(base+mc,type,NULL) : NULL;
    Response body={0};
    if (w && tl && req) body=swift_getAssociatedTypeWitness(0,w,type,tl,req);
    check_case(name,body.type && !body.state);
}
static void probe_index(unsigned key, const char *label) {
    Ptr (*lookup)(uintptr_t)=(void *)(base+0x122bc);
    TRACE("indexed %x begin\n",key);
    Ptr t=lookup(key);
    Ptr next=key>=65536 ? ((Ptr(*)(uintptr_t))(base+0x12294))(key-65536) : lookup(key);
    const uintptr_t *w=t ? ((const uintptr_t *const *)t)[-1] : NULL;
    TRACE("key=%x present=%d stable=%d size=%zu stride=%zu\n",
          key,t!=NULL,t && next==t,w ? (size_t)w[8] : 0,w ? (size_t)w[9] : 0);
    check_case(label,t && next==t && w && w[9] && w[9]>=w[8] && (key!=0xb41c || t==empty.features));
}

static void probe_orders(int reverse) {
    check_case(reverse ? "empty-first" : "six-first",
               __atomic_load_n(&first_specialization,__ATOMIC_ACQUIRE)==(reverse ? -1 : 6));
    static const unsigned starts[]={
        0x3ed1f52,0x3ed210a,0x3ed2196,0x3ed22ca,0x3ed23a4,0x3ed23fc,0x3ed244e,
        0x3ed24f8,0x3ed2568,0x3ed25b8,0x3ed2620,0x3ed26a0,0x3ed26e6,0x3ed2744,
        0x3ed279a,0x3ed27e6,0x3ed282a,0x3ed2874,0x3ed28b2,0x3ed28ee,0x3ed2934,
        0x3ed296c,0x3ed29fc,0x3ed2a42,0x3ed2a7a,0x3ed2ae2,0x3ed409a,0x3ed40d2
    };
    static const unsigned emptyKeys[]={0xb41c,0x117ec,0x117ed,0x117ee};
    for (int pass=0;pass<2;pass++) {
        if (pass!=reverse) {
            for (int i=0;i<4;i++) probe_index(emptyKeys[reverse ? 3-i : i],"empty-key");
            continue;
        }
        for (int i=0;i<28;i++) {
            unsigned at=starts[reverse ? 27-i : i];
            const char *name=base+at;
            size_t len=0;
            while (len<=227 && name[len]) {
                uint8_t c=name[len];
                len+= c<=23 ? 5 : c<=31 ? 9 : 1;
            }
            TRACE("name %x length=%zu\n",at,len);
            Ptr t=len<=227 ? swift_getTypeByMangledNameInContext(name,len,NULL,NULL) : NULL;
            Ptr again=t ? swift_getTypeByMangledNameInContext(name,len,NULL,NULL) : NULL;
            const uintptr_t *vw=t ? ((const uintptr_t *const *)t)[-1] : NULL;
            check_case("six-name",t && t==again && vw && vw[9] && vw[9]>=vw[8] &&
                       ((at!=0x3ed24f8 && at!=0x3ed40d2) || t==cards));
        }
    }
    Ptr zero[5]={0};
    for (int j=0;j<2;j++) for (int k=0;k<2;k++) {
        FeatureSet *s=j ? &six : &empty;
        Ptr *v=j ? vector : zero;
        Ptr d=base+(k ? 0x42e8550 : 0x42e84e0);
        Response r=cc_claude_opaque_metadata(0,v,d,0);
        check_case(j ? "six-opaque" : "empty-opaque",
                   r.type && r.type==s->associated[k ? DestinationView : ItemView] && !r.state &&
                   cc_claude_opaque_conformance(v,d,1)==s->view[k]);
    }
    static const uint16_t layout[][2]={{1361,1368},{920,920},{705,712},{41,48},{289,296}};
    for (int k=0;k<NTypes;k++) {
        Ptr a=six.associated[k], b=empty.associated[k];
        const uintptr_t *v=a ? ((const uintptr_t *const *)a)[-1] : NULL;
        const uintptr_t *w=b ? ((const uintptr_t *const *)b)[-1] : NULL;
        check_case("pack-layout",v && w && v[8]==layout[k][0] && v[9]==layout[k][1] && w[8]==0 && w[9]==1);
    }
    check_case("separate-caches",six.associated[Destination]!=six.associated[Action] &&
               ((Ptr const *)six.associated[Destination])[1]==base+0x7580 &&
               ((Ptr const *)six.associated[Action])[1]==base+0x7480);
}

extern void cc_pack_none(Ptr,void *);
extern int32_t cc_pack_equal(Ptr,Ptr,Ptr);
typedef void __attribute__((swiftcall)) (*Destroy)(void *,Ptr);
typedef void *__attribute__((swiftcall)) (*Copy)(void *,Ptr,Ptr);

// ExactlyOne stores one optional per element. Construct a real .some in
// slot 4: FolderChangeReview (two empty arrays), or its local model.
// +274c690 passes review by address, nil transfers and nil witness.
// +247d8b8 initializes the five fields and never contacts a client.
extern int32_t cc_local_review(void *);
typedef void * __attribute__((swiftcall)) (*ReviewInit)(void *,Ptr,Ptr,
                                     void * __attribute__((swift_context)));
static int populate_slot(Ptr const *type, int slot, void *value) {
    if (rel(base+0x247d8b8)!=(int32_t)0xa9bf7bfd ||
        rel(base+0x274c6a0)!=(int32_t)0x97f4c486 ||
        rel(base+0x4203f28)!=0x51 || rel(base+0x4203f3c)!=4 ||
        rel(base+0x4250e84)!=(int32_t)0x80010050 || rel(base+0x4250ea8)!=5) return 0;
    Ptr const *review=((Accessor)(base+0x581858))(0).type;
    if (!review || review[1]!=base+0x4203f28 || ((const uintptr_t *)review[-1])[8]!=48) return 0;
    const uint32_t *field=(const uint32_t *)(review+2);
    if (field[0] || field[1]!=16 || field[2]!=24 || field[3]!=32) return 0;
    if (slot==Action) return type==review && cc_local_review(value);
    if (type!=((Accessor)(base+0x57b8d4))(0).type ||
        ((const uintptr_t *)type[-1])[8]!=8 || type[8]!=base+0x4250e84) return 0;
    uint32_t size=((const uint32_t *)type)[12];
    uint16_t mask=((const uint16_t *)type)[26];
    if (size<96 || size>512 || mask!=7) return 0;
    _Alignas(16) char input[48];
    if (!cc_local_review(input)) return 0;
    void *object=swift_allocObject(type,size,mask);
    void *out=((ReviewInit)(base+0x247d8b8))(input,NULL,NULL,object);
    ((Destroy)((Ptr const *)review[-1])[1])(input,review);
    *(void **)value=out;
    return out==object;
}

extern void cc_pack_some(Ptr,void *);
static int probe_value(FeatureSet *set, int slot) {
    Ptr const *type=set->associated[slot];
    if (!type) return 0;
    size_t n=(uintptr_t)type[2];
    Ptr const *elements=type[3];
    if (n!=0 && n!=6) return 0;
    Ptr wrapped[6];
    for (size_t j=0;j<n;j++) wrapped[j]=optional_type(0,elements[j]).type;
    Ptr const *tuple=n ? swift_getTupleTypeMetadata(0,n,wrapped,NULL,NULL).type : (Ptr)(void_type+1);
    const uintptr_t *vw=type[-1], *tw=tuple ? tuple[-1] : NULL;
    if (!tw || vw[8]!=tw[8] || vw[9]!=tw[9] || !vw[9] || vw[9]>1024 || (vw[10]&255)>15) return 0;
    int compare=slot==Destination;
    if (compare) {
        TRACE("asking dynamic Hashable count=%zu\n",n);
        Ptr h=swift_conformsToProtocol(type,*(Ptr const *)(base+0x49b6520));
        Ptr e=swift_conformsToProtocol(type,*(Ptr const *)(base+0x49b4d60));
        ConcreteConformance *pair=concrete[n!=0].pair;
        if (h!=pair[1].table || e!=pair[0].table) return 0;
    }
    _Alignas(16) unsigned char a[1024],b[1024];
    for (size_t j=0;j<n;j++) {
        uint32_t offset=(uint32_t)(uintptr_t)tuple[4+2*j];
        if (j==4) {
            if (!populate_slot(elements[j],slot,a+offset)) return 0;
            cc_pack_some(elements[j],a+offset);
        } else cc_pack_none(elements[j],a+offset);
    }
    TRACE("copy slot=%d count=%zu\n",slot,n);
    ((Copy)vw[2])(b,a,type);
    int ok=!compare || cc_pack_equal(type,a,b);
    ((Destroy)vw[1])(b,type);
    ((Destroy)vw[1])(a,type);
    return ok;
}
static void probe_loaded(void *mode) {
    pthread_once(&setup,configure);
    check_case("main-layout",base && cards);
    if (!base || !cards) return;
    if (!strcmp(mode,"icons")) return;             // T_ClaudeIcons.m
    if (!strcmp(mode,"types")) {
        extern void cc_sweep_types(void);
        cc_sweep_types();
        return;
    }
    if (!strcmp(mode,"web")) {
        extern void cc_web_app_probe(void);
        cc_web_app_probe();
        return;
    }
    if (!strcmp(mode,"cursor")) {
        extern int cc_probe_query_cursor(const char *);
        check_case("cursor-step",cc_probe_query_cursor(base));
        TRACE("DONE cursor fail=%d\n",failures);
        return;
    }
    if (!strcmp(mode,"rows")) {
        extern int cc_probe_query_rows(const char *);
        check_case("row-iteration",cc_probe_query_rows(base));
        TRACE("DONE rows fail=%d\n",failures);
        return;
    }
    if (!strcmp(mode,"query")) {
        check_case("query",cc_probe_query(base));
        TRACE("DONE query fail=%d\n",failures);
        return;
    }
    if (!strcmp(mode,"plot")) {
        static const uint32_t keys[]={
            0xbcc6,0xbcc9,0xbd6f,0x128a8,0x128ed,0x128f2,0x128fd,0x12adb,0x12adc,
            0x13daf,0x13f5e,0x140e4,0x1427c,0x1427d,0x15694,0x15889,0x158aa,
            0x158b7,0x158bc,0x158c9,0x15a7d,0x16d51,0x171d5,0x172e2,0x17566};
        for (int i=0;i<25;i++) probe_index(keys[i],"chart-tuple");
        for (unsigned key=0x128e8;key<=0x128f3;key++) {
            Ptr t=((Ptr (*)(uintptr_t))(base+0x122bc))(key);
            TRACE("axis component %x resolved=%d\n",key,t!=NULL);
        }
        TRACE("DONE plot fail=%d\n",failures);
        return;
    }
    if (!strcmp(mode,"values")) {
        pthread_once(&empty_once,make_empty);
        check_case("Action-copy",probe_value(&six,Action));
        check_case("Destination-Hashable",probe_value(&six,Destination));
        check_case("empty-Hashable",probe_value(&empty,Destination));
        TRACE("DONE values fail=%d\n",failures);
        return;
    }
    if (!strcmp(mode,"views")) {
        extern int cc_probe_chat_leaves(void);
        check_case("chat-leaf-bodies",cc_probe_chat_leaves());
        extern int cc_probe_chat_code(void);
        check_case("inline-code",cc_probe_chat_code());
        extern int cc_probe_claude_activity_path(const char *);
        check_case("activity-path",cc_probe_claude_activity_path(base));
        probe_body("RecentsSectionHeader",((Accessor)(base+0x581c5c))(0).type,0x3fa8470,0x49ba2c8,0);
        probe_body("SidebarChatList",((Accessor)(base+0x57f660))(0).type,0x3fa5ce8,0x49b9c40,0);
        probe_body("ChatListSearchAndNewButtons",((Accessor)(base+0xbebe18))(0).type,0x3fa8730,0x49b9a88,0);
        probe_body("VoiceSettingsView",((Accessor)(base+0xbca43c))(0).type,0x40c9cd0,0x49d44a0,0);
        probe_body("ProjectSettingsView",((Accessor)(base+0x9200b0))(0).type,0x40cb7f8,0x49d49d0,0);
        TRACE("DONE views fail=%d\n",failures);
        return;
    }
    Ptr cw=swift_getWitnessTable(base+0x39f482c,cards,NULL);
    Ptr args[]={cards,cw};
    if (!strcmp(mode,"empty")) {
        Ptr known=swift_getTupleTypeMetadata(0,0,NULL,NULL,NULL).type;
        check_case("Void-address",known==void_type+1 && void_type[1]==0x301 && !void_type[2]);
        Ptr zero[5]={0};
        Response direct=swift_getGenericMetadata(0,zero,base+0x425eed8);
        check_case("empty-direct",direct.type && direct.type==empty.features && !direct.state);
        for (size_t i=0; i<3; ++i) {
            static const uint32_t descriptors[]={0x425eed8,0x425ef50,0x4233dfc};
            Ptr const *value=i==0 ? empty.features : empty.associated[i==1 ? Item : Action];
            Response again=swift_getGenericMetadata(0,zero,base+descriptors[i]);
            check_case("empty-cache",value && !value[2] && value[1]==base+empty_offset(descriptors[i]) &&
                       value==again.type && !again.state);
        }
        Ptr from_name=swift_getTypeByMangledNameInContext(base+0x3e591d7,10,NULL,NULL);
        Ptr second=swift_getTypeByMangledNameInContext(base+0x3eb56ec,10,NULL,NULL);
        Ptr indexed=((Ptr(*)(uintptr_t))(base+0x122bc))(0xb41c);
        check_case("empty-names",from_name && from_name==empty.features && from_name==indexed &&
                   second==from_name && from_name!=six.features);
        if (empty.features) {
            check_case("empty-dynamic",swift_conformsToProtocol(empty.features,base+0x42ffdd8)==empty.table);
            check_case("six-dynamic",swift_conformsToProtocol(six.features,base+0x42ffdd8)==six.table);
            check_case("Cards-dynamic",swift_conformsToProtocol(cards,base+0x42ffdd8)==cw);
            probe_feature(&empty,empty.features,empty.table);
            check_case("organization-name",swift_getTypeByMangledNameInContext(
                base+0x3e5919c,84,base+0x42341f8,args)!=NULL);
            check_case("feed-name",swift_getTypeByMangledNameInContext(
                base+0x3eb56ac,199,NULL,NULL)!=NULL);
            probe_body("OrganizationNoticePresentation",instantiate(args,0x42341f8),0x3fc63c8,0x49bb878,1);
            probe_body("FeedPresentations",((Accessor)(base+0x91ffe8))(0).type,0x40fb188,0x49d5e48,1);
        }
    } else if (!strcmp(mode,"load")) {
        extern int cc_authorization_ready(void);
        check_case("authorization-selector",cc_authorization_ready());
        static const char *const names[]={"ClaudeGoogleMapsBridge","ClaudeLinkKitBridge","LinkKit"};
        for (int i=0; i<3; i++) {
            char path[160];
            snprintf(path,sizeof(path),"@executable_path/Frameworks/%s.framework/%s",names[i],names[i]);
            void *lib=dlopen(path,RTLD_LOCAL|RTLD_NOW);
            check_case(names[i],lib!=NULL);
            if (!lib) TRACE("image error %s\n",dlerror());
        }
        TRACE("resolving Atomic<Bool>\n");
        Ptr const *ty=swift_getTypeByMangledNameInContext(base+0x3e81c82,9,NULL,NULL);
        int ok=ty && ty[3] && ty==((Ptr(*)(uintptr_t))(base+0x122bc))(0x15ff9);
        check_case("Atomic.Bool",ok);
        if (ok && *(Ptr const *)(base+0x48d4988)==base+0x9e757c) {
            unsigned char *box=swift_allocObject(base+0x48d4998,17,7);
            box[16]=0;
            swift_release(box);
            check_case("Atomic.destroy",1);
        }
    } else {
        for (int k=Action; k<=Destination; ++k) {
            Ptr const *value=six.associated[k];
            Ptr params[]={(Ptr)6,value[3]};
            Response again=swift_getGenericMetadata(0,params,base+0x4233dfc);
            check_case("ExactlyOne-cache",value[2]==(Ptr)6 && value==again.type && !again.state);
        }
        probe_feature(&six,cards,cw);
        probe_feature(&six,six.features,six.table);
        for (int k=0; k<2; ++k) {
            Ptr d=base+(k ? 0x42e8550 : 0x42e84e0);
            Response r=cc_claude_opaque_metadata(0,vector,d,0);
            check_case(k ? "opaque.destination" : "opaque.item",
                       r.type==six.associated[k ? DestinationView : ItemView] && !r.state &&
                       cc_claude_opaque_conformance(vector,d,1)==six.view[k]);
        }
        probe_body("ChatViewContent",instantiate(args,0x42343d8),0x3faf8f8,0x49b9e50,0);
    }
    if (!strcmp(mode,"chat") || !strcmp(mode,"empty"))
        probe_orders(!strcmp(mode,"empty"));
    TRACE("DONE %s fail=%d\n",(const char *)mode,failures);
}
__attribute__((constructor))
static void schedule_pack_probe(void) {
    char *mode=getenv("CC_CLAUDE_PROBE");
    if (mode && *mode) dispatch_after_f(dispatch_time(DISPATCH_TIME_NOW,6*NSEC_PER_SEC),
                                       dispatch_get_main_queue(),strdup(mode),probe_loaded);
}
#endif
