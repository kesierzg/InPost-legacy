#import "Location.h"
#import "L10n.h"

@interface InPostLocation () <CLLocationManagerDelegate>
@property (nonatomic, strong) CLLocationManager *manager;
@property (nonatomic, strong) CLLocation *best;
@property (nonatomic, assign) CLLocationAccuracy goodAccuracy;
@property (nonatomic, copy)   void (^completion)(CLLocation *, NSError *);
@end

// Keeps running fetchers alive.
static NSMutableSet *gActive;

@implementation InPostLocation

+ (void)fetchWithTimeout:(NSTimeInterval)timeout goodAccuracy:(CLLocationAccuracy)goodAccuracy
              completion:(void (^)(CLLocation *, NSError *))completion {
    if (!gActive) gActive = [NSMutableSet set];
    InPostLocation *f = [[InPostLocation alloc] init];
    f.goodAccuracy = goodAccuracy;
    f.completion = completion;
    [gActive addObject:f];

    if (![CLLocationManager locationServicesEnabled] ||
        [CLLocationManager authorizationStatus] == kCLAuthorizationStatusDenied ||
        [CLLocationManager authorizationStatus] == kCLAuthorizationStatusRestricted) {
        [f finishWithError:L(@"Usługi lokalizacji są wyłączone dla tej aplikacji. "
                             @"Włącz je w Ustawienia → Prywatność → Lokalizacja.")];
        return;
    }
    f.manager = [[CLLocationManager alloc] init];
    f.manager.delegate = f;
    f.manager.desiredAccuracy = kCLLocationAccuracyBest;
    [f.manager startUpdatingLocation];
    [f performSelector:@selector(timedOut) withObject:nil afterDelay:timeout];
}

- (void)finishWithError:(NSString *)msg {
    if (!self.completion) return;
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    [self.manager stopUpdatingLocation];
    self.manager.delegate = nil;
    void (^done)(CLLocation *, NSError *) = self.completion;
    self.completion = nil;
    NSError *e = msg ? [NSError errorWithDomain:@"InPost" code:1
                                       userInfo:@{NSLocalizedDescriptionKey: msg}] : nil;
    done(msg ? nil : self.best, e);
    [gActive removeObject:self];
}

- (void)timedOut {
    [self finishWithError:(self.best ? nil : L(@"Nie udało się ustalić lokalizacji. "
                                               @"Wyjdź na zewnątrz albo spróbuj ponownie."))];
}

- (void)locationManager:(CLLocationManager *)m didUpdateLocations:(NSArray *)locations {
    for (CLLocation *l in locations) {
        if (l.horizontalAccuracy < 0) continue;
        if (fabs([l.timestamp timeIntervalSinceNow]) > 30) continue;
        if (!self.best || l.horizontalAccuracy < self.best.horizontalAccuracy) self.best = l;
    }
    if (self.best && self.best.horizontalAccuracy <= self.goodAccuracy) [self finishWithError:nil];
}

- (void)locationManager:(CLLocationManager *)m didFailWithError:(NSError *)error {
    if (error.code == kCLErrorDenied)
        [self finishWithError:L(@"Brak zgody na lokalizację. Włącz ją w Ustawienia → Prywatność → Lokalizacja.")];
    // kCLErrorLocationUnknown is transient; keep waiting for the timeout.
}

@end
