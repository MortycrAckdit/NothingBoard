#import <UIKit/UIKit.h>
#import <CoreImage/CoreImage.h>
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

@interface SBIcon : NSObject
- (UIImage *)generateIconImageWithInfo:(struct SBIconImageInfo { CGSize size; double scale; double continuousCornerRadius; })info;
@end

@interface SBIconImageView : UIImageView
@end

@interface SBIconView : UIView
@property (nonatomic, strong) SBIcon *icon;
- (UIImageView *)_iconImageView;
@end

@interface SBRootFolderView : UIView
- (void)nb_openNothingDrawer;
@end

static UIImage *NBMonochromeImage(UIImage *image) {
    if (!image) return nil;
    CIImage *ciImage = [[CIImage alloc] initWithImage:image];
    if (!ciImage) return image;
    CIFilter *mono = [CIFilter filterWithName:@"CIPhotoEffectNoir"];
    [mono setValue:ciImage forKey:kCIInputImageKey];
    CIContext *context = [CIContext contextWithOptions:nil];
    CGImageRef cgImg = [context createCGImage:mono.outputImage fromRect:ciImage.extent];
    if (!cgImg) return image;
    UIImage *result = [UIImage imageWithCGImage:cgImg scale:image.scale orientation:image.imageOrientation];
    CGImageRelease(cgImg);
    return result;
}

static UIImage *NBIconForBundleID(NSString *bundleID) {
    SEL sel = NSSelectorFromString(@"_applicationIconImageForBundleIdentifier:format:scale:");
    if ([UIImage respondsToSelector:sel]) {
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
        return NBMonochromeImage(raw);
    }
    return nil;
}

@interface NothingAppCell : UICollectionViewCell
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabel;
@end

@implementation NothingAppCell
- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.iconView = [[UIImageView alloc] initWithFrame:CGRectMake((frame.size.width - 58) / 2.0, 4, 58, 58)];
        self.iconView.layer.cornerRadius = 14;
        self.iconView.layer.masksToBounds = YES;
        self.iconView.contentMode = UIViewContentModeScaleAspectFill;
        self.iconView.backgroundColor = [UIColor colorWithWhite:0.12 alpha:1.0];
        [self.contentView addSubview:self.iconView];

        self.titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(2, 66, frame.size.width - 4, 28)];
        self.titleLabel.textColor = [UIColor whiteColor];
        self.titleLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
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

    UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
    blur.frame = self.view.bounds;
    blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:blur];

    UIView *dim = [[UIView alloc] initWithFrame:self.view.bounds];
    dim.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.65];
    dim.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:dim];

    UIView *grabber = [[UIView alloc] initWithFrame:CGRectMake((self.view.bounds.size.width - 38) / 2.0, 50, 38, 4)];
    grabber.backgroundColor = [UIColor colorWithWhite:0.45 alpha:1.0];
    grabber.layer.cornerRadius = 2;
    [self.view addSubview:grabber];

    UICollectionViewFlowLayout *layout = [[UICollectionViewFlowLayout alloc] init];
    CGFloat sidePad = 18.0;
    CGFloat spacing = 10.0;
    CGFloat itemW = floor((self.view.bounds.size.width - (sidePad * 2) - (spacing * 3)) / 4.0);
    layout.itemSize = CGSizeMake(itemW, 98);
    layout.minimumInteritemSpacing = spacing;
    layout.minimumLineSpacing = 14;
    layout.sectionInset = UIEdgeInsetsMake(12, sidePad, 24, sidePad);

    CGFloat searchH = 52;
    CGFloat bottomInset = 34;
    self.collectionView = [[UICollectionView alloc] initWithFrame:CGRectMake(0, 64, self.view.bounds.size.width, self.view.bounds.size.height - 64 - searchH - bottomInset - 8) collectionViewLayout:layout];
    self.collectionView.backgroundColor = [UIColor clearColor];
    self.collectionView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.collectionView.delegate = self;
    self.collectionView.dataSource = self;
    [self.collectionView registerClass:[NothingAppCell class] forCellWithReuseIdentifier:@"NothingAppCell"];
    [self.view addSubview:self.collectionView];

    self.searchBar = [[UISearchBar alloc] initWithFrame:CGRectMake(16, self.view.bounds.size.height - searchH - bottomInset, self.view.bounds.size.width - 32, searchH)];
    self.searchBar.searchBarStyle = UISearchBarStyleMinimal;
    self.searchBar.placeholder = @"Search apps";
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

- (NSInteger)collectionView:(UICollectionView *)collectionView numberOfItemsInSection:(NSInteger)section {
    return self.filteredApps.count;
}

- (__kindof UICollectionViewCell *)collectionView:(UICollectionView *)collectionView cellForItemAtIndexPath:(NSIndexPath *)indexPath {
    NothingAppCell *cell = [collectionView dequeueReusableCellWithReuseIdentifier:@"NothingAppCell" forIndexPath:indexPath];
    SBApplication *app = self.filteredApps[indexPath.item];
    cell.titleLabel.text = [app displayName];
    cell.iconView.image = NBIconForBundleID([app bundleIdentifier]);
    return cell;
}

- (void)collectionView:(UICollectionView *)collectionView didSelectItemAtIndexPath:(NSIndexPath *)indexPath {
    SBApplication *app = self.filteredApps[indexPath.item];
    NSString *bundleID = [app bundleIdentifier];
    [self dismissViewControllerAnimated:YES completion:^{
        [(SpringBoard *)[UIApplication sharedApplication] launchApplicationWithIdentifier:bundleID suspended:NO];
    }];
}

@end

%hook SBIconView

- (void)layoutSubviews {
    %orig;
    if ([self respondsToSelector:@selector(_iconImageView)]) {
        UIImageView *imgView = [self _iconImageView];
        if (imgView.image && !objc_getAssociatedObject(imgView.image, "nb_mono")) {
            UIImage *mono = NBMonochromeImage(imgView.image);
            if (mono) {
                objc_setAssociatedObject(mono, "nb_mono", @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                imgView.image = mono;
            }
        }
    }
}

%end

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