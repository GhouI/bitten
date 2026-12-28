/* Layers other processes host, and the layer classes without a renderer.
 *
 * On macOS a CAContext's layer tree is shown wherever a CALayerHost carries
 * its id, in any process. Here a host draws the tree of a context of its own
 * process; one from another process stays empty, and programs hand surfaces
 * over with IOSurface ports instead. */
#import <QuartzCore/QuartzCore.h>
#include <unistd.h>

@interface CAContext : NSObject
@property (strong) CALayer *layer;
@property (readonly) uint32_t contextId;
@property (copy) NSDictionary *options;
@property CGColorSpaceRef colorSpace;
@end
static NSMapTable<NSNumber *, CAContext *> *contexts;
@implementation CAContext
+ (instancetype)contextWithCGSConnection:(uint32_t)connection options:(NSDictionary *)options {
    CAContext *c = [self new];
    static _Atomic uint32_t last;
    c->_contextId = ((uint32_t)getpid() << 8) + ++last;
    c.options = options;
    @synchronized(self) {
        if (!contexts) contexts = [NSMapTable strongToWeakObjectsMapTable];
        [contexts setObject:c forKey:@(c->_contextId)];
    }
    return c;
}
+ (instancetype)remoteContextWithOptions:(NSDictionary *)options { return [self contextWithCGSConnection:0 options:options]; }
+ (instancetype)localContextWithOptions:(NSDictionary *)options { return [self contextWithCGSConnection:0 options:options]; }
+ (instancetype)remoteContext { return [self contextWithCGSConnection:0 options:nil]; }
- (void)invalidate { self.layer = nil; }
/* Fences keep two processes' commits together; commits here are not split. */
- (uint32_t)createFencePort { return 0; }
- (void)setFencePort:(uint32_t)port {}
- (void)setFencePort:(uint32_t)port commitHandler:(void (^)(void))handler { if (handler) handler(); }
- (void)invalidateFences {}
@end

@interface CALayerHost : CALayer
@property (nonatomic) uint32_t contextId;
@end
@implementation CALayerHost
- (void)setContextId:(uint32_t)contextId {
    _contextId = contextId;
    [self setNeedsDisplay];
}
- (void)drawInContext:(CGContextRef)ctx {
    CAContext *c;
    @synchronized([CAContext class]) { c = [contexts objectForKey:@(_contextId)]; }
    [c.layer renderInContext:ctx];
}
@end

@interface CATransformLayer : CALayer
@end
@implementation CATransformLayer
@end

/* The HDR description of a layer's contents; the display is SDR. */
@interface CAEDRMetadata : NSObject
@end
@implementation CAEDRMetadata
+ (CAEDRMetadata *)HDR10MetadataWithDisplayInfo:(NSData *)display contentInfo:(NSData *)content opticalOutputScale:(float)scale {
    return [self new];
}
+ (CAEDRMetadata *)HDR10MetadataWithMinLuminance:(float)min maxLuminance:(float)max opticalOutputScale:(float)scale {
    return [self new];
}
+ (CAEDRMetadata *)HLGMetadata { return [self new]; }
+ (BOOL)isAvailable { return NO; }
@end

NSString *const kCATransactionDisableActions = @"kCATransactionDisableActions";
NSString *const CADynamicRangeAutomatic = @"automatic";
NSString *const CADynamicRangeStandard = @"standard";
NSString *const CADynamicRangeConstrainedHigh = @"constrainedHigh";
NSString *const CADynamicRangeHigh = @"high";
