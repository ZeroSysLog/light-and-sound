// One frame per Metal command. The readback command and CPU scan are never timed.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CommonCrypto/CommonDigest.h>
#include <math.h>
#include "flight.h"
#include "sunmap.h"

enum { W = 1920, H = 1080, Warm = 2, Samples = 20 };

static NSString *digest(NSData *data) {
    unsigned char sha[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes,(CC_LONG)data.length,sha);
    NSMutableString *s = [NSMutableString string];
    for (unsigned k=0;k<sizeof(sha);k++) [s appendFormat:@"%02x",sha[k]];
    return s;
}

static int finish(NSMutableDictionary *report, NSString *status, NSString *reason) {
    report[@"status"] = status;
    if (reason) report[@"reason"] = reason;
    NSData *json = [NSJSONSerialization dataWithJSONObject:report options:0 error:nil];
    if (!json || fwrite(json.bytes,1,json.length,stdout)!=json.length) return 1;
    return [status isEqual:@"measured"] ? 0 : [status isEqual:@"inconclusive"] ? 2 : 1;
}

static BOOL complete(id<MTLCommandBuffer> cmd) {
    [cmd commit];
    [cmd waitUntilCompleted];
    return cmd.status==MTLCommandBufferStatusCompleted;
}

static NSDictionary *inspect(id<MTLBuffer> read, BOOL linear, unsigned stride) {
    float srgb[256];
    for (int i=0;i<256;i++) {
        float v=i/255.f;
        srgb[i]=v<=.04045f ? v/12.92f : powf((v+.055f)/1.055f,2.4f);
    }
    unsigned invalid=0, transparent=0, edr=0;
    float low=1e9f, high=0, peak=0;
    double total=0;
    for (unsigned y=0;y<H;y++) {
        const uint8_t *row=(const uint8_t *)read.contents+stride*y;
        for (unsigned x=0;x<W;x++) {
            float r,g,b,a;
            if (linear) {
                const __fp16 *p=(const __fp16 *)row+4*x;
                r=p[0]; g=p[1]; b=p[2]; a=p[3];
            } else {
                const uint8_t *p=row+4*x;
                r=srgb[p[2]]; g=srgb[p[1]]; b=srgb[p[0]]; a=p[3]/255.f;
            }
            if (!isfinite(r)||!isfinite(g)||!isfinite(b)||!isfinite(a)) { ++invalid; continue; }
            float l=.2126f*r+.7152f*g+.0722f*b, v=fmaxf(r,fmaxf(g,b));
            total+=l; low=fminf(low,l); high=fmaxf(high,l); peak=fmaxf(peak,v);
            transparent+=a!=1; edr+=v>1;
        }
    }
    unsigned valid=W*H-invalid;
    return @{@"nonfinite":@(invalid), @"nonopaque":@(transparent), @"pixels_over_1":@(edr),
             @"peak_rgb":@(peak), @"min_y":@(valid?low:0), @"max_y":@(high),
             @"mean_y":@(valid?total/valid:0)};
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        if (argc<4) return 1;
        BOOL linear=!strcmp(argv[2],"edr");
        if (!linear && strcmp(argv[2],"sdr")) return 1;
        unsigned stride=(W*(linear?8:4)+255)&~255;
        MTLPixelFormat format=linear ? MTLPixelFormatRGBA16Float : MTLPixelFormatBGRA8Unorm;
        float headroom=linear ? 3 : 0;
        NSMutableArray *rows=[NSMutableArray array];
        NSMutableDictionary *report=[@{@"width":@(W),@"height":@(H),@"format":linear?@"RGBA16Float":@"BGRA8Unorm",
            @"linear_headroom":@(headroom), @"warmups":@(Warm), @"repeats":@(Samples), @"times":rows} mutableCopy];
        NSData *data=[NSData dataWithContentsOfFile:[NSString stringWithUTF8String:argv[1]]];
        if (!data) return finish(report,@"error",@"Cannot read archived MSL");
        report[@"msl_sha256"]=digest(data);
        id<MTLDevice> device=MTLCreateSystemDefaultDevice();
        uint32_t screens=0;
        CGError displayStatus=CGGetActiveDisplayList(0,NULL,&screens);
        report[@"display_query"]=@(displayStatus);
        if (displayStatus==kCGErrorSuccess) report[@"active_displays"]=@(screens);
        NSMutableArray *names=[NSMutableArray array];
        for (id<MTLDevice> gpu in MTLCopyAllDevices()) [names addObject:gpu.name];
        report[@"devices"]=names;
        report[@"default_device"]=device.name ?: [NSNull null];
        if (!device) return finish(report,@"inconclusive",@"No Metal GPU in this session");
        report[@"gpu"]=device.name;
        NSError *error=nil;
        NSString *src=[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        id<MTLLibrary> lib=[device newLibraryWithSource:src options:nil error:&error];
        if (!lib) return finish(report,@"error",error.localizedDescription);
        MTLRenderPipelineDescriptor *desc=[MTLRenderPipelineDescriptor new];
        desc.vertexFunction=[lib newFunctionWithName:@"vmain"];
        desc.fragmentFunction=[lib newFunctionWithName:@"fmain"];
        desc.colorAttachments[0].pixelFormat=format;
        if (!desc.vertexFunction||!desc.fragmentFunction)
            return finish(report,@"error",@"Missing vertex or fragment function");
        id<MTLRenderPipelineState> pipe=[device newRenderPipelineStateWithDescriptor:desc error:&error];
        if (!pipe) return finish(report,@"error",error.localizedDescription);
        MTLTextureDescriptor *td=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:format
                                      width:W height:H mipmapped:NO];
        td.storageMode=MTLStorageModePrivate;
        td.usage=MTLTextureUsageRenderTarget;
        id<MTLTexture> target=[device newTextureWithDescriptor:td];
        id<MTLBuffer> read=[device newBufferWithLength:stride*H options:MTLResourceStorageModeShared];
        id<MTLCommandQueue> queue=[device newCommandQueue];
        if (!target||!read||!queue) return finish(report,@"inconclusive",@"GPU resource allocation failed");
        NSMutableDictionary *stats=[NSMutableDictionary dictionary];
        id<MTLTexture> sunMap=createSunMap(device,queue,lib,YES,stats);
        report[@"sunmap"]=stats;
        if (!sunMap) return finish(report,@"error",stats[@"error"]);
        MTLRenderPassDescriptor *pass=[MTLRenderPassDescriptor renderPassDescriptor];
        pass.colorAttachments[0].texture=target;
        pass.colorAttachments[0].loadAction=MTLLoadActionDontCare;
        pass.colorAttachments[0].storeAction=MTLStoreActionStore;
        BOOL sane=YES;
        for (int i=3;i<argc;i++) {
            float t=strtof(argv[i],NULL), f[24];
            flight_frame(t,W,H,headroom,f);
            NSMutableArray *ms=[NSMutableArray array];
            for (int k=0;k<Warm+Samples;k++) {
                @autoreleasepool {
                    id<MTLCommandBuffer> cmd=[queue commandBuffer];
                    id<MTLRenderCommandEncoder> enc=[cmd renderCommandEncoderWithDescriptor:pass];
                    if (!enc) return finish(report,@"error",@"No frame encoder");
                    [enc setRenderPipelineState:pipe];
                    [enc setFragmentTexture:sunMap atIndex:0];
                    [enc setFragmentBytes:f length:sizeof(f) atIndex:0];
                    [enc drawPrimitives:MTLPrimitiveTypeTriangle vertexStart:0 vertexCount:3];
                    [enc endEncoding];
                    if (!complete(cmd)) return finish(report,@"error",cmd.error.localizedDescription);
                    double dt=(cmd.GPUEndTime-cmd.GPUStartTime)*1000;
                    if (!(cmd.GPUStartTime>0 && isfinite(dt) && dt>0))
                        return finish(report,@"inconclusive",@"GPU timestamps missing");
                    if (k>=Warm) [ms addObject:@(dt)];
                }
            }
            id<MTLCommandBuffer> copy=[queue commandBuffer];
            id<MTLBlitCommandEncoder> blit=[copy blitCommandEncoder];
            if (!blit) return finish(report,@"error",@"No readback encoder");
            [blit copyFromTexture:target sourceSlice:0 sourceLevel:0 sourceOrigin:MTLOriginMake(0,0,0)
                        sourceSize:MTLSizeMake(W,H,1) toBuffer:read destinationOffset:0
            destinationBytesPerRow:stride destinationBytesPerImage:stride*H];
            [blit endEncoding];
            if (!complete(copy)) return finish(report,@"error",copy.error.localizedDescription);
            NSDictionary *pixels=inspect(read,linear,stride);
            sane &= ![pixels[@"nonfinite"] unsignedIntValue] && ![pixels[@"nonopaque"] unsignedIntValue]
                    && ([pixels[@"max_y"] doubleValue]>0 || t>=79.5f);
            NSArray *sorted=[ms sortedArrayUsingSelector:@selector(compare:)];
            double median=([sorted[(Samples-1)/2] doubleValue]+[sorted[Samples/2] doubleValue])*.5;
            [rows addObject:@{@"seconds":@(t), @"gpu_ms":ms, @"median_ms":@(median),
                              @"p95_ms":sorted[(95*Samples+99)/100-1], @"pixels":pixels}];
            fprintf(stderr,"%s %8.4f s  median %6.3f ms  mean Y %.4f\n",argv[2],t,median,[pixels[@"mean_y"] doubleValue]);
        }
        return sane ? finish(report,@"measured",nil)
                    : finish(report,@"error",@"Nonfinite, nonopaque or blank capture");
    }
}
