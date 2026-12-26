// In-process local row tests for the eight 1.261223.19 pack specializations.
// No database from the app is opened. No SQL, row data or error descriptions
// are written to the log.
#include <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#include <dlfcn.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sqlite3.h>

typedef const void *P;
typedef struct { P type; uintptr_t state; } Response;
extern Response swift_getAssociatedTypeWitness(uintptr_t,P,P,P,P);
extern void swift_errorRelease(P);
extern int32_t cc_query_fixture_value(P type, P value, int32_t kind);
typedef void __attribute__((swiftcall)) (*Destroy)(void *,P);
typedef void *__attribute__((swiftcall)) (*Copy)(void *,P,P);
typedef void __attribute__((swiftcall)) (*Decode)(
    void * __attribute__((swift_indirect_result)),void *,P,P,P,P,
    void * __attribute__((swift_context)),void ** __attribute__((swift_error_result)));
typedef void __attribute__((swiftcall)) (*Project)(
    void * __attribute__((swift_indirect_result)),P,P,void * __attribute__((swift_context)));

// +41f6bf4. Cursor.next uses this value at self+32. The two phases
// below correspond to +d4f4c..+d4fc4. Use Swift's throwing ABI for the
// first phase. Never substitute a raw pointer for a GRDB.Statement.
typedef struct { sqlite3_stmt *statement; int32_t currentIndex; } Decoder;

typedef struct {
    __typeof__(&sqlite3_open_v2) open;
    __typeof__(&sqlite3_prepare_v2) prepare;
    __typeof__(&sqlite3_column_count) count;
    __typeof__(&sqlite3_step) step;
    __typeof__(&sqlite3_finalize) finalize;
    __typeof__(&sqlite3_close) close;
} SQL;

enum { Number=1, Text, Flag, MaybeNumber, MaybeText, TaggedText, Absent, ProjectRow, MessageRow, Marks };
typedef struct { uint32_t key; int n; int kinds[5]; const char *columns; } Query;
// +140588..+1405dc uses .dateTimeSeparator(.space).time(includingFractionalSeconds:)
// for SQLite text. Neither of the two strategies at +15539c/+1553f8 adds a zone.
#define DATE "'2001-02-03 04:05:06.000'"
// Project has 15 columns and an optional group of 17 detail columns.
// Message has 22 projections, with two columns inside TurnStart.
// Add the two ChatMessage fields and six MessageCallMarks columns.
static const Query query[] = {
    {0x3a75,1,{Number},"17"},
    {0x139e5,4,{Number,Text,Number,Number},"17,'local',17,17"},
    {0x13a2d,5,{Number,Text,Number,MaybeText,Flag},"17,'local',17,'local',1"},
    {0x13a31,4,{Text,MaybeText,MaybeNumber,MaybeText},"'local','local',17,'local'"},
    {0x3ae6,2,{TaggedText,Absent},"'local',NULL"},
    {0x3bf6,3,{TaggedText,Text,Absent},"'local','local',NULL"},
    {0x3a42,1,{ProjectRow},
        "'local','local'," DATE ",NULL,NULL,NULL,NULL,NULL,'[]',0,'notOffered',0,0,0,NULL,"
        "'private',0,0,0,'[]',NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL"},
    {0x3b1d,2,{MessageRow,Marks},
        "'local'," DATE "," DATE ",'[]','human','[]','[]',NULL,17,NULL,NULL,'[]','[]',"
        "'ordinary',NULL,NULL,0,0,0,'[]','[]',NULL,NULL,"
        "'local',NULL,'local','[]',0,0,0,0"}
};

static const uintptr_t *layout(P type) {
    const uintptr_t *vw=type ? ((const uintptr_t *const *)type)[-1] : NULL;
    return vw && vw[8] && vw[8]<=vw[9] && vw[9]<=16384 && (vw[10]&255)<16 ? vw : NULL;
}

static int value_ok(const char *b, int kind, P type, P output) {
    P const *md=type;
    if (kind==Absent || kind==Marks) {
        if ((uintptr_t)md[0]!=0x202 || !md[2]) return 0;
        const uintptr_t *vw=layout(md[2]);
        if (!vw) return 0;
        typedef unsigned __attribute__((swiftcall)) (*Tag)(P,unsigned,P);
        unsigned tag=((Tag)vw[6])(output,1,md[2]);
        if (kind==Absent) return tag==1;
        if (tag || vw[8]<16 || ((P const *)md[2])[1]!=b+0x42944c0) return 0;
        return cc_query_fixture_value(NULL,output,Text);
    }
    if (kind==TaggedText || kind==ProjectRow || kind==MessageRow) {
        P desc=b+(kind==TaggedText ? 0x42316a0 : kind==ProjectRow ? 0x4209980 : 0x4227094);
        if ((uintptr_t)md[0]!=0x200 || md[1]!=desc || layout(type)[8]<16) return 0;
        // The concrete Project starts with its tagged String id. For
        // ChatMessage, check the tagged conversationId at its field offset.
        size_t offset=kind==MessageRow ? ((const uint32_t *)(md+2))[1] : 0;
        if (offset>layout(type)[8]-16) return 0;
        return cc_query_fixture_value(NULL,(const char *)output+offset,Text);
    }
    return cc_query_fixture_value(type,output,kind);
}

static int decode(const char *b, const Query *q, P const *cls, sqlite3_stmt *stmt, int count) {
    Decoder decoder={stmt,0};
    P const *types=cls[25], *wt=cls[26], *output=cls[24];
    const uintptr_t *vw=layout(output);
    if (!vw || !types || !wt || (q->n>1 &&
        ((uintptr_t)output[0]!=0x301 || (uintptr_t)output[1]!=q->n))) return 0;
    void *values=malloc(vw[9]), *copy=malloc(vw[9]);
    if (!values || !copy) { free(copy);free(values);return 0; }
    P made[5];
    size_t at[5];
    int used=0,ok=1;
    for (int i=0;i<q->n;++i) {
        P type=types[i];
        P const *w=wt[i];
        P const *decodable=w ? w[1] : NULL;
        const uintptr_t *source=layout(type);
        if (!decodable || !decodable[2] || !w[4] || !source) break;
        Response r=swift_getAssociatedTypeWitness(0,w,type,b+0x42f5004,b+0x42f5014);
        P expected=q->n==1 ? (P)output : output[3+2*i];
        // Apple tuple metadata uses a 32-bit offset followed by padding.
        size_t offset=q->n==1 ? 0 : (uint32_t)(uintptr_t)output[4+2*i];
        const uintptr_t *dest=layout(r.type);
        if (r.state || r.type!=expected || !dest || offset>vw[8] || dest[8]>vw[8]-offset) break;
        void *tmp=malloc(source[9]), *error=NULL;
        if (!tmp) break;
        int32_t before=decoder.currentIndex;
        ((Decode)decodable[2])(tmp,&decoder,b+0x471f2f0,b+0x476c450,type,decodable,(void *)type,&error);
        if (error) {
            fprintf(stderr,"[GPTCompat16][query] rows %x decoder error field=%d consumed=%d\n",
                    q->key,i,decoder.currentIndex);
            swift_errorRelease(error);
            free(tmp);
            break;
        }
        void *value=(char *)values+offset;
        ((Project)w[4])(value,type,w,tmp);
        ((Destroy)source[1])(tmp,type);
        free(tmp);
        made[used]=r.type;
        at[used++]=offset;
        if (decoder.currentIndex<=before || decoder.currentIndex>count ||
            !value_ok(b,q->kinds[i],r.type,value)) {
            fprintf(stderr,"[GPTCompat16][query] rows %x result mismatch field=%d consumed=%d\n",
                    q->key,i,decoder.currentIndex);
            ok=0;
            break;
        }
    }
    if (used==q->n) {
        ((Copy)vw[2])(copy,values,output);
        for (int i=0;i<used;++i)
            ok &= value_ok(b,q->kinds[i],made[i],(char *)copy+at[i]);
        ((Destroy)vw[1])(copy,output);
        ((Destroy)vw[1])(values,output);
    } else {
        ok=0;
        for (int i=0;i<used;++i)
            ((Destroy)layout(made[i])[1])((char *)values+at[i],made[i]);
    }
    if (!ok || decoder.currentIndex!=count)
        fprintf(stderr,"[GPTCompat16][query] rows %x fields=%d consumed=%d columns=%d\n",
                q->key,used,decoder.currentIndex,count);
    free(copy);
    free(values);
    return ok && decoder.currentIndex==count;
}

int cc_probe_query_rows(const char *b) {
    if (!b || !getenv("CC_CLAUDE_PROBE") ||
        *(const uint32_t *)(b+0xd4b20)!=0xf9406d97 ||
        *(const uint32_t *)(b+0xd4c94)!=0xf9406d08 ||
        *(const uint32_t *)(b+0xd4f84)!=0xd63f0120 ||
        *(const uint32_t *)(b+0xd4fb4)!=0xd63f0120 ||
        *(P const *)(b+0x471f2f8)!=b+0x41f6bf4 ||
        *(P const *)(b+0x476c450)!=b+0x4017600) return 0;
    SQL sql={
        dlsym(RTLD_DEFAULT,"sqlite3_open_v2"),dlsym(RTLD_DEFAULT,"sqlite3_prepare_v2"),
        dlsym(RTLD_DEFAULT,"sqlite3_column_count"),dlsym(RTLD_DEFAULT,"sqlite3_step"),
        dlsym(RTLD_DEFAULT,"sqlite3_finalize"),dlsym(RTLD_DEFAULT,"sqlite3_close")
    };
    if (!sql.open || !sql.prepare || !sql.count || !sql.step || !sql.finalize || !sql.close) return 0;
    sqlite3 *db=NULL;
    if (sql.open(":memory:",&db,SQLITE_OPEN_READWRITE|SQLITE_OPEN_CREATE|SQLITE_OPEN_MEMORY|
                 SQLITE_OPEN_PRIVATECACHE,NULL)!=SQLITE_OK) {
        if (db) sql.close(db);
        return 0;
    }
    P (*lookup)(uintptr_t)=(void *)(b+0x122bc);
    int total=0;
    for (int i=0;i<sizeof(query)/sizeof(*query);++i) {
        const Query *q=query+i;
        P const *cls=lookup(q->key);
        fprintf(stderr,"[GPTCompat16][query] rows %x begin\n",q->key);
        if (!cls || !cls[1] || ((P const *)cls[1])[10]!=cls[24] ||
            (uintptr_t)cls[27]!=q->n || cls[21]!=b+0xd4af0) continue;
        for (int rows=0;rows<=1;++rows) {
            char s[512];
            int length=snprintf(s,sizeof(s),"SELECT %s WHERE %d",q->columns,rows);
            if (length<0 || length>=sizeof(s)) continue;
            sqlite3_stmt *stmt=NULL;
            int ok=sql.prepare(db,s,-1,&stmt,NULL)==SQLITE_OK;
            int seen=0, step=SQLITE_ERROR;
            if (ok) {
                while ((step=sql.step(stmt))==SQLITE_ROW) {
                    if (++seen>rows || !decode(b,q,cls,stmt,sql.count(stmt))) {ok=0;break;}
                }
                ok &= step==SQLITE_DONE && rows==seen;
            }
            if (stmt) ok &= sql.finalize(stmt)==SQLITE_OK;
            fprintf(stderr,"[GPTCompat16][query] rows %x expected=%d seen=%d ok=%d\n",
                    q->key,rows,seen,ok);
            total+=ok;
        }
    }
    return sql.close(db)==SQLITE_OK && total==16;
}
#endif
