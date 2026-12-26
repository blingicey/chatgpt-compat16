// Query system symbols in a standalone simulator process. Never call them.
#include <dlfcn.h>
#include <stdio.h>
#include <string.h>
#include <TargetConditionals.h>
#if !TARGET_OS_SIMULATOR
#error simulator only
#endif

static const char *library(void *p) {
    Dl_info info;
    if (!p || !dladdr(p, &info) || !info.dli_fname) return "-";
    const char *s = strrchr(info.dli_fname, '/');
    return s ? s + 1 : info.dli_fname;
}

int main(int argc, char **argv) {
    if (argc != 3) return 1;
    const char *path = "/usr/lib/libSystem.B.dylib";
    void *first = dlopen(path, RTLD_LAZY | RTLD_FIRST);
    void *scope = dlopen(path, RTLD_LAZY);
    FILE *in = fopen(argv[1], "r");
    FILE *out = fopen(argv[2], "w");
    if (!first || !scope || !in || !out) return 2;
    char symbol[4096];
    while (fgets(symbol, sizeof(symbol), in)) {
        symbol[strcspn(symbol, "\r\n")] = 0;
        if (symbol[0] != '_' || !symbol[1]) return 3;
        void *a = dlsym(first, symbol + 1);
        void *b = dlsym(scope, symbol + 1);
        fprintf(out, "%s\t%d\t%s\t%d\t%s\n", symbol, a != NULL, library(a), b != NULL, library(b));
    }
    if (ferror(in)) return 4;
    fputs("DONE\n", out);
    return fclose(out) != 0;
}
