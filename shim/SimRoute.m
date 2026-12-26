// Simulator-only route diagnostics and UI automation: how does the app get from launch to the chat UI,
// and what stops it. Nothing in this file is compiled into the device build (TARGET_OS_SIMULATOR), and in
// the simulator everything stays off unless the environment has CC_ROUTE=1.
//
// The same two files (SimRoute.m + SimRoute.swift) also build the standalone automation dylib that
// tools/ref_run.sh injects into the ORIGINAL app on an iOS 18 simulator (reference run, -DCC_REF).
//
//   CC_ROUTE=1                master switch
//   CC_ROUTE_SCRIPT=a;b;c     steps run one after another on the main thread (%20 = space):
//       wait:<label>[@sec]    poll the accessibility tree until a label/identifier contains the text
//       waitgone:<label>[@sec]
//       tap:<label>           accessibilityActivate (prefix '=' -> exact match)
//       sleep:<sec>   shot:<name>   labels   vcs
//       type:<text>           insertText: into the first responder
//       dump:<Class>[@depth]  Mirror dump of every live instance (heap scan) -> cc_out/dump_<Class>.txt
//       call:<Class>/<prop>   call a stored closure property of the first live instance
//       state                 log RootViewModel._state now
//   CC_ROUTE_TL=0.5,30        in-app timeline screenshots: every 0.5 s, 30 shots (cc_out/tl_*.png)
//   CC_ROUTE_THROWS=0         do not hook thrown Swift errors      CC_ROUTE_NET=0   do not log URL tasks
//   CC_ROUTE_NOPASSKEY=1      ASAuthorizationController requests fail at once (experiment)
// Output: stderr lines "[route][  t] ..." (t = seconds since process start) and <tmp>/cc_out/route.txt.
// Compiled with -fno-objc-arc.
#import <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#import <UIKit/UIKit.h>
#import <AuthenticationServices/AuthenticationServices.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <execinfo.h>
#import <malloc/malloc.h>
#import <mach/mach.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <os/lock.h>
#import <sys/sysctl.h>
#import <stdatomic.h>
#pragma clang diagnostic ignored "-Wunguarded-availability-new"
#pragma clang diagnostic ignored "-Wdeprecated-declarations"

// ---- SimRoute.swift
extern char *cc_route_describe_error(const void *box);
extern char *cc_route_describe_typed(const void *value, const void *type);
extern void cc_route_poll_state(void);
extern int cc_route_dump(const char *cls, int depth, const char *path);
extern int cc_route_call(const char *cls, const char *prop);

// ---- log

static double cc_t0;
static FILE *cc_logf;
static os_unfair_lock cc_loglock = OS_UNFAIR_LOCK_INIT;
static NSString *cc_outdir;

static double cc_now(void) { return CFAbsoluteTimeGetCurrent() - cc_t0; }

static double cc_proc_start(void) {
    struct kinfo_proc kp; size_t len = sizeof kp;
    int mib[4] = {CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()};
    if (sysctl(mib, 4, &kp, &len, NULL, 0) == 0 && kp.kp_proc.p_starttime.tv_sec)
        return (double)kp.kp_proc.p_starttime.tv_sec + kp.kp_proc.p_starttime.tv_usec / 1e6 - kCFAbsoluteTimeIntervalSince1970;
    return CFAbsoluteTimeGetCurrent();
}

void cc_route_log_c(const char *s) {
    double t = cc_now();
    os_unfair_lock_lock(&cc_loglock);
    if (!cc_logf && cc_outdir) cc_logf = fopen([[cc_outdir stringByAppendingPathComponent:@"route.txt"] fileSystemRepresentation], "a");
    if (cc_logf) { fprintf(cc_logf, "[%8.3f] %s\n", t, s); fflush(cc_logf); }
    os_unfair_lock_unlock(&cc_loglock);
    fprintf(stderr, "[route][%8.3f] %s\n", t, s);
}

static void cc_log(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
static void cc_log(const char *fmt, ...) {
    char buf[6000]; va_list ap; va_start(ap, fmt); vsnprintf(buf, sizeof buf, fmt, ap); va_end(ap);
    cc_route_log_c(buf);
}

static int cc_env_on(const char *k, int dflt) { const char *v = getenv(k); return v && *v ? atoi(v) != 0 : dflt; }

// "CGF+0x1234" for ChatGPT.framework, "MAIN+0x..." for the executable, basename otherwise
static int cc_fmt_addr(char *out, size_t n, const void *addr, int *is_app) {
    Dl_info di;
    if (is_app) *is_app = 0;
    if (!dladdr(addr, &di) || !di.dli_fname) return snprintf(out, n, "%p", addr);
    const char *b = strrchr(di.dli_fname, '/'); b = b ? b + 1 : di.dli_fname;
    const char *app = strstr(di.dli_fname, ".app/");
    if (is_app) *is_app = app != NULL && !strstr(di.dli_fname, "libGPTCompat16") && !strstr(di.dli_fname, "libRefAuto");
    if (strstr(di.dli_fname, "ChatGPT.framework/")) b = "CGF";
    else if (app && strcmp(app, ".app/ChatGPT") == 0) b = "MAIN";
    else if (strstr(di.dli_fname, "OpenAIXPlat.framework/")) b = "XPLAT";
    return snprintf(out, n, "%s+0x%lx", b, (unsigned long)((uintptr_t)addr - (uintptr_t)di.dli_fbase));
}

// ---- thrown Swift errors (libswiftCore's _swift_willThrow hook variable + swift_willThrowTypedImpl import)

#define CC_SITES 1024
static struct { const void *pc; unsigned n; } cc_sites[CC_SITES];
static os_unfair_lock cc_sitelock = OS_UNFAIR_LOCK_INIT;
static __thread int cc_in_throw;
static size_t (*cc_backtrace_async)(void **, size_t, uint32_t *);

static unsigned cc_site_count(const void *pc) {
    unsigned r = 0;
    os_unfair_lock_lock(&cc_sitelock);
    for (int i = 0; i < CC_SITES; i++) {
        if (cc_sites[i].pc == pc || !cc_sites[i].pc) { cc_sites[i].pc = pc; r = ++cc_sites[i].n; break; }
    }
    os_unfair_lock_unlock(&cc_sitelock);
    return r;
}

static void cc_report_throw(const char *kind, char *desc) {
    void *bt[48]; int n = backtrace(bt, 48);
    char line[3000]; int o = 0; const void *site = NULL; int shown = 0;
    line[0] = 0;
    for (int i = 1; i < n && shown < 16 && o < (int)sizeof line - 80; i++) {
        char a[200]; int app = 0; cc_fmt_addr(a, sizeof a, bt[i], &app);
        if (!site && app) site = bt[i];
        if (!site) continue;                      // skip our own frames and the runtime's
        o += snprintf(line + o, sizeof line - o, " %s", a); shown++;
    }
    if (!site) site = n > 1 ? bt[n > 2 ? 2 : 1] : NULL;
    unsigned cnt = cc_site_count(site);
    if (cnt <= 2 || (cnt & (cnt - 1)) == 0) {
        cc_log("[throw] %s x%u %s |%s", kind, cnt, desc ? desc : "?", line);
        if (cc_backtrace_async && cnt <= 2) {
            void *abt[24]; uint32_t tid = 0; size_t an = cc_backtrace_async(abt, 24, &tid);
            if (an > 24) an = 0;
            if (an > 1) {
                o = 0;
                for (size_t i = 0; i < an && o < (int)sizeof line - 80; i++) { char a[200]; cc_fmt_addr(a, sizeof a, abt[i], NULL); o += snprintf(line + o, sizeof line - o, " %s", a); }
                cc_log("[throw]    async(task %u):%s", tid, line);
            }
        }
    }
    free(desc);
}

static void cc_will_throw(void *box) {
    if (cc_in_throw || !box) return;
    cc_in_throw = 1;
    cc_report_throw("error", cc_route_describe_error(box));
    cc_in_throw = 0;
}

static void (*cc_orig_typed)(void *, void *, void *);
static void cc_will_throw_typed(void *value, void *type, void *conf) {
    if (!cc_in_throw && value && type) {
        cc_in_throw = 1;
        cc_report_throw("typed", cc_route_describe_typed(value, type));
        cc_in_throw = 0;
    }
    if (cc_orig_typed) cc_orig_typed(value, type, conf);
}

// Replace every GOT slot of the app's own images that holds `oldp` (works after dyld has bound them).
static int cc_rebind_ptr(const void *oldp, const void *newp) {
    int n = 0;
    for (uint32_t i = 0; i < _dyld_image_count(); i++) {
        const char *name = _dyld_get_image_name(i);
        if (!name || !strstr(name, ".app/") || strstr(name, "libGPTCompat16") || strstr(name, "libRefAuto")) continue;
        const struct mach_header_64 *h = (const void *)_dyld_get_image_header(i);
        intptr_t slide = _dyld_get_image_vmaddr_slide(i);
        const struct load_command *lc = (const void *)(h + 1);
        for (uint32_t k = 0; k < h->ncmds; k++, lc = (const void *)((const char *)lc + lc->cmdsize)) {
            if (lc->cmd != LC_SEGMENT_64) continue;
            const struct segment_command_64 *sg = (const void *)lc;
            if (strncmp(sg->segname, "__DATA", 6) != 0 && strncmp(sg->segname, "__AUTH", 6) != 0) continue;
            const struct section_64 *s = (const void *)(sg + 1);
            for (uint32_t j = 0; j < sg->nsects; j++) {
                uint32_t type = s[j].flags & SECTION_TYPE;
                if (type != S_NON_LAZY_SYMBOL_POINTERS && type != S_LAZY_SYMBOL_POINTERS && strncmp(s[j].sectname, "__got", 16) != 0 && strncmp(s[j].sectname, "__auth_got", 16) != 0) continue;
                const void **p = (const void **)(s[j].addr + slide); size_t cnt = s[j].size / sizeof(void *);
                for (size_t q = 0; q < cnt; q++) {
                    if (p[q] != oldp) continue;
                    vm_address_t page = (vm_address_t)&p[q] & ~(vm_address_t)(vm_page_size - 1);
                    if (vm_protect(mach_task_self(), page, vm_page_size, 0, VM_PROT_READ | VM_PROT_WRITE | VM_PROT_COPY) != KERN_SUCCESS) continue;
                    p[q] = newp; n++;
                }
            }
        }
    }
    return n;
}

static void cc_hook_throws(void) {
    cc_backtrace_async = dlsym(RTLD_DEFAULT, "backtrace_async");
    _Atomic(void *) *var = dlsym(RTLD_DEFAULT, "_swift_willThrow");
    if (var) atomic_store(var, (void *)cc_will_throw);
    void *typed = dlsym(RTLD_DEFAULT, "swift_willThrowTypedImpl");
    int n = 0;
    if (typed) { cc_orig_typed = typed; n = cc_rebind_ptr(typed, (const void *)cc_will_throw_typed); }
    cc_log("[init] throw hook: var=%p typedImpl=%p rebound=%d backtrace_async=%p", var, typed, n, cc_backtrace_async);
}

// ---- URL session tasks: one line when a task starts, one when it completes (host + path only)

static NSHashTable *cc_tasks;
static os_unfair_lock cc_tasklock = OS_UNFAIR_LOCK_INIT;
static char kSeq, kStart;
static unsigned cc_taskseq;

static NSString *cc_req_desc(NSURLRequest *r) {
    NSURL *u = r.URL;
    // Paths may include resource IDs. Keep only known, non-user route categories.
    NSString *component = @"other";
    for (NSString *k in @[@"health", @"healthcheck", @"bootstrap", @"preauth", @"auth", @"config", @"settings", @"accounts", @"conversation", @"conversations"]) {
        if ([u.path.lowercaseString.pathComponents containsObject:k]) { component=k; break; }
    }
    return [NSString stringWithFormat:@"%@ %@ /%@",r.HTTPMethod ?: @"GET",u.host ?: @"-",component];
}

static void cc_task_resumed(NSURLSessionTask *t) {
    BOOL first = NO; unsigned seq = 0;
    os_unfair_lock_lock(&cc_tasklock);
    if (!objc_getAssociatedObject(t, &kSeq)) {
        first = YES; seq = ++cc_taskseq;
        objc_setAssociatedObject(t, &kSeq, @(seq), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(t, &kStart, @(cc_now()), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [cc_tasks addObject:t];
    }
    os_unfair_lock_unlock(&cc_tasklock);
    if (!first) return;
    NSURLRequest *r = t.currentRequest ?: t.originalRequest;
    cc_log("[net] > #%u %s body=%lu %s", seq, cc_req_desc(r).UTF8String, (unsigned long)r.HTTPBody.length, class_getName(object_getClass(t)));
}

static void cc_poll_tasks(void) {
    os_unfair_lock_lock(&cc_tasklock);
    NSArray *all = [cc_tasks.allObjects retain];
    os_unfair_lock_unlock(&cc_tasklock);
    for (NSURLSessionTask *t in all) {
        if (t.state != NSURLSessionTaskStateCompleted) continue;
        os_unfair_lock_lock(&cc_tasklock); [cc_tasks removeObject:t]; os_unfair_lock_unlock(&cc_tasklock);
        NSHTTPURLResponse *resp = (NSHTTPURLResponse *)t.response; NSError *e = t.error;
        double st = [objc_getAssociatedObject(t, &kStart) doubleValue];
        cc_log("[net] < #%u status=%ld bytes=%lld dur=%.2f%s%s %s", [objc_getAssociatedObject(t, &kSeq) unsignedIntValue],
               [resp isKindOfClass:NSHTTPURLResponse.class] ? (long)resp.statusCode : 0L, t.countOfBytesReceived, cc_now() - st,
               e ? " err=" : "", e ? [NSString stringWithFormat:@"%@/%ld", e.domain, (long)e.code].UTF8String : "",
               cc_req_desc(t.currentRequest ?: t.originalRequest).UTF8String);
    }
    [all release];
}

static void cc_hook_net(void) {
    cc_tasks = [[NSHashTable weakObjectsHashTable] retain];
    NSURLSession *s = [NSURLSession sessionWithConfiguration:[NSURLSessionConfiguration ephemeralSessionConfiguration]];
    NSURLSessionTask *t = [s dataTaskWithURL:[NSURL URLWithString:@"https://invalid.invalid/"]];
    int hooked = 0;
    for (Class c = object_getClass(t); c; c = class_getSuperclass(c)) {
        unsigned cnt = 0; Method *ml = class_copyMethodList(c, &cnt);
        for (unsigned i = 0; i < cnt; i++) {
            if (method_getName(ml[i]) != @selector(resume)) continue;
            IMP orig = method_getImplementation(ml[i]);
            method_setImplementation(ml[i], imp_implementationWithBlock(^(NSURLSessionTask *me) {
                cc_task_resumed(me);
                ((void (*)(id, SEL))orig)(me, @selector(resume));
            }));
            hooked++;
        }
        free(ml);
    }
    [t cancel]; [s invalidateAndCancel];
    dispatch_source_t tm = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_queue_create("cc.route.net", NULL));
    dispatch_source_set_timer(tm, DISPATCH_TIME_NOW, 50 * NSEC_PER_MSEC, 10 * NSEC_PER_MSEC);
    dispatch_source_set_event_handler(tm, ^{ cc_poll_tasks(); });
    dispatch_resume(tm);
    cc_log("[init] net hook: resume implementations hooked=%d", hooked);
}

// ---- ASAuthorizationController (passkey / Sign in with Apple requests)

static void cc_log_asauth(ASAuthorizationController *c, const char *how, NSUInteger opts) {
    NSMutableArray *names = [NSMutableArray array];
    for (id r in c.authorizationRequests) [names addObject:NSStringFromClass([r class])];
    cc_log("[asauth] %s options=%lu requests=%s delegate=%s", how, (unsigned long)opts, [names componentsJoinedByString:@","].UTF8String,
           class_getName(object_getClass(c.delegate)));
}

static void cc_asauth_fail(ASAuthorizationController *c) {
    [c retain];
    dispatch_async(dispatch_get_main_queue(), ^{
        NSError *e = [NSError errorWithDomain:ASAuthorizationErrorDomain code:1001 userInfo:nil];
        id d = c.delegate;
        if ([d respondsToSelector:@selector(authorizationController:didCompleteWithError:)]) [d authorizationController:c didCompleteWithError:e];
        cc_log("[asauth] failed at once (CC_ROUTE_NOPASSKEY) delegate=%s", class_getName(object_getClass(d)));
        [c release];
    });
}

static void cc_hook_asauth(void) {
    Class c = NSClassFromString(@"ASAuthorizationController");
    BOOL fail = cc_env_on("CC_ROUTE_NOPASSKEY", 0);
    Method m = c ? class_getInstanceMethod(c, @selector(performRequests)) : NULL;
    if (m) {
        IMP orig = method_getImplementation(m);
        method_setImplementation(m, imp_implementationWithBlock(^(ASAuthorizationController *me) {
            cc_log_asauth(me, "performRequests", 0);
            if (fail) cc_asauth_fail(me); else ((void (*)(id, SEL))orig)(me, @selector(performRequests));
        }));
    }
    SEL so = NSSelectorFromString(@"performRequestsWithOptions:");
    Method m2 = c ? class_getInstanceMethod(c, so) : NULL;
    if (m2) {
        IMP orig = method_getImplementation(m2);
        method_setImplementation(m2, imp_implementationWithBlock(^(ASAuthorizationController *me, NSUInteger opts) {
            cc_log_asauth(me, "performRequestsWithOptions", opts);
            if (fail) cc_asauth_fail(me); else ((void (*)(id, SEL, NSUInteger))orig)(me, so, opts);
        }));
    }
    cc_log("[init] asauth hook: performRequests=%d withOptions=%d failAtOnce=%d", m != NULL, m2 != NULL, fail);
}

// ---- live instances of a class (malloc zone enumeration; the callback must not allocate)

typedef struct { uintptr_t cls; size_t need; const void **out; int max, n; } cc_scan;

static kern_return_t cc_reader(task_t task, vm_address_t addr, vm_size_t size, void **local) { *local = (void *)addr; return KERN_SUCCESS; }

static int cc_readable(const void *p, size_t n) {
    char buf[64]; vm_size_t got = 0;
    return p && n <= sizeof buf && vm_read_overwrite(mach_task_self(), (vm_address_t)p, n, (vm_address_t)buf, &got) == KERN_SUCCESS;
}

static void cc_range_cb(task_t task, void *ctx, unsigned type, vm_range_t *ranges, unsigned count) {
    cc_scan *s = ctx;
    for (unsigned i = 0; i < count; i++) {
        if (ranges[i].size < s->need || ranges[i].size < 16) continue;
        uintptr_t isa = *(const uintptr_t *)ranges[i].address;
        if ((isa & 0x007ffffffffffff8ULL) != s->cls && isa != s->cls) continue;
        if (s->n < s->max) s->out[s->n++] = (const void *)ranges[i].address;
    }
}

int cc_route_instances(const void *cls, const void **out, int max) {
    if (!cls || max <= 0) return 0;
    cc_scan s = { (uintptr_t)cls, class_getInstanceSize((Class)(void *)cls), out, max, 0 };
    vm_address_t *zones = NULL; unsigned zc = 0;
    if (malloc_get_all_zones(TASK_NULL, cc_reader, &zones, &zc) != KERN_SUCCESS) return 0;
    for (unsigned i = 0; i < zc; i++) {
        malloc_zone_t *z = (malloc_zone_t *)zones[i];
        if (!cc_readable(z, sizeof(void *) * 8) || !cc_readable(z->introspect, sizeof(void *) * 8)) continue;
        if (!z->introspect->enumerator || !z->introspect->force_lock || !z->introspect->force_unlock) continue;
        z->introspect->force_lock(z);
        z->introspect->enumerator(TASK_NULL, &s, MALLOC_PTR_IN_USE_RANGE_TYPE, (vm_address_t)z, cc_reader, cc_range_cb);
        z->introspect->force_unlock(z);
    }
    return s.n;
}

// ---- accessibility tree, taps, text, screenshots

static void cc_enable_ax(void) {
    void *h = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW);
    void (*app)(int) = h ? dlsym(h, "_AXSApplicationAccessibilitySetEnabled") : NULL;
    void (*aut)(int) = h ? dlsym(h, "_AXSSetAutomationEnabled") : NULL;
    if (app) app(1);
    if (aut) aut(1);
}

static NSArray<UIWindow *> *cc_windows(void) {
    NSMutableArray *a = [NSMutableArray array];
    for (UIScene *s in UIApplication.sharedApplication.connectedScenes)
        if ([s isKindOfClass:UIWindowScene.class]) [a addObjectsFromArray:((UIWindowScene *)s).windows];
    [a sortUsingComparator:^NSComparisonResult(UIWindow *x, UIWindow *y) { return x.windowLevel < y.windowLevel ? NSOrderedAscending : x.windowLevel > y.windowLevel ? NSOrderedDescending : NSOrderedSame; }];
    return a;
}

// visit every accessibility element; stop when the block returns YES
static BOOL cc_walk_ax(id e, int depth, NSHashTable *seen, BOOL (^visit)(id e, int depth)) {
    if (!e || depth > 60 || seen.count >= 3000 || [seen containsObject:e]) return NO;
    [seen addObject:e];
    if (visit(e, depth)) return YES;
    NSArray *kids = nil;
    @try { kids = [e accessibilityElements]; } @catch (id x) {}
    if (!kids.count) {
        NSInteger n = 0; @try { n = [e accessibilityElementCount]; } @catch (id x) {}
        if (n > 0 && n != NSNotFound) {
            NSMutableArray *a = [NSMutableArray array];
            for (NSInteger i = 0; i < n && i < 500; i++) { id c = nil; @try { c = [e accessibilityElementAtIndex:i]; } @catch (id x) {} if (c) [a addObject:c]; }
            kids = a;
        }
    }
    for (id c in kids) if (cc_walk_ax(c, depth + 1, seen, visit)) return YES;
    if ([e isKindOfClass:UIView.class])
        for (UIView *c in ((UIView *)e).subviews) if (cc_walk_ax(c, depth + 1, seen, visit)) return YES;
    return NO;
}

void cc_route_walk(id root, void (^visit)(id)) {
    NSHashTable *seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality | NSPointerFunctionsStrongMemory];
    cc_walk_ax(root, 0, seen, ^BOOL(id item, int depth) {
        visit(item);
        return NO;
    });
}

static NSString *cc_ax_text(id e) {
    NSString *l = nil, *i = nil;
    @try { l = [e accessibilityLabel]; } @catch (id x) {}
    @try { if ([e respondsToSelector:@selector(accessibilityIdentifier)]) i = [e accessibilityIdentifier]; } @catch (id x) {}
    if (![l isKindOfClass:NSString.class] || [l containsString:@"@"] || [l containsString:@"://"]) l = nil;
    if (![i isKindOfClass:NSString.class] || [i containsString:@"@"] || [i containsString:@"://"]) i = nil;
    if (!l.length && !i.length) return nil;
    return [NSString stringWithFormat:@"%@\x1f%@", l ?: @"", i ?: @""];
}

static BOOL cc_ax_match(id e, NSString *want) {
    NSString *t = cc_ax_text(e); if (!t) return NO;
    NSArray *parts = [t componentsSeparatedByString:@"\x1f"];
    if ([want hasPrefix:@"="]) {
        NSString *w = [want substringFromIndex:1];
        return [parts[0] caseInsensitiveCompare:w] == NSOrderedSame || [parts[1] caseInsensitiveCompare:w] == NSOrderedSame;
    }
    return [parts[0] rangeOfString:want options:NSCaseInsensitiveSearch].location != NSNotFound ||
           [parts[1] rangeOfString:want options:NSCaseInsensitiveSearch].location != NSNotFound;
}

static id cc_find(NSString *want) {
    __block id found = nil;
    for (UIWindow *w in cc_windows().reverseObjectEnumerator) {      // topmost window first
        NSHashTable *seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality | NSPointerFunctionsStrongMemory];
        cc_walk_ax(w, 0, seen, ^BOOL(id e, int d) { if (cc_ax_match(e, want)) { found = e; return YES; } return NO; });
        if (found) break;
    }
    return found;
}

static void cc_labels(const char *tag) {
    NSMutableString *out = [NSMutableString string]; __block int n = 0;
    for (UIWindow *w in cc_windows()) {
        [out appendFormat:@"\n  window %@ level=%.0f key=%d hidden=%d root=%@", NSStringFromClass(w.class), w.windowLevel, w.isKeyWindow, w.hidden, NSStringFromClass(w.rootViewController.class)];
        NSHashTable *seen = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality | NSPointerFunctionsStrongMemory];
        cc_walk_ax(w, 0, seen, ^BOOL(id e, int d) {
            NSString *t = cc_ax_text(e); if (!t || n > 400) return NO;
            NSArray *p = [t componentsSeparatedByString:@"\x1f"];
            UIAccessibilityTraits tr = 0; @try { tr = [e accessibilityTraits]; } @catch (id x) {}
            CGRect f = CGRectZero; @try { f = [e accessibilityFrame]; } @catch (id x) {}
            NSString *l = [p[0] length] > 90 ? [[p[0] substringToIndex:90] stringByAppendingString:@"..."] : p[0];
            l = [l stringByReplacingOccurrencesOfString:@"\n" withString:@" / "];
            [out appendFormat:@"\n    %@ | %@%@%@ | %@%@ | %.0f,%.0f %.0fx%.0f", NSStringFromClass([e class]), l,
             [p[1] length] ? @" #" : @"", p[1], (tr & UIAccessibilityTraitButton) ? @"button " : @"", (tr & UIAccessibilityTraitNotEnabled) ? @"disabled " : @"",
             f.origin.x, f.origin.y, f.size.width, f.size.height];
            n++;
            return NO;
        });
    }
    cc_route_log_c([NSString stringWithFormat:@"[labels] %s (%d)%@", tag, n, out].UTF8String);
}

static void cc_vcs_of(UIViewController *vc, int depth, NSMutableString *out) {
    if (!vc || depth > 12) return;
    [out appendFormat:@"\n    %*s%@%@", depth * 2, "", NSStringFromClass(vc.class), vc.isViewLoaded && vc.view.window ? @"" : @" (off-window)"];
    for (UIViewController *c in vc.childViewControllers) cc_vcs_of(c, depth + 1, out);
    if (vc.presentedViewController && vc.presentedViewController.presentingViewController == vc) {
        [out appendFormat:@"\n    %*s-> presents", depth * 2, ""];
        cc_vcs_of(vc.presentedViewController, depth + 1, out);
    }
}

static void cc_vcs(void) {
    NSMutableString *out = [NSMutableString string];
    for (UIWindow *w in cc_windows()) { [out appendFormat:@"\n  window %@ key=%d", NSStringFromClass(w.class), w.isKeyWindow]; cc_vcs_of(w.rootViewController, 0, out); }
    cc_route_log_c([@"[vcs]" stringByAppendingString:out].UTF8String);
}

static BOOL cc_tap(NSString *want) {
    id e = cc_find(want);
    if (!e) { cc_log("[tap] '%s' not found", want.UTF8String); return NO; }
    BOOL ok = NO; @try { ok = [e accessibilityActivate]; } @catch (id x) {}
    if (!ok && [e isKindOfClass:UIControl.class]) { [(UIControl *)e sendActionsForControlEvents:UIControlEventTouchUpInside]; ok = YES; }
    cc_log("[tap] '%s' -> %s activated=%d", want.UTF8String, class_getName(object_getClass(e)), ok);
    return ok;
}

static void cc_shot(NSString *name) {
    NSArray<UIWindow *> *ws = cc_windows(); if (!ws.count) { cc_log("[shot] %s: no window", name.UTF8String); return; }
    CGRect b = ws.firstObject.screen.bounds;
    UIGraphicsImageRendererFormat *f = [UIGraphicsImageRendererFormat preferredFormat]; f.scale = 2; f.opaque = YES;
    UIGraphicsImageRenderer *r = [[[UIGraphicsImageRenderer alloc] initWithSize:b.size format:f] autorelease];
    NSData *png = [r PNGDataWithActions:^(UIGraphicsImageRendererContext *c) {
        [UIColor.magentaColor setFill]; UIRectFill(b);            // magenta = nothing drew there
        for (UIWindow *w in ws) if (!w.hidden) [w drawViewHierarchyInRect:w.frame afterScreenUpdates:NO];
    }];
    NSString *p = [cc_outdir stringByAppendingPathComponent:[name stringByAppendingString:@".png"]];
    [png writeToFile:p atomically:YES];
    cc_log("[shot] %s (%lu bytes, %lu windows)", name.UTF8String, (unsigned long)png.length, (unsigned long)ws.count);
}

static id cc_first_responder;
@interface UIResponder (CCRoute) @end
@implementation UIResponder (CCRoute)
- (void)cc_routeCaptureFirstResponder:(id)sender { cc_first_responder = self; }
@end

static void cc_type(NSString *text) {
    cc_first_responder = nil;
    [UIApplication.sharedApplication sendAction:@selector(cc_routeCaptureFirstResponder:) to:nil from:nil forEvent:nil];
    id fr = cc_first_responder;
    if ([fr conformsToProtocol:@protocol(UIKeyInput)]) { [(id<UIKeyInput>)fr insertText:text]; cc_log("[type] '%s' -> %s", text.UTF8String, class_getName(object_getClass(fr))); }
    else cc_log("[type] no key-input first responder (%s)", fr ? class_getName(object_getClass(fr)) : "nil");
}

// ---- script

static NSArray<NSString *> *cc_steps; static NSUInteger cc_step_i;
static void cc_next(void);
static void cc_after(double s, dispatch_block_t b) { dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(s * NSEC_PER_SEC)), dispatch_get_main_queue(), b); }

static void cc_wait(NSString *want, BOOL gone, double deadline, double started) {
    BOOL present = cc_find(want) != nil;
    if (present != gone) { cc_log("[wait] '%s' %s after %.2f s", want.UTF8String, gone ? "gone" : "found", cc_now() - started); cc_next(); return; }
    if (cc_now() > deadline) { cc_log("[wait] '%s' TIMEOUT after %.2f s", want.UTF8String, cc_now() - started); cc_labels("at timeout"); cc_next(); return; }
    cc_after(0.2, ^{ cc_wait(want, gone, deadline, started); });
}

static void cc_next(void) {
    if (cc_step_i >= cc_steps.count) { cc_log("[script] done"); return; }
    NSString *st = [cc_steps[cc_step_i++] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
    NSRange r = [st rangeOfString:@":"];
    NSString *cmd = r.location == NSNotFound ? st : [st substringToIndex:r.location];
    NSString *arg = r.location == NSNotFound ? @"" : ([[st substringFromIndex:r.location + 1] stringByRemovingPercentEncoding] ?: [st substringFromIndex:r.location + 1]);
    double num = 0; NSString *head = arg;
    NSRange at = [arg rangeOfString:@"@" options:NSBackwardsSearch];
    if (at.location != NSNotFound) { num = [[arg substringFromIndex:at.location + 1] doubleValue]; head = [arg substringToIndex:at.location]; }
    cc_log("[script] %lu/%lu %s", (unsigned long)cc_step_i, (unsigned long)cc_steps.count, st.UTF8String);
    double delay = 0.05;
    @try {
        if ([cmd isEqualToString:@"wait"] || [cmd isEqualToString:@"waitgone"]) { cc_wait(head, [cmd isEqualToString:@"waitgone"], cc_now() + (num > 0 ? num : 60), cc_now()); return; }
        else if ([cmd isEqualToString:@"tap"]) { cc_tap(arg); delay = 0.3; }
        else if ([cmd isEqualToString:@"sleep"]) delay = arg.doubleValue;
        else if ([cmd isEqualToString:@"shot"]) cc_shot(arg);
        else if ([cmd isEqualToString:@"labels"]) cc_labels(arg.UTF8String);
        else if ([cmd isEqualToString:@"vcs"]) cc_vcs();
        else if ([cmd isEqualToString:@"type"]) cc_type(arg);
        else if ([cmd isEqualToString:@"state"]) cc_route_poll_state();
        else if ([cmd isEqualToString:@"dump"]) {
            NSString *p = [cc_outdir stringByAppendingPathComponent:[NSString stringWithFormat:@"dump_%@.txt", head]];
            int n = cc_route_dump(head.UTF8String, num > 0 ? (int)num : 6, p.fileSystemRepresentation);
            cc_log("[dump] %s instances=%d", head.UTF8String, n);
        } else if ([cmd isEqualToString:@"call"]) {
            NSRange sl = [arg rangeOfString:@"/"];
            if (sl.location != NSNotFound) cc_log("[call] %s -> %d", arg.UTF8String, cc_route_call([arg substringToIndex:sl.location].UTF8String, [arg substringFromIndex:sl.location + 1].UTF8String));
        } else cc_log("[script] unknown step '%s'", st.UTF8String);
    } @catch (id x) { cc_log("[script] exception in '%s': %s", st.UTF8String, [[x description] UTF8String]); }
    cc_after(delay, ^{ cc_next(); });
}

// ---- start

static void cc_note(NSString *name, const char *what) {
    [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *n) {
        static NSMutableSet *once; if (!once) once = [NSMutableSet new];
        @synchronized (once) { if ([once containsObject:name]) return; [once addObject:name]; }
        cc_log("[mark] %s", what);
    }];
}

__attribute__((constructor)) static void cc_route_init(void) {
    // Isolate startup errors from interaction, state and network tracing.
    int errorsOnly = cc_env_on("CC_ERRORS_ONLY", 0);
    if (!getenv("SIMULATOR_DEVICE_NAME") || (!errorsOnly && !cc_env_on("CC_ROUTE", 0))) return;
    cc_t0 = cc_proc_start();
    cc_outdir = [[NSTemporaryDirectory() stringByAppendingPathComponent:@"cc_out"] retain];
    [NSFileManager.defaultManager createDirectoryAtPath:cc_outdir withIntermediateDirectories:YES attributes:nil error:NULL];
#ifdef CC_REF
    cc_log("[init] reference automation dylib loaded (unpatched app), iOS %s", UIDevice.currentDevice.systemVersion.UTF8String);
#else
    cc_log("[init] route diagnostics loaded (compat build), iOS %s", UIDevice.currentDevice.systemVersion.UTF8String);
#endif
    if (errorsOnly) { cc_hook_throws(); return; }
    if (cc_env_on("CC_ROUTE_THROWS", 1)) cc_hook_throws();
    if (cc_env_on("CC_ROUTE_NET", 1)) cc_hook_net();
    cc_hook_asauth();
    cc_enable_ax();
    cc_note(UIApplicationDidFinishLaunchingNotification, "UIApplicationDidFinishLaunching");
    cc_note(UISceneWillConnectNotification, "UISceneWillConnect");
    cc_note(UIWindowDidBecomeKeyNotification, "first UIWindowDidBecomeKey");
    cc_note(UIApplicationDidBecomeActiveNotification, "UIApplicationDidBecomeActive");
    dispatch_async(dispatch_get_main_queue(), ^{
        cc_log("[mark] main queue running");
        dispatch_source_t tm = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
        dispatch_source_set_timer(tm, DISPATCH_TIME_NOW, 50 * NSEC_PER_MSEC, 10 * NSEC_PER_MSEC);
        dispatch_source_set_event_handler(tm, ^{ cc_route_poll_state(); });
        dispatch_resume(tm);
        const char *tl = getenv("CC_ROUTE_TL");
        if (tl && *tl) {
            double iv = atof(tl); const char *c = strchr(tl, ','); int count = c ? atoi(c + 1) : 20;
            if (iv < 0.1) iv = 0.5;
            __block int k = 0;
            dispatch_source_t ts = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
            dispatch_source_set_timer(ts, DISPATCH_TIME_NOW, (uint64_t)(iv * NSEC_PER_SEC), 20 * NSEC_PER_MSEC);
            dispatch_source_set_event_handler(ts, ^{
                if (k++ >= count) { dispatch_source_cancel(ts); return; }
                if (cc_windows().count) cc_shot([NSString stringWithFormat:@"tl_%05.1f", cc_now()]);
            });
            dispatch_resume(ts);
        }
        const char *sc = getenv("CC_ROUTE_SCRIPT");
        if (sc && *sc) {
            cc_steps = [[@(sc) componentsSeparatedByString:@";"] retain];
            cc_after(0.5, ^{ cc_next(); });
        }
    });
}
#endif
