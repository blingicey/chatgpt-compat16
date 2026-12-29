// Keychain access groups: the app pins items to "2DC432GLL2.com.openai.shared" / "...group.com.openai.chat".
// A re-signed build (other team, or the simulator with no keychain entitlement) is not entitled to those
// groups and SecItem* fails (errSecMissingEntitlement), which leaves first-launch auth recovery stuck.
// The call goes out unchanged first. Only when the system answers "missing entitlement" is it repeated with the group
// this package does own, the one iOS gives to an item that names none. It is always named: without a group a deletion or
// a change would reach the items of every group the app may use. On a device install that keeps the app's own
// entitlements this is a plain pass-through.
// The patched images import these functions by name (redirect_*.tsv). The interpose table below only serves images
// that ship unpatched: dyld ignores such a table in an app that runs under the normal signing policy.
#include <Security/Security.h>
#include <CoreFoundation/CoreFoundation.h>
#include <os/log.h>
#include <pthread.h>
#include <stdatomic.h>
#ifdef CC_REF
#define gptc_log(...) ((void)0)   // the reference run links this file alone
#else
#include "SafetyNet.h"
#endif

#define KC_EXPORT __attribute__((visibility("default")))

enum { kNoAccessForItem = -25243 };     // errSecNoAccessForItem: a change into a group the app does not own

static CFStringRef group_of(CFTypeRef attributes) {
    CFStringRef g = attributes && CFGetTypeID(attributes) == CFDictionaryGetTypeID() ? CFDictionaryGetValue(attributes, kSecAttrAccessGroup) : NULL;
    return g && CFGetTypeID(g) == CFStringGetTypeID() && CFStringGetLength(g) ? CFRetain(g) : NULL;
}

// The group of an item that names none, learned from an empty item that is removed again. NULL while the system does not
// say (before the first unlock, or without any group); it is asked again next time, and the caller keeps its error.
static CFStringRef own_group(void) {
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    static CFStringRef known;
    pthread_mutex_lock(&lock);
    if (!known) {
        CFMutableDictionaryRef q = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
        CFDictionarySetValue(q, kSecClass, kSecClassGenericPassword);
        CFDictionarySetValue(q, kSecAttrService, CFSTR("GPTCompat16.group"));
        CFDictionarySetValue(q, kSecAttrAccount, CFSTR("own"));
        CFMutableDictionaryRef ask = CFDictionaryCreateMutableCopy(NULL, 0, q);
        CFDictionarySetValue(ask, kSecReturnAttributes, kCFBooleanTrue);
        CFMutableDictionaryRef add = CFDictionaryCreateMutableCopy(NULL, 0, ask);
        CFDictionarySetValue(add, kSecAttrAccessible, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly);
        CFTypeRef found = NULL;
        OSStatus st = SecItemAdd(add, &found);
        if (st == errSecDuplicateItem) st = SecItemCopyMatching(ask, &found);
        if (st == errSecSuccess) known = group_of(found);
        if (known) { CFDictionarySetValue(q, kSecAttrAccessGroup, known); SecItemDelete(q); }
        if (found) CFRelease(found);
        CFRelease(add); CFRelease(ask); CFRelease(q);
    }
    CFStringRef group = known;
    pthread_mutex_unlock(&lock);
    return group;
}

// A copy of q that names our own group. NULL if q names no group, or that one already.
static CFDictionaryRef in_own_group(CFDictionaryRef q) {
    CFTypeRef named = q ? CFDictionaryGetValue(q, kSecAttrAccessGroup) : NULL;
    CFStringRef own = named ? own_group() : NULL;
    if (!own || CFEqual(named, own)) return NULL;
    CFMutableDictionaryRef m = CFDictionaryCreateMutableCopy(NULL, 0, q);
    CFDictionarySetValue(m, kSecAttrAccessGroup, own);
    return m;
}

static atomic_int said_pass, said_moved;
static atomic_uint n_logged;
static void note(const char *fn, CFDictionaryRef q, OSStatus st, int moved) {
    if (moved) { if (!atomic_exchange(&said_moved, 1)) gptc_log("keychain: access group not allowed here, items use the default group"); }
    else if (!atomic_exchange(&said_pass, 1)) gptc_log("keychain: calls pass through unchanged (first status %d)", (int)st);
    if (st == errSecSuccess && !moved) return;
    if (atomic_fetch_add(&n_logged, 1) > 60) return;
    os_log(OS_LOG_DEFAULT, "[GPTCompat16][keychain] %{public}s status=%d movedGroup=%d", fn, (int)st, moved);
}

KC_EXPORT OSStatus cc16_kcCopyMatching(CFDictionaryRef q, CFTypeRef *r) {
    OSStatus st = SecItemCopyMatching(q, r);
    CFDictionaryRef s = st == errSecMissingEntitlement ? in_own_group(q) : NULL;
    if (s) st = SecItemCopyMatching(s, r);
    note("CopyMatching", q, st, s != NULL); if (s) CFRelease(s);
    return st;
}
KC_EXPORT OSStatus cc16_kcAdd(CFDictionaryRef a, CFTypeRef *r) {
    OSStatus st = SecItemAdd(a, r);
    CFDictionaryRef s = st == errSecMissingEntitlement ? in_own_group(a) : NULL;
    if (s) st = SecItemAdd(s, r);
    note("Add", a, st, s != NULL); if (s) CFRelease(s);
    return st;
}
// The query and the change may each name a group, and only one of them may be refused: the other keeps its own.
KC_EXPORT OSStatus cc16_kcUpdate(CFDictionaryRef q, CFDictionaryRef u) {
    OSStatus st = SecItemUpdate(q, u);
    int moved = 0;
    if (st == errSecMissingEntitlement || (st == kNoAccessForItem && u && CFDictionaryContainsKey(u, kSecAttrAccessGroup))) {
        CFDictionaryRef oq = in_own_group(q), ou = in_own_group(u);
        const CFDictionaryRef tries[3][2] = { { oq, u }, { q, ou }, { oq, ou } };
        for (int i = 0; i < 3 && (st == errSecMissingEntitlement || st == kNoAccessForItem); i++) {
            if (!tries[i][0] || !tries[i][1]) continue;
            st = SecItemUpdate(tries[i][0], tries[i][1]); moved = 1;
        }
        if (oq) CFRelease(oq);
        if (ou) CFRelease(ou);
    }
    note("Update", q, st, moved);
    return st;
}
KC_EXPORT OSStatus cc16_kcDelete(CFDictionaryRef q) {
    OSStatus st = SecItemDelete(q);
    CFDictionaryRef s = st == errSecMissingEntitlement ? in_own_group(q) : NULL;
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
