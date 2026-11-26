#import <UIKit/UIKit.h>

// iOS 6 has no QR detection, so frames go through quirc. Codes that `accept`
// rejects are skipped, so a stray QR nearby doesn't end the scan.
@interface QRScannerViewController : UIViewController
@property (nonatomic, copy) BOOL (^accept)(NSString *text);
@property (nonatomic, copy) void (^onResult)(NSString *text);
@end
