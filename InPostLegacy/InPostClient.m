#import "InPostClient.h"
#import "L10n.h"
#import <CommonCrypto/CommonDigest.h>
#include <stdlib.h>

// Requests copy the Android app, pl.inpost.inmobile 4.24.0.
static NSString * const kApiBase      = @"https://api-inmobile-pl.easypack24.net/";
static NSString * const kAccountBase  = @"https://account.inpost-group.com/";
static NSString * const kRedirectUri  = @"https://account.inpost-group.com/callback";
static NSString * const kClientId     = @"inpost-mobile";
static NSString * const kAppId        = @"pl.inpost.inmobile";
static NSString * const kDefaultUA    =
    @"InPost-Mobile/4.24.0(42400002) (Android 14; SM-A546B; samsung a54x; pl)";

static void InPostLog(NSString *fmt, ...) {
    va_list ap; va_start(ap, fmt);
    NSString *line = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    NSString *stamped = [NSString stringWithFormat:@"%@ %@\n", [NSDate date], line];
    NSString *path = @"/tmp/inpost_net.log";
    NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:path];
    if (!fh) { [stamped writeToFile:path atomically:NO
                           encoding:NSUTF8StringEncoding error:NULL]; return; }
    [fh seekToEndOfFile];
    [fh writeData:[stamped dataUsingEncoding:NSUTF8StringEncoding]];
    [fh closeFile];
}

static NSString *Base64Url(const unsigned char *bytes, size_t len) {
    static const char tbl[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
    NSMutableString *out = [NSMutableString stringWithCapacity:(len * 4 + 2) / 3];
    for (size_t i = 0; i < len; i += 3) {
        unsigned v = bytes[i] << 16;
        if (i + 1 < len) v |= bytes[i + 1] << 8;
        if (i + 2 < len) v |= bytes[i + 2];
        [out appendFormat:@"%c%c", tbl[(v >> 18) & 63], tbl[(v >> 12) & 63]];
        if (i + 1 < len) [out appendFormat:@"%c", tbl[(v >> 6) & 63]];
        if (i + 2 < len) [out appendFormat:@"%c", tbl[v & 63]];
    }
    return out;   // unpadded, PKCE wants it that way
}

static NSString *RandomUrlToken(size_t nbytes) {
    unsigned char buf[64];
    if (nbytes > sizeof(buf)) nbytes = sizeof(buf);
    arc4random_buf(buf, nbytes);
    return Base64Url(buf, nbytes);
}

static NSString *Escape(NSString *s) {
    return CFBridgingRelease(CFURLCreateStringByAddingPercentEscapes(
        NULL, (__bridge CFStringRef)(s ?: @""), NULL,
        CFSTR("!*'();:@&=+$,/?%#[]"), kCFStringEncodingUTF8));
}

static NSString *FormEncode(NSDictionary *params) {
    NSMutableArray *parts = [NSMutableArray array];
    for (NSString *k in params)
        [parts addObject:[NSString stringWithFormat:@"%@=%@", Escape(k), Escape(params[k])]];
    return [parts componentsJoinedByString:@"&"];
}

static NSDictionary *QueryParams(NSURL *url) {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    for (NSString *pair in [url.query componentsSeparatedByString:@"&"]) {
        NSRange eq = [pair rangeOfString:@"="];
        if (eq.location == NSNotFound) continue;
        NSString *k = [[pair substringToIndex:eq.location]
                       stringByReplacingPercentEscapesUsingEncoding:NSUTF8StringEncoding];
        NSString *v = [[[pair substringFromIndex:eq.location + 1]
                        stringByReplacingOccurrencesOfString:@"+" withString:@" "]
                       stringByReplacingPercentEscapesUsingEncoding:NSUTF8StringEncoding];
        if (k && v) d[k] = v;
    }
    return d;
}

static NSError *MakeError(NSInteger code, NSString *msg) {
    return [NSError errorWithDomain:@"InPost" code:code
                           userInfo:@{NSLocalizedDescriptionKey: msg ?: L(@"Błąd")}];
}

static NSArray *CachedArray(NSString *defaultsKey, NSString *key) {
    NSData *cached = [[NSUserDefaults standardUserDefaults] dataForKey:defaultsKey];
    if (!cached.length) return nil;
    id root = [NSJSONSerialization JSONObjectWithData:cached options:0 error:NULL];
    id arr = [root isKindOfClass:[NSDictionary class]] ? root[key] : nil;
    return [arr isKindOfClass:[NSArray class]] ? arr : nil;
}

@interface InPostClient ()
@property (nonatomic, strong, readwrite) NSArray *parcels;
@property (nonatomic, strong, readwrite) NSDate  *parcelsDate;
@property (nonatomic, strong, readwrite) NSArray *sentParcels;
@property (nonatomic, strong, readwrite) NSArray *returnTickets;
@property (nonatomic, strong, readwrite) NSDate  *sendingDate;
@end

@implementation InPostClient

+ (InPostClient *)shared {
    static InPostClient *s; static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [[InPostClient alloc] init]; });
    return s;
}

- (id)init {
    if ((self = [super init])) {
        NSUserDefaults *u = [NSUserDefaults standardUserDefaults];
        // Can be changed with `defaults write` if the server starts rejecting old versions.
        NSString *ua = [u stringForKey:@"inpost.userAgent"];
        _userAgent    = ua.length ? [ua copy] : [kDefaultUA copy];
        _token        = [[u stringForKey:@"inpost.token"] copy];
        _refreshToken = [[u stringForKey:@"inpost.refresh"] copy];
        _deviceUid    = [[u stringForKey:@"inpost.deviceUid"] copy];
        if (_deviceUid.length == 0) {
            _deviceUid = [[[NSUUID UUID] UUIDString] lowercaseString];
            [u setObject:_deviceUid forKey:@"inpost.deviceUid"];
            [u synchronize];
        }
        // Cached as raw JSON because NSUserDefaults can't store NSNull.
        _parcels = CachedArray(@"inpost.parcelsJSON", @"parcels");
        if (_parcels) _parcelsDate = [u objectForKey:@"inpost.parcelsDate"];
        _sentParcels = CachedArray(@"inpost.sentJSON", @"parcels");
        _returnTickets = CachedArray(@"inpost.returnsJSON", @"tickets");
        if (_sentParcels || _returnTickets) _sendingDate = [u objectForKey:@"inpost.sendingDate"];
    }
    return self;
}

- (BOOL)isLoggedIn { return (self.token.length > 0); }

- (void)persistSession {
    NSUserDefaults *u = [NSUserDefaults standardUserDefaults];
    if (self.token) [u setObject:self.token forKey:@"inpost.token"];
    if (self.refreshToken) [u setObject:self.refreshToken forKey:@"inpost.refresh"];
    [u synchronize];
}

- (void)logout {
    self.token = nil; self.refreshToken = nil;
    self.parcels = nil; self.parcelsDate = nil;
    self.sentParcels = nil; self.returnTickets = nil; self.sendingDate = nil;
    NSUserDefaults *u = [NSUserDefaults standardUserDefaults];
    for (NSString *k in @[@"inpost.token", @"inpost.refresh",
                          @"inpost.parcelsJSON", @"inpost.parcelsDate",
                          @"inpost.sentJSON", @"inpost.returnsJSON", @"inpost.sendingDate"])
        [u removeObjectForKey:k];
    [u synchronize];
}

#pragma mark - transport

- (NSMutableURLRequest *)requestForPath:(NSString *)path method:(NSString *)method {
    NSURL *url = [NSURL URLWithString:path relativeToURL:[NSURL URLWithString:kApiBase]];
    NSMutableURLRequest *r = [NSMutableURLRequest requestWithURL:url];
    r.HTTPMethod = method;
    r.timeoutInterval = 30.0;
    r.cachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
    [r setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    [r setValue:(InPostIsEnglish() ? @"en-US" : @"pl-PL") forHTTPHeaderField:@"Accept-Language"];
    [r setValue:self.userAgent forHTTPHeaderField:@"User-Agent"];
    [r setValue:kAppId forHTTPHeaderField:@"X-App-Id"];
    [r setValue:self.deviceUid forHTTPHeaderField:@"device-uid"];
    if (self.token.length) [r setValue:[@"Bearer " stringByAppendingString:self.token]
                    forHTTPHeaderField:@"Authorization"];
    return r;
}

- (void)setJSONBody:(id)obj on:(NSMutableURLRequest *)r {
    [r setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    r.HTTPBody = [NSJSONSerialization dataWithJSONObject:obj options:0 error:NULL];
}

- (void)setFormBody:(NSDictionary *)params on:(NSMutableURLRequest *)r {
    [r setValue:@"application/x-www-form-urlencoded" forHTTPHeaderField:@"Content-Type"];
    r.HTTPBody = [FormEncode(params) dataUsingEncoding:NSUTF8StringEncoding];
}

// On 401 refreshes the token once and retries.
- (void)send:(NSURLRequest *)req
  completion:(void (^)(id json, NSData *body, NSError *err))done {
    [self send:req allowRefresh:YES completion:done];
}

- (void)send:(NSURLRequest *)req allowRefresh:(BOOL)allowRefresh
  completion:(void (^)(id json, NSData *body, NSError *err))done {
    // Bodies have codes and tokens in them, so only log the path.
    InPostLog(@"--> %@ %@ | auth=%@", req.HTTPMethod, req.URL.path,
              ([req valueForHTTPHeaderField:@"Authorization"] ? @"yes" : @"no"));
    [NSURLConnection sendAsynchronousRequest:req
                                       queue:[NSOperationQueue mainQueue]
                           completionHandler:^(NSURLResponse *resp, NSData *body, NSError *netErr) {
        NSInteger status = [resp isKindOfClass:[NSHTTPURLResponse class]]
                           ? [(NSHTTPURLResponse *)resp statusCode] : 0;
        id root = body.length ? [NSJSONSerialization JSONObjectWithData:body options:0 error:NULL] : nil;
        NSDictionary *dict = [root isKindOfClass:[NSDictionary class]] ? root : nil;
        InPostLog(@"<-- http=%ld err=%ld %@ (%lu bytes)", (long)status, (long)netErr.code,
                  req.URL.path, (unsigned long)body.length);

        BOOL unauthorized = (status == 401) ||
            // iOS 6 reports a 401 as error -1012 instead of a status code.
            (netErr && netErr.code == NSURLErrorUserCancelledAuthentication);
        if (unauthorized && allowRefresh && self.refreshToken.length) {
            [self refreshAndRetry:req completion:done];
            return;
        }
        if (unauthorized) {
            if (done) done(nil, body, MakeError(401, L(@"Sesja wygasła. Zaloguj się ponownie.")));
            return;
        }
        if (netErr) { if (done) done(nil, body, netErr); return; }

        if (status >= 400) {
            NSString *msg = nil;
            for (NSString *k in @[@"message", @"error_description", @"description", @"error"]) {
                if ([dict[k] isKindOfClass:[NSString class]] && [dict[k] length]) { msg = dict[k]; break; }
            }
            if (!msg) msg = [NSString stringWithFormat:L(@"Błąd serwera (%ld)"), (long)status];
            if (done) done(nil, body, MakeError(status, msg));
            return;
        }
        if (done) done(root, body, nil);
    }];
}

- (void)refreshAndRetry:(NSURLRequest *)req
             completion:(void (^)(id, NSData *, NSError *))done {
    [self refreshTokenThen:^(BOOL ok) {
        if (ok) {
            NSMutableURLRequest *retry = [req mutableCopy];
            [retry setValue:[@"Bearer " stringByAppendingString:self.token]
         forHTTPHeaderField:@"Authorization"];
            [self send:retry allowRefresh:NO completion:done];
        } else {
            if (done) done(nil, nil, MakeError(401, L(@"Sesja wygasła. Zaloguj się ponownie.")));
        }
    }];
}

- (void)refreshTokenThen:(void (^)(BOOL ok))done {
    NSMutableURLRequest *r = [self requestForPath:@"global/oauth2/token" method:@"POST"];
    [r setValue:nil forHTTPHeaderField:@"Authorization"];
    [self setFormBody:@{ @"client_id": kClientId,
                         @"grant_type": @"refresh_token",
                         @"refresh_token": self.refreshToken ?: @"" } on:r];
    [self send:r allowRefresh:NO completion:^(id json, NSData *body, NSError *err) {
        if (done) done(!err && [self takeTokensFrom:json]);
    }];
}

- (BOOL)takeTokensFrom:(id)json {
    if (![json isKindOfClass:[NSDictionary class]]) return NO;
    NSDictionary *d = json;
    id access  = d[@"access_token"];
    id refresh = d[@"refresh_token"];
    if (![access isKindOfClass:[NSString class]] || ![access length]) return NO;
    self.token = access;
    if ([refresh isKindOfClass:[NSString class]] && [refresh length]) self.refreshToken = refresh;
    [self persistSession];
    return YES;
}

#pragma mark - login

- (NSURL *)beginOAuth {
    NSString *verifier = RandomUrlToken(48);
    NSString *state    = RandomUrlToken(16);
    // Saved because the app may get killed while you log in on the other device.
    NSUserDefaults *u = [NSUserDefaults standardUserDefaults];
    [u setObject:verifier forKey:@"inpost.pkceVerifier"];
    [u setObject:state forKey:@"inpost.pkceState"];
    [u synchronize];

    NSData *v = [verifier dataUsingEncoding:NSASCIIStringEncoding];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(v.bytes, (CC_LONG)v.length, digest);
    NSString *challenge = Base64Url(digest, sizeof(digest));

    // Android's query plus the extra params the InPost3DS helper sends.
    NSArray *q = @[ @[@"response_type", @"code"],
                    @[@"client_id", kClientId],
                    @[@"redirect_uri", kRedirectUri],
                    @[@"scope", @"openid"],
                    @[@"code_challenge", challenge],
                    @[@"code_challenge_method", @"S256"],
                    @[@"state", state],
                    @[@"nonce", RandomUrlToken(16)],
                    @[@"response_mode", @"query"],
                    @[@"lang", (InPostIsEnglish() ? @"en-US" : @"pl-PL")],
                    @[@"theme", @"light"],
                    @[@"openEmailButtonVisible", @"false"],
                    @[@"supported_markets", @"PL,IT"] ];
    NSMutableArray *parts = [NSMutableArray array];
    for (NSArray *kv in q) [parts addObject:[NSString stringWithFormat:@"%@=%@", kv[0], Escape(kv[1])]];
    NSString *s = [NSString stringWithFormat:@"%@oauth2/authorize?%@", kAccountBase,
                   [parts componentsJoinedByString:@"&"]];
    return [NSURL URLWithString:s];
}

- (NSDictionary *)parsePayload:(NSString *)text message:(NSString **)msg {
    NSString *t = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];

    // InPost3DS helper QR
    if ([t hasPrefix:@"{"]) {
        id j = [NSJSONSerialization JSONObjectWithData:[t dataUsingEncoding:NSUTF8StringEncoding]
                                               options:0 error:NULL];
        id code = [j isKindOfClass:[NSDictionary class]] ? j[@"code"] : nil;
        id ver  = [j isKindOfClass:[NSDictionary class]] ? j[@"verifier"] : nil;
        if ([code isKindOfClass:[NSString class]] && [code length] &&
            [ver isKindOfClass:[NSString class]] && [ver length])
            return @{ @"code": code, @"verifier": ver };
        if (msg) *msg = L(@"Ten kod QR nie zawiera danych logowania.");
        return nil;
    }

    // callback URL of our own login link
    NSURL *url = [NSURL URLWithString:t];
    NSDictionary *p = url ? QueryParams(url) : nil;
    if (p[@"error"]) {
        if (msg) *msg = p[@"error_description"] ?: p[@"error"];
        return nil;
    }
    if (![p[@"code"] length]) {
        if (msg) *msg = L(@"Nie rozpoznano kodu. Zeskanuj kod QR ze strony pomocniczej "
                          @"albo adres, na którym skończyło się logowanie (…/callback?code=…).");
        return nil;
    }
    NSUserDefaults *u = [NSUserDefaults standardUserDefaults];
    NSString *ver = [u stringForKey:@"inpost.pkceVerifier"];
    NSString *state = [u stringForKey:@"inpost.pkceState"];
    if (!ver.length || (p[@"state"] && ![p[@"state"] isEqualToString:state])) {
        if (msg) *msg = L(@"Ten adres pochodzi z innego linku logowania. Wygeneruj link "
                          @"na tym telefonie i zaloguj się nim jeszcze raz.");
        return nil;
    }
    return @{ @"code": p[@"code"], @"verifier": ver };
}

- (BOOL)looksLikeLoginPayload:(NSString *)text {
    return [self parsePayload:text message:NULL] != nil;
}

- (void)loginWithPayload:(NSString *)text completion:(void (^)(NSError *))completion {
    NSString *msg = nil;
    NSDictionary *p = [self parsePayload:text message:&msg];
    if (!p) { if (completion) completion(MakeError(400, msg)); return; }

    NSMutableURLRequest *r = [self requestForPath:@"global/oauth2/token" method:@"POST"];
    [r setValue:nil forHTTPHeaderField:@"Authorization"];
    [self setFormBody:@{ @"client_id": kClientId,
                         @"grant_type": @"authorization_code",
                         @"redirect_uri": kRedirectUri,
                         @"code_verifier": p[@"verifier"],
                         @"code": p[@"code"] } on:r];
    [self send:r allowRefresh:NO completion:^(id json, NSData *body, NSError *err) {
        if (!err && ![self takeTokensFrom:json]) err = MakeError(500, L(@"Serwer nie zwrócił tokenu."));
        if (err.code == 400 || err.code == 401)
            err = MakeError(err.code, [NSString stringWithFormat:L(@"%@\n\nKod logowania ważny jest "
                @"tylko chwilę i działa raz. Zaloguj się ponownie i zeskanuj od razu."),
                err.code == 401 ? L(@"Serwer odrzucił kod logowania.") : err.localizedDescription]);
        if (!err) {
            NSUserDefaults *u = [NSUserDefaults standardUserDefaults];
            [u removeObjectForKey:@"inpost.pkceVerifier"];
            [u removeObjectForKey:@"inpost.pkceState"];
            [u synchronize];
        }
        if (completion) completion(err);
    }];
}

#pragma mark - parcels

- (void)fetchParcelsWithCompletion:(void (^)(NSArray *, NSError *))completion {
    [self send:[self requestForPath:@"v4/parcels/tracked" method:@"GET"]
    completion:^(id json, NSData *body, NSError *err) {
        id arr = [json isKindOfClass:[NSDictionary class]] ? json[@"parcels"] : nil;
        if (!err && ![arr isKindOfClass:[NSArray class]]) err = MakeError(500, L(@"Błędna odpowiedź serwera"));
        if (err) { if (completion) completion(self.parcels, err); return; }
        self.parcels = arr;
        self.parcelsDate = [NSDate date];
        [[NSUserDefaults standardUserDefaults] setObject:self.parcelsDate forKey:@"inpost.parcelsDate"];
        [self cacheBody:body key:@"inpost.parcelsJSON"];
        if (completion) completion(arr, nil);
    }];
}

- (void)cacheBody:(NSData *)body key:(NSString *)key {
    NSUserDefaults *u = [NSUserDefaults standardUserDefaults];
    [u setObject:body forKey:key];
    [u synchronize];
}

#pragma mark - sending

- (void)fetchList:(NSString *)path key:(NSString *)key
       completion:(void (^)(NSArray *list, NSData *body, NSError *err))completion {
    [self send:[self requestForPath:path method:@"GET"] completion:^(id json, NSData *body, NSError *err) {
        id arr = [json isKindOfClass:[NSDictionary class]] ? json[key] : nil;
        if (!err && ![arr isKindOfClass:[NSArray class]]) err = MakeError(500, L(@"Błędna odpowiedź serwera"));
        completion(err ? nil : arr, body, err);
    }];
}

- (void)fetchSendingWithCompletion:(void (^)(NSError *))completion {
    [self fetchList:@"v4/parcels/sent" key:@"parcels" completion:^(NSArray *sent, NSData *sentBody, NSError *err) {
        if (err) { if (completion) completion(err); return; }
        [self fetchList:@"v1/returns/tickets" key:@"tickets" completion:^(NSArray *tickets, NSData *body, NSError *err2) {
            if (err2) { if (completion) completion(err2); return; }
            self.sentParcels = sent;
            self.returnTickets = tickets;
            self.sendingDate = [NSDate date];
            [[NSUserDefaults standardUserDefaults] setObject:self.sendingDate forKey:@"inpost.sendingDate"];
            [self cacheBody:sentBody key:@"inpost.sentJSON"];
            [self cacheBody:body key:@"inpost.returnsJSON"];
            if (completion) completion(nil);
        }];
    }];
}

#pragma mark - lockers

- (void)fetchPoints:(NSString *)query completion:(void (^)(NSArray *, NSError *))completion {
    NSString *path = [@"v4/points?" stringByAppendingString:query];
    [self send:[self requestForPath:path method:@"GET"] completion:^(id json, NSData *body, NSError *err) {
        id arr = [json isKindOfClass:[NSDictionary class]] ? json[@"points"] : nil;
        if (!err && ![arr isKindOfClass:[NSArray class]]) err = MakeError(500, L(@"Błędna odpowiedź serwera"));
        if (completion) completion(err ? nil : arr, err);
    }];
}

// No maxDistance: its unit isn't known. Results come sorted by distance anyway.
- (void)lockersNearLatitude:(double)lat longitude:(double)lng
                 completion:(void (^)(NSArray *, NSError *))completion {
    [self fetchPoints:[NSString stringWithFormat:@"relativePoint=%@&filter=map&country=PL&perPage=30",
                       Escape([NSString stringWithFormat:@"%.6f,%.6f", lat, lng])]
           completion:completion];
}

- (void)lockersMatching:(NSString *)query completion:(void (^)(NSArray *, NSError *))completion {
    [self fetchPoints:[NSString stringWithFormat:@"query=%@&filter=map&country=PL&perPage=50", Escape(query)]
           completion:completion];
}

#pragma mark - remote pickup

- (void)postJSON:(NSString *)path body:(id)body completion:(void (^)(id json, NSError *err))completion {
    NSMutableURLRequest *r = [self requestForPath:path method:@"POST"];
    [self setJSONBody:body on:r];
    [self send:r completion:^(id json, NSData *data, NSError *err) {
        if (completion) completion(json, err);
    }];
}

- (void)collectValidateParcel:(NSDictionary *)parcel
                     latitude:(double)lat longitude:(double)lng accuracy:(double)acc
                   completion:(void (^)(NSString *, NSError *))completion {
    id receiver = [parcel[@"receiver"] isKindOfClass:[NSDictionary class]] ? parcel[@"receiver"][@"phoneNumber"] : nil;
    NSDictionary *phone = [receiver isKindOfClass:[NSDictionary class]] ? receiver : @{};
    NSDictionary *body = @{
        @"parcel": @{ @"shipmentNumber": parcel[@"shipmentNumber"] ?: @"",
                      @"openCode": parcel[@"openCode"] ?: @"",
                      @"receiverPhoneNumber": @{ @"prefix": phone[@"prefix"] ?: @"+48",
                                                 @"value": phone[@"value"] ?: @"" } },
        @"geoPoint": @{ @"latitude": @(lat), @"longitude": @(lng), @"accuracy": @(acc) } };
    [self postJSON:@"v2/collect/validate" body:body completion:^(id json, NSError *err) {
        id uuid = [json isKindOfClass:[NSDictionary class]] ? json[@"sessionUuid"] : nil;
        if (!err && ![uuid isKindOfClass:[NSString class]]) err = MakeError(500, L(@"Serwer nie zwrócił sesji otwarcia."));
        if (completion) completion(err ? nil : uuid, err);
    }];
}

- (void)compartmentOpen:(NSString *)session reopen:(BOOL)reopen
             completion:(void (^)(NSDictionary *, NSError *))completion {
    [self postJSON:(reopen ? @"v1/collect/compartment/reopen" : @"v1/collect/compartment/open")
              body:@{ @"sessionUuid": session ?: @"" }
        completion:^(id json, NSError *err) {
        if (completion) completion([json isKindOfClass:[NSDictionary class]] ? json : @{}, err);
    }];
}

- (void)compartmentStatus:(NSString *)session expected:(NSString *)expected
               completion:(void (^)(NSString *, NSError *))completion {
    [self postJSON:@"v1/collect/compartment/status"
              body:@{ @"sessionUuid": session ?: @"", @"expectedStatus": expected }
        completion:^(id json, NSError *err) {
        id st = [json isKindOfClass:[NSDictionary class]] ? json[@"status"] : nil;
        if (completion) completion([st isKindOfClass:[NSString class]] ? st : nil, err);
    }];
}

- (void)compartmentClosed:(NSString *)session completion:(void (^)(NSError *))completion {
    [self postJSON:@"v1/collect/compartment/closed" body:@{ @"sessionUuid": session ?: @"" }
        completion:^(id json, NSError *err) { if (completion) completion(err); }];
}

- (void)collectTerminate:(NSString *)session completion:(void (^)(NSError *))completion {
    [self postJSON:@"v1/collect/terminate" body:@{ @"sessionUuid": session ?: @"" }
        completion:^(id json, NSError *err) { if (completion) completion(err); }];
}

#pragma mark - add parcel

- (void)addTrackedParcel:(NSString *)shipmentNumber completion:(void (^)(NSError *))completion {
    [self postJSON:@"v4/parcels/observed"
              body:@{ @"shipmentNumber": shipmentNumber ?: @"", @"parcelType": @"TRACKED" }
        completion:^(id json, NSError *err) { if (completion) completion(err); }];
}

#pragma mark - send a parcel

- (void)getJSON:(NSString *)path completion:(void (^)(NSDictionary *json, NSError *err))completion {
    [self send:[self requestForPath:path method:@"GET"] completion:^(id json, NSData *body, NSError *err) {
        if (!err && ![json isKindOfClass:[NSDictionary class]]) err = MakeError(500, L(@"Błędna odpowiedź serwera"));
        if (completion) completion(err ? nil : json, err);
    }];
}

- (void)fetchProfileWithCompletion:(void (^)(NSDictionary *, NSError *))completion {
    [self getJSON:@"izi/app/shopping/v2/profile" completion:completion];
}

- (void)fetchSendPricesWithCompletion:(void (^)(NSDictionary *, NSError *))completion {
    [self getJSON:@"v2/prices/parcels?sourceCountryCode=PL" completion:^(NSDictionary *json, NSError *err) {
        id countries = json[@"countries"];
        id first = [countries isKindOfClass:[NSArray class]] && [countries count] ? countries[0] : nil;
        id service = [first isKindOfClass:[NSDictionary class]] ? first[@"boxMachineService"] : nil;
        if (!err && ![service isKindOfClass:[NSDictionary class]]) err = MakeError(500, L(@"Błędna odpowiedź serwera"));
        if (completion) completion(err ? nil : service, err);
    }];
}

- (void)targetLockersMatching:(NSString *)query completion:(void (^)(NSArray *, NSError *))completion {
    [self fetchPoints:[NSString stringWithFormat:@"query=%@&filter=c2x-target&country=PL&perPage=50", Escape(query)]
           completion:completion];
}

- (void)createShipment:(NSDictionary *)body completion:(void (^)(NSDictionary *, NSError *))completion {
    [self postJSON:@"v5/parcels" body:body completion:^(id json, NSError *err) {
        id orderId = [json isKindOfClass:[NSDictionary class]] ? json[@"orderId"] : nil;
        if (!err && ![orderId isKindOfClass:[NSString class]]) err = MakeError(500, L(@"Serwer nie zwrócił zamówienia."));
        if (completion) completion(err ? nil : json, err);
    }];
}

- (void)payOrder:(NSString *)orderId blikCode:(NSString *)code completion:(void (^)(NSError *))completion {
    [self postJSON:@"izi/app/shopping/v1/payments/blik-code"
              body:@{ @"type": @"PAYMENT", @"orderId": orderId ?: @"", @"blikCode": code ?: @"" }
        completion:^(id json, NSError *err) { if (completion) completion(err); }];
}

- (void)paymentStatusForOrder:(NSString *)orderId completion:(void (^)(NSString *, NSError *))completion {
    NSString *path = [NSString stringWithFormat:@"izi/app/shopping/v1/orders/%@/payment-details?forceRefresh=false",
                      Escape(orderId)];
    [self getJSON:path completion:^(NSDictionary *json, NSError *err) {
        id st = json[@"status"];
        if (completion) completion([st isKindOfClass:[NSString class]] ? st : nil, err);
    }];
}

#pragma mark - InCoins discount

- (void)sendDiscountEligibilityWithCompletion:(void (^)(NSDictionary *, NSError *))completion {
    [self getJSON:@"loyalty/v1/customer-rewards/vouchers/eligibility?type=SEND_PARCEL_DISCOUNT" completion:completion];
}

- (void)claimReward:(NSDictionary *)reward email:(NSString *)email
         completion:(void (^)(NSString *, NSError *))completion {
    id rid = reward[@"rewardId"];
    NSMutableDictionary *body = [NSMutableDictionary dictionary];
    body[@"rewardId"] = [rid isKindOfClass:[NSNumber class]] ? [rid stringValue] : (rid ?: @"");
    if (email.length) body[@"customerEmail"] = email;
    if ([reward[@"category"] isKindOfClass:[NSString class]]) body[@"category"] = reward[@"category"];
    NSMutableURLRequest *r = [self requestForPath:@"loyalty/v1/customer-rewards/claim" method:@"PUT"];
    [self setJSONBody:body on:r];
    [self send:r completion:^(id json, NSData *data, NSError *err) {
        id code = [json isKindOfClass:[NSDictionary class]] ? json[@"voucherCode"] : nil;
        if (!err && !([code isKindOfClass:[NSString class]] && [code length]))
            err = MakeError(500, L(@"Serwer nie zwrócił kodu kuponu."));
        if (completion) completion(err ? nil : code, err);
    }];
}

- (void)validateCoupon:(NSString *)coupon size:(NSString *)size price:(NSString *)price
            completion:(void (^)(NSDictionary *, NSError *))completion {
    NSDictionary *body = @{ @"serviceType": @"CREATE_BOX_MACHINE_PARCEL", @"parcelSize": size ?: @"",
                            @"regularPrice": price ?: @"", @"coupon": coupon ?: @"",
                            @"paymentMethod": @"BLIK_CODE",
                            @"destinationCountryCode": @"PL", @"sourceCountryCode": @"PL" };
    [self postJSON:@"v1/orders/discounts/validate" body:body completion:^(id json, NSError *err) {
        if (!err && ![json isKindOfClass:[NSDictionary class]]) err = MakeError(500, L(@"Błędna odpowiedź serwera"));
        if (completion) completion(err ? nil : json, err);
    }];
}

@end
