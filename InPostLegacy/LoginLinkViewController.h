#import <UIKit/UIKit.h>

// Login without the helper page: shows our own login link as a QR to open elsewhere.
@interface LoginLinkViewController : UIViewController
@property (nonatomic, copy) void (^onScan)(void);
@end
