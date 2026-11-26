#import <MapKit/MapKit.h>

static inline void InPostNavigateTo(double lat, double lng, NSString *name) {
    MKPlacemark *pm = [[MKPlacemark alloc] initWithCoordinate:CLLocationCoordinate2DMake(lat, lng)
                                            addressDictionary:nil];
    MKMapItem *dest = [[MKMapItem alloc] initWithPlacemark:pm];
    dest.name = name;
    [MKMapItem openMapsWithItems:@[[MKMapItem mapItemForCurrentLocation], dest]
                   launchOptions:@{ MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeWalking }];
}
