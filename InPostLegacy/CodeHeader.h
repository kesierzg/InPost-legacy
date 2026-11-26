#import <UIKit/UIKit.h>

CGFloat InPostAddCodeBlock(UIView *into, CGFloat y, NSString *caption, NSString *code,
                           NSString *qr, NSString *hint, id target, SEL action);

// Locker scanners read the screen much better at full brightness.
@interface InPostBrightness : NSObject
- (void)toggle;
- (void)restore;
@end
