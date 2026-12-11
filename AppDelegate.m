#import <UIKit/UIKit.h>
#import <CoreImage/CoreImage.h>
#import <objc/runtime.h>

@interface LSApplicationProxy : NSObject
- (NSString *)applicationIdentifier;
- (NSString *)localizedName;
- (NSString *)applicationType;
- (NSArray<NSString *> *)appTags;
@end

@interface LSApplicationWorkspace : NSObject
+ (instancetype)defaultWorkspace;
- (NSArray<LSApplicationProxy *> *)allInstalledApplications;
- (BOOL)openApplicationWithBundleID:(NSString *)bundleID;
@end

static NSCache *gNBIconCache = nil;
static NSCache *NBIconCache(void) {
    if (!gNBIconCache) gNBIconCache = [[NSCache alloc] init];
    return gNBIconCache;
}

static UIImage *NBMonoIcon(NSString *bundleID) {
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
    if (!raw || !raw.CGImage) return raw;
    CGImageRef src = raw.CGImage;
    size_t w = CGImageGetWidth(src);
    size_t h = CGImageGetHeight(src);
    CGColorSpaceRef gray = CGColorSpaceCreateDeviceGray();
    CGContextRef ctx = CGBitmapContextCreate(NULL, w, h, 8, 0, gray, (CGBitmapInfo)kCGImageAlphaNone);
    UIImage *outImg = raw;
    if (ctx) {
        CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), src);
        CGImageRef cg = CGBitmapContextCreateImage(ctx);
        if (cg) {
            outImg = [UIImage imageWithCGImage:cg scale:raw.scale orientation:raw.imageOrientation];
            CGImageRelease(cg);
        }
        CGContextRelease(ctx);
    }
    CGColorSpaceRelease(gray);
    if (outImg) [NBIconCache() setObject:outImg forKey:bundleID];
    return outImg;
}
@interface NBAppCell : UICollectionViewCell
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabel;
@end

@implementation NBAppCell
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.iconView = [[UIImageView alloc] initWithFrame:CGRectMake((frame.size.width - 58) / 2.0, 4, 58, 58)];
        self.iconView.layer.cornerRadius = 15;
        self.iconView.layer.masksToBounds = YES;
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

@interface NothingHomeVC : UIViewController <UICollectionViewDelegate, UICollectionViewDataSource, UISearchBarDelegate>
@property (nonatomic, strong) UILabel *clockLabel;
@property (nonatomic, strong) UILabel *dateLabel;
@property (nonatomic, strong) UILabel *batteryLabel;
@property (nonatomic, strong) UIView *drawerView;
@property (nonatomic, strong) UICollectionView *collectionView;
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, strong) NSArray<NSDictionary *> *allApps;
@property (nonatomic, strong) NSArray<NSDictionary *> *filteredApps;
@property (nonatomic, assign) BOOL drawerOpen;
@end

@implementation NothingHomeVC

- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleLightContent; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor blackColor];
    [UIDevice currentDevice].batteryMonitoringEnabled = YES;

    CGFloat w = self.view.bounds.size.width;
    CGFloat h = self.view.bounds.size.height;

    self.clockLabel = [[UILabel alloc] initWithFrame:CGRectMake(24, 90, w - 48, 84)];
    self.clockLabel.textColor = [UIColor whiteColor];
    self.clockLabel.font = [UIFont monospacedDigitSystemFontOfSize:72 weight:UIFontWeightThin];
    [self.view addSubview:self.clockLabel];

    self.dateLabel = [[UILabel alloc] initWithFrame:CGRectMake(28, 176, w - 56, 24)];
    self.dateLabel.textColor = [UIColor colorWithWhite:0.65 alpha:1.0];
    self.dateLabel.font = [UIFont monospacedSystemFontOfSize:14 weight:UIFontWeightMedium];
    [self.view addSubview:self.dateLabel];

    UIView *batCard = [[UIView alloc] initWithFrame:CGRectMake(24, 224, w - 48, 72)];
    batCard.backgroundColor = [UIColor colorWithWhite:0.10 alpha:1.0];
    batCard.layer.cornerRadius = 22;
    [self.view addSubview:batCard];

    UIView *redDot = [[UIView alloc] initWithFrame:CGRectMake(20, 31, 10, 10)];
    redDot.backgroundColor = [UIColor colorWithRed:0.84 green:0.09 blue:0.13 alpha:1.0];
    redDot.layer.cornerRadius = 5;
    [batCard addSubview:redDot];

    self.batteryLabel = [[UILabel alloc] initWithFrame:CGRectMake(42, 22, w - 110, 28)];
    self.batteryLabel.textColor = [UIColor whiteColor];
    self.batteryLabel.font = [UIFont monospacedSystemFontOfSize:16 weight:UIFontWeightSemibold];
    [batCard addSubview:self.batteryLabel];

    UILabel *hint = [[UILabel alloc] initWithFrame:CGRectMake(0, h - 64, w, 20)];
    hint.text = @"^  SWIPE UP FOR APPS";
    hint.textColor = [UIColor colorWithWhite:0.45 alpha:1.0];
    hint.font = [UIFont monospacedSystemFontOfSize:11 weight:UIFontWeightMedium];
    hint.textAlignment = NSTextAlignmentCenter;
    [self.view addSubview:hint];

    UISwipeGestureRecognizer *up = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(openDrawer)];
    up.direction = UISwipeGestureRecognizerDirectionUp;
    [self.view addGestureRecognizer:up];

    [self buildDrawer];
    [self loadApps];
    [self updateClock];
    [NSTimer scheduledTimerWithTimeInterval:15.0 target:self selector:@selector(updateClock) userInfo:nil repeats:YES];
}

- (void)updateClock {
    NSDateFormatter *tf = [[NSDateFormatter alloc] init];
    tf.dateFormat = @"HH:mm";
    self.clockLabel.text = [tf stringFromDate:[NSDate date]];

    NSDateFormatter *df = [[NSDateFormatter alloc] init];
    df.dateFormat = @"EEE, MMM d";
    self.dateLabel.text = [[df stringFromDate:[NSDate date]] uppercaseString];

    int pct = (int)roundf([UIDevice currentDevice].batteryLevel * 100.0f);
    if (pct < 0) pct = 100;
    self.batteryLabel.text = [NSString stringWithFormat:@"BATTERY // %d%%", pct];
}

- (void)buildDrawer {
    CGFloat w = self.view.bounds.size.width;
    CGFloat h = self.view.bounds.size.height;
    self.drawerView = [[UIView alloc] initWithFrame:CGRectMake(0, h, w, h)];
    self.drawerView.backgroundColor = [UIColor clearColor];

    UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark]];
    blur.frame = self.drawerView.bounds;
    [self.drawerView addSubview:blur];

    UIView *dim = [[UIView alloc] initWithFrame:self.drawerView.bounds];
    dim.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.68];
    [self.drawerView addSubview:dim];

    UIView *grabber = [[UIView alloc] initWithFrame:CGRectMake((w - 38) / 2.0, 52, 38, 4)];
    grabber.backgroundColor = [UIColor colorWithWhite:0.45 alpha:1.0];
    grabber.layer.cornerRadius = 2;
    [self.drawerView addSubview:grabber];

    UICollectionViewFlowLayout *layout = [[UICollectionViewFlowLayout alloc] init];
    CGFloat pad = 18.0, gap = 10.0;
    CGFloat itemW = floor((w - (pad * 2) - (gap * 3)) / 4.0);
    layout.itemSize = CGSizeMake(itemW, 98);
    layout.minimumInteritemSpacing = gap;
    layout.minimumLineSpacing = 14;
    layout.sectionInset = UIEdgeInsetsMake(12, pad, 24, pad);

    CGFloat searchH = 52, bottomInset = 34;
    self.collectionView = [[UICollectionView alloc] initWithFrame:CGRectMake(0, 66, w, h - 66 - searchH - bottomInset - 8) collectionViewLayout:layout];
    self.collectionView.backgroundColor = [UIColor clearColor];
    self.collectionView.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    self.collectionView.delegate = self;
    self.collectionView.dataSource = self;
    [self.collectionView registerClass:[NBAppCell class] forCellWithReuseIdentifier:@"NBAppCell"];
    [self.drawerView addSubview:self.collectionView];

    self.searchBar = [[UISearchBar alloc] initWithFrame:CGRectMake(16, h - searchH - bottomInset, w - 32, searchH)];
    self.searchBar.searchBarStyle = UISearchBarStyleMinimal;
    self.searchBar.placeholder = @"Search apps";
    self.searchBar.delegate = self;
    self.searchBar.barStyle = UIBarStyleBlack;
    [self.drawerView addSubview:self.searchBar];

    UISwipeGestureRecognizer *down = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(closeDrawer)];
    down.direction = UISwipeGestureRecognizerDirectionDown;
    [self.drawerView addGestureRecognizer:down];

    [self.view addSubview:self.drawerView];
}

- (void)openDrawer {
    if (self.drawerOpen) return;
    self.drawerOpen = YES;
    [UIView animateWithDuration:0.28 delay:0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        self.drawerView.frame = self.view.bounds;
    } completion:nil];
}

- (void)closeDrawer {
    if (!self.drawerOpen) return;
    self.drawerOpen = NO;
    [self.searchBar resignFirstResponder];
    [UIView animateWithDuration:0.24 delay:0 options:UIViewAnimationOptionCurveEaseIn animations:^{
        self.drawerView.frame = CGRectMake(0, self.view.bounds.size.height, self.view.bounds.size.width, self.view.bounds.size.height);
    } completion:nil];
}

- (void)loadApps {
    Class wsClass = NSClassFromString(@"LSApplicationWorkspace");
    LSApplicationWorkspace *ws = [wsClass defaultWorkspace];
    NSArray<LSApplicationProxy *> *apps = [ws allInstalledApplications] ?: @[];
    NSMutableArray<NSDictionary *> *list = [NSMutableArray array];
    for (LSApplicationProxy *app in apps) {
        NSString *bid = [app applicationIdentifier];
        NSString *name = [app localizedName];
        NSArray *tags = [app respondsToSelector:@selector(appTags)] ? [app appTags] : nil;
        if (bid.length == 0 || name.length == 0) continue;
        if ([tags containsObject:@"hidden"]) continue;
        if ([bid containsString:@"ViewService"] || [bid containsString:@"UIService"] || [bid isEqualToString:@"com.maliy.nothinglauncher"]) continue;
        [list addObject:@{ @"id": bid, @"name": name }];
    }
    [list sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]];
    }];
    self.allApps = list;
    self.filteredApps = list;
    [self.collectionView reloadData];
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)text {
    if (text.length == 0) {
        self.filteredApps = self.allApps;
    } else {
        NSPredicate *p = [NSPredicate predicateWithBlock:^BOOL(NSDictionary *obj, NSDictionary *b) {
            return [obj[@"name"] rangeOfString:text options:NSCaseInsensitiveSearch].location != NSNotFound;
        }];
        self.filteredApps = [self.allApps filteredArrayUsingPredicate:p];
    }
    [self.collectionView reloadData];
}

- (NSInteger)collectionView:(UICollectionView *)cv numberOfItemsInSection:(NSInteger)s { return self.filteredApps.count; }

- (__kindof UICollectionViewCell *)collectionView:(UICollectionView *)cv cellForItemAtIndexPath:(NSIndexPath *)ip {
    NBAppCell *cell = [cv dequeueReusableCellWithReuseIdentifier:@"NBAppCell" forIndexPath:ip];
    NSDictionary *item = self.filteredApps[ip.item];
    cell.titleLabel.text = item[@"name"];
    cell.iconView.image = NBMonoIcon(item[@"id"]);
    return cell;
}

- (void)collectionView:(UICollectionView *)cv didSelectItemAtIndexPath:(NSIndexPath *)ip {
    NSString *bid = self.filteredApps[ip.item][@"id"];
    Class wsClass = NSClassFromString(@"LSApplicationWorkspace");
    [[wsClass defaultWorkspace] openApplicationWithBundleID:bid];
}

@end

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation AppDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    self.window.rootViewController = [[NothingHomeVC alloc] init];
    [self.window makeKeyAndVisible];
    return YES;
}
@end