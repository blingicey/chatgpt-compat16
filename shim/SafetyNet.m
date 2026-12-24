// SafetyNet.m - safety nets and self-reporting of the compatibility layer (device and simulator).
// Compiled with -fno-objc-arc (tools/build.sh). Everything starts in +[GPTCSink load]: before every
// constructor of this library and before any code of the app binaries that link against it.
//
// 1. Unknown-selector net. A message the receiver does not implement (an iOS 17/18 method that was
//    not back-filled) used to raise NSInvalidArgumentException and kill the app. Now it answers
//    zero / nil and is logged once per (class, +/-, selector) with its callers.
//      L1  -/+[NSObject forwardingTargetForSelector:] is replaced. The original is asked first and a
//          non-nil answer is respected. Otherwise, when the call really comes from CoreFoundation's
//          ___forwarding___ (checked by return address, so explicit queries keep returning nil) and
//          the class does not forward by itself, a shared sink object is returned whose class answers
//          every selector with gptc_zero_imp (SafetyNetAsm.s).
//      L2  -/+[NSObject forwardInvocation:] (its only job is to call doesNotRecognizeSelector:) is
//          replaced by a version that zero-fills the typed return value. It serves the messages for
//          which a method signature exists (super calls into a missing superclass method, protocol
//          methods) and classes whose own forwardInvocation: gives up by calling super.
//    Nothing is ever added to a real class: respondsToSelector:, instancesRespondToSelector:,
//    class_getInstanceMethod and KVC (valueForUndefinedKey:) behave as before. Classes with their own
//    forwardInvocation: (UIAppearance, NSUndoManager, UIKit view-service proxies, XPC proxies) are left
//    alone whenever they have a signature for the selector; NSProxy subclasses are never touched.
//    Not covered: classes that override forwardingTargetForSelector: without calling super and have
//    no signature for the selector, NSProxy subclasses, pure Swift objects, explicit
//    doesNotRecognizeSelector: calls. Those still raise (and are reported by 3).
// 2. One log file, <container>/Documents/GPTCompat16.log (append, one write(2) per line, rotated to
//    GPTCompat16.prev.log above 1 MB). API for the other shim files: gptc_log / gptc_logs / gptc_logc.
// 3. Reports written to that file: swallowed selectors, thrown NSExceptions (once per kind), the
//    uncaught NSException, fatal signals (async-signal-safe; then the previous disposition is
//    restored so the system still writes its .ips), messages of the __crash_info sections (Swift
//    fatal errors, the gpt_missing trap), main thread stalls with the main thread's stack, the
//    app life cycle, and everything the process writes to stderr (NSLog of the other shims included).
//
// Switches: Info.plist key GPTCompat16Options or environment CC_SAFETY_OPTS, comma separated:
//   nonet nostderr nosignals nohang nothrow.   Simulator only: CC_SAFETY_TEST, CC_SAFETY_CRASH.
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

static BOOL g_is_sim;
static BOOL g_opt_net = YES, g_opt_tee = YES, g_opt_signals = YES, g_opt_hang = YES, g_opt_throw = YES;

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
    const char *name;                // basename (string owned by dyld)
    const uint64_t *crash_info;      // __DATA*,__crash_info section or NULL
    const uint8_t *uuid;             // LC_UUID bytes or NULL
    uint8_t is_main;                 // MH_EXECUTE
} gptc_image;
static gptc_image g_images[GPTC_MAX_IMAGES];
static _Atomic int g_image_count;
static os_unfair_lock g_image_lock = OS_UNFAIR_LOCK_INIT;      // writers only

static void gptc_image_add(const struct mach_header *mh0, const char *path) {
    const struct mach_header_64 *mh = (const struct mach_header_64 *)mh0;
    if (!mh || mh->magic != MH_MAGIC_64) return;
    uintptr_t start = (uintptr_t)mh, text_vm = 0, text_size = 0;
    const uint64_t *ci = NULL; const uint8_t *uuid = NULL; BOOL have_text = NO;
    const struct load_command *lc = (const struct load_command *)(mh + 1);
    for (uint32_t i = 0; i < mh->ncmds; i++, lc = (const struct load_command *)((const char *)lc + lc->cmdsize)) {
        if (lc->cmd == LC_UUID) uuid = ((const struct uuid_command *)lc)->uuid;
        if (lc->cmd != LC_SEGMENT_64) continue;
        const struct segment_command_64 *sg = (const struct segment_command_64 *)lc;
        if (!strcmp(sg->segname, "__TEXT")) { text_vm = sg->vmaddr; text_size = sg->vmsize; have_text = YES; }
    }
    if (!have_text) return;
    uintptr_t slide = start - text_vm;
    lc = (const struct load_command *)(mh + 1);
    for (uint32_t i = 0; i < mh->ncmds; i++, lc = (const struct load_command *)((const char *)lc + lc->cmdsize)) {
        if (lc->cmd != LC_SEGMENT_64) continue;
        const struct segment_command_64 *sg = (const struct segment_command_64 *)lc;
        if (strncmp(sg->segname, "__DATA", 6)) continue;
        const struct section_64 *sec = (const struct section_64 *)(sg + 1);
        for (uint32_t j = 0; j < sg->nsects; j++)
            if (!strncmp(sec[j].sectname, "__crash_info", 16) && sec[j].size >= 5 * sizeof(uint64_t))
                ci = (const uint64_t *)(uintptr_t)(sec[j].addr + slide);
    }
    const char *name = "?";
    if (path) { const char *s = strrchr(path, '/'); name = s ? s + 1 : path; }
    os_unfair_lock_lock(&g_image_lock);
    int n = atomic_load(&g_image_count), known = 0;
    for (int i = 0; i < n; i++) if (g_images[i].start == start) { known = 1; break; }
    if (!known && n < GPTC_MAX_IMAGES) {
        gptc_image im = {start, start + text_size, name, ci, uuid, mh->filetype == MH_EXECUTE};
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
static int g_err_fd = -1;                   // the process's original stderr while stderr capture is on
static BOOL g_tee_on;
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
    const char *lim = getenv("CC_SAFETY_ROTATE");
    if (lim && atol(lim) >= 4096) g_log_limit = atol(lim);
    const char *home = getenv("HOME");
    char dir[900];
    if (home && *home) snprintf(dir, sizeof dir, "%s/Documents", home);
    else snprintf(dir, sizeof dir, "%s/Documents", [NSHomeDirectory() fileSystemRepresentation] ?: "/tmp");
    mkdir(dir, 0755);
    snprintf(g_log_path, sizeof g_log_path, "%s/GPTCompat16.log", dir);
    snprintf(g_log_prev, sizeof g_log_prev, "%s/GPTCompat16.prev.log", dir);
    struct stat st;
    if (stat(g_log_path, &st) == 0 && st.st_size > g_log_limit) rename(g_log_path, g_log_prev);
    int fd = open(g_log_path, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0644);
    if (fd >= 0 && fd < 3) { int hi = fcntl(fd, F_DUPFD_CLOEXEC, 10); close(fd); fd = hi; }    // keep off the standard descriptors
    if (fd >= 0 && fstat(fd, &st) == 0) atomic_store(&g_log_size, (long)st.st_size);
    g_log_fd = fd;
}

static void gptc_log_rotate(void) {
    if (g_log_fd < 0) return;
    os_unfair_lock_lock(&g_rot_lock);
    if (atomic_load(&g_log_size) > g_log_limit) {
        rename(g_log_path, g_log_prev);
        int fd = open(g_log_path, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0644);
        if (fd >= 0) {
            dup2(fd, g_log_fd); close(fd);              // writers on other threads never see a closed descriptor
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
        int efd = g_tee_on ? g_err_fd : 2;              // with capture on, fd 2 would come straight back as a [stderr] line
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

#pragma mark - stack walking

#define GPTC_FP_MASK 0x0000ffffffffffffULL      // drops the Swift async-frame marker (bit 60) and tag bits

// Return addresses found by following frame records from `fp`, innermost first. `top` = end of the
// thread's stack (0 = unknown). Every step must move up the stack by a sane amount.
static int gptc_walk(uintptr_t fp, uintptr_t top, uintptr_t *out, int max) {
    int n = 0;
    while (n < max) {
        if (fp < 0x1000 || (fp & 7)) break;
        if (top && fp < top && fp + 16 > top) break;
        uintptr_t next = ((const uintptr_t *)fp)[0] & GPTC_FP_MASK, ra = ((const uintptr_t *)fp)[1];
        if (!ra) break;
        out[n++] = gptc_strip_pac(ra);
        if (next <= fp || next - fp > 0x400000) break;
        if (top && fp < top && next + 16 > top) break;
        fp = next;
    }
    return n;
}

static void sb_frames(gptc_sb *b, const uintptr_t *ras, int from, int n, int max, const char *sep) {
    int shown = 0;
    for (int i = from; i < n && shown < max; i++, shown++) { if (shown) sb_s(b, sep); sb_addr(b, ras[i]); }
    if (!shown) sb_s(b, "(no frames)");
}
