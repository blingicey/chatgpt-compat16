// Metal shader libraries of the app on iOS 16.
//
// The six default.metallib files inside ChatGPT.framework were compiled for iOS 18.0 (library header: target
// OS 18.0; every function is tagged AIR 2.7, Metal language 3.2). Three places in the app load one of them
// with -[MTLDevice newDefaultLibraryWithBundle:error:] (the voice background, the "orbit" animation and the
// avatar); the other three are used through SwiftUI shaders, which iOS 16 does not have at all.
// Measured on the iOS 16.4 simulator: such a library loads, but every render pipeline made from it is
// refused with "Function ... is using language version 3.2 which is incompatible with this OS". Metal of
// iOS 16 knows language 3.0 (AIR 2.5) and of iOS 17 language 3.1 (AIR 2.6).
// What this file does: when a library whose functions are tagged with a newer language than the running OS
// knows is loaded, it loads a copy from memory instead, in which only those version tags (and the target OS
// in the header) are lowered. The compiled code itself is not touched. If the copy does not load, the
// original is loaded as before. Whether the shader compiler of an iOS 16 device then accepts the code can
// only be seen on the device (in the simulator the Mac compiles it), so once per build the six libraries are
// tried a few seconds after launch and the outcome is written to the device log.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <objc/runtime.h>
#import <TargetConditionals.h>
#include "SafetyNet.h"

typedef id (*BundleFn)(id, SEL, NSBundle *, NSError **);
typedef id (*URLFn)(id, SEL, NSURL *, NSError **);
typedef id (*DataFn)(id, SEL, dispatch_data_t, NSError **);
static BundleFn gBundle; static URLFn gURL; static DataFn gData;

static uint16_t rd16(const uint8_t *b) { uint16_t v; memcpy(&v, b, 2); return v; }
static void wr16(uint8_t *b, uint16_t v) { memcpy(b, &v, 2); }
static const char *cs(NSString *s) { return s.UTF8String ?: "?"; }

// Header of a Metal library: "MTLB", platform u16, file version 2 x u16, type u8, OS u8, OS version 2 x u16,
// file size u64, then offset and size (u64 each) of the function list, two metadata blocks and the code.
// Each function in the list carries a tag "VERS", u16 length 8, then AIR major, minor, language major, minor.
static BOOL cc_cap(uint16_t *air, uint16_t *lang) {       // newest minor versions the running OS knows (AIR 2.x, Metal 3.x)
    NSInteger os = NSProcessInfo.processInfo.operatingSystemVersion.majorVersion;
    if (os == 16) { *air = 5; *lang = 0; return YES; }
    if (os == 17) { *air = 6; *lang = 1; return YES; }
    return NO;
}

// A copy with the version tags lowered to what the running OS knows, or nil if nothing needs to change.
static NSData *cc_lowered(NSData *file) {
    uint16_t air, lang; const uint8_t *src = file.bytes; uint64_t n = file.length;
    if (n < 88 || memcmp(src, "MTLB", 4) || !cc_cap(&air, &lang)) return nil;
    uint64_t off, size; memcpy(&off, src + 24, 8); memcpy(&size, src + 32, 8);
    if (off >= n || size > n - off) return nil;
    NSMutableData *m = [NSMutableData dataWithData:file]; uint8_t *b = m.mutableBytes; int changed = 0;
    for (uint64_t i = off; i + 14 <= off + size; i++) {
        if (memcmp(b + i, "VERS", 4) || rd16(b + i + 4) != 8) continue;
        if (rd16(b + i + 10) == 3 && rd16(b + i + 12) > lang && rd16(b + i + 6) == 2) {
            wr16(b + i + 8, air); wr16(b + i + 12, lang); changed++;
        }
        i += 13;
    }
    if (!changed) return nil;
    NSOperatingSystemVersion v = NSProcessInfo.processInfo.operatingSystemVersion;
    if (rd16(b + 12) > (NSUInteger)v.majorVersion) { wr16(b + 12, (uint16_t)v.majorVersion); wr16(b + 14, (uint16_t)v.minorVersion); }
    return m;
}

static id cc_load(id device, NSData *data, NSError **error) NS_RETURNS_RETAINED {
    dispatch_data_t dd = dispatch_data_create(data.bytes, data.length, NULL, DISPATCH_DATA_DESTRUCTOR_DEFAULT);
    id lib = gData(device, @selector(newLibraryWithData:error:), dd, error);
    dispatch_release(dd);
    return lib;
}

// The lowered copy of a library file as a library, or nil (not needed, or it did not load).
static id cc_replacement(id device, NSData *file, NSString *what) NS_RETURNS_RETAINED {
    NSData *copy = file ? cc_lowered(file) : nil;
    if (!copy) return nil;
    NSError *e = nil;
    id lib = cc_load(device, copy, &e);
    gptc_log("metal: %s is tagged with a newer shader language than this OS knows; copy with lowered tags %s%s", cs(what),
             lib ? "loaded" : "did not load: ", lib ? "" : cs(e.localizedDescription));
    return lib;
}

static id cc_bundle(id self, SEL _cmd, NSBundle *bundle, NSError **error) {
    NSString *path = [bundle pathForResource:@"default" ofType:@"metallib"];
    id lib = cc_replacement(self, path ? [NSData dataWithContentsOfFile:path] : nil, bundle.bundlePath.lastPathComponent);
    return lib ?: gBundle(self, _cmd, bundle, error);
}

static id cc_url(id self, SEL _cmd, NSURL *url, NSError **error) {
    id lib = cc_replacement(self, url.isFileURL ? [NSData dataWithContentsOfURL:url] : nil, url.lastPathComponent);
    return lib ?: gURL(self, _cmd, url, error);
}

static id cc_data(id self, SEL _cmd, dispatch_data_t data, NSError **error) {
    NSData *file = nil;
    if (data) {
        const void *bytes = NULL; size_t size = 0;
        dispatch_data_t map = dispatch_data_create_map(data, &bytes, &size);
        if (bytes) file = [NSData dataWithBytes:bytes length:size];
        if (map) dispatch_release(map);
    }
    id lib = cc_replacement(self, file, @"library data");
    return lib ?: gData(self, _cmd, data, error);
}

static BOOL cc_install(void) {
    id<MTLDevice> dev = MTLCreateSystemDefaultDevice();
    if (!dev) { gptc_log("metal: no device"); return NO; }
    Class c = object_getClass(dev);
    Method mb = class_getInstanceMethod(c, @selector(newDefaultLibraryWithBundle:error:));
    Method mu = class_getInstanceMethod(c, @selector(newLibraryWithURL:error:));
    Method md = class_getInstanceMethod(c, @selector(newLibraryWithData:error:));
    if (md) {       // each original is stored before its replacement can be called
        gData = (DataFn)method_getImplementation(md);
        if (mb) { gBundle = (BundleFn)method_getImplementation(mb); method_setImplementation(mb, (IMP)cc_bundle); }
        if (mu) { gURL = (URLFn)method_getImplementation(mu); method_setImplementation(mu, (IMP)cc_url); }
        method_setImplementation(md, (IMP)cc_data);
    }
    gptc_log("metal: device %s, library loaders %s", class_getName(c), md ? "watched" : "not found");
    [dev release];
    return md != NULL;
}

static NSArray<NSBundle *> *cc_shader_bundles(void) {
    NSMutableArray *out = [NSMutableArray array];
    NSString *dir = [NSBundle.mainBundle.privateFrameworksPath stringByAppendingPathComponent:@"ChatGPT.framework"];
    for (NSString *name in [[NSFileManager.defaultManager contentsOfDirectoryAtPath:dir error:NULL] sortedArrayUsingSelector:@selector(compare:)]) {
        if (![name hasSuffix:@".bundle"]) continue;
        NSString *path = [dir stringByAppendingPathComponent:name];
        if (![NSFileManager.defaultManager fileExistsAtPath:[path stringByAppendingPathComponent:@"default.metallib"]]) continue;
        NSBundle *b = [NSBundle bundleWithPath:path];
        if (b) [out addObject:b];
    }
    return out;
}

// Log what one library can do: its functions, and whether a vertex + fragment pair compiles.
static void cc_describe(id<MTLDevice> dev, id<MTLLibrary> lib, NSString *what, void (^line)(NSString *)) {
    id<MTLFunction> vertex = nil, fragment = nil;
    for (NSString *name in lib.functionNames) {
        id<MTLFunction> f = [lib newFunctionWithName:name];
        if (f.functionType == MTLFunctionTypeVertex && !vertex) vertex = f;
        else if (f.functionType == MTLFunctionTypeFragment && !fragment) fragment = f;
        else [f release];
    }
    NSString *result = @"no vertex + fragment pair to compile";
    if (vertex && fragment) {
        MTLRenderPipelineDescriptor *d = [[MTLRenderPipelineDescriptor alloc] init];
        d.vertexFunction = vertex; d.fragmentFunction = fragment; d.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
        NSError *e = nil;
        id<MTLRenderPipelineState> state = [dev newRenderPipelineStateWithDescriptor:d error:&e];
        result = state ? [NSString stringWithFormat:@"%@ + %@ compiled", vertex.name, fragment.name]
                       : [NSString stringWithFormat:@"%@ + %@ did not compile: %@", vertex.name, fragment.name, e.localizedDescription];
        [state release]; [d release];
    }
    [vertex release]; [fragment release];
    line([NSString stringWithFormat:@"metal probe: %@: %lu functions; %@", what, (unsigned long)lib.functionNames.count, result]);
}

static void cc_probe(void) {
    NSUserDefaults *ud = NSUserDefaults.standardUserDefaults;
    NSString *build = [NSBundle.mainBundle objectForInfoDictionaryKey:@"GPTCompat16Build"] ?: @"?";
    NSString *key = @"GPTCompat16MetalProbe", *state = [ud stringForKey:key];
    if ([state isEqualToString:[build stringByAppendingString:@" done"]]) return;
    if ([state isEqualToString:[build stringByAppendingString:@" started"]]) {
        gptc_log("metal probe: the previous attempt did not finish; not repeated"); return;
    }
    [ud setObject:[build stringByAppendingString:@" started"] forKey:key]; [ud synchronize];
    id<MTLDevice> dev = MTLCreateSystemDefaultDevice();
    for (NSBundle *b in cc_shader_bundles()) {
        NSString *what = b.bundlePath.lastPathComponent; NSError *e = nil;
        id<MTLLibrary> lib = [dev newDefaultLibraryWithBundle:b error:&e];
        if (!lib) { gptc_log("metal probe: %s: no library (%s)", cs(what), cs(e.localizedDescription)); continue; }
        cc_describe(dev, lib, what, ^(NSString *l) { gptc_log("%s", cs(l)); });
        [lib release];
    }
    [dev release];
    [ud setObject:[build stringByAppendingString:@" done"] forKey:key]; [ud synchronize];
}

__attribute__((constructor)) static void cc_metal16(void) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        @autoreleasepool {
            if (!cc_install()) return;
#if !TARGET_OS_SIMULATOR
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 6 * NSEC_PER_SEC), dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
                @autoreleasepool { cc_probe(); }
            });
#endif
        }
    });
}

#if TARGET_OS_SIMULATOR
// CC_SELFTEST=metal16: the loaders are watched; each of the six libraries loads; the two libraries with a
// real vertex + fragment pair are refused by this OS when loaded unchanged (the defect) and compile when
// loaded through the watched loader (the lowered copy). In the simulator the Mac compiles the code, so this
// shows that the version tags are what the OS checks, not that a device compiler accepts the code.
void cc_selftest_metal16(void) {
    NSMutableString *out = [NSMutableString string]; __block int pass = 0, fail = 0;
    void (^line)(NSString *) = ^(NSString *l) { [out appendFormat:@"%@\n", l]; fprintf(stderr, "[GPTCompat16][selftest:metal16] %s\n", l.UTF8String); };
    void (^check)(NSString *, BOOL) = ^(NSString *n, BOOL ok) { ok ? pass++ : fail++; line([NSString stringWithFormat:@"%@ metal16.%@", ok ? @"PASS" : @"FAIL", n]); };
    check(@"watched", gData && gBundle && gURL);
    id<MTLDevice> dev = MTLCreateSystemDefaultDevice();
    NSArray<NSBundle *> *bundles = cc_shader_bundles(); int loaded = 0;
    for (NSBundle *b in bundles) {
        NSString *what = b.bundlePath.lastPathComponent; NSError *e = nil;
        __block NSString *before = @"", *after = @"";
        id<MTLLibrary> plain = (dev && gBundle) ? gBundle(dev, @selector(newDefaultLibraryWithBundle:error:), b, &e) : nil;
        if (plain) { cc_describe(dev, plain, what, ^(NSString *l) { before = [l copy]; }); [plain release]; }
        id<MTLLibrary> lib = dev ? [dev newDefaultLibraryWithBundle:b error:&e] : nil;
        if (lib) { loaded++; cc_describe(dev, lib, what, ^(NSString *l) { after = [l copy]; }); [lib release]; }
        line([NSString stringWithFormat:@"INFO unchanged: %@", plain ? before : e.localizedDescription]);
        line([NSString stringWithFormat:@"INFO watched:   %@", lib ? after : e.localizedDescription]);
        if ([what hasPrefix:@"TibroCore_"])
            check([what stringByDeletingPathExtension], [before containsString:@"language version"] && [after hasSuffix:@" compiled"]);
    }
    check(@"six_libraries", bundles.count == 6 && loaded == 6);
    [dev release];
    line([NSString stringWithFormat:@"DONE metal16 pass=%d fail=%d", pass, fail]);
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"cc_out"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    [out writeToFile:[dir stringByAppendingPathComponent:@"selftest_metal16.txt"] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
}
#endif
