#import "optics.h"
#include "optics.reference.h"
#include "optics.inc"

@implementation RunoutOptics {
    id<MTLComputePipelineState> _aperture, _propagate, _irradiance;
    id<MTLBuffer> _left, _right, _amplitudes;
}

- (instancetype)initWithDevice:(id<MTLDevice>)device queue:(id<MTLCommandQueue>)queue enableNative:(BOOL)native {
    self = [super init];
    if (!self) return nil;

    MTLTextureDescriptor *desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA16Float
                                                                                    width:1 height:1 mipmapped:NO];
    desc.storageMode = MTLStorageModeShared;
    desc.usage = MTLTextureUsageShaderRead;
    id<MTLTexture> neutral = [device newTextureWithDescriptor:desc];
    if (!neutral) return nil;
    const __fp16 black[4] = {0,0,0,1};
    [neutral replaceRegion:MTLRegionMake2D(0,0,1,1) mipmapLevel:0 withBytes:black bytesPerRow:sizeof(black)];
    _atlas = neutral;
    _status = @"baseline requested";
    if (!native) return self;
    if (@available(macOS 26.0,*)) {
        if (![device supportsFamily:MTLGPUFamilyApple10]) { _status = @"Apple GPU family 10 required"; return self; }
        NSError *error = nil;
        MTLCompileOptions *options = [MTLCompileOptions new];
        options.languageVersion = MTLLanguageVersion4_0;
        id<MTLLibrary> lib = [device newLibraryWithSource:[NSString stringWithUTF8String:optics_source]
                                                 options:options error:&error];
        if (lib) {
            id<MTLComputePipelineState> (^build)(NSString *) = ^id<MTLComputePipelineState>(NSString *name) {
                id<MTLFunction> f = [lib newFunctionWithName:name];
                if (!f) return nil;
                NSError *issue = nil;
                id<MTLComputePipelineState> pipeline = [device newComputePipelineStateWithFunction:f error:&issue];
                if (!pipeline) self->_status = issue.localizedDescription ?: name;
                return pipeline;
            };
            _aperture = build(@"aperture");
            _propagate = build(@"propagate");
            _irradiance = build(@"irradiance");
        } else {
            _status = error.localizedDescription ?: @"MSL 4 optics compilation failed";
            return self;
        }
        if (!_aperture || !_propagate || !_irradiance) {
            if ([_status isEqual:@"baseline requested"]) _status = @"MPP kernel unavailable";
            return self;
        }
        if (4 * _propagate.threadExecutionWidth > _propagate.maxTotalThreadsPerThreadgroup) {
            _status = @"four SIMD groups unavailable";
            return self;
        }
        _left = [device newBufferWithLength:6*64*32*sizeof(__fp16) options:MTLResourceStorageModePrivate];
        _right = [device newBufferWithLength:3*32*64*sizeof(__fp16) options:MTLResourceStorageModeShared];
        _amplitudes = [device newBufferWithLength:6*64*64*sizeof(float) options:MTLResourceStorageModePrivate];
        desc.width = 64; desc.height = 64;
        desc.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
        id<MTLTexture> atlas = [device newTextureWithDescriptor:desc];
        if (!_left || !_right || !_amplitudes || !atlas) { _status = @"optics allocation failed"; return self; }
        __fp16 *basis = _right.contents;
        for (int b = 0; b < 3; ++b) for (int slot = 0; slot < 16; ++slot) for (int x = 0; x < 64; ++x) {
            float phase = optics_wave_number(b)*optics_x_path(slot,x);
            int i = (b*32 + 2*slot)*64 + x;
            basis[i] = (__fp16)cosf(phase); basis[i+64] = (__fp16)sinf(phase);
        }
        _atlas = atlas;
        _enabled = YES;
        float maxError = 0.f;
        for (int trial=0; trial<2; ++trial) {
            const float ages[3] = {trial ? 0.07f : 4.f, trial ? 0.31f : 4.f, trial ? 0.01f : 4.f};
            float seconds = trial ? 36.75f : 2.f, controls[4];
            optics_controls(seconds,ages,controls);
            id<MTLCommandBuffer> cmd = [queue commandBuffer];
            if (![self encode:cmd seconds:seconds lightAges:ages]) { _enabled = NO; break; }
            [cmd commit];
            [cmd waitUntilCompleted];
            if (cmd.status != MTLCommandBufferStatusCompleted) {
                _status = cmd.error.localizedDescription ?: @"MPP self-test dispatch failed";
                _enabled = NO; break;
            }
            // Diagnostic-only reads, after both tensor and resolve dispatches complete.
            for (int y=2; y<64; y+=9) {
                __fp16 row[64*4];
                [_atlas getBytes:row bytesPerRow:sizeof(row) fromRegion:MTLRegionMake2D(0,y,64,1) mipmapLevel:0];
                for (int x=1; x<64; x+=5) {
                    float expected[3]; optics_pixel(x,y,controls,expected);
                    for (int k=0; k<3; ++k) {
                        float got = (float)row[4*x+k], delta = fabsf(got-expected[k]);
                        maxError = isfinite(got) ? fmaxf(maxError,delta) : INFINITY;
                    }
                    if (row[4*x+3] != 1) maxError = INFINITY;
                }
            }
        }
        if (maxError > 0.012f) { _enabled = NO; _status = [NSString stringWithFormat:@"MPP self-test error %.5g",maxError]; }
        if (!_enabled) {
            if ([_status isEqual:@"baseline requested"]) _status = @"MPP encoder creation failed";
            _atlas = neutral;
        } else {
            _status = [NSString stringWithFormat:@"Apple10 MPP FP16 tensor diffraction, max abs error %.5g",maxError];
        }
    } else {
        _status = @"macOS 26 required for MPP";
    }
    return self;
}

- (BOOL)encode:(id<MTLCommandBuffer>)command seconds:(float)seconds lightAges:(const float *)ages {
    if (!_enabled || !command) return NO;
    id<MTLComputeCommandEncoder> pass = [command computeCommandEncoder];
    if (!pass) return NO;
    float controls[4]; optics_controls(seconds,ages,controls);
    [pass setComputePipelineState:_aperture];
    [pass setBuffer:_left offset:0 atIndex:0];
    [pass setBytes:controls length:sizeof(controls) atIndex:1];
    [pass dispatchThreads:MTLSizeMake(16,64,3) threadsPerThreadgroup:MTLSizeMake(16,4,1)];
    [pass memoryBarrierWithScope:MTLBarrierScopeBuffers];
    [pass setComputePipelineState:_propagate];
    [pass setBuffer:_right offset:0 atIndex:1];
    [pass setBuffer:_amplitudes offset:0 atIndex:2];
    [pass dispatchThreadgroups:MTLSizeMake(2,2,6) threadsPerThreadgroup:MTLSizeMake(4*_propagate.threadExecutionWidth,1,1)];
    [pass memoryBarrierWithScope:MTLBarrierScopeBuffers];
    [pass setComputePipelineState:_irradiance];
    [pass setBuffer:_amplitudes offset:0 atIndex:0];
    [pass setTexture:_atlas atIndex:0];
    [pass dispatchThreads:MTLSizeMake(64,64,1) threadsPerThreadgroup:MTLSizeMake(8,8,1)];
    [pass endEncoding];
    return YES;
}
@end
