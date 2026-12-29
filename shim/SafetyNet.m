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
#import <stdbool.h>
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
#import <uuid/uuid.h>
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

// Written during the image inventory, published after the launch marker.
// No additional dyld calls, object inspection or symbolization on a miss.
static uuid_string_t mainID = "-", frameworkID = "-", compatID = "-";
static const gptc_image *frameworkImage;
static _Atomic int evidenceProfile;
static os_unfair_lock g_image_lock = OS_UNFAIR_LOCK_INIT;      // writers only

static void gptc_image_add(const struct mach_header *mh0, const char *path) {
    const struct mach_header_64 *mh = (const struct mach_header_64 *)mh0;
    if (!mh || mh->magic != MH_MAGIC_64) return;
    const struct uuid_command *uuid = NULL;
    uintptr_t start = (uintptr_t)mh, text_size = 0; BOOL have_text = NO;
    const struct load_command *lc = (const struct load_command *)(mh + 1);
    for (uint32_t i = 0; i < mh->ncmds; i++, lc = (const struct load_command *)((const char *)lc + lc->cmdsize)) {
        if (lc->cmd == LC_UUID && lc->cmdsize >= sizeof *uuid) uuid = (const struct uuid_command *)lc;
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
        if (im.is_main && uuid) uuid_unparse_upper(uuid->uuid, mainID);
        if (path && strstr(path, "/ChatGPT.framework/ChatGPT") && !frameworkImage) {
            frameworkImage = &g_images[n];
            if (uuid) uuid_unparse_upper(uuid->uuid, frameworkID);
        }
        if (!strcmp(name, "libGPTCompat16.dylib") && uuid) uuid_unparse_upper(uuid->uuid, compatID);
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
    // Non-image words can contain inline Swift strings. Do not serialize them.
    if (!im) { sb_c(b, '?'); return; }
    sb_s(b, im->name); if (im->is_main) sb_s(b, "(main)");
    sb_c(b, '+'); sb_hex(b, a - im->start);
}

static BOOL gptc_addr_in(uintptr_t a, const char *image) {
    const gptc_image *im = gptc_image_find(gptc_strip_pac(a));
    return im && !strcmp(im->name, image);
}

#pragma mark - log file

#ifndef CC_BUILD_ID
#define CC_BUILD_ID "local"
#endif

#define GPTC_NOECHO 1                       // file only: not mirrored to os_log / the original stderr
static int g_log_fd = -1;                   // never changes once opened (rotation dup2()s onto it)
static _Atomic long g_log_size;
static long g_log_limit = 1 << 20;
static char g_log_path[1024], g_log_prev[1024];
static os_unfair_lock g_rot_lock = OS_UNFAIR_LOCK_INIT;
static pthread_once_t g_log_once = PTHREAD_ONCE_INIT;
static struct timeval g_proc_start;
static long g_gmtoff;

// The build label of this install (Info.plist, written when the package is made).
static void gptc_build_tag(char *out, size_t size) {
    @autoreleasepool {
        const char *tag = [NSBundle.mainBundle.infoDictionary[@"GPTCompat16Build"] UTF8String] ?: "dev";
        snprintf(out, size, "%s", tag);
    }
}
// The label in the last "launch build=<label> app=..." line of a log's text. 0 = the text has no such line.
static int gptc_last_launch_tag(const char *text, size_t len, char *out, size_t size) {
    static const char key[] = "launch build=";
    const size_t klen = sizeof key - 1;
    const char *end = text + len, *last = NULL;
    for (const char *p = text; (p = memmem(p, (size_t)(end - p), key, klen)); p += klen) last = p;
    if (!last || !size) return 0;
    const char *v = last + klen, *eol = memchr(v, '\n', (size_t)(end - v)) ?: end;
    const char *stop = memmem(v, (size_t)(eol - v), " app=", 5) ?: eol;
    size_t n = (size_t)(stop - v) < size - 1 ? (size_t)(stop - v) : size - 1;
    memcpy(out, v, n); out[n] = 0;
    return 1;
}
// Whether the log at this path was last written by an install with another build label. A log without any
// launch line, or one that cannot be read, is kept.
static int gptc_log_from_other_build(const char *path, const char *tag) {
    int fd = open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW);
    if (fd < 0) return 0;
    struct stat st; int other = 0;
    if (fstat(fd, &st) == 0 && st.st_size > 0 && st.st_size < (16 << 20)) {
        char *text = malloc((size_t)st.st_size), last[200];
        ssize_t n = text ? read(fd, text, (size_t)st.st_size) : -1;
        if (n > 0 && gptc_last_launch_tag(text, (size_t)n, last, sizeof last)) other = strcmp(last, tag) != 0;
        free(text);
    }
    close(fd);
    return other;
}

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
    // A new build starts its own file, so its first launch is the first line; launches of the same build keep
    // appending. The other build's log is not lost: it becomes GPTCompat16.prev.log.
    char tag[200];
    gptc_build_tag(tag, sizeof tag);
    if (gptc_log_from_other_build(g_log_path, tag)) rename(g_log_path, g_log_prev);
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

// Called from a Swift type lookup, potentially while runtime locks are
// held. Use the already-open descriptor and only fixed strings and offsets.
// A referenced type may be instantiated speculatively. It is not a screen
// impression. A NULL result may be handled by the caller.
__attribute__((visibility("hidden")))
void gptc_type_event(const char *site, const char *category, unsigned kind, int rewritten, int miss) {
    if (!atomic_load(&evidenceProfile) || g_log_fd < 0) return;
    const gptc_image *image = gptc_image_find((uintptr_t)site);
    if (!image || (image != frameworkImage && !image->is_main)) return;
    if (miss) {
        // A repeatedly missing site may be a recoverable probe. Reserve
        // space for other sites without retaining any app object or name.
        static _Atomic uintptr_t missed[16];
        uintptr_t key = (uintptr_t)site;
        unsigned slot = 0;
        for (; slot < 16; ++slot) {
            uintptr_t before = 0;
            if (atomic_compare_exchange_strong(&missed[slot], &before, key)) break;
            if (before == key) return;
        }
        if (slot == 16) return;
    }
    char line[256];
    gptc_sb b = sb_make(line, sizeof line);
    sb_prefix(&b);
    sb_s(&b, miss ? "type miss=" : "library ref=");
    sb_s(&b, category);
    sb_s(&b, image->is_main ? " site=MAIN+" : " site=CGF+");
    sb_hex(&b, (uintptr_t)site - image->start);
    sb_s(&b, " kind="); sb_u(&b, kind, 10, 1);
    sb_s(&b, " rewrite="); sb_c(&b, rewritten ? '1' : '0');
    *b.p++ = '\n';
    ssize_t written = write(g_log_fd, line, (size_t)(b.p - line));
    if (written > 0) atomic_fetch_add(&g_log_size, (long)written);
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
// The rule that starts a new log file for a new build, on throw-away files in the temporary directory.
__attribute__((visibility("default"))) void cc_selftest_logtag(void) {
    if (!getenv("SIMULATOR_DEVICE_NAME")) return;
    NSString *dir=[NSTemporaryDirectory() stringByAppendingPathComponent:@"cc_out"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *file=[dir stringByAppendingPathComponent:@"selftest_logtag.txt"];
    NSString *sample=[NSTemporaryDirectory() stringByAppendingPathComponent:@"cc_logtag_sample.log"];
    NSMutableString *report=[NSMutableString string];
    __block int pass=0, fail=0;
    void (^check)(BOOL, NSString *, NSString *) = ^(BOOL ok, NSString *name, NSString *detail) {
        [report appendFormat:@"%s %@ %@\n", ok?"PASS":"FAIL", name, detail];
        if (ok) pass++; else fail++;
    };
    int (^other)(NSString *, const char *) = ^(NSString *text, const char *tag) {
        [text writeToFile:sample atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        return gptc_log_from_other_build(sample.fileSystemRepresentation, tag);
    };
    NSString *two=@"00:00:01.000 +0.100 M launch build=s11 2026-12-25 app=1.0 os=16.4.0\nline\n"
                   "00:00:09.000 +0.100 M launch build=s12 2026-12-26 app=1.0 os=16.4.0 lib=a obs=b\nlast line\n";
    char tag[200]="";
    int found=gptc_last_launch_tag(two.UTF8String, strlen(two.UTF8String), tag, sizeof tag);
    check(found && !strcmp(tag,"s12 2026-12-26"), @"last", [NSString stringWithFormat:@"found=%d tag=%s", found, tag]);
    check(other(two,"s12 2026-12-26")==0, @"same", @"the same build keeps the file");
    check(other(two,"s13 2026-12-27")==1, @"newer", @"another build starts a new file");
    check(other(two,"s11 2026-12-25")==1, @"older", @"only the last launch counts");
    check(other(@"no launch recorded\n","s12")==0, @"nolaunch", @"a file without a launch line is kept");
    check(other(@"","s12")==0, @"empty", @"an empty file is kept");
    check(other(@"00:00:01.000 +0.1 M launch build=dev","dev")==0 && other(@"00:00:01.000 +0.1 M launch build=dev","s1")==1,
          @"cut", @"a line cut short still compares");
    [NSFileManager.defaultManager removeItemAtPath:sample error:NULL];
    check(gptc_log_from_other_build(sample.fileSystemRepresentation,"s12")==0, @"missing", @"no file, nothing to replace");
    // This process's own log: opened for this build, so its first launch line carries this build's label.
    char mine[200]="", first[200]="";
    gptc_build_tag(mine, sizeof mine);
    NSString *log=[NSString stringWithContentsOfFile:[NSString stringWithUTF8String:g_log_path] encoding:NSUTF8StringEncoding error:NULL] ?: @"";
    NSRange r=[log rangeOfString:@"launch build="];
    NSString *line=r.location==NSNotFound ? @"" : [log substringFromIndex:r.location];
    line=[line componentsSeparatedByString:@"\n"].firstObject;
    gptc_last_launch_tag(line.UTF8String, strlen(line.UTF8String), first, sizeof first);
    BOOL ids=[line containsString:@" lib="] && [line containsString:@" obs="] && ![line containsString:@"obs=?"];
    check(!strcmp(mine, first) && ids, @"launch", [NSString stringWithFormat:@"%@", line]);
    [report appendFormat:@"DONE logtag pass=%d fail=%d\n", pass, fail];
    [report writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    fputs(report.UTF8String, stderr);
}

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

#if defined(__arm64__)
// Swift value types near a fault. Everything is read through the kernel (vm_read_overwrite), so a bad
// pointer ends a check instead of faulting. Only metadata that passes gptc_value_metadata reaches the
// Swift runtime; class metadata and unknown pointers never do.
typedef struct { const char *text; uintptr_t length; } gptc_type_name;          // returned in x0/x1
static gptc_type_name (*g_type_name)(const void *metadata, bool qualified);     // swift_getTypeName; resolved at start-up, never in the handler

static BOOL gptc_peek(uintptr_t a, void *out, size_t n) {
    vm_size_t got = 0;
    if (a < 0x100000000ul || a + n < a) return NO;
    return vm_read_overwrite(mach_task_self(), (vm_address_t)a, (vm_size_t)n, (vm_address_t)out, &got) == KERN_SUCCESS
        && got == n;
}

typedef struct { uintptr_t kind, size, stride; uint32_t flags; } gptc_type_layout;

// YES when m is the address point of struct, enum, optional, tuple, function, existential or metatype
// metadata. Requires: a known kind word; for nominal types a struct/enum context descriptor inside a
// loaded image; a value witness table whose eight required functions lie inside loaded images and whose
// size, stride and alignment agree with each other.
static BOOL gptc_value_metadata(uintptr_t m, gptc_type_layout *t) {
    uintptr_t head[3], vw[11]; uint32_t dflags = 0;
    if ((m & 7) || m < 0x100000008ul || !gptc_peek(m - 8, head, sizeof head)) return NO;   // witness table, kind, descriptor or count
    uintptr_t kind = head[1];
    if (kind >= 0x200 && kind <= 0x202) {
        uintptr_t d = gptc_strip_pac(head[2]);
        if ((d & 3) || !gptc_image_find(d) || !gptc_peek(d, &dflags, sizeof dflags)) return NO;
        if ((dflags & 0x1f) != (kind == 0x200 ? 17u : 18u)) return NO;                     // struct : enum descriptor
    } else if (kind == 0x301) {
        if (head[2] > 32) return NO;                                                       // tuple element count
    } else if (kind != 0x302 && kind != 0x303 && kind != 0x304 && kind != 0x306) return NO;
    uintptr_t w = gptc_strip_pac(head[0]);
    if ((w & 7) || !gptc_peek(w, vw, sizeof vw)) return NO;
    for (int i = 0; i < 8; ++i) if (!gptc_image_find(gptc_strip_pac(vw[i]))) return NO;
    uintptr_t size = vw[8], stride = vw[9], mask = vw[10] & 0xff, want;
    if (size > (1ul << 24) || (mask & (mask + 1))) return NO;
    want = (size + mask) & ~mask; if (!want) want = 1;
    if (stride != want) return NO;
    t->kind = kind; t->size = size; t->stride = stride; t->flags = (uint32_t)vw[10];
    return YES;
}

static void fatal_put(char *line, gptc_sb *b) {
    *b->p++ = '\n';
    (void)write(g_log_fd, line, (size_t)(b->p - line));
}

#define GPTC_FATAL_TYPES 24
static uintptr_t g_fatal_meta[GPTC_FATAL_TYPES];
static int g_fatal_meta_count;

// One "fatal type" line when the word is value metadata ("=") or points at a word that is ("->").
// Each metadata address is reported once, at the first place it was seen. Does not call the runtime.
static void fatal_type(const char *where, uintptr_t word) {
    if (g_fatal_meta_count >= GPTC_FATAL_TYPES) return;
    gptc_type_layout t; uintptr_t m = gptc_strip_pac(word); int hop = 0;
    if (!gptc_value_metadata(m, &t)) {
        uintptr_t inner = 0;
        if ((m & 7) || !gptc_peek(m, &inner, sizeof inner)) return;
        m = gptc_strip_pac(inner); hop = 1;
        if (!gptc_value_metadata(m, &t)) return;
    }
    for (int i = 0; i < g_fatal_meta_count; ++i) if (g_fatal_meta[i] == m) return;
    g_fatal_meta[g_fatal_meta_count++] = m;
    char line[200]; gptc_sb b = sb_make(line, sizeof line);
    sb_s(&b,"fatal type "); sb_s(&b,where); sb_s(&b, hop ? " -> " : " = "); sb_hex(&b,m);
    sb_s(&b," kind="); sb_hex(&b,t.kind); sb_s(&b," size="); sb_u(&b,t.size,10,1);
    sb_s(&b," stride="); sb_u(&b,t.stride,10,1); sb_s(&b," flags="); sb_hex(&b,t.flags);
    fatal_put(line, &b);
}

// The remaining registers, the memory around x0 and x1, and the Swift value types found in registers,
// in that memory and in the saved-register area of the innermost frames.
static void fatal_more(int sig, const arm_thread_state64_t *ts) {
    static volatile sig_atomic_t typed;
    static const unsigned char regs2[] = {5, 6, 7, 10, 11, 12, 13, 14, 15, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28};
    char line[900], where[32]; gptc_sb b = sb_make(line, sizeof line), l;
    sb_s(&b,"fatal regs2");
    for (unsigned i = 0; i < sizeof regs2; ++i) {
        sb_s(&b," x"); sb_u(&b,regs2[i],10,1); sb_c(&b,'='); sb_addr(&b,(uintptr_t)ts->__x[regs2[i]]);
    }
    sb_s(&b," fp="); sb_addr(&b,(uintptr_t)ts->__fp); sb_s(&b," sp="); sb_addr(&b,(uintptr_t)ts->__sp);
    fatal_put(line, &b);

    // Eight words from x0-16 and from x1-16 (register value rounded down to a word boundary).
    uintptr_t mem[2][8], base[2]; BOOL have[2] = {NO, NO};
    for (int k = 0; k < 2; ++k) {
        base[k] = gptc_strip_pac((uintptr_t)ts->__x[k]) & ~(uintptr_t)7;
        if (k && base[1] == base[0]) continue;
        if (base[k] < 0x100000010ul || !gptc_peek(base[k] - 16, mem[k], sizeof mem[k])) continue;
        have[k] = YES;
        b = sb_make(line, sizeof line);
        sb_s(&b,"fatal mem x"); sb_u(&b,(unsigned)k,10,1); sb_c(&b,':');
        for (int i = 0; i < 8; ++i) {
            sb_c(&b,' '); sb_addr(&b,mem[k][i]);
        }
        fatal_put(line, &b);
    }

    if (typed) return;                  // a fault during the steps below re-enters the handler for another signal
    typed = 1;
    for (unsigned r = 0; r <= 28; ++r) {
        l = sb_make(where, sizeof where); sb_c(&l,'x'); sb_u(&l,r,10,1); *l.p = 0;
        fatal_type(where, (uintptr_t)ts->__x[r]);
    }
    for (int k = 0; k < 2; ++k) {
        if (!have[k]) continue;
        for (int i = 0; i < 8; ++i) {
            l = sb_make(where, sizeof where);
            sb_s(&l,"mem x"); sb_u(&l,(unsigned)k,10,1); sb_c(&l, i < 2 ? '-' : '+'); sb_u(&l,(unsigned)(i < 2 ? 16 - 8 * i : 8 * i - 16),10,1);
            *l.p = 0;
            fatal_type(where, mem[k][i]);
        }
    }
    // Slot j of frame i is the word at fp-96+8*j: the callee-saved registers a function stores just below
    // its frame record (slot 11 is the one next to the record). Frame 0 is the faulting function's frame.
    uintptr_t fp = (uintptr_t)ts->__fp, lower = (uintptr_t)ts->__sp;
    for (unsigned i = 0; i < 12 && fp && !(fp & 7); ++i) {
        uintptr_t pair[2] = {0, 0}, slot[12];
        if (!gptc_peek(fp, pair, sizeof pair)) break;
        if (fp >= 0x100000060ul && gptc_peek(fp - 96, slot, sizeof slot)) {
            for (unsigned j = 0; j < 12; ++j) {
                if (fp - 96 + 8 * j < lower) continue;          // below this frame
                l = sb_make(where, sizeof where);
                sb_s(&l,"frame "); sb_u(&l,i,10,1); sb_s(&l," slot "); sb_u(&l,j,10,1); *l.p = 0;
                fatal_type(where, slot[j]);
            }
        }
        if (pair[0] <= fp) break;
        lower = fp + 16; fp = pair[0];
    }

    // Names. swift_getTypeName may allocate and take runtime locks the first time it sees a type, so it
    // runs last: every line above is already in the file. Not attempted after abort() or for a fault
    // inside the allocator, where those locks may be held by this thread.
    if (!g_type_name || sig == SIGABRT || gptc_addr_in((uintptr_t)ts->__pc, "libsystem_malloc.dylib")) return;
    for (int i = 0; i < g_fatal_meta_count; ++i) {
        gptc_type_name tn = g_type_name((const void *)g_fatal_meta[i], true);
        size_t n = tn.length < 600 ? (size_t)tn.length : 600;
        b = sb_make(line, sizeof line);
        sb_s(&b,"fatal type "); sb_hex(&b,g_fatal_meta[i]); sb_s(&b," name=");
        if (tn.text && n && gptc_peek((uintptr_t)tn.text, b.p, n)) {
            for (size_t c = 0; c < n; ++c) if ((unsigned char)b.p[c] < 0x20) b.p[c] = '?';
            b.p += n;
            if (tn.length > n) sb_s(&b,"...");
        } else sb_c(&b,'?');
        fatal_put(line, &b);
    }
}
#endif

extern void cc_prepare_symbols(void);
extern const char *cc_nearest_symbol(uintptr_t, uintptr_t *);

// Symbolize compatibility frames separately so long Swift names cannot
// truncate the list of image offsets used to correlate the crash report.
static void fatal_symbol(uintptr_t pc, unsigned frame) {
    uintptr_t delta = 0;
    const char *name = cc_nearest_symbol(gptc_strip_pac(pc), &delta);
    if (!name || g_log_fd < 0) return;
    char line[768]; gptc_sb b = sb_make(line, sizeof line);
    sb_s(&b, "fatal compat frame="); sb_u(&b,frame,10,1);
    sb_s(&b, " nearest="); sb_sn(&b,name,640);
    sb_c(&b,'+'); sb_hex(&b,delta);
    *b.p++ = '\n';
    (void)write(g_log_fd,line,(size_t)(b.p-line));
}

static void record_signal(int sig, siginfo_t *si, void *ctx) {
    char line[512]; gptc_sb b = sb_make(line, sizeof line);
    sb_s(&b,"fatal signal="); sb_u(&b,(unsigned)sig,10,1);
    if (ctx && ((ucontext_t *)ctx)->uc_mcontext) {
        const arm_thread_state64_t *ts = &((ucontext_t *)ctx)->uc_mcontext->__ss;
        sb_s(&b," pc="); sb_addr(&b, (uintptr_t)ts->__pc);
        sb_s(&b," lr="); sb_addr(&b, (uintptr_t)ts->__lr);
    }
    if (si) { sb_s(&b," address="); sb_addr(&b,(uintptr_t)si->si_addr); }
    *b.p++ = '\n';
    if (g_log_fd >= 0) (void)write(g_log_fd, line, (size_t)(b.p-line));
    // Return addresses up the frame-pointer chain, plus the registers that usually hold the type or
    // function being used. Stack memory is read through the kernel (vm_read_overwrite), so a broken
    // chain ends the walk and cannot fault. No allocation, Objective-C or dyld in this handler, except
    // the type-name step at the very end of fatal_more.
    if (ctx && ((ucontext_t *)ctx)->uc_mcontext && g_log_fd >= 0) {
        const arm_thread_state64_t *ts = &((ucontext_t *)ctx)->uc_mcontext->__ss;
        b = sb_make(line, sizeof line);
        fatal_symbol(ts->__pc, 0);
        fatal_symbol(ts->__lr, 1);
        sb_s(&b,"fatal frames");
        uintptr_t fp = (uintptr_t)ts->__fp;
        for (int i = 0; i < 28 && fp && !(fp & 7); ++i) {
            uintptr_t pair[2] = {0, 0}; vm_size_t got = 0;
            if (vm_read_overwrite(mach_task_self(), (vm_address_t)fp, sizeof pair, (vm_address_t)pair, &got) != KERN_SUCCESS
                || got != sizeof pair || !pair[1]) break;
            if ((size_t)(b.e - b.p) < 80) break;
            fatal_symbol(pair[1], i + 2);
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
#if defined(__arm64__)
        // Last, after the lines above have been written: its final step calls the Swift runtime, which
        // may allocate. A fault there ends the process and loses only the remaining type names.
        fatal_more(sig, ts);
#endif
    }
    signal(sig, SIG_DFL);
    raise(sig);
}
static void install_crash_reporting(void) {
#if defined(__arm64__)
    g_type_name = (gptc_type_name (*)(const void *, bool))dlsym(RTLD_DEFAULT, "swift_getTypeName");
#endif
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
        // lib = what this library was built from, obs = the same for libswiftObservation. They are compiled into
        // the two libraries: when the label (from Info.plist) is new but one of these is not, the process is
        // still running an older library. "?" = that library is too old to say.
        const char *(*obsBuild)(void) = (const char *(*)(void))dlsym(RTLD_DEFAULT, "_cc_obs_build");
        gptc_log("launch build=%s app=%s os=%ld.%ld.%ld lib=%s obs=%s",
                 [info[@"GPTCompat16Build"] UTF8String] ?: "dev",
                 [info[@"CFBundleShortVersionString"] UTF8String] ?: "?",
                 (long)v.majorVersion, (long)v.minorVersion, (long)v.patchVersion,
                 CC_BUILD_ID " " __DATE__ " " __TIME__, obsBuild ? obsBuild() : "?");
        // Which phone model, and whether the package was signed again with somebody's own profile (it then lacks the
        // app's entitlements). Neither tells one phone or person from another.
        char model[32] = "?"; size_t modelSize = sizeof model;
        if (sysctlbyname("hw.machine", model, &modelSize, NULL, 0)) strlcpy(model, "?", sizeof model);
        gptc_log("phone model=%s profile=%d", model,
                 [NSBundle.mainBundle pathForResource:@"embedded" ofType:@"mobileprovision"] != nil);
        gptc_images_init();
        NSString *version = info[@"CFBundleShortVersionString"];
        int profile = [version isEqual:@"1.2026.328"] ? 328 : [version isEqual:@"1.2026.342"] ? 342 : 0;
        char launch[256];
        snprintf(launch, sizeof launch, "incident start_ms=%lld MAIN=%s CGF=%s compat=%s",
                 (long long)g_proc_start.tv_sec * 1000 + g_proc_start.tv_usec / 1000, mainID, frameworkID, compatID);
        gptc_write_line(launch, GPTC_NOECHO);
        if (frameworkImage && profile) {
            extern void cc_set_library_base(uintptr_t, uintptr_t, int);
            atomic_store(&evidenceProfile, profile);
            cc_set_library_base(frameworkImage->start, frameworkImage->end, profile);
        }
        cc_prepare_symbols();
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
