/* What the layer classes share. */
#pragma once
#import <QuartzCore/QuartzCore.h>

/* Stores a CoreFoundation value, retained, in place of the one before. */
static inline void ca_set_retained(CFTypeRef *slot, CFTypeRef value) {
    if (value) CFRetain(value);
    if (*slot) CFRelease(*slot);
    *slot = value;
}

@interface CALayer (BittenContents)
- (void)_bn_storeContents:(id)contents;
@end
/* What a layer tells its context when it or one below it looks different. */
@interface CAContext : NSObject
@property (nonatomic, strong) CALayer *layer;
@property (readonly) uint32_t contextId;
@property (copy) NSDictionary *options;
@property CGColorSpaceRef colorSpace;
- (void)_bn_layersChanged;
@end
@interface CALayerHost : CALayer
@property (nonatomic) uint32_t contextId;
@end
@interface CALayer (BittenTree)
- (void)_bn_setContext:(CAContext *)context;
- (CAContext *)_bn_context;
- (void)_bn_changed;
- (void)_bn_render:(CGContextRef)ctx;
- (CGAffineTransform)_bn_toSuperFlipped:(BOOL)flipped;
- (CGRect)_bn_drawnRect; /* where -drawInContext: draws */
@end
