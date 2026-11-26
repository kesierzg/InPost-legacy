#import "ParcelListViewController.h"
#import "ParcelDetailViewController.h"
#import "AppDelegate.h"
#import "Footer.h"
#import "InPostClient.h"
#import "Parcel.h"
#import "Theme.h"

@interface ParcelListViewController () <UIAlertViewDelegate>
@end

@implementation ParcelListViewController {
    NSArray *_sections;
    InPostFooter *_footer;
}

- (id)init {
    return [super initWithStyle:UITableViewStylePlain];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = L(@"Moje paczki");
    self.tableView.rowHeight = 64;
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(debugParcelChanged)
               name:@"InPostDebugParcelChanged" object:nil];
    [nc addObserver:self selector:@selector(reload)
               name:@"InPostParcelsChanged" object:nil];
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemRefresh
                             target:self action:@selector(reload)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithBarButtonSystemItem:UIBarButtonSystemItemAdd
                             target:self action:@selector(askForParcelNumber)];

    self.refreshControl = [[UIRefreshControl alloc] init];
    self.refreshControl.tintColor = InPostDark();
    [self.refreshControl addTarget:self action:@selector(reload)
                  forControlEvents:UIControlEventValueChanged];

    _footer = [[InPostFooter alloc] initWithTable:self.tableView fontSize:12];

    [self rebuild:[InPostClient shared].parcels];
    [self reload];
}

- (BOOL)debugParcelOn {
    return [[NSUserDefaults standardUserDefaults] boolForKey:@"inpost.debugParcel"];
}

- (void)rebuild:(NSArray *)parcels {
    NSMutableArray *ready = [NSMutableArray array], *onWay = [NSMutableArray array],
                   *done = [NSMutableArray array];
    NSArray *all = parcels ?: @[];
    if ([self debugParcelOn]) all = [@[IPDebugParcel()] arrayByAddingObjectsFromArray:all];
    for (id p in all) {
        if (![p isKindOfClass:[NSDictionary class]]) continue;
        switch (IPParcelStateOf(p)) {
            case IPParcelReady:    [ready addObject:p]; break;
            case IPParcelOnTheWay: [onWay addObject:p]; break;
            case IPParcelFinished: [done addObject:p];  break;
        }
    }
    NSMutableArray *s = [NSMutableArray array];
    if (ready.count) [s addObject:@[L(@"Do odbioru"), ready]];
    if (onWay.count) [s addObject:@[L(@"W drodze"), onWay]];
    if (done.count)  [s addObject:@[L(@"Zakończone"), done]];
    _sections = s;

    NSDate *when = [InPostClient shared].parcelsDate;
    if (!parcels) _footer.text = @"";
    else if (!parcels.count) _footer.text = L(@"Brak paczek.");
    else _footer.text = when ? [NSString stringWithFormat:L(@"Zaktualizowano: %@"), InPostFmtDate(when)] : @"";
    [self.tableView reloadData];
}

- (void)reload {
    if (!self.refreshControl.refreshing) [self.refreshControl beginRefreshing];
    [[InPostClient shared] fetchParcelsWithCompletion:^(NSArray *parcels, NSError *error) {
        [self.refreshControl endRefreshing];
        [self rebuild:parcels];
        if (!error) return;
        if (error.code == 401) {
            UIAlertView *a = [[UIAlertView alloc] initWithTitle:L(@"Sesja wygasła")
                message:L(@"Zaloguj się ponownie.") delegate:self
                cancelButtonTitle:@"OK" otherButtonTitles:nil];
            a.tag = 401;
            [a show];
            return;
        }
        _footer.text = [NSString stringWithFormat:L(@"Nie udało się odświeżyć: %@\n%@"),
                        error.localizedDescription, _footer.text];
    }];
}

#pragma mark - add a parcel by number

static const NSInteger kAddTag = 2;

- (void)askForParcelNumber {
    UIAlertView *a = [[UIAlertView alloc] initWithTitle:L(@"Dodaj paczkę")
        message:L(@"Wpisz numer przesyłki, a paczka pojawi się na liście.")
        delegate:self cancelButtonTitle:L(@"Anuluj") otherButtonTitles:L(@"Dodaj"), nil];
    a.alertViewStyle = UIAlertViewStylePlainTextInput;
    a.tag = kAddTag;
    UITextField *f = [a textFieldAtIndex:0];
    f.placeholder = L(@"Numer przesyłki");
    f.keyboardType = UIKeyboardTypeNumbersAndPunctuation;
    f.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
    f.autocorrectionType = UITextAutocorrectionTypeNo;
    [a show];
}

- (void)addParcel:(NSString *)raw {
    NSCharacterSet *junk = [[NSCharacterSet alphanumericCharacterSet] invertedSet];
    NSString *number = [[[raw componentsSeparatedByCharactersInSet:junk]
                         componentsJoinedByString:@""] uppercaseString];
    if (number.length < 6) {
        [[[UIAlertView alloc] initWithTitle:L(@"Dodaj paczkę") message:L(@"To nie wygląda na numer przesyłki.")
            delegate:nil cancelButtonTitle:@"OK" otherButtonTitles:nil] show];
        return;
    }
    self.navigationItem.rightBarButtonItem.enabled = NO;
    [[InPostClient shared] addTrackedParcel:number completion:^(NSError *error) {
        self.navigationItem.rightBarButtonItem.enabled = YES;
        if (error) {
            [[[UIAlertView alloc] initWithTitle:L(@"Nie udało się dodać paczki")
                message:error.localizedDescription delegate:nil
                cancelButtonTitle:@"OK" otherButtonTitles:nil] show];
            return;
        }
        [self reload];
    }];
}

- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (alertView.tag == kAddTag) {
        if (buttonIndex != alertView.cancelButtonIndex)
            [self addParcel:[alertView textFieldAtIndex:0].text];
        return;
    }
    if (alertView.tag == 401) {
        [[InPostClient shared] logout];
        [[AppDelegate shared] showLogin];
    }
}

- (void)debugParcelChanged {
    [self rebuild:[InPostClient shared].parcels];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - table

- (NSDictionary *)parcelAt:(NSIndexPath *)ip {
    return _sections[ip.section][1][ip.row];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { return _sections.count; }

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s {
    return [_sections[s][1] count];
}

- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)s {
    return _sections[s][0];
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:@"p"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"p"];
        cell.textLabel.font = [UIFont boldSystemFontOfSize:15];
        cell.detailTextLabel.font = [UIFont systemFontOfSize:13];
        cell.detailTextLabel.numberOfLines = 2;
    }
    NSDictionary *p = [self parcelAt:ip];
    cell.textLabel.text = IPTitle(p);
    cell.detailTextLabel.text = IPStatusText(p);

    NSString *code = IPStr(p, @"openCode");
    if (IPParcelStateOf(p) == IPParcelReady && code) {
        UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 84, 30)];
        l.text = code; l.textAlignment = NSTextAlignmentCenter;
        l.font = [UIFont fontWithName:@"Courier-Bold" size:18];
        l.textColor = InPostDark(); l.backgroundColor = InPostYellow();
        l.layer.cornerRadius = 6; l.layer.masksToBounds = YES;
        cell.accessoryView = l;
    } else {
        cell.accessoryView = nil;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    ParcelDetailViewController *d = [[ParcelDetailViewController alloc] initWithParcel:[self parcelAt:ip]];
    [self.navigationController pushViewController:d animated:YES];
}

@end
