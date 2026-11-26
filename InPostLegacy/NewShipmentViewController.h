#import <UIKit/UIKit.h>

// Same flow as InPost3DS: create the order, pay with BLIK, poll until paid.
// Simulated when the test parcel is on.
@interface NewShipmentViewController : UITableViewController
@end

@interface TargetLockerViewController : UITableViewController
- (id)initWithPicked:(void (^)(NSDictionary *point))picked;
@end
