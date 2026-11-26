#import "ParcelDetailViewController.h"
#import "CodeHeader.h"
#import "CollectViewController.h"
#import "Maps.h"
#import "Sending.h"
#import "Theme.h"
#import <MessageUI/MessageUI.h>

typedef enum { SecActions, SecInfo, SecEvents } DetailSection;
typedef enum { ActShare, ActNavigate } DetailAction;

@interface ParcelDetailViewController () <UIActionSheetDelegate, MFMessageComposeViewControllerDelegate>
@end

@implementation ParcelDetailViewController {
    NSDictionary *_p;
    BOOL _sent;          // our own shipment, not one to pick up
    NSArray *_sections;
    NSArray *_actions;
    NSArray *_info;
    NSArray *_events;
    InPostBrightness *_brightness;
}

- (id)initWithParcel:(NSDictionary *)parcel {
    if ((self = [super initWithStyle:UITableViewStyleGrouped])) {
        _p = parcel;
        _brightness = [[InPostBrightness alloc] init];
    }
    return self;
}

- (id)initWithSentParcel:(NSDictionary *)parcel {
    if ((self = [self initWithParcel:parcel])) _sent = YES;
    return self;
}

- (NSDictionary *)lockerPoint {
    return IPDict(_p, _sent ? @"dropOffPoint" : @"pickUpPoint");
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = _sent ? L(@"Przesyłka") : L(@"Paczka");
    _info = _sent ? [self sentInfo] : [self receivedInfo];
    _events = IPArray(_p, @"events") ?: @[];

    NSMutableArray *acts = [NSMutableArray array];
    if (!_sent && IPParcelStateOf(_p) == IPParcelReady && IPStr(_p, @"openCode")) [acts addObject:@(ActShare)];
    BOOL goThere = _sent ? ISToDropOff(_p) : (IPParcelStateOf(_p) != IPParcelFinished);
    if (goThere && IPPointCoordinate([self lockerPoint], NULL, NULL)) [acts addObject:@(ActNavigate)];
    _actions = acts;

    NSMutableArray *secs = [NSMutableArray array];
    if (_actions.count) [secs addObject:@(SecActions)];
    [secs addObject:@(SecInfo)];
    if (_events.count) [secs addObject:@(SecEvents)];
    _sections = secs;

    if (_sent) [self buildSentHeader];
    else [self buildHeader];
}

- (NSArray *)sentInfo {
    NSMutableArray *info = [NSMutableArray array];
    void (^add)(NSString *, NSString *) = ^(NSString *k, NSString *v) {
        if (v.length) [info addObject:@[k, v]];
    };
    add(L(@"Status"), IPStatusText(_p));
    add(L(@"Numer"), IPStr(_p, @"shipmentNumber"));
    NSDictionary *receiver = IPDict(_p, @"receiver");
    add(L(@"Odbiorca"), IPStr(receiver, @"name"));
    add(L(@"Telefon"), IPPhone(IPDict(receiver, @"phoneNumber")));
    if (ISToDropOff(_p)) add(L(@"Nadaj w"), IPStr([self lockerPoint], @"name"));
    add(L(@"Do paczkomatu"), IPStr(IPDict(_p, @"pickUpPoint"), @"name"));
    add(L(@"Adres"), IPAddress(_p));
    add(L(@"Rozmiar"), IPStr(_p, @"parcelSize"));
    NSDate *picked = InPostParseISO(IPStr(_p, @"pickUpDate"));
    if (picked && IPParcelStateOf(_p) == IPParcelFinished) add(L(@"Odebrana"), InPostFmtDate(picked));
    return info;
}

- (NSArray *)receivedInfo {
    NSMutableArray *info = [NSMutableArray array];
    void (^add)(NSString *, NSString *) = ^(NSString *k, NSString *v) {
        if (v.length) [info addObject:@[k, v]];
    };
    add(L(@"Status"), IPStatusText(_p));
    add(L(@"Numer"), IPStr(_p, @"shipmentNumber"));
    NSDictionary *point = IPDict(_p, @"pickUpPoint");
    add(L(@"Paczkomat"), IPStr(point, @"name"));
    add(L(@"Adres"), IPAddress(_p));
    add(L(@"Gdzie"), IPStr(point, @"locationDescription"));
    add(L(@"Nadawca"), IPStr(IPDict(_p, @"sender"), @"name"));
    if (IPParcelStateOf(_p) == IPParcelReady) {
        NSDate *exp = InPostParseISO(IPStr(_p, @"expiryDate"));
        if (exp) add(L(@"Odbierz do"), InPostFmtDate(exp));
    }
    NSDate *stored = InPostParseISO(IPStr(_p, @"storedDate"));
    if (stored) add(L(@"W punkcie od"), InPostFmtDate(stored));
    NSDate *picked = InPostParseISO(IPStr(_p, @"pickUpDate"));
    if (picked && IPParcelStateOf(_p) == IPParcelFinished) add(L(@"Odebrana"), InPostFmtDate(picked));
    add(L(@"Telefon"), IPPhone(IPDict(IPDict(_p, @"receiver"), @"phoneNumber")));
    add(L(@"Rozmiar"), IPStr(_p, @"parcelSize"));
    NSDictionary *cod = IPDict(_p, @"cod");
    if (IPStr(cod, @"price"))
        add(L(@"Pobranie"), [NSString stringWithFormat:L(@"%@ zł%@"), IPStr(cod, @"price"),
                          [cod[@"paid"] boolValue] ? L(@" (opłacone)") : @""]);
    return info;
}

- (void)buildSentHeader {
    NSString *code = ISDropOffCode(_p);
    NSString *qr = ISToDropOff(_p) ? IPStr(_p, @"qrCode") : nil;
    if (!code && !qr) return;
    CGFloat w = self.view.bounds.size.width;
    UIView *h = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 10)];
    h.backgroundColor = [UIColor clearColor];
    CGFloat y = InPostAddCodeBlock(h, 14, L(@"KOD NADANIA"), code, qr,
        L(@"Zeskanuj kod QR w paczkomacie albo wpisz w nim kod nadania. "
          @"Dotknij kodu, aby rozjaśnić ekran."),
        _brightness, @selector(toggle));
    h.frame = CGRectMake(0, 0, w, y);
    InPostClearLabels(h);
    self.tableView.tableHeaderView = h;
}

- (void)buildHeader {
    NSString *code = IPStr(_p, @"openCode");
    NSString *qr = IPStr(_p, @"qrCode");
    if (IPParcelStateOf(_p) != IPParcelReady || (!code && !qr)) return;

    CGFloat w = self.view.bounds.size.width;
    UIView *h = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 10)];
    h.backgroundColor = [UIColor clearColor];
    CGFloat y = InPostAddCodeBlock(h, 14, L(@"KOD ODBIORU"), code, qr,
        L(@"Zeskanuj kod QR w paczkomacie albo wpisz numer telefonu i kod odbioru. "
          @"Dotknij kodu, aby rozjaśnić ekran."),
        _brightness, @selector(toggle));
    if (IPCanRemoteOpen(_p)) {
        UIButton *open = InPostButton(CGRectMake(20, y + 4, w - 40, 46),
                                      IPIsDebugParcel(_p) ? L(@"Otwórz zdalnie (symulacja)") : L(@"Otwórz zdalnie"), YES);
        [open addTarget:self action:@selector(remoteOpen) forControlEvents:UIControlEventTouchUpInside];
        [h addSubview:open];
        y += 58;
    }
    h.frame = CGRectMake(0, 0, w, y);
    InPostClearLabels(h);
    self.tableView.tableHeaderView = h;
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [_brightness restore];
}

#pragma mark - actions

- (void)remoteOpen {
    CollectViewController *c = [[CollectViewController alloc] initWithParcel:_p];
    c.onFinish = ^(BOOL pickedUp) {
        if (pickedUp) {
            [[NSNotificationCenter defaultCenter] postNotificationName:@"InPostParcelsChanged" object:nil];
            [self.navigationController popViewControllerAnimated:NO];
        }
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:c];
    [self presentViewController:nav animated:YES completion:nil];
}

- (NSString *)shareText {
    NSMutableString *s = [NSMutableString stringWithFormat:L(@"Kod odbioru paczki InPost: %@"), IPStr(_p, @"openCode")];
    NSString *phone = IPPhone(IPDict(IPDict(_p, @"receiver"), @"phoneNumber"));
    // The locker asks for the phone number together with the code.
    if (phone) [s appendFormat:L(@"\nNumer telefonu: %@"), phone];
    NSString *point = IPStr(IPDict(_p, @"pickUpPoint"), @"name");
    if (point) [s appendFormat:L(@"\nPaczkomat: %@%@"), point,
                IPAddress(_p) ? [NSString stringWithFormat:@" (%@)", IPAddress(_p)] : @""];
    NSDate *exp = InPostParseISO(IPStr(_p, @"expiryDate"));
    if (exp) [s appendFormat:L(@"\nOdbierz do: %@"), InPostFmtDate(exp)];
    return s;
}

- (void)share {
    UIActionSheet *a = [[UIActionSheet alloc] initWithTitle:L(@"Udostępnij kod odbioru") delegate:self
        cancelButtonTitle:nil destructiveButtonTitle:nil otherButtonTitles:L(@"Kopiuj kod"), nil];
    if ([MFMessageComposeViewController canSendText]) [a addButtonWithTitle:L(@"Wyślij SMS-em")];
    a.cancelButtonIndex = [a addButtonWithTitle:L(@"Anuluj")];
    [a showInView:self.view];
}

- (void)actionSheet:(UIActionSheet *)a clickedButtonAtIndex:(NSInteger)i {
    if (i == a.cancelButtonIndex) return;
    NSString *t = [a buttonTitleAtIndex:i];
    if ([t isEqualToString:L(@"Kopiuj kod")]) {
        [UIPasteboard generalPasteboard].string = IPStr(_p, @"openCode");
    } else if ([t isEqualToString:L(@"Wyślij SMS-em")]) {
        MFMessageComposeViewController *m = [[MFMessageComposeViewController alloc] init];
        m.messageComposeDelegate = self;
        m.body = [self shareText];
        [self presentViewController:m animated:YES completion:nil];
    }
}

- (void)messageComposeViewController:(MFMessageComposeViewController *)c
                 didFinishWithResult:(MessageComposeResult)result {
    [c dismissViewControllerAnimated:YES completion:nil];
}

- (void)navigate {
    NSDictionary *point = [self lockerPoint];
    double lat, lng;
    if (IPPointCoordinate(point, &lat, &lng)) InPostNavigateTo(lat, lng, IPStr(point, @"name") ?: @"Paczkomat");
}

#pragma mark - table

- (DetailSection)sectionAt:(NSInteger)s { return (DetailSection)[_sections[s] intValue]; }

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { return _sections.count; }

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s {
    switch ([self sectionAt:s]) {
        case SecActions: return _actions.count;
        case SecInfo:    return _info.count;
        case SecEvents:  return _events.count;
    }
    return 0;
}

- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)s {
    switch ([self sectionAt:s]) {
        case SecActions: return nil;
        case SecInfo:    return L(@"Szczegóły");
        case SecEvents:  return L(@"Historia");
    }
    return nil;
}

static UIFont *ValueFont(void) { return [UIFont systemFontOfSize:15]; }

- (CGFloat)tableView:(UITableView *)tv heightForRowAtIndexPath:(NSIndexPath *)ip {
    DetailSection sec = [self sectionAt:ip.section];
    if (sec == SecActions) return 44;
    NSString *text; CGFloat width;
    if (sec == SecInfo) { text = _info[ip.row][1]; width = tv.bounds.size.width - 150; }
    else { text = IPStr(_events[ip.row], @"eventTitle") ?: @""; width = tv.bounds.size.width - 60; }
    CGSize sz = [text sizeWithFont:ValueFont() constrainedToSize:CGSizeMake(width, 400)
                     lineBreakMode:NSLineBreakByWordWrapping];
    return MAX(44, sz.height + (sec == SecInfo ? 20 : 36));
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    DetailSection sec = [self sectionAt:ip.section];
    if (sec == SecActions) {
        UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:@"a"];
        if (!cell) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"a"];
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
            cell.textLabel.font = [UIFont boldSystemFontOfSize:16];
        }
        cell.textLabel.text = [_actions[ip.row] intValue] == ActShare ? L(@"Udostępnij kod odbioru")
                                                                      : L(@"Nawiguj do paczkomatu");
        return cell;
    }
    if (sec == SecInfo) {
        UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:@"i"];
        if (!cell) {
            cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue2 reuseIdentifier:@"i"];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            cell.detailTextLabel.numberOfLines = 0;
            cell.detailTextLabel.font = ValueFont();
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
        cell.textLabel.font = ValueFont();
        cell.detailTextLabel.font = [UIFont systemFontOfSize:12];
    }
    NSDictionary *e = _events[ip.row];
    cell.textLabel.text = IPStr(e, @"eventTitle") ?: IPStr(e, @"eventCode") ?: @"-";
    cell.textLabel.textColor = ip.row == 0 ? InPostDark() : InPostGray();
    cell.detailTextLabel.text = InPostFmtDate(InPostParseISO(IPStr(e, @"date")));
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    if ([self sectionAt:ip.section] != SecActions) return;
    if ([_actions[ip.row] intValue] == ActShare) [self share];
    else [self navigate];
}

@end
