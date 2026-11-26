#import "LoginLinkViewController.h"
#import "InPostClient.h"
#import "QRCode.h"
#import "Theme.h"

@implementation LoginLinkViewController {
    UIScrollView *_scroll;
}

- (void)loadView {
    _scroll = [[UIScrollView alloc] initWithFrame:[UIScreen mainScreen].applicationFrame];
    _scroll.backgroundColor = [UIColor whiteColor];
    _scroll.alwaysBounceVertical = YES;
    self.view = _scroll;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = L(@"Link logowania");
    CGFloat w = self.view.bounds.size.width, x = 16, fw = w - 32, y = 10;

    UIImage *qr = InPostQRImage([[InPostClient shared] beginOAuth].absoluteString, w - 20);
    UIImageView *iv = [[UIImageView alloc] initWithImage:qr];
    iv.frame = CGRectMake((w - qr.size.width) / 2, y, qr.size.width, qr.size.height);
    iv.layer.magnificationFilter = kCAFilterNearest;
    [self.view addSubview:iv];
    y += qr.size.height + 8;

    UILabel *how = [[UILabel alloc] initWithFrame:CGRectMake(x, y, fw, 10)];
    how.numberOfLines = 0; how.font = [UIFont systemFontOfSize:14];
    how.textColor = InPostDark();
    how.text = L(@"1. Zeskanuj ten kod nowszym telefonem i zaloguj się w przeglądarce.\n"
               @"2. Na końcu przeglądarka zostanie na stronie …/callback?code=…\n"
               @"3. Udostępnij tę stronę jako kod QR (Chrome: Udostępnij → Kod QR) "
               @"i od razu zeskanuj go tutaj, bo kod szybko wygasa.\n\n"
               @"Jeśli zamiast przeglądarki otworzy się aplikacja InPost, "
               @"zaloguj się w karcie incognito.");
    [how sizeToFit];
    how.frame = CGRectMake(x, y, fw, how.frame.size.height);
    [self.view addSubview:how];
    y += how.frame.size.height + 14;

    UIButton *scan = InPostButton(CGRectMake(x, y, fw, 46), L(@"Zeskanuj adres zwrotny"), YES);
    [scan addTarget:self action:@selector(doScan) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:scan];
    y += 60;
    _scroll.contentSize = CGSizeMake(w, y);

    InPostClearLabels(self.view);
}

- (void)doScan {
    if (self.onScan) self.onScan();
}

@end
