#import <UIKit/UIKit.h>

// No CIQRCodeGenerator before iOS 7, so this uses qrcodegen.
UIImage *InPostQRImage(NSString *text, CGFloat points);
