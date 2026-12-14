#ifndef FLYBACK_WEATHER_H
#define FLYBACK_WEATHER_H
static id<MTLTexture> weatherTable(id<MTLDevice> device,id<MTLCommandQueue> queue,
                                   id<MTLLibrary> library, NSMutableDictionary *stats) {
    enum { W=6912, H=5376 };
    NSError *err=nil;
    id<MTLFunction> fn=[library newFunctionWithName:@"makeLut"];
    if (!fn) { stats[@"error"]=@"Missing makeLut"; return nil; }
    id<MTLComputePipelineState> pipeline=[device newComputePipelineStateWithFunction:fn error:&err];
    if (!pipeline) { stats[@"error"]=err.localizedDescription; return nil; }
    MTLTextureDescriptor *d=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRG16Float
                                                  width:W height:H mipmapped:NO];
    d.usage=MTLTextureUsageShaderWrite|MTLTextureUsageShaderRead;
    d.storageMode=MTLStorageModePrivate;
    id<MTLTexture> lut=[device newTextureWithDescriptor:d];
    id<MTLCommandBuffer> cmd=[queue commandBuffer];
    id<MTLComputeCommandEncoder> enc=[cmd computeCommandEncoder];
    if (!enc || !lut) { stats[@"error"]=@"Weather allocation failed"; return nil; }
    [enc setComputePipelineState:pipeline];
    [enc setTexture:lut atIndex:0];
    [enc dispatchThreads:MTLSizeMake(W,H,1) threadsPerThreadgroup:MTLSizeMake(8,4,1)];
    [enc endEncoding];
    [cmd commit];
    [cmd waitUntilCompleted];
    if (cmd.status!=MTLCommandBufferStatusCompleted) {
        stats[@"error"]=cmd.error.localizedDescription ?: @"Weather generation failed"; return nil;
    }
    stats[@"weather_gpu_ms"]=@((cmd.GPUEndTime-cmd.GPUStartTime)*1000.);
    return lut;
}
#endif
