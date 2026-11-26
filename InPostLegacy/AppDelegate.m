#import "AppDelegate.h"
#import "InPostClient.h"
#import "LoginViewController.h"
#import "ParcelListViewController.h"
#import "LockersViewController.h"
#import "SendViewController.h"
#import "SettingsViewController.h"
#import "Theme.h"

@implementation AppDelegate

+ (AppDelegate *)shared {
    return (AppDelegate *)[UIApplication sharedApplication].delegate;
}

- (BOOL)application:(UIApplication *)application
  didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    self.window = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
    [self applyTheme];
    if ([InPostClient shared].loggedIn) [self showParcels];
    else [self showLogin];
    [self.window makeKeyAndVisible];
    return YES;
}

- (void)applyTheme {
    UIColor *bar = InPostBarColor();
    BOOL yellow = InPostYellowTheme();
    [UINavigationBar appearance].tintColor = bar;
    [UIToolbar appearance].tintColor = bar;
    [UITabBar appearance].tintColor = bar;
    [[UINavigationBar appearance] setBackgroundImage:InPostBarImage(bar, 44) forBarMetrics:UIBarMetricsDefault];
    [[UIToolbar appearance] setBackgroundImage:InPostBarImage(bar, 44)
                            forToolbarPosition:UIToolbarPositionAny barMetrics:UIBarMetricsDefault];
    [UITabBar appearance].backgroundImage = InPostBarImage(bar, 49);
    [UITabBar appearance].selectedImageTintColor = yellow ? [UIColor whiteColor] : InPostYellow();

    NSDictionary *text = @{
        UITextAttributeTextColor: [UIColor whiteColor],
        UITextAttributeTextShadowColor: [UIColor colorWithWhite:0 alpha:(yellow ? 0.35 : 0.5)],
        UITextAttributeTextShadowOffset: [NSValue valueWithUIOffset:UIOffsetMake(0, -1)] };
    [[UINavigationBar appearance] setTitleTextAttributes:text];
    [[UIBarButtonItem appearance] setTitleTextAttributes:text forState:UIControlStateNormal];
    [[UIBarButtonItem appearance] setTitleTextAttributes:text forState:UIControlStateHighlighted];

    NSDictionary *emboss = @{ UITextAttributeTextShadowColor: [UIColor colorWithWhite:0 alpha:0.3],
                              UITextAttributeTextShadowOffset: [NSValue valueWithUIOffset:UIOffsetMake(0, -1)] };
    NSMutableDictionary *normal = [emboss mutableCopy], *selected = [emboss mutableCopy];
    normal[UITextAttributeTextColor] = yellow ? [UIColor colorWithWhite:1 alpha:0.75]
                                              : [UIColor colorWithWhite:0.6 alpha:1];
    selected[UITextAttributeTextColor] = yellow ? [UIColor whiteColor] : InPostYellow();
    [[UITabBarItem appearance] setTitleTextAttributes:normal forState:UIControlStateNormal];
    [[UITabBarItem appearance] setTitleTextAttributes:selected forState:UIControlStateSelected];
}

- (void)settingsChanged {
    [self applyTheme];
    [self showParcels];
    UITabBarController *tabs = (UITabBarController *)self.window.rootViewController;
    tabs.selectedIndex = tabs.viewControllers.count - 1;
}

static UINavigationController *Tab(UIViewController *root, NSString *title, NSString *image) {
    UINavigationController *n = [[UINavigationController alloc] initWithRootViewController:root];
    n.tabBarItem = [[UITabBarItem alloc] initWithTitle:title image:[UIImage imageNamed:image] tag:0];
    return n;
}

- (void)showParcels {
    UITabBarController *tabs = [[UITabBarController alloc] init];
    tabs.delegate = self;
    tabs.viewControllers = @[ Tab([[ParcelListViewController alloc] init], L(@"Odbierz"), @"TabParcels"),
                              Tab([[SendViewController alloc] init], L(@"Nadaj"), @"TabSend"),
                              Tab([[LockersViewController alloc] init], L(@"Paczkomaty"), @"TabLockers"),
                              Tab([[SettingsViewController alloc] init], L(@"Ustawienia"), @"TabSettings") ];
    self.nav = nil;
    self.window.rootViewController = tabs;
}

- (BOOL)tabBarController:(UITabBarController *)tabs shouldSelectViewController:(UIViewController *)vc {
    if (vc == tabs.selectedViewController && [vc isKindOfClass:[UINavigationController class]]) {
        UIViewController *root = [(UINavigationController *)vc viewControllers][0];
        if ([root isKindOfClass:[SettingsViewController class]])
            [(SettingsViewController *)root tabTappedAgain];
    }
    return YES;
}

- (void)showLogin {
    self.nav = [[UINavigationController alloc] initWithRootViewController:[[LoginViewController alloc] init]];
    self.window.rootViewController = self.nav;
}

@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([AppDelegate class]));
    }
}
