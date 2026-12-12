#import <UIKit/UIKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreText/CoreText.h>
#import <objc/runtime.h>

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

static UIImage *NBTranslucentGlyph(NSString *bundleID, BOOL isDark) {
    NSString *cacheKey = [NSString stringWithFormat:@"%@_%d", bundleID, isDark ? 1 : 0];
    UIImage *cached = [NBIconCache() objectForKey:cacheKey];
    if (cached) return cached;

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
    if (!raw || !raw.CGImage) return nil;

    const size_t dim = 64;
    uint8_t *gray = (uint8_t *)calloc(dim * dim, 1);
    uint8_t *rgba = (uint8_t *)calloc(dim * dim * 4, 1);
    if (!gray || !rgba) {
        free(gray);
        free(rgba);
        return nil;
    }

    CGColorSpaceRef graySpace = CGColorSpaceCreateDeviceGray();
    CGContextRef gctx = CGBitmapContextCreate(gray, dim, dim, 8, dim, graySpace, (CGBitmapInfo)kCGImageAlphaNone);
    if (gctx) {
        CGContextSetInterpolationQuality(gctx, kCGInterpolationHigh);
        CGContextDrawImage(gctx, CGRectMake(0, 0, dim, dim), raw.CGImage);
        CGContextRelease(gctx);
    }
    CGColorSpaceRelease(graySpace);

    int bgSum = (int)gray[6 * dim + 6]
              + (int)gray[6 * dim + (dim - 7)]
              + (int)gray[(dim - 7) * dim + 6]
              + (int)gray[(dim - 7) * dim + (dim - 7)];
    int bgAvg = bgSum / 4;

    long total = 0;
    for (size_t i = 0; i < dim * dim; i++) total += gray[i];
    int mean = (int)(total / (dim * dim));

    BOOL invert = (bgAvg < 165 && bgAvg <= mean + 8);
    int glyphTone = isDark ? 245 : 24;

    for (size_t i = 0; i < dim * dim; i++) {
        int v = invert ? (255 - gray[i]) : gray[i];
        int alpha = 0;
        if (v < 95) {
            alpha = 242;
        } else if (v < 175) {
            alpha = ((175 - v) * 242) / 80;
        }
        uint8_t premul = (uint8_t)((glyphTone * alpha) / 255);
        size_t idx = i * 4;
        rgba[idx + 0] = premul;
        rgba[idx + 1] = premul;
        rgba[idx + 2] = premul;
        rgba[idx + 3] = (uint8_t)alpha;
    }

    UIImage *finalGlyph = nil;
    CGColorSpaceRef rgbSpace = CGColorSpaceCreateDeviceRGB();
    CGContextRef rctx = CGBitmapContextCreate(rgba, dim, dim, 8, dim * 4, rgbSpace, (CGBitmapInfo)(kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big));
    if (rctx) {
        CGImageRef cg = CGBitmapContextCreateImage(rctx);
        if (cg) {
            finalGlyph = [UIImage imageWithCGImage:cg scale:scale orientation:UIImageOrientationUp];
            CGImageRelease(cg);
        }
        CGContextRelease(rctx);
    }
    CGColorSpaceRelease(rgbSpace);
    free(gray);
    free(rgba);

    if (finalGlyph) [NBIconCache() setObject:finalGlyph forKey:cacheKey];
    return finalGlyph;
}

@interface NothingAppCell : UICollectionViewCell
@property (nonatomic, strong) UIVisualEffectView *glassPlate;
@property (nonatomic, strong) UIView *tintLayer;
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabel;
- (void)applyGlassDark:(BOOL)isDark;
@end

@implementation NothingAppCell
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        CGRect plateFrame = CGRectMake((frame.size.width - 62) / 2.0, 2, 62, 62);
        self.glassPlate = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
        self.glassPlate.frame = plateFrame;
        self.glassPlate.layer.cornerRadius = 31;
        self.glassPlate.layer.masksToBounds = YES;
        self.glassPlate.layer.borderWidth = 0.85;
        [self.contentView addSubview:self.glassPlate];

        self.tintLayer = [[UIView alloc] initWithFrame:self.glassPlate.bounds];
        self.tintLayer.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self.glassPlate.contentView addSubview:self.tintLayer];

        self.iconView = [[UIImageView alloc] initWithFrame:CGRectInset(self.glassPlate.bounds, 14, 14)];
        self.iconView.contentMode = UIViewContentModeScaleAspectFit;
        [self.glassPlate.contentView addSubview:self.iconView];

        self.titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(2, 68, frame.size.width - 4, 26)];
        self.titleLabel.font = [UIFont monospacedSystemFontOfSize:10 weight:UIFontWeightMedium];
        self.titleLabel.textAlignment = NSTextAlignmentCenter;
        self.titleLabel.numberOfLines = 2;
        [self.contentView addSubview:self.titleLabel];
    }
    return self;
}

- (void)applyGlassDark:(BOOL)isDark {
    self.glassPlate.effect = [UIBlurEffect effectWithStyle:isDark ? UIBlurEffectStyleSystemUltraThinMaterialDark : UIBlurEffectStyleSystemUltraThinMaterialLight];
    self.tintLayer.backgroundColor = isDark
        ? [UIColor colorWithRed:0.04 green:0.04 blue:0.05 alpha:0.38]
        : [UIColor colorWithWhite:0.95 alpha:0.42];
    self.glassPlate.layer.borderColor = (isDark
        ? [UIColor colorWithWhite:1.0 alpha:0.18]
        : [UIColor colorWithWhite:1.0 alpha:0.65]).CGColor;
    self.titleLabel.textColor = isDark
        ? [UIColor colorWithWhite:0.94 alpha:1.0]
        : [UIColor colorWithWhite:0.12 alpha:1.0];
}
@end

@interface NothingDrawerController : UIViewController <UICollectionViewDelegate, UICollectionViewDataSource, UISearchBarDelegate>
@property (nonatomic, strong) UIVisualEffectView *bgBlur;
@property (nonatomic, strong) UIView *bgDim;
@property (nonatomic, strong) UILabel *headerLabel;
@property (nonatomic, strong) UIButton *themeButton;
@property (nonatomic, strong) UICollectionView *collectionView;
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, strong) NSArray<SBApplication *> *allApps;
@property (nonatomic, strong) NSArray<SBApplication *> *filteredApps;
@property (nonatomic, assign) BOOL isDarkGlass;
@end

@implementation NothingDrawerController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor clearColor];
    self.isDarkGlass = (self.traitCollection.userInterfaceStyle != UIUserInterfaceStyleLight);

    CGFloat w = self.view.bounds.size.width;
    CGFloat h = self.view.bounds.size.height;

    self.bgBlur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
    self.bgBlur.frame = self.view.bounds;
    self.bgBlur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:self.bgBlur];

    self.bgDim = [[UIView alloc] initWithFrame:self.view.bounds];
    self.bgDim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:self.bgDim];

    UIView *grabber = [[UIView alloc] initWithFrame:CGRectMake((w - 38) / 2.0, 50, 38, 4)];
    grabber.backgroundColor = [UIColor colorWithWhite:0.5 alpha:0.8];
    grabber.layer.cornerRadius = 2;
    [self.view addSubview:grabber];

    self.headerLabel = [[UILabel alloc] initWithFrame:CGRectMake(20, 62, w - 130, 32)];
    self.headerLabel.text = @"NOTHING // APPS";
    self.headerLabel.font = NBDotFont(20);
    self.headerLabel.textAlignment = NSTextAlignmentLeft;
    [self.view addSubview:self.headerLabel];

    self.themeButton = [UIButton buttonWithType:UIButtonTypeSystem];
    self.themeButton.frame = CGRectMake(w - 102, 65, 82, 26);
    self.themeButton.layer.cornerRadius = 13;
    self.themeButton.layer.borderWidth = 0.85;
    self.themeButton.titleLabel.font = [UIFont monospacedSystemFontOfSize:10 weight:UIFontWeightSemibold];
    [self.themeButton addTarget:self action:@selector(toggleGlassTheme) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.themeButton];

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
    [self.view addSubview:self.searchBar];

    UISwipeGestureRecognizer *swipeDown = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(closeDrawer)];
    swipeDown.direction = UISwipeGestureRecognizerDirectionDown;
    [self.view addGestureRecognizer:swipeDown];

    [self applyDrawerTheme];
    [self reloadAppList];
}

- (void)applyDrawerTheme {
    BOOL dark = self.isDarkGlass;
    self.bgBlur.effect = [UIBlurEffect effectWithStyle:dark ? UIBlurEffectStyleSystemUltraThinMaterialDark : UIBlurEffectStyleSystemUltraThinMaterialLight];
    self.bgDim.backgroundColor = dark
        ? [UIColor colorWithWhite:0.0 alpha:0.50]
        : [UIColor colorWithWhite:0.95 alpha:0.22];
    self.headerLabel.textColor = dark ? [UIColor whiteColor] : [UIColor colorWithWhite:0.1 alpha:1.0];
    self.searchBar.barStyle = dark ? UIBarStyleBlack : UIBarStyleDefault;

    [self.themeButton setTitle:dark ? @"DARK" : @"LIGHT" forState:UIControlStateNormal];
    [self.themeButton setTitleColor:dark ? [UIColor whiteColor] : [UIColor colorWithWhite:0.1 alpha:1.0] forState:UIControlStateNormal];
    self.themeButton.backgroundColor = dark ? [UIColor colorWithWhite:1.0 alpha:0.08] : [UIColor colorWithWhite:0.0 alpha:0.06];
    self.themeButton.layer.borderColor = (dark ? [UIColor colorWithWhite:1.0 alpha:0.22] : [UIColor colorWithWhite:0.0 alpha:0.18]).CGColor;

    [self.collectionView reloadData];
}

- (void)toggleGlassTheme {
    self.isDarkGlass = !self.isDarkGlass;
    [self applyDrawerTheme];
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
    cell.titleLabel.text = [[app displayName] uppercaseString];
    [cell applyGlassDark:self.isDarkGlass];
    cell.iconView.image = NBTranslucentGlyph([app bundleIdentifier], self.isDarkGlass);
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