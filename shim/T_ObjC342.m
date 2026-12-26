// Exercise missing selectors and class bindings without sending a message to a
// missing receiver or entering an unresolved Swift trap in the baseline run.
#import <TargetConditionals.h>
#if TARGET_OS_SIMULATOR
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <dlfcn.h>

static BOOL cc342Has(id object, const char *name) {
    return object && class_getInstanceMethod(object_getClass(object), sel_registerName(name));
}

void cc_selftest_objc342(void) {
    if (!getenv("SIMULATOR_DEVICE_NAME")) return;
    NSMutableString *out = [NSMutableString string];
    __block int pass = 0, fail = 0;
    void (^check)(NSString *, BOOL) = ^(NSString *name, BOOL ok) {
        if (ok) pass++; else fail++;
        [out appendFormat:ok ? @"PASS %@ true\n" : @"FAIL %@ expected=true got=false\n", name];
    };
    @try {
        UIButton *view = [UIButton buttonWithType:UIButtonTypeSystem];
        CGRect rect = CGRectMake(3, 5, 37, 42);
        BOOL frame = cc342Has(view, "setAccessibilityFrameBlock:") && cc342Has(view, "accessibilityFrameBlock");
        check(@"ax.frameMethods", frame);
        if (frame) {
            void (*set)(id, SEL, id) = (void *)objc_msgSend;
            id (*get)(id, SEL) = (void *)objc_msgSend;
            SEL setFrame = sel_registerName("setAccessibilityFrameBlock:");
            SEL getFrame = sel_registerName("accessibilityFrameBlock");
            @autoreleasepool { set(view, setFrame, ^CGRect { return rect; }); }
            CGRect (^stored)(void) = get(view, getFrame);
            check(@"ax.frame", stored && CGRectEqualToRect(stored(), rect)
                  && CGRectEqualToRect(view.accessibilityFrame, rect));
            set(view, setFrame, nil);
            check(@"ax.frameClear", !get(view, getFrame));
        }
        UIAccessibilityElement *element = [[[UIAccessibilityElement alloc] initWithAccessibilityContainer:view] autorelease];
        BOOL headers = cc342Has(element, "setAccessibilityHeaderElementsBlock:") &&
                       cc342Has(element, "accessibilityHeaderElementsBlock");
        check(@"ax.headerMethods", headers);
        if (headers) {
            void (*set)(id, SEL, id) = (void *)objc_msgSend;
            id (*get)(id, SEL) = (void *)objc_msgSend;
            SEL setHeaders = sel_registerName("setAccessibilityHeaderElementsBlock:");
            SEL getHeaders = sel_registerName("accessibilityHeaderElementsBlock");
            @autoreleasepool { set(element, setHeaders, ^NSArray *{ return @[view]; }); }
            NSArray *(^stored)(void) = get(element, getHeaders);
            check(@"ax.headers", stored && stored().firstObject == view);
            set(element, setHeaders, nil);
            check(@"ax.headersClear", !get(element, getHeaders));
        }
        check(@"video.nativePlayerReady", cc342Has([AVPlayerLayer playerLayerWithPlayer:nil], "isReadyForDisplay"));

        BOOL all = YES;
        for (NSString *name in @[@"PKToolPickerItem", @"PKToolPickerInkingItem", @"PKToolPickerEraserItem",
                                @"PKToolPickerLassoItem"]) {
            Class cls = objc_getClass(name.UTF8String);
            void *binding = dlsym(RTLD_DEFAULT, [@"OBJC_CLASS_$_" stringByAppendingString:name].UTF8String);
            BOOL found = cls && cls == (Class)binding;
            check(name, found);
            all &= found;
        }
        Class pickerClass = objc_getClass("PKToolPicker");
        SEL init = sel_registerName("initWithToolItems:");
        BOOL picker = pickerClass && class_getInstanceMethod(pickerClass, init);
        check(@"picker.init", picker);
        if (all && picker) {
            id lasso = [[[objc_getClass("PKToolPickerLassoItem") alloc] init] autorelease];
            check(@"picker.lasso", [lasso isKindOfClass:objc_getClass("PKToolPickerItem")] &&
                  [[lasso valueForKey:@"lassoTool"] isKindOfClass:objc_getClass("PKLassoTool")]);
            id (*call)(id, SEL, id) = (void *)objc_msgSend;
            id p = [call([pickerClass alloc], init, @[lasso]) autorelease];
            check(@"picker.tool", [p isKindOfClass:pickerClass] &&
                  [[p valueForKey:@"selectedTool"] isKindOfClass:objc_getClass("PKLassoTool")]);
            BOOL accessory = cc342Has(p, "setAccessoryItem:") && cc342Has(p, "accessoryItem");
            check(@"picker.accessoryMethods", accessory);
            if (accessory) {
                UIBarButtonItem *item = [[[UIBarButtonItem alloc] init] autorelease];
                [p setValue:item forKey:@"accessoryItem"];
                check(@"picker.accessory", [p valueForKey:@"accessoryItem"] == item);
                [p setValue:nil forKey:@"accessoryItem"];
                check(@"picker.accessoryClear", ![p valueForKey:@"accessoryItem"]);
            }
        }
        int (*swiftProbe)(void) = (void *)dlsym(RTLD_DEFAULT, "cc_selftest_pencil342_probe");
        int mask = (all && swiftProbe) ? swiftProbe() : 0;
        check(@"picker.swiftInking", (mask & 1) != 0);
        check(@"picker.swiftEraser", (mask & 2) != 0);
    } @catch (NSException *e) {
        check([@"exception." stringByAppendingString:e.name], NO);
    }
    [out appendFormat:@"DONE objc342 pass=%d fail=%d\n", pass, fail];
    fprintf(stderr, "%s", out.UTF8String);
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"cc_out"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    [out writeToFile:[dir stringByAppendingPathComponent:@"selftest_objc342.txt"]
          atomically:YES encoding:NSUTF8StringEncoding error:NULL];
}
#endif
