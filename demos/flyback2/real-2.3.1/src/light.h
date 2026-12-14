#ifndef FLYBACK_LIGHT_H
#define FLYBACK_LIGHT_H
enum { LightWidth=1024, LightHeight=512, LightBytes=LightWidth*LightHeight*16 };
static BOOL createLight(id<MTLDevice> device,id<MTLCommandQueue> queue,id<MTLLibrary> library,
                        id<MTLBuffer> cache,NSMutableDictionary *stats){
    id<MTLFunction> fn=[library newFunctionWithName:@"makeLight"];
    NSError *err=nil;
    if(!fn){stats[@"error"]=@"Missing makeLight";return NO;}
    id<MTLComputePipelineState> pipe=[device newComputePipelineStateWithFunction:fn error:&err];
    if(!pipe){stats[@"error"]=err.localizedDescription;return NO;}
    id<MTLCommandBuffer> cmd=[queue commandBuffer];
    id<MTLComputeCommandEncoder> enc=[cmd computeCommandEncoder];
    if(!enc){stats[@"error"]=@"Light encoder failed";return NO;}
    [enc setComputePipelineState:pipe];
    [enc setBuffer:cache offset:0 atIndex:0];
    [enc dispatchThreads:MTLSizeMake(LightWidth,LightHeight,1) threadsPerThreadgroup:MTLSizeMake(8,4,1)];
    [enc endEncoding];
    [cmd commit];
    [cmd waitUntilCompleted];
    if(cmd.status!=MTLCommandBufferStatusCompleted){
        stats[@"error"]=cmd.error.localizedDescription ?: @"Light generation failed";return NO;
    }
    stats[@"light_gpu_ms"]=@((cmd.GPUEndTime-cmd.GPUStartTime)*1000.);
    stats[@"light_bytes"]=@(LightBytes);
    return YES;
}
#endif
