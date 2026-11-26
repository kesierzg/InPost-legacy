#import "LockersViewController.h"
#import "Footer.h"
#import "InPostClient.h"
#import "Location.h"
#import "Maps.h"
#import "Parcel.h"
#import "Theme.h"

@interface LockerAnnotation : MKPointAnnotation
@property (nonatomic, strong) NSDictionary *point;
@end
@implementation LockerAnnotation
@end

static NSArray *AnnotationsFor(NSArray *points) {
    NSMutableArray *a = [NSMutableArray array];
    for (NSDictionary *p in points) {
        double lat, lng;
        if (![p isKindOfClass:[NSDictionary class]] || !IPPointCoordinate(p, &lat, &lng)) continue;
        LockerAnnotation *an = [[LockerAnnotation alloc] init];
        an.coordinate = CLLocationCoordinate2DMake(lat, lng);
        an.title = IPStr(p, @"name");
        an.subtitle = IPPointAddress(p);
        an.point = p;
        [a addObject:an];
    }
    return a;
}

#pragma mark - list + map

@interface LockersViewController () <UITableViewDataSource, UITableViewDelegate, UISearchBarDelegate, MKMapViewDelegate>
@end

@implementation LockersViewController {
    UISearchBar *_search;
    UITableView *_table;
    MKMapView *_map;
    UISegmentedControl *_mode;
    InPostFooter *_footer;
    UIActivityIndicatorView *_spin;
    NSArray *_points;
    BOOL _loadedOnce;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = L(@"Paczkomaty");
    CGRect b = self.view.bounds;

    _mode = [[UISegmentedControl alloc] initWithItems:@[L(@"Lista"), L(@"Mapa")]];
    _mode.segmentedControlStyle = UISegmentedControlStyleBar;
    _mode.selectedSegmentIndex = 0;
    _mode.tintColor = InPostBarColor();
    [_mode addTarget:self action:@selector(modeChanged) forControlEvents:UIControlEventValueChanged];
    self.navigationItem.titleView = _mode;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
        initWithTitle:L(@"W pobliżu") style:UIBarButtonItemStyleBordered target:self action:@selector(loadNearby)];

    _search = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, b.size.width, 44)];
    _search.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    _search.placeholder = L(@"Kod paczkomatu, miasto lub ulica");
    _search.tintColor = InPostBarColor();
    _search.autocorrectionType = UITextAutocorrectionTypeNo;
    _search.delegate = self;
    [self.view addSubview:_search];

    CGRect content = CGRectMake(0, 44, b.size.width, b.size.height - 44);
    _table = [[UITableView alloc] initWithFrame:content style:UITableViewStylePlain];
    _table.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _table.dataSource = self; _table.delegate = self;
    _table.rowHeight = 60;
    _footer = [[InPostFooter alloc] initWithTable:_table fontSize:13];
    [self.view addSubview:_table];

    _map = [[MKMapView alloc] initWithFrame:content];
    _map.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _map.delegate = self;
    _map.showsUserLocation = YES;
    _map.hidden = YES;
    [self.view addSubview:_map];

    _spin = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
    _spin.center = CGPointMake(b.size.width / 2, 120);
    _spin.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
    _spin.hidesWhenStopped = YES;
    [self.view addSubview:_spin];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (!_loadedOnce) { _loadedOnce = YES; [self loadNearby]; }
}

- (void)modeChanged {
    BOOL map = _mode.selectedSegmentIndex == 1;
    _map.hidden = !map;
    _table.hidden = map;
    [_search resignFirstResponder];
}

- (void)setBusy:(BOOL)busy {
    if (busy) [_spin startAnimating]; else [_spin stopAnimating];
    [self.view bringSubviewToFront:_spin];
    self.navigationItem.rightBarButtonItem.enabled = !busy;
}

- (void)loadNearby {
    [_search resignFirstResponder];
    _search.text = @"";
    [self setBusy:YES];
    _footer.text = L(@"Ustalanie lokalizacji…");
    [InPostLocation fetchWithTimeout:12 goodAccuracy:200 completion:^(CLLocation *loc, NSError *err) {
        if (!loc) {
            [self setBusy:NO];
            _footer.text = [NSString stringWithFormat:L(@"%@\nMożesz też wyszukać paczkomat powyżej."),
                            err.localizedDescription];
            return;
        }
        _footer.text = L(@"Szukanie paczkomatów…");
        [[InPostClient shared] lockersNearLatitude:loc.coordinate.latitude longitude:loc.coordinate.longitude
                                        completion:^(NSArray *points, NSError *error) {
            [self show:points error:error];
        }];
    }];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)sb {
    NSString *q = [sb.text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if (!q.length) return;
    [sb resignFirstResponder];
    [self setBusy:YES];
    _footer.text = L(@"Szukanie…");
    [[InPostClient shared] lockersMatching:q completion:^(NSArray *points, NSError *error) {
        [self show:points error:error];
    }];
}

- (void)show:(NSArray *)points error:(NSError *)error {
    [self setBusy:NO];
    if (error) { _footer.text = error.localizedDescription; return; }
    _points = points ?: @[];
    _footer.text = _points.count ? @"" : L(@"Nic nie znaleziono.");
    [_table reloadData];
    if (_points.count) [_table scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]
                                     atScrollPosition:UITableViewScrollPositionTop animated:NO];

    [_map removeAnnotations:[_map.annotations filteredArrayUsingPredicate:
        [NSPredicate predicateWithFormat:@"self isKindOfClass: %@", [LockerAnnotation class]]]];
    NSArray *ann = AnnotationsFor(_points);
    [_map addAnnotations:ann];
    if (ann.count) {
        MKMapRect r = MKMapRectNull;
        for (LockerAnnotation *a in ann) {
            MKMapPoint p = MKMapPointForCoordinate(a.coordinate);
            r = MKMapRectUnion(r, MKMapRectMake(p.x, p.y, 0.1, 0.1));
        }
        [_map setVisibleMapRect:r edgePadding:UIEdgeInsetsMake(40, 30, 30, 30) animated:NO];
    }
}

- (void)openPoint:(NSDictionary *)p {
    [self.navigationController pushViewController:[[LockerDetailViewController alloc] initWithPoint:p]
                                         animated:YES];
}

#pragma mark - table

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s { return _points.count; }

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    UITableViewCell *cell = [tv dequeueReusableCellWithIdentifier:@"l"];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:@"l"];
        cell.textLabel.font = [UIFont boldSystemFontOfSize:16];
        cell.detailTextLabel.font = [UIFont systemFontOfSize:13];
    }
    NSDictionary *p = _points[ip.row];
    cell.textLabel.text = IPStr(p, @"name");
    cell.detailTextLabel.text = IPPointAddress(p) ?: IPStr(p, @"locationDescription");
    NSString *dist = IPDistanceText(p[@"distance"]);
    if (dist) {
        UILabel *d = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 64, 20)];
        d.text = dist; d.textAlignment = NSTextAlignmentRight;
        d.font = [UIFont systemFontOfSize:13]; d.textColor = InPostGray();
        d.backgroundColor = [UIColor clearColor];
        cell.accessoryView = d;
    } else {
        cell.accessoryView = nil;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    [self openPoint:_points[ip.row]];
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)sv { [_search resignFirstResponder]; }

#pragma mark - map

- (MKAnnotationView *)mapView:(MKMapView *)mv viewForAnnotation:(id<MKAnnotation>)annotation {
    if (![annotation isKindOfClass:[LockerAnnotation class]]) return nil;
    MKPinAnnotationView *v = (MKPinAnnotationView *)[mv dequeueReusableAnnotationViewWithIdentifier:@"pin"];
    if (!v) {
        v = [[MKPinAnnotationView alloc] initWithAnnotation:annotation reuseIdentifier:@"pin"];
        v.canShowCallout = YES;
        v.rightCalloutAccessoryView = [UIButton buttonWithType:UIButtonTypeDetailDisclosure];
    }
    v.annotation = annotation;
    return v;
}

- (void)mapView:(MKMapView *)mv annotationView:(MKAnnotationView *)view
    calloutAccessoryControlTapped:(UIControl *)control {
    [self openPoint:((LockerAnnotation *)view.annotation).point];
}

@end

#pragma mark - detail

@implementation LockerDetailViewController {
    NSDictionary *_p;
    NSArray *_info;
}

- (id)initWithPoint:(NSDictionary *)point {
    if ((self = [super initWithStyle:UITableViewStyleGrouped])) _p = point;
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = IPStr(_p, @"name") ?: L(@"Paczkomat");
    NSMutableArray *info = [NSMutableArray array];
    void (^add)(NSString *, NSString *) = ^(NSString *k, NSString *v) { if (v.length) [info addObject:@[k, v]]; };
    add(L(@"Adres"), IPPointAddress(_p));
    add(L(@"Gdzie"), IPStr(_p, @"locationDescription"));
    add(L(@"Godziny"), [IPStr(_p, @"openingHours") isEqualToString:@"24/7"] ? L(@"Całą dobę") : IPStr(_p, @"openingHours"));
    add(L(@"Odległość"), IPDistanceText(_p[@"distance"]));
    _info = info;

    double lat, lng;
    if (IPPointCoordinate(_p, &lat, &lng)) {
        MKMapView *m = [[MKMapView alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, 170)];
        m.userInteractionEnabled = NO;
        CLLocationCoordinate2D c = CLLocationCoordinate2DMake(lat, lng);
        [m setRegion:MKCoordinateRegionMakeWithDistance(c, 400, 400) animated:NO];
        MKPointAnnotation *a = [[MKPointAnnotation alloc] init];
        a.coordinate = c;
        [m addAnnotation:a];
        self.tableView.tableHeaderView = m;
    }
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tv { return 2; }

- (NSInteger)tableView:(UITableView *)tv numberOfRowsInSection:(NSInteger)s {
    return s == 0 ? (IPPointCoordinate(_p, NULL, NULL) ? 1 : 0) : _info.count;
}

- (CGFloat)tableView:(UITableView *)tv heightForRowAtIndexPath:(NSIndexPath *)ip {
    if (ip.section == 0) return 44;
    CGSize sz = [_info[ip.row][1] sizeWithFont:[UIFont systemFontOfSize:15]
                             constrainedToSize:CGSizeMake(tv.bounds.size.width - 150, 400)
                                 lineBreakMode:NSLineBreakByWordWrapping];
    return MAX(44, sz.height + 20);
}

- (UITableViewCell *)tableView:(UITableView *)tv cellForRowAtIndexPath:(NSIndexPath *)ip {
    if (ip.section == 0) {
        UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        cell.textLabel.text = L(@"Nawiguj");
        cell.textLabel.font = [UIFont boldSystemFontOfSize:16];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return cell;
    }
    UITableViewCell *cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue2 reuseIdentifier:nil];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.detailTextLabel.numberOfLines = 0;
    cell.detailTextLabel.font = [UIFont systemFontOfSize:15];
    cell.textLabel.text = _info[ip.row][0];
    cell.detailTextLabel.text = _info[ip.row][1];
    return cell;
}

- (void)tableView:(UITableView *)tv didSelectRowAtIndexPath:(NSIndexPath *)ip {
    [tv deselectRowAtIndexPath:ip animated:YES];
    double lat, lng;
    if (ip.section == 0 && IPPointCoordinate(_p, &lat, &lng))
        InPostNavigateTo(lat, lng, IPStr(_p, @"name") ?: L(@"Paczkomat"));
}

@end
