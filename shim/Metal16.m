// Metal shader libraries of the app on iOS 16: a note in the device log, no change of behaviour.
//
// The six default.metallib files inside ChatGPT.framework were compiled for iOS 18.0 (library header: target
// OS 18.0; every function is tagged AIR 2.7, Metal language 3.2). Three places in the app load one of them
// with -[MTLDevice newDefaultLibraryWithBundle:error:] (the voice background, the "orbit" animation and the
// avatar); the other three are used through SwiftUI shaders, which iOS 16 does not have at all.
// Measured on the iOS 16.4 simulator: such a library loads, but every render pipeline made from it is
// refused at once with "Function ... is using language version 3.2 which is incompatible with this OS".
// Metal of iOS 16 knows language 3.0, of iOS 17 language 3.1.
// Lowering the version tags does not help: the pipeline then fails later and slowly (10 to 30 s) with
// "Compiler encountered an internal error", so that was dropped. The app itself goes on without the effect:
// the avatar and the voice background log the error and continue, the orbit animation passes it to its
// caller. This file therefore only writes one line per affected library to the device log, so that a missing
// effect on the device can be told apart from a new defect.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <TargetConditionals.h>
#include "SafetyNet.h"

static uint16_t rd16(const uint8_t *b) { uint16_t v; memcpy(&v, b, 2); return v; }
static const char *cs(NSString *s) { return s.UTF8String ?: "?"; }

static NSArray<NSBundle *> *cc_shader_bundles(void) {
    NSMutableArray *out = [NSMutableArray array];
    NSBundle *main = NSBundle.mainBundle;
    NSString *dir = [main.privateFrameworksPath stringByAppendingPathComponent:@"ChatGPT.framework"];
    // Claude's voice and settings shader bundles are at the top level.
    if ([main.executablePath.lastPathComponent isEqualToString:@"Claude"]) dir = main.bundlePath;
    for (NSString *name in [[NSFileManager.defaultManager contentsOfDirectoryAtPath:dir error:NULL] sortedArrayUsingSelector:@selector(compare:)]) {
        if (![name hasSuffix:@".bundle"]) continue;
        NSString *path = [dir stringByAppendingPathComponent:name];
        if (![NSFileManager.defaultManager fileExistsAtPath:[path stringByAppendingPathComponent:@"default.metallib"]]) continue;
        NSBundle *b = [NSBundle bundleWithPath:path];
        if (b) [out addObject:b];
    }
    return out;
}

// Header of a Metal library: "MTLB", platform u16, file version 2 x u16, type u8, OS u8, OS version 2 x u16,
// file size u64, then offset and size (u64 each) of the function list. Each function in the list carries a
// tag "VERS", u16 length 8, then AIR major, minor, language major, minor.
// Returns the newest Metal language minor version (of major 3) a function of the library is tagged with, or -1.
static int cc_language(NSBundle *bundle, int *osMajor) {
    NSData *file = [NSData dataWithContentsOfFile:[bundle pathForResource:@"default" ofType:@"metallib"] ?: @""];
    const uint8_t *b = file.bytes; uint64_t n = file.length; int newest = -1;
    if (n < 88 || memcmp(b, "MTLB", 4)) return -1;
    if (osMajor) *osMajor = rd16(b + 12);
    uint64_t off, size; memcpy(&off, b + 24, 8); memcpy(&size, b + 32, 8);
    if (off >= n || size > n - off) return -1;
    for (uint64_t i = off; i + 14 <= off + size; i++) {
        if (memcmp(b + i, "VERS", 4) || rd16(b + i + 4) != 8) continue;
        if (rd16(b + i + 10) == 3 && (int)rd16(b + i + 12) > newest) newest = rd16(b + i + 12);
        i += 13;
    }
    return newest;
}

static int cc_known_language(void) {            // newest Metal 3.x the running OS accepts; -1 = no limit known
    NSInteger os = NSProcessInfo.processInfo.operatingSystemVersion.majorVersion;
    return os == 16 ? 0 : os == 17 ? 1 : -1;
}

__attribute__((constructor)) static void cc_metal16(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 6 * NSEC_PER_SEC), dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        @autoreleasepool {
            int known = cc_known_language(), affected = 0;
            if (known < 0) return;
            for (NSBundle *bundle in cc_shader_bundles()) {
                int os = 0, lang = cc_language(bundle, &os);
                if (lang <= known) continue;
                affected++;
                gptc_log("metal: %s is compiled for Metal 3.%d (iOS %d); this OS accepts up to 3.%d, its effect is not shown",
                         cs(bundle.bundlePath.lastPathComponent), lang, os, known);
            }
            if (!affected) gptc_log("metal: no shader library is newer than this OS accepts");
        }
    });
}

#if TARGET_OS_SIMULATOR
// CC_SELFTEST=metal16: the six libraries are found and their tags are read (language 3.2), and the two
// libraries of the orbit animation and the voice background are refused by this OS for that reason (the
// defect this file reports; it is not repaired).
void cc_selftest_metal16(void) {
    NSMutableString *out = [NSMutableString string]; __block int pass = 0, fail = 0;
    void (^line)(NSString *) = ^(NSString *l) { [out appendFormat:@"%@\n", l]; fprintf(stderr, "[GPTCompat16][selftest:metal16] %s\n", l.UTF8String); };
    void (^check)(NSString *, BOOL) = ^(NSString *n, BOOL ok) { ok ? pass++ : fail++; line([NSString stringWithFormat:@"%@ metal16.%@", ok ? @"PASS" : @"FAIL", n]); };
    id<MTLDevice> dev = MTLCreateSystemDefaultDevice();
    NSArray<NSBundle *> *bundles = cc_shader_bundles(); int tagged = 0, refused = 0;
    for (NSBundle *b in bundles) {
        NSString *what = b.bundlePath.lastPathComponent; NSError *e = nil; NSString *result = @"not loaded";
        int os = 0, lang = cc_language(b, &os);
        if (lang == 2 && os == 18) tagged++;
        id<MTLLibrary> lib = dev ? [dev newDefaultLibraryWithBundle:b error:&e] : nil;
        if (!lib) result = [NSString stringWithFormat:@"did not load: %@", e.localizedDescription];
        else {
            id<MTLFunction> vertex = nil, fragment = nil;
            for (NSString *name in lib.functionNames) {
                id<MTLFunction> f = [lib newFunctionWithName:name];
                if (f.functionType == MTLFunctionTypeVertex && !vertex) vertex = f;
                else if (f.functionType == MTLFunctionTypeFragment && !fragment) fragment = f;
                else [f release];
            }
            result = [NSString stringWithFormat:@"%lu functions, no vertex + fragment pair", (unsigned long)lib.functionNames.count];
            if (vertex && fragment) {
                MTLRenderPipelineDescriptor *d = [[MTLRenderPipelineDescriptor alloc] init];
                d.vertexFunction = vertex; d.fragmentFunction = fragment; d.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
                id<MTLRenderPipelineState> state = [dev newRenderPipelineStateWithDescriptor:d error:&e];
                result = state ? [NSString stringWithFormat:@"%@ + %@ compiled", vertex.name, fragment.name]
                               : [NSString stringWithFormat:@"%@ + %@ refused: %@", vertex.name, fragment.name, e.localizedDescription];
                if (!state && [what hasPrefix:@"TibroCore_"] && [e.localizedDescription containsString:@"language version"]) refused++;
                [state release]; [d release];
            }
            [vertex release]; [fragment release]; [lib release];
        }
        line([NSString stringWithFormat:@"INFO %@: Metal 3.%d, iOS %d; %@", what, lang, os, result]);
    }
    check(@"six_libraries", bundles.count == 6);
    check(@"tags_read", tagged == 6);
    check(@"refused_for_language", refused == 2);
    [dev release];
    line([NSString stringWithFormat:@"DONE metal16 pass=%d fail=%d", pass, fail]);
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"cc_out"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    [out writeToFile:[dir stringByAppendingPathComponent:@"selftest_metal16.txt"] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
}
#endif
