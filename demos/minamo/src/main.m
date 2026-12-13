// MINAMO | water as percussion. Persistent objects live for the single screening.
#import <Cocoa/Cocoa.h>
#import <QuartzCore/CAMetalDisplayLink.h>
#import <Metal/Metal.h>
#import <AudioToolbox/AudioToolbox.h>
#import <CoreAudio/CoreAudio.h>
#include "scene.inc"
#include "music.h"
#include "wave.h"

#define N 3072000
static float pcm[2*N];
static AudioUnit au;
static unsigned pos, gaps; // accessed by main only after AudioOutputUnitStop
static _Atomic uint64_t start;
static double hz, previous;
static id<MTLCommandQueue> queue;
static id<MTLComputePipelineState> pipes[2];
static id<MTLTexture> field;
static NSScreen *screen;
static int warm;
static NSApplication *app;
static CAMetalDisplayLink *linkClock;

static void finish(void){
    [linkClock invalidate];
    AudioOutputUnitStop(au);
    printf("A %u %u\n",pos,gaps);
    [app terminate:nil];
}

static OSStatus out(void *p,AudioUnitRenderActionFlags *f,const AudioTimeStamp *ts,
                    UInt32 bus,UInt32 n,AudioBufferList *a){
    unsigned i=pos,j=MIN(N-i,n);
    float *d=a->mBuffers[0].mData;
    if(j){
        if((ts->mFlags&3)!=3 || (i && fabs(ts->mSampleTime-previous)>1)) gaps++;
        previous=ts->mSampleTime+n;
        start=ts->mHostTime-(uint64_t)(i*(hz/48000));
        memcpy(d,pcm+i*2,8*j);
        pos=i+j;
    }
    memset(d+j*2,0,8*(n-j));
    return 0;
}

@interface S:NSWindow
@end
@implementation S
-(BOOL)canBecomeKeyWindow{return YES;}
-(void)keyDown:(NSEvent*)e{
    finish();
}
-(void)metalDisplayLink:(CAMetalDisplayLink*)l needsUpdate:(CAMetalDisplayLinkUpdate*)a{
    uint64_t b=start;
    float t=b?fmax(0,a.targetPresentationTimestamp-b/hz):0;
    if(t>=64.1){finish();return;}
    id<CAMetalDrawable> d=a.drawable;
    id<MTLCommandBuffer> c=[queue commandBuffer];
    static float u[MX*MY+2];
    u[0]=t; u[1]=screen.maximumExtendedDynamicRangeColorComponentValue;
    waves(t,u+2);
    for(int i=0;i<2;i++){
        id<MTLTexture> z=i?d.texture:field;
        id<MTLComputeCommandEncoder> e=[c computeCommandEncoder];
        [e setComputePipelineState:pipes[i]];
        [e setBytes:u length:sizeof(u) atIndex:0];
        [e setTexture:z atIndex:0];
        if(i)[e setTexture:field atIndex:1];
        [e dispatchThreads:MTLSizeMake(z.width,z.height,1) threadsPerThreadgroup:MTLSizeMake(16,8,1)];
        [e endEncoding];
    }
    if(b && t<64) [d addPresentedHandler:^(id<MTLDrawable> v){
        printf("%.7f %.9f\n",t,v.presentedTime);
    }];
    [c presentDrawable:d];
    [c commit];
    if(++warm==48 && AudioOutputUnitStart(au)) finish();
}
@end

int main(int argc,char**argv){@autoreleasepool{
    int arg=argc>1 && argv[1][0]=='-' && argv[1][1]=='-'?argv[1][2]:0;
    if(arg=='v'){printf("MINAMO 1.0");return 0;}

    id<MTLDevice> g=MTLCreateSystemDefaultDevice();
    if(!g)return 2;

    id<MTLLibrary> lib=[g newLibraryWithSource:shader_string options:nil error:0];
    for(int i=0;i<2;i++){
        id<MTLFunction> f=[lib newFunctionWithName:i?@"k":@"w"];
        if(!f || !(pipes[i]=[g newComputePipelineStateWithFunction:f error:0]))return 1;
    }
    if(arg=='p')return 0;
    queue=[g newCommandQueue];
    MTLTextureDescriptor *m=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA16Float width:480 height:768 mipmapped:NO];
    m.usage=MTLTextureUsageShaderRead|MTLTextureUsageShaderWrite;
    field=[g newTextureWithDescriptor:m];
    app=[NSApplication sharedApplication];

    screen=NSScreen.mainScreen;
    if(!screen || !field)return 2;
    NSRect r=screen.frame;
    S *s=[[S alloc]initWithContentRect:r styleMask:0 backing:NSBackingStoreBuffered defer:NO];
    NSView *v=s.contentView;
    s.backgroundColor=NSColor.blackColor;

    CAMetalLayer *z=[CAMetalLayer layer];
    z.device=g;
    z.pixelFormat=MTLPixelFormatRGBA16Float;
    z.framebufferOnly=NO;
    z.wantsExtendedDynamicRangeContent=YES;
    z.colorspace=CGColorSpaceCreateWithName(kCGColorSpaceExtendedLinearSRGB);
    v.layer=z; v.wantsLayer=YES;
    z.contentsGravity=@"resizeAspect";
    int dim=arg=='b'?120:189;

    z.drawableSize=CGSizeMake(dim*16,dim*9);
    int rate=dim==120?60:120;
    CAMetalDisplayLink *l=[[CAMetalDisplayLink alloc]initWithMetalLayer:z];
    l.delegate=(id)s; linkClock=l;
    l.preferredFrameRateRange=(CAFrameRateRange){rate,rate,rate};
    printf("V %d %d %d\n",dim*16,dim*9,rate);
    hz=AudioGetHostClockFrequency();
    static AudioComponentDescription ac={kAudioUnitType_Output,kAudioUnitSubType_DefaultOutput,kAudioUnitManufacturer_Apple};
    static AudioStreamBasicDescription fmt={48000,kAudioFormatLinearPCM,kAudioFormatFlagsNativeFloatPacked,8,1,8,2,32};
    static AURenderCallbackStruct cb={out};
    if(AudioComponentInstanceNew(AudioComponentFindNext(0,&ac),&au)||
       AudioUnitSetProperty(au,kAudioUnitProperty_StreamFormat,kAudioUnitScope_Input,0,&fmt,sizeof fmt)||
       AudioUnitSetProperty(au,kAudioUnitProperty_SetRenderCallback,kAudioUnitScope_Input,0,&cb,sizeof cb)||
       AudioUnitInitialize(au))return 3;
    synth(pcm);
    app.presentationOptions=NSApplicationPresentationHideDock|NSApplicationPresentationHideMenuBar;
    [s makeKeyAndOrderFront:nil];
    [app activate];
    [NSCursor setHiddenUntilMouseMoves:YES];
    [l addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    [app run];
    return 0;
}}
