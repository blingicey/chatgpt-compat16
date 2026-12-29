#include <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#import <Foundation/Foundation.h>
#import <Security/Security.h>

// One made-up item under an access group this app does not own, as after re-signing with another team. The system
// refuses the group; the entries the apps are bound to must store, find, change and remove the item all the same.
extern OSStatus cc16_kcCopyMatching(CFDictionaryRef, CFTypeRef *);
extern OSStatus cc16_kcAdd(CFDictionaryRef, CFTypeRef *);
extern OSStatus cc16_kcUpdate(CFDictionaryRef, CFDictionaryRef);
extern OSStatus cc16_kcDelete(CFDictionaryRef);

static int passed, failed;
static void check(const char *name, BOOL ok, OSStatus got) {
    if (ok) passed++; else failed++;
    NSLog(@"[GPTCompat16][selftest:keychain16] %s %s status=%d", ok ? "PASS" : "FAIL", name, (int)got);
}

__attribute__((visibility("default"))) void cc_selftest_keychain16(void) {
    NSLog(@"[GPTCompat16][selftest:keychain16] start");
    NSDictionary *item = @{ (id)kSecClass: (id)kSecClassGenericPassword, (id)kSecAttrService: @"cc16.fixture",
                            (id)kSecAttrAccount: @"nobody", (id)kSecAttrAccessGroup: @"AAAAAAAAAA.example.shared" };
    NSMutableDictionary *add = item.mutableCopy, *find = item.mutableCopy;
    add[(id)kSecValueData] = [@"one" dataUsingEncoding:NSUTF8StringEncoding];
    find[(id)kSecReturnData] = @YES;
    cc16_kcDelete((__bridge CFDictionaryRef)item);
    // What the app would see without the retry, so that a pass below means something.
    OSStatus bare = SecItemAdd((__bridge CFDictionaryRef)add, NULL);
    check("system.refuses", bare == errSecMissingEntitlement, bare);
    OSStatus st = cc16_kcAdd((__bridge CFDictionaryRef)add, NULL);
    check("keychain.add", st == errSecSuccess, st);
    NSDictionary *change = @{ (id)kSecValueData: [@"two" dataUsingEncoding:NSUTF8StringEncoding] };
    st = cc16_kcUpdate((__bridge CFDictionaryRef)item, (__bridge CFDictionaryRef)change);
    check("keychain.update", st == errSecSuccess, st);
    CFTypeRef found = NULL;
    st = cc16_kcCopyMatching((__bridge CFDictionaryRef)find, &found);
    NSData *data = CFBridgingRelease(found);
    check("keychain.find", st == errSecSuccess && [data isEqual:change[(id)kSecValueData]], st);
    st = cc16_kcDelete((__bridge CFDictionaryRef)item);
    check("keychain.delete", st == errSecSuccess, st);
    st = cc16_kcCopyMatching((__bridge CFDictionaryRef)find, NULL);
    check("keychain.gone", st == errSecItemNotFound, st);
    NSLog(@"[GPTCompat16][selftest:keychain16] DONE keychain16 pass=%d fail=%d", passed, failed);
}
#endif
