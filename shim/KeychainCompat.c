// Keychain access groups: the apps name their own ("2DC432GLL2.com.openai.shared", "Q6L2SF6YDW.com.anthropic.claude.shared", ...).
// A package signed again with another team, or the simulator, may not use them, and SecItem* fails
// (errSecMissingEntitlement): no login is kept, and first-launch auth recovery gets stuck.
// The call goes out unchanged first. Only when the system refuses the group it names is it repeated with the group this
// package does own, the one iOS gives to an item that names none. It is always named: without a group a deletion or a
// change would reach the items of every group the app may use. With the app's own rights this is a plain pass-through.
// The apps keep items of the same name in two groups (Claude a copy of its login in each) and delete one of them. So the
// items of the refused groups stay apart in the one group: the service begins with the name of the group, the creator, which
// neither app uses, finds them where a query names no service, and an answer shows what the app stored. The items of the
// group iOS would have given to an unnamed one keep their names; the app may look for those without a group.
// Not covered, because neither app does it (Claude 1.261223.19, ChatGPT 1.2026.342: every password query that names a group
// names a service, and no change names one): a query for that first group without a service would reach all of them, and a
// change of the service through a query without a group would take the prefix off.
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

// Not CFDictionaryCreateMutableCopy: that keeps the callbacks of the original, which may not retain what is put in later.
static void put(const void *key, const void *value, void *into) { CFDictionarySetValue(into, key, value); }
static CFMutableDictionaryRef copied(CFDictionaryRef d) {
    CFMutableDictionaryRef m = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    if (d) CFDictionaryApplyFunction(d, put, m);
    return m;
}
static CFTypeRef get(CFDictionaryRef d, CFTypeRef key) { return d ? CFDictionaryGetValue(d, key) : NULL; }
static CFStringRef string(CFTypeRef v) { return v && CFGetTypeID(v) == CFStringGetTypeID() ? (CFStringRef)v : NULL; }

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
        CFMutableDictionaryRef add = copied(q);
        CFDictionarySetValue(add, kSecAttrAccessible, kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly);
        CFDictionarySetValue(add, kSecReturnAttributes, kCFBooleanTrue);
        CFTypeRef made = NULL;
        if (SecItemAdd(add, &made) == errSecSuccess) {
            CFStringRef g = made && CFGetTypeID(made) == CFDictionaryGetTypeID() ? string(get(made, kSecAttrAccessGroup)) : NULL;
            if (g && CFStringGetLength(g)) known = CFRetain(g);
            SecItemDelete(q);           // the name is nobody else's
        }
        if (made) CFRelease(made);
        CFRelease(add); CFRelease(q); CFRelease(name); CFRelease(uuid);
    }
    CFStringRef group = known;
    pthread_mutex_unlock(&lock);
    return group;
}

// The group q names, if the system refuses it. The search is for nothing in particular: it changes and returns nothing.
static CFStringRef refused(CFDictionaryRef q) {
    CFStringRef named = string(get(q, kSecAttrAccessGroup));
    if (!named) return NULL;
    const void *keys[] = { kSecClass, kSecAttrService, kSecAttrAccessGroup };
    const void *values[] = { kSecClassGenericPassword, CFSTR("GPTCompat16.group"), named };
    CFDictionaryRef ask = CFDictionaryCreate(NULL, keys, values, 3, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    const OSStatus st = SecItemCopyMatching(ask, NULL);
    CFRelease(ask);
    return st == errSecMissingEntitlement ? named : NULL;
}

// Whether items of g keep their names. The first group of each app's original rights: an item that names none is in it.
static int plain(CFStringRef g) {               // NULL: a group the system allows
    return !g || CFEqual(g, CFSTR("2DC432GLL2.com.openai.shared")) || CFEqual(g, CFSTR("Q6L2SF6YDW.com.anthropic.claude"));
}
static CFStringRef service_in(CFStringRef g, CFStringRef service) {
    return plain(g) ? CFRetain(service) : CFStringCreateWithFormat(NULL, NULL, CFSTR("%@|%@"), g, service);
}
static void mark(CFMutableDictionaryRef m, CFStringRef g) {
    SInt32 n = 0;                               // the same in every launch, so not CFHash
    if (!plain(g)) {
        uint32_t h = 2166136261u;
        for (CFIndex i = 0; i < CFStringGetLength(g); i++) h = (h ^ CFStringGetCharacterAtIndex(g, i)) * 16777619u;
        n = (SInt32)((h & 0x3fffffff) | 0x40000000);
    }
    CFNumberRef creator = CFNumberCreate(NULL, kCFNumberSInt32Type, &n);
    CFDictionarySetValue(m, kSecAttrCreator, creator);
    CFRelease(creator);
}
static int password(CFDictionaryRef q) { CFTypeRef c = get(q, kSecClass); return c && CFEqual(c, kSecClassGenericPassword); }

// q as it reads in our own group, its refused group being g.
static CFMutableDictionaryRef in_own_group(CFDictionaryRef q, CFStringRef g, int adding) {
    CFStringRef own = own_group();
    if (!own) return NULL;
    CFMutableDictionaryRef m = copied(q);
    CFDictionarySetValue(m, kSecAttrAccessGroup, own);
    if (password(q) && !plain(g)) {
        CFStringRef service = string(get(q, kSecAttrService));
        if (service || adding) {
            CFStringRef s = service_in(g, service ? service : CFSTR(""));
            CFDictionarySetValue(m, kSecAttrService, s);
            CFRelease(s);
        }
        mark(m, g);
    }
    return m;
}

// The change u to the items of q. from: the refused group of q, to: that of u; one of them may be NULL. An item that moves is
// renamed with its group, also when it leaves for a group the system allows. NULL if neither q nor u names its service.
static CFMutableDictionaryRef change(CFDictionaryRef q, CFDictionaryRef u, CFStringRef from, CFStringRef to) {
    CFStringRef target = string(get(u, kSecAttrAccessGroup)), into = target ? to : from;
    const int renamed = target && !(from && CFEqual(from, target)) && !(plain(from) && plain(into));
    CFStringRef service = string(get(u, kSecAttrService));
    if (password(q) && renamed && !service && !(service = string(get(q, kSecAttrService)))) return NULL;
    CFMutableDictionaryRef m = copied(u);
    if (to) CFDictionarySetValue(m, kSecAttrAccessGroup, own_group());
    if (password(q) && service) {
        CFStringRef s = service_in(into, service);
        CFDictionarySetValue(m, kSecAttrService, s);
        CFRelease(s);
    }
    if (password(q) && renamed) mark(m, into);
    return m;
}

// An answer as the app's own group would give it.
static CFTypeRef as_stored(CFTypeRef v, CFStringRef g) {
    if (CFGetTypeID(v) == CFArrayGetTypeID()) {
        CFMutableArrayRef out = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
        for (CFIndex i = 0; i < CFArrayGetCount(v); i++) {
            CFTypeRef one = as_stored(CFArrayGetValueAtIndex(v, i), g);
            CFArrayAppendValue(out, one);
            CFRelease(one);
        }
        return out;
    }
    if (CFGetTypeID(v) != CFDictionaryGetTypeID()) return CFRetain(v);
    CFMutableDictionaryRef m = copied(v);
    if (get(m, kSecAttrAccessGroup)) CFDictionarySetValue(m, kSecAttrAccessGroup, g);
    CFStringRef service = string(get(m, kSecAttrService));
    CFStringRef prefix = CFStringCreateWithFormat(NULL, NULL, CFSTR("%@|"), g);
    if (service && !plain(g) && CFStringHasPrefix(service, prefix)) {
        const CFIndex n = CFStringGetLength(prefix);
        CFStringRef s = CFStringCreateWithSubstring(NULL, service, CFRangeMake(n, CFStringGetLength(service) - n));
        CFDictionarySetValue(m, kSecAttrService, s);
        CFDictionaryRemoveValue(m, kSecAttrCreator);
        CFRelease(s);
    }
    CFRelease(prefix);
    return m;
}
static void answer(CFTypeRef *r, OSStatus st, CFStringRef g) {
    if (st != errSecSuccess || !r || !*r) return;
    CFTypeRef v = as_stored(*r, g);
    CFRelease(*r);
    *r = v;
}

static atomic_int said_pass, said_moved;
static atomic_uint n_logged;
static void note(const char *fn, OSStatus st, int moved) {
    if (moved) { if (!atomic_exchange(&said_moved, 1)) gptc_log("keychain: access group not allowed here, items use the default group"); }
    else if (!atomic_exchange(&said_pass, 1)) gptc_log("keychain: calls pass through unchanged (first status %d)", (int)st);
    if (st == errSecSuccess && !moved) return;
    if (atomic_fetch_add(&n_logged, 1) > 60) return;
    os_log(OS_LOG_DEFAULT, "[GPTCompat16][keychain] %{public}s status=%d movedGroup=%d", fn, (int)st, moved);
}

KC_EXPORT OSStatus cc16_kcCopyMatching(CFDictionaryRef q, CFTypeRef *r) {
    OSStatus st = SecItemCopyMatching(q, r);
    CFStringRef g = st == errSecMissingEntitlement ? refused(q) : NULL;
    CFDictionaryRef s = g ? in_own_group(q, g, 0) : NULL;
    if (s) { st = SecItemCopyMatching(s, r); answer(r, st, g); CFRelease(s); }
    note("CopyMatching", st, s != NULL);
    return st;
}
KC_EXPORT OSStatus cc16_kcAdd(CFDictionaryRef a, CFTypeRef *r) {
    OSStatus st = SecItemAdd(a, r);
    CFStringRef g = st == errSecMissingEntitlement ? refused(a) : NULL;
    CFDictionaryRef s = g ? in_own_group(a, g, 1) : NULL;
    if (s) { st = SecItemAdd(s, r); answer(r, st, g); CFRelease(s); }
    note("Add", st, s != NULL);
    return st;
}
// The query and the change may each name a group; only a refused one is replaced. A query without a group is left alone when
// the change names a refused one: it reaches every group of the app, and none of those items is meant to move.
KC_EXPORT OSStatus cc16_kcUpdate(CFDictionaryRef q, CFDictionaryRef u) {
    OSStatus st = SecItemUpdate(q, u);
    int moved = 0;
    if ((st == errSecMissingEntitlement || st == kNoAccessForItem) && get(q, kSecAttrAccessGroup)) {
        CFStringRef from = refused(q), to = refused(u);
        if ((from || to) && own_group()) {
            CFDictionaryRef where = from ? in_own_group(q, from, 0) : copied(q), what = change(q, u, from, to);
            if (what) { st = SecItemUpdate(where, what); moved = 1; CFRelease(what); }
            CFRelease(where);
        }
    }
    note("Update", st, moved);
    return st;
}
KC_EXPORT OSStatus cc16_kcDelete(CFDictionaryRef q) {
    OSStatus st = SecItemDelete(q);
    CFStringRef g = st == errSecMissingEntitlement ? refused(q) : NULL;
    CFDictionaryRef s = g ? in_own_group(q, g, 0) : NULL;
    if (s) { st = SecItemDelete(s); CFRelease(s); }
    note("Delete", st, s != NULL);
    return st;
}

__attribute__((used, section("__DATA,__interpose"))) static const struct { const void *rep, *orig; } cc_kc_interpose[] = {
    { (const void *)cc16_kcCopyMatching, (const void *)SecItemCopyMatching },
    { (const void *)cc16_kcAdd, (const void *)SecItemAdd },
    { (const void *)cc16_kcUpdate, (const void *)SecItemUpdate },
    { (const void *)cc16_kcDelete, (const void *)SecItemDelete },
};
