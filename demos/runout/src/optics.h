#import <Foundation/Foundation.h>
#import <Metal/Metal.h>

/* One atlas on the same serial command queue as the scene. Encode before
 * opening the render encoder, then bind atlas at fragment texture index 0. */
@interface RunoutOptics : NSObject
@property(nonatomic, readonly) BOOL enabled;
@property(nonatomic, readonly) NSString *status;
@property(nonatomic, readonly) id<MTLTexture> atlas;
- (instancetype)initWithDevice:(id<MTLDevice>)device queue:(id<MTLCommandQueue>)queue enableNative:(BOOL)native;
- (BOOL)encode:(id<MTLCommandBuffer>)command seconds:(float)seconds lightAges:(const float *)ages;
@end
