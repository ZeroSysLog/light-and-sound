#ifndef FLYBACK_REAL_SUNMAP_H
#define FLYBACK_REAL_SUNMAP_H
#import <Metal/Metal.h>
#import <QuartzCore/QuartzCore.h>
#import <CommonCrypto/CommonDigest.h>
#include <math.h>

// The city and sun are static. Render the light-space surface once per process,
// before the first output frame. The player never transfers this texture to the CPU.
static id<MTLTexture> sunMapError(NSMutableDictionary *stats, NSString *message) {
    stats[@"error"] = message ?: @"Sun depth setup failed";
    return nil;
}

static id<MTLTexture> createSunMap(id<MTLDevice> device, id<MTLCommandQueue> queue,
                                  id<MTLLibrary> library, BOOL verify,
                                  NSMutableDictionary *stats) {
    enum { W = 4096, H = 2048, Pitch = 4*W, Bytes = H*Pitch };
    double start = CACurrentMediaTime();
    stats[@"success"] = @NO;
    stats[@"width"] = @(W);
    stats[@"height"] = @(H);
    stats[@"format"] = @"R32Float";
    NSError *error = nil;
    MTLRenderPipelineDescriptor *d = [MTLRenderPipelineDescriptor new];
    d.vertexFunction = [library newFunctionWithName:@"vmain"];
    d.fragmentFunction = [library newFunctionWithName:@"sunDepth"];
    d.colorAttachments[0].pixelFormat = MTLPixelFormatR32Float;
    if (!d.vertexFunction || !d.fragmentFunction)
        return sunMapError(stats, @"Missing vmain/sunDepth");
    id<MTLRenderPipelineState> pipe = [device newRenderPipelineStateWithDescriptor:d error:&error];
    if (!pipe) return sunMapError(stats, error.localizedDescription);
    MTLTextureDescriptor *td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatR32Float
                                                  width:W height:H mipmapped:NO];
    td.storageMode = MTLStorageModePrivate;
    td.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    id<MTLTexture> map = [device newTextureWithDescriptor:td];
    if (!map) return sunMapError(stats, @"Cannot allocate sun depth texture");
    MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
    pass.colorAttachments[0].texture = map;
    pass.colorAttachments[0].loadAction = MTLLoadActionDontCare;
    pass.colorAttachments[0].storeAction = MTLStoreActionStore;
    id<MTLCommandBuffer> cmd = [queue commandBuffer];
    id<MTLRenderCommandEncoder> encoder = [cmd renderCommandEncoderWithDescriptor:pass];
    if (!encoder) return sunMapError(stats, @"Cannot encode sun depth pass");
    [encoder setRenderPipelineState:pipe];
    [encoder drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
    [encoder endEncoding];
    [cmd commit];
    [cmd waitUntilCompleted];
    stats[@"setup_ms_excluding_readback"] = @((CACurrentMediaTime()-start)*1000.);
    if (cmd.status != MTLCommandBufferStatusCompleted)
        return sunMapError(stats, cmd.error.localizedDescription);
    double ms = (cmd.GPUEndTime-cmd.GPUStartTime)*1000.;
    stats[@"gpu_ms"] = cmd.GPUStartTime>0 && ms>0 && isfinite(ms) ? @(ms) : NSNull.null;
    if (verify) {
        // Runs only in diagnostic and export processes, outside all draw timings.
        id<MTLBuffer> read = [device newBufferWithLength:Bytes options:MTLResourceStorageModeShared];
        id<MTLCommandBuffer> copy = [queue commandBuffer];
        id<MTLBlitCommandEncoder> blit = [copy blitCommandEncoder];
        if (!read || !blit) return sunMapError(stats, @"Cannot read sun depth texture");
        [blit copyFromTexture:map sourceSlice:0 sourceLevel:0 sourceOrigin:MTLOriginMake(0,0,0)
                   sourceSize:MTLSizeMake(W,H,1) toBuffer:read destinationOffset:0
       destinationBytesPerRow:Pitch destinationBytesPerImage:Bytes];
        [blit endEncoding];
        [copy commit];
        [copy waitUntilCompleted];
        if (copy.status != MTLCommandBufferStatusCompleted)
            return sunMapError(stats, copy.error.localizedDescription);
        unsigned char hash[CC_SHA256_DIGEST_LENGTH];
        CC_SHA256(read.contents, Bytes, hash);
        NSMutableString *hex = [NSMutableString string];
        for (unsigned i=0; i<sizeof hash; i++) [hex appendFormat:@"%02x", hash[i]];
        stats[@"texture_sha256"] = hex;
    }
    stats[@"success"] = @YES;
    return map;
}
#endif
