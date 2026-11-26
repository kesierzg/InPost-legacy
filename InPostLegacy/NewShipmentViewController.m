#import "NewShipmentViewController.h"
#import "Footer.h"
#import "InPostClient.h"
#import "Parcel.h"
#import "Theme.h"
#include <math.h>

typedef enum { SecReceiver, SecLocker, SecSize, SecSender, SecPay, SecCount } ShipSection;

enum { kTagConfirm = 1, kTagBlik, kTagWait, kTagDone, kTagError, kTagCoupon, kTagCouponFail };

static const NSInteger kPollEvery = 3;     // seconds
static const NSInteger kPollTries = 60;    // about 3 minutes to approve in the bank app

static NSArray *ReceiverKeys(void) { return @[@"rFirst", @"rLast", @"rPhone", @"rEmail"]; }
static NSArray *SenderKeys(void)   { return @[@"sFirst", @"sLast", @"sEmail"]; }
static NSArray *Sizes(void)        { return @[@"A", @"B", @"C", @"D"]; }

static const NSInteger kFieldTag = 100;
static NSArray *AllKeys(void) { return [ReceiverKeys() arrayByAddingObjectsFromArray:SenderKeys()]; }
static NSString *FieldKey(UITextField *f) {
    NSInteger i = f.tag - kFieldTag;
    return (i >= 0 && i < (NSInteger)AllKeys().count) ? AllKeys()[i] : nil;
}
static UITextField *FieldIn(UITableViewCell *cell, NSString *key) {
    return (UITextField *)[cell viewWithTag:kFieldTag + [AllKeys() indexOfObject:key]];
}

static NSString *Trim(NSString *s) {
    return [s ?: @"" stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static NSString *DigitsOnly(NSString *s) {
    NSCharacterSet *non = [[NSCharacterSet decimalDigitCharacterSet] invertedSet];
    return [[s ?: @"" componentsSeparatedByCharactersInSet:non] componentsJoinedByString:@""];
}

// Prices come as numbers or strings.
static double Amount(id v) {
    if ([v isKindOfClass:[NSNumber class]] || [v isKindOfClass:[NSString class]]) return [v doubleValue];
    return NAN;
}

static NSString *FmtPrice(double v) {
    return isnan(v) ? @"-" : [[NSString stringWithFormat:@"%.2f zł", v]
                              stringByReplacingOccurrencesOfString:@"." withString:@","];
}

static BOOL PaymentFailed(NSString *status) {
    NSString *s = [status uppercaseString];
    for (NSString *bad in @[@"FAIL", @"REJECT", @"CANCEL", @"DECLIN", @"EXPIRE", @"ERROR"])
        if ([s rangeOfString:bad].location != NSNotFound) return YES;
    return NO;
}

@interface NewShipmentViewController () <UITextFieldDelegate, UIAlertViewDelegate>
@end

@implementation NewShipmentViewController {
    NSMutableDictionary *_values;
    NSMutableDictionary *_cells;      // kept so reloads don't lose what's typed
    NSDictionary *_prices;
    NSString *_pricesError;
    NSDictionary *_locker;
    NSString *_size;
    NSDictionary *_order;             // reused for a retry until the form changes
    NSInteger _pollsLeft;
    UIAlertView *_waitAlert;
    BOOL _busy;
    NSDictionary *_eligibility;
    NSString *_coupon;
    NSDictionary *_discount;
    BOOL _couponDeclined;
}

- (id)init {
    if ((self = [super initWithStyle:UITableViewStyleGrouped])) {
        _values = [NSMutableDictionary dictionary];
        _cells = [NSMutableDictionary dictionary];
        _size = @"B";
    }
    return self;
}

- (BOOL)simulated {
    return [[NSUserDefaults standardUserDefaults] boolForKey:@"inpost.debugParcel"];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = L(@"Nowa paczka");
    [self loadPrices];
    [self loadProfile];
    [self loadEligibility];
}

- (void)loadEligibility {
    if ([self simulated]) {
        _eligibility = @{ @"balance": @300,
                          @"reward": @{ @"rewardId": @1, @"price": @260, @"category": @"DEBUG",
                                        @"description": L(@"-50% na nadanie paczki (test)") } };
        [self reloadSections:@[@(SecPay)]];
        return;
    }
    // An error just means no coupon.
    [[InPostClient shared] sendDiscountEligibilityWithCompletion:^(NSDictionary *e, NSError *error) {
        _eligibility = e;
        [self reloadSections:@[@(SecPay)]];
    }];
}

- (void)loadPrices {
    if ([self simulated]) {
        _prices = @{ @"parcelA": @{ @"price": @{ @"amount": @"15.99" },
                                    @"dimensions": @{ @"height": @8, @"width": @38, @"length": @64, @"weight": @25 } },
                     @"parcelB": @{ @"price": @{ @"amount": @"16.99" },
                                    @"dimensions": @{ @"height": @19, @"width": @38, @"length": @64, @"weight": @25 } },
                     @"parcelC": @{ @"price": @{ @"amount": @"18.99" },
                                    @"dimensions": @{ @"height": @41, @"width": @38, @"length": @64, @"weight": @25 } },
                     @"parcelD": @{ @"price": @{ @"amount": @"24.99" },
                                    @"dimensions": @{ @"height": @50, @"width": @50, @"length": @80, @"weight": @30 } } };
        [self reloadSections:@[@(SecSize), @(SecPay)]];
        return;
    }
    [[InPostClient shared] fetchSendPricesWithCompletion:^(NSDictionary *service, NSError *error) {
        _prices = service;
        _pricesError = error ? error.localizedDescription : nil;
        [self reloadSections:@[@(SecSize), @(SecPay)]];
    }];
}

- (void)loadProfile {
    if ([self simulated]) return;
    [[InPostClient shared] fetchProfileWithCompletion:^(NSDictionary *profile, NSError *error) {
        NSDictionary *me = IPDict(profile, @"personal");
        NSDictionary *fill = @{ @"sFirst": IPStr(me, @"firstName") ?: @"",
                                @"sLast": IPStr(me, @"lastName") ?: @"",
                                @"sEmail": IPStr(me, @"email") ?: @"" };
        for (NSString *k in fill) {
            if ([Trim(_values[k]) length] || ![fill[k] length]) continue;
            _values[k] = fill[k];
            FieldIn(_cells[k], k).text = fill[k];
        }
    }];
}

- (void)reloadSections:(NSArray *)secs {
    NSMutableIndexSet *set = [NSMutableIndexSet indexSet];
    for (NSNumber *n in secs) [set addIndex:n.unsignedIntegerValue];
    [self.tableView reloadSections:set withRowAnimation:UITableViewRowAnimationNone];
}

- (NSDictionary *)sizeInfo:(NSString *)size {
    return IPDict(_prices, [@"parcel" stringByAppendingString:size]);
}

- (double)priceOf:(NSString *)size {
    return Amount(IPDict([self sizeInfo:size], @"price")[@"amount"]);
}

- (void)formChanged {
    _order = nil;
    _discount = nil;   // the coupon stays, it gets checked again
}

#pragma mark - InCoins coupon

- (NSInteger)balance { return [_eligibility[@"balance"] isKindOfClass:[NSNumber class]] ? [_eligibility[@"balance"] integerValue] : 0; }
- (NSDictionary *)ownedVoucher { NSDictionary *v = IPDict(_eligibility, @"voucher"); return IPStr(v, @"code") ? v : nil; }
- (NSDictionary *)reward { return IPDict(_eligibility, @"reward"); }
- (NSInteger)rewardPrice { id p = [self reward][@"price"]; return [p respondsToSelector:@selector(integerValue)] ? [p integerValue] : 0; }

- (BOOL)couponOnOffer {
    if (_couponDeclined || _coupon) return NO;
    if ([self ownedVoucher]) return YES;
    return [self reward] && [self rewardPrice] > 0 && [self balance] >= [self rewardPrice];
}

- (void)offerCoupon {
    NSDictionary *v = [self ownedVoucher];
    UIAlertView *a;
    if (v) {
        a = [[UIAlertView alloc] initWithTitle:L(@"Masz kupon InCoins")
            message:[NSString stringWithFormat:L(@"%@\n\nUżyć go do tej paczki?"),
                     IPStr(v, @"description") ?: IPStr(v, @"code")]
            delegate:self cancelButtonTitle:L(@"Nie") otherButtonTitles:L(@"Użyj kuponu"), nil];
    } else {
        NSDictionary *r = [self reward], *alert = IPDict(r, @"confirmationAlert");
        NSString *what = IPStr(r, @"description") ?: L(@"zniżka na nadanie paczki");
        a = [[UIAlertView alloc] initWithTitle:IPStr(alert, @"header") ?: L(@"Kupon za InCoins")
            message:[NSString stringWithFormat:L(@"Masz %ld InCoins. Wymienić %ld na kupon: %@?\n\n"
                                                 @"Monety zostaną pobrane od razu. Jeśli nie nadasz paczki, "
                                                 @"kupon zostanie na koncie na następny raz."),
                     (long)[self balance], (long)[self rewardPrice], what]
            delegate:self cancelButtonTitle:L(@"Nie, dziękuję") otherButtonTitles:L(@"Wymień"), nil];
    }
    a.tag = kTagCoupon;
    [a show];
}

- (void)takeCoupon {
    NSDictionary *v = [self ownedVoucher];
    if (v) { _coupon = IPStr(v, @"code"); [self validateCouponThenConfirm]; return; }
    [self setBusy:YES];
    void (^got)(NSString *, NSError *) = ^(NSString *code, NSError *error) {
        [self setBusy:NO];
        if (error) {
            [self couponFailed:[NSString stringWithFormat:L(@"Nie udało się wymienić InCoins: %@"),
                                error.localizedDescription]];
            return;
        }
        _coupon = code;
        // Claimed now, so next time it comes back as an owned voucher.
        _eligibility = @{ @"balance": @([self balance] - [self rewardPrice]),
                          @"voucher": @{ @"code": code, @"description": IPStr([self reward], @"description") ?: code } };
        [self validateCouponThenConfirm];
    };
    if ([self simulated]) { got(@"DEBUGCOUPON", nil); return; }
    [[InPostClient shared] claimReward:[self reward] email:[self v:@"sEmail"] completion:got];
}

- (void)validateCouponThenConfirm {
    NSString *price = [NSString stringWithFormat:@"%.2f", [self priceOf:_size]];
    [self setBusy:YES];
    void (^got)(NSDictionary *, NSError *) = ^(NSDictionary *d, NSError *error) {
        [self setBusy:NO];
        if (error || isnan(Amount(d[@"priceWithDiscount"]))) {
            [self couponFailed:[NSString stringWithFormat:L(@"Kupon nie zadziałał: %@"),
                                error.localizedDescription ?: L(@"Błędna odpowiedź serwera")]];
            return;
        }
        _discount = d;
        [self reloadSections:@[@(SecPay)]];
        [self confirmOrder];
    };
    if ([self simulated]) {
        double half = [self priceOf:_size] / 2;
        got(@{ @"coupon": _coupon, @"regularPrice": price,
               @"discountValue": [NSString stringWithFormat:@"%.2f", [self priceOf:_size] - half],
               @"priceWithDiscount": [NSString stringWithFormat:@"%.2f", half], @"paymentRequired": @YES }, nil);
        return;
    }
    [[InPostClient shared] validateCoupon:_coupon size:_size price:price completion:got];
}

- (void)couponFailed:(NSString *)msg {
    UIAlertView *a = [[UIAlertView alloc] initWithTitle:L(@"Kupon InCoins") message:msg delegate:self
                                      cancelButtonTitle:L(@"Anuluj") otherButtonTitles:L(@"Nadaj bez kuponu"), nil];
    a.tag = kTagCouponFail;
    [a show];
}

- (double)payablePrice {
    double d = Amount(_discount[@"priceWithDiscount"]);
    return isnan(d) ? [self priceOf:_size] : d;
}

#pragma mark - table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { return SecCount; }

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s {
    switch (s) {
        case SecReceiver: return ReceiverKeys().count;
        case SecLocker:   return 1;
        case SecSize:     return Sizes().count;
        case SecSender:   return SenderKeys().count;
        default:          return 1;
    }
}

- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)s {
    switch (s) {
        case SecReceiver: return L(@"Odbiorca");
        case SecLocker:   return L(@"Paczkomat odbiorcy");
        case SecSize:     return L(@"Gabaryt");
        case SecSender:   return L(@"Nadawca");
        default:          return nil;
    }
}

- (NSString *)tableView:(UITableView *)tv titleForFooterInSection:(NSInteger)s {
    if (s == SecSize && _pricesError)
        return [NSString stringWithFormat:L(@"Nie udało się pobrać cen: %@"), _pricesError];
    if (s != SecPay) return nil;
    NSString *note = L(@"Po opłaceniu BLIKIEM paczka pojawi się w zakładce Nadaj z kodem nadania. "
                       @"Nadasz ją w dowolnym paczkomacie.");
    if (_eligibility[@"balance"])
        note = [note stringByAppendingFormat:L(@"\n\nTwoje InCoins: %ld"), (long)[self balance]];
    if (_discount)
        note = [note stringByAppendingFormat:L(@"\n\nKupon %@: -%@"), _coupon, FmtPrice(Amount(_discount[@"discountValue"]))];
    if ([self simulated])
        note = [note stringByAppendingString:L(@"\n\nPaczka testowa jest włączona: zamówienie i płatność są "
                                               @"tylko symulowane, nic nie zostanie nadane ani pobrane.")];
    return note;
}

- (UITableViewCell *)fieldCell:(NSString *)key {
    UITableViewCell *cell = _cells[key];
    if (cell) return cell;
    cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    UITextField *f = [[UITextField alloc] initWithFrame:CGRectInset(cell.contentView.bounds, 10, 0)];
    f.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    f.contentVerticalAlignment = UIControlContentVerticalAlignmentCenter;
    f.font = [UIFont systemFontOfSize:16];
    f.tag = kFieldTag + [AllKeys() indexOfObject:key];
    f.delegate = self;
    f.returnKeyType = UIReturnKeyNext;
    f.clearButtonMode = UITextFieldViewModeWhileEditing;
    f.autocorrectionType = UITextAutocorrectionTypeNo;
    NSDictionary *placeholders = @{ @"rFirst": L(@"Imię"), @"rLast": L(@"Nazwisko"),
                                    @"rPhone": L(@"Telefon (9 cyfr)"), @"rEmail": L(@"E-mail"),
                                    @"sFirst": L(@"Imię"), @"sLast": L(@"Nazwisko"), @"sEmail": L(@"E-mail") };
    f.placeholder = placeholders[key];
    if ([key hasSuffix:@"Email"]) {
        f.keyboardType = UIKeyboardTypeEmailAddress;
        f.autocapitalizationType = UITextAutocapitalizationTypeNone;
    } else if ([key isEqualToString:@"rPhone"]) {
        f.keyboardType = UIKeyboardTypePhonePad;
        UILabel *prefix = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 40, 30)];
        prefix.text = @"+48"; prefix.font = f.font; prefix.textColor = InPostGray();
        prefix.backgroundColor = [UIColor clearColor];
        f.leftView = prefix; f.leftViewMode = UITextFieldViewModeAlways;
    } else {
        f.autocapitalizationType = UITextAutocapitalizationTypeWords;
    }
    f.text = _values[key];
    [f addTarget:self action:@selector(fieldEdited:) forControlEvents:UIControlEventEditingChanged];
    [cell.contentView addSubview:f];
    _cells[key] = cell;
    return cell;
}

- (void)fieldEdited:(UITextField *)f {
    NSString *key = FieldKey(f);
    if (key) _values[key] = f.text ?: @"";
    [self formChanged];
}

- (BOOL)textFieldShouldReturn:(UITextField *)f {
    NSArray *order = AllKeys();
    NSString *key = FieldKey(f);
    NSUInteger i = key ? [order indexOfObject:key] : NSNotFound;
    if (i != NSNotFound && i + 1 < order.count) {
        NSString *next = order[i + 1];
        NSIndexPath *ip = [ReceiverKeys() containsObject:next]
            ? [NSIndexPath indexPathForRow:[ReceiverKeys() indexOfObject:next] inSection:SecReceiver]
            : [NSIndexPath indexPathForRow:[SenderKeys() indexOfObject:next] inSection:SecSender];
        [self.tableView scrollToRowAtIndexPath:ip atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
        [FieldIn([self fieldCell:next], next) becomeFirstResponder];
    } else {
        [f resignFirstResponder];
    }
    return NO;
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    if (ip.section == SecReceiver) return [self fieldCell:ReceiverKeys()[ip.row]];
    if (ip.section == SecSender)   return [self fieldCell:SenderKeys()[ip.row]];

    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:nil];
    cell.textLabel.font = [UIFont boldSystemFontOfSize:15];
    cell.detailTextLabel.font = [UIFont systemFontOfSize:13];
    cell.detailTextLabel.numberOfLines = 2;

    if (ip.section == SecLocker) {
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        if (_locker) {
            cell.textLabel.text = IPStr(_locker, @"name");
            cell.detailTextLabel.text = IPPointAddress(_locker);
        } else {
            cell.textLabel.text = L(@"Wybierz paczkomat");
            cell.textLabel.textColor = InPostGray();
        }
    } else if (ip.section == SecSize) {
        NSString *size = Sizes()[ip.row];
        cell.textLabel.text = [NSString stringWithFormat:L(@"Gabaryt %@ · %@"), size, FmtPrice([self priceOf:size])];
        NSDictionary *d = IPDict([self sizeInfo:size], @"dimensions");
        if (d) cell.detailTextLabel.text = [NSString stringWithFormat:L(@"maks. %@ x %@ x %@ cm, do %@ kg"),
            d[@"height"] ?: @"?", d[@"width"] ?: @"?", d[@"length"] ?: @"?", d[@"weight"] ?: @"?"];
        cell.accessoryType = [size isEqualToString:_size] ? UITableViewCellAccessoryCheckmark
                                                          : UITableViewCellAccessoryNone;
    } else {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        cell.textLabel.textAlignment = NSTextAlignmentCenter;
        cell.textLabel.font = [UIFont boldSystemFontOfSize:16];
        double price = [self payablePrice];
        cell.textLabel.text = _order
            ? [NSString stringWithFormat:L(@"Zapłać BLIKIEM (%@)"), [self orderPriceText]]
            : (isnan(price) ? L(@"Nadaj i zapłać BLIKIEM")
                            : [NSString stringWithFormat:L(@"Nadaj i zapłać BLIKIEM (%@)"), FmtPrice(price)]);
        cell.textLabel.textColor = _busy ? InPostGray() : InPostDark();
    }
    InPostClearLabels(cell);
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    [self.view endEditing:YES];
    if (ip.section == SecLocker) {
        __weak NewShipmentViewController *me = self;
        TargetLockerViewController *pick = [[TargetLockerViewController alloc] initWithPicked:^(NSDictionary *point) {
            NewShipmentViewController *s = me;
            if (!s) return;
            s->_locker = point;
            [s formChanged];
            [s reloadSections:@[@(SecLocker)]];
            [s.navigationController popToViewController:s animated:YES];
        }];
        [self.navigationController pushViewController:pick animated:YES];
    } else if (ip.section == SecSize) {
        _size = Sizes()[ip.row];
        [self formChanged];
        [self reloadSections:@[@(SecSize), @(SecPay)]];
    } else if (ip.section == SecPay && !_busy) {
        [self payTapped];
    }
}

#pragma mark - ordering

- (NSString *)orderPriceText {
    NSDictionary *prices = IPDict(_order, @"prices");
    double v = Amount(prices[@"finalPrice"]);
    return FmtPrice(isnan(v) ? [self payablePrice] : v);
}

- (void)setBusy:(BOOL)busy {
    _busy = busy;
    self.navigationItem.hidesBackButton = busy;
    [self reloadSections:@[@(SecPay)]];
}

- (void)alert:(NSString *)title message:(NSString *)msg {
    [[[UIAlertView alloc] initWithTitle:title message:msg delegate:nil
                      cancelButtonTitle:@"OK" otherButtonTitles:nil] show];
}

- (NSString *)v:(NSString *)key { return Trim(_values[key]); }

- (NSString *)problem {
    if (![self v:@"rFirst"].length || ![self v:@"rLast"].length) return L(@"Podaj imię i nazwisko odbiorcy.");
    if (DigitsOnly([self v:@"rPhone"]).length != 9) return L(@"Numer telefonu odbiorcy musi mieć 9 cyfr.");
    if ([[self v:@"rEmail"] rangeOfString:@"@"].location == NSNotFound) return L(@"Podaj e-mail odbiorcy.");
    if (!_locker) return L(@"Wybierz paczkomat odbiorcy.");
    if (isnan([self priceOf:_size])) return L(@"Brak ceny dla tego gabarytu. Wróć i spróbuj ponownie.");
    if (![self v:@"sFirst"].length || ![self v:@"sLast"].length) return L(@"Podaj swoje imię i nazwisko (nadawca).");
    if ([[self v:@"sEmail"] rangeOfString:@"@"].location == NSNotFound) return L(@"Podaj swój e-mail (nadawca).");
    return nil;
}

- (void)payTapped {
    if (_order) { [self askForBlik]; return; }
    NSString *problem = [self problem];
    if (problem) { [self alert:L(@"Uzupełnij dane") message:problem]; return; }
    if (_coupon && !_discount) { [self validateCouponThenConfirm]; return; }   // size changed
    if ([self couponOnOffer]) { [self offerCoupon]; return; }
    [self confirmOrder];
}

- (void)confirmOrder {
    NSString *priceText = FmtPrice([self priceOf:_size]);
    if (_discount)
        priceText = [NSString stringWithFormat:L(@"%@ z kuponem (zamiast %@)"),
                     FmtPrice([self payablePrice]), FmtPrice([self priceOf:_size])];
    NSString *msg = [NSString stringWithFormat:L(@"Do: %@ %@, +48 %@\nPaczkomat: %@\nGabaryt %@, %@\n\n"
                                                 @"Za chwilę podasz kod BLIK."),
        [self v:@"rFirst"], [self v:@"rLast"], DigitsOnly([self v:@"rPhone"]),
        IPStr(_locker, @"name") ?: @"?", _size, priceText];
    UIAlertView *a = [[UIAlertView alloc] initWithTitle:L(@"Nadać paczkę?") message:msg delegate:self
                                      cancelButtonTitle:L(@"Anuluj") otherButtonTitles:L(@"Zamów"), nil];
    a.tag = kTagConfirm;
    [a show];
}

- (NSDictionary *)requestBody {
    NSMutableDictionary *body = [[self baseRequestBody] mutableCopy];
    // Android also keeps "price" at the regular price here.
    if (_discount) body[@"discountData"] = @{
        @"coupon": _coupon,
        @"price": IPStr(_discount, @"regularPrice") ?: body[@"price"],
        @"discountValue": IPStr(_discount, @"discountValue") ?: @"0.00",
        @"priceWithDiscount": IPStr(_discount, @"priceWithDiscount") ?: body[@"price"],
        @"freeShipment": @(![_discount[@"paymentRequired"] boolValue]) };
    return body;
}

- (NSDictionary *)baseRequestBody {
    return @{
        @"deliveryType": @"BOX_MACHINE",
        @"parcelSize": _size,
        @"price": [NSString stringWithFormat:@"%.2f", [self priceOf:_size]],
        @"sender": @{ @"firstName": [self v:@"sFirst"], @"lastName": [self v:@"sLast"],
                      @"email": [self v:@"sEmail"] },
        @"receiver": @{ @"firstName": [self v:@"rFirst"], @"lastName": [self v:@"rLast"],
                        @"email": [self v:@"rEmail"],
                        @"phoneNumber": @{ @"prefix": @"+48", @"value": DigitsOnly([self v:@"rPhone"]) } },
        @"deliveryPoint": @{ @"boxMachineName": IPStr(_locker, @"name") ?: @"" },
        @"paymentMethod": @"BLIK_CODE",
        @"destinationCountryCode": @"PL",
        @"sourceCountryCode": @"PL",
        @"currency": @"PLN",
        @"labelFormat": @"QUICK_SEND_CODE",
    };
}

- (void)createOrder {
    [self setBusy:YES];
    if ([self simulated]) {
        _order = @{ @"orderId": @"debug-order", @"shipmentNumber": @"620000000000000000000003",
                    @"prices": @{ @"finalPrice": [NSString stringWithFormat:@"%.2f", [self payablePrice]] } };
        [self setBusy:NO];
        [self askForBlik];
        return;
    }
    [[InPostClient shared] createShipment:[self requestBody] completion:^(NSDictionary *order, NSError *error) {
        _order = order;
        [self setBusy:NO];
        if (error) { [self alert:L(@"Nie udało się utworzyć przesyłki") message:error.localizedDescription]; return; }
        double final = Amount(IPDict(order, @"prices")[@"finalPrice"]);
        if (_discount && ![_discount[@"paymentRequired"] boolValue] && (isnan(final) || final <= 0)) {
            [self paid];   // free with the coupon
            return;
        }
        [self askForBlik];
    }];
}

- (void)askForBlik {
    UIAlertView *a = [[UIAlertView alloc] initWithTitle:L(@"Kod BLIK")
        message:[NSString stringWithFormat:L(@"Do zapłaty: %@\nWpisz 6-cyfrowy kod z aplikacji banku."),
                 [self orderPriceText]]
        delegate:self cancelButtonTitle:L(@"Anuluj") otherButtonTitles:L(@"Zapłać"), nil];
    a.alertViewStyle = UIAlertViewStylePlainTextInput;
    a.tag = kTagBlik;
    UITextField *f = [a textFieldAtIndex:0];
    f.keyboardType = UIKeyboardTypeNumberPad;
    f.placeholder = @"000000";
    [a show];
}

- (void)pay:(NSString *)blik {
    if (blik.length != 6) {
        [self alert:L(@"Kod BLIK") message:L(@"Kod BLIK ma 6 cyfr.")];
        [self reloadSections:@[@(SecPay)]];
        return;
    }
    [self setBusy:YES];
    void (^started)(NSError *) = ^(NSError *error) {
        if (error) {
            [self setBusy:NO];
            UIAlertView *a = [[UIAlertView alloc] initWithTitle:L(@"Płatność odrzucona")
                message:[NSString stringWithFormat:L(@"%@\n\nSpróbuj z nowym kodem BLIK."), error.localizedDescription]
                delegate:self cancelButtonTitle:L(@"Anuluj") otherButtonTitles:L(@"Nowy kod"), nil];
            a.tag = kTagError;
            [a show];
            return;
        }
        _waitAlert = [[UIAlertView alloc] initWithTitle:L(@"Potwierdź płatność")
            message:L(@"Zatwierdź płatność BLIK w aplikacji banku.") delegate:self
            cancelButtonTitle:L(@"Zamknij") otherButtonTitles:nil];
        _waitAlert.tag = kTagWait;
        [_waitAlert show];
        _pollsLeft = kPollTries;
        [self pollSoon];
    };
    if ([self simulated]) { started(nil); return; }
    [[InPostClient shared] payOrder:IPStr(_order, @"orderId") blikCode:blik completion:started];
}

- (void)pollSoon {
    __weak NewShipmentViewController *me = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, kPollEvery * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        [me poll];
    });
}

- (void)poll {
    if (!_waitAlert) return;
    if (--_pollsLeft < 0) { [self finishWaiting]; [self paymentUnknown]; return; }
    void (^got)(NSString *, NSError *) = ^(NSString *status, NSError *error) {
        if (!_waitAlert) return;
        if ([status isEqualToString:@"AUTHORIZED"]) { [self finishWaiting]; [self paid]; return; }
        if (PaymentFailed(status)) {
            [self finishWaiting];
            UIAlertView *a = [[UIAlertView alloc] initWithTitle:L(@"Płatność odrzucona")
                message:[NSString stringWithFormat:L(@"Status płatności: %@\n\nSpróbuj z nowym kodem BLIK."), status]
                delegate:self cancelButtonTitle:L(@"Anuluj") otherButtonTitles:L(@"Nowy kod"), nil];
            a.tag = kTagError;
            [a show];
            return;
        }
        [self pollSoon];
    };
    if ([self simulated]) { got(_pollsLeft < kPollTries - 1 ? @"AUTHORIZED" : @"PENDING", nil); return; }
    [[InPostClient shared] paymentStatusForOrder:IPStr(_order, @"orderId") completion:got];
}

- (void)finishWaiting {
    UIAlertView *a = _waitAlert;
    _waitAlert = nil;
    [a dismissWithClickedButtonIndex:a.cancelButtonIndex animated:YES];
    [self setBusy:NO];
}

- (void)paymentUnknown {
    [self alert:L(@"Płatność niepotwierdzona")
        message:L(@"Nie widać jeszcze potwierdzenia płatności. Jeśli została zatwierdzona, "
                  @"paczka pojawi się w zakładce Nadaj po odświeżeniu.")];
    [[NSNotificationCenter defaultCenter] postNotificationName:@"InPostSendingChanged" object:nil];
}

- (void)paid {
    NSString *number = IPStr(_order, @"shipmentNumber");
    NSString *msg = L(@"Paczka jest opłacona. Kod nadania znajdziesz w zakładce Nadaj → Do nadania.");
    if (number) msg = [msg stringByAppendingFormat:L(@"\n\nNumer przesyłki: %@"), number];
    if ([self simulated]) msg = [msg stringByAppendingString:L(@"\n\n(Symulacja: nic nie zostało nadane.)")];
    _order = nil; _discount = nil; _coupon = nil;
    UIAlertView *a = [[UIAlertView alloc] initWithTitle:L(@"Nadano!") message:msg delegate:self
                                      cancelButtonTitle:@"OK" otherButtonTitles:nil];
    a.tag = kTagDone;
    [a show];
    [[NSNotificationCenter defaultCenter] postNotificationName:@"InPostSendingChanged" object:nil];
}

- (void)alertView:(UIAlertView *)a clickedButtonAtIndex:(NSInteger)i {
    BOOL ok = (i != a.cancelButtonIndex);
    switch (a.tag) {
        case kTagConfirm: if (ok) [self createOrder]; break;
        case kTagBlik:    if (ok) [self pay:DigitsOnly([a textFieldAtIndex:0].text)];
                          else [self reloadSections:@[@(SecPay)]];
                          break;
        case kTagError:   if (ok) [self askForBlik]; break;
        case kTagCoupon:  if (ok) [self takeCoupon]; else { _couponDeclined = YES; [self confirmOrder]; } break;
        case kTagCouponFail:
            if (ok) { _couponDeclined = YES; _coupon = nil; _discount = nil; [self confirmOrder]; }
            break;
        case kTagWait:
            if (_waitAlert == a) {   // the user closed it
                _waitAlert = nil;
                [self setBusy:NO];
                [self paymentUnknown];
            }
            break;
        case kTagDone:    [self.navigationController popViewControllerAnimated:YES]; break;
    }
}

@end

#pragma mark - locker picker

@interface TargetLockerViewController () <UISearchBarDelegate>
@end

@implementation TargetLockerViewController {
    void (^_picked)(NSDictionary *);
    UISearchBar *_search;
    InPostFooter *_footer;
    NSArray *_points;
}

- (id)initWithPicked:(void (^)(NSDictionary *))picked {
    if ((self = [super initWithStyle:UITableViewStylePlain])) _picked = [picked copy];
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = L(@"Paczkomat odbiorcy");
    self.tableView.rowHeight = 60;
    _search = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 44)];
    _search.placeholder = L(@"Kod paczkomatu, miasto lub ulica");
    _search.tintColor = InPostBarColor();
    _search.autocorrectionType = UITextAutocorrectionTypeNo;
    _search.delegate = self;
    self.tableView.tableHeaderView = _search;
    _footer = [[InPostFooter alloc] initWithTable:self.tableView fontSize:13];
    _footer.text = L(@"Wpisz kod paczkomatu (np. WAW01M) albo adres i naciśnij Szukaj.");
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (!_points) [_search becomeFirstResponder];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)bar {
    NSString *q = Trim(bar.text);
    if (!q.length) return;
    [bar resignFirstResponder];
    _footer.text = L(@"Szukanie…");
    [[InPostClient shared] targetLockersMatching:q completion:^(NSArray *points, NSError *error) {
        _points = points ?: @[];
        if (error) _footer.text = [NSString stringWithFormat:L(@"Nie udało się wyszukać: %@"), error.localizedDescription];
        else _footer.text = _points.count ? @"" : L(@"Nic nie znaleziono.");
        [self.tableView reloadData];
    }];
}

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return _points.count; }

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:@"t"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"t"];
        cell.textLabel.font = [UIFont boldSystemFontOfSize:15];
        cell.detailTextLabel.font = [UIFont systemFontOfSize:13];
        cell.detailTextLabel.numberOfLines = 2;
    }
    NSDictionary *p = _points[ip.row];
    cell.textLabel.text = IPStr(p, @"name");
    NSString *addr = IPPointAddress(p), *where = IPStr(p, @"locationDescription");
    cell.detailTextLabel.text = where ? [NSString stringWithFormat:@"%@\n%@", addr ?: @"", where] : addr;
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    NSDictionary *p = _points[ip.row];
    if (![p isKindOfClass:[NSDictionary class]] || !IPStr(p, @"name")) return;
    if (_picked) _picked(p);
}

@end
