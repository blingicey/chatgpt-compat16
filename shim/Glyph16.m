// iOS 16 CoreUI imports a newer vector glyph in design units. Never change
// font metrics, alignment or UIKit symbol configuration. MRC.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <TargetConditionals.h>
#import "SafetyNet.h"

static CGPathRef (*rawPath)(id, SEL);
static char correctedKey, nameKey;
static __thread BOOL measuring;
static __thread BOOL suppress;
static id property(id obj, NSString *name) {
    if (![obj respondsToSelector:NSSelectorFromString(name)]) return nil;
    @try { return [obj valueForKey:name]; } @catch (id ex) { return nil; }
}

// The apps' symbols with annotated layers. Two of them are not in the common folder.
static BOOL isOurs(NSString *name) {
    return [name hasPrefix:@"OpenAI/Symbols/"] || [name isEqualToString:@"BalloonedSparkle"] || [name isEqualToString:@"UpgradeBlossom"];
}
// Points at the reference size for the hundred design units of a symbol: 17 for a small one, 21.692 for a medium and 28.333
// for a large one. The canvas is at least that high; an outline that leaves the design square enlarges it a little.
static CGFloat designSide(id g) {
    NSValue *canvas=property(g,@"referenceCanvasSize");
    if (![canvas isKindOfClass:NSValue.class] || strcmp(canvas.objCType,@encode(CGSize))) return 0;
    CGSize size=canvas.CGSizeValue;
    if (!(size.width>10 && size.width<50 && size.height>16.9 && size.height<50)) return 0;
    return size.height<20 ? 17 : size.height<25 ? 21.692 : 28.3333;
}

static BOOL candidate(id g) {
    if ([property(g,@"templateVersion") integerValue] != 7) return NO;
    NSString *name = objc_getAssociatedObject(g,&nameKey) ?: property(g,@"name");
    if (![name isKindOfClass:NSString.class] || !isOurs(name)) return NO;
    return fabs([property(g,@"referencePointSize") doubleValue]-17) < .01;
}

// CoreUI's rasterizers use per-layer dictionaries directly. The combined
// CGPath getter alone does not participate in UIImage drawing on iOS 16.
// Copy the containers and the paths, without changing the catalog caches
// shared with other renditions. Keep all layer IDs and rendering modes.
static CGFloat designScale(id glyph) {
    CGFloat scale=[property(glyph,@"scale") doubleValue];
    return scale==2 || scale==3 || scale==1 ? 17./(100*scale) : 0;
}
static BOOL designBounds(CGRect r) {
    if (CGRectIsEmpty(r) || CGRectIsInfinite(r)) return NO;
    CGFloat side=MAX(r.size.width,r.size.height);
    if (!(side>0 && side<150)) return NO;
    // Some light/small marks are narrower than 40 units. Their *position*
    // still lies outside the entire 22-point canvas, around (50,-35).
    return side>40 || (CGRectGetMidX(r)>30 && CGRectGetMidX(r)<70 &&
                       CGRectGetMidY(r)<-15 && CGRectGetMidY(r)>-55);
}

static int layerStats(id node, unsigned depth, CGRect *bounds) {
    if (!node || depth>4) return 0;
    if ([node isKindOfClass:NSDictionary.class]) {
        int count=0;
        for (id key in node) count+=layerStats([node objectForKey:key],depth+1,bounds);
        return count;
    }
    if (object_getClass(node)!=NSClassFromString(@"__NSCFType") ||
        CFGetTypeID((CFTypeRef)node)!=CGPathGetTypeID()) return 0;
    *bounds=CGRectUnion(*bounds,CGPathGetPathBoundingBox((CGPathRef)node));
    return 1;
}

static id scaledLayers(id node, unsigned depth, const CGAffineTransform *t) {
    if (depth>4 || !node) return node;
    if ([node isKindOfClass:NSDictionary.class]) {
        NSMutableDictionary *result=[[node mutableCopy] autorelease];
        for (id key in node) {
            id value=[node objectForKey:key];
            id scaled=scaledLayers(value,depth+1,t);
            if (scaled && value!=scaled) [result setObject:scaled forKey:key];
        }
        return result;
    }
    if (object_getClass(node)!=NSClassFromString(@"__NSCFType") ||
        CFGetTypeID((CFTypeRef)node)!=CGPathGetTypeID()) return node;
    CGPathRef p=CGPathCreateCopyByTransformingPath((CGPathRef)node,t);
    return p ? [(id)p autorelease] : node;
}

typedef id (*GetLayers)(id,SEL);
static GetLayers rawLayers[3];
static char layerKeys[3];
static __thread int readingLayers;
static SEL layerSel(int i) {
    return NSSelectorFromString(i==0 ? @"_referencePathsForTemplateMode" :
                                i==1 ? @"_referencePathsForHierarchicalMode" : @"_referencePathsForMulticolorMode");
}
static id layers(id g, SEL sel, int mode) {
    id original=rawLayers[mode](g,sel);
    if (readingLayers || suppress || !original) return original;
    if (!objc_getAssociatedObject(g,&nameKey) && ![g respondsToSelector:@selector(name)]) return original;
    ++readingLayers;
    @try {
        NSArray *memo=objc_getAssociatedObject(g,&layerKeys[mode]);
        if (memo && memo[0]==original) return memo[1];
        if (!candidate(g) || ![original isKindOfClass:NSDictionary.class]) return original;
        CGRect bbox=CGRectNull;
        if (!layerStats(original,0,&bbox) || CGRectIsEmpty(bbox)) return original;
        if (!designBounds(bbox)) return original;
        // Layer coordinates at reference size are independent of display scale.
        // The glyph's y=0 is its baseline. CoreUI on 16 draws from the upper
        // left of the reference canvas. Keep the same origin across layers.
        CGFloat factor=designSide(g)/100;
        if (!factor) return original;
        // The square is 85.2295 units above the baseline, and the canvas holds it together with the outline.
        CGAffineTransform t=CGAffineTransformMake(factor,0,0,factor,
            MAX(0,-CGRectGetMinX(bbox))*factor,MAX(85.2295,-CGRectGetMinY(bbox))*factor);
        id out=scaledLayers(original,0,&t);
        if (out && out!=original) objc_setAssociatedObject(g,&layerKeys[mode],@[original,out],OBJC_ASSOCIATION_RETAIN);
        return out ?: original;
    } @finally { --readingLayers; }
}
static id templateLayers(id g, SEL s) { return layers(g,s,0); }
static id hierarchyLayers(id g, SEL s) { return layers(g,s,1); }
static id multicolorLayers(id g, SEL s) { return layers(g,s,2); }

static CGPathRef correctedPath(id g, SEL sel) {
    CGPathRef p = rawPath(g,sel);
    if (!p || measuring || suppress) return p;
    if (!objc_getAssociatedObject(g,&nameKey) && ![g respondsToSelector:@selector(name)]) return p;
    measuring = YES;
    @try {
        NSArray *cache = objc_getAssociatedObject(g,&correctedKey);
        if (cache && (CGPathRef)cache[0] == p) return (CGPathRef)cache[1];
        if (!candidate(g)) return p;
        double pt = [property(g,@"pointSize") doubleValue];
        CGRect r = CGPathGetPathBoundingBox(p);
        CGFloat scale=designScale(g), factor=scale*designSide(g)/17;
        if (!factor || !(pt>0)) return p;
        CGFloat unit=scale*100/pt;
        if (!designBounds(CGRectApplyAffineTransform(r,CGAffineTransformMakeScale(unit,unit)))) return p;
        CGAffineTransform t = CGAffineTransformMakeScale(factor,factor);
        CGPathRef fixed = CGPathCreateCopyByTransformingPath(p,&t);
        if (!fixed) return p;
        NSArray *pair = @[(id)p,(id)fixed];
        objc_setAssociatedObject(g,&correctedKey,pair,OBJC_ASSOCIATION_RETAIN);
        CGPathRelease(fixed);
        return (CGPathRef)pair[1];
    } @finally { measuring = NO; }
}

typedef id (*Lookup)(id,SEL,id,double,long,long,long,long,double,id);
static Lookup rawLookup;
static id markedLookup(id obj, SEL selector, NSString *name, double scale, long idiom, long direction,
                       long size, long weight, double pt, id appearance) {
    id glyph = rawLookup(obj,selector,name,scale,idiom,direction,size,weight,pt,appearance);
    if (glyph && [name isKindOfClass:NSString.class] && isOurs(name))
        objc_setAssociatedObject(glyph,&nameKey,name,OBJC_ASSOCIATION_COPY);
    return glyph;
}

// Keep nil for arbitrary names. Callers use availability probes to choose a
// completely different control, and a global placeholder would defeat them.
static NSString *older(NSString *name) {
    static NSDictionary *table;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        table = [@{@"microphone":@"mic", @"microphone.fill":@"mic.fill",
                   @"microphone.slash":@"mic.slash", @"microphone.slash.fill":@"mic.slash.fill",
                   @"microphone.circle":@"mic.circle", @"microphone.circle.fill":@"mic.circle.fill",
                   @"waveform.badge.microphone":@"waveform", @"waveform.badge.mic":@"waveform",
                   @"photo.badge.plus":@"photo", @"photo.on.rectangle.angled":@"photo.on.rectangle",
                   @"person.crop.circle.badge.checkmark":@"person.crop.circle",
                   @"bubble.left.and.text.bubble.right":@"bubble.left.and.bubble.right",
                   @"bubble.left.and.text.bubble.right.fill":@"bubble.left.and.bubble.right.fill",
                   @"text.bubble.badge.clock":@"text.bubble", @"arrow.up.message":@"arrow.up.circle",
                   @"arrow.up.message.fill":@"arrow.up.circle.fill", @"sparkle.magnifyingglass":@"magnifyingglass",
                   @"arrow.uturn.backward.circle.badge.ellipsis":@"arrow.uturn.backward.circle",
                   @"square.and.arrow.up.badge.clock":@"square.and.arrow.up",
                   @"character.bubble":@"text.bubble", @"textformat.size.larger":@"textformat.size",
                   @"rectangle.badge.checkmark":@"checkmark.rectangle",
                   @"apple.intelligence":@"sparkles", @"wand.and.sparkles.inverse":@"wand.and.stars.inverse",
                   @"translate":@"globe", @"document":@"doc", @"document.fill":@"doc.fill",
                   @"receipt":@"doc.plaintext", @"flask":@"testtube.2", @"bubble":@"bubble.left",
                   @"storefront":@"bag", @"airplay.audio":@"airplayaudio",
                   @"arrow.trianglehead.2.clockwise.rotate.90":@"arrow.triangle.2.circlepath",
                   @"arrow.trianglehead.clockwise":@"arrow.clockwise",
                   @"arrow.trianglehead.counterclockwise":@"arrow.counterclockwise"} copy];
    });
    return name ? table[name] : nil;
}
static id (*rawNamed)(id, SEL, id);
static __thread BOOL systemOnly;        // the system's method for a name calls the one with a configuration, which is ours too
// The name to draw instead of one this system does not have, or NULL. For Redirect16.swift.
const char *cc16_symbol_name(const char *name) {
    NSString *given = name ? [NSString stringWithUTF8String:name] : nil, *other = older(given);
    if (!other || !rawNamed) return NULL;
    systemOnly = YES;
    id known = rawNamed(UIImage.class,@selector(systemImageNamed:),given);
    systemOnly = NO;
    return known ? NULL : other.UTF8String;
}
static void installFallback(SEL sel, BOOL configured) {
    Method method = class_getClassMethod(UIImage.class,sel);
    if (!method) return;
    IMP old = method_getImplementation(method);
    if (sel == @selector(systemImageNamed:)) rawNamed = (void *)old;
    if (configured) {
        method_setImplementation(method, imp_implementationWithBlock(^id(id cls, NSString *name,id config) {
            id (*load)(id, SEL, id, id) = (void *)old;
            id value = load(cls,sel,name,config);
            if (value) return value;
            NSString *other = systemOnly ? nil : older(name);
            return other ? load(cls,sel,other,config) : nil;
        }));
    } else {
        method_setImplementation(method, imp_implementationWithBlock(^id(id cls, NSString *name) {
            id (*load)(id, SEL, id) = (void *)old;
            id value = load(cls,sel,name);
            if (value) return value;
            NSString *other = systemOnly ? nil : older(name);
            return other ? load(cls,sel,other) : nil;
        }));
    }
}

static SEL catalogLookup(void) {
    return NSSelectorFromString(@"namedVectorGlyphWithName:scaleFactor:deviceIdiom:layoutDirection:glyphSize:glyphWeight:glyphPointSize:appearanceName:");
}
static void attachGlyphMethods(void) {
    Method method=class_getInstanceMethod(NSClassFromString(@"CUICatalog"),catalogLookup());
    Method path=class_getInstanceMethod(NSClassFromString(@"CUINamedVectorGlyph"),NSSelectorFromString(@"CGPath"));
    if (!rawLookup && method && method_getNumberOfArguments(method)==10) {
        rawLookup=(Lookup)method_getImplementation(method);
        method_setImplementation(method,(IMP)markedLookup);
    }
    GetLayers replacements[]={templateLayers,hierarchyLayers,multicolorLayers};
    for (int i=0;i<3;i++) {
        Method m=class_getInstanceMethod(NSClassFromString(@"CUINamedVectorGlyph"),layerSel(i));
        if (rawLayers[i] || !m || method_getNumberOfArguments(m)!=2 || method_getTypeEncoding(m)[0]!='@') continue;
        rawLayers[i]=(GetLayers)method_getImplementation(m);
        method_setImplementation(m,(IMP)replacements[i]);
    }
    if (!rawPath && path && method_getNumberOfArguments(path)==2) {
        const char *type=method_getTypeEncoding(path);
        // CGPathRef is a pointer to an opaque const struct. Encodings on
        // older CoreUI builds may carry an explicit 'r' qualifier.
        if (type && (type[strspn(type,"rnNoORV")] == '^' || type[0] == '@')) {
            rawPath=(void *)method_getImplementation(path);
            method_setImplementation(path,(IMP)correctedPath);
        }
    }
}

#if TARGET_OS_SIMULATOR
static void metadata(NSMutableString *log, id g) {
    for (Class c=object_getClass(g); c && c != NSObject.class; c=class_getSuperclass(c)) {
        unsigned n=0;
        Ivar *ivars=class_copyIvarList(c,&n);
        for (unsigned i=0;i<n;i++) {
            Ivar iv=ivars[i]; const char *type=ivar_getTypeEncoding(iv);
            [log appendFormat:@"%s.%s %s",class_getName(c),ivar_getName(iv),type];
            if (type[0]=='@') {
                id obj=object_getIvar(g,iv);
                [log appendFormat:@" %s",obj ? class_getName(object_getClass(obj)) : "-"];
            } else if (strchr("dqQfiIB",type[0])) {
                NSString *key=@(ivar_getName(iv));
                id val=property(g,key);
                if ([val isKindOfClass:NSNumber.class]) [log appendFormat:@" %@",val];
            }
            [log appendString:@"\n"];
        }
        free(ivars);
    }
    for (NSString *key in @[@"name",@"renditionName",@"referencePointSize",@"referenceCanvasSize",@"capHeight",
                            @"baselineOffset",@"contentBounds",@"scale",@"_requestedPointSizeRatio",
                            @"fontMatchingScaleFactor",@"alignmentRect",@"knownAvailableVectorSizes"])
        [log appendFormat:@"%@=%@\n",key,property(g,key)];
    for (NSString *sel in @[@"_referencePathsForTemplateMode",@"_referencePathsForHierarchicalMode",
        @"_referencePathsForMulticolorMode",@"CGPath",@"drawInContext:",@"drawInContext:withPaletteColors:",
        @"_drawTemplateLayerNamed:inContext:scaleFactor:targetSize:primaryColor:tertiaryColor:",
        @"_interpolatedPathWithWeight:glyphSize:fromUltralightSmall:regularSmall:blackSmall:",
        @"rasterizeImageUsingScaleFactor:forTargetSize:withColorResolver:",@"_requestedPointSizeRatio"]) {
        Method m = class_getInstanceMethod([g class],NSSelectorFromString(sel));
        if (!m) continue;
        [log appendFormat:@"%@ %s",sel,method_getTypeEncoding(m)];
        if ([sel hasPrefix:@"_reference"] && method_getTypeEncoding(m)[0]=='@') {
            id v=property(g,sel);
            for (int i=0;i<4 && v;i++) {
                [log appendFormat:@" %s",class_getName(object_getClass(v))];
                if ([v isKindOfClass:NSArray.class]) v=[v firstObject];
                else if ([v isKindOfClass:NSDictionary.class]) v=[[v allValues] firstObject];
                else break;
            }
        }
        [log appendString:@"\n"];
    }
}

static NSData *sheet(NSArray *names, NSBundle *bundle, BOOL system, UIImageSymbolConfiguration *color) {
    NSUInteger rows = (names.count+3)/4;
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat defaultFormat]; fmt.scale=2;
    UIGraphicsImageRenderer *r = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(416,rows*68) format:fmt] autorelease];
    return [r PNGDataWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [UIColor.whiteColor setFill]; UIRectFill(CGRectMake(0,0,416,rows*68));
        for (NSUInteger i=0;i<names.count;i++) {
            UIImage *symbol = system ? [UIImage systemImageNamed:names[i]] : [UIImage imageNamed:names[i] inBundle:bundle compatibleWithTraitCollection:nil];
            for (int j=0;j<2;j++) {
                UIImageSymbolConfiguration *config=[UIImageSymbolConfiguration configurationWithPointSize:j ? 34 : 17 weight:UIImageSymbolWeightRegular];
                if (color) config=[config configurationByApplyingConfiguration:color];
                UIImage *img=[symbol imageWithConfiguration:config];
                if (!color) img=[img imageWithTintColor:UIColor.blackColor];
                [img drawAtPoint:CGPointMake(i%4*104+(j?69:20)-img.size.width/2,i/4*68+34-img.size.height/2)];
            }
        }
    }];
}

static NSData *pathSheet(NSArray *names, id catalog, NSMutableString *log) {
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat defaultFormat]; fmt.scale=2;
    CGSize size = CGSizeMake(416,68*((names.count+3)/4));
    UIGraphicsImageRenderer *r = [[[UIGraphicsImageRenderer alloc] initWithSize:size format:fmt] autorelease];
    return [r PNGDataWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [UIColor.whiteColor setFill]; UIRectFill((CGRect){CGPointZero,size});
        CGContextRef cg=ctx.CGContext;
        CGContextSetRGBFillColor(cg,0,0,0,1);
        NSUInteger count=0;
        for (NSUInteger i=0;i<names.count;i++) for (int j=0;j<2;j++) @autoreleasepool {
            double pt=j ? 34 : 17;
            id g=((Lookup)objc_msgSend)(catalog,catalogLookup(),names[i],3,1,0,2,4,pt,nil);
            SEL sel=NSSelectorFromString(@"CGPath");
            if (!g || ![g respondsToSelector:sel]) continue;
            CGPathRef original=rawPath ? rawPath(g,sel) : ((CGPathRef (*)(id,SEL))objc_msgSend)(g,sel);
            if (!original) continue;
            CGRect b=CGPathGetPathBoundingBox(original);
            if (CGRectIsEmpty(b)) continue;
            CGFloat ratio=MAX(b.size.width,b.size.height)/pt;
            CGFloat scale=ratio>4 && ratio<40 ? 17./300 : 1;
            CGContextSaveGState(cg);
            CGContextTranslateCTM(cg,i%4*104+(j?69:20),i/4*68+34);
            CGContextScaleCTM(cg,scale,scale);
            CGContextTranslateCTM(cg,-CGRectGetMidX(b),-CGRectGetMidY(b));
            CGContextAddPath(cg,original); CGContextFillPath(cg);
            CGContextRestoreGState(cg); count++;
        }
        [log appendFormat:@"source-paths=%lu\n",(unsigned long)count];
    }];
}

// The presence of a PNG is insufficient: an uncorrected sheet on iOS 16
// contained only 26 nonempty tiles and the logo occupied a single quadrant.
static void recordInk(NSData *sheetData, NSMutableString *log) {
    CGImageRef image=[UIImage imageWithData:sheetData].CGImage;
    if (!image || CGImageGetWidth(image)!=832 || CGImageGetHeight(image)!=816) return;
    uint8_t *pixels=calloc(832*816,1);
    if (!pixels) return;
    CGColorSpaceRef gray=CGColorSpaceCreateDeviceGray();
    CGContextRef ctx=CGBitmapContextCreate(pixels,832,816,8,832,gray,kCGImageAlphaNone);
    CGColorSpaceRelease(gray);
    if (!ctx) { free(pixels); return; }
    CGContextDrawImage(ctx,CGRectMake(0,0,832,816),image);
    int nonempty=0, centered=0;
    for (int i=0;i<24;i++) for (int j=0;j<2;j++) {
        int x=(i%4)*208+40+98*j,y=(i/4)*136+68,r=28+24*j;
        int x0=99,x1=-99,y0=99,y1=-99,n=0;
        for (int v=-r;v<r;v++) for (int u=-r;u<r;u++) if (pixels[(y+v)*832+x+u]<182) {
            x0=MIN(x0,u);x1=MAX(x1,u);y0=MIN(y0,v);y1=MAX(y1,v);n++;
        }
        if (n>8) nonempty++;
        if (i==0) {
            int diameter=43*(j+1);      // a medium symbol fills 21.7 of its 17 points
            if (x1-x0>=diameter*.8 && y1-y0>=diameter*.8 &&
                x1-x0<=diameter*1.2 && y1-y0<=diameter*1.2 &&
                abs(x0+x1)<=diameter*.3 && abs(y0+y1)<=diameter*.3) centered++;
            [log appendFormat:@"logo-%d ink=%d bbox=%d,%d..%d,%d\n",diameter,n,x0,y0,x1,y1];
        }
    }
    [log appendFormat:@"nonempty=%d/48 logo-centered=%d/2\n",nonempty,centered];
    CGContextRelease(ctx); free(pixels);
}

// Run only by explicit request. A nonempty alpha plane catches missing
// renditions, but does not establish that a partially drawn icon is correct.
static void verifyCatalog(NSArray *names, NSBundle *bundle, NSMutableString *log) {
    uint8_t *pixels = calloc(64*64,4);
    if (!pixels) return;
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGContextRef cg = CGBitmapContextCreate(pixels,64,64,8,256,rgb,
        kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(rgb);
    if (!cg) { free(pixels); return; }
    CFTimeInterval start = CFAbsoluteTimeGetCurrent();
    int symbols=0,total=0,missing=0,empty=0,offcenter=0;
    UIImageSymbolWeight weights[] = {UIImageSymbolWeightLight,UIImageSymbolWeightRegular,UIImageSymbolWeightBold};
    UIImageSymbolScale scales[] = {UIImageSymbolScaleSmall,UIImageSymbolScaleMedium,UIImageSymbolScaleLarge};
    UIImageSymbolConfiguration *configs[9];
    for (int j=0;j<9;j++) configs[j]=[UIImageSymbolConfiguration
        configurationWithPointSize:24 weight:weights[j/3] scale:scales[j%3]];
    CGContextTranslateCTM(cg,0,64); CGContextScaleCTM(cg,1,-1);
    NSArray *indices=@[@112,@117,@299,@440];
    NSMutableArray *spot=[NSMutableArray array];
    for (NSNumber *index in indices) {
        if (names.count<index.unsignedIntegerValue) continue;
        NSString *label=names[index.unsignedIntegerValue-1];
        UIImage *symbol=[UIImage imageNamed:label inBundle:bundle compatibleWithTraitCollection:nil];
        for (int j=0;j<9;j++) {
            UIImage *img=[[symbol imageWithConfiguration:configs[j]] imageWithTintColor:UIColor.blackColor];
            if (img) [spot addObject:img];
        }
    }
    if (spot.count==36) {
        UIGraphicsImageRenderer *tiles=[[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(432,192)] autorelease];
        NSData *data=[tiles PNGDataWithActions:^(UIGraphicsImageRendererContext *ctx){
            [UIColor.whiteColor setFill]; UIRectFill(CGRectMake(0,0,432,192));
            [spot enumerateObjectsUsingBlock:^(UIImage *img, NSUInteger i, BOOL *stop) {
                [img drawAtPoint:CGPointMake(i%9*48+24-img.size.width/2,i/9*48+24-img.size.height/2)];
            }];
        }];
        [data writeToFile:[NSTemporaryDirectory() stringByAppendingPathComponent:@"cc_out/small_marks.png"] atomically:YES];
    }
    UIGraphicsPushContext(cg);
    @try {
        for (NSString *name in names) @autoreleasepool {
            if (![name hasPrefix:@"OpenAI/Symbols/"]) continue;
            ++symbols;
            UIImage *symbol=[UIImage imageNamed:name inBundle:bundle compatibleWithTraitCollection:nil];
            for (int j=0;j<9;j++) {
                ++total;
                UIImage *img=[[symbol imageWithConfiguration:configs[j]] imageWithTintColor:UIColor.blackColor];
                if (!img) { ++missing; continue; }
                CGContextClearRect(cg,CGRectMake(0,0,64,64));
                [img drawAtPoint:CGPointMake(32-img.size.width*.5,32-img.size.height*.5)];
                int minX=64,maxX=-1,minY=64,maxY=-1,n=0;
                for (int i=0;i<4096;i++) if (pixels[i*4+3]>24) {
                    int x=i%64,y=i/64;
                    minX=MIN(minX,x); maxX=MAX(maxX,x);
                    minY=MIN(minY,y); maxY=MAX(maxY,y); ++n;
                }
                if (n<4) ++empty;
                else if (abs(minX+maxX-63)>12 || abs(minY+maxY-63)>12) ++offcenter;
                else continue;
                if (empty+offcenter<50) [log appendFormat:@"inspect index=%d config=%d pixels=%d box=%d,%d..%d,%d\n",symbols,j,n,minX,minY,maxX,maxY];
            }
        }
    } @finally { UIGraphicsPopContext(); CGContextRelease(cg); free(pixels); }
    [log appendFormat:@"catalog names=%d rendered=%d missing=%d empty=%d offcenter=%d time=%.3f\n",
        symbols,total,missing,empty,offcenter,CFAbsoluteTimeGetCurrent()-start];
}

static void glyphTest(void) {
    NSString *dir=[NSTemporaryDirectory() stringByAppendingPathComponent:@"cc_out"];
    [NSFileManager.defaultManager createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    NSString *file = [dir stringByAppendingPathComponent:@"glyph.txt"];
    NSMutableString *log=[NSMutableString string];
    NSBundle *bundle=nil;
    for (NSBundle *b in NSBundle.allFrameworks) if ([b.bundlePath hasSuffix:@"ChatGPT.framework"])
        bundle=[NSBundle bundleWithPath:[b.bundlePath stringByAppendingPathComponent:@"Assets_Assets.bundle"]];
    if (!bundle) bundle=[NSBundle bundleWithPath:[NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"Frameworks/ChatGPT.framework/Assets_Assets.bundle"]];
    attachGlyphMethods();
    Method lm=class_getInstanceMethod(NSClassFromString(@"CUICatalog"),catalogLookup());
    Method pm=class_getInstanceMethod(NSClassFromString(@"CUINamedVectorGlyph"),NSSelectorFromString(@"CGPath"));
    [log appendFormat:@"bundle=%d lookup=%d encoding=%s path=%d encoding=%s\n",bundle!=nil,rawLookup!=NULL,
        lm ? method_getTypeEncoding(lm) : "none",rawPath!=NULL,pm ? method_getTypeEncoding(pm) : "none"];
    [log writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    if (!bundle || !lm || !pm) return;
    NSString *logo=@"OpenAI/Symbols/openai-logo-regular-lg";
    NSString *list=[NSString stringWithContentsOfFile:[NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"cc_glyph_names.txt"] encoding:NSUTF8StringEncoding error:NULL];
    NSMutableArray *names=[NSMutableArray arrayWithObject:logo];
    NSArray *all=[list componentsSeparatedByString:@"\n"];
    for (NSUInteger i=0;i<all.count && names.count<24;i+=MAX((NSUInteger)1,all.count/24))
        if ([all[i] length] && ![all[i] isEqual:logo]) [names addObject:all[i]];
    NSArray *system=@[@"square.and.arrow.up",@"mic.fill",@"person",@"chevron.left"];
    suppress=YES; NSData *before=sheet(system,nil,YES,nil); suppress=NO;
    NSData *after=sheet(system,nil,YES,nil);
    [after writeToFile:[dir stringByAppendingPathComponent:@"systems.png"] atomically:YES];
    [log appendFormat:@"system-render-equal=%d samples=%lu\n",[before isEqual:after],(unsigned long)names.count];
    NSData *contact=sheet(names,bundle,NO,nil);
    [contact writeToFile:[dir stringByAppendingPathComponent:@"glyphs.png"] atomically:YES];
    recordInk(contact,log);
    [log writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    Class cat = NSClassFromString(@"CUICatalog");
    SEL make = NSSelectorFromString(@"initWithName:fromBundle:error:");
    if (![cat instancesRespondToSelector:make]) return;
    id c = ((id (*)(id,SEL,id,id,NSError **))objc_msgSend)([cat alloc],make,@"Assets",bundle,NULL);
    SEL lookup=NSSelectorFromString(@"namedVectorGlyphWithName:scaleFactor:deviceIdiom:layoutDirection:glyphSize:glyphWeight:glyphPointSize:appearanceName:");
    [pathSheet(names,c,log) writeToFile:[dir stringByAppendingPathComponent:@"paths.png"] atomically:YES];
    [log writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    BOOL detailed = NO;
    for (NSString *name in names) for (NSNumber *pt in @[@17,@32,@120]) for (NSNumber *sc in @[@2,@3]) @autoreleasepool {
        long weight=pt.intValue==32 ? 7 : 4;
        id g=((Lookup)objc_msgSend)(c,lookup,name,sc.doubleValue,1,0,2,weight,pt.doubleValue,nil);
        if (!g) { [log appendFormat:@"missing %@\n",name]; continue; }
        SEL sel=NSSelectorFromString(@"CGPath");
        CGPathRef now=((CGPathRef (*)(id,SEL))objc_msgSend)(g,sel);
        suppress=YES;
        CGPathRef original=rawPath ? rawPath(g,sel) : now;
        suppress=NO;
        if (!original || !now) continue;
        [log appendFormat:@"%@ pt=%@ scale=%@ w=%ld candidate=%d before=%@ now=%@\n",name,pt,sc,weight,candidate(g),
            NSStringFromCGRect(CGPathGetPathBoundingBox(original)),NSStringFromCGRect(CGPathGetPathBoundingBox(now))];
        if (!detailed) {
            detailed=YES;
            [log writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:NULL];
            for (int i=0;i<3;i++) if (rawLayers[i]) {
                CGRect before=CGRectNull,after=CGRectNull;
                int count=layerStats(rawLayers[i](g,layerSel(i)),0,&before);
                layerStats(layers(g,layerSel(i),i),0,&after);
                [log appendFormat:@"layer=%d paths=%d before=%@ corrected=%@\n",i,count,NSStringFromCGRect(before),NSStringFromCGRect(after)];
            }
            metadata(log,g);
            for (NSString *k in @[@"_rendition", @"rendition",@"referenceGlyph"]) {
                id obj=property(g,k);
                if (obj && obj!=g && [NSStringFromClass([obj class]) hasPrefix:@"CUI"]) {
                    [log appendFormat:@"object %@\n",k];
                    metadata(log,obj);
                }
            }
            [log writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        }
    }
    if (getenv("CC_GLYPH_FULL") && atoi(getenv("CC_GLYPH_FULL"))) {
        UIColor *dark=UIColor.blackColor;
        NSArray *modes=@[[UIImageSymbolConfiguration configurationWithHierarchicalColor:dark],
                         [UIImageSymbolConfiguration configurationWithPaletteColors:@[dark,UIColor.darkGrayColor]],
                         [UIImageSymbolConfiguration configurationPreferringMulticolor]];
        for (NSUInteger i=0;i<modes.count;i++) @autoreleasepool {
            NSData *data=sheet(names,bundle,NO,modes[i]);
            NSString *name=[NSString stringWithFormat:@"color_%lu.png",(unsigned long)i];
            [data writeToFile:[dir stringByAppendingPathComponent:name] atomically:YES];
            [log appendFormat:@"mode=%lu\n",(unsigned long)i];
            recordInk(data,log);
        }
        [log writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        verifyCatalog(all,bundle,log);
    }
    [c release];
    [log writeToFile:file atomically:YES encoding:NSUTF8StringEncoding error:NULL];
}
#endif

__attribute__((constructor)) static void install_glyphs(void) {
    @autoreleasepool {
        if (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion != 16) return;
        installFallback(@selector(systemImageNamed:),NO);
        installFallback(@selector(systemImageNamed:withConfiguration:),YES);
        installFallback(@selector(systemImageNamed:compatibleWithTraitCollection:),YES);
        attachGlyphMethods();
        if (!rawLookup || !rawPath) dispatch_async(dispatch_get_main_queue(), ^{ attachGlyphMethods(); });
#if TARGET_OS_SIMULATOR
        if (getenv("SIMULATOR_DEVICE_NAME") && getenv("CC_GLYPH") && atoi(getenv("CC_GLYPH"))) {
            double at=getenv("CC_GLYPH_AT") ? atof(getenv("CC_GLYPH_AT")) : 15;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(MAX(.1,MIN(at,300))*NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                @try { glyphTest(); } @catch (NSException *e) { gptc_log("glyph test threw %s",e.name.UTF8String); }
            });
        }
#endif
    }
}
