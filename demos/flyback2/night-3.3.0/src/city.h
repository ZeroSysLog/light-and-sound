// Bake static geometry before the moon atlas. Only the frame pass uses this buffer.
#ifndef FLYBACK_CITY_H
#define FLYBACK_CITY_H
static id<MTLBuffer> createCity(id<MTLDevice> device,id<MTLCommandQueue> queue,
                                 id<MTLLibrary> library, NSMutableDictionary *stats) {
    enum { X=256, Z=320, Capacity=327680, Bytes=X*Z*16+Capacity*32 };
    NSError *err = nil;
    id<MTLFunction> fn = [library newFunctionWithName:@"makeCity"];
    if (!fn) { stats[@"error"]=@"Missing makeCity"; return nil; }
    id<MTLComputePipelineState> pipeline = [device newComputePipelineStateWithFunction:fn error:&err];
    if (!pipeline) { stats[@"error"]=err.localizedDescription; return nil; }
    id<MTLBuffer> cache = [device newBufferWithLength:Bytes options:MTLResourceStorageModePrivate];
    uint32_t zeros[2] = {};
    id<MTLBuffer> count = [device newBufferWithBytes:zeros length:sizeof zeros options:MTLResourceStorageModeShared];
    id<MTLCommandBuffer> cmd = [queue commandBuffer];
    id<MTLComputeCommandEncoder> enc = [cmd computeCommandEncoder];
    if (!enc || !cache || !count) { stats[@"error"]=@"City allocation failed"; return nil; }
    [enc setComputePipelineState:pipeline];
    [enc setBuffer:cache offset:0 atIndex:0];
    [enc setBuffer:count offset:0 atIndex:1];
    [enc dispatchThreads:MTLSizeMake(X,Z,1) threadsPerThreadgroup:MTLSizeMake(8,4,1)];
    [enc endEncoding];
    [cmd commit];
    [cmd waitUntilCompleted];
    if (cmd.status!=MTLCommandBufferStatusCompleted) {
        stats[@"error"]=cmd.error.localizedDescription ?: @"City generation failed"; return nil;
    }
    uint32_t *used = count.contents;
    stats[@"city_bytes"]=@(Bytes);
    stats[@"city_records"]=@(used[0]);
    stats[@"city_gpu_ms"]=@((cmd.GPUEndTime-cmd.GPUStartTime)*1000.);
    if (used[1] || !used[0] || used[0]>Capacity) {
        stats[@"error"]=@"Invalid city size"; return nil;
    }
    return cache;
}
#endif
