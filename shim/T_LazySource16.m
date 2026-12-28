// A layout that asks for the data source while it is being set, and an app that makes the data source the first time it is
// asked for (LayoutStart16.m). Follows Encore-Lite's tests/uikit/LazyDataSource.m at 45d16b3 (GPL-3.0), here on iOS 16's own
// UIKit. Also: weak references to leaving objects and pictures with a small scale, for T_Redirect16.swift. MRC.
#import <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#import <UIKit/UIKit.h>
#include <objc/message.h>
#include <objc/runtime.h>

void *cc16_weakInit(void *, void *), *cc16_weakAssign(void *, void *);
void *swift_unknownObjectWeakLoadStrong(void *);
void swift_unknownObjectWeakDestroy(void *);
void cc16_test_set_original(BOOL);

static void *first[2], *second[2]; static int gone;
@interface CCLeaving16 : NSObject @end
@implementation CCLeaving16
- (void)dealloc { cc16_weakInit(first, self); cc16_weakAssign(second, self); gone++; [super dealloc]; }
@end
int cc16_test_weak(void) {
    NSObject *kept = [NSObject new];
    cc16_weakInit(second, kept);
    id strong = swift_unknownObjectWeakLoadStrong(second);
    if (strong != kept) return 1;
    [strong release];
    [[CCLeaving16 new] release];
    if (gone != 1 || swift_unknownObjectWeakLoadStrong(first) || swift_unknownObjectWeakLoadStrong(second)) return 2;
    cc16_weakAssign(first, kept);
    [kept release];
    if (swift_unknownObjectWeakLoadStrong(first)) return 3;
    cc16_weakAssign(first, NULL); cc16_weakInit(second, @7);        // nil and a tagged pointer
    if (![(id)swift_unknownObjectWeakLoadStrong(second) isEqual:@7]) return 4;
    swift_unknownObjectWeakDestroy(first); swift_unknownObjectWeakDestroy(second);
    return 0;
}
static int raises(UIImage *image) { @try { (void)image.imageAsset; } @catch (NSException *e) { return 1; } return 0; }
int cc16_test_asset(UIImage *image) {       // bit 0: iOS 16 alone raises, bit 1: with the library
    cc16_test_set_original(YES); int alone = raises(image);
    cc16_test_set_original(NO); return alone | raises(image) << 1;
}

static int made, reloads;
@interface CCAskingLayout16 : UICollectionViewFlowLayout @property (nonatomic, copy) void (^ask)(void); @end
@implementation CCAskingLayout16
- (void)invalidateLayoutWithContext:(UICollectionViewLayoutInvalidationContext *)context { if (self.ask) self.ask(); [super invalidateLayoutWithContext:context]; }
- (void)dealloc { [_ask release]; [super dealloc]; }
@end
@interface CCSource16 : NSObject <UICollectionViewDataSource> @end
@implementation CCSource16
- (NSInteger)collectionView:(UICollectionView *)view numberOfItemsInSection:(NSInteger)section { return 3; }
- (UICollectionViewCell *)collectionView:(UICollectionView *)view cellForItemAtIndexPath:(NSIndexPath *)path { return [view dequeueReusableCellWithReuseIdentifier:@"c" forIndexPath:path]; }
@end
@interface CCLazyScreen16 : NSObject @property (nonatomic, retain) UICollectionView *view; @property (nonatomic, retain) CCSource16 *lazySource; @end
@implementation CCLazyScreen16
- (CCSource16 *)source {
    if (!_lazySource && made < 50) {
        made++;
        CCSource16 *source = [[CCSource16 new] autorelease]; self.view.dataSource = source; self.lazySource = source;
    }
    return _lazySource;
}
@end

static CCLazyScreen16 *screenWith(UIWindow *window) {
    CCLazyScreen16 *screen = [CCLazyScreen16 new];      // kept for the test's lifetime
    CCAskingLayout16 *layout = [[CCAskingLayout16 new] autorelease];
    screen.view = [[[UICollectionView alloc] initWithFrame:CGRectMake(0, 0, 300, 300) collectionViewLayout:layout] autorelease];
    [screen.view registerClass:UICollectionViewCell.class forCellWithReuseIdentifier:@"c"];
    if (window) [window addSubview:screen.view];
    __block CCLazyScreen16 *weak = screen; layout.ask = ^{ reloads++; (void)[weak source]; };
    return screen;
}

__attribute__((visibility("default"))) void cc_selftest_lazysource16(void) {
    __block int pass = 0, fail = 0; NSMutableString *text = [NSMutableString string];
    NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:@"cc_out"];
    [NSFileManager.defaultManager createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
    void (^say)(NSString *) = ^(NSString *line) {
        [text appendFormat:@"[GPTCompat16][selftest:lazysource16] %@\n", line];
        fprintf(stderr, "[GPTCompat16][selftest:lazysource16] %s\n", line.UTF8String);
        [text writeToFile:[folder stringByAppendingPathComponent:@"selftest_lazysource16.txt"] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    };
    void (^check)(BOOL, NSString *) = ^(BOOL ok, NSString *line) { ok ? pass++ : fail++; say([(ok ? @"PASS " : @"FAIL ") stringByAppendingString:line]); };
    UIWindow *window = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes)
        if ([scene isKindOfClass:UIWindowScene.class] && !window) { window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene]; }
    window.rootViewController = [[UIViewController new] autorelease]; window.hidden = NO;

    CCLazyScreen16 *away = screenWith(nil); CCSource16 *source = [away source];
    check(made == 1 && away.view.dataSource == source, [NSString stringWithFormat:@"away made=%d asked=%d", made, reloads]);
    const int before = reloads; made = 0;
    CCLazyScreen16 *shown = screenWith(window); CCSource16 *kept = [shown source];
    check(made <= 2 && shown.view.dataSource == kept && shown.lazySource == kept, [NSString stringWithFormat:@"shown made=%d", made]);
    made = 0;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC / 2), dispatch_get_main_queue(), ^{
        [away.view layoutIfNeeded]; [shown.view layoutIfNeeded];
        check(reloads > before && made == 0, [NSString stringWithFormat:@"told later asked=%d", reloads]);
        check([away.view numberOfItemsInSection:0] == 3 && [shown.view numberOfItemsInSection:0] == 3 && shown.view.visibleCells.count == 3, @"items");
        // An app animates a diffable list itself: as the system does it, and with ListUpdates16.m.
        UICollectionViewFlowLayout *flow = [[UICollectionViewFlowLayout new] autorelease];
        UICollectionView *list = [[[UICollectionView alloc] initWithFrame:CGRectMake(0, 300, 300, 300) collectionViewLayout:flow] autorelease];
        [list registerClass:UICollectionViewCell.class forCellWithReuseIdentifier:@"c"]; [window addSubview:list];
        UICollectionViewDiffableDataSource *diffable = [[UICollectionViewDiffableDataSource alloc] initWithCollectionView:list
            cellProvider:^UICollectionViewCell *(UICollectionView *v, NSIndexPath *p, id item) { return [v dequeueReusableCellWithReuseIdentifier:@"c" forIndexPath:p]; }];
        void (^apply)(NSArray *) = ^(NSArray *items) {
            NSDiffableDataSourceSnapshot *snapshot = [[NSDiffableDataSourceSnapshot new] autorelease];
            [snapshot appendSectionsWithIdentifiers:@[@0]]; [snapshot appendItemsWithIdentifiers:items];
            [diffable applySnapshot:snapshot animatingDifferences:NO]; [list layoutIfNeeded];
        };
        NSString *(^animate)(CGFloat) = ^NSString *(CGFloat side) {
            @try { [list performBatchUpdates:^{ flow.itemSize = CGSizeMake(side, side); [flow invalidateLayout]; } completion:nil]; }
            @catch (NSException *e) { return e.reason ?: e.name; }
            [list layoutIfNeeded];
            return @"no";
        };
        apply(@[@1, @2, @3]);
        cc16_test_set_original(YES); NSString *alone = animate(80); cc16_test_set_original(NO);
        NSString *ours = animate(90);
        CGSize side = [list layoutAttributesForItemAtIndexPath:[NSIndexPath indexPathForItem:0 inSection:0]].size;
        apply(@[@1, @2, @3, @4]);
        check([ours isEqualToString:@"no"] && side.width == 90 && [list numberOfItemsInSection:0] == 4,
              [NSString stringWithFormat:@"diffable raises=%@ side=%.0f items=%d; the system alone raises=%d", ours, side.width,
               (int)[list numberOfItemsInSection:0], ![alone isEqualToString:@"no"]]);
        window.hidden = YES;
        say([NSString stringWithFormat:@"DONE lazysource16 pass=%d fail=%d", pass, fail]);
    });
}
#endif
