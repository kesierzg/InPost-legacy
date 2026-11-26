#import "Parcel.h"
#import "Theme.h"

static inline BOOL ISToDropOff(NSDictionary *p) {
    NSString *s = IPStr(p, @"status") ?: @"";
    return [@[@"CREATED", @"CONFIRMED", @"OFFERS_PREPARED", @"OFFER_SELECTED"] containsObject:s];
}

static inline NSString *ISDropOffCode(NSDictionary *p) {
    return ISToDropOff(p) ? IPStr(p, @"quickSendCode") : nil;
}

static inline NSString *ISTitle(NSDictionary *p) {
    return IPStr(IPDict(p, @"receiver"), @"name") ?: IPStr(IPDict(p, @"pickUpPoint"), @"name")
        ?: IPStr(p, @"shipmentNumber") ?: L(@"Paczka");
}

static inline NSDictionary *ISDebugSentParcel(void) {
    NSDateFormatter *f = [[NSDateFormatter alloc] init];
    f.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
    f.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"UTC"];
    f.dateFormat = @"yyyy-MM-dd'T'HH:mm:ss.SSS'Z'";
    NSString *created = [f stringFromDate:[NSDate dateWithTimeIntervalSinceNow:-3600]];
    return @{
        @"debug": @YES,
        @"shipmentNumber": @"620000000000000000000002",
        @"status": @"CONFIRMED",
        @"quickSendCode": @"112233",
        @"qrCode": @"TEST|112233",
        @"parcelSize": @"B",
        @"receiver": @{ @"name": L(@"Odbiorca testowy (debug), ten kod niczego nie nada") },
        @"pickUpPoint": @{ @"name": @"TST02M",
                           @"addressDetails": @{ @"street": @"Marszałkowska", @"buildingNumber": @"1",
                                                 @"city": @"Warszawa", @"postCode": @"00-001" } },
        @"dropOffPoint": @{ @"name": @"TST01M",
                            @"location": @{ @"latitude": @52.2297, @"longitude": @21.0122 } },
        @"events": @[ @{ @"eventTitle": L(@"Przygotowana przez nadawcę"), @"date": created } ],
    };
}

typedef enum { IRReturnToSend, IRReturnSent, IRReturnFinished } IRReturnState;

// USED means the code was used at a locker, so the parcel is on its way.
static inline IRReturnState IRReturnStateOf(NSDictionary *t) {
    NSString *s = IPStr(t, @"status");
    if ([s isEqualToString:@"NEW"] || [s isEqualToString:@"ACCEPTED"]) return IRReturnToSend;
    if ([s isEqualToString:@"USED"]) return IRReturnSent;
    return IRReturnFinished;
}

static inline NSString *IRStatusName(NSDictionary *t) {
    NSString *s = IPStr(t, @"status");
    NSDictionary *names = @{
        @"NEW":       L(@"Czeka na akceptację sklepu"),
        @"ACCEPTED":  L(@"Gotowy do nadania"),
        @"USED":      L(@"Nadany"),
        @"DELIVERED": L(@"Dostarczony do sklepu"),
        @"REJECTED":  L(@"Odrzucony przez sklep"),
        @"EXPIRED":   L(@"Kod wygasł"),
        @"CANCELED":  L(@"Anulowany"),
    };
    return (s ? names[s] : nil) ?: s ?: @"-";
}

static inline NSString *IRUsableCode(NSDictionary *t) {
    if (![IPStr(t, @"status") isEqualToString:@"ACCEPTED"]) return nil;
    return IPStr(t, @"returnCode");
}

static inline NSString *IRTitle(NSDictionary *t) {
    return IPStr(t, @"organizationName") ?: IPStr(t, @"rma") ?: L(@"Zwrot");
}

static inline BOOL IRIsDebugReturn(NSDictionary *t) {
    return [t[@"debug"] boolValue];
}

static inline NSDictionary *IRDebugReturn(void) {
    NSDateFormatter *f = [[NSDateFormatter alloc] init];
    f.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
    f.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"UTC"];
    f.dateFormat = @"yyyy-MM-dd'T'HH:mm:ss.SSS'Z'";
    NSString *(^at)(NSTimeInterval) = ^(NSTimeInterval days) {
        return [f stringFromDate:[NSDate dateWithTimeIntervalSinceNow:days * 86400]];
    };
    return @{
        @"debug": @YES,
        @"uuid": @"debug-return",
        @"status": @"ACCEPTED",
        @"returnCode": @"TEST0001",
        @"qrCode": @"TEST0001",
        @"rma": @"RMA-TEST-0001",
        @"organizationName": L(@"Sklep testowy (debug), ten kod niczego nie nada"),
        @"orderNumber": @"ZAM/2026/0001",
        @"parcelSize": @"A",
        @"returnReason": L(@"Nie pasuje"),
        @"createdDate": at(-1),
        @"acceptedDate": at(-1),
        @"expiryDate": at(13),
        @"eventLog": @[ @{ @"name": L(@"Gotowy do nadania"), @"date": at(-1) },
                        @{ @"name": L(@"Zwrot utworzony"), @"date": at(-1) } ],
    };
}
