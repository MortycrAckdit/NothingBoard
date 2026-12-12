#import <UIKit/UIKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreText/CoreText.h>
#import <objc/runtime.h>
#import <math.h>

@interface SBApplicationInfo : NSObject
- (NSArray<NSString *> *)tags;
@end

@interface SBApplication : NSObject
- (NSString *)bundleIdentifier;
- (NSString *)displayName;
- (SBApplicationInfo *)info;
@end

@interface SBApplicationController : NSObject
+ (instancetype)sharedInstance;
- (NSArray<SBApplication *> *)allApplications;
@end

@interface SpringBoard : UIApplication
- (BOOL)launchApplicationWithIdentifier:(NSString *)identifier suspended:(BOOL)suspended;
@end

@interface SBRootFolderView : UIView
- (void)nb_openNothingDrawer;
@end

static NSCache *gNBIconCache = nil;
static NSString *gNBDotFontName = nil;
static NSString * const kNBModePrefKey = @"com.maliy.nothingboard.classicMode";

static NSCache *NBIconCache(void) {
    if (!gNBIconCache) gNBIconCache = [[NSCache alloc] init];
    return gNBIconCache;
}

static UIFont *NBDotFont(CGFloat size) {
    if (!gNBDotFontName) {
        NSArray *paths = @[
            @"/var/jb/Library/Application Support/NothingBoard/dotmatrix.ttf",
            @"/Library/Application Support/NothingBoard/dotmatrix.ttf"
        ];
        for (NSString *path in paths) {
            NSData *data = [NSData dataWithContentsOfFile:path];
            if (!data) continue;
            CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)data);
            CGFontRef font = CGFontCreateWithDataProvider(provider);
            if (font) {
                CTFontManagerRegisterGraphicsFont(font, NULL);
                gNBDotFontName = (__bridge_transfer NSString *)CGFontCopyPostScriptName(font);
                CGFontRelease(font);
            }
            if (provider) CGDataProviderRelease(provider);
            if (gNBDotFontName.length > 0) break;
        }
        if (!gNBDotFontName) gNBDotFontName = @"";
    }
    if (gNBDotFontName.length > 0) {
        UIFont *f = [UIFont fontWithName:gNBDotFontName size:size];
        if (f) return f;
    }
    return [UIFont monospacedSystemFontOfSize:size weight:UIFontWeightMedium];
}

static UIImage *NBStockIcon(NSString *bundleID) {
    SEL sel = NSSelectorFromString(@"_applicationIconImageForBundleIdentifier:format:scale:");
    if (![UIImage respondsToSelector:sel]) return nil;
    NSMethodSignature *sig = [UIImage methodSignatureForSelector:sel];
    NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
    [inv setSelector:sel];
    [inv setTarget:[UIImage class]];
    int format = 2;
    CGFloat scale = [UIScreen mainScreen].scale;
    [inv setArgument:&bundleID atIndex:2];
    [inv setArgument:&format atIndex:3];
    [inv setArgument:&scale atIndex:4];
    [inv invoke];
    __unsafe_unretained UIImage *raw = nil;
    [inv getReturnValue:&raw];
    return raw;
}

static UIImage *NBLoadPackIcon(NSString *folder, NSString *bundleID, NSString *displayName) {
    NSString *lowerName = [[displayName lowercaseString] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *cleanName = [lowerName stringByReplacingOccurrencesOfString:@" " withString:@""];
    NSArray *bases = @[
        @"/var/jb/Library/Application Support/NothingBoard",
        @"/Library/Application Support/NothingBoard"
    ];
    NSArray *candidates = @[
        [NSString stringWithFormat:@"%@.png", bundleID],
        [NSString stringWithFormat:@"%@.png", lowerName],
        [NSString stringWithFormat:@"%@.png", cleanName]
    ];
    for (NSString *base in bases) {
        for (NSString *file in candidates) {
            NSString *fullPath = [[base stringByAppendingPathComponent:folder] stringByAppendingPathComponent:file];
            UIImage *img = [UIImage imageWithContentsOfFile:fullPath];
            if (img) return img;
        }
    }
    return nil;
}

static UIImage *NBApplyIOS6Gloss(UIImage *src) {
    if (!src) return nil;
    CGFloat scale = [UIScreen mainScreen].scale;
    CGSize size = CGSizeMake(62, 62);
    UIGraphicsBeginImageContextWithOptions(size, NO, scale);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGRect rect = CGRectMake(0, 0, size.width, size.height);

    // Clip to classic iOS 6 rounded square
    UIBezierPath *clipPath = [UIBezierPath bezierPathWithRoundedRect:rect cornerRadius:13.5];
    [clipPath addClip];

    // Draw base icon
    [src drawInRect:rect];

    // Subtle bottom inner shadow for skeuomorphic depth
    CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
    CGFloat shadowColors[] = {
        0.0, 0.0, 0.0, 0.0,
        0.0, 0.0, 0.0, 0.24
    };
    CGFloat shadowLocs[] = { 0.72, 1.0 };
    CGGradientRef shadowGrad = CGGradientCreateWithColorComponents(rgb, shadowColors, shadowLocs, 2);
    CGContextDrawLinearGradient(ctx, shadowGrad, CGPointMake(0, 0), CGPointMake(0, size.height), 0);
    CGGradientRelease(shadowGrad);

    // Classic iOS 6 curved top glass shine (elliptical arc across upper half)
    CGContextSaveGState(ctx);
    CGMutablePathRef glossPath = CGPathCreateMutable();
    CGPathMoveToPoint(glossPath, NULL, 0, 0);
    CGPathAddLineToPoint(glossPath, NULL, size.width, 0);
    CGPathAddLineToPoint(glossPath, NULL, size.width, size.height * 0.44);
    CGPathAddQuadCurveToPoint(glossPath, NULL, size.width * 0.5, size.height * 0.58, 0, size.height * 0.44);
    CGPathCloseSubpath(glossPath);
    CGContextAddPath(ctx, glossPath);
    CGContextClip(ctx);

    CGFloat glossColors[] = {
        1.0, 1.0, 1.0, 0.52,
        1.0, 1.0, 1.0, 0.14
    };
    CGFloat glossLocs[] = { 0.0, 1.0 };
    CGGradientRef glossGrad = CGGradientCreateWithColorComponents(rgb, glossColors, glossLocs, 2);
    CGContextDrawLinearGradient(ctx, glossGrad, CGPointMake(0, 0), CGPointMake(0, size.height * 0.54), 0);
    CGGradientRelease(glossGrad);
    CGPathRelease(glossPath);
    CGContextRestoreGState(ctx);

    // Crisp 1px top inner highlight bevel
    UIBezierPath *bevel = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(rect, 0.5, 0.5) cornerRadius:13.0];
    [[UIColor colorWithWhite:1.0 alpha:0.28] setStroke];
    bevel.lineWidth = 1.0;
    [bevel stroke];

    CGColorSpaceRelease(rgb);
    UIImage *outImg = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return outImg ?: src;
}

static UIImage *NBClassicIcon(NSString *bundleID, NSString *displayName) {
    NSString *key = [NSString stringWithFormat:@"classic_%@", bundleID];
    UIImage *cached = [NBIconCache() objectForKey:key];
    if (cached) return cached;

    UIImage *img = NBLoadPackIcon(@"icons_ios6", bundleID, displayName);
    if (!img) {
        UIImage *stock = NBStockIcon(bundleID);
        img = NBApplyIOS6Gloss(stock);
    }
    if (img) [NBIconCache() setObject:img forKey:key];
    return img;
}

static UIImage *NBNothingBlackGlyph(NSString *bundleID, NSString *displayName) {
    NSString *key = [NSString stringWithFormat:@"nothing_black_%@", bundleID];
    UIImage *cached = [NBIconCache() objectForKey:key];
    if (cached) return cached;

    UIImage *packImg = NBLoadPackIcon(@"icons_nothing", bundleID, displayName);
    if (packImg) {
        [NBIconCache() setObject:packImg forKey:key];
        return packImg;
    }

    UIImage *raw = NBStockIcon(bundleID);
    if (!raw || !raw.CGImage) return nil;

    const size_t dim = 64;
    CGFloat scale = [UIScreen mainScreen].scale;
    uint8_t *srcRGBA = (uint8_t *)calloc(dim * dim * 4, 1);
    uint8_t *outRGBA = (uint8_t *)calloc(dim * dim * 4, 1);
    if (!srcRGBA || !outRGBA) {
        free(srcRGBA);
        free(outRGBA);
        return nil;
    }

    CGColorSpaceRef rgbSpace = CGColorSpaceCreateDeviceRGB();
    CGContextRef sctx = CGBitmapContextCreate(srcRGBA, dim, dim, 8, dim * 4, rgbSpace, (CGBitmapInfo)(kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big));
    if (sctx) {
        CGContextSetInterpolationQuality(sctx, kCGInterpolationHigh);
        CGContextDrawImage(sctx, CGRectMake(0, 0, dim, dim), raw.CGImage);
        CGContextRelease(sctx);
    }

    // Sample 8 edge points to estimate the icon's background color
    int pts[8][2] = {
        {6, 6}, {dim - 7, 6}, {6, dim - 7}, {dim - 7, dim - 7},
        {dim / 2, 5}, {dim / 2, dim - 6}, {5, dim / 2}, {dim - 6, dim / 2}
    };
    int bgR = 0, bgG = 0, bgB = 0;
    for (int k = 0; k < 8; k++) {
        size_t p = (pts[k][1] * dim + pts[k][0]) * 4;
        bgR += srcRGBA[p + 0];
        bgG += srcRGBA[p + 1];
        bgB += srcRGBA[p + 2];
    }
    bgR /= 8; bgG /= 8; bgB /= 8;

    // Measure color distance from background to extract clean white foreground stencil
    for (size_t i = 0; i < dim * dim; i++) {
        size_t idx = i * 4;
        int r = srcRGBA[idx + 0];
        int g = srcRGBA[idx + 1];
        int b = srcRGBA[idx + 2];
        int a = srcRGBA[idx + 3];
        if (a < 20) continue;

        int dr = r - bgR;
        int dg = g - bgG;
        int db = b - bgB;
        int dist = (int)sqrtf((float)(dr * dr + dg * dg + db * db));

        int alpha = 0;
        if (dist > 78) {
            alpha = 248;
        } else if (dist > 34) {
            alpha = ((dist - 34) * 248) / 44;
        }
        uint8_t tone = (uint8_t)((245 * alpha) / 255);
        outRGBA[idx + 0] = tone;
        outRGBA[idx + 1] = tone;
        outRGBA[idx + 2] = tone;
        outRGBA[idx + 3] = (uint8_t)alpha;
    }

    UIImage *finalGlyph = nil;
    CGContextRef rctx = CGBitmapContextCreate(outRGBA, dim, dim, 8, dim * 4, rgbSpace, (CGBitmapInfo)(kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big));
    if (rctx) {
        CGImageRef cg = CGBitmapContextCreateImage(rctx);
        if (cg) {
            finalGlyph = [UIImage imageWithCGImage:cg scale:scale orientation:UIImageOrientationUp];
            CGImageRelease(cg);
        }
        CGContextRelease(rctx);
    }
    CGColorSpaceRelease(rgbSpace);
    free(srcRGBA);
    free(outRGBA);

    if (finalGlyph) [NBIconCache() setObject:finalGlyph forKey:key];
    return finalGlyph;
}

@interface NothingAppCell : UICollectionViewCell
@property (nonatomic, strong) UIView *iconPlate;
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabel;
- (void)applyClassicMode:(BOOL)isClassic;
@end

@implementation NothingAppCell
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.iconPlate = [[UIView alloc] initWithFrame:CGRectMake((frame.size.width - 62) / 2.0, 2, 62, 62)];
        self.iconPlate.layer.masksToBounds = YES;
        [self.contentView addSubview:self.iconPlate];

        self.iconView = [[UIImageView alloc] initWithFrame:self.iconPlate.bounds];
        self.iconView.contentMode = UIViewContentModeScaleAspectFit;
        [self.iconPlate addSubview:self.iconView];

        self.titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(2, 68, frame.size.width - 4, 26)];
        self.titleLabel.textColor = [UIColor colorWithWhite:0.94 alpha:1.0];
        self.titleLabel.textAlignment = NSTextAlignmentCenter;
        self.titleLabel.numberOfLines = 2;
        [self.contentView addSubview:self.titleLabel];
    }
    return self;
}

- (void)applyClassicMode:(BOOL)isClassic {
    if (isClassic) {
        self.iconPlate.backgroundColor = [UIColor clearColor];
        self.iconPlate.layer.cornerRadius = 13.5;
        self.iconPlate.layer.borderWidth = 0.0;
        self.iconView.frame = self.iconPlate.bounds;
        self.iconView.contentMode = UIViewContentModeScaleAspectFill;
        self.titleLabel.font = [UIFont boldSystemFontOfSize:10.5];
    } else {
        self.iconPlate.backgroundColor = [UIColor colorWithRed:0.105 green:0.105 blue:0.115 alpha:1.0];
        self.iconPlate.layer.cornerRadius = 31.0;
        self.iconPlate.layer.borderWidth = 0.6;
        self.iconPlate.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.08].CGColor;
        self.iconView.frame = CGRectInset(self.iconPlate.bounds, 14, 14);
        self.iconView.contentMode = UIViewContentModeScaleAspectFit;
        self.titleLabel.font = [UIFont monospacedSystemFontOfSize:10 weight:UIFontWeightMedium];
    }
}
@end

@interface NothingDrawerController : UIViewController <UICollectionViewDelegate, UICollectionViewDataSource, UISearchBarDelegate>
@property (nonatomic, strong) UILabel *headerLabel;
@property (nonatomic, strong) UIButton *modeButton;
@property (nonatomic, strong) UICollectionView *collectionView;
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, strong) NSArray<SBApplication *> *allApps;
@property (nonatomic, strong) NSArray<SBApplication *> *filteredApps;
@property (nonatomic, assign) BOOL isClassicMode;
@end

@implementation NothingDrawerController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor clearColor];
    self.isClassicMode = [[NSUserDefaults standardUserDefaults] boolForKey:kNBModePrefKey];

    CGFloat w = self.view.bounds.size.width;
    CGFloat h = self.view.bounds.size.height;

    UIVisualEffectView *bgBlur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
    bgBlur.frame = self.view.bounds;
    bgBlur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:bgBlur];

    UIView *bgDim = [[UIView alloc] initWithFrame:self.view.bounds];
    bgDim.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.65];
    bgDim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:bgDim];

    UIView *grabber = [[UIView alloc] initWithFrame:CGRectMake((w - 38) / 2.0, 50, 38, 4)];
    grabber.backgroundColor = [UIColor colorWithWhite:0.5 alpha:0.8];
    grabber.layer.cornerRadius = 2;
    [self.view addSubview:grabber];

    self.headerLabel = [[UILabel alloc] initWithFrame:CGRectMake(20, 62, w - 138, 32)];
    self.headerLabel.text = self.isClassicMode ? @"CLASSIC // iOS 6" : @"NOTHING // APPS";
    self.headerLabel.textColor = [UIColor whiteColor];
    self.headerLabel.font = NBDotFont(20);
    self.headerLabel.textAlignment = NSTextAlignmentLeft;
    [self.view addSubview:self.headerLabel];

    self.modeButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.modeButton.frame = CGRectMake(w - 110, 65, 90, 26);
    self.modeButton.layer.cornerRadius = 13;
    self.modeButton.layer.borderWidth = 0.85;
    self.modeButton.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.24].CGColor;
    self.modeButton.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.08];
    self.modeButton.titleLabel.font = [UIFont monospacedSystemFontOfSize:10 weight:UIFontWeightSemibold];
    [self.modeButton setTitle:self.isClassicMode ? @"CLASSIC" : @"NOTHING" forState:UIControlStateNormal];
    [self.modeButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [self.modeButton addTarget:self action:@selector(toggleStyleMode) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.modeButton];

    UICollectionViewFlowLayout *layout = [[UICollectionViewFlowLayout alloc] init];
    CGFloat pad = 16.0, gap = 10.0;
    CGFloat itemW = floor((w - (pad * 2) - (gap * 3)) / 4.0);
    layout.itemSize = CGSizeMake(itemW, 98);
    layout.minimumInteritemSpacing = gap;
    layout.minimumLineSpacing = 14;
    layout.sectionInset = UIEdgeInsetsMake(10, pad, 24, pad);

    CGFloat searchH = 52, bottomInset = 34;
    self.collectionView = [[UICollectionView alloc] initWithFrame:CGRectMake(0, 102, w, h - 102 - searchH - bottomInset - 8) collectionViewLayout:layout];
    self.collectionView.backgroundColor = [UIColor clearColor];
    self.collectionView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.collectionView.delegate = self;
    self.collectionView.dataSource = self;
    [self.collectionView registerClass:[NothingAppCell class] forCellWithReuseIdentifier:@"NothingAppCell"];
    [self.view addSubview:self.collectionView];

    self.searchBar = [[UISearchBar alloc] initWithFrame:CGRectMake(16, h - searchH - bottomInset, w - 32, searchH)];
    self.searchBar.searchBarStyle = UISearchBarStyleMinimal;
    self.searchBar.placeholder = @"SEARCH APPS...";
    self.searchBar.delegate = self;
    self.searchBar.barStyle = UIBarStyleBlack;
    [self.view addSubview:self.searchBar];

    UISwipeGestureRecognizer *swipeDown = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(closeDrawer)];
    swipeDown.direction = UISwipeGestureRecognizerDirectionDown;
    [self.view addGestureRecognizer:swipeDown];

    [self reloadAppList];
}

- (void)toggleStyleMode {
    self.isClassicMode = !self.isClassicMode;
    [[NSUserDefaults standardUserDefaults] setBool:self.isClassicMode forKey:kNBModePrefKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
    [self.modeButton setTitle:self.isClassicMode ? @"CLASSIC" : @"NOTHING" forState:UIControlStateNormal];
    self.headerLabel.text = self.isClassicMode ? @"CLASSIC // iOS 6" : @"NOTHING // APPS";
    [self.collectionView reloadData];
}

- (void)reloadAppList {
    SBApplicationController *controller = [objc_getClass("SBApplicationController") sharedInstance];
    NSArray<SBApplication *> *apps = [controller allApplications] ?: @[];
    NSSet *internalSkip = [NSSet setWithArray:@[
        @"com.apple.webapp", @"com.apple.WebSheet", @"com.apple.Diagnostics",
        @"com.apple.FieldTest", @"com.apple.iosdiagnostics", @"com.apple.DemoApp",
        @"com.apple.purplebuddy", @"com.apple.PreBoard", @"com.apple.CheckerBoard"
    ]];

    NSMutableArray<SBApplication *> *visible = [NSMutableArray array];
    for (SBApplication *app in apps) {
        NSString *bid = [app bundleIdentifier];
        NSString *name = [app displayName];
        if (bid.length == 0 || name.length == 0) continue;
        if ([internalSkip containsObject:bid]) continue;
        if ([bid hasPrefix:@"com.apple.springboard"] || [bid containsString:@"UIService"] || [bid containsString:@"ViewService"]) continue;

        SBApplicationInfo *info = [app respondsToSelector:@selector(info)] ? [app info] : nil;
        NSArray<NSString *> *tags = [info respondsToSelector:@selector(tags)] ? [info tags] : nil;
        if ([tags containsObject:@"hidden"] || [tags containsObject:@"SBNonDefaultSystemAppTag"]) continue;

        [visible addObject:app];
    }

    [visible sortUsingComparator:^NSComparisonResult(SBApplication *a, SBApplication *b) {
        return [[a displayName] localizedCaseInsensitiveCompare:[b displayName]];
    }];

    self.allApps = visible;
    self.filteredApps = visible;
    [self.collectionView reloadData];
}

- (void)closeDrawer {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    if (searchText.length == 0) {
        self.filteredApps = self.allApps;
    } else {
        NSPredicate *pred = [NSPredicate predicateWithBlock:^BOOL(SBApplication *app, NSDictionary *bindings) {
            return [[app displayName] rangeOfString:searchText options:NSCaseInsensitiveSearch].location != NSNotFound;
        }];
        self.filteredApps = [self.allApps filteredArrayUsingPredicate:pred];
    }
    [self.collectionView reloadData];
}

- (NSInteger)collectionView:(UICollectionView *)cv numberOfItemsInSection:(NSInteger)s {
    return self.filteredApps.count;
}

- (__kindof UICollectionViewCell *)collectionView:(UICollectionView *)cv cellForItemAtIndexPath:(NSIndexPath *)ip {
    NothingAppCell *cell = [cv dequeueReusableCellWithReuseIdentifier:@"NothingAppCell" forIndexPath:ip];
    SBApplication *app = self.filteredApps[ip.item];
    NSString *bid = [app bundleIdentifier];
    NSString *name = [app displayName];
    [cell applyClassicMode:self.isClassicMode];
    cell.titleLabel.text = self.isClassicMode ? name : [name uppercaseString];
    cell.iconView.image = self.isClassicMode ? NBClassicIcon(bid, name) : NBNothingBlackGlyph(bid, name);
    return cell;
}

- (void)collectionView:(UICollectionView *)cv didSelectItemAtIndexPath:(NSIndexPath *)ip {
    SBApplication *app = self.filteredApps[ip.item];
    NSString *bundleID = [app bundleIdentifier];
    [self dismissViewControllerAnimated:YES completion:^{
        [(SpringBoard *)[UIApplication sharedApplication] launchApplicationWithIdentifier:bundleID suspended:NO];
    }];
}

@end

%hook SBRootFolderView

- (void)didMoveToWindow {
    %orig;
    if (self.window && !objc_getAssociatedObject(self, @selector(didMoveToWindow))) {
        objc_setAssociatedObject(self, @selector(didMoveToWindow), @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        UISwipeGestureRecognizer *swipeUp = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(nb_openNothingDrawer)];
        swipeUp.direction = UISwipeGestureRecognizerDirectionUp;
        [self addGestureRecognizer:swipeUp];
    }
}

%new
- (void)nb_openNothingDrawer {
    UIViewController *rootVC = self.window.rootViewController;
    while (rootVC.presentedViewController) {
        rootVC = rootVC.presentedViewController;
    }
    NothingDrawerController *drawer = [[NothingDrawerController alloc] init];
    drawer.modalPresentationStyle = UIModalPresentationOverFullScreen;
    drawer.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    [rootVC presentViewController:drawer animated:YES completion:nil];
}

%end