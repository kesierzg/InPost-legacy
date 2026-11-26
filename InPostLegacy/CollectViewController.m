#import "CollectViewController.h"
#import "InPostClient.h"
#import "Location.h"
#import "Parcel.h"
#import "Theme.h"

// Leaving at any point after validate terminates the session.

typedef enum {
    CVIntro, CVLocating, CVValidating, CVReady, CVOpening, CVOpened, CVClosed, CVFinishing, CVDone, CVError
} CVState;

@implementation CollectViewController {
    NSDictionary *_p;
    BOOL _sim;
    CVState _state;
    NSString *_session;
    NSDictionary *_opening;
    BOOL _cancelled;
    BOOL _fakeLocation;
    NSDate *_simMark;

    UILabel *_title, *_msg, *_box;
    UIActivityIndicatorView *_spin;
    UIButton *_primary, *_secondary;
}

- (id)initWithParcel:(NSDictionary *)parcel {
    if ((self = [super init])) {
        _p = parcel;
        _sim = IPIsDebugParcel(parcel);
        _fakeLocation = [[NSUserDefaults standardUserDefaults] boolForKey:@"inpost.fakeLocation"] &&
                        IPPointCoordinate(IPDict(parcel, @"pickUpPoint"), NULL, NULL);
    }
    return self;
}

- (void)loadView {
    self.view = [[UIView alloc] initWithFrame:[UIScreen mainScreen].applicationFrame];
    self.view.backgroundColor = [UIColor whiteColor];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = _sim ? L(@"Otwórz (symulacja)") : L(@"Otwórz zdalnie");
    CGFloat w = self.view.bounds.size.width, x = 20, fw = w - 40;

    _title = [[UILabel alloc] initWithFrame:CGRectMake(x, 24, fw, 30)];
    _title.font = [UIFont boldSystemFontOfSize:22]; _title.textAlignment = NSTextAlignmentCenter;
    _title.textColor = InPostDark(); _title.adjustsFontSizeToFitWidth = YES;
    [self.view addSubview:_title];

    _box = [[UILabel alloc] initWithFrame:CGRectMake(x, 66, fw, 70)];
    _box.numberOfLines = 2; _box.textAlignment = NSTextAlignmentCenter;
    _box.font = [UIFont boldSystemFontOfSize:22];
    _box.textColor = InPostDark(); _box.backgroundColor = InPostYellow();
    _box.layer.cornerRadius = 10; _box.layer.masksToBounds = YES;
    _box.hidden = YES;
    [self.view addSubview:_box];

    _msg = [[UILabel alloc] initWithFrame:CGRectMake(x, 150, fw, 120)];
    _msg.numberOfLines = 0; _msg.textAlignment = NSTextAlignmentCenter;
    _msg.font = [UIFont systemFontOfSize:15]; _msg.textColor = InPostDark();
    [self.view addSubview:_msg];

    _spin = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
    _spin.center = CGPointMake(w / 2, 290); _spin.hidesWhenStopped = YES;
    [self.view addSubview:_spin];

    CGFloat by = self.view.bounds.size.height - 124;
    _primary = InPostButton(CGRectMake(x, by, fw, 48), @"", YES);
    _primary.autoresizingMask = UIViewAutoresizingFlexibleTopMargin;
    [_primary addTarget:self action:@selector(primaryTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_primary];
    _secondary = InPostButton(CGRectMake(x, by + 58, fw, 42), @"", NO);
    _secondary.autoresizingMask = UIViewAutoresizingFlexibleTopMargin;
    [_secondary addTarget:self action:@selector(secondaryTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_secondary];

    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc]
        initWithTitle:L(@"Anuluj") style:UIBarButtonItemStyleBordered target:self action:@selector(cancel)];
    [self go:CVIntro];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    // Don't let auto-lock kill the polling while you're at the locker.
    [UIApplication sharedApplication].idleTimerDisabled = YES;
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [UIApplication sharedApplication].idleTimerDisabled = NO;
}

#pragma mark - UI per state

- (void)setPrimary:(NSString *)p secondary:(NSString *)s {
    [_primary setTitle:p forState:UIControlStateNormal];  _primary.hidden = (p == nil);
    [_secondary setTitle:s forState:UIControlStateNormal]; _secondary.hidden = (s == nil);
}

- (NSString *)compartmentText {
    NSDictionary *c = IPDict(_opening, @"compartment");
    NSDictionary *l = IPDict(c, @"location");
    NSMutableArray *parts = [NSMutableArray array];
    NSString *side = IPStr(l, @"side");
    if (side) {
        NSString *u = [side uppercaseString];
        [parts addObject:[NSString stringWithFormat:L(@"Strona %@"),
            [u hasPrefix:@"L"] ? L(@"lewa") : [u hasPrefix:@"R"] || [u hasPrefix:@"P"] ? L(@"prawa") : side]];
    }
    if (IPStr(l, @"column")) [parts addObject:[NSString stringWithFormat:L(@"Kolumna %@"), IPStr(l, @"column")]];
    if (IPStr(l, @"row"))    [parts addObject:[NSString stringWithFormat:L(@"Rząd %@"), IPStr(l, @"row")]];
    NSString *where = [parts componentsJoinedByString:@" · "];
    NSString *name = IPStr(c, @"name");
    if (name && where.length) return [NSString stringWithFormat:L(@"Skrytka %@\n%@"), name, where];
    if (name) return [NSString stringWithFormat:L(@"Skrytka %@"), name];
    return where.length ? where : L(@"Skrytka otwarta");
}

- (void)go:(CVState)s {
    _state = s;
    NSString *point = IPStr(IPDict(_p, @"pickUpPoint"), @"name") ?: L(@"paczkomat");
    BOOL busy = (s == CVLocating || s == CVValidating || s == CVOpening || s == CVOpened || s == CVFinishing);
    if (busy) [_spin startAnimating]; else [_spin stopAnimating];
    BOOL canCancel = (s == CVIntro || s == CVLocating || s == CVValidating || s == CVReady);
    self.navigationItem.leftBarButtonItem.enabled = canCancel;
    self.navigationItem.hidesBackButton = YES;
    _box.hidden = !(s == CVOpened || s == CVClosed);
    _msg.textColor = InPostDark();

    switch (s) {
        case CVIntro:
            _title.text = point;
            _msg.text = [NSString stringWithFormat:@"%@\n\n%@%@", IPAddress(_p) ?: @"",
                         _fakeLocation
                           ? L(@"Skrytka otworzy się naprawdę. Udawana lokalizacja: wysyłana jest pozycja "
                               @"paczkomatu, nie Twoja. Jeśli nie stoisz przy nim, paczkę może zabrać ktoś inny.")
                           : L(@"Skrytka otworzy się naprawdę. Stań przy paczkomacie, aplikacja sprawdzi "
                               @"Twoją lokalizację."),
                         _sim ? L(@"\n\n(Paczka testowa: wszystko jest symulowane, nic się nie otworzy.)") : @""];
            if (_fakeLocation) _msg.textColor = [UIColor colorWithRed:0.75 green:0.35 blue:0 alpha:1];
            [self setPrimary:(_fakeLocation ? L(@"Dalej") : L(@"Jestem przy paczkomacie")) secondary:nil];
            break;
        case CVLocating:
            _title.text = L(@"Lokalizacja…");
            _msg.text = L(@"Ustalanie Twojej pozycji.");
            [self setPrimary:nil secondary:nil];
            break;
        case CVValidating:
            _title.text = L(@"Sprawdzanie…");
            _msg.text = L(@"Łączenie z paczkomatem.");
            [self setPrimary:nil secondary:nil];
            break;
        case CVReady:
            _title.text = L(@"Gotowe do otwarcia");
            _msg.text = [NSString stringWithFormat:L(@"Po naciśnięciu przycisku otworzy się skrytka z Twoją "
                                                     @"paczką w paczkomacie %@."), point];
            [self setPrimary:L(@"Otwórz skrytkę") secondary:nil];
            break;
        case CVOpening:
            _title.text = L(@"Otwieranie…");
            _msg.text = L(@"Za chwilę skrytka się otworzy.");
            [self setPrimary:nil secondary:nil];
            break;
        case CVOpened:
            _title.text = L(@"Skrytka otwarta");
            _box.text = [self compartmentText];
            _msg.text = L(@"Wyjmij paczkę i zamknij drzwiczki.");
            [self setPrimary:nil secondary:nil];
            break;
        case CVClosed:
            _title.text = L(@"Drzwiczki zamknięte");
            _msg.text = L(@"Masz paczkę? Jeśli nie zdążyłeś jej wyjąć, otwórz skrytkę ponownie.");
            [self setPrimary:L(@"Mam paczkę") secondary:L(@"Otwórz ponownie")];
            break;
        case CVFinishing:
            _title.text = L(@"Kończenie…");
            _msg.text = @"";
            [self setPrimary:nil secondary:nil];
            break;
        case CVDone:
            _title.text = L(@"Paczka odebrana");
            _msg.text = L(@"Dziękujemy!");
            [self setPrimary:L(@"Zamknij") secondary:nil];
            break;
        case CVError:
            _title.text = L(@"Nie udało się");
            _msg.textColor = [UIColor redColor];
            [self setPrimary:L(@"Zamknij") secondary:nil];
            break;
    }
    InPostClearLabels(self.view);
}

- (void)fail:(NSString *)message {
    if (_cancelled) return;
    [self terminateQuietly];
    [self go:CVError];
    _msg.text = message;
    _msg.textColor = [UIColor redColor];
}

#pragma mark - actions

- (void)primaryTapped {
    switch (_state) {
        case CVIntro:  [self locate]; break;
        case CVReady:  [self openCompartment:NO]; break;
        case CVClosed: [self finishPickup]; break;
        case CVDone:   [self close:YES]; break;
        case CVError:  [self close:NO]; break;
        default: break;
    }
}

- (void)secondaryTapped {
    if (_state == CVClosed) [self openCompartment:YES];
}

- (void)cancel {
    _cancelled = YES;
    [self terminateQuietly];
    [self close:NO];
}

- (void)close:(BOOL)pickedUp {
    _cancelled = YES;
    [NSObject cancelPreviousPerformRequestsWithTarget:self];
    [self dismissViewControllerAnimated:YES completion:nil];
    if (self.onFinish) self.onFinish(pickedUp);
}

#pragma mark - flow

- (void)locate {
    if (_fakeLocation) {
        double lat, lng;
        IPPointCoordinate(IPDict(_p, @"pickUpPoint"), &lat, &lng);
        [self validateAt:[[CLLocation alloc] initWithCoordinate:CLLocationCoordinate2DMake(lat, lng)
                                                        altitude:0 horizontalAccuracy:15
                                                verticalAccuracy:-1 timestamp:[NSDate date]]];
        return;
    }
    [self go:CVLocating];
    [InPostLocation fetchWithTimeout:20 goodAccuracy:50 completion:^(CLLocation *loc, NSError *err) {
        if (_cancelled) return;
        if (!loc && !_sim) { [self fail:err.localizedDescription]; return; }
        [self validateAt:loc];
    }];
}

- (void)validateAt:(CLLocation *)loc {
    [self go:CVValidating];
    if (_sim) {
        [self after:1.0 do:^{ _session = @"SIMULATED"; [self go:CVReady]; }];
        return;
    }
    [[InPostClient shared] collectValidateParcel:_p
                                        latitude:loc.coordinate.latitude longitude:loc.coordinate.longitude
                                        accuracy:loc.horizontalAccuracy
                                      completion:^(NSString *uuid, NSError *err) {
        if (_cancelled) return;
        if (err) { [self fail:err.localizedDescription]; return; }
        _session = uuid;
        [self go:CVReady];
    }];
}

- (void)openCompartment:(BOOL)reopen {
    [self go:CVOpening];
    void (^opened)(NSDictionary *, NSError *) = ^(NSDictionary *resp, NSError *err) {
        if (_cancelled) return;
        if (err) { [self fail:err.localizedDescription]; return; }
        if (!reopen || IPDict(resp, @"compartment")) _opening = resp;
        NSTimeInterval wait = [self ms:@"openCompartmentWaitingTime" fallback:30];
        [self poll:@"OPENED" deadline:[NSDate dateWithTimeIntervalSinceNow:wait] then:^(NSString *st) {
            if (![st isEqualToString:@"OPENED"]) {
                [self fail:[NSString stringWithFormat:L(@"Skrytka się nie otworzyła (%@). "
                              @"Spróbuj ponownie albo odbierz paczkę kodem."), st ?: L(@"brak odpowiedzi")]];
                return;
            }
            [self go:CVOpened];
            NSTimeInterval act = [self ms:@"actionTime" fallback:180];
            [self poll:@"CLOSED" deadline:[NSDate dateWithTimeIntervalSinceNow:act] then:^(NSString *st2) {
                // The server times out the session, but still ask what happened.
                [self go:CVClosed];
                NSTimeInterval confirm = [self ms:@"confirmActionTime" fallback:60];
                [self performSelector:@selector(finishPickup) withObject:nil afterDelay:confirm];
            }];
        }];
    };
    if (_sim) {
        _simMark = [NSDate date];
        [self after:0.8 do:^{
            opened(@{ @"compartment": @{ @"name": @"2R4",
                                        @"location": @{ @"side": @"R", @"column": @"2", @"row": @"4" } },
                      @"openCompartmentWaitingTime": @15000, @"actionTime": @60000,
                      @"confirmActionTime": @20000 }, nil);
        }];
        return;
    }
    [[InPostClient shared] compartmentOpen:_session reopen:reopen completion:opened];
}

- (NSTimeInterval)ms:(NSString *)key fallback:(NSTimeInterval)fallback {
    id v = _opening[key];
    double ms = [v respondsToSelector:@selector(doubleValue)] ? [v doubleValue] : 0;
    return ms > 0 ? ms / 1000.0 : fallback;
}

- (void)poll:(NSString *)expected deadline:(NSDate *)deadline then:(void (^)(NSString *status))done {
    if (_cancelled) return;
    if (_sim) {
        NSTimeInterval since = -[_simMark timeIntervalSinceNow];
        BOOL reached = [expected isEqualToString:@"OPENED"] ? since > 2 : since > 6;
        if (reached) { _simMark = [NSDate date]; done(expected); return; }
        [self after:1.0 do:^{ [self poll:expected deadline:deadline then:done]; }];
        return;
    }
    [[InPostClient shared] compartmentStatus:_session expected:expected completion:^(NSString *st, NSError *err) {
        if (_cancelled) return;
        BOOL terminal = [st isEqualToString:expected] || [st isEqualToString:@"TIMEOUT"] ||
                        [st isEqualToString:@"FAILED"];
        if (terminal) { done(st); return; }
        if (err && err.code >= 400) { [self fail:err.localizedDescription]; return; }
        if ([deadline timeIntervalSinceNow] <= 0) { done(st ?: @"TIMEOUT"); return; }
        [self after:1.0 do:^{ [self poll:expected deadline:deadline then:done]; }];
    }];
}

- (void)finishPickup {
    if (_state != CVClosed || _cancelled) return;
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(finishPickup) object:nil];
    [self go:CVFinishing];
    if (_sim) { [self after:0.8 do:^{ [self go:CVDone]; }]; return; }
    NSString *session = _session;
    [[InPostClient shared] compartmentClosed:session completion:^(NSError *err) {
        [[InPostClient shared] collectTerminate:session completion:^(NSError *err2) {
            _session = nil;
            if (!_cancelled) [self go:CVDone];
        }];
    }];
}

- (void)terminateQuietly {
    if (!_session || _sim) { _session = nil; return; }
    [[InPostClient shared] collectTerminate:_session completion:nil];
    _session = nil;
}

- (void)after:(NSTimeInterval)t do:(void (^)(void))block {
    // double -> int64 needs ___fixdfdi, which armv7 doesn't have here.
    int64_t ns = (int64_t)(int32_t)(t * 1000) * (int64_t)NSEC_PER_MSEC;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, ns), dispatch_get_main_queue(), ^{
        if (!_cancelled) block();
    });
}

@end
