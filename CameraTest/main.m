#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <AVKit/AVKit.h>
#import <CoreImage/CoreImage.h>
#import <CoreVideo/CoreVideo.h>
#include <stdatomic.h>
#include <stdbool.h>
#include "../mosh.h"

@interface CameraScreen : UIViewController<AVCaptureVideoDataOutputSampleBufferDelegate> {
    AVCaptureSession *_session;
    AVCaptureDeviceInput *_input;
    AVCaptureVideoDataOutput *_output;
    dispatch_queue_t _sessionQueue, _frameQueue;
    CIContext *_imageContext;
    UIImageView *_preview;
    UILabel *_status;
    UIButton *_moshButton, *_flipButton;
    AVCaptureEventInteraction *_captureInteraction;
    Mosh _engine;
    atomic_bool _held, _latched, _pending, _reset;
    BOOL _configured;
}
@end

@implementation CameraScreen
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor=UIColor.blackColor;
    _sessionQueue=dispatch_queue_create("org.datamosh.camera.session",DISPATCH_QUEUE_SERIAL);
    _frameQueue=dispatch_queue_create("org.datamosh.camera.frames",DISPATCH_QUEUE_SERIAL);
    _imageContext=[CIContext contextWithOptions:@{kCIContextCacheIntermediates:@NO}];
    _session=[AVCaptureSession new];
    atomic_init(&_held,false);atomic_init(&_latched,false);atomic_init(&_pending,false);atomic_init(&_reset,false);
    _preview=[UIImageView new];_preview.contentMode=UIViewContentModeScaleAspectFill;_preview.clipsToBounds=YES;
    _preview.translatesAutoresizingMaskIntoConstraints=NO;[self.view addSubview:_preview];
    _status=[UILabel new];_status.text=@"Waiting for camera access";_status.textColor=UIColor.whiteColor;
    _status.font=[UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];_status.numberOfLines=2;_status.textAlignment=NSTextAlignmentCenter;
    _status.backgroundColor=[UIColor colorWithWhite:0 alpha:.6];_status.layer.cornerRadius=12;_status.clipsToBounds=YES;
    _status.translatesAutoresizingMaskIntoConstraints=NO;[self.view addSubview:_status];
    _moshButton=[self button:@"MOSH OFF" action:@selector(toggleMosh)];
    _flipButton=[self button:@"Flip" action:@selector(flipCamera)];
    UIStackView *controls=[[UIStackView alloc]initWithArrangedSubviews:@[_moshButton,_flipButton]];
    controls.axis=UILayoutConstraintAxisHorizontal;controls.spacing=12;controls.distribution=UIStackViewDistributionFillProportionally;
    controls.translatesAutoresizingMaskIntoConstraints=NO;[self.view addSubview:controls];
    UILayoutGuide *safe=self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [_preview.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [_preview.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [_preview.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_preview.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_status.topAnchor constraintEqualToAnchor:safe.topAnchor constant:12],
        [_status.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:24],
        [_status.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-24],
        [_status.heightAnchor constraintGreaterThanOrEqualToConstant:40],
        [controls.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:20],
        [controls.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-20],
        [controls.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-18],
        [controls.heightAnchor constraintEqualToConstant:56],
        [_moshButton.widthAnchor constraintGreaterThanOrEqualToConstant:180],
        [_flipButton.widthAnchor constraintGreaterThanOrEqualToConstant:72]
    ]];
    [self updateControls];_moshButton.enabled=NO;_flipButton.enabled=NO;
    if(@available(iOS 18.0,*)){
        __weak CameraScreen *weakSelf=self;
        _captureInteraction=[[AVCaptureEventInteraction alloc]initWithPrimaryEventHandler:^(AVCaptureEvent *event){
            CameraScreen *screen=weakSelf;if(!screen)return;
            atomic_store(&screen->_held,event.phase==AVCaptureEventPhaseBegan);
            [screen updateControls];
        } secondaryEventHandler:^(AVCaptureEvent *event){
            if(event.phase==AVCaptureEventPhaseEnded)[weakSelf toggleMosh];
        }];
        _captureInteraction.enabled=NO;[self.view addInteraction:_captureInteraction];
    }
    [[NSNotificationCenter defaultCenter]addObserver:self selector:@selector(background:) name:UIApplicationDidEnterBackgroundNotification object:nil];
    [[NSNotificationCenter defaultCenter]addObserver:self selector:@selector(foreground:) name:UIApplicationDidBecomeActiveNotification object:nil];
    [AVCaptureDevice requestAccessForMediaType:AVMediaTypeVideo completionHandler:^(BOOL granted){
        if(granted)dispatch_async(self->_sessionQueue,^{[self configure];});
        else dispatch_async(dispatch_get_main_queue(),^{self->_status.text=@"Camera access denied — enable it in Settings";});
    }];
}
- (UIButton *)button:(NSString *)title action:(SEL)action {
    UIButton *b=[UIButton buttonWithType:UIButtonTypeSystem];[b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];b.titleLabel.font=[UIFont systemFontOfSize:17 weight:UIFontWeightBold];
    b.backgroundColor=[UIColor colorWithWhite:.15 alpha:.9];b.layer.cornerRadius=18;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];return b;
}
- (void)updateControls {
    BOOL active=atomic_load(&_held)||atomic_load(&_latched);
    [_moshButton setTitle:active?@"MOSH ON":@"MOSH OFF" forState:UIControlStateNormal];
    _moshButton.backgroundColor=active?[UIColor colorWithRed:.85 green:.18 blue:.42 alpha:1]:[UIColor colorWithWhite:.15 alpha:.9];
}
- (void)toggleMosh {atomic_store(&_latched,!atomic_load(&_latched));[self updateControls];}
- (void)background:(NSNotification *)note {
    atomic_store(&_held,false);atomic_store(&_latched,false);atomic_store(&_reset,true);_captureInteraction.enabled=NO;
    [self updateControls];_preview.image=nil;
    dispatch_async(_sessionQueue,^{if(self->_session.isRunning)[self->_session stopRunning];});
}
- (void)foreground:(NSNotification *)note {
    dispatch_async(_sessionQueue,^{ if(self->_configured&&!self->_session.isRunning)[self->_session startRunning]; });
    if(_moshButton.enabled)_captureInteraction.enabled=YES;
}
- (void)configure {
    if(_configured)return;
    AVCaptureDevice *camera=[AVCaptureDevice defaultDeviceWithDeviceType:AVCaptureDeviceTypeBuiltInWideAngleCamera mediaType:AVMediaTypeVideo position:AVCaptureDevicePositionFront];
    if(!camera)camera=[AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
    NSError *error=nil;_input=camera?[AVCaptureDeviceInput deviceInputWithDevice:camera error:&error]:nil;
    [_session beginConfiguration];
    if([_session canSetSessionPreset:AVCaptureSessionPreset640x480])_session.sessionPreset=AVCaptureSessionPreset640x480;
    if(_input&&[_session canAddInput:_input])[_session addInput:_input];else {
        [_session commitConfiguration];dispatch_async(dispatch_get_main_queue(),^{self->_status.text=@"Camera unavailable";});return;
    }
    _output=[AVCaptureVideoDataOutput new];_output.alwaysDiscardsLateVideoFrames=YES;
    _output.videoSettings=@{(__bridge NSString*)kCVPixelBufferPixelFormatTypeKey:@(kCVPixelFormatType_32BGRA)};
    [_output setSampleBufferDelegate:self queue:_frameQueue];
    if([_session canAddOutput:_output])[_session addOutput:_output];else {
        [_session commitConfiguration];dispatch_async(dispatch_get_main_queue(),^{self->_status.text=@"Camera output unavailable";});return;
    }
    [self orientOutput];[_session commitConfiguration];_configured=YES;[_session startRunning];
    dispatch_async(dispatch_get_main_queue(),^{
        self->_status.text=@"Hold Action Button or tap MOSH";
        self->_moshButton.enabled=YES;self->_flipButton.enabled=YES;self->_captureInteraction.enabled=YES;
    });
}
- (void)orientOutput {
    AVCaptureConnection *c=[_output connectionWithMediaType:AVMediaTypeVideo];
    if([c isVideoOrientationSupported])c.videoOrientation=AVCaptureVideoOrientationPortrait;
    if([c isVideoMirroringSupported]){c.automaticallyAdjustsVideoMirroring=NO;c.videoMirrored=(_input.device.position==AVCaptureDevicePositionFront);}
}
- (void)flipCamera {
    _flipButton.enabled=NO;
    dispatch_async(_sessionQueue,^{
        AVCaptureDevicePosition pos=self->_input.device.position==AVCaptureDevicePositionFront?AVCaptureDevicePositionBack:AVCaptureDevicePositionFront;
        AVCaptureDevice *d=[AVCaptureDevice defaultDeviceWithDeviceType:AVCaptureDeviceTypeBuiltInWideAngleCamera mediaType:AVMediaTypeVideo position:pos];
        AVCaptureDeviceInput *next=d?[AVCaptureDeviceInput deviceInputWithDevice:d error:NULL]:nil;
        if(next){
            [self->_session beginConfiguration];[self->_session removeInput:self->_input];
            if([self->_session canAddInput:next]){[self->_session addInput:next];self->_input=next;}
            else if([self->_session canAddInput:self->_input])[self->_session addInput:self->_input];
            [self orientOutput];[self->_session commitConfiguration];atomic_store(&self->_reset,true);
        }
        dispatch_async(dispatch_get_main_queue(),^{self->_flipButton.enabled=YES;});
    });
}
- (void)captureOutput:(AVCaptureOutput *)output didOutputSampleBuffer:(CMSampleBufferRef)sample fromConnection:(AVCaptureConnection *)connection {
    if(atomic_exchange(&_pending,true))return;
    CVPixelBufferRef src=CMSampleBufferGetImageBuffer(sample), result=NULL;
    BOOL active=atomic_load(&_held)||atomic_load(&_latched);
    if(atomic_exchange(&_reset,false))mosh_free(&_engine);
    // Keep the last clean frame ready so the trigger freezes the exact pre-motion image.
    if(src&&!active&&CVPixelBufferLockBaseAddress(src,kCVPixelBufferLock_ReadOnly)==kCVReturnSuccess){
        mosh_prime(&_engine,(unsigned)CVPixelBufferGetWidth(src),(unsigned)CVPixelBufferGetHeight(src),4,
                   CVPixelBufferGetBaseAddress(src),CVPixelBufferGetBytesPerRow(src),NULL,0);
        CVPixelBufferUnlockBaseAddress(src,kCVPixelBufferLock_ReadOnly);
    }
    if(src&&active){
        size_t w=CVPixelBufferGetWidth(src),h=CVPixelBufferGetHeight(src);
        if(CVPixelBufferCreate(kCFAllocatorDefault,w,h,kCVPixelFormatType_32BGRA,NULL,&result)==kCVReturnSuccess){
            CVReturn a=CVPixelBufferLockBaseAddress(src,kCVPixelBufferLock_ReadOnly);
            CVReturn b=CVPixelBufferLockBaseAddress(result,0);
            int ok=0;
            if(a==kCVReturnSuccess&&b==kCVReturnSuccess)
                ok=mosh_frame(&_engine,(unsigned)w,(unsigned)h,4,CVPixelBufferGetBaseAddress(src),CVPixelBufferGetBytesPerRow(src),NULL,0,CVPixelBufferGetBaseAddress(result),CVPixelBufferGetBytesPerRow(result),NULL,0,1);
            if(b==kCVReturnSuccess)CVPixelBufferUnlockBaseAddress(result,0);
            if(a==kCVReturnSuccess)CVPixelBufferUnlockBaseAddress(src,kCVPixelBufferLock_ReadOnly);
            if(!ok){CVPixelBufferRelease(result);result=NULL;}
        }
    }
    CVPixelBufferRef visible=result?:src;
    CGImageRef image=NULL;
    if(visible){CIImage *ci=[CIImage imageWithCVPixelBuffer:visible];image=[_imageContext createCGImage:ci fromRect:ci.extent];}
    if(result)CVPixelBufferRelease(result);
    dispatch_async(dispatch_get_main_queue(),^{
        if(image){
            if(UIApplication.sharedApplication.applicationState==UIApplicationStateActive)self->_preview.image=[UIImage imageWithCGImage:image];
            CGImageRelease(image);
        }
        atomic_store(&self->_pending,false);
    });
}
- (void)dealloc { [[NSNotificationCenter defaultCenter]removeObserver:self];mosh_free(&_engine); }
@end

@interface AppDelegate : UIResponder<UIApplicationDelegate>
@property(strong,nonatomic) UIWindow *window;
@end
@implementation AppDelegate
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window=[[UIWindow alloc]initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController=[CameraScreen new];[self.window makeKeyAndVisible];return YES;
}
@end
int main(int argc,char *argv[]){@autoreleasepool{return UIApplicationMain(argc,argv,nil,NSStringFromClass(AppDelegate.class));}}
