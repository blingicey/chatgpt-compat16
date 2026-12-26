// Simulator-only helpers for the claudegap self-test: run one system call in a forked child and report how
// the child ended, so that a call which stops the process cannot end the test host.
#include <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#include <dlfcn.h>
#include <signal.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>
#include <objc/runtime.h>

static void ccChildSignal(int sig) { _exit(100 + sig); }

// 0 = returned, 100+n = signal n caught in the child, 200+n = child killed by signal n,
// -1 = fork failed, -2 = no answer within the timeout (child killed).
static int ccForkProbe(void (*body)(void *), void *context, int timeoutMS) {
    fflush(stdout); fflush(stderr);
    pid_t pid = fork();
    if (pid < 0) return -1;
    if (pid == 0) {
        struct sigaction action;
        memset(&action, 0, sizeof action);
        action.sa_handler = ccChildSignal;
        sigemptyset(&action.sa_mask);
        int signals[] = {SIGTRAP, SIGILL, SIGSEGV, SIGBUS, SIGABRT};
        for (unsigned i = 0; i < sizeof signals / sizeof signals[0]; i++) sigaction(signals[i], &action, NULL);
        body(context);
        _exit(0);
    }
    for (int waited = 0; waited < timeoutMS; waited += 2) {
        int status = 0;
        pid_t done = waitpid(pid, &status, WNOHANG);
        if (done == pid) {
            if (WIFEXITED(status)) return WEXITSTATUS(status);
            if (WIFSIGNALED(status)) return 200 + WTERMSIG(status);
            return -3;
        }
        usleep(2000);
    }
    kill(pid, SIGKILL);
    waitpid(pid, NULL, 0);
    return -2;
}

// The system's URL component getters, from the system Foundation overlay (not this library's exports).
// iOS 16's URL is one NSURL reference and its methods receive it directly in the self register
// (passing the address instead stopped the controls with SIGSEGV/SIGBUS in cj006).
typedef struct { uint64_t a, b; } CCTwoWords;
typedef CCTwoWords (*CCURLPartSelf)(bool, const void *__attribute__((swift_self))) __attribute__((swiftcall));

struct CCURLCall { CCURLPartSelf function; const void *url; bool encoded; };
static void ccCallURLPart(void *context) {
    struct CCURLCall *call = context;
    volatile CCTwoWords result = call->function(call->encoded, call->url);
    (void)result;
}

// part: host, path, user, password, query, fragment. Returns ccForkProbe's code, or -10 if unavailable.
int cc_gap_system_url_part(const char *part, const void *urlAddress, bool encoded) {
    static void *foundation;
    if (!foundation) {
        // Find the image that defines URL's type descriptor (this library does not export it).
        Dl_info owner;
        void *descriptor = dlsym(RTLD_DEFAULT, "$s10Foundation3URLVMn");
        if (descriptor && dladdr(descriptor, &owner) && owner.dli_fname)
            foundation = dlopen(owner.dli_fname, RTLD_NOLOAD | RTLD_LAZY);
    }
    if (!foundation) return -10;
    char symbol[96];
    const char *suffix = strcmp(part, "path") ? "SSSgSb_tF" : "SSSb_tF";
    snprintf(symbol, sizeof symbol, "$s10Foundation3URLV%zu%s14percentEncoded%s", strlen(part), part, suffix);
    void *function = dlsym(foundation, symbol);
    if (!function) return -10;
    Dl_info info;
    if (!dladdr(function, &info) || !info.dli_fname || !strstr(info.dli_fname, "Foundation")) return -11;
    struct CCURLCall call = { (CCURLPartSelf)function, *(const void *const *)urlAddress, encoded };
    return ccForkProbe(ccCallURLPart, &call, 1500);
}

// Name a class in a child: through NSStringFromClass's runtime path, or with the namer Swift installed.
extern const char *cc_names_original(Class cls);
static void ccNameClass(void *context) {
    volatile const char *name = class_getName((Class)context);
    (void)name;
}
static void ccNameOriginal(void *context) {
    volatile const char *name = cc_names_original((Class)context);
    (void)name;
}
int cc_gap_name_in_child(const void *cls, bool original) {
    return ccForkProbe(original ? ccNameOriginal : ccNameClass, (void *)cls, 1500);
}
#endif
