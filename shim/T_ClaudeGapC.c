// Simulator-only helpers for the claudegap self-test: run one runtime call in a forked child and report how
// the child ended, so that a call which stops the process cannot end the test host.
#include <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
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
