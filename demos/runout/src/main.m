#import <AppKit/AppKit.h>
#import <AudioToolbox/AudioToolbox.h>
#import <CoreAudio/CoreAudio.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalDisplayLink.h>
#import <QuartzCore/QuartzCore.h>
#include <libproc.h>
#include <stdatomic.h>
#include <sys/resource.h>
#include <time.h>
#include <unistd.h>
#include "score.h"
#include "scene.inc"
#import "optics.h"

enum { BaseWidth = 1920, BaseHeight = 1080, Seconds = 80, Rate = 48000,
       RingFrames = 1 << 17, BlockFrames = 2048, MaxFrames = 10000 };
static const uint64_t totalSamples = Rate * Seconds;
static double launchTime;
static NSString *reportPath;
static BOOL requestNative;
static int exitStatus;
static dispatch_group_t synthesis;
static uint64_t hostFrequency;

typedef struct { unsigned width, height, hz; } RenderTarget;

static RenderTarget renderTarget(CGSize backing, NSInteger maximumHz, BOOL native) {
    if (!native) return (RenderTarget){BaseWidth, BaseHeight, 60};
    unsigned units = (unsigned)MAX(1., MIN(240., floor(MIN(backing.width/16., backing.height/9.))));
    unsigned hz = maximumHz >= 120 ? 120 : (unsigned)MIN(60, MAX(1, maximumHz));
    return (RenderTarget){units*16, units*9, hz};
}

static int compareTimes(const void *a, const void *b) {
    uint64_t x = *(const uint64_t *)a, y = *(const uint64_t *)b;
    return (x > y) - (x < y);
}

// These are rendering-cost boundaries evaluated on the same float as the shader.
// From 23.4, entrance() returns traceCity before any plate/atlas work. The camera
// handoff at 27.5 continues that same atlas-free city path.
static unsigned shotAt(float seconds) {
    if (seconds < 8.5f) return 0;
    if (seconds < 23.4f) return 1;
    if (seconds < 60.1f) return 2;
    return 3;
}

typedef struct {
    AudioUnit unit;
    AudioDeviceID device;
    bool overloadListener;
    bool initialized;
    _Atomic bool stop;
    _Atomic uint64_t read, written, origin, callbacks, underruns, timeJumps, overloads;
    _Atomic uint64_t missingTimestamps, missingSampleTimes;
    double nextSampleTime;
    bool hadSampleTime;
    float ring[2 * RingFrames];
} Audio;
static Audio audio;

static void fillScore(uint64_t written, unsigned count) {
    unsigned index = (unsigned)(written & (RingFrames - 1));
    score_render(audio.ring + 2 * index, count, Rate, written);
    atomic_store_explicit(&audio.written, written + count, memory_order_release);
}

static void startSynthesis(void) {
    // Prime audio before the window's first frame. Rendering never runs on the I/O thread.
    for (unsigned i = 0; i < 8 * BlockFrames; i += BlockFrames)
        fillScore(i, BlockFrames);
    synthesis = dispatch_group_create();
    dispatch_group_async(synthesis, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        uint64_t written = atomic_load(&audio.written);
        while (written < totalSamples && !atomic_load(&audio.stop)) {
            uint64_t read = atomic_load_explicit(&audio.read, memory_order_acquire);
            unsigned count = (unsigned)MIN((uint64_t)BlockFrames, totalSamples - written);
            if (written - read + count <= RingFrames) {
                fillScore(written, count);
                written += count;
            } else {
                nanosleep(&(struct timespec){0, 12000000}, NULL);
            }
        }
    });
}

static OSStatus output(void *context, AudioUnitRenderActionFlags *flags,
                       const AudioTimeStamp *stamp, UInt32 bus, UInt32 frames,
                       AudioBufferList *list) {
    (void)context; (void)flags; (void)bus;
    if (!list || list->mNumberBuffers != 1 || !list->mBuffers[0].mData ||
        list->mBuffers[0].mDataByteSize < frames * 2 * sizeof(float)) {
        atomic_fetch_add(&audio.underruns, 1);
        return kAudio_ParamError;
    }
    float *dst = list->mBuffers[0].mData;
    uint64_t read = atomic_load_explicit(&audio.read, memory_order_relaxed);
    uint64_t written = atomic_load_explicit(&audio.written, memory_order_acquire);
    unsigned count = (unsigned)MIN((uint64_t)frames, written - read);
    unsigned index = (unsigned)(read & (RingFrames - 1));
    unsigned left = MIN(count, RingFrames - index);
    memcpy(dst, audio.ring + index * 2, left * 2 * sizeof(float));
    memcpy(dst + left * 2, audio.ring, (count - left) * 2 * sizeof(float));
    memset(dst + count * 2, 0, (frames - count) * 2 * sizeof(float));
    if (read < totalSamples) {
        atomic_fetch_add(&audio.callbacks, 1);
        if (count < MIN((uint64_t)frames, totalSamples - read))
            atomic_fetch_add(&audio.underruns, 1);
        if (stamp->mFlags & kAudioTimeStampSampleTimeValid) {
            if (audio.hadSampleTime && fabs(stamp->mSampleTime - audio.nextSampleTime) > 1.01)
                atomic_fetch_add(&audio.timeJumps, 1);
            audio.nextSampleTime = stamp->mSampleTime + frames;
            audio.hadSampleTime = true;
        } else {
            audio.hadSampleTime = false;
            atomic_fetch_add(&audio.missingSampleTimes, 1);
        }
        uint64_t host = stamp->mHostTime;
        if (!(stamp->mFlags & kAudioTimeStampHostTimeValid)) {
            atomic_fetch_add(&audio.missingTimestamps, 1);
            host = AudioGetCurrentHostTime();
        }
        // This origin pairs the sample at the head of the submitted buffer with its
        // device output timestamp. Each callback corrects for clock drift.
        uint64_t offset = (uint64_t)((double)read * hostFrequency / Rate);
        atomic_store_explicit(&audio.origin, host > offset ? host - offset : 1, memory_order_release);
    }
    atomic_store_explicit(&audio.read, read + count, memory_order_release);
    return noErr;
}

static const AudioObjectPropertyAddress overloadProperty = {
    kAudioDeviceProcessorOverload, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain
};
static OSStatus overload(AudioObjectID object, UInt32 count,
                         const AudioObjectPropertyAddress properties[], void *data) {
    (void)object; (void)count; (void)properties; (void)data;
    if (atomic_load(&audio.origin) && atomic_load(&audio.read) < totalSamples)
        atomic_fetch_add(&audio.overloads, 1);
    return noErr;
}

static OSStatus configureAudio(void) {
    hostFrequency = (uint64_t)llround(AudioGetHostClockFrequency());
    AudioComponentDescription type = {kAudioUnitType_Output, kAudioUnitSubType_DefaultOutput,
                                      kAudioUnitManufacturer_Apple, 0, 0};
    AudioComponent component = AudioComponentFindNext(NULL, &type);
    if (!component) return kAudioUnitErr_FailedInitialization;
    OSStatus err = AudioComponentInstanceNew(component, &audio.unit);
    if (err) return err;
    AudioStreamBasicDescription format = {
        .mSampleRate = Rate, .mFormatID = kAudioFormatLinearPCM,
        .mFormatFlags = kAudioFormatFlagsNativeFloatPacked, .mBytesPerPacket = 8,
        .mFramesPerPacket = 1, .mBytesPerFrame = 8, .mChannelsPerFrame = 2, .mBitsPerChannel = 32
    };
    err = AudioUnitSetProperty(audio.unit, kAudioUnitProperty_StreamFormat,
                               kAudioUnitScope_Input, 0, &format, sizeof(format));
    if (err) return err;
    AURenderCallbackStruct callback = {output, NULL};
    err = AudioUnitSetProperty(audio.unit, kAudioUnitProperty_SetRenderCallback,
                               kAudioUnitScope_Input, 0, &callback, sizeof(callback));
    if (err) return err;
    err = AudioUnitInitialize(audio.unit);
    if (err) return err;
    audio.initialized = true;
    UInt32 size = sizeof(audio.device);
    err = AudioUnitGetProperty(audio.unit, kAudioOutputUnitProperty_CurrentDevice,
                               kAudioUnitScope_Global, 0, &audio.device, &size);
    if (err || audio.device == kAudioObjectUnknown) return kAudioUnitErr_NoConnection;
    if (reportPath) {
        audio.overloadListener =
            AudioObjectAddPropertyListener(audio.device, &overloadProperty, overload, NULL) == noErr;
    }
    return noErr;
}

static void stopAudio(void) {
    atomic_store(&audio.stop, true);
    if (audio.unit) {
        if (audio.initialized) AudioOutputUnitStop(audio.unit);
        if (audio.overloadListener)
            AudioObjectRemovePropertyListener(audio.device, &overloadProperty, overload, NULL);
        if (audio.initialized) AudioUnitUninitialize(audio.unit);
        AudioComponentInstanceDispose(audio.unit);
        audio.unit = NULL;
    }
}

static NSString *deviceName(void) {
    const AudioObjectPropertyAddress name = {
        kAudioObjectPropertyName, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain
    };
    CFStringRef text = NULL;
    UInt32 size = sizeof(text);
    if (AudioObjectGetPropertyData(audio.device, &name, 0, NULL, &size, &text) || !text)
        return @"";
    return CFBridgingRelease(text);
}

static UInt32 deviceTransport(void) {
    const AudioObjectPropertyAddress transport = {
        kAudioDevicePropertyTransportType, kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain
    };
    UInt32 value = 0, size = sizeof(value);
    AudioObjectGetPropertyData(audio.device, &transport, 0, NULL, &size, &value);
    return value;
}

static void writeReport(NSDictionary *report) {
    if (!reportPath) return;
    NSError *error = nil;
    NSMutableDictionary *result = [report mutableCopy];
    result[@"requested_profile"] = requestNative ? @"native" : @"baseline";
    NSData *data = [NSJSONSerialization dataWithJSONObject:result options:NSJSONWritingPrettyPrinted error:&error];
    if (!data || ![data writeToFile:reportPath options:NSDataWritingAtomic error:&error]) {
        fprintf(stderr, "RUNOUT: %s\n", error.localizedDescription.UTF8String);
        exitStatus = 2;
    }
}

@interface Stage : NSWindow
@end
@implementation Stage
- (BOOL)canBecomeKeyWindow { return YES; }
- (void)keyDown:(NSEvent *)event {
    if (event.keyCode == 53) [NSApp terminate:nil];
    else [super keyDown:event];
}
@end

@interface Player : NSObject <NSApplicationDelegate, CAMetalDisplayLinkDelegate> {
    Stage *window;
    CAMetalLayer *surface;
    CAMetalDisplayLink *displayLink;
    id<MTLDevice> device;
    id<MTLCommandQueue> queue;
    id<MTLRenderPipelineState> pipeline;
    RunoutOptics *optics;
    id activity;
    BOOL playing, ending, reported, nativeMode, apple10, edr;
    RenderTarget target;
    CGSize backingSize;
    NSInteger maximumHz;
    double potentialHeadroom, usedHeadroom, peakHeadroom;
    double firstImage, firstOutput, lastPreflight;
    unsigned steadyFrames;
    unsigned submitted, opticsFrames, opticsRequired, opticsSkipped, extendedFrames;
    _Atomic uint64_t presentedNS[MaxFrames];
    _Atomic uint64_t gpuNS[MaxFrames];
    uint8_t sceneForFrame[MaxFrames];
    float scoreTimeForFrame[MaxFrames];
    _Atomic unsigned gpuErrors;
}
@end

@implementation Player
- (void)fail:(NSString *)reason {
    if (reported) return;
    reported = YES;
    ending = YES;
    displayLink.paused = YES;
    stopAudio();
    fprintf(stderr, "RUNOUT: %s\n", reason.UTF8String);
    exitStatus = 2;
    if (reportPath) {
        NSMutableDictionary *details = [@{@"status":@"error", @"reason":reason} mutableCopy];
        if (device) details[@"gpu"] = device.name;
        if (target.hz) {
            [details addEntriesFromDictionary:@{@"width":@(target.width), @"height":@(target.height),
                @"target_hz":@(target.hz), @"screen_max_hz":@(maximumHz), @"apple_gpu_family10":@(apple10)}];
        }
        if (optics) details[@"m5_optics_status"] = optics.status;
        writeReport(details);
    }
    else {
        [NSApp setPresentationOptions:NSApplicationPresentationDefault];
        [window orderOut:nil];
        NSAlert *alert = [[NSAlert alloc] init];
        alert.messageText = @"RUNOUT";
        alert.informativeText = reason;
        [alert runModal];
    }
    [NSApp terminate:nil];
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    (void)notification;
    device = MTLCreateSystemDefaultDevice();
    if (!device) { [self fail:@"Metalを利用できる画面が見つかりません。"]; return; }
    NSScreen *screen = NSScreen.mainScreen;
    if (!screen) { [self fail:@"macOSのディスプレイに接続してください。"]; return; }
    apple10 = [device supportsFamily:MTLGPUFamilyApple10];
    nativeMode = requestNative || (!reportPath && apple10);
    backingSize = [screen convertRectToBacking:screen.frame].size;
    maximumHz = screen.maximumFramesPerSecond;
    if (backingSize.width < 16 || backingSize.height < 9 || maximumHz <= 0) {
        [self fail:@"ディスプレイのバックバッファ寸法と更新レートを取得できません。"]; return;
    }
    target = renderTarget(backingSize, maximumHz, nativeMode);
    potentialHeadroom = screen.maximumPotentialExtendedDynamicRangeColorComponentValue;
    edr = nativeMode && apple10 && potentialHeadroom > 1.;
    usedHeadroom = peakHeadroom = 1.;
    MTLPixelFormat pixelFormat = edr ? MTLPixelFormatRGBA16Float : MTLPixelFormatBGRA8Unorm;

    NSError *error = nil;
    id<MTLLibrary> library = [device newLibraryWithSource:[NSString stringWithUTF8String:shader_source]
                                                 options:nil error:&error];
    if (!library) { [self fail:error.localizedDescription]; return; }
    MTLRenderPipelineDescriptor *desc = [MTLRenderPipelineDescriptor new];
    desc.vertexFunction = [library newFunctionWithName:@"vmain"];
    desc.fragmentFunction = [library newFunctionWithName:@"fmain"];
    desc.colorAttachments[0].pixelFormat = pixelFormat;
    if (!desc.vertexFunction || !desc.fragmentFunction) { [self fail:@"シェーダーが見つかりません。"]; return; }
    pipeline = [device newRenderPipelineStateWithDescriptor:desc error:&error];
    queue = [device newCommandQueue];
    if (!pipeline || !queue) { [self fail:error.localizedDescription ?: @"Metalの初期化に失敗しました。"]; return; }
    optics = [[RunoutOptics alloc] initWithDevice:device queue:queue enableNative:nativeMode];
    if (!optics.atlas) { [self fail:@"回折テクスチャを確保できません。"]; return; }
    OSStatus audioErr = configureAudio();
    if (audioErr) {
        [self fail:[NSString stringWithFormat:@"音声出力を開けませんでした（%d）。", (int)audioErr]];
        return;
    }
    startSynthesis();
    activity = [NSProcessInfo.processInfo beginActivityWithOptions:NSActivityUserInitiated |
                NSActivityIdleDisplaySleepDisabled reason:@"RUNOUT playback"];

    NSMenu *menu = [NSMenu new];
    NSMenuItem *appItem = [menu addItemWithTitle:@"RUNOUT" action:nil keyEquivalent:@""];
    NSMenu *appMenu = [NSMenu new];
    [appMenu addItemWithTitle:@"Quit RUNOUT" action:@selector(terminate:) keyEquivalent:@"q"];
    appItem.submenu = appMenu;
    NSApp.mainMenu = menu;
    NSApp.presentationOptions = NSApplicationPresentationHideDock | NSApplicationPresentationHideMenuBar;
    window = [[Stage alloc] initWithContentRect:screen.frame styleMask:NSWindowStyleMaskBorderless
                                        backing:NSBackingStoreBuffered defer:NO];
    window.title = @"RUNOUT";
    window.backgroundColor = NSColor.blackColor;
    window.opaque = YES;
    window.hasShadow = NO;
    window.releasedWhenClosed = NO;
    NSView *view = window.contentView;
    view.wantsLayer = YES;
    view.layer.backgroundColor = NSColor.blackColor.CGColor;
    surface = [CAMetalLayer layer];
    surface.device = device;
    surface.pixelFormat = pixelFormat;
    surface.wantsExtendedDynamicRangeContent = edr;
    CGColorSpaceRef colorSpace = CGColorSpaceCreateWithName(edr ? kCGColorSpaceExtendedLinearSRGB : kCGColorSpaceSRGB);
    if (!colorSpace) { [self fail:@"ディスプレイの出力色空間を初期化できません。"]; return; }
    surface.colorspace = colorSpace;
    CGColorSpaceRelease(colorSpace);
    surface.opaque = YES;
    surface.framebufferOnly = YES;
    surface.displaySyncEnabled = YES;
    NSRect area = view.bounds;
    CGFloat scale = MIN(area.size.width / target.width, area.size.height / target.height);
    surface.frame = CGRectMake((area.size.width - scale * target.width) * .5,
                               (area.size.height - scale * target.height) * .5,
                               scale * target.width, scale * target.height);
    [view.layer addSublayer:surface];
    surface.drawableSize = CGSizeMake(target.width, target.height);
    [window makeKeyAndOrderFront:nil];
    [NSApp activate];
    [NSCursor setHiddenUntilMouseMoves:YES];

    displayLink = [[CAMetalDisplayLink alloc] initWithMetalLayer:surface];
    displayLink.delegate = self;
    float hz = (float)target.hz;
    displayLink.preferredFrameRateRange = CAFrameRateRangeMake(hz, hz, hz);
    [displayLink addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    [NSTimer scheduledTimerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) {
        if (self->ending) { [timer invalidate]; return; }
        if (CACurrentMediaTime() - launchTime > (self->playing ? 120 : 30)) {
            [timer invalidate];
            [self fail:@"画面または音声出力から上映完了を確認できませんでした。"];
        }
    }];
}

- (void)beginPlayback:(double)presentTime {
    if (playing || ending || presentTime <= 0) return;
    if (!firstImage) firstImage = presentTime;
    // Hold frame zero until ProMotion settles, for at most 600 ms.
    // The audio clock and every measured animation frame start together.
    if (target.hz == 120 && presentTime - firstImage < .60) {
        double interval = presentTime - lastPreflight;
        lastPreflight = presentTime;
        steadyFrames = fabs(interval - 1./120) <= .001 ? steadyFrames + 1 : 0;
        if (steadyFrames < 16) return;
    }
    OSStatus err = AudioOutputUnitStart(audio.unit);
    if (err) {
        [self fail:[NSString stringWithFormat:@"音声の再生を開始できませんでした（%d）。",(int)err]];
        return;
    }
    playing = YES;
}

- (void)metalDisplayLink:(CAMetalDisplayLink *)link needsUpdate:(CAMetalDisplayLinkUpdate *)update {
    (void)link;
    if (ending) return;
    uint64_t origin = atomic_load_explicit(&audio.origin, memory_order_acquire);
    double soundTime = (double)origin / hostFrequency;
    double when = update.targetPresentationTimestamp;
    double playhead = origin ? MAX(0., when - soundTime) : 0.;
    if (origin && firstOutput == 0.) firstOutput = soundTime;
    id<CAMetalDrawable> drawable = update.drawable;
    id<MTLCommandBuffer> command = [queue commandBuffer];
    if (!command || !drawable) { [self fail:@"Metalの描画バッファを取得できません。"]; return; }
    if (drawable.texture.width != target.width || drawable.texture.height != target.height ||
        drawable.texture.pixelFormat != surface.pixelFormat) {
        [self fail:[NSString stringWithFormat:@"要求した %u×%u の描画面を取得できません。",target.width,target.height]];
        return;
    }
    float uniforms[8] = {(float)drawable.texture.width, (float)drawable.texture.height,
                         (float)MIN(playhead, Seconds), 0};
    score_light_ages(uniforms[2], &uniforms[4]);
    if (edr) {
        usedHeadroom = fmin(3., fmax(1., window.screen.maximumExtendedDynamicRangeColorComponentValue));
        peakHeadroom = fmax(peakHeadroom, usedHeadroom);
        uniforms[7] = (float)usedHeadroom;
    }
    unsigned shot = shotAt(uniforms[2]);
    BOOL requiresOptics = nativeMode && shot != 2;
    BOOL withOptics = requiresOptics && [optics encode:command seconds:uniforms[2] lightAges:&uniforms[4]];
    uniforms[3] = withOptics ? 1.f : 0.f;
    MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
    pass.colorAttachments[0].texture = drawable.texture;
    pass.colorAttachments[0].loadAction = MTLLoadActionDontCare;
    pass.colorAttachments[0].storeAction = MTLStoreActionStore;
    id<MTLRenderCommandEncoder> encoder = [command renderCommandEncoderWithDescriptor:pass];
    if (!encoder) { [self fail:@"描画コマンドを開始できませんでした。"]; return; }
    [encoder setRenderPipelineState:pipeline];
    [encoder setFragmentBytes:uniforms length:sizeof(uniforms) atIndex:0];
    [encoder setFragmentTexture:optics.atlas atIndex:0];
    [encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    [encoder endEncoding];
    if (!playing) {
        [drawable addPresentedHandler:^(id<MTLDrawable> frame) {
            double time = frame.presentedTime;
            if (time > 0) dispatch_async(dispatch_get_main_queue(), ^{ [self beginPlayback:time]; });
        }];
    }
    unsigned record = MaxFrames;
    if (reportPath && origin) {
        if (submitted == MaxFrames) { [self fail:@"フレーム計測領域の上限を超えました。"]; return; }
        record = submitted++;
        opticsFrames += withOptics ? 1 : 0;
        opticsRequired += requiresOptics ? 1 : 0;
        opticsSkipped += nativeMode && shot == 2 ? 1 : 0;
        extendedFrames += usedHeadroom > 1. ? 1 : 0;
        sceneForFrame[record] = (uint8_t)shot;
        scoreTimeForFrame[record] = uniforms[2];
        [drawable addPresentedHandler:^(id<MTLDrawable> frame) {
            // 0 marks a pending callback; 1 marks a confirmed dropped drawable.
            double time = frame.presentedTime;
            atomic_store(&self->presentedNS[record], time > 0 ? (uint64_t)llround(time * 1e9) : 1);
        }];
    }
    [command addCompletedHandler:^(id<MTLCommandBuffer> buffer) {
        if (record != MaxFrames && buffer.GPUStartTime > 0 && buffer.GPUEndTime > buffer.GPUStartTime)
            atomic_store(&self->gpuNS[record], (uint64_t)llround((buffer.GPUEndTime-buffer.GPUStartTime)*1e9));
        if (buffer.status == MTLCommandBufferStatusError) {
            atomic_fetch_add(&self->gpuErrors, 1);
            NSString *reason = buffer.error.localizedDescription ?: @"Metalの描画が失敗しました。";
            dispatch_async(dispatch_get_main_queue(), ^{ [self fail:reason]; });
        }
    }];
    [command presentDrawable:drawable];
    [command commit];
    if (playhead >= Seconds) {
        ending = YES;
        link.paused = YES;
        // Let the final drawable appear and the hardware consume the last output buffer.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 400 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            [self finish];
        });
    }
}

- (NSDictionary *)sceneGPUTimes:(unsigned *)missing {
    NSArray *names = @[@"opening", @"descent", @"city", @"reveal"];
    NSMutableDictionary *report = [NSMutableDictionary dictionary];
    NSMutableData *scratch = [NSMutableData dataWithLength:sizeof(uint64_t)*submitted];
    uint64_t *times = scratch.mutableBytes;
    for (unsigned scene = 0; scene < names.count; ++scene) {
        unsigned n = 0;
        for (unsigned i = 0; i < submitted; ++i) {
            if (sceneForFrame[i] != scene) continue;
            uint64_t value = atomic_load(&gpuNS[i]);
            if (value) times[n++] = value;
            else ++*missing;
        }
        if (n) {
            qsort(times,n,sizeof(*times),compareTimes);
            report[names[scene]] = @{@"frames":@(n), @"p50_ms":@(times[(n-1)/2]/1e6),
                @"p95_ms":@(times[(95*n+99)/100-1]/1e6), @"max_ms":@(times[n-1]/1e6)};
        } else report[names[scene]] = @{@"frames":@0};
    }
    return report;
}

- (void)finish {
    if (reportPath) {
        unsigned displayed = 0, dropped = 0, pending = 0, slow = 0, late = 0;
        unsigned sceneIntervals[4] = {0}, sceneLate[4] = {0};
        uint64_t sceneWorst[4] = {0};
        NSMutableArray *lateFrames = [NSMutableArray array];
        uint64_t intervalLimit = (uint64_t)llround(1.5e9 / target.hz);
        uint64_t previous = 0, first = 0, worst = 0;
        for (unsigned i = 0; i < submitted; ++i) {
            uint64_t now = atomic_load(&presentedNS[i]);
            if (!now) { ++pending; continue; }
            if (now == 1) { ++dropped; continue; }
            if (!first) first = now;
            if (previous && now > previous) {
                uint64_t interval = now - previous;
                if (interval > 25000000) ++slow;
                // Across a cut, attribute the wait to the incoming displayed frame.
                unsigned shot = sceneForFrame[i];
                ++sceneIntervals[shot];
                if (interval > intervalLimit) {
                    ++late;
                    ++sceneLate[shot];
                    [lateFrames addObject:@{@"submitted_index":@(i), @"score_s":@(scoreTimeForFrame[i]),
                        @"interval_ms":@(interval/1e6), @"incoming_gpu_ms":@(atomic_load(&gpuNS[i])/1e6)}];
                }
                sceneWorst[shot] = MAX(sceneWorst[shot], interval);
                worst = MAX(worst, interval);
            } else if (previous) {
                ++dropped;
                continue;
            }
            previous = now;
            ++displayed;
        }
        double span = (previous - first) / 1e9;
        double fps = displayed > 1 && span > 0 ? (displayed - 1) / span : 0;
        double fraction = displayed > 1 ? (double)slow / (displayed - 1) : 1.;
        double modeFraction = displayed > 1 ? (double)late / (displayed - 1) : 1.;
        uint64_t samples = atomic_load(&audio.read), gaps = atomic_load(&audio.underruns);
        uint64_t overloadCount = atomic_load(&audio.overloads), jumps = atomic_load(&audio.timeJumps);
        UInt32 transport = deviceTransport();
        BOOL physical = transport && transport != kAudioDeviceTransportTypeVirtual &&
                        transport != kAudioDeviceTransportTypeAggregate;
        AudioDeviceID finalDevice = kAudioObjectUnknown;
        UInt32 size = sizeof(finalDevice);
        AudioUnitGetProperty(audio.unit, kAudioOutputUnitProperty_CurrentDevice,
                             kAudioUnitScope_Global, 0, &finalDevice, &size);
        OSStatus renderError = noErr;
        size = sizeof(renderError);
        OSStatus renderQuery = AudioUnitGetProperty(audio.unit, kAudioUnitProperty_LastRenderError,
                                                   kAudioUnitScope_Global, 0, &renderError, &size);
        BOOL audioOK = samples == totalSamples && !gaps && !jumps && !overloadCount &&
                       !atomic_load(&audio.missingTimestamps) && !atomic_load(&audio.missingSampleTimes) &&
                       audio.overloadListener && physical && finalDevice == audio.device &&
                       !renderQuery && !renderError;
        BOOL framesOK = span >= 79.9 && modeFraction <= .001 && fps >= target.hz * (59.5/60.) &&
                        !pending && !atomic_load(&gpuErrors);
        BOOL opticsOK = !nativeMode || (apple10 && optics.enabled && opticsRequired > 0 &&
                        opticsFrames == opticsRequired && opticsRequired + opticsSkipped == submitted);
        unsigned missingGPUTimes = 0;
        NSDictionary *sceneTimes = [self sceneGPUTimes:&missingGPUTimes];
        NSArray *names = @[@"opening", @"descent", @"city", @"reveal"];
        NSMutableDictionary *visibleIntervals = [NSMutableDictionary dictionary];
        for (unsigned shot = 0; shot < names.count; ++shot)
            visibleIntervals[names[shot]] = @{@"intervals":@(sceneIntervals[shot]),
                @"intervals_over_limit":@(sceneLate[shot]), @"worst_interval_ms":@(sceneWorst[shot]/1e6)};
        BOOL passed = audioOK && framesOK && opticsOK && !missingGPUTimes;
        struct rusage_info_v4 usage = {0};
        proc_pid_rusage(getpid(), RUSAGE_INFO_V4, (rusage_info_t *)&usage);
        struct rusage memory = {0};
        getrusage(RUSAGE_SELF, &memory);
        double filmHeight = fmin(target.height,target.width/2.25);
        unsigned filmRows = (unsigned)(floor((target.height+filmHeight)/2.-.5) -
                                       ceil((target.height-filmHeight)/2.-.5) + 1);
        exitStatus = passed ? 0 : 1;
        writeReport(@{@"status":passed ? @"pass" : @"fail", @"reason":passed ? @"completed" :
                     @"One or more measured acceptance conditions were unmet.",
                     @"profile":nativeMode ? @"native" : @"baseline", @"gpu":device.name,
                     @"apple_gpu_family10":@(apple10),
                     @"m5_optics_enabled":@(optics.enabled), @"m5_optics_status":optics.status,
                     @"m5_optics_frames":@(opticsFrames), @"m5_optics_coverage_pass":nativeMode ? @(opticsOK) : NSNull.null,
                     @"m5_optics_required_frames":@(opticsRequired),
                     @"m5_optics_skipped_invisible_frames":@(opticsSkipped),
                     @"gpu_phase_start_seconds":@[@0,@8.5,@23.4,@60.1],
                     @"optics_atlas_width":@(optics.atlas.width), @"optics_atlas_height":@(optics.atlas.height),
                     @"width":@(target.width), @"height":@(target.height),
                     @"picture_width":@(target.width), @"picture_height":@(filmRows),
                     @"screen_backing_width":@(backingSize.width), @"screen_backing_height":@(backingSize.height),
                     @"target_hz":@(target.hz), @"screen_max_hz":@(maximumHz),
                     @"edr_layer":@(edr), @"pixel_format":edr ? @"RGBA16Float" : @"BGRA8Unorm",
                     @"color_space":edr ? @"extendedLinearSRGB" : @"sRGB",
                     @"display_potential_headroom":@(potentialHeadroom),
                     @"used_headroom_last":@(usedHeadroom), @"used_headroom_peak":@(peakHeadroom),
                     @"frames_with_extended_headroom":@(extendedFrames),
                     @"gpu_time_by_scene":sceneTimes, @"missing_gpu_times":@(missingGPUTimes),
                     @"present_intervals_by_scene":visibleIntervals,
                     @"late_presentations":lateFrames,
                     @"display_pass":@(framesOK), @"audio_pass":@(audioOK),
                     @"first_image_ms":@((firstImage - launchTime)*1000),
                     @"first_audio_ms":@((firstOutput - launchTime)*1000),
                     @"duration_s":@(span), @"presented_frames":@(displayed),
                     @"submitted_frames":@(submitted), @"dropped_drawables":@(dropped),
                     @"pending_present_callbacks":@(pending), @"display_fps":@(fps),
                     @"intervals_over_25ms":@(slow), @"fraction_over_25ms":@(fraction),
                     @"interval_limit_ms":@(intervalLimit/1e6), @"intervals_over_limit":@(late),
                     @"fraction_over_limit":@(modeFraction),
                     @"worst_interval_ms":@(worst / 1e6), @"gpu_errors":@(atomic_load(&gpuErrors)),
                     @"audio_device":deviceName(), @"audio_transport":@(transport),
                     @"physical_audio_route":@(physical), @"sample_rate":@(Rate),
                     @"submitted_audio_frames":@(samples), @"expected_audio_frames":@(totalSamples),
                     @"audio_callbacks":@(atomic_load(&audio.callbacks)), @"audio_buffer_underruns":@(gaps),
                     @"audio_sample_time_jumps":@(jumps), @"device_io_overloads":@(overloadCount),
                     @"device_overload_monitor":@(audio.overloadListener),
                     @"audio_route_unchanged":@(finalDevice == audio.device),
                     @"audio_last_render_error":@(renderQuery ? renderQuery : renderError),
                     @"missing_audio_host_timestamps":@(atomic_load(&audio.missingTimestamps)),
                     @"missing_audio_sample_times":@(atomic_load(&audio.missingSampleTimes)),
                     @"peak_footprint_bytes":@(usage.ri_lifetime_max_phys_footprint),
                     @"peak_resident_bytes":@(memory.ru_maxrss)});
        reported = YES;
    }
    [NSApp terminate:nil];
}

- (void)applicationWillTerminate:(NSNotification *)notification {
    (void)notification;
    ending = YES;
    if (reportPath && !reported) {
        writeReport(@{@"status":@"error", @"reason":@"Playback was interrupted."});
        exitStatus = 2;
    }
    // Finish, Esc and setup failures converge here. Invalidate each link only once.
    CAMetalDisplayLink *link = displayLink;
    displayLink = nil;
    [link invalidate];
    stopAudio();
    if (activity) [NSProcessInfo.processInfo endActivity:activity];
    if (exitStatus) exit(exitStatus);
}
@end

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        launchTime = CACurrentMediaTime();
        for (int i = 1; i < argc; ++i) {
            if (!strcmp(argv[i], "--version")) {
                puts("RUNOUT 1.0.5");
                return 0;
            }
            if (!strcmp(argv[i], "--native")) requestNative = YES;
            if (!strcmp(argv[i], "--benchmark")) {
                if (i + 1 >= argc) { fprintf(stderr, "Missing benchmark JSON path\n"); return 2; }
                reportPath = [NSString stringWithUTF8String:argv[++i]];
                if (!reportPath.isAbsolutePath) { fprintf(stderr, "Use an absolute report path\n"); return 2; }
            }
        }
        if (reportPath && !MTLCreateSystemDefaultDevice()) {
            writeReport(@{@"status":@"error", @"reason":@"No Metal device is visible in this session."});
            return 2;
        }
        uint32_t screenCount = 0;
        if (CGGetActiveDisplayList(0, NULL, &screenCount) != kCGErrorSuccess || !screenCount) {
            fprintf(stderr, "RUNOUT: no active display is visible in this session.\n");
            writeReport(@{@"status":@"error", @"reason":@"No active display is visible in this session."});
            return 2;
        }
        NSApplication *app = NSApplication.sharedApplication;
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        __attribute__((objc_precise_lifetime)) Player *delegate = [Player new];
        app.delegate = delegate;
        [app run];
        (void)delegate;
    }
    return exitStatus;
}
