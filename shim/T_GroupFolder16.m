#include <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#import <Foundation/Foundation.h>

// The folder of an app group the fixture owns stays the system's. For the group of either app, which the fixture does not own,
// as after signing again with another team, there is a folder of its own; for any other one still nothing. tools/test_host.sh signs the fixture with two groups for this.
static int passed, failed;
static NSMutableString *report;
static void line(NSString *text) {
    [report appendFormat:@"%@\n", text];
    NSLog(@"[GPTCompat16][selftest:groupfolder16] %@", text);
}
static void check(const char *name, BOOL ok) {
    if (ok) passed++; else failed++;
    line([NSString stringWithFormat:@"%s %s", ok ? "PASS" : "FAIL", name]);
}

__attribute__((visibility("default"))) void cc_selftest_groupfolder16(void) {
    report = [[NSMutableString alloc] init];
    NSLog(@"[GPTCompat16][selftest:groupfolder16] start");
    NSFileManager *files = NSFileManager.defaultManager;
    NSString *home = [NSHomeDirectory() stringByResolvingSymlinksInPath];
    BOOL (^inside)(NSURL *) = ^BOOL(NSURL *u) { return [[u.path stringByResolvingSymlinksInPath] hasPrefix:[home stringByAppendingString:@"/"]]; };
    NSURL *owned = [files containerURLForSecurityApplicationGroupIdentifier:@"group.org.compat16.fixture"];
    check("owned.system", owned && !inside(owned));
    NSURL *a = [files containerURLForSecurityApplicationGroupIdentifier:@"group.com.openai.chat"];
    NSURL *b = [files containerURLForSecurityApplicationGroupIdentifier:@"group.com.anthropic.claude"];
    check("other.own_folder", a && inside(a) && a.hasDirectoryPath);
    check("other.apart", b && ![a isEqual:b]);
    check("other.stays", [a isEqual:[[[[NSFileManager alloc] init] autorelease] containerURLForSecurityApplicationGroupIdentifier:@"group.com.openai.chat"]]);
    NSURL *file = [a URLByAppendingPathComponent:@"note.txt"];
    check("other.writable", [@"x" writeToURL:file atomically:YES encoding:NSUTF8StringEncoding error:NULL] && [files fileExistsAtPath:file.path]);
    BOOL directory = NO;
    check("other.caches", [files fileExistsAtPath:[a URLByAppendingPathComponent:@"Library/Caches"].path isDirectory:&directory] && directory);
    for (NSString *name in @[@"", @"group.com.example", @"group.com.openai.chat/../x"])
        check([NSString stringWithFormat:@"none.%@", name].UTF8String, ![files containerURLForSecurityApplicationGroupIdentifier:name]);
    line([NSString stringWithFormat:@"DONE groupfolder16 pass=%d fail=%d", passed, failed]);
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"cc_out"];
    [files createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    [report writeToFile:[dir stringByAppendingPathComponent:@"selftest_groupfolder16.txt"] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
}
#endif
