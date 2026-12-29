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

// The group of an item that names none, learned from an empty item that is removed again. Its name is new each time, so
// that whatever answers to it was made here. NULL while the system does not say (before the first unlock, or without any
// group); it is asked again next time, and the caller keeps its error.
static CFStringRef own_group(void) {
    static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
    static CFStringRef known;
    pthread_mutex_lock(&lock);
    if (!known) {
        CFUUIDRef uuid = CFUUIDCreate(NULL);
        CFStringRef name = CFUUIDCreateString(NULL, uuid);
        CFMutableDictionaryRef q = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
        CFDictionarySetValue(q, kSecClass, kSecClassGenericPassword);
        CFDictionarySetValue(q, kSecAttrService, CFSTR("GPTCompat16.group"));
        CFDictionarySetValue(q, kSecAttrAccount, name);
        CFMutableDictionaryRef add = CFDictionaryCreateMutableCopy(NULL, 0, q);
        CFDictionarySetValue(add, kSecAttrAccessible, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly);
        CFDictionarySetValue(add, kSecReturnAttributes, kCFBooleanTrue);
        CFTypeRef made = NULL;
        if (SecItemAdd(add, &made) == errSecSuccess) {
            CFTypeRef g = made && CFGetTypeID(made) == CFDictionaryGetTypeID() ? CFDictionaryGetValue(made, kSecAttrAccessGroup) : NULL;
            if (g && CFGetTypeID(g) == CFStringGetTypeID() && CFStringGetLength(g)) known = CFRetain(g);
            SecItemDelete(q);           // the name is nobody else's
        }
        if (made) CFRelease(made);
        CFRelease(add); CFRelease(q); CFRelease(name); CFRelease(uuid);
    }
    CFStringRef group = known;
    pthread_mutex_unlock(&lock);
    return group;
}

// A copy of q with our own group in place of the one it names. NULL if q names no group, or that one already.
static CFDictionaryRef in_own_group(CFDictionaryRef q) {
    CFTypeRef named = q ? CFDictionaryGetValue(q, kSecAttrAccessGroup) : NULL;
    CFStringRef own = named ? own_group() : NULL;
    if (!own || CFEqual(named, own)) return NULL;
    CFMutableDictionaryRef m = CFDictionaryCreateMutableCopy(NULL, 0, q);
    CFDictionarySetValue(m, kSecAttrAccessGroup, own);
    return m;
}

// Whether the system refuses the group q names. A search for nothing in particular: it changes nothing and returns nothing.
static int refused(CFDictionaryRef q) {
    CFTypeRef named = q ? CFDictionaryGetValue(q, kSecAttrAccessGroup) : NULL;
    if (!named) return 0;
    const void *keys[] = { kSecClass, kSecAttrService, kSecAttrAccessGroup };
    const void *values[] = { kSecClassGenericPassword, CFSTR("GPTCompat16.group"), named };
    CFDictionaryRef ask = CFDictionaryCreate(NULL, keys, values, 3, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    const OSStatus st = SecItemCopyMatching(ask, NULL);
    CFRelease(ask);
    return st == errSecMissingEntitlement;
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
// The query and the change may each name a group; only a refused one is replaced. A query without a group is left alone when
// the change names a refused one: it reaches every group of the app, and none of those items is meant to move.
KC_EXPORT OSStatus cc16_kcUpdate(CFDictionaryRef q, CFDictionaryRef u) {
    OSStatus st = SecItemUpdate(q, u);
    int moved = 0;
    if ((st == errSecMissingEntitlement || st == kNoAccessForItem) && q && CFDictionaryContainsKey(q, kSecAttrAccessGroup)) {
        CFDictionaryRef oq = refused(q) ? in_own_group(q) : NULL, ou = refused(u) ? in_own_group(u) : NULL;
        if (oq || ou) { st = SecItemUpdate(oq ? oq : q, ou ? ou : u); moved = 1; }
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
