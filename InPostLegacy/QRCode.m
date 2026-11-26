#import "QRCode.h"
#include "vendor/qrcodegen.h"

UIImage *InPostQRImage(NSString *text, CGFloat points) {
    const char *utf8 = [text UTF8String];
    if (!utf8 || !*utf8) return nil;

    uint8_t qr[qrcodegen_BUFFER_LEN_MAX];
    uint8_t tmp[qrcodegen_BUFFER_LEN_MAX];
    if (!qrcodegen_encodeText(utf8, tmp, qr, qrcodegen_Ecc_MEDIUM,
                              qrcodegen_VERSION_MIN, qrcodegen_VERSION_MAX,
                              qrcodegen_Mask_AUTO, true))
        return nil;

    int n = qrcodegen_getSize(qr);
    const int quiet = 4;                       // quiet zone
    int modules = n + 2 * quiet;
    CGFloat scale = [UIScreen mainScreen].scale;
    // whole pixels per module, scanners like sharp edges
    int px = (int)floor(points * scale / modules);
    if (px < 1) px = 1;
    int side = px * modules;

    CGColorSpaceRef cs = CGColorSpaceCreateDeviceGray();
    CGContextRef ctx = CGBitmapContextCreate(NULL, side, side, 8, side, cs, kCGImageAlphaNone);
    CGColorSpaceRelease(cs);
    if (!ctx) return nil;
    CGContextSetGrayFillColor(ctx, 1.0, 1.0);
    CGContextFillRect(ctx, CGRectMake(0, 0, side, side));
    CGContextSetGrayFillColor(ctx, 0.0, 1.0);
    for (int y = 0; y < n; y++) {
        for (int x = 0; x < n; x++) {
            if (!qrcodegen_getModule(qr, x, y)) continue;
            CGContextFillRect(ctx, CGRectMake((x + quiet) * px,
                                              side - (y + quiet + 1) * px, px, px));
        }
    }
    CGImageRef cg = CGBitmapContextCreateImage(ctx);
    CGContextRelease(ctx);
    UIImage *img = [UIImage imageWithCGImage:cg scale:scale orientation:UIImageOrientationUp];
    CGImageRelease(cg);
    return img;
}
