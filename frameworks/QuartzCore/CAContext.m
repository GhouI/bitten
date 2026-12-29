/* Layers other processes host, and the layer classes without a renderer.
 *
 * A CAContext's layer tree is shown wherever a CALayerHost carries its id. A
 * host draws the layers themselves when the context is its own process's, and
 * copies of them, new with each change, when it is another's (CALayerLink.m). */
#import "CALayerLink.h"
#include <pthread.h>

@interface CATransaction (BittenCommit)
+ (void)addCommitHandler:(void (^)(void))block forPhase:(int)phase;
@end

static NSMapTable<NSNumber *, CAContext *> *contexts; /* this process's, by id; weak */
static NSHashTable<CALayerHost *> *hosts;             /* of those contexts; weak */
@implementation CAContext {
    BNLayerSource *_source;
    BOOL _waiting;
    pthread_t _committing; /* the thread that does, or NULL */
}
+ (instancetype)contextWithCGSConnection:(uint32_t)connection options:(NSDictionary *)options {
    CAContext *c = [self new];
    c->_source = [BNLayerSource new];
    c->_contextId = c->_source.contextId;
    c.options = options;
    @synchronized([CAContext class]) {
        if (!contexts) contexts = [NSMapTable strongToWeakObjectsMapTable];
        [contexts setObject:c forKey:@(c->_contextId)];
    }
    return c;
}
+ (instancetype)remoteContextWithOptions:(NSDictionary *)options { return [self contextWithCGSConnection:0 options:options]; }
+ (instancetype)localContextWithOptions:(NSDictionary *)options { return [self contextWithCGSConnection:0 options:options]; }
+ (instancetype)remoteContext { return [self contextWithCGSConnection:0 options:nil]; }
- (void)setLayer:(CALayer *)layer {
    if (layer == _layer) return;
    if ([_layer _bn_context] == self) [_layer _bn_setContext:nil];
    _layer = layer;
    [layer _bn_setContext:self];
    [self _bn_layersChanged];
}
/* The hosts see the changes of a transaction together, when it is committed. */
- (void)_bn_layersChanged {
    @synchronized(self) {
        /* laying out and displaying the layers for a commit changes them too */
        if (_waiting || (_committing && pthread_equal(_committing, pthread_self()))) return;
        _waiting = YES;
    }
    [CATransaction addCommitHandler:^{ [self _bn_commit]; } forPhase:1];
}
- (void)_bn_commit {
    @synchronized(self) {
        _waiting = NO;
        _committing = pthread_self();
    }
    [_source publish:_layer];
    @synchronized(self) { _committing = NULL; }
    NSMutableArray *showing = [NSMutableArray array];
    @synchronized([CAContext class]) {
        for (CALayerHost *h in hosts) if (h.contextId == _contextId) [showing addObject:h];
    }
    for (CALayerHost *h in showing) [h _bn_changed];
}
- (void)invalidate {
    self.layer = nil;
    _source = nil;
}
/* Fences keep two processes' commits together; commits here are not split. */
- (uint32_t)createFencePort { return 0; }
- (void)setFencePort:(uint32_t)port {}
- (void)setFencePort:(uint32_t)port commitHandler:(void (^)(void))handler { if (handler) handler(); }
- (void)invalidateFences {}
@end

@implementation CALayerHost {
    BNRemoteLayers *_remote;
}
- (void)setContextId:(uint32_t)contextId {
    if (contextId == _contextId) return;
    _contextId = contextId;
    CAContext *own;
    @synchronized([CAContext class]) {
        own = [contexts objectForKey:@(contextId)];
        if (!hosts) hosts = [NSHashTable weakObjectsHashTable];
        if (own) [hosts addObject:self];
    }
    _remote = own || !contextId ? nil : [BNRemoteLayers layersOfContext:contextId];
    [_remote addHost:self];
    [self _bn_changed];
}
/* A context's layers stand upright by themselves: whether they run down is up
 * to their own geometryFlipped, whatever the host is among. Chromium has a
 * flipped layer on either side and expects its page upright. */
- (void)drawInContext:(CGContextRef)ctx {
    CALayer *root = _remote.layer;
    if (!_remote) @synchronized([CAContext class]) { root = [contexts objectForKey:@(_contextId)].layer; }
    if (!root) return;
    CGContextSaveGState(ctx);
    CGContextConcatCTM(ctx, [root _bn_toSuperFlipped:root.geometryFlipped != self.contentsAreFlipped]);
    [root _bn_render:ctx];
    CGContextRestoreGState(ctx);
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
