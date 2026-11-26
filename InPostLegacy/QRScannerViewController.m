#import "QRScannerViewController.h"
#import "Theme.h"
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#include "vendor/quirc.h"

@interface QRScannerViewController () <AVCaptureVideoDataOutputSampleBufferDelegate>
@end

@implementation QRScannerViewController {
    AVCaptureSession *_session;
    AVCaptureVideoPreviewLayer *_preview;
    dispatch_queue_t _queue;
    struct quirc *_q;            // _q and _finished are only used on _queue
    int _qw, _qh;
    BOOL _finished;
    UILabel *_hint;
}

- (void)loadView {
    self.view = [[UIView alloc] initWithFrame:[UIScreen mainScreen].applicationFrame];
    self.view.backgroundColor = [UIColor blackColor];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = L(@"Skanuj kod QR");
    CGRect b = self.view.bounds;

    _hint = [[UILabel alloc] initWithFrame:CGRectMake(16, b.size.height - 150, b.size.width - 32, 60)];
    _hint.autoresizingMask = UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleWidth;
    _hint.numberOfLines = 0; _hint.textAlignment = NSTextAlignmentCenter;
    _hint.textColor = [UIColor whiteColor]; _hint.backgroundColor = [UIColor clearColor];
    _hint.shadowColor = [UIColor blackColor]; _hint.shadowOffset = CGSizeMake(0, 1);
    _hint.font = [UIFont boldSystemFontOfSize:15];
    _hint.text = L(@"Nakieruj aparat na kod QR.\nTrzymaj telefon nieruchomo, ok. 20-30 cm od ekranu.");

    AVCaptureDevice *dev = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
    NSError *err = nil;
    AVCaptureDeviceInput *input = dev ? [AVCaptureDeviceInput deviceInputWithDevice:dev error:&err] : nil;
    if (!input) {
        _hint.text = [NSString stringWithFormat:L(@"Brak dostępu do aparatu.\n%@"),
                      err.localizedDescription ?: @""];
        [self.view addSubview:_hint];
        return;
    }
    if ([dev lockForConfiguration:NULL]) {
        if ([dev isFocusModeSupported:AVCaptureFocusModeContinuousAutoFocus])
            dev.focusMode = AVCaptureFocusModeContinuousAutoFocus;
        [dev unlockForConfiguration];
    }

    _session = [[AVCaptureSession alloc] init];
    // 720p is enough for the login QR on another screen and the A5 keeps up.
    _session.sessionPreset = [_session canSetSessionPreset:AVCaptureSessionPreset1280x720]
                             ? AVCaptureSessionPreset1280x720 : AVCaptureSessionPreset640x480;
    [_session addInput:input];

    AVCaptureVideoDataOutput *out = [[AVCaptureVideoDataOutput alloc] init];
    // plane 0 of the YUV frame is already greyscale
    out.videoSettings = @{ (id)kCVPixelBufferPixelFormatTypeKey:
                               @(kCVPixelFormatType_420YpCbCr8BiPlanarFullRange) };
    out.alwaysDiscardsLateVideoFrames = YES;
    _queue = dispatch_queue_create("pl.kesierzg.inpostlegacy.qr", DISPATCH_QUEUE_SERIAL);
    [out setSampleBufferDelegate:self queue:_queue];
    if ([_session canAddOutput:out]) [_session addOutput:out];

    _preview = [AVCaptureVideoPreviewLayer layerWithSession:_session];
    _preview.videoGravity = AVLayerVideoGravityResizeAspectFill;
    _preview.frame = b;
    if (_preview.connection.isVideoOrientationSupported)
        _preview.connection.videoOrientation = AVCaptureVideoOrientationPortrait;
    [self.view.layer addSublayer:_preview];

    CGFloat side = MIN(b.size.width, b.size.height) - 60;
    UIView *aim = [[UIView alloc] initWithFrame:CGRectMake((b.size.width - side) / 2,
                                                           (b.size.height - side) / 2 - 40, side, side)];
    aim.layer.borderColor = InPostYellow().CGColor;
    aim.layer.borderWidth = 3; aim.layer.cornerRadius = 12;
    aim.userInteractionEnabled = NO;
    [self.view addSubview:aim];
    [self.view addSubview:_hint];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    AVCaptureSession *s = _session;
    // startRunning blocks for a bit
    if (s) dispatch_async(_queue, ^{ [s startRunning]; });
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    AVCaptureSession *s = _session;
    if (s) dispatch_async(_queue, ^{ [s stopRunning]; });
}

- (void)dealloc {
    if (_queue) {
        struct quirc *q = _q;
        dispatch_async(_queue, ^{ if (q) quirc_destroy(q); });
    }
}

#pragma mark - frames (on _queue)

- (void)captureOutput:(AVCaptureOutput *)output didOutputSampleBuffer:(CMSampleBufferRef)sb
       fromConnection:(AVCaptureConnection *)connection {
    if (_finished) return;
    CVImageBufferRef pb = CMSampleBufferGetImageBuffer(sb);
    if (!pb) return;
    CVPixelBufferLockBaseAddress(pb, kCVPixelBufferLock_ReadOnly);
    int w = (int)CVPixelBufferGetWidthOfPlane(pb, 0);
    int h = (int)CVPixelBufferGetHeightOfPlane(pb, 0);
    size_t stride = CVPixelBufferGetBytesPerRowOfPlane(pb, 0);
    const uint8_t *y = CVPixelBufferGetBaseAddressOfPlane(pb, 0);
    if (!_q) _q = quirc_new();
    if (_q && (w != _qw || h != _qh)) {
        if (quirc_resize(_q, w, h) == 0) { _qw = w; _qh = h; }
        else { _qw = _qh = 0; }
    }
    if (!_q || !y || !_qw) { CVPixelBufferUnlockBaseAddress(pb, kCVPixelBufferLock_ReadOnly); return; }
    uint8_t *img = quirc_begin(_q, NULL, NULL);
    for (int r = 0; r < h; r++) memcpy(img + (size_t)r * w, y + (size_t)r * stride, w);
    CVPixelBufferUnlockBaseAddress(pb, kCVPixelBufferLock_ReadOnly);
    quirc_end(_q);

    int n = quirc_count(_q);
    for (int i = 0; i < n; i++) {
        struct quirc_code code;
        struct quirc_data data;
        quirc_extract(_q, i, &code);
        quirc_decode_error_t e = quirc_decode(&code, &data);
        if (e == QUIRC_ERROR_DATA_ECC) {      // maybe seen mirrored
            quirc_flip(&code);
            e = quirc_decode(&code, &data);
        }
        if (e != QUIRC_SUCCESS) continue;
        NSString *text = [[NSString alloc] initWithBytes:data.payload length:data.payload_len
                                                encoding:NSUTF8StringEncoding];
        if (!text) text = [[NSString alloc] initWithBytes:data.payload length:data.payload_len
                                                 encoding:NSISOLatin1StringEncoding];
        if (!text.length) continue;
        __block BOOL ok = YES;
        if (self.accept) dispatch_sync(dispatch_get_main_queue(), ^{ ok = self.accept(text); });
        if (!ok) {
            dispatch_async(dispatch_get_main_queue(), ^{
                _hint.text = L(@"To nie jest kod logowania InPost. Zeskanuj właściwy kod QR.");
            });
            continue;
        }
        _finished = YES;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.onResult) self.onResult(text);
        });
        return;
    }
}

@end
