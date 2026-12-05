// Keychain access groups: the app pins items to "2DC432GLL2.com.openai.shared" / "...group.com.openai.chat".
// A re-signed build (other team, or the simulator with no keychain entitlement) is not entitled to those
// groups and SecItem* fails (errSecMissingEntitlement), which leaves first-launch auth recovery stuck.
// We drop kSecAttrAccessGroup so items live in the app's default group. Interposed for every image.
#include <Security/Security.h>
#include <CoreFoundation/CoreFoundation.h>
#include <os/log.h>

static CFDictionaryRef strip_group(CFDictionaryRef q) {
    if (!q || !CFDictionaryContainsKey(q, kSecAttrAccessGroup)) return NULL;
    CFMutableDictionaryRef m = CFDictionaryCreateMutableCopy(NULL, 0, q);
    CFDictionaryRemoveValue(m, kSecAttrAccessGroup);
    return m;
}

static unsigned long n_logged;
static void note(const char *fn, CFDictionaryRef q, OSStatus st, int stripped) {
    if (st == errSecSuccess && !stripped) return;
    if (n_logged++ > 60) return;
    os_log(OS_LOG_DEFAULT, "[GPTCompat16][keychain] %{public}s status=%d strippedGroup=%d", fn, (int)st, stripped);
}

static OSStatus cc_SecItemCopyMatching(CFDictionaryRef q, CFTypeRef *r) {
    CFDictionaryRef s = strip_group(q);
    OSStatus st = SecItemCopyMatching(s ? s : q, r);
    note("CopyMatching", q, st, s != NULL); if (s) CFRelease(s);
    return st;
}
static OSStatus cc_SecItemAdd(CFDictionaryRef a, CFTypeRef *r) {
    CFDictionaryRef s = strip_group(a);
    OSStatus st = SecItemAdd(s ? s : a, r);
    note("Add", a, st, s != NULL); if (s) CFRelease(s);
    return st;
}
static OSStatus cc_SecItemUpdate(CFDictionaryRef q, CFDictionaryRef u) {
    CFDictionaryRef s = strip_group(q), su = strip_group(u);
    OSStatus st = SecItemUpdate(s ? s : q, su ? su : u);
    note("Update", q, st, s != NULL); if (s) CFRelease(s); if (su) CFRelease(su);
    return st;
}
static OSStatus cc_SecItemDelete(CFDictionaryRef q) {
    CFDictionaryRef s = strip_group(q);
    OSStatus st = SecItemDelete(s ? s : q);
    note("Delete", q, st, s != NULL); if (s) CFRelease(s);
    return st;
}

__attribute__((used, section("__DATA,__interpose"))) static const struct { const void *rep, *orig; } cc_kc_interpose[] = {
    { (const void *)cc_SecItemCopyMatching, (const void *)SecItemCopyMatching },
    { (const void *)cc_SecItemAdd, (const void *)SecItemAdd },
    { (const void *)cc_SecItemUpdate, (const void *)SecItemUpdate },
    { (const void *)cc_SecItemDelete, (const void *)SecItemDelete },
};
