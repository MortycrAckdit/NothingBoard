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

static UIImage *NBNothingCircleIcon(NSString *bundleID) {
    UIImage *cached = [NBIconCache() objectForKey:bundleID];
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
    uint8_t *pixels = (uint8_t *)calloc(dim * dim, 1);
    if (!pixels) return raw;

    CGColorSpaceRef graySpace = CGColorSpaceCreateDeviceGray();
    CGContextRef gctx = CGBitmapContextCreate(pixels, dim, dim, 8, dim, graySpace, (CGBitmapInfo)kCGImageAlphaNone);
    UIImage *glyphImg = nil;
    if (gctx) {
        CGContextSetInterpolationQuality(gctx, kCGInterpolationHigh);
        CGContextDrawImage(gctx, CGRectMake(0, 0, dim, dim), raw.CGImage);

        int bgSum = (int)pixels[6 * dim + 6]
                  + (int)pixels[6 * dim + (dim - 7)]
                  + (int)pixels[(dim - 7) * dim + 6]
                  + (int)pixels[(dim - 7) * dim + (dim - 7)];
        int bgAvg = bgSum / 4;

        long total = 0;
        for (size_t i = 0; i < dim * dim; i++) total += pixels[i];
        int mean = (int)(total / (dim * dim));

        BOOL invert = (bgAvg < 165 && bgAvg <= mean + 8);
        for (size_t i = 0; i < dim * dim; i++) {
            int v = invert ? (255 - pixels[i]) : pixels[i];
            if (v > 175) {
                pixels[i] = 255;
            } else if (v < 95) {
                pixels[i] = 18;
            } else {
                int mapped = 18 + ((v - 95) * (255 - 18)) / 80;
                pixels[i] = (uint8_t)mapped;
            }
        }

        CGImageRef cgGlyph = CGBitmapContextCreateImage(gctx);
        if (cgGlyph) {
            glyphImg = [UIImage imageWithCGImage:cgGlyph scale:scale orientation:UIImageOrientationUp];
            CGImageRelease(cgGlyph);
        }
        CGContextRelease(gctx);
    }
    CGColorSpaceRelease(graySpace);
    free(pixels);

    CGSize badgeSize = CGSizeMake(62, 62);
    UIGraphicsBeginImageContextWithOptions(badgeSize, NO, scale);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGRect outer = CGRectMake(0, 0, 62, 62);
    [[UIColor colorWithWhite:0.94 alpha:1.0] setFill];
    CGContextFillEllipseInRect(ctx, outer);

    if (glyphImg) {
        CGRect inner = CGRectInset(outer, 14.5, 14.5);
        [glyphImg drawInRect:inner blendMode:kCGBlendModeMultiply alpha:1.0];
    }

    UIImage *finalImg = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();

    if (finalImg) [NBIconCache() setObject:finalImg forKey:bundleID];
    return finalImg;
}
@interface NothingAppCell : UICollectionViewCell
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabel;
@end

@implementation NothingAppCell
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.iconView = [[UIImageView alloc] initWithFrame:CGRectMake((frame.size.width - 62) / 2.0, 2, 62, 62)];
        self.iconView.layer.cornerRadius = 31;
        self.iconView.layer.masksToBounds = YES;
        self.iconView.contentMode = UIViewContentModeScaleAspectFill;
        self.iconView.backgroundColor = [UIColor colorWithWhite:0.94 alpha:1.0];
        [self.contentView addSubview:self.iconView];

        self.titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(2, 68, frame.size.width - 4, 26)];
        self.titleLabel.textColor = [UIColor whiteColor];
        self.titleLabel.font = [UIFont monospacedSystemFontOfSize:10 weight:UIFontWeightMedium];
        self.titleLabel.textAlignment = NSTextAlignmentCenter;
        self.titleLabel.numberOfLines = 2;
        [self.contentView addSubview:self.titleLabel];
    }
    return self;
}
@end

@interface NothingDrawerController : UIViewController <UICollectionViewDelegate, UICollectionViewDataSource, UISearchBarDelegate>
@property (nonatomic, strong) UICollectionView *collectionView;
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, strong) NSArray<SBApplication *> *allApps;
@property (nonatomic, strong) NSArray<SBApplication *> *filteredApps;
@end

@implementation NothingDrawerController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor clearColor];

    CGFloat w = self.view.bounds.size.width;
    CGFloat h = self.view.bounds.size.height;

    UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
    blur.frame = self.view.bounds;
    blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:blur];

    UIView *dim = [[UIView alloc] initWithFrame:self.view.bounds];
    dim.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.72];
    dim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:dim];

    UIView *grabber = [[UIView alloc] initWithFrame:CGRectMake((w - 38) / 2.0, 50, 38, 4)];
    grabber.backgroundColor = [UIColor colorWithWhite:0.45 alpha:1.0];
    grabber.layer.cornerRadius = 2;
    [self.view addSubview:grabber];

    UILabel *header = [[UILabel alloc] initWithFrame:CGRectMake(20, 62, w - 40, 32)];
    header.text = @"NOTHING // APPS";
    header.textColor = [UIColor whiteColor];
    header.font = NBDotFont(22);
    header.textAlignment = NSTextAlignmentLeft;
    [self.view addSubview:header];

    UICollectionViewFlowLayout *layout = [[UICollectionViewFlowLayout alloc] init];
    CGFloat pad = 18.0, gap = 10.0;
    CGFloat itemW = floor((w - (pad * 2) - (gap * 3)) / 4.0);
    layout.itemSize = CGSizeMake(itemW, 98);
    layout.minimumInteritemSpacing = gap;
    layout.minimumLineSpacing = 14;
    layout.sectionInset = UIEdgeInsetsMake(10, pad, 24, pad);

    CGFloat searchH = 52, bottomInset = 34;
    self.collectionView = [[UICollectionView alloc] initWithFrame:CGRectMake(0, 100, w, h - 100 - searchH - bottomInset - 8) collectionViewLayout:layout];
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
    cell.iconView.image = NBNothingCircleIcon([app bundleIdentifier]);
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