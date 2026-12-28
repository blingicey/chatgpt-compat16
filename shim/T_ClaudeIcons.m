// The app's own symbols, measured inside the app (CC_CLAUDE_PROBE=icons): where the ink is, as a share of the point size.
// Up to about 20 points iOS 16 uses the stored bitmaps, which are right; the sizes above must give the same place.
// Only numbers and names are written, no pictures. MRC.
#import <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#import <UIKit/UIKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct { double x, y, w, h; int ink; double width, height; } CCInk;
static CCInk measure(NSString *name, NSBundle *bundle, double size, UIImageSymbolWeight weight) {
    CCInk r = {0};
    UIImage *image = [UIImage imageNamed:name inBundle:bundle withConfiguration:
        [UIImageSymbolConfiguration configurationWithPointSize:size weight:weight scale:UIImageSymbolScaleMedium]];
    if (!image) return r;
    enum { SIDE = 256 };
    static unsigned char p[SIDE * SIDE * 4]; memset(p, 0, sizeof p);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(p, SIDE, SIDE, 8, SIDE * 4, space, kCGImageAlphaPremultipliedLast);
    CGContextTranslateCTM(c, 0, SIDE); CGContextScaleCTM(c, 2, -2);
    UIGraphicsPushContext(c);
    [[image imageWithTintColor:UIColor.blackColor renderingMode:UIImageRenderingModeAlwaysOriginal] drawAtPoint:CGPointMake(20, 20)];
    UIGraphicsPopContext(); CGContextRelease(c); CGColorSpaceRelease(space);
    int x0 = SIDE, y0 = SIDE, x1 = -1, y1 = -1;
    for (int y = 0; y < SIDE; y++) for (int x = 0; x < SIDE; x++) if (p[(y * SIDE + x) * 4 + 3] > 100) {
        r.ink++; if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y;
    }
    r.width = image.size.width / size; r.height = image.size.height / size;
    if (r.ink) { r.x = (x0 / 2.0 - 20) / size; r.y = (y0 / 2.0 - 20) / size; r.w = (x1 - x0 + 1) / 2.0 / size; r.h = (y1 - y0 + 1) / 2.0 / size; }
    return r;
}
static int failures;
static void compare(NSString *name, NSBundle *bundle) {
    const UIImageSymbolWeight weights[] = {UIImageSymbolWeightRegular, UIImageSymbolWeightBold};
    for (int w = 0; w < 2; w++) {
        CCInk small = measure(name, bundle, 17, weights[w]);
        const double sizes[] = {24, 30, 40};
        for (int i = 0; i < 3; i++) {
            CCInk big = measure(name, bundle, sizes[i], weights[w]);
            // Half a pixel at the small size is 0.03 of it.
            BOOL ok = small.ink && big.ink && fabs(big.x - small.x) < 0.06 && fabs(big.y - small.y) < 0.06 &&
                      fabs(big.w - small.w) < 0.07 && fabs(big.h - small.h) < 0.07;
            if (!ok) failures++;
            fprintf(stderr, "[GPTCompat16][pack] %s icon %s w%d %.0fpt ink=%d at %.3f,%.3f %.3fx%.3f of %.2fx%.2f; 17pt ink=%d at %.3f,%.3f %.3fx%.3f\n",
                    ok ? "PASS" : "FAIL", name.UTF8String, w, sizes[i], big.ink, big.x, big.y, big.w, big.h, big.width, big.height,
                    small.ink, small.x, small.y, small.w, small.h);
        }
    }
}
// T_IconScreen.swift: the same names on screen, drawn by SwiftUI and by an image view.
extern void cc_test_icon_screen(NSArray *icons, void (^done)(int));

static void add(NSMutableArray *icons, NSBundle *bundle, NSString *format, NSArray *names) {
    if (bundle) for (NSString *name in names) [icons addObject:@[[NSString stringWithFormat:format, name], bundle]];
}
static void run(void *unused) {
    (void)unused;
    @autoreleasepool {
        NSMutableArray *icons = [NSMutableArray array];
        for (NSString *family in @[@"cds_icon.large.%@", @"anthropicon.large.%@"])
            add(icons, NSBundle.mainBundle, family, @[@"create", @"code", @"voice", @"projects"]);
        NSString *maps = [NSBundle.mainBundle pathForResource:@"GooglePlaces_GooglePlacesSwiftTarget" ofType:@"bundle"];
        add(icons, maps ? [NSBundle bundleWithPath:[maps stringByAppendingPathComponent:@"GooglePlacesSwift.bundle"]] : nil,
            @"google_symbols/%@_symbol", @[@"warning", @"open_in_new", @"ev_station"]);
        NSString *spark = [NSBundle.mainBundle pathForResource:@"ClaudeDesignSystem_ClaudeSparkSymbol" ofType:@"bundle"];
        add(icons, spark ? [NSBundle bundleWithPath:spark] : nil, @"%@", @[@"custom.claude.spark"]);
        for (NSArray *icon in icons) compare(icon[0], icon[1]);
        cc_test_icon_screen(icons, ^(int wrong) { fprintf(stderr, "[GPTCompat16][pack] DONE icons fail=%d\n", failures + wrong); });
    }
}
// The same for ChatGPT's symbols, with those Glyph16.m corrects while the app runs for comparison.
__attribute__((visibility("default"))) void cc_selftest_icons16(void) {
    failures = 0;
    NSMutableArray *icons = [NSMutableArray array];
    add(icons, NSBundle.mainBundle, @"OpenAI/Symbols/%@", @[@"square-and-pencil", @"microphone", @"voice"]);
    NSString *frameworks = [NSBundle.mainBundle.privateFrameworksPath stringByAppendingPathComponent:@"ChatGPT.framework"];
    NSBundle *talk = [NSBundle bundleWithPath:[frameworks stringByAppendingPathComponent:@"ChatGPTConversation_ChatGPTConversation.bundle"]];
    NSBundle *orbit = [NSBundle bundleWithPath:[frameworks stringByAppendingPathComponent:@"TibroCore_TibroCore.bundle"]];
    add(icons, talk, @"%@", @[@"BalloonedSparkle", @"UpgradeBlossom"]); add(icons, orbit, @"%@", @[@"OrbitClockHide"]);
    for (NSArray *icon in icons) compare(icon[0], icon[1]);
    cc_test_icon_screen(icons, ^(int wrong) {
        const int all = failures + wrong;
        NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:@"cc_out"];
        [NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
        NSString *line = [NSString stringWithFormat:@"%@ icons talk=%d orbit=%d\nDONE icons16 pass=%d fail=%d\n", all ? @"FAIL" : @"PASS", talk != nil, orbit != nil, !all, all != 0];
        [line writeToFile:[folder stringByAppendingPathComponent:@"selftest_icons16.txt"] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        fprintf(stderr, "[GPTCompat16][selftest:icons16] %s", line.UTF8String);
    });
}
__attribute__((constructor)) static void schedule(void) {
    const char *mode = getenv("CC_CLAUDE_PROBE");
    if (mode && !strcmp(mode, "icons")) dispatch_after_f(dispatch_time(DISPATCH_TIME_NOW, 6 * NSEC_PER_SEC), dispatch_get_main_queue(), NULL, run);
}
#endif
