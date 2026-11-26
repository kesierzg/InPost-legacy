// Draws the tab bar icons. iOS 6 tab bar images are alpha masks: only the
// alpha channel counts, UITabBar adds the gradient/highlight itself.
//
//   clang -fobjc-arc -framework Foundation -framework ImageIO -framework CoreGraphics \
//         tools/make_tab_icons.m -o /tmp/make_tab_icons
//   /tmp/make_tab_icons InPostLegacy/Resources
#import <Foundation/Foundation.h>
#import <ImageIO/ImageIO.h>
#import <CoreGraphics/CoreGraphics.h>

typedef void (^Draw)(CGContextRef ctx, CGFloat s);   // s = scale, design grid is 30x30

static void Save(NSString *path, int px, CGFloat scale, Draw draw) {
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, px, px, 8, 0, cs,
                                             (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGContextTranslateCTM(ctx, 0, px);            // top-left origin
    CGContextScaleCTM(ctx, 1, -1);
    CGContextSetRGBFillColor(ctx, 0, 0, 0, 1);
    CGContextSetRGBStrokeColor(ctx, 0, 0, 0, 1);
    draw(ctx, scale);
    CGImageRef img = CGBitmapContextCreateImage(ctx);
    CGImageDestinationRef d = CGImageDestinationCreateWithURL(
        (__bridge CFURLRef)[NSURL fileURLWithPath:path], CFSTR("public.png"), 1, NULL);
    CGImageDestinationAddImage(d, img, NULL);
    CGImageDestinationFinalize(d);
    CFRelease(d); CGImageRelease(img); CGContextRelease(ctx); CGColorSpaceRelease(cs);
}

static void Both(NSString *dir, NSString *name, Draw draw) {
    Save([dir stringByAppendingPathComponent:[name stringByAppendingString:@".png"]], 30, 1, draw);
    Save([dir stringByAppendingPathComponent:[name stringByAppendingString:@"@2x.png"]], 60, 2, draw);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc < 2) { fprintf(stderr, "usage: %s outdir\n", argv[0]); return 1; }
        NSString *dir = @(argv[1]);

        // Odbierz: a parcel box with a tape stripe and a lid seam.
        Both(dir, @"TabParcels", ^(CGContextRef c, CGFloat s) {
            CGContextFillRect(c, CGRectMake(4 * s, 7 * s, 22 * s, 18 * s));
            CGContextSetBlendMode(c, kCGBlendModeClear);
            CGContextFillRect(c, CGRectMake(4 * s, 12 * s, 22 * s, 1.5 * s));    // lid seam
            CGContextFillRect(c, CGRectMake(13.5 * s, 7 * s, 3 * s, 5 * s));     // tape on lid
            CGContextFillRect(c, CGRectMake(7 * s, 19 * s, 6 * s, 1.5 * s));     // label lines
            CGContextFillRect(c, CGRectMake(7 * s, 21.5 * s, 4 * s, 1.5 * s));
        });

        // Nadaj: a parcel with an arrow going up out of it.
        Both(dir, @"TabSend", ^(CGContextRef c, CGFloat s) {
            CGContextMoveToPoint(c, 15 * s, 1 * s);                          // arrow head
            CGContextAddLineToPoint(c, 23 * s, 9 * s);
            CGContextAddLineToPoint(c, 7 * s, 9 * s);
            CGContextClosePath(c);
            CGContextFillPath(c);
            CGContextFillRect(c, CGRectMake(12.75 * s, 8 * s, 4.5 * s, 5 * s)); // shaft
            CGContextFillRect(c, CGRectMake(4 * s, 15 * s, 22 * s, 12 * s));    // parcel
            CGContextSetBlendMode(c, kCGBlendModeClear);
            CGContextFillRect(c, CGRectMake(13.5 * s, 15 * s, 3 * s, 4 * s));   // tape
            CGContextFillRect(c, CGRectMake(7 * s, 22 * s, 6 * s, 1.5 * s));    // label line
        });

        // Paczkomaty: a map pin with a hole.
        Both(dir, @"TabLockers", ^(CGContextRef c, CGFloat s) {
            CGFloat cx = 15 * s, cy = 11.5 * s, r = 8 * s;
            CGContextAddArc(c, cx, cy, r, 0, 2 * M_PI, 0);
            CGContextFillPath(c);
            CGContextMoveToPoint(c, cx - r * 0.82, cy + r * 0.58);
            CGContextAddLineToPoint(c, cx, 27 * s);
            CGContextAddLineToPoint(c, cx + r * 0.82, cy + r * 0.58);
            CGContextClosePath(c);
            CGContextFillPath(c);
            CGContextSetBlendMode(c, kCGBlendModeClear);
            CGContextAddArc(c, cx, cy, 3.2 * s, 0, 2 * M_PI, 0);
            CGContextFillPath(c);
        });

        // Ustawienia: an 8-tooth gear.
        Both(dir, @"TabSettings", ^(CGContextRef c, CGFloat s) {
            CGFloat cx = 15 * s, cy = 15 * s;
            for (int i = 0; i < 8; i++) {
                CGContextSaveGState(c);
                CGContextTranslateCTM(c, cx, cy);
                CGContextRotateCTM(c, i * M_PI / 4);
                CGContextFillRect(c, CGRectMake(-2.4 * s, -12 * s, 4.8 * s, 6 * s));
                CGContextRestoreGState(c);
            }
            CGContextAddArc(c, cx, cy, 8.5 * s, 0, 2 * M_PI, 0);
            CGContextFillPath(c);
            CGContextSetBlendMode(c, kCGBlendModeClear);
            CGContextAddArc(c, cx, cy, 3.6 * s, 0, 2 * M_PI, 0);
            CGContextFillPath(c);
        });
    }
    return 0;
}
