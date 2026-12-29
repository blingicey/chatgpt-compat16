#include <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#import <Foundation/Foundation.h>
#import <Security/Security.h>

// Made-up items under an access group this app does not own, as after re-signing with another team. The system refuses
// the group; the entries the apps are bound to must store, find, change and remove the item all the same, and must leave
// an item of the same name alone that sits in another group the app does own. tools/test_host.sh signs the fixture with
// two groups for this.
extern OSStatus cc16_kcCopyMatching(CFDictionaryRef, CFTypeRef *);
extern OSStatus cc16_kcAdd(CFDictionaryRef, CFTypeRef *);
extern OSStatus cc16_kcUpdate(CFDictionaryRef, CFDictionaryRef);
extern OSStatus cc16_kcDelete(CFDictionaryRef);

static NSString *const kForeign = @"AAAAAAAAAA.example.shared";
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
        (id)kSecAttrService: @"cc16.fixture", (id)kSecAttrAccount: @"nobody" }];
    if (group) d[(id)kSecAttrAccessGroup] = group;
    return d;
}
static NSData *text(NSString *s) { return [s dataUsingEncoding:NSUTF8StringEncoding]; }
static NSMutableDictionary *with(NSMutableDictionary *d, id key, id value) { d[key] = value; return d; }
static NSString *value(NSString *group, BOOL ours, OSStatus *st) {
    CFTypeRef found = NULL;
    CFDictionaryRef q = (CFDictionaryRef)with(item(group), (id)kSecReturnData, @YES);
    *st = ours ? cc16_kcCopyMatching(q, &found) : SecItemCopyMatching(q, &found);
    NSData *data = [(id)found autorelease];
    return data ? [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease] : nil;
}

__attribute__((visibility("default"))) void cc_selftest_keychain16(void) {
    report = [[NSMutableString alloc] init];
    NSLog(@"[GPTCompat16][selftest:keychain16] start");
    OSStatus st, found;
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
        st = cc16_kcAdd((CFDictionaryRef)with(item(other), (id)kSecValueData, text(@"keep")), NULL);
        check("keychain.allowed_group", st == errSecSuccess && [value(other, NO, &st) isEqual:@"keep"], st);
        // What the app would see without the retry, so that a pass below means something.
        NSMutableDictionary *add = with(item(kForeign), (id)kSecValueData, text(@"one"));
        st = SecItemAdd((CFDictionaryRef)add, NULL);
        check("system.refuses", st == errSecMissingEntitlement, st);
        st = cc16_kcDelete((CFDictionaryRef)item(kForeign));
        check("keychain.nothing_to_delete", st == errSecItemNotFound, st);
        check("keychain.other_kept_1", [value(other, NO, &st) isEqual:@"keep"], st);
        value(kForeign, YES, &st);
        check("keychain.other_not_found", st == errSecItemNotFound, st);
        st = cc16_kcAdd((CFDictionaryRef)add, NULL);
        check("keychain.add", st == errSecSuccess, st);
        st = cc16_kcAdd((CFDictionaryRef)add, NULL);
        check("keychain.add_twice", st == errSecDuplicateItem, st);
        st = cc16_kcUpdate((CFDictionaryRef)item(kForeign), (CFDictionaryRef)@{ (id)kSecValueData: text(@"two") });
        check("keychain.update", st == errSecSuccess, st);
        NSString *now = value(kForeign, YES, &st);
        check("keychain.find", [now isEqual:@"two"], st);
        // The change names a group as well: the item stays where it is.
        st = cc16_kcUpdate((CFDictionaryRef)item(kForeign), (CFDictionaryRef)@{ (id)kSecValueData: text(@"three"), (id)kSecAttrAccessGroup: kForeign });
        check("keychain.update_both", st == errSecSuccess, st);
        now = value(own, NO, &st);
        check("keychain.in_own_group", [now isEqual:@"three"], st);
        check("keychain.other_kept_2", [value(other, NO, &st) isEqual:@"keep"], st);
        // A change that names the refused group. Without a group in the query it would reach the other one's item too.
        st = cc16_kcUpdate((CFDictionaryRef)item(nil), (CFDictionaryRef)@{ (id)kSecValueData: text(@"no"), (id)kSecAttrAccessGroup: kForeign });
        check("keychain.update_everywhere", st != errSecSuccess && [value(own, NO, &found) isEqual:@"three"] && [value(other, NO, &found) isEqual:@"keep"], st);
        // In the app's other group: that one stays the place to look, and its item does not take the place of the first.
        st = cc16_kcUpdate((CFDictionaryRef)item(other), (CFDictionaryRef)@{ (id)kSecValueData: text(@"no"), (id)kSecAttrAccessGroup: kForeign });
        check("keychain.update_other", st == errSecDuplicateItem && [value(own, NO, &found) isEqual:@"three"] && [value(other, NO, &found) isEqual:@"keep"], st);
        // With the first gone it moves to the group an item of this app has without that right.
        st = cc16_kcDelete((CFDictionaryRef)item(kForeign));
        check("keychain.delete", st == errSecSuccess, st);
        value(kForeign, YES, &st);
        check("keychain.gone", st == errSecItemNotFound, st);
        check("keychain.other_kept_3", [value(other, NO, &st) isEqual:@"keep"], st);
        st = cc16_kcUpdate((CFDictionaryRef)item(other), (CFDictionaryRef)@{ (id)kSecValueData: text(@"four"), (id)kSecAttrAccessGroup: kForeign });
        check("keychain.move", st == errSecSuccess && [value(own, NO, &found) isEqual:@"four"] && ![value(other, NO, &found) length], st);
        // The app's own group named outright: nothing is refused, nothing is replaced.
        st = cc16_kcUpdate((CFDictionaryRef)item(own), (CFDictionaryRef)@{ (id)kSecValueData: text(@"five"), (id)kSecAttrAccessGroup: own });
        check("keychain.own_named", st == errSecSuccess && [value(own, NO, &found) isEqual:@"five"], st);
        SecItemDelete((CFDictionaryRef)item(own));
        NSMutableDictionary *probe = [NSMutableDictionary dictionaryWithDictionary:@{ (id)kSecClass: (id)kSecClassGenericPassword, (id)kSecAttrService: @"GPTCompat16.group" }];
        st = SecItemCopyMatching((CFDictionaryRef)probe, NULL);
        check("keychain.probe_removed", st == errSecItemNotFound, st);
        SecItemDelete((CFDictionaryRef)item(other));
    }
    line([NSString stringWithFormat:@"DONE keychain16 pass=%d fail=%d", passed, failed]);
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"cc_out"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    [report writeToFile:[dir stringByAppendingPathComponent:@"selftest_keychain16.txt"] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
}
#endif
