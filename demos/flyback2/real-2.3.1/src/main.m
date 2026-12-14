// FLYBACK2-REAL — Desktop player. No allocations, synthesis, file I/O or locks in audio I/O.
#import <AppKit/AppKit.h>
#import <AudioToolbox/AudioToolbox.h>
#import <CoreAudio/CoreAudio.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalDisplayLink.h>
#import <QuartzCore/QuartzCore.h>
#include <stdatomic.h>
#include <sys/resource.h>
#include "score.h"
#include "flight.h"
#include "scene.inc"
#include "sunmap.h"
#include "city.h"
#include "weather.h"

enum { Rate = 48000, Prime = Rate / 3, Seconds = 80, Samples = Rate * Seconds, Frames = 10000 };
static float music[2 * Samples];
static AudioUnit unit;
static AudioDeviceID outputID;
static bool monitor, measuring, native, initialized, playing, ending, complete, failed;
static bool highRate = true;
// Initialized before starting the unit, then owned by its render callback.
static unsigned primeFrames;
static _Atomic unsigned consumed, gaps, jumps, overloads, badTimestamps, callbacks;
static _Atomic uint64_t origin;
static double hostHz, expectedSample;
static double launch, firstVisible, firstSound, lastVisible;
static unsigned steady;
static id<MTLDevice> gpu;
static id<MTLCommandQueue> queue;
static id<MTLTexture> sunMap, weather;
static id<MTLBuffer> city;
static id<MTLLibrary> library;
static id<MTLRenderPipelineState> pipeline;
static NSString *pipelineError;
static CAMetalLayer *layer;
static CAMetalDisplayLink *clockLink;
static id activity;
static unsigned width, height, rate, submitted;
static CGSize backing;
static NSInteger screenHz;
static double potential;
static _Atomic unsigned errors;
static _Atomic uint64_t shown[Frames], gpuTime[Frames];
// Slot and producer bookkeeping is confined to the main queue. The GPU writes
// at most one future frame, and a slot cannot be recycled until its blit ends.
enum { Ring = 96, Last = 120 * Seconds };
static id<MTLCommandQueue> display;
static id<MTLTexture> movie[Ring];
static unsigned tags[Ring], readers[Ring], firstNeeded, nextFrame, running;
static bool writing[Ring];
static unsigned underruns, resyncs, minimum = Ring;
static double maxPhase;
static uint64_t cost[Frames];
static _Atomic uint64_t blitTime[Frames];
static float seconds[Frames], headroom[Frames];

static OSStatus render(void *ctx, AudioUnitRenderActionFlags *flags, const AudioTimeStamp *ts,
                       UInt32 bus, UInt32 frames, AudioBufferList *buffers) {
    (void)ctx; (void)flags; (void)bus;
    if (!buffers || buffers->mNumberBuffers != 1 || !buffers->mBuffers[0].mData ||
        buffers->mBuffers[0].mDataByteSize / 8 < frames) {
        ++gaps;
        return kAudio_ParamError;
    }
    float *dst = buffers->mBuffers[0].mData;
    // Announce the first sample's output time during silent preroll. The
    // display can already be preparing that frame before its audio callback.
    unsigned lead = MIN(primeFrames, frames);
    if (lead) {
        primeFrames -= lead;
        memset(dst, 0, lead*8);
        dst += 2*lead;
        if (lead == frames) {
            if (ts->mFlags & kAudioTimeStampHostTimeValid)
                origin = ts->mHostTime + (uint64_t)((lead + primeFrames) * hostHz / Rate);
            return noErr;
        }
    }
    unsigned pos = consumed, count = MIN(Samples - pos, frames - lead);
    if (count) {
        memcpy(dst, music + 2 * pos, 8 * count);
        if (ts->mFlags & kAudioTimeStampSampleTimeValid) {
            if (pos && fabs(ts->mSampleTime - expectedSample) > 1.01) ++jumps;
            expectedSample = ts->mSampleTime + frames;
        } else ++badTimestamps;
        uint64_t now = ts->mHostTime;
        if (!(ts->mFlags & kAudioTimeStampHostTimeValid)) {
            ++badTimestamps;
            now = AudioGetCurrentHostTime();
        }
        // Align each new output buffer to its device timestamp, correcting clock drift.
        now += (uint64_t)(lead * hostHz / Rate);
        uint64_t offset = pos * hostHz / Rate;
        origin = now > offset ? now - offset : 1;
        consumed = pos + count;
        ++callbacks;
    }
    memset(dst + count*2, 0, 8 * (frames-lead-count));
    return noErr;
}

static const AudioObjectPropertyAddress pressure = {
    kAudioDeviceProcessorOverload, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain
};
static OSStatus overload(AudioObjectID device, UInt32 n,
                         const AudioObjectPropertyAddress properties[], void *context) {
    (void)device; (void)n; (void)properties; (void)context;
    if (origin && consumed < Samples) ++overloads;
    return noErr;
}

static bool openAudio(void) {
    hostHz = AudioGetHostClockFrequency();
    AudioComponentDescription type = {kAudioUnitType_Output, kAudioUnitSubType_DefaultOutput,
                                      kAudioUnitManufacturer_Apple, 0, 0};
    AudioComponent component = AudioComponentFindNext(NULL, &type);
    AudioStreamBasicDescription format = {Rate, kAudioFormatLinearPCM,
        kAudioFormatFlagsNativeFloatPacked, 8, 1, 8, 2, 32, 0};
    AURenderCallbackStruct callback = {render, NULL};
    if (!component || AudioComponentInstanceNew(component, &unit) ||
        AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input,
                             0, &format, sizeof(format)) ||
        AudioUnitSetProperty(unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input,
                             0, &callback, sizeof(callback)) ||
        AudioUnitInitialize(unit)) return false;
    initialized = true;
    if (measuring) {
        UInt32 size = sizeof(outputID);
        if (!AudioUnitGetProperty(unit, kAudioOutputUnitProperty_CurrentDevice,
                                  kAudioUnitScope_Global, 0, &outputID, &size) && outputID)
            monitor = !AudioObjectAddPropertyListener(outputID, &pressure, overload, NULL);
    }
    return true;
}

static bool prepare(MTLPixelFormat format, bool probe) {
    NSError *e = nil;
    if (!library)
        library = [gpu newLibraryWithSource:[NSString stringWithUTF8String:shader_source]
                                     options:nil error:&e];
    if (library) {
        if (!sunMap) {
            NSMutableDictionary *stats = [NSMutableDictionary dictionary];
            city = createCity(gpu, queue, library, stats);
            if (city) weather = weatherTable(gpu, queue, library, stats);
            if (weather) sunMap = createSunMap(gpu, queue, library, probe, stats);
            if (probe) {
                NSData *data = [NSJSONSerialization dataWithJSONObject:stats options:0 error:nil];
                if (data) puts([[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding].UTF8String);
            }
            if (!sunMap) {
                pipelineError = stats[@"error"];
                fprintf(stderr, "%s\n", pipelineError.UTF8String);
                return false;
            }
        }
        MTLRenderPipelineDescriptor *p = [MTLRenderPipelineDescriptor new];
        p.vertexFunction = [library newFunctionWithName:@"vmain"];
        p.fragmentFunction = [library newFunctionWithName:@"fmain"];
        p.colorAttachments[0].pixelFormat = format;
        if (p.vertexFunction && p.fragmentFunction &&
            (pipeline = [gpu newRenderPipelineStateWithDescriptor:p error:&e])) return true;
    }
    pipelineError = e.localizedDescription ?: @"Metal シェーダーを作成できません。";
    fprintf(stderr, "%s\n", pipelineError.UTF8String);
    return false;
}

// --benchmark logs raw presentation, GPU timing and audio callback measurements.
static void report(void) {
    AudioDeviceID last = 0;
    UInt32 size = sizeof(last);
    AudioUnitGetProperty(unit, kAudioOutputUnitProperty_CurrentDevice,
                         kAudioUnitScope_Global, 0, &last, &size);
    OSStatus fault = 0;
    size = sizeof(fault);
    OSStatus query = AudioUnitGetProperty(unit, kAudioUnitProperty_LastRenderError,
                                         kAudioUnitScope_Global, 0, &fault, &size);
    AudioObjectPropertyAddress prop = pressure;
    prop.mSelector = kAudioDevicePropertyTransportType;
    UInt32 transport = 0;
    size = sizeof(transport);
    AudioObjectGetPropertyData(outputID, &prop, 0, NULL, &size, &transport);
    prop.mSelector = kAudioObjectPropertyName;
    CFStringRef name = NULL;
    size = sizeof(name);
    AudioObjectGetPropertyData(outputID, &prop, 0, NULL, &size, &name);
    struct rusage usage = {0};
    getrusage(RUSAGE_SELF, &usage);
    printf("GPU %s\nDEVICE %s\n", gpu.name.UTF8String, ((__bridge NSString *)name).UTF8String ?: "");
    if (name) CFRelease(name);
    printf("AUDIO %u %u %u %u %u %u %d %u %d %d %d\n", consumed, callbacks, gaps, jumps,
           badTimestamps, overloads, monitor, transport,
           transport && transport != kAudioDeviceTransportTypeVirtual && transport != kAudioDeviceTransportTypeAggregate,
           last && last == outputID, query ?: fault);
    printf("VIDEO %u %u %u %u %u %ld %.6f %.6f\n", width, height, rate, submitted, errors,
           usage.ru_maxrss, firstVisible-launch, firstSound-launch);
    printf("SCREEN %.0f %.0f %ld %.4f\n", backing.width, backing.height, (long)screenHz, potential);
    printf("BUFFER %u %u %u %u %.7f\n",display ? Ring : 0,underruns,resyncs,display ? minimum : 0,maxPhase);
    for (unsigned i=0; i<submitted; ++i)
        printf("%.7f %llu %llu %.4f %llu\n", seconds[i], shown[i], gpuTime[i], headroom[i],blitTime[i]);
}

static void closeAudio(void) {
    if (!unit) return;
    if (initialized) AudioOutputUnitStop(unit);
    if (monitor) AudioObjectRemovePropertyListener(outputID, &pressure, overload, NULL);
    if (initialized) AudioUnitUninitialize(unit);
    AudioComponentInstanceDispose(unit);
    unit = NULL;
}

static void fail(NSString *msg) {
    if (failed) return;
    failed = true;
    ending = true;
    clockLink.paused = YES;
    closeAudio();
    fprintf(stderr, "FLYBACK2-REAL: %s\n", msg.UTF8String);
    if (!measuring) {
        NSApp.presentationOptions = NSApplicationPresentationDefault;
        [NSApp.keyWindow orderOut:nil];
        NSAlert *alert = [NSAlert new];
        alert.messageText = @"FLYBACK II REAL 2.3.1";
        alert.informativeText = msg;
        [alert runModal];
    }
    [NSApp terminate:nil];
}

static bool draw(id<MTLCommandBuffer> command,id<MTLTexture> texture,double t,float head,unsigned part) {
    float u[24];
    flight_frame(fmin(t,Seconds),width,height,head,u);
    MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
    pass.colorAttachments[0].texture = texture;
    pass.colorAttachments[0].loadAction = part==2 ? MTLLoadActionLoad : MTLLoadActionDontCare;
    pass.colorAttachments[0].storeAction = MTLStoreActionStore;
    id<MTLRenderCommandEncoder> enc = [command renderCommandEncoderWithDescriptor:pass];
    if (!enc) { fail(@"描画処理を開始できません。"); return false; }
    [enc setRenderPipelineState:pipeline];
    [enc setFragmentTexture:sunMap atIndex:0];
    [enc setFragmentTexture:weather atIndex:1];
    [enc setFragmentBuffer:city offset:0 atIndex:1];
    [enc setFragmentBytes:u length:sizeof(u) atIndex:0];
    if (part) [enc setScissorRect:(MTLScissorRect){(part-1)*width/2,0,width/2,height}];
    [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    [enc endEncoding];
    return true;
}

static void pump(void);

// Submit one half at a time so a completed frame can be presented
// between halves. Full-size viewport, same sample positions and flight.
static void strip(unsigned n,unsigned part) {
    unsigned k=n%Ring;
    id<MTLCommandBuffer> cmd = [queue commandBuffer];
    if (!draw(cmd,movie[k],n/120.,0,part)) return;
    [cmd addCompletedHandler:^(id<MTLCommandBuffer> done) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (ending) return;
            if (done.status != MTLCommandBufferStatusCompleted) {
                ++errors;
                fail(@"先行描画に失敗しました。");
                return;
            }
            uint64_t ns = done.GPUStartTime>0 && done.GPUEndTime>done.GPUStartTime ?
                llround((done.GPUEndTime-done.GPUStartTime)*1e9) : 0;
            if (part==1) {
                cost[n]=ns;
                strip(n,2);
            } else {
                cost[n]=cost[n] && ns ? cost[n]+ns : 0;
                writing[k]=false;
                running=0;
                pump();
            }
        });
    }];
    [cmd commit];
}

static void pump(void) {
    if (nextFrame < firstNeeded) nextFrame=firstNeeded;
    if (ending || running || nextFrame>Last || nextFrame>=firstNeeded+Ring) return;
    unsigned n=nextFrame, k=n%Ring;
    if (readers[k] || writing[k]) return;
    tags[k]=n+1;
    writing[k]=true;
    running=1;
    ++nextFrame;
    strip(n,1);
}

static bool preload(void) {
    display=queue;
    if (!display) return false;
    MTLTextureDescriptor *d=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                    width:width height:height mipmapped:NO];
    d.storageMode=MTLStorageModePrivate;
    d.usage=MTLTextureUsageRenderTarget;
    for (unsigned i=0;i<Ring;i++)
        if (!(movie[i]=[gpu newTextureWithDescriptor:d])) return false;
    // The still frame at t=0 is only held during startup. Never block
    // the display link on the producer after starting playback.
    id<MTLCommandBuffer> cmd=[queue commandBuffer];
    if (!draw(cmd,movie[0],0,0,0)) return false;
    [cmd commit];
    [cmd waitUntilCompleted];
    if (cmd.status!=MTLCommandBufferStatusCompleted) return false;
    tags[0]=1;
    nextFrame=1;
    pump();
    return true;
}

static void start(double time) {
    if (playing || ending || time <= 0) return;
    if (!firstVisible) firstVisible = time;
    // Hold the first frame until 120 Hz presentation stabilizes (600 ms cap).
    if (rate == 120 && time - firstVisible < .6) {
        steady = fabs(time-lastVisible-1./120) <= .001 ? steady+1 : 0;
        lastVisible = time;
        if (steady < 16) return;
    }
    if (display && (nextFrame<Ring || running)) return;
    primeFrames = Prime;
    if (AudioOutputUnitStart(unit)) { fail(@"音声を再生できません。"); return; }
    playing = true;
}

@interface Stage : NSWindow <NSApplicationDelegate,CAMetalDisplayLinkDelegate>
@end
@implementation Stage
- (BOOL)canBecomeKeyWindow { return YES; }
- (void)keyDown:(NSEvent *)event {
    if (event.keyCode == 53 || (event.keyCode == 12 && event.modifierFlags & NSEventModifierFlagCommand))
        [NSApp terminate:nil];
    else [super keyDown:event];
}
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    (void)note;
    NSScreen *screen = self.screen ?: NSScreen.mainScreen;
    backing = [screen convertRectToBacking:screen.frame].size;
    screenHz = screen.maximumFramesPerSecond;
    potential = screen.maximumPotentialExtendedDynamicRangeColorComponentValue;
    unsigned size = native ? (unsigned)fmin(240, fmin(backing.width/16,backing.height/9)) : PLAYER_UNITS;
    width = size*16; height = size*9;
    rate = highRate && screenHz >= 120 ? 120 : 60;
    BOOL edr = native && potential > 1;
    MTLPixelFormat format = edr ? MTLPixelFormatRGBA16Float : MTLPixelFormatBGRA8Unorm;
    if (!size || !(queue = [gpu newCommandQueue]) || !prepare(format, false)) {
        fail(pipelineError ?: @"Metal を初期化できません。");
        return;
    }
    // Precompute once, keeping the audio thread independent from CPU load at the drop.
    score_render(music, Samples, Rate, 0);
    if (!openAudio()) { fail(@"音声出力を開けません。"); return; }
    activity = [NSProcessInfo.processInfo beginActivityWithOptions:NSActivityUserInitiated |
                NSActivityIdleDisplaySleepDisabled reason:@"FLYBACK II REAL 2.3.1"];
    NSApp.presentationOptions = NSApplicationPresentationHideDock | NSApplicationPresentationHideMenuBar;
    self.backgroundColor = NSColor.blackColor;
    self.releasedWhenClosed = NO;
    NSView *view = self.contentView;
    view.wantsLayer = YES;
    view.layer.backgroundColor = NSColor.blackColor.CGColor;
    if (!native && rate==120 && width==1920 && height==1080 && !preload()) {
        fail(@"先行描画を準備できません。");
        return;
    }
    layer = [CAMetalLayer layer];
    if (display) layer.framebufferOnly = NO;
    layer.device = gpu;
    layer.pixelFormat = format;
    layer.wantsExtendedDynamicRangeContent = edr;
    CGColorSpaceRef colors = CGColorSpaceCreateWithName(edr ? kCGColorSpaceExtendedLinearSRGB : kCGColorSpaceSRGB);
    if (!colors) { fail(@"画面の色空間を設定できません。"); return; }
    layer.colorspace = colors;
    CGColorSpaceRelease(colors);
    layer.opaque = YES;
    layer.displaySyncEnabled = YES;
    CGSize area = view.bounds.size;
    double scale = fmin(area.width/width, area.height/height);
    layer.frame = CGRectMake((area.width-scale*width)*.5,(area.height-scale*height)*.5,
                             scale*width,scale*height);
    [view.layer addSublayer:layer];
    layer.drawableSize = CGSizeMake(width,height);
    [self makeKeyAndOrderFront:nil];
    [NSApp activate];
    [NSCursor setHiddenUntilMouseMoves:YES];
    clockLink = [[CAMetalDisplayLink alloc] initWithMetalLayer:layer];
    clockLink.delegate = self;
    if (display) clockLink.preferredFrameLatency = 2;
    clockLink.preferredFrameRateRange = CAFrameRateRangeMake(rate,rate,rate);
    [clockLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) {
        if (ending) [timer invalidate];
        else if (CACurrentMediaTime()-launch > (playing ? 120 : 30)) fail(@"映像または音声の出力が停止しました。");
    }];
}
- (void)metalDisplayLink:(CAMetalDisplayLink *)link needsUpdate:(CAMetalDisplayLinkUpdate *)update {
    if (ending) return;
    uint64_t base = origin;
    double output = base / hostHz;
    double t = base ? fmax(0,update.targetPresentationTimestamp-output) : 0;
    if (!firstSound && consumed) firstSound = origin / hostHz;
    id<CAMetalDrawable> image = update.drawable;
    id<MTLCommandBuffer> command = [(display ?: queue) commandBuffer];
    if (!command || image.texture.width != width || image.texture.height != height ||
        image.texture.pixelFormat != layer.pixelFormat) { fail(@"描画面を取得できません。"); return; }
    float head = layer.wantsExtendedDynamicRangeContent
        ? fmin(3,fmax(1,self.screen.maximumExtendedDynamicRangeColorComponentValue)) : 0;
    bool active = playing && base && update.targetPresentationTimestamp >= output;
    unsigned slot = Ring;
    if (display) {
        unsigned frame = 0;
        if (active) {
            // Advance one distinct score sample per display tick. A long missed
            // interval can only discard obsolete frames, never repeat a frame.
            frame = MAX(1u,firstNeeded);
            if (t*120 > frame+1.25) {
                frame = MIN(Last,(unsigned)(t*120)+1);
                ++resyncs;
            }
            maxPhase = fmax(maxPhase, fabs(frame/120.-t));
            t = frame/120.;
            firstNeeded = frame+1;
        }
        unsigned k = frame%Ring;
        if (tags[k]==frame+1 && !writing[k]) {
            if (active) {
                unsigned count=1;
                while (frame+count<=Last && count<Ring) {
                    unsigned m=(k+count)%Ring;
                    if (tags[m]!=frame+count+1 || writing[m]) break;
                    ++count;
                }
                if (frame+count<=Last) minimum = MIN(minimum,count);
            }
            id<MTLBlitCommandEncoder> copy = [command blitCommandEncoder];
            if (!copy) { fail(@"転送に失敗しました。"); return; }
            [copy copyFromTexture:movie[k] toTexture:image.texture];
            [copy endEncoding];
            slot=k;
            ++readers[k];
        } else {
            ++underruns;
            minimum=0;
            // A display miss invalidates this trial. Draw the current frame
            // independently; the producer will skip any expired work.
            if (!draw(command,image.texture,t,head,0)) return;
        }
    } else if (!draw(command,image.texture,t,head,0)) return;
    unsigned index = Frames;
    if (!playing) {
        [image addPresentedHandler:^(id<MTLDrawable> d) {
            double time = d.presentedTime;
            dispatch_async(dispatch_get_main_queue(), ^{ start(time); });
        }];
    } else if (measuring && active) {
        if (submitted >= Frames) { fail(@"計測上限を超えました。"); return; }
        index = submitted++;
        if (slot<Ring) gpuTime[index]=cost[tags[slot]-1];
        seconds[index] = fmin(t,Seconds);
        headroom[index] = head;
        [image addPresentedHandler:^(id<MTLDrawable> d) {
            double time = d.presentedTime;
            shown[index] = time > 0 ? llround(time*1e9) : 1; // 0 pending, 1 dropped
        }];
    }
    [command addCompletedHandler:^(id<MTLCommandBuffer> c) {
        if (index < Frames && c.GPUStartTime > 0 && c.GPUEndTime > c.GPUStartTime)
            (slot<Ring ? blitTime : gpuTime)[index] = llround((c.GPUEndTime-c.GPUStartTime)*1e9);
        if (slot<Ring) dispatch_async(dispatch_get_main_queue(), ^{
            --readers[slot];
            pump();
        });
        if (c.status == MTLCommandBufferStatusError) {
            ++errors;
            dispatch_async(dispatch_get_main_queue(), ^{ fail(@"GPU の描画に失敗しました。"); });
        }
    }];
    [command presentDrawable:image];
    [command commit];
    if (display) pump();
    if (t >= Seconds) {
        ending = true;
        link.paused = YES;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,400*NSEC_PER_MSEC),dispatch_get_main_queue(), ^{
            if (failed) return;
            if (measuring) report();
            complete = true;
            [NSApp terminate:nil];
        });
    }
}
- (void)applicationWillTerminate:(NSNotification *)note {
    (void)note;
    ending = true;
    // Invalidate only here, regardless of setup failure, keyboard exit or natural end.
    [clockLink invalidate];
    clockLink = nil;
    closeAudio();
    if (activity) [NSProcessInfo.processInfo endActivity:activity];
    if (failed || (!complete && measuring)) exit(2);
}
@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        launch = CACurrentMediaTime();
        bool probe = false;
        for (int i=1;i<argc;i++) {
            if (!strcmp(argv[i],"--version")) { puts(PLAYER_VERSION); return 0; }
            if (!strcmp(argv[i],"--native")) native = true;
            if (!strcmp(argv[i],"--60")) highRate = false;
            if (!strcmp(argv[i],"--120")) highRate = true;
            if (!strcmp(argv[i],"--benchmark")) measuring = true;
            if (!strcmp(argv[i],"--probe")) probe = true;
        }
        gpu = MTLCreateSystemDefaultDevice();
        if (!gpu) { fprintf(stderr,"No Metal device\n"); return 2; }
        if (probe) {
            puts(gpu.name.UTF8String);
            queue = [gpu newCommandQueue];
            return queue && prepare(MTLPixelFormatBGRA8Unorm, true) &&
                   prepare(MTLPixelFormatRGBA16Float, true) ? 0 : 1;
        }
        // Refresh rate and render resolution are independent. EDR stays opt-in.
        uint32_t screens = 0;
        if (CGGetActiveDisplayList(0,NULL,&screens) || !screens) {
            fprintf(stderr,"No active display\n"); return 2;
        }
        NSApplication *app = NSApplication.sharedApplication;
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        NSScreen *screen = NSScreen.mainScreen;
        if (!screen) return 2;
        __attribute__((objc_precise_lifetime)) Stage *stage =
            [[Stage alloc] initWithContentRect:screen.frame styleMask:NSWindowStyleMaskBorderless
                                       backing:NSBackingStoreBuffered defer:NO];
        app.delegate = stage;
        [app run];
    }
    return 0;
}
