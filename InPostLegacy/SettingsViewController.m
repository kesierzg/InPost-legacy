#import "SettingsViewController.h"
#import "AppDelegate.h"
#import "InPostClient.h"
#import "Theme.h"

enum { SecTheme, SecLanguage, SecLocation, SecDebug, SecAbout, SecAccount, SecCount };

// "" follows the iPhone's language
static NSString * const kLanguages[] = { @"", @"pl", @"en" };

@interface SettingsViewController () <UIActionSheetDelegate>
@end

// Stays visible while a switch is on so it can always be turned off.
static BOOL DebugVisible(void) {
    NSUserDefaults *u = [NSUserDefaults standardUserDefaults];
    return [u boolForKey:@"inpost.debugMenu"] || [u boolForKey:@"inpost.debugParcel"]
        || [u boolForKey:@"inpost.sendEnabled"];
}

@implementation SettingsViewController {
    NSUInteger _taps;
    NSDate *_lastTap;
}

- (id)init {
    return [super initWithStyle:UITableViewStyleGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = L(@"Ustawienia");
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { return SecCount; }

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s {
    if (s == SecDebug && !DebugVisible()) return 0;
    return s == SecAbout ? 3 : s == SecLanguage ? 3 : (s == SecTheme || s == SecDebug) ? 2 : 1;
}

- (NSString *)tableView:(UITableView *)tv titleForHeaderInSection:(NSInteger)s {
    switch (s) {
        case SecTheme:    return L(@"Wygląd");
        case SecLanguage: return L(@"Język");
        case SecLocation: return L(@"Zdalne otwieranie");
        case SecDebug:    return DebugVisible() ? L(@"Testowanie") : nil;
        case SecAbout:    return L(@"Informacje");
    }
    return nil;
}

- (NSString *)tableView:(UITableView *)tv titleForFooterInSection:(NSInteger)s {
    if (s == SecLocation)
        return L(@"Zamiast pozycji z GPS wysyła współrzędne paczkomatu, więc skrytka otworzy się "
                 @"także wtedy, gdy nie stoisz przy nim. Paczkę może wtedy zabrać ktoś inny. "
                 @"Prawdopodobnie narusza to regulamin InPost. Używasz na własne ryzyko.");
    if (s == SecDebug && DebugVisible())
        return L(@"Paczka testowa dodaje fałszywą paczkę do odbioru, przesyłkę do nadania i zwrot.\n\n"
                 @"Nadawanie paczek (beta) pokazuje przycisk + w zakładce Nadaj. Bez paczki testowej "
                 @"zamówienia i płatności BLIK są prawdziwe.");
    if (s == SecAbout)
        return L(@"Nieoficjalny klient. Nie jest powiązany z InPost sp. z o.o.");
    return nil;
}

- (UISwitch *)switchFor:(NSString *)key action:(SEL)action {
    UISwitch *sw = [[UISwitch alloc] init];
    sw.onTintColor = InPostYellow();
    sw.on = [[NSUserDefaults standardUserDefaults] boolForKey:key];
    [sw addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    return sw;
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [[UITableViewCell alloc]
        initWithStyle:UITableViewCellStyleValue1
      reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    switch (ip.section) {
        case SecTheme: {
            BOOL yellowRow = (ip.row == 1);
            cell.textLabel.text = yellowRow ? L(@"Żółty") : L(@"Szary");
            cell.accessoryType = (yellowRow == InPostYellowTheme())
                ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
            cell.selectionStyle = UITableViewCellSelectionStyleBlue;
            break;
        }
        case SecLanguage: {
            NSArray *names = @[ L(@"Automatyczny"), @"Polski", @"English" ];
            cell.textLabel.text = names[ip.row];
            NSString *pick = [[NSUserDefaults standardUserDefaults] stringForKey:@"inpost.language"] ?: @"";
            cell.accessoryType = [pick isEqualToString:kLanguages[ip.row]]
                ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
            cell.selectionStyle = UITableViewCellSelectionStyleBlue;
            break;
        }
        case SecLocation:
            cell.textLabel.text = L(@"Udawaj lokalizację");
            cell.accessoryView = [self switchFor:@"inpost.fakeLocation" action:@selector(fakeLocationToggled:)];
            break;
        case SecDebug:
            if (ip.row == 0) {
                cell.textLabel.text = L(@"Paczka testowa");
                cell.accessoryView = [self switchFor:@"inpost.debugParcel" action:@selector(debugToggled:)];
            } else {
                cell.textLabel.text = L(@"Nadawanie paczek (beta)");
                cell.accessoryView = [self switchFor:@"inpost.sendEnabled" action:@selector(sendToggled:)];
            }
            break;
        case SecAbout: {
            NSString *ver = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
            NSArray *rows = @[ @[L(@"Wersja"), ver ?: @"-"],
                               @[L(@"Autor"), @"kesierzg"],
                               @[L(@"Podziękowania"), @"TehFridge"] ];
            cell.textLabel.text = rows[ip.row][0];
            cell.detailTextLabel.text = rows[ip.row][1];
            break;
        }
        case SecAccount:
            cell.textLabel.text = L(@"Wyloguj");
            cell.textLabel.textAlignment = NSTextAlignmentCenter;
            cell.textLabel.textColor = [UIColor colorWithRed:0.8 green:0.1 blue:0.1 alpha:1];
            cell.selectionStyle = UITableViewCellSelectionStyleBlue;
            break;
    }
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    if (ip.section == SecTheme) {
        BOOL wantYellow = (ip.row == 1);
        if (wantYellow == InPostYellowTheme()) return;
        NSUserDefaults *u = [NSUserDefaults standardUserDefaults];
        [u setObject:(wantYellow ? @"yellow" : @"grey") forKey:@"inpost.theme"];
        [u synchronize];
        [[AppDelegate shared] settingsChanged];
        return;
    }
    if (ip.section == SecLanguage) {
        NSUserDefaults *u = [NSUserDefaults standardUserDefaults];
        NSString *old = InPostLanguage();
        if (ip.row == 0) [u removeObjectForKey:@"inpost.language"];
        else [u setObject:kLanguages[ip.row] forKey:@"inpost.language"];
        [u synchronize];
        // e.g. Automatyczny on a Polish iPhone, nothing to rebuild
        if ([old isEqualToString:InPostLanguage()]) [tv reloadData];
        else [[AppDelegate shared] settingsChanged];
        return;
    }
    if (ip.section != SecAccount) return;
    UIActionSheet *s = [[UIActionSheet alloc] initWithTitle:L(@"Wylogować się?") delegate:self
        cancelButtonTitle:L(@"Anuluj") destructiveButtonTitle:L(@"Wyloguj") otherButtonTitles:nil];
    // showInView would end up under the tab bar
    [s showFromTabBar:self.tabBarController.tabBar];
}

- (void)actionSheet:(UIActionSheet *)sheet clickedButtonAtIndex:(NSInteger)i {
    if (i != sheet.destructiveButtonIndex) return;
    [[InPostClient shared] logout];
    [[AppDelegate shared] showLogin];
}

- (void)tabTappedAgain {
    NSDate *now = [NSDate date];
    _taps = (_lastTap && [now timeIntervalSinceDate:_lastTap] < 1.0) ? _taps + 1 : 1;
    _lastTap = now;
    if (_taps < 3) return;
    _taps = 0;
    NSUserDefaults *u = [NSUserDefaults standardUserDefaults];
    BOOL show = !DebugVisible();
    [u setBool:show forKey:@"inpost.debugMenu"];
    if (!show && [u boolForKey:@"inpost.debugParcel"]) {
        [u setBool:NO forKey:@"inpost.debugParcel"];
        [[NSNotificationCenter defaultCenter] postNotificationName:@"InPostDebugParcelChanged" object:nil];
    }
    if (!show && [u boolForKey:@"inpost.sendEnabled"]) {
        [u setBool:NO forKey:@"inpost.sendEnabled"];
        [[NSNotificationCenter defaultCenter] postNotificationName:@"InPostSendFeatureChanged" object:nil];
    }
    [u synchronize];
    [self.tableView reloadSections:[NSIndexSet indexSetWithIndex:SecDebug]
                  withRowAnimation:UITableViewRowAnimationFade];
}

- (void)fakeLocationToggled:(UISwitch *)sw {
    NSUserDefaults *u = [NSUserDefaults standardUserDefaults];
    [u setBool:sw.on forKey:@"inpost.fakeLocation"];
    [u synchronize];
}

- (void)sendToggled:(UISwitch *)sw {
    NSUserDefaults *u = [NSUserDefaults standardUserDefaults];
    [u setBool:sw.on forKey:@"inpost.sendEnabled"];
    [u synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:@"InPostSendFeatureChanged" object:nil];
}

- (void)debugToggled:(UISwitch *)sw {
    NSUserDefaults *u = [NSUserDefaults standardUserDefaults];
    [u setBool:sw.on forKey:@"inpost.debugParcel"];
    [u synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:@"InPostDebugParcelChanged" object:nil];
}

@end
