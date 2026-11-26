#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import "L10n.h"

static inline UIColor *InPostYellow(void) {
    return [UIColor colorWithRed:0xFF/255.0 green:0xCD/255.0 blue:0x00/255.0 alpha:1.0];
}

static inline UIColor *InPostDark(void) {
    return [UIColor colorWithRed:0x40/255.0 green:0x40/255.0 blue:0x41/255.0 alpha:1.0];
}

static inline UIColor *InPostGray(void) {
    return [UIColor colorWithWhite:0.45 alpha:1.0];
}

static inline BOOL InPostYellowTheme(void) {
    return [[[NSUserDefaults standardUserDefaults] stringForKey:@"inpost.theme"] isEqualToString:@"yellow"];
}

static inline UIColor *InPostBarColor(void)   { return InPostYellowTheme() ? InPostYellow() : InPostDark(); }
static inline UIColor *InPostOnAccent(void)   { return InPostYellowTheme() ? [UIColor whiteColor] : InPostDark(); }

// iOS 6 draws bright tints like the yellow almost flat, so the bar gradient is drawn by hand.
static inline UIImage *InPostBarImage(UIColor *base, CGFloat height) {
    CGFloat r, g, b, a;
    [base getRed:&r green:&g blue:&b alpha:&a];
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(1, height), YES, 0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat lt = 0.30, dk = 0.12;
    CGFloat comps[] = { r + (1 - r) * lt, g + (1 - g) * lt, b + (1 - b) * lt, 1,
                        r * (1 - dk),     g * (1 - dk),     b * (1 - dk),     1 };
    CGFloat locs[] = { 0, 1 };
    CGGradientRef grad = CGGradientCreateWithColorComponents(cs, comps, locs, 2);
    CGContextDrawLinearGradient(ctx, grad, CGPointMake(0, 0), CGPointMake(0, height), 0);
    CGGradientRelease(grad);
    CGColorSpaceRelease(cs);
    CGContextSetRGBFillColor(ctx, 1, 1, 1, 0.45);
    CGContextFillRect(ctx, CGRectMake(0, 0, 1, 1));
    CGContextSetRGBFillColor(ctx, r * 0.6, g * 0.6, b * 0.6, 1);
    CGContextFillRect(ctx, CGRectMake(0, height - 1, 1, 1));
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return [img resizableImageWithCapInsets:UIEdgeInsetsZero];
}

// UILabels on iOS 6 default to an opaque white background.
static inline void InPostClearLabels(UIView *v) {
    for (UIView *sub in v.subviews) {
        if ([sub isKindOfClass:[UILabel class]]) sub.backgroundColor = [UIColor clearColor];
        InPostClearLabels(sub);
    }
}

static inline UIButton *InPostButton(CGRect frame, NSString *title, BOOL primary) {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.frame = frame;
    b.titleLabel.font = [UIFont boldSystemFontOfSize:16];
    b.layer.cornerRadius = 8; b.layer.masksToBounds = YES;
    [b setTitle:title forState:UIControlStateNormal];
    if (primary) {
        b.backgroundColor = InPostYellow();
        [b setTitleColor:InPostOnAccent() forState:UIControlStateNormal];
        if (InPostYellowTheme()) {   // white on yellow is unreadable without the shadow
            [b setTitleShadowColor:[UIColor colorWithWhite:0 alpha:0.35] forState:UIControlStateNormal];
            b.titleLabel.shadowOffset = CGSizeMake(0, -1);
        }
    } else if (InPostYellowTheme()) {
        b.backgroundColor = [UIColor whiteColor];
        b.layer.borderColor = InPostYellow().CGColor;
        b.layer.borderWidth = 2;
        [b setTitleColor:InPostDark() forState:UIControlStateNormal];
    } else {
        b.backgroundColor = InPostDark();
        [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    }
    [b setTitleColor:InPostGray() forState:UIControlStateDisabled];
    return b;
}

// iOS 6's NSDateFormatter chokes on fractional seconds and "Z"/"+01:00", so
// dates are normalised to "+0000" first.
static inline NSDate *InPostParseISO(id s) {
    if (![s isKindOfClass:[NSString class]] || [(NSString *)s length] < 19) return nil;
    NSString *str = s;
    NSString *base = [str substringToIndex:19];
    NSString *rest = [str substringFromIndex:19];
    if ([rest hasPrefix:@"."]) {
        NSUInteger i = 1;
        while (i < rest.length && isdigit([rest characterAtIndex:i])) i++;
        rest = [rest substringFromIndex:i];
    }
    NSString *tz = @"+0000";
    if (rest.length && ![rest isEqualToString:@"Z"])
        tz = [rest stringByReplacingOccurrencesOfString:@":" withString:@""];
    NSDateFormatter *f = [[NSDateFormatter alloc] init];
    f.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"];
    f.dateFormat = @"yyyy-MM-dd'T'HH:mm:ssZ";
    return [f dateFromString:[base stringByAppendingString:tz]];
}

static inline NSString *InPostFmtDate(NSDate *d) {
    if (!d) return @"-";
    NSDateFormatter *f = [[NSDateFormatter alloc] init];
    f.dateFormat = @"dd.MM.yyyy, HH:mm";
    return [f stringFromDate:d];
}
