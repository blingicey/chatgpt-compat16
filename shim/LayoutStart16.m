// A collection view gets its first data source while its layout is asked to start over. MRC.
//
// Adapted from px86-dev/Encore-Lite shims/mobile/DataSourceInvalidation.m at 45d16b3 (GPL-3.0). Changes: only on iOS 16,
// manual reference counting (the deferred request keeps the view until the next turn of the main queue).
//
// -[UICollectionView setDataSource:] has the layout invalidate itself at once. A layout of the app's own can ask for the
// data source there, and an app that makes that one the first time it is asked for makes another, which is set and has the
// layout ask again, until the stack is used up (ChatGPT 1.2026.342). A view that had no data source and is in no window has
// nothing laid out yet, so that can wait until the data source is there; in a window only what the first request leads to
// waits. Only for layouts that have their own answer to invalidateLayoutWithContext:.
#import <UIKit/UIKit.h>
#include <objc/message.h>
#include <objc/runtime.h>
#include <pthread.h>
#include <string.h>

static void (*originalSet)(UICollectionView *, SEL, id);
static void (*originalInvalidate)(UICollectionView *, SEL);
static SEL invalidate;
// A setter may initialize a second collection. Keep one pending reload per active view, including reloads for an outer view
// during the nested setter.
typedef struct Setup {
    UICollectionView *view;
    struct Setup *previous;
    BOOL waited;
    BOOL now;           // in a window: the first request is carried out, only those it leads to wait
} Setup;
static Setup *starting;                                        // main thread only
static Setup *setupFor(UICollectionView *view) {
    for (Setup *item = starting; item; item = item->previous)
        if (item->view == view) return item;
    return NULL;
}

static BOOL layoutIsTheApps(UICollectionView *view) {
    UICollectionViewLayout *layout = view.collectionViewLayout;
    if (!layout) return NO;
    // The class whose method would run: one of UIKit's, or the app's.
    static SEL s; if (!s) s = @selector(invalidateLayoutWithContext:);
    Method method = class_getInstanceMethod(object_getClass(layout), s);
    for (Class c = object_getClass(layout); c; c = class_getSuperclass(c)) {
        if (class_getInstanceMethod(class_getSuperclass(c), s) == method) continue;         // inherited
        const char *image = class_getImageName(c);
#if TARGET_OS_SIMULATOR
        // The simulator's own frameworks have the path of the runtime in front.
        return image && !strstr(image, "/RuntimeRoot/");
#else
        return image && strncmp(image, "/System/", 8) && strncmp(image, "/usr/lib/", 9);
#endif
    }
    return NO;
}

static void invalidateForReload(UICollectionView *self, SEL s) {
    Setup *item = pthread_main_np() ? setupFor(self) : NULL;
    if (item && !item->now) { item->waited = YES; return; }
    if (item) item->now = NO;
    originalInvalidate(self, s);
}
static void setDataSource(UICollectionView *self, SEL s, id source) {
    if (!pthread_main_np() || !source || setupFor(self) || self.dataSource || !layoutIsTheApps(self)) { originalSet(self, s, source); return; }
    // A view in a window may be laid out before the next turn of the main queue, so there the layout still hears of it at
    // once. If the app makes another data source then, the outer one is the one the app keeps: it is set again.
    Setup item = {self, starting, NO, self.window != nil};
    starting = &item;
    @try {
        originalSet(self, s, source);
        if (item.waited && self.dataSource != source) originalSet(self, s, source);
    } @finally { starting = item.previous; }
    if (item.waited) dispatch_async(dispatch_get_main_queue(), ^{ if (self.dataSource) originalInvalidate(self, invalidate); });
}

__attribute__((constructor)) static void install(void) {
    @autoreleasepool {
        if (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion != 16) return;
        Class view = objc_getClass("UICollectionView"); invalidate = sel_registerName("_invalidateLayoutForReload");
        Method set = class_getInstanceMethod(view, @selector(setDataSource:)), reload = class_getInstanceMethod(view, invalidate);
        if (!set || !reload) return;
        originalInvalidate = (void *)method_setImplementation(reload, (IMP)invalidateForReload);
        originalSet = (void *)method_setImplementation(set, (IMP)setDataSource);
    }
}
