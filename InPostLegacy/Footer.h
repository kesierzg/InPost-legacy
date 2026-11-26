#import <UIKit/UIKit.h>

@interface InPostFooter : UIView
@property (nonatomic, copy) NSString *text;
- (id)initWithTable:(UITableView *)table fontSize:(CGFloat)size;
@end
