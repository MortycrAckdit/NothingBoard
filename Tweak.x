#import <UIKit/UIKit.h>
#import <CoreImage/CoreImage.h>
#import <objc/runtime.h>

@interface SBApplication : NSObject
- (NSString *)bundleIdentifier;
- (NSString *)displayName;
@end

@interface SBApplicationController : NSObject
+ (instancetype)sharedInstance;
- (NSArray<SBApplication *> *)allApplications;
@end

@interface SpringBoard : UIApplication
- (BOOL)launchApplicationWithIdentifier:(NSString *)identifier suspended:(BOOL)suspended;
@end

@interface SBIconImageView : UIImageView
@end

@interface SBRootFolderView : UIView
@end

@interface NothingDrawerController : UIViewController <UITableViewDelegate, UITableViewDataSource, UISearchBarDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, strong) NSArray<SBApplication *> *allApps;
@property (nonatomic, strong) NSArray<SBApplication *> *filteredApps;
@end

@implementation NothingDrawerController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor blackColor];

    UILabel *header = [[UILabel alloc] initWithFrame:CGRectMake(20, 54, self.view.bounds.size.width - 40, 32)];
    header.text = @"NOTHING // APPS";
    header.textColor = [UIColor whiteColor];
    header.font = [UIFont monospacedSystemFontOfSize:18 weight:UIFontWeightBold];
    [self.view addSubview:header];

    self.searchBar = [[UISearchBar alloc] initWithFrame:CGRectMake(12, 92, self.view.bounds.size.width - 24, 44)];
    self.searchBar.searchBarStyle = UISearchBarStyleMinimal;
    self.searchBar.placeholder = @"SEARCH APPS...";
    self.searchBar.delegate = self;
    self.searchBar.barStyle = UIBarStyleBlack;
    [self.view addSubview:self.searchBar];

    self.tableView = [[UITableView alloc] initWithFrame:CGRectMake(0, 144, self.view.bounds.size.width, self.view.bounds.size.height - 144) style:UITableViewStylePlain];
    self.tableView.backgroundColor = [UIColor blackColor];
    self.tableView.separatorColor = [UIColor colorWithWhite:0.15 alpha:1.0];
    self.tableView.delegate = self;
    self.tableView.dataSource = self;
    [self.view addSubview:self.tableView];

    UISwipeGestureRecognizer *swipeDown = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(closeDrawer)];
    swipeDown.direction = UISwipeGestureRecognizerDirectionDown;
    [self.view addGestureRecognizer:swipeDown];

    [self reloadAppList];
}

- (void)reloadAppList {
    SBApplicationController *controller = [objc_getClass("SBApplicationController") sharedInstance];
    NSArray<SBApplication *> *apps = [controller allApplications] ?: @[];
    NSMutableArray<SBApplication *> *visible = [NSMutableArray array];
    for (SBApplication *app in apps) {
        if ([app displayName].length > 0 && ![[app bundleIdentifier] hasPrefix:@"com.apple.springboard"]) {
            [visible addObject:app];
        }
    }
    [visible sortUsingComparator:^NSComparisonResult(SBApplication *a, SBApplication *b) {
        return [[a displayName] localizedCaseInsensitiveCompare:[b displayName]];
    }];
    self.allApps = visible;
    self.filteredApps = visible;
    [self.tableView reloadData];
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
    [self.tableView reloadData];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.filteredApps.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:@"NothingAppCell"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"NothingAppCell"];
        cell.backgroundColor = [UIColor blackColor];
        cell.textLabel.textColor = [UIColor whiteColor];
        cell.textLabel.font = [UIFont monospacedSystemFontOfSize:16 weight:UIFontWeightMedium];
        UIView *selected = [[UIView alloc] init];
        selected.backgroundColor = [UIColor colorWithRed:0.84 green:0.09 blue:0.13 alpha:0.35];
        cell.selectedBackgroundView = selected;
    }
    SBApplication *app = self.filteredApps[indexPath.row];
    cell.textLabel.text = [[app displayName] uppercaseString];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    SBApplication *app = self.filteredApps[indexPath.row];
    NSString *bundleID = [app bundleIdentifier];
    [self dismissViewControllerAnimated:YES completion:^{
        [(SpringBoard *)[UIApplication sharedApplication] launchApplicationWithIdentifier:bundleID suspended:NO];
    }];
}

@end

%hook SBIconImageView

- (void)setImage:(UIImage *)image {
    if (!image) {
        %orig;
        return;
    }
    CIImage *ciImage = [[CIImage alloc] initWithImage:image];
    CIFilter *mono = [CIFilter filterWithName:@"CIPhotoEffectNoir"];
    [mono setValue:ciImage forKey:kCIInputImageKey];
    CIContext *context = [CIContext contextWithOptions:nil];
    CGImageRef cgImg = [context createCGImage:mono.outputImage fromRect:ciImage.extent];
    if (cgImg) {
        UIImage *monoImage = [UIImage imageWithCGImage:cgImg scale:image.scale orientation:image.imageOrientation];
        CGImageRelease(cgImg);
        %orig(monoImage);
    } else {
        %orig;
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
    drawer.modalPresentationStyle = UIModalPresentationFullScreen;
    [rootVC presentViewController:drawer animated:YES completion:nil];
}

@end
