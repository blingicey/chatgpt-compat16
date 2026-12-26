// Run in a clean simulator process. Read method lists without invoking resolvers or +initialize.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <dlfcn.h>

extern void os16_scroll_layout(FILE *);

static void dumpClass(FILE *out, Class cls) {
    const char *name = class_getName(cls);
    Class parent = class_getSuperclass(cls);
    fprintf(out, "C\t%s\t%s\n", name, parent ? class_getName(parent) : "");
    for (int meta = 0; meta < 2; meta++) {
        unsigned count;
        Method *methods = class_copyMethodList(meta ? object_getClass(cls) : cls, &count);
        for (unsigned i = 0; i < count; i++) {
            Method m = methods[i];
            fprintf(out, "M\t%s\t%c\t%s\t%s\n", name, meta ? '+' : '-',
                    sel_getName(method_getName(m)), method_getTypeEncoding(m) ?: "");
        }
        free(methods);
    }
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 3) return 2;
        FILE *symbols = fopen(argv[1], "r"), *out = fopen(argv[2], "w");
        if (!symbols || !out) { perror("open"); return 2; }
        fprintf(out, "V\t%s\n", NSProcessInfo.processInfo.operatingSystemVersionString.UTF8String);
        char line[4096];
        while (fgets(line, sizeof line, symbols)) {
            line[strcspn(line, "\r\n")] = 0;
            fprintf(out, "D\t%s\t%d\n", line, dlsym(RTLD_DEFAULT, line) != NULL);
        }
        fclose(symbols);
        os16_scroll_layout(out);
        unsigned n;
        const char **images = objc_copyImageNames(&n);
        for (unsigned i = 0; i < n; i++) {
            unsigned cn;
            const char **names = objc_copyClassNamesForImage(images[i], &cn);
            for (unsigned k = 0; k < cn; k++) {
                const char *nm = names[k];
                // As in ObjCInventory.m, avoid triggering Swift metadata accessors.
                if (!nm || strchr(nm, '.') || !strncmp(nm, "_Tt", 3)) continue;
                Class cls = objc_getClass(nm);
                if (cls) dumpClass(out, cls);
            }
            free(names);
        }
        free(images);
        Protocol **protocols = objc_copyProtocolList(&n);
        for (unsigned i = 0; i < n; i++) fprintf(out, "P\t%s\n", protocol_getName(protocols[i]));
        free(protocols);
        fprintf(out, "DONE\n");
        return fclose(out) == 0 ? 0 : 1;
    }
}
