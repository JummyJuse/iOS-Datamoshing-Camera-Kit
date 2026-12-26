#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <AVFoundation/AVFoundation.h>
#import <AVKit/AVKit.h>
#import <CoreMedia/CoreMedia.h>
#import <objc/runtime.h>
#include <stdatomic.h>
#include <stdbool.h>
#include "mosh.h"

static atomic_bool held,latched,uiPending;
static UIButton *toggle;
static AVCaptureEventInteraction *interaction;
static __weak UIWindow *attachedWindow;
static NSTimer *watchdog;
static CFTimeInterval lastFrame;
static char proxyKey;
static BOOL enabled(void){return atomic_load(&held)||atomic_load(&latched);}
static void updateButton(void){
 [toggle setTitle:enabled()?@"MOSH ON":@"MOSH OFF" forState:UIControlStateNormal];
 toggle.backgroundColor=enabled()?[UIColor systemPinkColor]:[UIColor colorWithWhite:0 alpha:.72];
}
static void detachUI(void){
 atomic_store(&held,false);atomic_store(&latched,false);
 [toggle removeFromSuperview];toggle=nil;
 if(interaction){interaction.enabled=NO;[attachedWindow removeInteraction:interaction];interaction=nil;}
 attachedWindow=nil;
 [watchdog invalidate];watchdog=nil;
}
static UIWindow *activeWindow(void){
 for(UIScene *s in UIApplication.sharedApplication.connectedScenes){
  if(s.activationState!=UISceneActivationStateForegroundActive||![s isKindOfClass:UIWindowScene.class])continue;
  for(UIWindow *w in ((UIWindowScene*)s).windows)if(w.isKeyWindow)return w;
 }return nil;
}
static void heartbeat(void){
 if(atomic_exchange(&uiPending,true))return;
 dispatch_async(dispatch_get_main_queue(),^{
  atomic_store(&uiPending,false);
  lastFrame=CACurrentMediaTime();
  UIWindow *w=activeWindow();if(!w)return;
  if(attachedWindow==w&&toggle){[w bringSubviewToFront:toggle];return;}
  detachUI();attachedWindow=w;
  toggle=[UIButton buttonWithType:UIButtonTypeSystem];
  toggle.translatesAutoresizingMaskIntoConstraints=NO;toggle.layer.cornerRadius=12;
  toggle.titleLabel.font=[UIFont boldSystemFontOfSize:13];[toggle setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
  [toggle addAction:[UIAction actionWithHandler:^(__kindof UIAction *a){
   atomic_store(&latched,!atomic_load(&latched));updateButton();
  }] forControlEvents:UIControlEventTouchUpInside];
  [w addSubview:toggle];
  [NSLayoutConstraint activateConstraints:@[
   [toggle.trailingAnchor constraintEqualToAnchor:w.safeAreaLayoutGuide.trailingAnchor constant:-12],
   [toggle.topAnchor constraintEqualToAnchor:w.safeAreaLayoutGuide.topAnchor constant:48],
   [toggle.widthAnchor constraintEqualToConstant:108],
   [toggle.heightAnchor constraintEqualToConstant:38]]];
  updateButton();
  if(@available(iOS 18.0,*)){
   interaction=[[AVCaptureEventInteraction alloc] initWithPrimaryEventHandler:^(AVCaptureEvent *event){
    atomic_store(&held,event.phase==AVCaptureEventPhaseBegan);updateButton();
   } secondaryEventHandler:^(AVCaptureEvent *event){
    if(event.phase==AVCaptureEventPhaseEnded){atomic_store(&latched,!atomic_load(&latched));updateButton();}
   }];
   [w addInteraction:interaction];
  }
  watchdog=[NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *timer){
   if(CACurrentMediaTime()-lastFrame>1.5||UIApplication.sharedApplication.applicationState!=UIApplicationStateActive)detachUI();
  }];
 });
}

static CMSampleBufferRef transform(CMSampleBufferRef input,Mosh *engine){
 CVPixelBufferRef source=CMSampleBufferGetImageBuffer(input);
 if(!source)return NULL;
 unsigned w=(unsigned)CVPixelBufferGetWidth(source),h=(unsigned)CVPixelBufferGetHeight(source);
 OSType fmt=CVPixelBufferGetPixelFormatType(source);
 BOOL planar=fmt==kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange||fmt==kCVPixelFormatType_420YpCbCr8BiPlanarFullRange;
 if(!planar&&fmt!=kCVPixelFormatType_32BGRA)return NULL;
 NSDictionary *attrs=@{(__bridge NSString*)kCVPixelBufferIOSurfacePropertiesKey:@{}};
 CVPixelBufferRef out=NULL;
 if(CVPixelBufferCreate(kCFAllocatorDefault,w,h,fmt,(__bridge CFDictionaryRef)attrs,&out)!=kCVReturnSuccess)return NULL;
 if(CVPixelBufferLockBaseAddress(source,kCVPixelBufferLock_ReadOnly)!=kCVReturnSuccess){CVPixelBufferRelease(out);return NULL;}
 if(CVPixelBufferLockBaseAddress(out,0)!=kCVReturnSuccess){CVPixelBufferUnlockBaseAddress(source,kCVPixelBufferLock_ReadOnly);CVPixelBufferRelease(out);return NULL;}
 int ok;
 if(planar)ok=mosh_frame(engine,w,h,1,CVPixelBufferGetBaseAddressOfPlane(source,0),CVPixelBufferGetBytesPerRowOfPlane(source,0),CVPixelBufferGetBaseAddressOfPlane(source,1),CVPixelBufferGetBytesPerRowOfPlane(source,1),CVPixelBufferGetBaseAddressOfPlane(out,0),CVPixelBufferGetBytesPerRowOfPlane(out,0),CVPixelBufferGetBaseAddressOfPlane(out,1),CVPixelBufferGetBytesPerRowOfPlane(out,1),1);
 else ok=mosh_frame(engine,w,h,4,CVPixelBufferGetBaseAddress(source),CVPixelBufferGetBytesPerRow(source),NULL,0,CVPixelBufferGetBaseAddress(out),CVPixelBufferGetBytesPerRow(out),NULL,0,1);
 CVPixelBufferUnlockBaseAddress(out,0);CVPixelBufferUnlockBaseAddress(source,kCVPixelBufferLock_ReadOnly);
 CMSampleBufferRef sample=NULL;
 if(ok){
  CVBufferPropagateAttachments(source,out);
  CMVideoFormatDescriptionRef desc=NULL;
  if(CMVideoFormatDescriptionCreateForImageBuffer(kCFAllocatorDefault,out,&desc)==noErr){
   CMSampleTimingInfo timing={CMSampleBufferGetDuration(input),CMSampleBufferGetPresentationTimeStamp(input),CMSampleBufferGetDecodeTimeStamp(input)};
   if(CMSampleBufferCreateReadyWithImageBuffer(kCFAllocatorDefault,out,desc,&timing,&sample)!=noErr)sample=NULL;
   if(sample)CMPropagateAttachments(input,sample);
   CFRelease(desc);
  }
 }
 CVPixelBufferRelease(out);return sample;
}

@interface MoshProxy:NSObject<AVCaptureVideoDataOutputSampleBufferDelegate>{
 Mosh _engine;
}
@property(nonatomic,weak) id<AVCaptureVideoDataOutputSampleBufferDelegate> target;
@end
@implementation MoshProxy
-(void)dealloc{mosh_free(&_engine);}
-(void)captureOutput:(AVCaptureOutput*)output didOutputSampleBuffer:(CMSampleBufferRef)sample fromConnection:(AVCaptureConnection*)connection{
 id<AVCaptureVideoDataOutputSampleBufferDelegate> target=self.target;
 if(![target respondsToSelector:_cmd])return;
 heartbeat();
 CMSampleBufferRef processed=NULL;
 if(enabled())processed=transform(sample,&_engine);else if(_engine.previous)mosh_free(&_engine);
 [target captureOutput:output didOutputSampleBuffer:processed?:sample fromConnection:connection];
 if(processed)CFRelease(processed);
}
-(void)captureOutput:(AVCaptureOutput*)output didDropSampleBuffer:(CMSampleBufferRef)sample fromConnection:(AVCaptureConnection*)connection{
 id<AVCaptureVideoDataOutputSampleBufferDelegate> target=self.target;
 if([target respondsToSelector:_cmd])[target captureOutput:output didDropSampleBuffer:sample fromConnection:connection];
}
@end

static void (*originalSet)(id,SEL,id,dispatch_queue_t);
static void installDelegate(AVCaptureVideoDataOutput *self,SEL cmd,id delegate,dispatch_queue_t queue){
 if(!delegate||[delegate isKindOfClass:MoshProxy.class]||
 ![delegate respondsToSelector:@selector(captureOutput:didOutputSampleBuffer:fromConnection:)]){
  originalSet(self,cmd,delegate,queue);
  if(!delegate)objc_setAssociatedObject(self,&proxyKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  return;
 }
 MoshProxy *proxy=[MoshProxy new];proxy.target=delegate;
 originalSet(self,cmd,proxy,queue);
 objc_setAssociatedObject(self,&proxyKey,proxy,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
__attribute__((constructor)) static void initializeDatamosh(void){
 NSString *bundle=NSBundle.mainBundle.bundleIdentifier;
 // No system apps, no background capture; only explicitly selected camera clients.
 if(![@[@"com.hammerandchisel.discord",@"com.burbn.instagram",@"org.datamosh.test"] containsObject:bundle?:@""])return;
 SEL selector=@selector(setSampleBufferDelegate:queue:);
 Method method=class_getInstanceMethod(AVCaptureVideoDataOutput.class,selector);
 if(method)originalSet=(void*)method_setImplementation(method,(IMP)installDelegate);
}
