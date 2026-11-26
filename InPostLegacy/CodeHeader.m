#import "CodeHeader.h"
#import "QRCode.h"
#import "Theme.h"
#import <QuartzCore/QuartzCore.h>

CGFloat InPostAddCodeBlock(UIView *h, CGFloat y, NSString *caption, NSString *code,
                           NSString *qr, NSString *hint, id target, SEL action) {
    CGFloat w = h.bounds.size.width;
    if (code) {
        UILabel *cap = [[UILabel alloc] initWithFrame:CGRectMake(0, y, w, 18)];
        cap.text = caption; cap.font = [UIFont boldSystemFontOfSize:12];
        cap.textColor = InPostGray(); cap.textAlignment = NSTextAlignmentCenter;
        [h addSubview:cap];
        y += 20;
        UILabel *c = [[UILabel alloc] initWithFrame:CGRectMake((w - 220) / 2, y, 220, 56)];
        c.text = code; c.textAlignment = NSTextAlignmentCenter;
        c.font = [UIFont fontWithName:@"Courier-Bold" size:40];
        c.adjustsFontSizeToFitWidth = YES;   // return codes run longer than pickup codes
        c.minimumScaleFactor = 0.4;
        c.textColor = InPostDark(); c.backgroundColor = InPostYellow();
        c.layer.cornerRadius = 10; c.layer.masksToBounds = YES;
        [h addSubview:c];
        y += 68;
    }
    UIImage *img = qr ? InPostQRImage(qr, 220) : nil;
    if (img) {
        UIImageView *iv = [[UIImageView alloc] initWithImage:img];
        iv.frame = CGRectMake((w - img.size.width) / 2, y, img.size.width, img.size.height);
        iv.layer.magnificationFilter = kCAFilterNearest;
        iv.userInteractionEnabled = YES;
        [iv addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:target action:action]];
        [h addSubview:iv];
        y += img.size.height + 4;
        UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(20, y, w - 40, 32)];
        l.text = hint;
        l.numberOfLines = 2; l.font = [UIFont systemFontOfSize:12];
        l.textColor = InPostGray(); l.textAlignment = NSTextAlignmentCenter;
        [h addSubview:l];
        y += 36;
    }
    return y;
}

@implementation InPostBrightness {
    CGFloat _saved;
}

- (id)init {
    if ((self = [super init])) _saved = -1;
    return self;
}

- (void)toggle {
    if (_saved >= 0) { [self restore]; return; }
    _saved = [UIScreen mainScreen].brightness;
    [UIScreen mainScreen].brightness = 1.0;
}

- (void)restore {
    if (_saved < 0) return;
    [UIScreen mainScreen].brightness = _saved;
    _saved = -1;
}

@end
