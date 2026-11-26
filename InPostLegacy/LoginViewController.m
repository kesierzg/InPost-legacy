#import "LoginViewController.h"
#import "LoginLinkViewController.h"
#import "QRScannerViewController.h"
#import "AppDelegate.h"
#import "InPostClient.h"
#import "Theme.h"

static NSString * const kHelperURL = @"tehfridge.github.io/inpost-helper";

@interface LoginViewController () <UIAlertViewDelegate>
@end

@implementation LoginViewController {
    UIScrollView *_scroll;
    UIButton     *_scan, *_paste, *_link;
    UILabel      *_status;
    UIActivityIndicatorView *_spin;
}

- (void)loadView {
    _scroll = [[UIScrollView alloc] initWithFrame:[UIScreen mainScreen].applicationFrame];
    _scroll.backgroundColor = [UIColor whiteColor];
    _scroll.alwaysBounceVertical = YES;
    self.view = _scroll;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"InPost";
    CGFloat w = self.view.bounds.size.width, x = 20, fw = w - 40, y = 12;

    UIImageView *logo = [[UIImageView alloc] initWithImage:[UIImage imageNamed:@"Logo"]];
    logo.frame = CGRectMake((w - 64) / 2, y, 64, 64);
    logo.layer.cornerRadius = 12; logo.layer.masksToBounds = YES;
    [self.view addSubview:logo];
    y += 76;

    UILabel *how = [[UILabel alloc] initWithFrame:CGRectMake(x, y, fw, 10)];
    how.numberOfLines = 0; how.font = [UIFont systemFontOfSize:14];
    how.textColor = InPostDark();
    how.text = [NSString stringWithFormat:L(
        @"Strona logowania InPost nie działa na iOS 6. Zaloguj się na komputerze "
        @"albo nowszym telefonie:\n\n"
        @"1. Otwórz %@\n"
        @"2. Wygeneruj link i zaloguj się kontem InPost.\n"
        @"3. Wklej tam adres, na którym skończyło się logowanie.\n"
        @"4. Zeskanuj pokazany kod QR tym iPhone'em. Zrób to od razu, bo kod szybko wygasa."),
        kHelperURL];
    [how sizeToFit];
    how.frame = CGRectMake(x, y, fw, how.frame.size.height);
    [self.view addSubview:how];
    y += how.frame.size.height + 16;

    _scan = InPostButton(CGRectMake(x, y, fw, 46), L(@"Zeskanuj kod QR"), YES);
    [_scan addTarget:self action:@selector(doScan) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_scan];
    y += 56;

    _paste = InPostButton(CGRectMake(x, y, fw, 40), L(@"Wklej kod ręcznie"), NO);
    [_paste addTarget:self action:@selector(doPaste) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_paste];
    y += 48;

    _link = [UIButton buttonWithType:UIButtonTypeCustom];
    _link.frame = CGRectMake(x, y, fw, 32);
    _link.titleLabel.font = [UIFont systemFontOfSize:14];
    [_link setTitle:L(@"Bez strony pomocniczej: pokaż link logowania") forState:UIControlStateNormal];
    [_link setTitleColor:InPostGray() forState:UIControlStateNormal];
    [_link addTarget:self action:@selector(doShowLink) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_link];
    y += 40;

    _spin = [[UIActivityIndicatorView alloc]
             initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
    _spin.center = CGPointMake(w / 2, y + 10); _spin.hidesWhenStopped = YES;
    [self.view addSubview:_spin];
    y += 26;

    _status = [[UILabel alloc] initWithFrame:CGRectMake(x, y, fw, 90)];
    _status.numberOfLines = 0; _status.textColor = [UIColor redColor];
    _status.textAlignment = NSTextAlignmentCenter; _status.font = [UIFont systemFontOfSize:13];
    [self.view addSubview:_status];
    y += 100;
    _scroll.contentSize = CGSizeMake(w, y);

    InPostClearLabels(self.view);
}

- (void)setBusy:(BOOL)busy {
    if (busy) [_spin startAnimating]; else [_spin stopAnimating];
    _scan.enabled = _paste.enabled = _link.enabled = !busy;
}

- (void)doScan {
    _status.text = @"";
    QRScannerViewController *s = [[QRScannerViewController alloc] init];
    // skip other QR codes, like the helper page's own link
    s.accept = ^BOOL(NSString *text) {
        return [[InPostClient shared] looksLikeLoginPayload:text];
    };
    s.onResult = ^(NSString *text) {
        [self.navigationController popToViewController:self animated:YES];
        [self submit:text];
    };
    [self.navigationController pushViewController:s animated:YES];
}

- (void)doPaste {
    UIAlertView *a = [[UIAlertView alloc] initWithTitle:L(@"Wklej kod")
        message:L(@"Treść kodu QR ze strony pomocniczej albo adres …/callback?code=…")
        delegate:self cancelButtonTitle:L(@"Anuluj") otherButtonTitles:L(@"Zaloguj"), nil];
    a.alertViewStyle = UIAlertViewStylePlainTextInput;
    UITextField *f = [a textFieldAtIndex:0];
    f.autocorrectionType = UITextAutocorrectionTypeNo;
    f.autocapitalizationType = UITextAutocapitalizationTypeNone;
    f.text = [UIPasteboard generalPasteboard].string;
    [a show];
}

- (void)alertView:(UIAlertView *)a clickedButtonAtIndex:(NSInteger)i {
    if (i == a.cancelButtonIndex) return;
    [self submit:[a textFieldAtIndex:0].text];
}

- (void)doShowLink {
    _status.text = @"";
    LoginLinkViewController *l = [[LoginLinkViewController alloc] init];
    l.onScan = ^{ [self doScan]; };
    [self.navigationController pushViewController:l animated:YES];
}

- (void)submit:(NSString *)payload {
    [self setBusy:YES]; _status.text = @"";
    [[InPostClient shared] loginWithPayload:payload completion:^(NSError *error) {
        [self setBusy:NO];
        if (error) { _status.text = error.localizedDescription; return; }
        [[AppDelegate shared] showParcels];
    }];
}

@end
