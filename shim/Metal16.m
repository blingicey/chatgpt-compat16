// Metal shader libraries of the app on iOS 16.
//
// The six default.metallib files inside ChatGPT.framework were compiled for iOS 18.0 (library header: target
// OS 18.0; every function: AIR 2.7, Metal language 3.2). Three places in the app load one of them with
// -[MTLDevice newDefaultLibraryWithBundle:error:] (the voice background, the "orbit" animation and the
// avatar); the other three are used through SwiftUI shaders, which iOS 16 does not have at all.
// Whether Metal of iOS 16 accepts such a library cannot be tested off the device (the simulator refuses a
// device library for another reason). So this file does two things, both only after a load has FAILED:
//   1. It retries the load with a copy of the file in memory whose header says "built for the running OS"
//      (variant 1), and then with the per-function version tags lowered to AIR 2.5 / Metal 3.0 as well
//      (variant 2). The compiled code itself is not touched. If a retry works the app gets that library;
//      if none does, the app gets the original error, as before.
//   2. It writes what happened to the device log.
// Once per build it also tries the six libraries by itself a few seconds after launch and logs the result,
// so that one run on the device answers the question without opening the voice screen.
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
static BOOL cc_newer(NSData *d) {
    const uint8_t *b = d.bytes;
    return d.length >= 88 && !memcmp(b, "MTLB", 4)
        && rd16(b + 12) > (NSUInteger)NSProcessInfo.processInfo.operatingSystemVersion.majorVersion;
}

static NSData *cc_variant(NSData *file, int variant, int os) {
    NSMutableData *m = [NSMutableData dataWithData:file]; uint8_t *b = m.mutableBytes; uint64_t n = m.length;
    NSOperatingSystemVersion v = NSProcessInfo.processInfo.operatingSystemVersion;
    wr16(b + 12, (uint16_t)v.majorVersion); wr16(b + 14, (uint16_t)v.minorVersion);
    if (os) b[11] = (uint8_t)os;
    if (variant >= 2) {
        uint64_t off, size; memcpy(&off, b + 24, 8); memcpy(&size, b + 32, 8);
        if (off < n && size <= n - off)
            for (uint64_t i = off; i + 14 <= off + size; i++)
                if (!memcmp(b + i, "VERS", 4) && rd16(b + i + 4) == 8) {
                    wr16(b + i + 6, 2); wr16(b + i + 8, 5); wr16(b + i + 10, 3); wr16(b + i + 12, 0); i += 13;
                }
    }
    return m;
}

static id cc_load(id device, NSData *data, NSError **error) NS_RETURNS_RETAINED {
    dispatch_data_t dd = dispatch_data_create(data.bytes, data.length, NULL, DISPATCH_DATA_DESTRUCTOR_DEFAULT);
    id lib = gData(device, @selector(newLibraryWithData:error:), dd, error);
    dispatch_release(dd);
    return lib;
}

static id cc_retry(id device, NSData *file, NSString *what) NS_RETURNS_RETAINED {
    if (!file || !cc_newer(file)) return nil;
    const uint8_t *b = file.bytes;
    gptc_log("metal: %s is built for OS %u.%u (file format %u.%u); retrying with an edited header", cs(what),
             rd16(b + 12), rd16(b + 14), rd16(b + 6), rd16(b + 8));
    for (int variant = 1; variant <= 2; variant++) {
        NSError *e = nil;
        id lib = cc_load(device, cc_variant(file, variant, 0), &e);
        gptc_log("metal: %s variant %d: %s", cs(what), variant, lib ? "loaded" : cs(e.localizedDescription));
        if (lib) return lib;
    }
    return nil;
}

static id cc_bundle(id self, SEL _cmd, NSBundle *bundle, NSError **error) {
    NSError *e = nil;
    id lib = gBundle(self, _cmd, bundle, &e);
    if (lib) return lib;
    NSString *what = bundle.bundlePath.lastPathComponent, *path = [bundle pathForResource:@"default" ofType:@"metallib"];
    gptc_log("metal: default library of %s did not load: %s", cs(what), cs(e.localizedDescription));
    lib = cc_retry(self, path ? [NSData dataWithContentsOfFile:path] : nil, what);
    if (!lib && error) *error = e;
    return lib;
}

static id cc_url(id self, SEL _cmd, NSURL *url, NSError **error) {
    NSError *e = nil;
    id lib = gURL(self, _cmd, url, &e);
    if (lib) return lib;
    NSString *what = url.lastPathComponent;
    gptc_log("metal: library file %s did not load: %s", cs(what), cs(e.localizedDescription));
    lib = cc_retry(self, url.isFileURL ? [NSData dataWithContentsOfURL:url] : nil, what);
    if (!lib && error) *error = e;
    return lib;
}

static id cc_data(id self, SEL _cmd, dispatch_data_t data, NSError **error) {
    NSError *e = nil;
    id lib = gData(self, _cmd, data, &e);
    if (lib || !data) { if (!lib && error) *error = e; return lib; }
    const void *bytes = NULL; size_t size = 0;
    dispatch_data_t map = dispatch_data_create_map(data, &bytes, &size);
    NSData *file = bytes ? [NSData dataWithBytes:bytes length:size] : nil;
    if (map) dispatch_release(map);
    gptc_log("metal: library data (%zu bytes) did not load: %s", size, cs(e.localizedDescription));
    lib = cc_retry(self, file, @"library data");
    if (!lib && error) *error = e;
    return lib;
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
// CC_SELFTEST=metal16: the loaders are watched, and a failed load of each of the six libraries ends with the
// original error and no exception. A device library never loads in the simulator, so as an extra (INFO) the
// test marks a copy as a simulator library and reports whether the edited copy then loads and compiles.
void cc_selftest_metal16(void) {
    NSMutableString *out = [NSMutableString string]; __block int pass = 0, fail = 0;
    void (^line)(NSString *) = ^(NSString *l) { [out appendFormat:@"%@\n", l]; fprintf(stderr, "[GPTCompat16][selftest:metal16] %s\n", l.UTF8String); };
    void (^check)(NSString *, BOOL) = ^(NSString *n, BOOL ok) { ok ? pass++ : fail++; line([NSString stringWithFormat:@"%@ metal16.%@", ok ? @"PASS" : @"FAIL", n]); };
    check(@"watched", gData && gBundle && gURL);
    id<MTLDevice> dev = MTLCreateSystemDefaultDevice();
    NSArray<NSBundle *> *bundles = cc_shader_bundles(); int consistent = 0;
    for (NSBundle *b in bundles) {
        NSString *what = b.bundlePath.lastPathComponent; NSError *e = nil;
        id<MTLLibrary> lib = dev ? [dev newDefaultLibraryWithBundle:b error:&e] : nil;
        consistent += (lib != nil) != (e != nil);
        line([NSString stringWithFormat:@"INFO %@: %@", what, lib ? @"loaded" : e.localizedDescription]);
        [lib release];
        NSData *file = [NSData dataWithContentsOfFile:[b pathForResource:@"default" ofType:@"metallib"]];
        for (int variant = 1; dev && gData && file && variant <= 2; variant++) {
            NSError *e2 = nil;
            id<MTLLibrary> sim = cc_load(dev, cc_variant(file, variant, 0x87), &e2);
            line([NSString stringWithFormat:@"INFO %@ as a simulator library, variant %d: %@", what, variant, sim ? @"loaded" : e2.localizedDescription]);
            if (sim) { cc_describe(dev, sim, what, line); [sim release]; break; }
        }
    }
    check(@"six_libraries", bundles.count == 6);
    check(@"error_or_library", dev && consistent == (int)bundles.count);
    [dev release];
    line([NSString stringWithFormat:@"DONE metal16 pass=%d fail=%d", pass, fail]);
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"cc_out"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    [out writeToFile:[dir stringByAppendingPathComponent:@"selftest_metal16.txt"] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
}
#endif
