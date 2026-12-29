#include <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#import <Foundation/Foundation.h>
#import <Security/Security.h>

// Made-up items under access groups this app does not own, as after re-signing with another team. The system refuses the
// groups; the entries the apps are bound to must store, find, change and remove the items all the same, keep those of one
// group apart from those of another, and leave an item of the same name alone that sits in a group the app does own.
// tools/test_host.sh signs the fixture with two groups for this.
extern OSStatus cc16_kcCopyMatching(CFDictionaryRef, CFTypeRef *);
extern OSStatus cc16_kcAdd(CFDictionaryRef, CFTypeRef *);
extern OSStatus cc16_kcUpdate(CFDictionaryRef, CFDictionaryRef);
extern OSStatus cc16_kcDelete(CFDictionaryRef);

static NSString *const kForeign = @"AAAAAAAAAA.example.shared";
// The group an unnamed item of Claude is in; the entries know it by name. Nothing else here is Claude's.
static NSString *const kFirst = @"Q6L2SF6YDW.com.anthropic.claude";
static NSString *const kService = @"cc16.fixture";
static int passed, failed;
static NSMutableString *report;
static void line(NSString *text) {
    [report appendFormat:@"%@\n", text];
    NSLog(@"[GPTCompat16][selftest:keychain16] %@", text);
}
static void check(const char *name, BOOL ok, OSStatus got) {
    if (ok) passed++; else failed++;
    line([NSString stringWithFormat:@"%s %s status=%d", ok ? "PASS" : "FAIL", name, (int)got]);
}
static NSMutableDictionary *item(NSString *group) {
    NSMutableDictionary *d = [NSMutableDictionary dictionaryWithDictionary:@{ (id)kSecClass: (id)kSecClassGenericPassword,
        (id)kSecAttrService: kService, (id)kSecAttrAccount: @"nobody" }];
    if (group) d[(id)kSecAttrAccessGroup] = group;
    return d;
}
static NSData *text(NSString *s) { return [s dataUsingEncoding:NSUTF8StringEncoding]; }
static NSMutableDictionary *with(NSMutableDictionary *d, id key, id value) { d[key] = value; return d; }
static NSMutableDictionary *without(NSMutableDictionary *d, id key) { [d removeObjectForKey:key]; return d; }
static id find(NSDictionary *q, BOOL ours, OSStatus *st) {
    CFTypeRef found = NULL;
    *st = ours ? cc16_kcCopyMatching((CFDictionaryRef)q, &found) : SecItemCopyMatching((CFDictionaryRef)q, &found);
    return [(id)found autorelease];
}
static NSString *value(NSString *group, BOOL ours, OSStatus *st) {
    NSData *data = find(with(item(group), (id)kSecReturnData, @YES), ours, st);
    return data ? [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease] : nil;
}
static BOOL holds(NSString *group, NSString *expected) {
    OSStatus st;
    NSString *now = value(group, YES, &st);
    return expected ? [now isEqual:expected] : st == errSecItemNotFound;
}
static OSStatus add(NSString *group, NSString *s) { return cc16_kcAdd((CFDictionaryRef)with(item(group), (id)kSecValueData, text(s)), NULL); }
static OSStatus update(NSString *group, NSString *s, NSString *to) {
    NSMutableDictionary *u = [NSMutableDictionary dictionaryWithObject:text(s) forKey:(id)kSecValueData];
    if (to) u[(id)kSecAttrAccessGroup] = to;
    return cc16_kcUpdate((CFDictionaryRef)item(group), (CFDictionaryRef)u);
}

__attribute__((visibility("default"))) void cc_selftest_keychain16(void) {
    report = [[NSMutableString alloc] init];
    NSLog(@"[GPTCompat16][selftest:keychain16] start");
    OSStatus st;
    // The group of an item that names none, and the other one of the two.
    NSString *g1 = @"group.org.compat16.fixture", *g2 = @"group.org.compat16.other", *own = nil;
    for (NSString *g in @[g1, g2]) SecItemDelete((CFDictionaryRef)item(g));
    CFTypeRef made = NULL;
    st = SecItemAdd((CFDictionaryRef)with(with(item(nil), (id)kSecValueData, text(@"own")), (id)kSecReturnAttributes, @YES), &made);
    if (st == errSecSuccess) own = [[[(NSDictionary *)made objectForKey:(id)kSecAttrAccessGroup] retain] autorelease];
    if (made) CFRelease(made);
    BOOL two = [own isEqual:g1] || [own isEqual:g2];
    check("fixture.groups", two, st);
    if (two) {
        NSString *other = [own isEqual:g1] ? g2 : g1;
        SecItemDelete((CFDictionaryRef)item(own));
        st = add(other, @"keep");
        check("allowed_group", st == errSecSuccess && [value(other, NO, &st) isEqual:@"keep"], st);
        // What the app would see without the retry, so that a pass below means something.
        for (NSString *g in @[kForeign, kFirst]) {
            st = SecItemAdd((CFDictionaryRef)with(item(g), (id)kSecValueData, text(@"no")), NULL);
            check("system.refuses", st == errSecMissingEntitlement, st);
        }
        st = cc16_kcDelete((CFDictionaryRef)item(kForeign));
        check("nothing_to_delete", st == errSecItemNotFound && holds(other, @"keep"), st);
        check("other_not_found", holds(kForeign, nil), 0);
        st = add(kForeign, @"one");
        check("add", st == errSecSuccess && holds(kForeign, @"one"), st);
        st = add(kForeign, @"no");
        check("add_twice", st == errSecDuplicateItem && holds(kForeign, @"one"), st);
        st = update(kForeign, @"two", nil);
        check("update", st == errSecSuccess && holds(kForeign, @"two"), st);
        // The change names a group as well: the item stays where it is.
        st = update(kForeign, @"three", kForeign);
        check("update_both", st == errSecSuccess && holds(kForeign, @"three"), st);

        // An item of the same name in the app's other group, as Claude keeps a copy of its login.
        check("apart.absent", holds(kFirst, nil), 0);
        st = add(kFirst, @"first");
        check("apart.add", st == errSecSuccess && holds(kFirst, @"first") && holds(kForeign, @"three"), st);
        check("apart.unnamed", [value(own, NO, &st) isEqual:@"first"], st);     // the group of items that name none
        NSDictionary *seen = find(with(item(kForeign), (id)kSecReturnAttributes, @YES), YES, &st);
        check("answer.one", [seen[(id)kSecAttrService] isEqual:kService] && [seen[(id)kSecAttrAccessGroup] isEqual:kForeign] && !seen[(id)kSecAttrCreator], st);
        NSMutableDictionary *all = with(with(without(without(item(kForeign), (id)kSecAttrService), (id)kSecAttrAccount), (id)kSecReturnAttributes, @YES), (id)kSecMatchLimit, (id)kSecMatchLimitAll);
        NSArray *list = find(all, YES, &st);
        check("answer.all", list.count == 1 && [list[0][(id)kSecAttrService] isEqual:kService] && [list[0][(id)kSecAttrAccessGroup] isEqual:kForeign], st);
        st = cc16_kcDelete((CFDictionaryRef)item(kFirst));
        check("apart.delete_first", st == errSecSuccess && holds(kFirst, nil) && holds(kForeign, @"three"), st);
        add(kFirst, @"first");
        st = cc16_kcDelete((CFDictionaryRef)without(item(kForeign), (id)kSecAttrService));      // everything of one group
        check("apart.delete_all", st == errSecSuccess && holds(kFirst, @"first") && holds(kForeign, nil), st);
        // From one group to the other, and back over one that is there already.
        st = update(kFirst, @"moved", kForeign);
        check("move.between", st == errSecSuccess && holds(kFirst, nil) && holds(kForeign, @"moved"), st);
        add(kFirst, @"first");
        st = update(kForeign, @"no", kFirst);
        check("move.occupied", st == errSecDuplicateItem && holds(kFirst, @"first") && holds(kForeign, @"moved"), st);

        // A change that names a refused group. Without a group in the query it would reach the other one's item too.
        st = update(nil, @"no", kForeign);
        check("update_everywhere", st != errSecSuccess && holds(kFirst, @"first") && holds(kForeign, @"moved") && holds(other, @"keep"), st);
        // In the app's other group: that one stays the place to look, and its item does not take the place of the first.
        st = update(other, @"no", kForeign);
        check("update_other", st == errSecDuplicateItem && holds(kForeign, @"moved") && holds(other, @"keep"), st);
        cc16_kcDelete((CFDictionaryRef)item(kForeign));
        st = update(other, @"four", kForeign);
        check("move", st == errSecSuccess && holds(kForeign, @"four") && holds(other, nil) && holds(kFirst, @"first"), st);
        // Out of a refused group into one the app has: there it answers to its plain name again.
        st = update(kForeign, @"out", other);
        check("move.allowed", st == errSecSuccess && holds(kForeign, nil) && holds(other, @"out") && [value(other, NO, &st) isEqual:@"out"], st);
        // The app's own group named outright: nothing is refused, nothing is replaced.
        st = update(own, @"five", own);
        check("own_named", st == errSecSuccess && [value(own, NO, &st) isEqual:@"five"], st);
        for (NSString *g in @[kForeign, kFirst, own, other]) cc16_kcDelete((CFDictionaryRef)item(g));
        NSDictionary *probe = @{ (id)kSecClass: (id)kSecClassGenericPassword, (id)kSecAttrService: @"GPTCompat16.group" };
        st = SecItemCopyMatching((CFDictionaryRef)probe, NULL);
        check("probe_removed", st == errSecItemNotFound, st);
    }
    line([NSString stringWithFormat:@"DONE keychain16 pass=%d fail=%d", passed, failed]);
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"cc_out"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    [report writeToFile:[dir stringByAppendingPathComponent:@"selftest_keychain16.txt"] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
}
#endif
