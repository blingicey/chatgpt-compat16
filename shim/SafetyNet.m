// MRC. Record compatibility failures only. Never capture app stderr or payloads.
#import <execinfo.h>
#import <TargetConditionals.h>
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <objc/objc-exception.h>
#import <mach/mach.h>
#import <mach-o/dyld.h>
#import <mach-o/loader.h>
#import <os/lock.h>
#import <os/log.h>
#import <dlfcn.h>
#import <errno.h>
#import <fcntl.h>
#import <poll.h>
#import <pthread.h>
#import <signal.h>
#import <stdarg.h>
#import <stdatomic.h>
#import <stdint.h>
#import <stdio.h>
#import <stdlib.h>
#import <string.h>
#import <sys/stat.h>
#import <sys/sysctl.h>
#import <sys/time.h>
#import <sys/ucontext.h>
#import <sys/xattr.h>
#import <time.h>
#import <unistd.h>
#import "SafetyNet.h"

extern void gptc_zero_imp(void);                 // SafetyNetAsm.s
extern uintptr_t gptc_strip_pac(uintptr_t);      // SafetyNetAsm.s

#pragma mark - string builder (async-signal-safe: no locks, no allocation)

typedef struct { char *p, *e; } gptc_sb;
static inline gptc_sb sb_make(char *buf, size_t cap) { gptc_sb b = {buf, buf + cap - 1}; return b; }   // keeps 1 byte for a terminator
static void sb_c(gptc_sb *b, char c) { if (b->p < b->e) *b->p++ = c; }
static void sb_s(gptc_sb *b, const char *s) { if (!s) s = "(null)"; while (*s && b->p < b->e) *b->p++ = *s++; }
static void sb_sn(gptc_sb *b, const char *s, size_t max) { if (!s) s = "(null)"; while (*s && max-- && b->p < b->e) *b->p++ = *s++; }
static void sb_u(gptc_sb *b, uint64_t v, unsigned base, int mindigits) {
    char t[24]; int n = 0;
    do { t[n++] = "0123456789abcdef"[v % base]; v /= base; } while (v && n < 24);
    while (n < mindigits && n < 24) t[n++] = '0';
    while (n) sb_c(b, t[--n]);
}
static void sb_hex(gptc_sb *b, uint64_t v) { sb_s(b, "0x"); sb_u(b, v, 16, 1); }

#pragma mark - loaded images (readers take no lock: usable from a signal handler)

#define GPTC_MAX_IMAGES 3072
typedef struct {
    uintptr_t start, end;            // the image's __TEXT segment
    char name[96];                   // basename survives unload
    uint8_t is_main;                 // MH_EXECUTE
} gptc_image;
static gptc_image g_images[GPTC_MAX_IMAGES];
static _Atomic int g_image_count;
static os_unfair_lock g_image_lock = OS_UNFAIR_LOCK_INIT;      // writers only

static void gptc_image_add(const struct mach_header *mh0, const char *path) {
    const struct mach_header_64 *mh = (const struct mach_header_64 *)mh0;
    if (!mh || mh->magic != MH_MAGIC_64) return;
    uintptr_t start = (uintptr_t)mh, text_size = 0; BOOL have_text = NO;
    const struct load_command *lc = (const struct load_command *)(mh + 1);
    for (uint32_t i = 0; i < mh->ncmds; i++, lc = (const struct load_command *)((const char *)lc + lc->cmdsize)) {
        if (lc->cmd != LC_SEGMENT_64) continue;
        const struct segment_command_64 *sg = (const struct segment_command_64 *)lc;
        if (!strcmp(sg->segname, "__TEXT")) { text_size = sg->vmsize; have_text = YES; }
    }
    if (!have_text) return;
    const char *name = "?";
    if (path) { const char *s = strrchr(path, '/'); name = s ? s + 1 : path; }
    os_unfair_lock_lock(&g_image_lock);
    int n = atomic_load(&g_image_count), known = 0;
    for (int i = 0; i < n; i++) if (g_images[i].start == start) { known = 1; break; }
    if (!known && n < GPTC_MAX_IMAGES) {
        gptc_image im = {start, start + text_size, {0}, mh->filetype == MH_EXECUTE};
        strlcpy(im.name, name, sizeof im.name);
        g_images[n] = im;
        atomic_store(&g_image_count, n + 1);        // published only after the entry is complete
    }
    os_unfair_lock_unlock(&g_image_lock);
}

static void gptc_image_added(const struct mach_header *mh, intptr_t slide) {
    uintptr_t start = (uintptr_t)mh;
    int n = atomic_load(&g_image_count);
    for (int i = 0; i < n; i++) if (g_images[i].start == start) return;     // registered by gptc_images_init with its dyld name
    Dl_info di;
    gptc_image_add(mh, (dladdr(mh, &di) && di.dli_fname) ? di.dli_fname : NULL);
}

static void gptc_images_init(void) {
    uint32_t c = _dyld_image_count();
    for (uint32_t i = 0; i < c; i++) gptc_image_add(_dyld_get_image_header(i), _dyld_get_image_name(i));
    _dyld_register_func_for_add_image(gptc_image_added);       // images loaded later
}

static const gptc_image *gptc_image_find(uintptr_t a) {
    int n = atomic_load(&g_image_count);
    for (int i = 0; i < n; i++) if (a >= g_images[i].start && a < g_images[i].end) return &g_images[i];
    return NULL;
}

// "Image+0x1234": offset from the Mach-O header, as in an .ips. The app executable is written
// "ChatGPT(main)" because ChatGPT.framework's binary has the same file name.
static void sb_addr(gptc_sb *b, uintptr_t a) {
    a = gptc_strip_pac(a);
    const gptc_image *im = gptc_image_find(a);
    if (!im) { sb_hex(b, a); return; }
    sb_s(b, im->name); if (im->is_main) sb_s(b, "(main)");
    sb_c(b, '+'); sb_hex(b, a - im->start);
}

static BOOL gptc_addr_in(uintptr_t a, const char *image) {
    const gptc_image *im = gptc_image_find(gptc_strip_pac(a));
    return im && !strcmp(im->name, image);
}

#pragma mark - log file

#define GPTC_NOECHO 1                       // file only: not mirrored to os_log / the original stderr
static int g_log_fd = -1;                   // never changes once opened (rotation dup2()s onto it)
static _Atomic long g_log_size;
static long g_log_limit = 1 << 20;
static char g_log_path[1024], g_log_prev[1024];
static os_unfair_lock g_rot_lock = OS_UNFAIR_LOCK_INIT;
static pthread_once_t g_log_once = PTHREAD_ONCE_INIT;
static struct timeval g_proc_start;
static long g_gmtoff;

static void gptc_log_open(void) {
    struct kinfo_proc kp; size_t len = sizeof kp; int mib[4] = {CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()};
    memset(&kp, 0, sizeof kp);
    if (sysctl(mib, 4, &kp, &len, NULL, 0) == 0 && kp.kp_proc.p_starttime.tv_sec) g_proc_start = kp.kp_proc.p_starttime;
    else gettimeofday(&g_proc_start, NULL);
    time_t t = time(NULL); struct tm tm; memset(&tm, 0, sizeof tm);
    if (localtime_r(&t, &tm)) g_gmtoff = tm.tm_gmtoff;
#if TARGET_OS_SIMULATOR
    const char *lim = getenv("CC_SAFETY_ROTATE");
    if (getenv("SIMULATOR_DEVICE_NAME") && lim && atol(lim) >= 4096) g_log_limit = atol(lim);
#endif
    const char *home = getenv("HOME");
    char dir[900];
    if (home && *home) snprintf(dir, sizeof dir, "%s/Documents", home);
    else snprintf(dir, sizeof dir, "%s/Documents", [NSHomeDirectory() fileSystemRepresentation] ?: "/tmp");
    mkdir(dir, 0755);
    snprintf(g_log_path, sizeof g_log_path, "%s/GPTCompat16.log", dir);
    snprintf(g_log_prev, sizeof g_log_prev, "%s/GPTCompat16.prev.log", dir);
    struct stat st;
    if (stat(g_log_path, &st) == 0 && st.st_size > g_log_limit) rename(g_log_path, g_log_prev);
    int fd = open(g_log_path, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC | O_NOFOLLOW, 0600);
    if (fd >= 0 && fd < 3) { int hi = fcntl(fd, F_DUPFD_CLOEXEC, 10); close(fd); fd = hi; }    // keep off the standard descriptors
    if (fd >= 0 && fstat(fd, &st) == 0) atomic_store(&g_log_size, (long)st.st_size);
    g_log_fd = fd;
}

static void gptc_log_rotate(void) {
    if (g_log_fd < 0) return;
    os_unfair_lock_lock(&g_rot_lock);
    if (atomic_load(&g_log_size) > g_log_limit) {
        rename(g_log_path, g_log_prev);
        int fd = open(g_log_path, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC | O_NOFOLLOW, 0600);
        if (fd >= 0) {
            int replaced = dup2(fd, g_log_fd);
            close(fd); // dup2 atomically replaces the destination, but clears close-on-exec.
            if (replaced < 0) {
                atomic_store(&g_log_size, 0);
                os_unfair_lock_unlock(&g_rot_lock);
                return;
            }
            (void)fcntl(g_log_fd, F_SETFD, FD_CLOEXEC);
            static const char note[] = "---- rotated: the earlier part of this session is in GPTCompat16.prev.log ----\n";
            atomic_store(&g_log_size, (long)write(g_log_fd, note, sizeof note - 1));
        } else atomic_store(&g_log_size, 0);            // could not reopen: keep appending to the renamed file
    }
    os_unfair_lock_unlock(&g_rot_lock);
}

// "HH:MM:SS.mmm +seconds-since-process-start thread " (M = main thread, T<id> otherwise)
static void sb_prefix(gptc_sb *b) {
    struct timeval tv; gettimeofday(&tv, NULL);
    long day = (long)((tv.tv_sec + g_gmtoff) % 86400); if (day < 0) day += 86400;
    sb_u(b, day / 3600, 10, 2); sb_c(b, ':'); sb_u(b, day / 60 % 60, 10, 2); sb_c(b, ':'); sb_u(b, day % 60, 10, 2);
    sb_c(b, '.'); sb_u(b, tv.tv_usec / 1000, 10, 3);
    long long us = (long long)(tv.tv_sec - g_proc_start.tv_sec) * 1000000 + (tv.tv_usec - g_proc_start.tv_usec);
    if (us < 0) us = 0;
    sb_s(b, " +"); sb_u(b, us / 1000000, 10, 1); sb_c(b, '.'); sb_u(b, us / 1000 % 1000, 10, 3);
    if (pthread_main_np()) sb_s(b, " M ");
    else { uint64_t tid = 0; pthread_threadid_np(NULL, &tid); sb_s(b, " T"); sb_u(b, tid, 10, 1); sb_c(b, ' '); }
}

static __thread int t_in_echo;

static void gptc_write_line(const char *text, int flags) {
    pthread_once(&g_log_once, gptc_log_open);
    char line[2400]; gptc_sb b = sb_make(line, sizeof line - 1);
    sb_prefix(&b);
    char *body = b.p;
    sb_s(&b, text);
    size_t n = (size_t)(b.p - line);
    line[n] = '\n';
    if (g_log_fd >= 0) { ssize_t w = write(g_log_fd, line, n + 1); if (w > 0) atomic_fetch_add(&g_log_size, (long)w); }
    if (!(flags & GPTC_NOECHO) && !t_in_echo) {
        t_in_echo = 1;
        line[n] = 0;
        os_log(OS_LOG_DEFAULT, "[GPTCompat16] %{public}s", body);
        int efd = STDERR_FILENO;
        if (efd >= 0) {
            char e[2440]; gptc_sb eb = sb_make(e, sizeof e - 1);
            sb_s(&eb, "[GPTCompat16] "); sb_s(&eb, body); *eb.p++ = '\n';
            write(efd, e, (size_t)(eb.p - e));
        }
        t_in_echo = 0;
    }
    if (atomic_load(&g_log_size) > g_log_limit) gptc_log_rotate();
}

__attribute__((visibility("default"))) void gptc_log(const char *fmt, ...) {
    char buf[2048]; va_list ap;
    va_start(ap, fmt); vsnprintf(buf, sizeof buf, fmt ?: "(null)", ap); va_end(ap);
    gptc_write_line(buf, 0);
}
__attribute__((visibility("default"))) void gptc_logc(const char *text) { gptc_write_line(text ?: "(null)", 0); }
__attribute__((visibility("default"))) void gptc_logs(NSString *text) { gptc_write_line(text ? ([text UTF8String] ?: "(not UTF-8)") : "(nil)", 0); }


#if TARGET_OS_SIMULATOR
// Only use the independent, freshly installed fixture. Never fill or rotate
// the real application's logs as a side effect of selecting a self-test.
__attribute__((visibility("default"))) void cc_selftest_rotation(void) {
    if (!getenv("SIMULATOR_DEVICE_NAME") || !getenv("CC_TEST_HOST") ||
        ![NSBundle.mainBundle.bundleIdentifier isEqual:@"org.compat16.fixture"]) return;
    NSString *dir=[NSTemporaryDirectory() stringByAppendingPathComponent:@"cc_out"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *file=[dir stringByAppendingPathComponent:@"selftest_rotation.txt"];
    NSString *current=[NSString stringWithUTF8String:g_log_path];
    NSString *previous=[NSString stringWithUTF8String:g_log_prev];
    if (g_log_fd<0 || g_log_limit!=(1<<20) || atomic_load(&g_log_size)>g_log_limit/4 ||
        [NSFileManager.defaultManager fileExistsAtPath:previous]) return;
    gptc_write_line("rotation test start",GPTC_NOECHO);
    dispatch_apply(4,dispatch_get_global_queue(QOS_CLASS_UTILITY,0),^(size_t lane) {
        char line[1040];
        for (int i=0;i<264;i++) {
            snprintf(line,sizeof line,"rotation %zu.%03d %01000d end",lane,i,0);
            gptc_write_line(line,GPTC_NOECHO);
        }
    });
    gptc_write_line("rotation test end",GPTC_NOECHO);
    NSString *a=[NSString stringWithContentsOfFile:previous encoding:NSUTF8StringEncoding error:NULL];
    NSString *b=[NSString stringWithContentsOfFile:current encoding:NSUTF8StringEncoding error:NULL];
    NSUInteger n=0;
    for (NSString *log in @[a ?: @"",b ?: @""]) {
        for (NSString *line in [log componentsSeparatedByString:@"\n"])
            if ([line containsString:@" rotation "] && [line hasSuffix:@" end"] &&
                ![line containsString:@"rotation test"]) ++n;
    }
    BOOL ok=a.length>g_log_limit && b.length<g_log_limit && n==1056 &&
        [a containsString:@"rotation test start"] && [b hasPrefix:@"---- rotated:"] &&
        [b containsString:@"rotation test end"] && (fcntl(g_log_fd,F_GETFD)&FD_CLOEXEC);
    NSString *result=[NSString stringWithFormat:@"%s previous=%lu current=%lu lines=%lu\nDONE rotation pass=%d fail=%d\n",
        ok?"PASS":"FAIL",(unsigned long)a.length,(unsigned long)b.length,(unsigned long)n,ok,!ok];
    [result writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:NULL];
}
#endif

#pragma mark - unknown selectors

// Only use the sink on the runtime forwarding path. A direct query of
// forwardingTargetForSelector: must still return nil for an unknown selector.
// Never take over a custom forwarding implementation or an advertised signature.
@interface GPTCSink : NSObject
@end
@implementation GPTCSink
@end

typedef id (*Forward)(id, SEL, SEL);
static Forward previousForward[2], previousView, previousResponder, previousField, previousText;
static IMP viewInvocation, viewDNR, responderInvocation, responderDNR;
static IMP defaultInvocation[2], defaultDNR[2];
static GPTCSink *sink;
static __thread int handling;
static os_unfair_lock seenLock = OS_UNFAIR_LOCK_INIT;
static struct { Class cls; SEL sel; } seen[2048];

static void note_missing(Class cls, SEL sel, BOOL meta) {
    unsigned slot = ((uintptr_t)cls >> 3 ^ (uintptr_t)sel_getName(sel)) % 2048;
    os_unfair_lock_lock(&seenLock);
    for (int i = 0; i < 2048; ++i, slot = (slot+1) % 2048) {
        if (seen[slot].cls == cls && seen[slot].sel == sel) {
            os_unfair_lock_unlock(&seenLock);
            return;
        }
        if (!seen[slot].cls) { seen[slot].cls = cls; seen[slot].sel = sel; break; }
    }
    os_unfair_lock_unlock(&seenLock);
    void *stack[12]; int n = backtrace(stack, 12);
    char detail[760]; gptc_sb b = sb_make(detail, sizeof detail);
    for (int i=1; i<n; i++) { sb_c(&b, ' '); sb_addr(&b, (uintptr_t)stack[i]); }
    *b.p = 0;
    gptc_log("missing selector %c[%s %s] caller%s", meta ? '+' : '-', class_getName(cls), sel_getName(sel), detail);
}

static id fallback(id obj, SEL sel, int meta, uintptr_t from, id actual) {
    if (actual || !sel || handling || !sink || obj == sink) return actual;
    // Do not change explicit private forwarding and memory-management probes.
    const char *name = sel_getName(sel);
    if (!name || name[0]=='_' || !strcmp(name,"dealloc") || !strcmp(name,"retain") || !strcmp(name,"release")) return nil;
    // Let callers detect unsupported security and rights operations. Silence
    // here would make an unavailable policy look as though it took effect.
    if (!strcmp(name,"setExcludedCredentials:") || !strcmp(name,"revoke")) return nil;
    if (!gptc_addr_in(from, "CoreFoundation") && !gptc_addr_in(from, "libobjc.A.dylib")) return nil;
    Class cls = object_getClass(obj);
    if (!cls || class_isMetaClass(cls) != meta) return nil;
    // Do not report a successful setter on unsupported payment, credential
    // or protected-content objects, including their private subclasses.
    for (Class k=cls; k; k=class_getSuperclass(k)) {
        const char *cn=class_getName(k);
        if (cn && (strstr(cn,"PKDisbursement") || strstr(cn,"PKPayment") ||
                   strstr(cn,"ASAuthorization") || strstr(cn,"AVContentKey"))) return nil;
    }
    IMP inv = class_getMethodImplementation(cls, @selector(forwardInvocation:));
    IMP dnr = class_getMethodImplementation(cls, @selector(doesNotRecognizeSelector:));
    if (inv != defaultInvocation[meta] || dnr != defaultDNR[meta]) {
        if (meta) return nil;
        // Compare exact pairs. A subclass with a custom forwardInvocation:
        // or doesNotRecognizeSelector: still owns the message.
        BOOL standard = NO;
        for (Class k=cls; k; k=class_getSuperclass(k)) {
            if ((k == UIView.class && inv == viewInvocation && dnr == viewDNR) ||
                (k == UIResponder.class && inv == responderInvocation && dnr == responderDNR)) {
                standard = YES;
                break;
            }
        }
        if (!standard) return nil;
    }
    handling++;
    @try {
        if ([obj methodSignatureForSelector:sel]) return nil;
        // Unknown indirect struct returns cannot be reconstructed. The zero IMP
        // leaves x8 untouched. Named struct-returning APIs need explicit adapters.
        Class c = [GPTCSink class];
        if (!class_addMethod(c, sel, (IMP)gptc_zero_imp, "@@:") &&
            class_getMethodImplementation(c, sel) != (IMP)gptc_zero_imp) return nil;
        note_missing(cls, sel, meta);
        return sink;
    } @finally { handling--; }
}
static id instance_target(id obj, SEL cmd, SEL sel) {
    return fallback(obj, sel, 0, (uintptr_t)__builtin_return_address(0), previousForward[0](obj,cmd,sel));
}
static id class_target(id obj, SEL cmd, SEL sel) {
    return fallback(obj, sel, 1, (uintptr_t)__builtin_return_address(0), previousForward[1](obj,cmd,sel));
}
static id responder_target(id obj, SEL cmd, SEL sel) {
    return fallback(obj, sel, 0, (uintptr_t)__builtin_return_address(0), previousResponder(obj,cmd,sel));
}
static id view_target(id obj, SEL cmd, SEL sel) {
    return fallback(obj, sel, 0, (uintptr_t)__builtin_return_address(0), previousView(obj,cmd,sel));
}
// The text controls override fast forwarding separately. Give their own
// forwarding targets precedence and only sink messages sent via the runtime.
// A subclass asking super for a candidate must retain the option to supply
// its own target, even if the call to super is tail-call optimized.
static id field_target(id obj, SEL cmd, SEL sel) {
    id actual = previousField(obj,cmd,sel);
    if (actual || class_getMethodImplementation(object_getClass(obj),cmd) != (IMP)field_target) return actual;
    return fallback(obj,sel,0,(uintptr_t)__builtin_return_address(0),nil);
}
static id text_target(id obj, SEL cmd, SEL sel) {
    id actual = previousText(obj,cmd,sel);
    if (actual || class_getMethodImplementation(object_getClass(obj),cmd) != (IMP)text_target) return actual;
    return fallback(obj,sel,0,(uintptr_t)__builtin_return_address(0),nil);
}
static void wrap_text_target(Class cls, Forward replacement, Forward *original) {
    SEL sel = @selector(forwardingTargetForSelector:);
    Method m = class_getInstanceMethod(cls,sel);
    if (!m || m == class_getInstanceMethod(class_getSuperclass(cls),sel)) return;
    *original = (Forward)method_getImplementation(m);
    class_replaceMethod(cls,sel,(IMP)replacement,method_getTypeEncoding(m));
}

static void install_net(void) {
    sink = [GPTCSink new];
    Class root = [NSObject class];
    for (int i=0; i<2; i++) {
        Class c = i ? object_getClass(root) : root;
        SEL key = @selector(forwardingTargetForSelector:);
        Method m = class_getInstanceMethod(c, key);
        if (!m) continue;
        defaultInvocation[i] = class_getMethodImplementation(c, @selector(forwardInvocation:));
        defaultDNR[i] = class_getMethodImplementation(c, @selector(doesNotRecognizeSelector:));
        previousForward[i] = (Forward)method_getImplementation(m);
        // Install a separate metaclass method even when it was inherited from the root.
        if (i && m == class_getInstanceMethod(root, key)) previousForward[i] = previousForward[0];
        class_replaceMethod(c, key, (IMP)(i ? class_target : instance_target), method_getTypeEncoding(m));
    }
    // On UIKit's distinct forwarding path a call to super originates in
    // UIKitCore. Inspect the original result only at the outermost entry.
    Class responder = UIResponder.class;
    responderInvocation = class_getMethodImplementation(responder,@selector(forwardInvocation:));
    responderDNR = class_getMethodImplementation(responder,@selector(doesNotRecognizeSelector:));
    SEL selector = @selector(forwardingTargetForSelector:);
    Method responderMethod = class_getInstanceMethod(responder,selector);
    if (responderMethod && method_getImplementation(responderMethod) != (IMP)instance_target) {
        previousResponder = (Forward)method_getImplementation(responderMethod);
        class_replaceMethod(responder,selector,(IMP)responder_target,method_getTypeEncoding(responderMethod));
    }
    Class view = UIView.class;
    viewInvocation = class_getMethodImplementation(view,@selector(forwardInvocation:));
    viewDNR = class_getMethodImplementation(view,@selector(doesNotRecognizeSelector:));
    Method m = class_getInstanceMethod(view,selector);
    if (m && method_getImplementation(m) != (IMP)instance_target && method_getImplementation(m) != (IMP)responder_target) {
        previousView = (Forward)method_getImplementation(m);
        class_replaceMethod(view,selector,(IMP)view_target,method_getTypeEncoding(m));
    }
    wrap_text_target(UITextField.class,field_target,&previousField);
    wrap_text_target(UITextView.class,text_target,&previousText);
}

#pragma mark - crash evidence

// Only the canonical "+[Class method:]" or "-[Module.Class method:]"
// prefix survives. Reject oversized and malformed text instead of logging
// a substring of an arbitrary exception, including any value or address.
static NSString *gptc_exception_reason(NSString *reason) {
    NSUInteger length = reason.length;
    if (length < 6 || (![reason hasPrefix:@"-["] && ![reason hasPrefix:@"+["])) return @"redacted";
    NSString *marker = @"]: unrecognized selector";
    NSRange end = [reason rangeOfString:marker options:NSLiteralSearch
                                 range:NSMakeRange(0,MIN(length,200 + marker.length))];
    if (end.location == NSNotFound || end.location >= 200) return @"redacted";
    BOOL selector = NO, first = YES;
    for (NSUInteger i = 2; i < end.location; ++i) {
        unichar ch = [reason characterAtIndex:i];
        if (ch == ' ' && !selector && !first) { selector = first = YES; continue; }
        if ((ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z') || ch == '_' || ch == '$' ||
            (!first && ((ch >= '0' && ch <= '9') || ch == (selector ? ':' : '.')))) {
            first = NO;
        } else return @"redacted";
    }
    return selector && !first ? [reason substringToIndex:end.location + 1] : @"redacted";
}
#if TARGET_OS_SIMULATOR
NSString *gptc_test_exception_reason(NSString *reason) { return gptc_exception_reason(reason); }
#endif

static NSUncaughtExceptionHandler *previousException;
static void record_exception(NSException *exception) {
    @try {
        char detail[1024]; gptc_sb b = sb_make(detail, sizeof detail);
        for (NSNumber *addr in exception.callStackReturnAddresses) {
            if (b.p == b.e) break;
            sb_c(&b,' '); sb_addr(&b, addr.unsignedLongLongValue);
        }
        *b.p = 0;
        // Pass only the validated message signature, never the reason text.
        gptc_log("uncaught %s reason=%s frames%s", exception.name.UTF8String,
                 gptc_exception_reason(exception.reason).UTF8String, detail);
    } @finally { if (previousException) previousException(exception); }
}

static void record_signal(int sig, siginfo_t *si, void *ctx) {
    char line[512]; gptc_sb b = sb_make(line, sizeof line);
    sb_s(&b,"fatal signal="); sb_u(&b,(unsigned)sig,10,1);
    if (ctx && ((ucontext_t *)ctx)->uc_mcontext) {
        const arm_thread_state64_t *ts = &((ucontext_t *)ctx)->uc_mcontext->__ss;
        sb_s(&b," pc="); sb_addr(&b, (uintptr_t)ts->__pc);
        sb_s(&b," lr="); sb_addr(&b, (uintptr_t)ts->__lr);
    }
    if (si) { sb_s(&b," address="); sb_hex(&b,(uintptr_t)si->si_addr); }
    *b.p++ = '\n';
    if (g_log_fd >= 0) (void)write(g_log_fd, line, (size_t)(b.p-line));
    // Return addresses up the frame-pointer chain, plus the registers that usually hold the type or
    // function being used. Stack memory is read through the kernel (vm_read_overwrite), so a broken
    // chain ends the walk and cannot fault. No allocation, Objective-C or dyld in this handler.
    if (ctx && ((ucontext_t *)ctx)->uc_mcontext && g_log_fd >= 0) {
        const arm_thread_state64_t *ts = &((ucontext_t *)ctx)->uc_mcontext->__ss;
        b = sb_make(line, sizeof line);
        sb_s(&b,"fatal frames");
        uintptr_t fp = (uintptr_t)ts->__fp;
        for (int i = 0; i < 28 && fp && !(fp & 7); ++i) {
            uintptr_t pair[2] = {0, 0}; vm_size_t got = 0;
            if (vm_read_overwrite(mach_task_self(), (vm_address_t)fp, sizeof pair, (vm_address_t)pair, &got) != KERN_SUCCESS
                || got != sizeof pair || !pair[1]) break;
            if ((size_t)(b.e - b.p) < 80) break;
            sb_c(&b,' '); sb_addr(&b, pair[1]);
            if (pair[0] <= fp) break;
            fp = pair[0];
        }
        *b.p++ = '\n';
        (void)write(g_log_fd, line, (size_t)(b.p-line));
        b = sb_make(line, sizeof line);
        sb_s(&b,"fatal regs");
        static const int regs[] = {0, 1, 2, 3, 4, 8, 9, 16, 17, 20};
        for (unsigned i = 0; i < sizeof regs / sizeof *regs; ++i) {
            sb_s(&b," x"); sb_u(&b,(unsigned)regs[i],10,1); sb_c(&b,'='); sb_addr(&b,(uintptr_t)ts->__x[regs[i]]);
        }
        *b.p++ = '\n';
        (void)write(g_log_fd, line, (size_t)(b.p-line));
    }
    signal(sig, SIG_DFL);
    raise(sig);
}
static void install_crash_reporting(void) {
    previousException = NSGetUncaughtExceptionHandler();
    NSSetUncaughtExceptionHandler(record_exception);
    struct sigaction sa = {0}, old;
    sa.sa_sigaction = record_signal; sa.sa_flags = SA_SIGINFO | SA_RESETHAND;
    sigemptyset(&sa.sa_mask);
    const int sigs[] = { SIGSEGV, SIGBUS, SIGILL, SIGFPE, SIGTRAP, SIGABRT };
    for (int i=0; i<sizeof sigs/sizeof *sigs; i++) {
        if (!sigaction(sigs[i], NULL, &old) && old.sa_handler == SIG_DFL)
            sigaction(sigs[i], &sa, NULL);
    }
}

__attribute__((constructor)) static void gptc_start(void) {
    @autoreleasepool {
#if TARGET_OS_SIMULATOR
        if (getenv("CC_SURVEY") && atoi(getenv("CC_SURVEY"))) return;
#endif
        NSDictionary *info = NSBundle.mainBundle.infoDictionary;
        NSOperatingSystemVersion v = NSProcessInfo.processInfo.operatingSystemVersion;
        gptc_log("launch build=%s app=%s os=%ld.%ld.%ld",
                 [info[@"GPTCompat16Build"] UTF8String] ?: "dev",
                 [info[@"CFBundleShortVersionString"] UTF8String] ?: "?",
                 (long)v.majorVersion, (long)v.minorVersion, (long)v.patchVersion);
        gptc_images_init();
        install_crash_reporting();
        if (![info[@"GPTCompat16DisableNet"] boolValue]) install_net();
#if TARGET_OS_SIMULATOR
        if (getenv("SIMULATOR_DEVICE_NAME") && getenv("CC_SAFETY_TEST") && atoi(getenv("CC_SAFETY_TEST"))) {
            extern void cc_selftest_safety(void);
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 9*NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                cc_selftest_safety();
            });
        }
#endif
    }
}
