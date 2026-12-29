// Keychain access groups: the app pins items to "2DC432GLL2.com.openai.shared" / "...group.com.openai.chat".
// A re-signed build (other team, or the simulator with no keychain entitlement) is not entitled to those
// groups and SecItem* fails (errSecMissingEntitlement), which leaves first-launch auth recovery stuck.
// The call goes out unchanged first. Only when the system answers "missing entitlement" is it repeated
// without kSecAttrAccessGroup, so items live in the app's default group. On a device install that keeps
// the app's own entitlements this is a plain pass-through.
// The patched images import these functions by name (redirect_*.tsv). The interpose table below only serves images
// that ship unpatched: dyld ignores such a table in an app that runs under the normal signing policy.
#include <Security/Security.h>
#include <CoreFoundation/CoreFoundation.h>
#include <os/log.h>
#include <stdatomic.h>
#ifdef CC_REF
#define gptc_log(...) ((void)0)   // the reference run links this file alone
#else
#include "SafetyNet.h"
#endif

#define KC_EXPORT __attribute__((visibility("default")))

static CFDictionaryRef strip_group(CFDictionaryRef q) {
    if (!q || !CFDictionaryContainsKey(q, kSecAttrAccessGroup)) return NULL;
    CFMutableDictionaryRef m = CFDictionaryCreateMutableCopy(NULL, 0, q);
    CFDictionaryRemoveValue(m, kSecAttrAccessGroup);
    return m;
}

static atomic_int said_pass, said_strip;
static unsigned long n_logged;
static void note(const char *fn, CFDictionaryRef q, OSStatus st, int stripped) {
    if (stripped) { if (!atomic_exchange(&said_strip, 1)) gptc_log("keychain: access group not allowed here, items use the default group"); }
    else if (!atomic_exchange(&said_pass, 1)) gptc_log("keychain: calls pass through unchanged (first status %d)", (int)st);
    if (st == errSecSuccess && !stripped) return;
    if (n_logged++ > 60) return;
    os_log(OS_LOG_DEFAULT, "[GPTCompat16][keychain] %{public}s status=%d strippedGroup=%d", fn, (int)st, stripped);
}

KC_EXPORT OSStatus cc16_kcCopyMatching(CFDictionaryRef q, CFTypeRef *r) {
    OSStatus st = SecItemCopyMatching(q, r);
    CFDictionaryRef s = st == errSecMissingEntitlement ? strip_group(q) : NULL;
    if (s) st = SecItemCopyMatching(s, r);
    note("CopyMatching", q, st, s != NULL); if (s) CFRelease(s);
    return st;
}
KC_EXPORT OSStatus cc16_kcAdd(CFDictionaryRef a, CFTypeRef *r) {
    OSStatus st = SecItemAdd(a, r);
    CFDictionaryRef s = st == errSecMissingEntitlement ? strip_group(a) : NULL;
    if (s) st = SecItemAdd(s, r);
    note("Add", a, st, s != NULL); if (s) CFRelease(s);
    return st;
}
KC_EXPORT OSStatus cc16_kcUpdate(CFDictionaryRef q, CFDictionaryRef u) {
    OSStatus st = SecItemUpdate(q, u);
    CFDictionaryRef s = NULL, su = NULL;
    if (st == errSecMissingEntitlement) {
        s = strip_group(q); su = strip_group(u);
        if (s || su) st = SecItemUpdate(s ? s : q, su ? su : u);
    }
    note("Update", q, st, s != NULL || su != NULL); if (s) CFRelease(s); if (su) CFRelease(su);
    return st;
}
KC_EXPORT OSStatus cc16_kcDelete(CFDictionaryRef q) {
    OSStatus st = SecItemDelete(q);
    CFDictionaryRef s = st == errSecMissingEntitlement ? strip_group(q) : NULL;
    if (s) st = SecItemDelete(s);
    note("Delete", q, st, s != NULL); if (s) CFRelease(s);
    return st;
}

__attribute__((used, section("__DATA,__interpose"))) static const struct { const void *rep, *orig; } cc_kc_interpose[] = {
    { (const void *)cc16_kcCopyMatching, (const void *)SecItemCopyMatching },
    { (const void *)cc16_kcAdd, (const void *)SecItemAdd },
    { (const void *)cc16_kcUpdate, (const void *)SecItemUpdate },
    { (const void *)cc16_kcDelete, (const void *)SecItemDelete },
};
