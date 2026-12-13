@import Cocoa;
@import MetalKit;
@import AVFAudio;

// 24 kHz stereo PCM, 80 s. Multi-character constants spell WAV tags on arm64.
int W[1920011];
MUSIC
AVAudioPlayer *a;
id q,p;
int z;
@interface V:MTKView
@end
@implementation V
-(void)drawRect:(NSRect)r{
    float t=a.currentTime;
    if(!a.playing)exit(0);
    id b=[q commandBuffer];
    id e=[b renderCommandEncoderWithDescriptor:self.currentRenderPassDescriptor];
    if(!e)return;
    [e setRenderPipelineState:p];
    [e setFragmentBytes:&t length:4 atIndex:0];
    [e drawPrimitives:3 vertexStart:0 vertexCount:3];
    [e endEncoding];
    id w=self.currentDrawable;
    if(z)[w addPresentedHandler:^(id<MTLDrawable>d){printf("%f %f\n",t,d.presentedTime);}];
    [b presentDrawable:w];
    [b commit];
}
@end
int main(int n,char**v){
    @autoreleasepool{
        id d=MTLCreateSystemDefaultDevice();
        id l=[d newLibraryWithSource:@"SHADER" options:0 error:0];
        MTLRenderPipelineDescriptor*h=[MTLRenderPipelineDescriptor new];
        h.vertexFunction=[l newFunctionWithName:@"v"];
        h.fragmentFunction=[l newFunctionWithName:@"f"];
        h.colorAttachments[0].pixelFormat=80;
        p=[d newRenderPipelineStateWithDescriptor:h error:0];
        q=[d newCommandQueue];
        if(!p||!q)return 2;
        memcpy(W,(int[]){'FFIR',7680036,'EVAW',' tmf',16,131073,24000,96000,1048580,'atad',7680000},44);
        music((short*)(W+11));
        a=[[AVAudioPlayer alloc]initWithData:[NSData dataWithBytes:W length:sizeof W] error:0];
        z=n>1;
        if(z&&*v[1]==63){puts([[d name]UTF8String]);return !a;}
        NSApplication*A=NSApplication.sharedApplication;
        [A setActivationPolicy:0];
        V*x=[[V alloc]initWithFrame:NSMakeRect(0,0,1280,720) device:d];
        x.autoResizeDrawable=0;
        x.layer.contentsGravity=@"resizeAspect";
        [NSEvent addLocalMonitorForEventsMatchingMask:1024 handler:^NSEvent*(NSEvent*e){exit(0);}];
        [A activate];
        [a prepareToPlay];
        if(![a play])return 3;
        [x enterFullScreenMode:NSScreen.mainScreen withOptions:nil];
        x.drawableSize=CGSizeMake(1280,720);
        [NSCursor hide];
        [A run];
    }
}
