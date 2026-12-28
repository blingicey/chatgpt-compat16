// A list with a diffable data source whose app animates a change of its layout with performBatchUpdates. MRC.
//
// Adapted from px86-dev/Encore-Lite shims/mobile/DiffableUpdates.m at 45d16b3 (GPL-3.0). Changes: only on iOS 16, collections
// only (neither app does it with a table), and a switch for the tests.
//
// iOS 16 ends the app: such a list "must be updated via the UICollectionViewDiffableDataSource APIs". Later versions allow it
// when the items stay the same. Let UIKit mark the call as an update of the data source and restore the state before, just as
// it does for the data source's own updates.
#import <TargetConditionals.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

#if TARGET_OS_SIMULATOR
extern BOOL cc16_test_original;         // Touch16.m
#else
static const BOOL cc16_test_original = NO;
#endif

@interface UICollectionView (CCDiffable16)
- (void)_performDiffableUpdate:(void (^)(void))updates;
- (BOOL)_isConnectedToDiffableDataSource;
@end

typedef void (*Batch)(UICollectionView *, SEL, void (^)(void), void (^)(BOOL));
static Batch systemBatch;
static void batchUpdates(UICollectionView *self, SEL command, void (^updates)(void), void (^completion)(BOOL)) {
    if (cc16_test_original || ![self _isConnectedToDiffableDataSource]) { systemBatch(self, command, updates, completion); return; }
    [self _performDiffableUpdate:^{ systemBatch(self, command, updates, completion); }];
}

__attribute__((constructor)) static void install(void) {
    @autoreleasepool {
        if (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion != 16) return;
        Class list = UICollectionView.class;
        Method method = class_getInstanceMethod(list, @selector(performBatchUpdates:completion:));
        if (method && [list instancesRespondToSelector:@selector(_performDiffableUpdate:)] &&
            [list instancesRespondToSelector:@selector(_isConnectedToDiffableDataSource)])
            systemBatch = (Batch)method_setImplementation(method, (IMP)batchUpdates);
    }
}
