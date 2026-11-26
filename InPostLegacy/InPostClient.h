#import <Foundation/Foundation.h>

@interface InPostClient : NSObject

+ (InPostClient *)shared;

@property (nonatomic, copy)   NSString *token;
@property (nonatomic, copy)   NSString *refreshToken;
@property (nonatomic, copy)   NSString *deviceUid;
@property (nonatomic, copy)   NSString *userAgent;
@property (nonatomic, readonly, getter=isLoggedIn) BOOL loggedIn;

// Last fetched lists, cached on disk so codes still work offline at the locker.
@property (nonatomic, strong, readonly) NSArray *parcels;
@property (nonatomic, strong, readonly) NSDate  *parcelsDate;
@property (nonatomic, strong, readonly) NSArray *sentParcels;
@property (nonatomic, strong, readonly) NSArray *returnTickets;
@property (nonatomic, strong, readonly) NSDate  *sendingDate;

// The login page doesn't work in iOS 6, so you log in on another device and
// scan the result: the InPost3DS helper QR, or the callback URL of a login
// link made by beginOAuth.
- (NSURL *)beginOAuth;
- (BOOL)looksLikeLoginPayload:(NSString *)text;
- (void)loginWithPayload:(NSString *)text completion:(void (^)(NSError *error))completion;

- (void)fetchParcelsWithCompletion:(void (^)(NSArray *parcels, NSError *error))completion;
- (void)fetchSendingWithCompletion:(void (^)(NSError *error))completion;
- (void)addTrackedParcel:(NSString *)shipmentNumber completion:(void (^)(NSError *error))completion;

- (void)lockersNearLatitude:(double)lat longitude:(double)lng
                 completion:(void (^)(NSArray *points, NSError *error))completion;
- (void)lockersMatching:(NSString *)query
             completion:(void (^)(NSArray *points, NSError *error))completion;

// Remote pickup: validate, open, wait for OPENED then CLOSED, closed, terminate.
- (void)collectValidateParcel:(NSDictionary *)parcel
                     latitude:(double)lat longitude:(double)lng accuracy:(double)acc
                   completion:(void (^)(NSString *sessionUuid, NSError *error))completion;
- (void)compartmentOpen:(NSString *)session reopen:(BOOL)reopen
             completion:(void (^)(NSDictionary *response, NSError *error))completion;
- (void)compartmentStatus:(NSString *)session expected:(NSString *)expected
               completion:(void (^)(NSString *status, NSError *error))completion;
- (void)compartmentClosed:(NSString *)session completion:(void (^)(NSError *error))completion;
- (void)collectTerminate:(NSString *)session completion:(void (^)(NSError *error))completion;

// Sending a parcel
- (void)fetchProfileWithCompletion:(void (^)(NSDictionary *profile, NSError *error))completion;
- (void)fetchSendPricesWithCompletion:(void (^)(NSDictionary *boxMachineService, NSError *error))completion;
- (void)targetLockersMatching:(NSString *)query
                   completion:(void (^)(NSArray *points, NSError *error))completion;
- (void)createShipment:(NSDictionary *)body completion:(void (^)(NSDictionary *order, NSError *error))completion;
- (void)payOrder:(NSString *)orderId blikCode:(NSString *)code completion:(void (^)(NSError *error))completion;
- (void)paymentStatusForOrder:(NSString *)orderId completion:(void (^)(NSString *status, NSError *error))completion;

// InCoins send discount
- (void)sendDiscountEligibilityWithCompletion:(void (^)(NSDictionary *eligibility, NSError *error))completion;
// Spends the InCoins.
- (void)claimReward:(NSDictionary *)reward email:(NSString *)email
         completion:(void (^)(NSString *voucherCode, NSError *error))completion;
- (void)validateCoupon:(NSString *)coupon size:(NSString *)size price:(NSString *)price
            completion:(void (^)(NSDictionary *discount, NSError *error))completion;

- (void)logout;

@end
