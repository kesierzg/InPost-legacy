#import <UIKit/UIKit.h>

@interface CollectViewController : UIViewController
- (id)initWithParcel:(NSDictionary *)parcel;
@property (nonatomic, copy) void (^onFinish)(BOOL pickedUp);
@end
