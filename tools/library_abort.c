// Exercise the noreturn entry away from the live fixture. Only SIGABRT
// from this deliberately invoked function may complete the probe.
#include <TargetConditionals.h>
#if !TARGET_OS_SIMULATOR
#error This probe belongs to the standalone simulator fixture.
#endif
#include <dlfcn.h>
#include <signal.h>
#include <stdio.h>
#include <unistd.h>

static void aborted(int s) {
    static const char marker[] = "PASS __libcpp_verbose_abort SIGABRT\n";
    if (s == SIGABRT && write(STDOUT_FILENO, marker, sizeof marker - 1) == sizeof marker - 1)
        _exit(0);
    _exit(5);
}

int main(int argc, char **argv) {
    if (argc != 2) return 1;
    void *lib = dlopen(argv[1], RTLD_FIRST | RTLD_NOW);
    if (!lib) { fprintf(stderr, "abort probe: %s\n", dlerror()); return 2; }
    void (*entry)(const char *, ...) = dlsym(lib, "_ZNSt3__122__libcpp_verbose_abortEPKcz");
    if (!entry || signal(SIGABRT, aborted) == SIG_ERR) return 3;
    entry("compat fixture %d", 16);
    return 4;
}
