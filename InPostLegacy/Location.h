#import <Foundation/Foundation.h>
#import <CoreLocation/CoreLocation.h>

// Takes the best fix so far if goodAccuracy isn't reached before the timeout.
@interface InPostLocation : NSObject
+ (void)fetchWithTimeout:(NSTimeInterval)timeout goodAccuracy:(CLLocationAccuracy)goodAccuracy
              completion:(void (^)(CLLocation *location, NSError *error))completion;
@end
