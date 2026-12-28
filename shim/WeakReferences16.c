// A weak reference to an object that is being deallocated.
//
// Adapted from px86-dev/Encore-Lite shims/mobile/WeakReferences.c at 45d16b3 (GPL-3.0). Changes: names of our own, which
// the apps are pointed to (see Redirect16.swift).
//
// The Objective-C runtime ends the process when one is made. iOS 16's UITextView still sends notifications about its
// content while it goes away, and an app that answers them with a closure capturing the view weakly then stops. Swift's own
// objects give nil in that case, and so does this for the others. Nothing else about weak references changes.
#include <objc/message.h>
#include <objc/runtime.h>
#include <stdbool.h>
#include <stdint.h>

void *swift_unknownObjectWeakInit(void *reference, void *object);
void *swift_unknownObjectWeakAssign(void *reference, void *object);

// NSObject's and Swift's root classes both answer; the runtime asks the same thing before it gives up.
static void *alive(void *object) {
    if ((intptr_t)object <= 0) return object;           // nil, or a tagged pointer
    static SEL allows; if (!allows) allows = sel_registerName("allowsWeakReference");
    return ((bool (*)(void *, SEL))objc_msgSend)(object, allows) ? object : 0;
}

__attribute__((visibility("default"))) void *cc16_weakInit(void *reference, void *object) {
    return swift_unknownObjectWeakInit(reference, alive(object));
}
__attribute__((visibility("default"))) void *cc16_weakAssign(void *reference, void *object) {
    return swift_unknownObjectWeakAssign(reference, alive(object));
}
