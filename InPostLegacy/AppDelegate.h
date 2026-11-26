#import <UIKit/UIKit.h>

@interface AppDelegate : UIResponder <UIApplicationDelegate, UITabBarControllerDelegate>
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) UINavigationController *nav;

+ (AppDelegate *)shared;
- (void)showParcels;
- (void)showLogin;
// iOS 6 appearance changes only reach new views, so the tabs get rebuilt.
- (void)settingsChanged;
@end
