// Simulator-only accessibility explorer. It has no generic "tap anything"
// path. Navigation names form a positive list and sensitive controls are vetoed.
// MRC, main queue only. Nothing from the AX tree survives a step.
#import <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <dlfcn.h>

extern void cc_route_walk(id root, void (^visit)(id));
static NSString *out, *lastSig, *beforeAction;
static NSData *previous;
static NSMutableDictionary *numbers, *paths, *graph;

static NSMutableArray *queue;
static int step, retries, limit, maxDepth, settling;
static double until;
static FILE *journal;

static void logLine(NSString *type, NSString *detail) {
    if (!journal) return;
    NSString *line = [detail stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
    fprintf(journal,"%d\t%s\t%s\t%s\n",step,lastSig.UTF8String ?: "-",type.UTF8String,line.UTF8String);
    fflush(journal);
}
static NSString *clean(NSString *s) {
    if (![s isKindOfClass:NSString.class] || !s.length) return @"";
    if ([s containsString:@"@"] || [s containsString:@"://"] || s.length > 120) return @"<redacted>";
    return [[s componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] componentsJoinedByString:@" "].lowercaseString;
}
static BOOL safe(NSString *s, NSString *identifier) {
    if (!s.length || [s containsString:@"<redacted>"]) return NO;
    NSString *both = [NSString stringWithFormat:@"%@ %@",s,identifier];
    for (NSString *word in @[@"delete",@"clear",@"remove",@"logout",@"signout",@"log out",@"sign out",@"payment",@"subscribe",
                           @"purchase",@"upgrade",@"buy",@"apple",@"google",@"account",@"permission",@"allow",@"camera",
                           @"microphone",@"password",@"email",@"external",@"https",@"send",@"share",@"confirm",@"voice"])
        if ([both containsString:word]) return NO;
    const char *extra = getenv("CC_CRAWL_DENY");
    if (extra) for (NSString *v in [[@(extra) lowercaseString] componentsSeparatedByString:@","])
        if (v.length && [both containsString:v]) return NO;
    return [@[@"log in or sign up",@"skip",@"back",@"close",@"cancel",@"dismiss",@"settings",@"menu",@"sidebar",
              @"open sidebar",@"show sidebar",@"search",@"search chats",@"personalization",@"general",@"appearance",
              @"theme",@"color scheme",@"language",@"notifications settings",@"data controls",@"about",@"more",
              @"chats",@"history",@"library",@"new chat",@"custom instructions",@"help menu",@"keyboard shortcuts",
              @"local preview",@"local composer"] containsObject:s];
}
static BOOL isBack(NSString *s) { return [@[@"back",@"close",@"cancel",@"dismiss"] containsObject:s]; }
static NSString *signature(NSArray *lines) {
    const unsigned char *p = (const unsigned char *)[[[lines sortedArrayUsingSelector:@selector(compare:)] componentsJoinedByString:@"\n"] UTF8String];
    uint64_t hash = 14695981039346656037ULL;
    while (p && *p) { hash ^= *p++; hash *= 1099511628211ULL; }
    return [NSString stringWithFormat:@"%016llx", (unsigned long long)hash];
}
static NSData *snapshot(UIWindow *w, BOOL *blank) {
    CGSize sz = w.bounds.size;
    if (sz.width < 1 || sz.height < 1 || sz.width > 4096 || sz.height > 4096) return nil;
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat defaultFormat]; fmt.scale = 1;
    UIGraphicsImageRenderer *r = [[[UIGraphicsImageRenderer alloc] initWithSize:sz format:fmt] autorelease];
    UIImage *image = [r imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [w drawViewHierarchyInRect:w.bounds afterScreenUpdates:NO];
    }];
    uint8_t pix[32*48] = {0};
    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    CGContextRef c = CGBitmapContextCreate(pix,32,48,8,32,gray,kCGImageAlphaNone);
    CGColorSpaceRelease(gray);
    if (c && image.CGImage) {
        CGContextSetInterpolationQuality(c,kCGInterpolationHigh);
        CGContextDrawImage(c,CGRectMake(0,0,32,48),image.CGImage);
        int lo=255, hi=0;
        for (int i=0;i<sizeof pix;i++) { lo=MIN(lo,pix[i]); hi=MAX(hi,pix[i]); }
        *blank = lo >= 253 || hi <= 2;
    }
    if (c) CGContextRelease(c);
    return UIImagePNGRepresentation(image);
}
static void stop(NSString *why) {
    logLine(@"done",why);
    if (journal) { fclose(journal); journal = NULL; }
    [previous release]; previous = nil;
    [beforeAction release]; beforeAction = nil;
    [lastSig release]; lastSig = nil;
    [numbers release]; [paths release]; [queue release]; [graph release]; [out release];
}
static void tick(void);
static void later(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 1500*NSEC_PER_MSEC),dispatch_get_main_queue(), ^{
        @autoreleasepool { @try { tick(); } @catch(NSException *e) { logLine(@"anomaly",e.name); stop(@"exception"); } }
    });
}

// Choose the oldest untried edge at the shallowest depth. If the screen
// has changed, replay only previously successful navigation edges.
static NSString *towards(NSString *here, NSString *dest, NSDictionary *actions) {
    if ([here isEqual:dest]) return nil;
    NSMutableArray *todo = [NSMutableArray arrayWithObject:here];
    NSMutableDictionary *first = [NSMutableDictionary dictionary];
    for (NSUInteger k=0;k<todo.count && k<64;k++) {
        NSString *node = todo[k];
        for (NSString *a in graph[node]) {
            if (!k && !actions[a]) continue;
            NSString *next = graph[node][a];
            if ([todo containsObject:next]) continue;
            first[next] = k ? first[node] : a;
            if ([next isEqual:dest]) return first[next];
            [todo addObject:next];
        }
    }
    return nil;
}
static void tick(void) {
    if (CFAbsoluteTimeGetCurrent() > until || step >= limit) return stop(@"budget");
    UIWindow *w = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class] || scene.activationState != UISceneActivationStateForegroundActive) continue;
        for (UIWindow *win in ((UIWindowScene *)scene).windows)
            if (win.isKeyWindow && win.windowLevel == UIWindowLevelNormal) w = win;
    }
    if (!w) { logLine(@"anomaly",@"no-key-window"); later(); return; }
    UIViewController *vc = w.rootViewController;
    while (vc.presentedViewController && !vc.presentedViewController.isBeingDismissed) vc = vc.presentedViewController;
    if ([vc isKindOfClass:UIAlertController.class] || [NSStringFromClass(vc.class) containsString:@"Remote"]) return stop(@"system-sheet");
    NSMutableArray *lines = [NSMutableArray array], *hints = [NSMutableArray array];
    NSMutableDictionary *actions = [NSMutableDictionary dictionary];
    __block UIScrollView *scroll = nil;
    __block BOOL sensitive = NO;
    cc_route_walk(vc.viewIfLoaded ?: w, ^(id e) {
        @try {
            if (lines.count > 700) return;
            NSString *cls = NSStringFromClass([e class]);
            if ([e isKindOfClass:UIView.class]) {
                UIView *v = e;
                if (v.hidden || v.alpha < 0.01 || v.window != w) return;
                if ([cls containsString:@"HostingView"] && CGRectIsEmpty(v.bounds)) [hints addObject:@"zero-host"];
                if ([v isKindOfClass:UILabel.class] && ((UILabel *)v).text.length && CGRectIsEmpty(v.bounds)) [hints addObject:@"zero-label"];
                if (!scroll && [v isKindOfClass:UIScrollView.class] && ![v isKindOfClass:UITextView.class] &&
                    ((UIScrollView *)v).contentSize.height > v.bounds.size.height+20) scroll = (UIScrollView *)v;
            }
            if ([e isKindOfClass:UITextField.class] &&
                ([(UITextField *)e isSecureTextEntry] || [(UITextField *)e keyboardType] == UIKeyboardTypeEmailAddress)) sensitive = YES;
            if (![e respondsToSelector:@selector(accessibilityLabel)]) return;
            NSString *label = clean([e accessibilityLabel]);
            NSString *ident = [e respondsToSelector:@selector(accessibilityIdentifier)] ? clean([e accessibilityIdentifier]) : @"";
            if (!label.length && !ident.length) return;
            UIAccessibilityTraits tr = [e accessibilityTraits];
            if ([label containsString:@"email"] || [label containsString:@"password"]) sensitive = YES;
            [lines addObject:[NSString stringWithFormat:@"%@\t%llu\t%@",cls,(unsigned long long)tr,label.length ? label : ident]];
            if (tr & (UIAccessibilityTraitLink|UIAccessibilityTraitNotEnabled)) return;
            if (!safe(label,ident) || actions[label]) return;
            if ((tr & UIAccessibilityTraitButton) || [e isKindOfClass:UIControl.class] ||
                [e isKindOfClass:UITableViewCell.class] || [e isKindOfClass:UICollectionViewCell.class] ||
                [e isKindOfClass:UITabBarItem.class] || [e isKindOfClass:UITextView.class]) actions[label] = e;
        } @catch (id exc) {}
    });
    if (sensitive) for (NSString *key in actions.allKeys) if (!isBack(key)) [actions removeObjectForKey:key];
    NSString *sig = signature(lines);
    BOOL blank=NO;
    NSData *png = snapshot(w,&blank);
    // Accessibility can switch to the presented controller before the
    // compositor replaces the preceding frame. Do not close it on that turn.
    BOOL changed = beforeAction && ![sig isEqual:lastSig];
    BOOL duplicate = changed && [previous isEqual:png];
    if (beforeAction && (duplicate || vc.isBeingPresented || vc.isBeingDismissed ||
                         [vc.transitionCoordinator isAnimated]) && settling<3) {
        ++settling;
        logLine(@"settle",duplicate ? @"previous-frame" : @"transition");
        later();
        return;
    }
    if (duplicate) logLine(@"anomaly",@"stale-frame");
    settling=0;
    if (beforeAction) {
        logLine(@"edge",[NSString stringWithFormat:@"%@\t%@",beforeAction,sig]);
        if (![sig isEqual:lastSig]) {
            if (!graph[lastSig]) graph[lastSig] = [NSMutableDictionary dictionary];
            graph[lastSig][beforeAction] = sig;
            retries = 0;
        } else if ([previous isEqual:png] && ![beforeAction isEqual:@"scroll"]) logLine(@"anomaly",@"unchanged-image");
    }
    int depth = lastSig ? [paths[lastSig] intValue]+1 : 0;
    [beforeAction release]; beforeAction=nil;
    [lastSig release]; lastSig=[sig copy];
    [previous release]; previous=[png retain];
    if (!numbers[sig]) {
        int n=(int)numbers.count+1; numbers[sig]=@(n); paths[sig]=@(depth);
        logLine(@"screen",[NSString stringWithFormat:@"%d\tdepth=%d\tlabels=%lu",n,depth,(unsigned long)lines.count]);
        NSString *base=[out stringByAppendingPathComponent:[NSString stringWithFormat:@"screen_%d",n]];
        [[lines componentsJoinedByString:@"\n"] writeToFile:[base stringByAppendingString:@".txt"] atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        if (![png writeToFile:[base stringByAppendingString:@".png"] atomically:YES]) logLine(@"anomaly",@"missing-png");
        if (!lines.count) logLine(@"anomaly",@"no-labels");
        if (blank) logLine(@"anomaly",@"solid-window");
        for (NSString *h in [NSSet setWithArray:hints]) logLine(@"anomaly",h);
        if (depth<maxDepth) {
            for (NSString *a in [actions.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
                if (isBack(a)) continue;
                [queue addObject:@[sig,a,@(depth)]];
            }
            if (scroll && !sensitive) [queue addObject:@[sig,@"scroll",@(depth)]];
        }
    }
    // Prefer closing the email form immediately, even if the underlying
    // welcome view still contributes AX items to the modal hierarchy.
    NSString *action=nil;
    if (!sensitive && queue.count) {
        NSArray *edge=queue.firstObject;
        if ([edge[0] isEqual:sig]) {
            action=[[edge[1] retain] autorelease]; [queue removeObjectAtIndex:0];
            if (![action isEqual:@"scroll"] && !actions[action]) { later(); return; }
        } else action=towards(sig,edge[0],actions);
    }
    if (!action) {
        for (NSString *a in @[@"back",@"close",@"dismiss",@"cancel"]) if (actions[a]) { action=a; break; }
        if (!action && vc.presentingViewController && !vc.isModalInPresentation) action=@"dismiss-sheet";
        if (!action && vc.navigationController.viewControllers.count>1) action=@"pop";
        if (!action && !sensitive && queue.count) {
            for (NSArray *edge in [NSArray arrayWithArray:queue]) if ([edge[0] isEqual:sig]) {
                action=edge[1]; [queue removeObject:edge]; break;
            }
        }
        if (!action && !lines.count && retries++<5) { later(); return; }
        if (!action) return stop(queue.count ? @"unreachable-frontier" : @"exhausted");
    }
    if (++retries>5) return stop(@"recovery-limit");
    id target = actions[action];
    NSString *cls = target ? NSStringFromClass([target class]) : NSStringFromClass(vc.class);
    beforeAction = [action copy];
    step++;
    logLine(@"action",[NSString stringWithFormat:@"%@\t%@",action,cls]);
    if ([action isEqual:@"dismiss-sheet"]) [vc dismissViewControllerAnimated:YES completion:nil];
    else if ([action isEqual:@"pop"]) [vc.navigationController popViewControllerAnimated:YES];
    else if ([action isEqual:@"scroll"] && scroll && !sensitive) {
        CGFloat y = MIN(scroll.contentOffset.y + scroll.bounds.size.height*.8,
                        scroll.contentSize.height - scroll.bounds.size.height + scroll.adjustedContentInset.bottom);
        [scroll setContentOffset:CGPointMake(scroll.contentOffset.x,y) animated:YES];
    } else if ([action isEqual:@"local composer"] && !sensitive && [target isKindOfClass:UITextView.class] &&
               [[target accessibilityIdentifier] isEqual:@"cc-local-composer"] && ![(UITextView *)target isSecureTextEntry]) {
        [(UITextView *)target becomeFirstResponder]; logLine(@"input",@"local-only");
        [(UITextView *)target insertText:@"preview"]; [w endEditing:YES];
    } else if (target && (!sensitive || isBack(action))) {
        BOOL ok = [target accessibilityActivate];
        if (!ok && [target isKindOfClass:UIButton.class]) [(UIButton *)target sendActionsForControlEvents:UIControlEventTouchUpInside];
        else if (!ok) logLine(@"anomaly",@"activation-declined");
    }
    later();
}
__attribute__((constructor)) static void crawl_start(void) {
    if (!getenv("SIMULATOR_DEVICE_NAME") || !getenv("CC_CRAWL") || !atoi(getenv("CC_CRAWL"))) return;
    void *h = dlopen("/usr/lib/libAccessibility.dylib",RTLD_NOW);
    void (*ax)(int) = h ? dlsym(h,"_AXSApplicationAccessibilitySetEnabled") : NULL;
    void (*automation)(int) = h ? dlsym(h,"_AXSSetAutomationEnabled") : NULL;
    if (ax) ax(1);
    if (automation) automation(1);
    double after = getenv("CC_CRAWL_AFTER") ? atof(getenv("CC_CRAWL_AFTER")) : 14;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(MAX(0,MIN(180,after))*NSEC_PER_SEC)),dispatch_get_main_queue(), ^{
        out=[[NSTemporaryDirectory() stringByAppendingPathComponent:@"cc_out"] copy];
        [NSFileManager.defaultManager createDirectoryAtPath:out withIntermediateDirectories:YES attributes:nil error:NULL];
        journal=fopen([out stringByAppendingPathComponent:@"crawl.log"].fileSystemRepresentation,"w");
        if (!journal) return;
        limit=40; maxDepth=5;
        numbers=[NSMutableDictionary new]; paths=[NSMutableDictionary new]; queue=[NSMutableArray new];
        graph=[NSMutableDictionary new];
        double budget=getenv("CC_CRAWL_MAX") ? atof(getenv("CC_CRAWL_MAX")) : 45;
        until=CFAbsoluteTimeGetCurrent()+MAX(2,MIN(180,budget)); later();
    });
}
#endif
