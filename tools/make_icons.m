// Renders the iOS 6 home-screen icons from the APK's 512x512 icon.png, with
// the iOS 6 look baked in (rounded mask + the classic top gloss), because
// SpringBoard on the target phone (WinterBoard/Springtomize installed) shows
// our plain icon square and flat. Info.plist sets UIPrerenderedIcon so the
// gloss isn't applied twice where SpringBoard does add it.
//
//   clang -fobjc-arc -framework Foundation -framework ImageIO -framework CoreGraphics \
//         tools/make_icons.m -o /tmp/make_icons
//   /tmp/make_icons path/to/apk/icon.png InPostLegacy/Resources
#import <Foundation/Foundation.h>
#import <ImageIO/ImageIO.h>
#import <CoreGraphics/CoreGraphics.h>

static void Render(CGImageRef src, int px, NSString *path) {
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(NULL, px, px, 8, 0, cs,
                                             (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
    CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
    // Flip to a top-left origin so the geometry below reads naturally.
    CGContextTranslateCTM(ctx, 0, px);
    CGContextScaleCTM(ctx, 1, -1);

    // iOS 6 icon mask: ~10 px corner radius on a 57 px icon.
    CGFloat r = px * 10.0 / 57.0;
    CGPathRef mask = CGPathCreateWithRoundedRect(CGRectMake(0, 0, px, px), r, r, NULL);
    CGContextAddPath(ctx, mask);
    CGContextClip(ctx);

    // Draw the artwork (un-flip locally so it isn't upside down).
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx, 0, px);
    CGContextScaleCTM(ctx, 1, -1);
    CGContextDrawImage(ctx, CGRectMake(0, 0, px, px), src);
    CGContextRestoreGState(ctx);

    // Gloss: a big ellipse whose lower edge arcs across ~55% of the height,
    // filled white fading from ~50% to ~10% opacity.
    CGContextSaveGState(ctx);
    CGContextAddEllipseInRect(ctx, CGRectMake(-0.5 * px, -0.85 * px, 2.0 * px, 1.4 * px));
    CGContextClip(ctx);
    CGFloat comps[] = { 1, 1, 1, 0.50,   1, 1, 1, 0.10 };
    CGFloat locs[]  = { 0, 1 };
    CGGradientRef g = CGGradientCreateWithColorComponents(cs, comps, locs, 2);
    CGContextDrawLinearGradient(ctx, g, CGPointMake(0, 0), CGPointMake(0, 0.55 * px), 0);
    CGGradientRelease(g);
    CGContextRestoreGState(ctx);

    CGImageRef out = CGBitmapContextCreateImage(ctx);
    CGImageDestinationRef d = CGImageDestinationCreateWithURL(
        (__bridge CFURLRef)[NSURL fileURLWithPath:path], CFSTR("public.png"), 1, NULL);
    CGImageDestinationAddImage(d, out, NULL);
    CGImageDestinationFinalize(d);
    CFRelease(d); CGImageRelease(out); CGPathRelease(mask);
    CGContextRelease(ctx); CGColorSpaceRelease(cs);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc < 3) { fprintf(stderr, "usage: %s icon.png outdir\n", argv[0]); return 1; }
        CGImageSourceRef s = CGImageSourceCreateWithURL(
            (__bridge CFURLRef)[NSURL fileURLWithPath:@(argv[1])], NULL);
        CGImageRef src = s ? CGImageSourceCreateImageAtIndex(s, 0, NULL) : NULL;
        if (!src) { fprintf(stderr, "can't read %s\n", argv[1]); return 1; }
        NSString *dir = @(argv[2]);
        NSDictionary *sizes = @{ @"Icon.png": @57, @"Icon@2x.png": @114,
                                 @"Icon-Small.png": @29, @"Icon-Small@2x.png": @58 };
        for (NSString *name in sizes)
            Render(src, [sizes[name] intValue], [dir stringByAppendingPathComponent:name]);
        CGImageRelease(src); CFRelease(s);
    }
    return 0;
}
