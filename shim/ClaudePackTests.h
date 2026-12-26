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
static void probe_loaded(void *mode) {
    pthread_once(&setup,configure);
    check_case("main-layout",base && cards);
    if (!base || !cards) return;
    if (!strcmp(mode,"query")) {
        check_case("query",cc_probe_query(base));
        TRACE("DONE query fail=%d\n",failures);
        return;
    }
    if (!strcmp(mode,"plot")) {
        static const uint32_t keys[]={0x128fd,0x12adb,0x1427c,0x172e2};
        for (int i=0; i<4; ++i) {
            TRACE("chart indexed %x begin\n",keys[i]);
            Ptr t=((Ptr(*)(uintptr_t))(base+0x12294))(keys[i]-0x10000);
            check_case("chart-tuple",t && t==((Ptr(*)(uintptr_t))(base+0x122bc))(keys[i]));
        }
        TRACE("DONE plot fail=%d\n",failures);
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
    TRACE("DONE %s fail=%d\n",(const char *)mode,failures);
}
__attribute__((constructor))
static void schedule_pack_probe(void) {
    char *mode=getenv("CC_CLAUDE_PROBE");
    if (mode && *mode) dispatch_after_f(dispatch_time(DISPATCH_TIME_NOW,6*NSEC_PER_SEC),
                                       dispatch_get_main_queue(),strdup(mode),probe_loaded);
}
#endif
