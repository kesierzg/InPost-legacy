#import <Foundation/Foundation.h>
#import "L10n.h"

// Any field can be missing (courier parcels have no pickUpPoint, etc).

static inline NSString *IPStr(id d, NSString *key) {
    id v = [d isKindOfClass:[NSDictionary class]] ? ((NSDictionary *)d)[key] : nil;
    if ([v isKindOfClass:[NSString class]]) return [(NSString *)v length] ? v : nil;
    if ([v isKindOfClass:[NSNumber class]]) return [v stringValue];
    return nil;
}

static inline NSDictionary *IPDict(id d, NSString *key) {
    id v = [d isKindOfClass:[NSDictionary class]] ? ((NSDictionary *)d)[key] : nil;
    return [v isKindOfClass:[NSDictionary class]] ? v : nil;
}

static inline NSArray *IPArray(id d, NSString *key) {
    id v = [d isKindOfClass:[NSDictionary class]] ? ((NSDictionary *)d)[key] : nil;
    return [v isKindOfClass:[NSArray class]] ? v : nil;
}

typedef enum { IPParcelReady, IPParcelOnTheWay, IPParcelFinished } IPParcelState;

static inline IPParcelState IPParcelStateOf(NSDictionary *p) {
    NSString *s = IPStr(p, @"status") ?: @"";
    if ([s hasPrefix:@"READY_TO_PICKUP"] || [s isEqualToString:@"STACK_IN_BOX_MACHINE"] ||
        [s isEqualToString:@"STACK_IN_CUSTOMER_SERVICE_POINT"])
        return IPParcelReady;
    if ([@[@"DELIVERED", @"RETURNED_TO_SENDER", @"CANCELED", @"COLLECTED_BY_CUSTOMER",
           @"NOT_DELIVERED", @"CLAIMED"] containsObject:s])
        return IPParcelFinished;
    return IPParcelOnTheWay;
}

// Only used when the server doesn't send eventTitle.
static inline NSString *IPStatusName(NSString *s) {
    static NSDictionary *names;
    static NSString *namesLang;
    if (!names || ![namesLang isEqualToString:InPostLanguage()]) {
        namesLang = InPostLanguage();
        names = @{
            @"CONFIRMED":                   L(@"Przygotowana przez nadawcę"),
            @"DISPATCHED_BY_SENDER":        L(@"Nadana w paczkomacie"),
            @"DISPATCHED_BY_SENDER_TO_POK": L(@"Nadana w punkcie"),
            @"COLLECTED_FROM_SENDER":       L(@"Odebrana od nadawcy"),
            @"TAKEN_BY_COURIER":            L(@"Odebrana przez kuriera"),
            @"TAKEN_BY_COURIER_FROM_POK":   L(@"Odebrana z punktu"),
            @"ADOPTED_AT_SOURCE_BRANCH":    L(@"Przyjęta w oddziale"),
            @"SENT_FROM_SOURCE_BRANCH":     L(@"W trasie"),
            @"ADOPTED_AT_SORTING_CENTER":   L(@"Przyjęta w sortowni"),
            @"SENT_FROM_SORTING_CENTER":    L(@"Wysłana z sortowni"),
            @"ADOPTED_AT_TARGET_BRANCH":    L(@"Przyjęta w oddziale docelowym"),
            @"OUT_FOR_DELIVERY":            L(@"Wydana do doręczenia"),
            @"OUT_FOR_DELIVERY_TO_ADDRESS": L(@"Kurier w drodze"),
            @"READY_TO_PICKUP":             L(@"Gotowa do odbioru"),
            @"READY_TO_PICKUP_FROM_POK":    L(@"Gotowa do odbioru w punkcie"),
            @"READY_TO_PICKUP_FROM_BRANCH": L(@"Gotowa do odbioru w oddziale"),
            @"STACK_IN_BOX_MACHINE":        L(@"W paczkomacie tymczasowym"),
            @"PICKUP_TIME_EXPIRED":         L(@"Upłynął termin odbioru"),
            @"AVIZO":                       L(@"Awizo"),
            @"DELIVERED":                   L(@"Doręczona"),
            @"RETURNED_TO_SENDER":          L(@"Zwrócona do nadawcy"),
            @"CANCELED":                    L(@"Anulowana"),
        };
    }
    return names[s] ?: s;
}

static inline NSString *IPStatusText(NSDictionary *p) {
    NSArray *events = IPArray(p, @"events");
    if (events.count) {
        NSString *t = IPStr(events[0], @"eventTitle");
        if (t) return t;
    }
    NSString *s = IPStr(p, @"status");
    return s ? IPStatusName(s) : @"-";
}

static inline NSString *IPTitle(NSDictionary *p) {
    NSString *point = IPStr(IPDict(p, @"pickUpPoint"), @"name");
    NSString *sender = IPStr(IPDict(p, @"sender"), @"name");
    if (point && sender) return [NSString stringWithFormat:@"%@ · %@", point, sender];
    return point ?: sender ?: IPStr(p, @"shipmentNumber") ?: L(@"Paczka");
}

static inline NSString *IPPointAddress(NSDictionary *point) {
    NSDictionary *a = IPDict(point, @"addressDetails");
    if (!a) return nil;
    NSString *street = IPStr(a, @"street"), *no = IPStr(a, @"buildingNumber");
    NSString *line1 = street ? (no ? [NSString stringWithFormat:@"%@ %@", street, no] : street) : nil;
    NSString *pc = IPStr(a, @"postCode"), *city = IPStr(a, @"city");
    NSString *line2 = city ? (pc ? [NSString stringWithFormat:@"%@ %@", pc, city] : city) : nil;
    if (line1 && line2) return [NSString stringWithFormat:@"%@, %@", line1, line2];
    return line1 ?: line2;
}

static inline NSString *IPAddress(NSDictionary *p) {
    return IPPointAddress(IPDict(p, @"pickUpPoint"));
}

static inline BOOL IPPointCoordinate(NSDictionary *point, double *lat, double *lng) {
    NSDictionary *loc = IPDict(point, @"location");
    id la = loc[@"latitude"], lo = loc[@"longitude"];
    if (![la isKindOfClass:[NSNumber class]] || ![lo isKindOfClass:[NSNumber class]]) return NO;
    if (lat) *lat = [la doubleValue];
    if (lng) *lng = [lo doubleValue];
    return YES;
}

static inline NSString *IPDistanceText(id meters) {
    if (![meters isKindOfClass:[NSNumber class]]) return nil;
    double m = [meters doubleValue];
    if (m < 1000) return [NSString stringWithFormat:@"%.0f m", m];
    NSString *km = [NSString stringWithFormat:@"%.1f km", m / 1000.0];
    return InPostIsEnglish() ? km : [km stringByReplacingOccurrencesOfString:@"." withString:@","];
}

// Same check as the Android app. mobileCollectPossible never shows up in real responses.
static inline BOOL IPCanRemoteOpen(NSDictionary *p) {
    id collect = IPDict(p, @"operations")[@"collect"];
    return IPParcelStateOf(p) == IPParcelReady && IPStr(p, @"openCode") &&
           [collect respondsToSelector:@selector(boolValue)] && [collect boolValue];
}

static inline BOOL IPIsDebugParcel(NSDictionary *p) {
    return [p[@"debug"] respondsToSelector:@selector(boolValue)] && [p[@"debug"] boolValue];
}

static inline NSDictionary *IPDebugParcel(void) {
    NSDateFormatter *f = [[NSDateFormatter alloc] init];
    f.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
    f.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"UTC"];
    f.dateFormat = @"yyyy-MM-dd'T'HH:mm:ss.SSS'Z'";
    NSString *(^at)(NSTimeInterval) = ^(NSTimeInterval hours) {
        return [f stringFromDate:[NSDate dateWithTimeIntervalSinceNow:hours * 3600]];
    };
    return @{
        @"debug": @YES,
        @"operations": @{ @"collect": @YES },
        @"shipmentNumber": @"000000000000000000000000",
        @"shipmentType": @"parcel",
        @"status": @"READY_TO_PICKUP",
        @"statusGroup": @"DELIVERED",
        @"parcelSize": @"A",
        @"openCode": @"123456",
        @"qrCode": @"P|+48600000000|123456",
        @"storedDate": at(-2),
        @"expiryDate": at(46),
        @"pickUpPoint": @{
            @"name": @"TST01M",
            @"location": @{ @"latitude": @52.2297, @"longitude": @21.0122 },
            @"locationDescription": L(@"Paczka testowa (debug), ten kod niczego nie otworzy"),
            @"addressDetails": @{ @"street": @"Testowa", @"buildingNumber": @"1",
                                  @"postCode": @"00-001", @"city": @"Warszawa" },
        },
        @"sender": @{ @"name": @"TEST" },
        @"receiver": @{ @"phoneNumber": @{ @"prefix": @"+48", @"value": @"600000000" } },
        @"events": @[
            @{ @"eventTitle": L(@"Gotowa do odbioru"), @"date": at(-2) },
            @{ @"eventTitle": L(@"Przyjęta w oddziale docelowym"), @"date": at(-9) },
            @{ @"eventTitle": L(@"W trasie"), @"date": at(-20) },
            @{ @"eventTitle": L(@"Nadana w paczkomacie"), @"date": at(-30) },
        ],
    };
}

static inline NSString *IPPhone(NSDictionary *phone) {
    NSString *pre = IPStr(phone, @"prefix"), *val = IPStr(phone, @"value");
    if (!val) return nil;
    return pre ? [NSString stringWithFormat:@"%@ %@", pre, val] : val;
}
