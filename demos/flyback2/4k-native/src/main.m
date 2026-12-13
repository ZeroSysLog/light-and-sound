// FLYBACK II / Native. MRC, one application lifetime. No resource bundle reads.
#import <AppKit/AppKit.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalDisplayLink.h>
#import <AudioToolbox/AudioToolbox.h>
#import <CoreAudio/CoreAudio.h>
#include <stdatomic.h>
#include <zlib.h>
#include "scene.inc"

enum { Hz=48000, End=80*Hz, W=1280, H=720, Limit=10000 };
extern void synth(float *,float *,unsigned,unsigned);
static AudioUnit out;
// Start the output device in silence and let the display settle for half a second.
static _Atomic int pos=-Hz/2;
static _Atomic unsigned badAudio;
static _Atomic uint64_t origin;
static double hz, start;
static CAMetalDisplayLink *linker;
static id<MTLCommandQueue> queue;
static id<MTLRenderPipelineState> pipeState;
static id<MTLDevice> gpu;
static BOOL running, done, measuring, slow;
static unsigned draws, frames, refresh;
static _Atomic uint64_t shown[Limit];
static _Atomic unsigned errors;
static float times[Limit], rawTimes[Limit];
static double previous;

// Preserve forward flight across a late audio timestamp. Recover the A/V offset
// gradually, slowing the path by at most 20% at the requested refresh rate.
static double advance(double last,double raw,unsigned rate) {
    return last>0 ? fmax(raw,last+.8/rate) : raw;
}

// The clock is the output buffer's host timestamp, not the number of GPU frames.
static OSStatus audio(void *ctx,AudioUnitRenderActionFlags *flags,const AudioTimeStamp *ts,
                      UInt32 bus,UInt32 n,AudioBufferList *buf) {
    if (!buf || buf->mNumberBuffers!=2) goto bad;
    for(int i=0;i<2;i++)
        if(!buf->mBuffers[i].mData || buf->mBuffers[i].mDataByteSize/4<n) goto bad;
    int i=pos;
    uint64_t now=(ts->mFlags & kAudioTimeStampHostTimeValid) ? ts->mHostTime : AudioGetCurrentHostTime();
    int64_t delta=i*hz/Hz;
    if(i<End && (int64_t)now>delta) origin=now-delta;
    // Unsigned indices before zero are outside the score. Index zero can fall mid-buffer.
    synth(buf->mBuffers[0].mData,buf->mBuffers[1].mData,(unsigned)i,n);
    pos=MIN(End,i+(int)n);
    return 0;
bad:
    badAudio++;
    return kAudio_ParamError;
}

static void stop(int code) {
    [linker invalidate];
    if(out) {
        AudioOutputUnitStop(out);
        AudioUnitUninitialize(out);
        AudioComponentInstanceDispose(out);
    }
    if(measuring) {
        printf("native %u %u %u %u %u %u %u %u\n",W,H,refresh,(unsigned)MAX(0,pos),badAudio,errors,draws,frames);
        for(unsigned i=0;i<frames;i++) printf("%.6f %llu %.6f\n",times[i],shown[i],rawTimes[i]);
        if(pos!=End || badAudio || errors || !frames) code=1;
    }
    exit(code);
}

// This window stays alive until application termination. Cast to the two delegate
// protocols at assignment to keep unused optional method descriptions out of the image.
@interface Stage : NSWindow
@end
@implementation Stage
- (BOOL)canBecomeKeyWindow {return YES;}
- (void)keyDown:(NSEvent *)e {
    if(e.keyCode==53 || (e.keyCode==12 && (e.modifierFlags&NSEventModifierFlagCommand))) stop(0);
}
- (void)applicationWillTerminate:(NSNotification *)n {stop(0);}
- (void)applicationDidFinishLaunching:(NSNotification *)n {
    NSApplication.sharedApplication.presentationOptions=NSApplicationPresentationHideDock|NSApplicationPresentationHideMenuBar;
    self.backgroundColor=NSColor.blackColor;
    NSView *view=self.contentView;
    view.wantsLayer=YES;
    view.layer.backgroundColor=NSColor.blackColor.CGColor;
    CAMetalLayer *layer=[CAMetalLayer layer];
    layer.device=gpu;
    layer.pixelFormat=MTLPixelFormatBGRA8Unorm;
    CGSize s=view.bounds.size;
    double k=fmin(s.width/W,s.height/H);
    layer.frame=CGRectMake((s.width-W*k)/2,(s.height-H*k)/2,W*k,H*k);
    [view.layer addSublayer:layer];
    layer.drawableSize=CGSizeMake(W,H);
    [self makeKeyAndOrderFront:nil];
    [NSApplication.sharedApplication activate];
    [NSCursor setHiddenUntilMouseMoves:YES];
    refresh=(!slow && self.screen.maximumFramesPerSecond>=120)?120:60;
    linker=[[CAMetalDisplayLink alloc] initWithMetalLayer:layer];
    linker.delegate=(id)self;
    linker.preferredFrameRateRange=(CAFrameRateRange){refresh,refresh,refresh};
    [linker addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    start=CACurrentMediaTime();
    [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) {
        if(badAudio || errors || CACurrentMediaTime()-start>(origin?96:10)) stop(3);
    }];
}
- (void)metalDisplayLink:(CAMetalDisplayLink *)link needsUpdate:(CAMetalDisplayLinkUpdate *)update {
    if(done)return;
    @autoreleasepool {
        uint64_t clock=origin;
        double raw=clock?fmax(0,update.targetPresentationTimestamp-clock/hz):0;
        double t=previous=advance(previous,raw,refresh);
        id<CAMetalDrawable> image=update.drawable;
        id<MTLCommandBuffer> cmd=[queue commandBuffer];
        if(!image || !cmd)stop(4);
        MTLRenderPassDescriptor *pass=[MTLRenderPassDescriptor renderPassDescriptor];
        pass.colorAttachments[0].texture=image.texture;
        pass.colorAttachments[0].loadAction=MTLLoadActionDontCare;
        pass.colorAttachments[0].storeAction=MTLStoreActionStore;
        id<MTLRenderCommandEncoder> enc=[cmd renderCommandEncoderWithDescriptor:pass];
        if(!enc)stop(4);
        float u[]={fmin(t,80),W,H};
        [enc setRenderPipelineState:pipeState];
        [enc setFragmentBytes:u length:sizeof u atIndex:0];
        [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
        [enc endEncoding];
        if(measuring && clock && t>0) {
            if(frames>=Limit)stop(4);
            unsigned j=frames++;
            times[j]=u[0];
            rawTimes[j]=raw;
            [image addPresentedHandler:^(id<MTLDrawable> d){
                shown[j]=d.presentedTime>0?(uint64_t)(d.presentedTime*1e9):1;
            }];
        }
        [cmd addCompletedHandler:^(id<MTLCommandBuffer> c){
            if(c.status==MTLCommandBufferStatusError) errors++;
        }];
        [cmd presentDrawable:image];
        [cmd commit];
        // Give the display a short preroll to absorb first-draw compilation.
        draws++;
        if(!running && draws>=3 && CACurrentMediaTime()-start>.25) {
            if(AudioOutputUnitStart(out))stop(5);
            running=YES;
        }
        if(t>=80) {
            done=YES;
            link.paused=YES;
            // Hold the final black frame while the last audio buffers finish.
            [NSTimer scheduledTimerWithTimeInterval:.4 repeats:NO block:^(NSTimer *timer){stop(0);}];
        }
    }
}
@end

int main(int argc,char **argv) {
    @autoreleasepool {
        const char *arg=argc>1 ? argv[1]:"";
        if(!strcmp(arg,"--version")) {puts("FLYBACK2N 1.0");return 0;}
#if DEFLATED
        unsigned char text[MSL_BYTES+1]={0};
        uLongf size=MSL_BYTES;
        if(uncompress(text,&size,scene,sizeof scene)!=Z_OK || size!=MSL_BYTES)return 6;
#else
        const unsigned char *text=scene;
#endif
        if(!strcmp(arg,"--shader"))return printf("%.*s",MSL_BYTES,(const char *)text)!=MSL_BYTES;
        gpu=MTLCreateSystemDefaultDevice();
        if(!gpu) {puts("No Metal device");return 2;}
        NSError *err=nil;
        id<MTLLibrary> lib=[gpu newLibraryWithSource:[NSString stringWithUTF8String:(const char *)text]
                                             options:nil error:&err];
        if(lib) {
            MTLRenderPipelineDescriptor *p=[MTLRenderPipelineDescriptor new];
            p.vertexFunction=[lib newFunctionWithName:[NSString stringWithUTF8String:"v"]];
            p.fragmentFunction=[lib newFunctionWithName:[NSString stringWithUTF8String:"f"]];
            p.colorAttachments[0].pixelFormat=MTLPixelFormatBGRA8Unorm;
            if(p.vertexFunction && p.fragmentFunction)
                pipeState=[gpu newRenderPipelineStateWithDescriptor:p error:&err];
        }
        if(!pipeState || !(queue=[gpu newCommandQueue])) {
            puts(err.localizedDescription.UTF8String ?: "Metal pipeline error");return 1;
        }
        if(!strcmp(arg,"--probe")) {puts(gpu.name.UTF8String);return 0;}
        measuring=!strcmp(arg,"--benchmark");
        slow=argc>2 && !strcmp(argv[2],"--60");
        hz=AudioGetHostClockFrequency();
        AudioComponentDescription type={kAudioUnitType_Output,kAudioUnitSubType_DefaultOutput,kAudioUnitManufacturer_Apple,0,0};
        AudioStreamBasicDescription fmt={Hz,kAudioFormatLinearPCM,
            kAudioFormatFlagsNativeFloatPacked|kAudioFormatFlagIsNonInterleaved,4,1,4,2,32,0};
        AURenderCallbackStruct cb={audio,NULL};
        AudioComponent comp=AudioComponentFindNext(NULL,&type);
        if(!comp || AudioComponentInstanceNew(comp,&out) ||
           AudioUnitSetProperty(out,kAudioUnitProperty_StreamFormat,kAudioUnitScope_Input,0,&fmt,sizeof fmt) ||
           AudioUnitSetProperty(out,kAudioUnitProperty_SetRenderCallback,kAudioUnitScope_Input,0,&cb,sizeof cb) ||
           AudioUnitInitialize(out)) {puts("No audio output");return 5;}
        NSApplication *app=NSApplication.sharedApplication;
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        NSScreen *s=NSScreen.mainScreen;
        if(!s)stop(2);
        Stage *stage=[[Stage alloc] initWithContentRect:s.frame styleMask:NSWindowStyleMaskBorderless
                                               backing:NSBackingStoreBuffered defer:NO];
        app.delegate=(id)stage;
        [app run];
    }
    return 0;
}
