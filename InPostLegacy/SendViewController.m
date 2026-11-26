#import "SendViewController.h"
#import "AppDelegate.h"
#import "CodeHeader.h"
#import "Footer.h"
#import "InPostClient.h"
#import "ParcelDetailViewController.h"
#import "NewShipmentViewController.h"
#import "Sending.h"

static NSString * const kSent = @"s", * const kReturn = @"r";

// Hidden until tested, see Ustawienia → Testowanie.
static BOOL SendEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:@"inpost.sendEnabled"];
}

@interface SendViewController () <UIAlertViewDelegate>
@end

@implementation SendViewController {
    NSArray *_sections;
    InPostFooter *_footer;
}

- (id)init {
    return [super initWithStyle:UITableViewStylePlain];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = L(@"Nadaj");
    self.tableView.rowHeight = 64;
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(debugChanged) name:@"InPostDebugParcelChanged" object:nil];
    [nc addObserver:self selector:@selector(reload) name:@"InPostSendingChanged" object:nil];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh
                             target:self action:@selector(reload)];
    [nc addObserver:self selector:@selector(sendFeatureChanged) name:@"InPostSendFeatureChanged" object:nil];
    [self updateAddButton];

    self.refreshControl = [[UIRefreshControl alloc] init];
    self.refreshControl.tintColor = InPostDark();
    [self.refreshControl addTarget:self action:@selector(reload)
                  forControlEvents:UIControlEventValueChanged];

    _footer = [[InPostFooter alloc] initWithTable:self.tableView fontSize:12];

    [self rebuild];
    [self reload];
}

- (void)rebuild {
    InPostClient *c = [InPostClient shared];
    NSArray *sent = c.sentParcels ?: @[], *tickets = c.returnTickets ?: @[];
    if ([[NSUserDefaults standardUserDefaults] boolForKey:@"inpost.debugParcel"]) {
        sent = [@[ISDebugSentParcel()] arrayByAddingObjectsFromArray:sent];
        tickets = [@[IRDebugReturn()] arrayByAddingObjectsFromArray:tickets];
    }
    NSMutableArray *toSend = [NSMutableArray array], *onWay = [NSMutableArray array],
                   *done = [NSMutableArray array];
    for (id p in sent) {
        if (![p isKindOfClass:[NSDictionary class]]) continue;
        NSArray *row = @[kSent, p];
        if (ISToDropOff(p)) [toSend addObject:row];
        else if (IPParcelStateOf(p) == IPParcelFinished) [done addObject:row];
        else [onWay addObject:row];   // ready to pick up counts too, the receiver doesn't have it yet
    }
    for (id t in tickets) {
        if (![t isKindOfClass:[NSDictionary class]]) continue;
        NSArray *row = @[kReturn, t];
        switch (IRReturnStateOf(t)) {
            case IRReturnToSend:   [toSend addObject:row]; break;
            case IRReturnSent:     [onWay addObject:row];  break;
            case IRReturnFinished: [done addObject:row];   break;
        }
    }
    NSMutableArray *s = [NSMutableArray array];
    if (toSend.count) [s addObject:@[L(@"Do nadania"), toSend]];
    if (onWay.count)  [s addObject:@[L(@"W drodze"), onWay]];
    if (done.count)   [s addObject:@[L(@"Zakończone"), done]];
    _sections = s;

    NSString *note = SendEnabled()
        ? L(@"Nową paczkę do paczkomatu nadasz przyciskiem +. Zwroty tworzy się "
            @"w oficjalnej aplikacji InPost albo w sklepie, a kod pojawi się tutaj.")
        : L(@"Nadawanie paczek i tworzenie zwrotów nie jest jeszcze obsługiwane. "
            @"Zrób to w oficjalnej aplikacji InPost albo w sklepie, a kod pojawi się tutaj.");
    NSMutableArray *lines = [NSMutableArray array];
    if (c.sendingDate) {
        if (!sent.count && !tickets.count) [lines addObject:L(@"Brak przesyłek i zwrotów.")];
        [lines addObject:[NSString stringWithFormat:L(@"Zaktualizowano: %@"), InPostFmtDate(c.sendingDate)]];
    }
    [lines addObject:note];
    _footer.text = [lines componentsJoinedByString:@"\n\n"];
    [self.tableView reloadData];
}

- (void)reload {
    if (!self.refreshControl.refreshing) [self.refreshControl beginRefreshing];
    [[InPostClient shared] fetchSendingWithCompletion:^(NSError *error) {
        [self.refreshControl endRefreshing];
        [self rebuild];
        if (!error) return;
        if (error.code == 401) {
            UIAlertView *a = [[UIAlertView alloc] initWithTitle:L(@"Sesja wygasła")
                message:L(@"Zaloguj się ponownie.") delegate:self
                cancelButtonTitle:@"OK" otherButtonTitles:nil];
            [a show];
            return;
        }
        _footer.text = [NSString stringWithFormat:L(@"Nie udało się odświeżyć: %@\n%@"),
                        error.localizedDescription, _footer.text];
    }];
}

- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex {
    [[InPostClient shared] logout];
    [[AppDelegate shared] showLogin];
}

- (void)updateAddButton {
    self.navigationItem.rightBarButtonItem = SendEnabled()
        ? [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd
                                                        target:self action:@selector(newShipment)]
        : nil;
}

- (void)sendFeatureChanged {
    [self updateAddButton];
    [self rebuild];
    if (SendEnabled()) return;
    for (UIViewController *vc in self.navigationController.viewControllers)
        if ([vc isKindOfClass:[NewShipmentViewController class]]) {
            [self.navigationController popToViewController:self animated:NO];
            break;
        }
}

- (void)newShipment {
    if (!SendEnabled()) return;
    [self.navigationController pushViewController:[[NewShipmentViewController alloc] init] animated:YES];
}

- (void)debugChanged {
    [self rebuild];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - table

- (NSArray *)rowAt:(NSIndexPath *)ip {
    return _sections[ip.section][1][ip.row];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { return _sections.count; }

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s {
    return [_sections[s][1] count];
}

- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)s {
    return _sections[s][0];
}

static UILabel *CodeBadge(NSString *code) {
    UIFont *font = [UIFont fontWithName:@"Courier-Bold" size:16];
    CGFloat w = MIN(130, [code sizeWithFont:font].width + 16);
    UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, MAX(84, w), 30)];
    l.text = code; l.textAlignment = NSTextAlignmentCenter;
    l.font = font; l.adjustsFontSizeToFitWidth = YES; l.minimumScaleFactor = 0.5;
    l.textColor = InPostDark(); l.backgroundColor = InPostYellow();
    l.layer.cornerRadius = 6; l.layer.masksToBounds = YES;
    return l;
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:@"r"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"r"];
        cell.textLabel.font = [UIFont boldSystemFontOfSize:15];
        cell.detailTextLabel.font = [UIFont systemFontOfSize:13];
        cell.detailTextLabel.numberOfLines = 2;
    }
    NSArray *row = [self rowAt:ip];
    NSDictionary *d = row[1];
    NSString *code;
    if (row[0] == kSent) {
        cell.textLabel.text = ISTitle(d);
        cell.detailTextLabel.text = IPStatusText(d);
        code = ISDropOffCode(d);
    } else {
        cell.textLabel.text = IRTitle(d);
        NSString *status = [NSString stringWithFormat:L(@"Zwrot: %@"), IRStatusName(d)];
        NSString *order = IPStr(d, @"orderNumber");
        cell.detailTextLabel.text = order ? [NSString stringWithFormat:@"%@\n%@", status, order] : status;
        code = IRUsableCode(d);
    }
    if (code) {
        cell.accessoryView = CodeBadge(code);
    } else {
        cell.accessoryView = nil;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    NSArray *row = [self rowAt:ip];
    UIViewController *d = row[0] == kSent
        ? [[ParcelDetailViewController alloc] initWithSentParcel:row[1]]
        : [[ReturnDetailViewController alloc] initWithTicket:row[1]];
    [self.navigationController pushViewController:d animated:YES];
}

@end

#pragma mark - detail

typedef enum { RSecActions, RSecInfo, RSecEvents } ReturnSection;

@implementation ReturnDetailViewController {
    NSDictionary *_t;
    NSArray *_sections;
    NSArray *_info;
    NSArray *_events;
    InPostBrightness *_brightness;
}

- (id)initWithTicket:(NSDictionary *)ticket {
    if ((self = [super initWithStyle:UITableViewStyleGrouped])) {
        _t = ticket;
        _brightness = [[InPostBrightness alloc] init];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = L(@"Zwrot");

    NSMutableArray *info = [NSMutableArray array];
    void (^add)(NSString *, NSString *) = ^(NSString *k, NSString *v) {
        if (v.length) [info addObject:@[k, v]];
    };
    void (^addDate)(NSString *, NSString *) = ^(NSString *k, NSString *field) {
        NSDate *d = InPostParseISO(IPStr(_t, field));
        if (d) add(k, InPostFmtDate(d));
    };
    add(L(@"Status"), IRStatusName(_t));
    add(L(@"Sklep"), IPStr(_t, @"organizationName"));
    add(L(@"Zamówienie"), IPStr(_t, @"orderNumber"));
    add(L(@"Numer zwrotu"), IPStr(_t, @"rma"));
    add(L(@"Numer"), IPStr(_t, @"shipmentNumber"));
    add(L(@"Powód"), IPStr(_t, @"returnReason"));
    add(L(@"Opis"), IPStr(_t, @"description"));
    add(L(@"Rozmiar"), IPStr(_t, @"parcelSize"));
    if (IRReturnStateOf(_t) == IRReturnToSend) addDate(L(@"Nadaj do"), @"expiryDate");
    addDate(L(@"Utworzony"), @"createdDate");
    addDate(L(@"Nadany"), @"sentDate");
    addDate(L(@"Dostarczony"), @"deliveredDate");
    _info = info;
    _events = IPArray(_t, @"eventLog") ?: @[];

    NSMutableArray *secs = [NSMutableArray array];
    if (IRUsableCode(_t)) [secs addObject:@(RSecActions)];
    [secs addObject:@(RSecInfo)];
    if (_events.count) [secs addObject:@(RSecEvents)];
    _sections = secs;

    NSString *code = IRUsableCode(_t);
    NSString *qr = code ? IPStr(_t, @"qrCode") : nil;
    if (code || qr) {
        CGFloat w = self.view.bounds.size.width;
        UIView *h = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 10)];
        h.backgroundColor = [UIColor clearColor];
        CGFloat y = InPostAddCodeBlock(h, 14, L(@"KOD ZWROTU"), code, qr,
            L(@"Zeskanuj kod QR w paczkomacie albo wpisz w nim kod zwrotu. "
              @"Dotknij kodu, aby rozjaśnić ekran."),
            _brightness, @selector(toggle));
        h.frame = CGRectMake(0, 0, w, y);
        InPostClearLabels(h);
        self.tableView.tableHeaderView = h;
    }
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [_brightness restore];
}

- (ReturnSection)sectionAt:(NSInteger)s { return (ReturnSection)[_sections[s] intValue]; }

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { return _sections.count; }

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s {
    switch ([self sectionAt:s]) {
        case RSecActions: return 1;
        case RSecInfo:    return _info.count;
        case RSecEvents:  return _events.count;
    }
    return 0;
}

- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)s {
    switch ([self sectionAt:s]) {
        case RSecActions: return nil;
        case RSecInfo:    return L(@"Szczegóły");
        case RSecEvents:  return L(@"Historia");
    }
    return nil;
}

static UIFont *RValueFont(void) { return [UIFont systemFontOfSize:15]; }

- (NSString *)eventText:(NSDictionary *)e {
    return IPStr(e, @"name") ?: IPStr(e, @"type") ?: @"-";
}

- (CGFloat)tableView:(UITableView *)tv heightForRowAtIndexPath:(NSIndexPath *)ip {
    ReturnSection sec = [self sectionAt:ip.section];
    if (sec == RSecActions) return 44;
    NSString *text; CGFloat width;
    if (sec == RSecInfo) { text = _info[ip.row][1]; width = tv.bounds.size.width - 150; }
    else { text = [self eventText:_events[ip.row]]; width = tv.bounds.size.width - 60; }
    CGSize sz = [text sizeWithFont:RValueFont() constrainedToSize:CGSizeMake(width, 400)
                     lineBreakMode:NSLineBreakByWordWrapping];
    return MAX(44, sz.height + (sec == RSecInfo ? 20 : 36));
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    ReturnSection sec = [self sectionAt:ip.section];
    if (sec == RSecActions) {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
                                                       reuseIdentifier:nil];
        cell.textLabel.font = [UIFont boldSystemFontOfSize:16];
        cell.textLabel.text = L(@"Kopiuj kod zwrotu");
        return cell;
    }
    if (sec == RSecInfo) {
        UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:@"i"];
        if (!cell) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue2 reuseIdentifier:@"i"];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.detailTextLabel.numberOfLines = 0;
            cell.detailTextLabel.font = RValueFont();
        }
        cell.textLabel.text = _info[ip.row][0];
        cell.detailTextLabel.text = _info[ip.row][1];
        return cell;
    }
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:@"e"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"e"];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        cell.textLabel.numberOfLines = 0;
        cell.textLabel.font = RValueFont();
        cell.detailTextLabel.font = [UIFont systemFontOfSize:12];
    }
    NSDictionary *e = _events[ip.row];
    cell.textLabel.text = [self eventText:e];
    cell.textLabel.textColor = ip.row == 0 ? InPostDark() : InPostGray();
    cell.detailTextLabel.text = InPostFmtDate(InPostParseISO(IPStr(e, @"date")));
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    if ([self sectionAt:ip.section] != RSecActions) return;
    [UIPasteboard generalPasteboard].string = IRUsableCode(_t);
    UIAlertView *a = [[UIAlertView alloc] initWithTitle:L(@"Skopiowano")
        message:IRUsableCode(_t) delegate:nil cancelButtonTitle:@"OK" otherButtonTitles:nil];
    [a show];
}

@end
