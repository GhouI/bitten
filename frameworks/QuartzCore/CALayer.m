/* Core Animation's layers: the tree, geometry and drawing. A layer tree
 * draws through CoreGraphics with -renderInContext:: background, contents,
 * the layer's own drawing (-drawInContext: or its delegate), sublayers in
 * zPosition order under masksToBounds, then the border. Transforms apply
 * their affine part; filters and masks are kept but not drawn. */
#import "CALayerTree.h"
#include <math.h>
#include <string.h>

@interface NSObject (BNLayers)
- (void)_bn_layersChanged; /* AppKit's views */
- (void)_bn_layerNeedsDisplay:(BOOL)own;
- (void)incrementUseCount; /* IOSurface, which Foundation implements */
- (void)decrementUseCount;
@end

static BOOL is_surface(id contents) {
    static Class surface_class;
    if (!surface_class) surface_class = NSClassFromString(@"IOSurface");
    return surface_class && [contents isKindOfClass:surface_class];
}

@implementation CALayer {
    CGRect _bounds;
    CGPoint _position, _anchorPoint;
    CATransform3D _transform, _sublayerTransform;
    NSMutableArray<CALayer *> *_sublayers;
    __weak CALayer *_superlayer;
    CGColorRef _backgroundColor, _borderColor, _shadowColor;
    CGPathRef _shadowPath;
    NSMutableDictionary<NSString *, CAAnimation *> *_animations;
    NSMutableArray<NSString *> *_animationOrder;
    BOOL _needsDisplay, _needsLayout;
    __weak CAContext *_context; /* whose layer this is */
}
@synthesize zPosition = _zPosition, anchorPointZ = _anchorPointZ, hidden = _hidden, doubleSided = _doubleSided,
            geometryFlipped = _geometryFlipped, mask = _mask, masksToBounds = _masksToBounds,
            contents = _contents, contentsRect = _contentsRect, contentsGravity = _contentsGravity,
            contentsScale = _contentsScale, contentsCenter = _contentsCenter, contentsFormat = _contentsFormat,
            contentsHeadroom = _contentsHeadroom, minificationFilter = _minificationFilter,
            magnificationFilter = _magnificationFilter, minificationFilterBias = _minificationFilterBias,
            opaque = _opaque, needsDisplayOnBoundsChange = _needsDisplayOnBoundsChange,
            drawsAsynchronously = _drawsAsynchronously, edgeAntialiasingMask = _edgeAntialiasingMask,
            allowsEdgeAntialiasing = _allowsEdgeAntialiasing, cornerRadius = _cornerRadius,
            maskedCorners = _maskedCorners, cornerCurve = _cornerCurve, borderWidth = _borderWidth,
            opacity = _opacity, allowsGroupOpacity = _allowsGroupOpacity, compositingFilter = _compositingFilter,
            filters = _filters, backgroundFilters = _backgroundFilters, shouldRasterize = _shouldRasterize,
            rasterizationScale = _rasterizationScale, shadowOpacity = _shadowOpacity, shadowOffset = _shadowOffset,
            shadowRadius = _shadowRadius, autoresizingMask = _autoresizingMask, actions = _actions, name = _name,
            delegate = _delegate, style = _style, beginTime = _beginTime, timeOffset = _timeOffset,
            duration = _duration, repeatDuration = _repeatDuration, repeatCount = _repeatCount, speed = _speed,
            autoreverses = _autoreverses, fillMode = _fillMode;

+ (instancetype)layer { return [self new]; }
+ (id)defaultValueForKey:(NSString *)key { return nil; }
+ (BOOL)needsDisplayForKey:(NSString *)key { return NO; }
+ (id<CAAction>)defaultActionForKey:(NSString *)event { return nil; }

- (instancetype)init {
    if ((self = [super init])) {
        _anchorPoint = CGPointMake(0.5, 0.5);
        _transform = _sublayerTransform = CATransform3DIdentity;
        _opacity = 1;
        _contentsRect = CGRectMake(0, 0, 1, 1);
        _contentsCenter = CGRectMake(0, 0, 1, 1);
        _contentsGravity = kCAGravityResize;
        _contentsScale = 1;
        _contentsFormat = @"RGBA8Uint";
        _minificationFilter = _magnificationFilter = kCAFilterLinear;
        _maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner | kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner;
        _cornerCurve = kCACornerCurveCircular;
        _doubleSided = YES;
        _allowsGroupOpacity = YES;
        _rasterizationScale = 1;
        _shadowOffset = CGSizeMake(0, -3);
        _shadowRadius = 3;
        _speed = 1;
        _fillMode = kCAFillModeRemoved;
        _edgeAntialiasingMask = kCALayerLeftEdge | kCALayerRightEdge | kCALayerBottomEdge | kCALayerTopEdge;
        CGColorRef black = CGColorCreateGenericGray(0, 1);
        _shadowColor = black;
    }
    return self;
}

- (instancetype)initWithLayer:(id)other {
    if ((self = [self init])) {
        CALayer *l = other;
        _bounds = l->_bounds;
        _position = l->_position;
        _anchorPoint = l->_anchorPoint;
        _transform = l->_transform;
        _opacity = l->_opacity;
        _hidden = l->_hidden;
        ca_set_retained((CFTypeRef *)&_backgroundColor, l->_backgroundColor);
        self.contents = l->_contents;
        _cornerRadius = l->_cornerRadius;
        _name = [l->_name copy];
    }
    return self;
}

- (void)dealloc {
    if (is_surface(_contents)) [_contents decrementUseCount];
    ca_set_retained((CFTypeRef *)&_backgroundColor, NULL);
    ca_set_retained((CFTypeRef *)&_borderColor, NULL);
    ca_set_retained((CFTypeRef *)&_shadowColor, NULL);
    ca_set_retained((CFTypeRef *)&_shadowPath, NULL);
}

/* No animations run, so the presentation is the model. */
- (instancetype)presentationLayer { return self; }
- (instancetype)modelLayer { return self; }

- (CGRect)bounds { return _bounds; }
- (void)setBounds:(CGRect)b {
    if (CGRectEqualToRect(b, _bounds)) return;
    CGSize old = _bounds.size;
    BOOL resized = !CGSizeEqualToSize(b.size, old);
    _bounds = b;
    if (resized && _sublayers.count) [self resizeSublayersWithOldSize:old];
    if (resized) {
        [self setNeedsLayout];
        if (_needsDisplayOnBoundsChange) [self setNeedsDisplay];
    }
    [self _bn_changed];
}
/* Autoresizing, as views have it: the margins and the size that may change
 * share the superlayer's change in proportion to what they are. */
static void autoresize(CGFloat old, CGFloat new, unsigned mask, CGFloat *origin, CGFloat *length) {
    BOOL before = (mask & 1) != 0, size = (mask & 2) != 0, after = (mask & 4) != 0; /* as for X; Y's follow */
    CGFloat parts[3] = {before ? *origin : 0, size ? *length : 0, after ? old - *origin - *length : 0};
    int flexible = before + size + after;
    CGFloat total = parts[0] + parts[1] + parts[2], change = new - old;
    if (!flexible) return;
    if (before) *origin += total > 0 ? change * parts[0] / total : change / flexible;
    if (size) *length += total > 0 ? change * parts[1] / total : change / flexible;
}
- (void)resizeSublayersWithOldSize:(CGSize)old {
    for (CALayer *l in [_sublayers copy]) if (l.autoresizingMask) [l resizeWithOldSuperlayerSize:old];
}
- (void)resizeWithOldSuperlayerSize:(CGSize)old {
    CALayer *s = _superlayer;
    if (!s || !_autoresizingMask) return;
    CGRect f = self.frame, b = s->_bounds;
    f.origin.x -= b.origin.x;
    f.origin.y -= b.origin.y;
    autoresize(old.width, b.size.width, _autoresizingMask, &f.origin.x, &f.size.width);
    autoresize(old.height, b.size.height, _autoresizingMask / kCALayerMinYMargin, &f.origin.y, &f.size.height);
    self.frame = CGRectOffset(f, b.origin.x, b.origin.y);
}
- (CGPoint)position { return _position; }
- (void)setPosition:(CGPoint)p {
    if (CGPointEqualToPoint(p, _position)) return;
    _position = p;
    [self _bn_changed];
}
- (CGPoint)anchorPoint { return _anchorPoint; }
- (void)setAnchorPoint:(CGPoint)p {
    if (CGPointEqualToPoint(p, _anchorPoint)) return;
    _anchorPoint = p;
    [self _bn_changed];
}
- (CATransform3D)transform { return _transform; }
- (void)setTransform:(CATransform3D)t {
    if (CATransform3DEqualToTransform(t, _transform)) return;
    _transform = t;
    [self _bn_changed];
}
- (void)setHidden:(BOOL)hidden {
    if (hidden == _hidden) return;
    _hidden = hidden;
    [self _bn_changed];
}
- (void)setOpacity:(float)opacity {
    if (opacity == _opacity) return;
    _opacity = opacity;
    [self _bn_changed];
}
/* A surface is in use while a layer shows it: programs draw their next
 * frame into another one, in this process or the one that made it. */
- (void)_bn_storeContents:(id)contents {
    id before = _contents;
    if (before == contents) return;
    if (is_surface(contents)) [contents incrementUseCount];
    _contents = contents;
    if (is_surface(before)) [before decrementUseCount];
}
- (void)setContents:(id)contents {
    if (!contents && !_contents) return;
    [self _bn_storeContents:contents];
    [self _bn_changed];
}
- (void)setContentsChanged { [self _bn_changed]; } /* the same surface, drawn anew */

/* What the layer shows changed: the view whose layers it is among repaints
 * its area, or its context sends them to its hosts, as a commit to the window
 * server would bring it to the screen. */
- (void)_bn_changed {
    for (CALayer *l = self; l; l = l->_superlayer) {
        if (l->_context) {
            [l->_context _bn_layersChanged];
            return;
        }
        id<CALayerDelegate> view = l.delegate;
        if (![view respondsToSelector:@selector(_bn_layersChanged)]) continue;
        [(id)view _bn_layersChanged];
        return;
    }
}
- (void)_bn_setContext:(CAContext *)context { _context = context; }
- (CAContext *)_bn_context { return _context; }

#define CHANGES(type, setter, ivar)   \
    -(void)setter : (type)value {     \
        if (value == ivar) return;    \
        ivar = value;                 \
        [self _bn_changed];           \
    }
CHANGES(CGFloat, setZPosition, _zPosition)
CHANGES(BOOL, setGeometryFlipped, _geometryFlipped)
CHANGES(BOOL, setMasksToBounds, _masksToBounds)
CHANGES(CGFloat, setCornerRadius, _cornerRadius)
CHANGES(CGFloat, setBorderWidth, _borderWidth)
CHANGES(CGFloat, setContentsScale, _contentsScale)
CHANGES(id, setCompositingFilter, _compositingFilter)
#undef CHANGES
- (void)setContentsGravity:(CALayerContentsGravity)gravity {
    if ([gravity isEqualToString:_contentsGravity]) return;
    _contentsGravity = [gravity copy];
    [self _bn_changed];
}
- (void)setContentsRect:(CGRect)r {
    if (CGRectEqualToRect(r, _contentsRect)) return;
    _contentsRect = r;
    [self _bn_changed];
}
- (CATransform3D)sublayerTransform { return _sublayerTransform; }
- (void)setSublayerTransform:(CATransform3D)t {
    if (CATransform3DEqualToTransform(t, _sublayerTransform)) return;
    _sublayerTransform = t;
    [self _bn_changed];
}
- (CGAffineTransform)affineTransform { return CATransform3DGetAffineTransform(_transform); }
- (void)setAffineTransform:(CGAffineTransform)m { self.transform = CATransform3DMakeAffineTransform(m); }

/* The frame: the bounds through the transform about the anchor point. */
- (CGRect)frame {
    CGRect r = CGRectMake(-_anchorPoint.x * _bounds.size.width, -_anchorPoint.y * _bounds.size.height,
                          _bounds.size.width, _bounds.size.height);
    r = CGRectApplyAffineTransform(r, CATransform3DGetAffineTransform(_transform));
    return CGRectOffset(r, _position.x, _position.y);
}
- (void)setFrame:(CGRect)f {
    f = CGRectStandardize(f);
    CGAffineTransform t = CATransform3DGetAffineTransform(_transform);
    CGSize size = f.size;
    if (!CGAffineTransformIsIdentity(t)) {          /* undo the transform's scale */
        CGFloat sx = sqrt(t.a * t.a + t.b * t.b), sy = sqrt(t.c * t.c + t.d * t.d);
        if (sx > 0) size.width /= sx;
        if (sy > 0) size.height /= sy;
    }
    self.bounds = CGRectMake(_bounds.origin.x, _bounds.origin.y, size.width, size.height);
    self.position = CGPointMake(f.origin.x + _anchorPoint.x * f.size.width, f.origin.y + _anchorPoint.y * f.size.height);
}

- (BOOL)contentsAreFlipped {
    BOOL flipped = NO;
    for (CALayer *l = self; l; l = l.superlayer) if (l.geometryFlipped) flipped = !flipped;
    return flipped;
}

- (CGColorRef)backgroundColor { return _backgroundColor; }
- (void)setBackgroundColor:(CGColorRef)c {
    BOOL same = CGColorEqualToColor(c, _backgroundColor);
    ca_set_retained((CFTypeRef *)&_backgroundColor, c);
    if (!same) [self _bn_changed];
}
- (CGColorRef)borderColor { return _borderColor; }
- (void)setBorderColor:(CGColorRef)c {
    BOOL same = CGColorEqualToColor(c, _borderColor);
    ca_set_retained((CFTypeRef *)&_borderColor, c);
    if (!same) [self _bn_changed];
}
- (CGColorRef)shadowColor { return _shadowColor; }
- (void)setShadowColor:(CGColorRef)c { ca_set_retained((CFTypeRef *)&_shadowColor, c); }
- (CGPathRef)shadowPath { return _shadowPath; }
- (void)setShadowPath:(CGPathRef)p {
    CGPathRef copy = p ? CGPathCreateCopy(p) : NULL;
    ca_set_retained((CFTypeRef *)&_shadowPath, copy);
    if (copy) CFRelease(copy);
}

/* ---- the tree ---- */

- (CALayer *)superlayer { return _superlayer; }
- (NSArray *)sublayers { return _sublayers.count ? [_sublayers copy] : nil; }
- (void)setSublayers:(NSArray *)layers {
    for (CALayer *l in [_sublayers copy]) [l removeFromSuperlayer];
    for (CALayer *l in layers) [self addSublayer:l];
}
- (void)insertSublayer:(CALayer *)layer atIndex:(unsigned)idx {
    if (!layer || layer == self) return;
    [layer removeFromSuperlayer];
    if (!_sublayers) _sublayers = [NSMutableArray array];
    if (idx > _sublayers.count) idx = (unsigned)_sublayers.count;
    [_sublayers insertObject:layer atIndex:idx];
    layer->_superlayer = self;
    [self setNeedsLayout];
    [layer _bn_changed];
}
- (void)addSublayer:(CALayer *)layer { [self insertSublayer:layer atIndex:(unsigned)_sublayers.count]; }
- (void)insertSublayer:(CALayer *)layer below:(CALayer *)sibling {
    NSUInteger i = sibling ? [_sublayers indexOfObjectIdenticalTo:sibling] : NSNotFound;
    [self insertSublayer:layer atIndex:i == NSNotFound ? 0 : (unsigned)i];
}
- (void)insertSublayer:(CALayer *)layer above:(CALayer *)sibling {
    NSUInteger i = sibling ? [_sublayers indexOfObjectIdenticalTo:sibling] : NSNotFound;
    [self insertSublayer:layer atIndex:i == NSNotFound ? (unsigned)_sublayers.count : (unsigned)(i + 1)];
}
- (void)replaceSublayer:(CALayer *)old with:(CALayer *)layer {
    NSUInteger i = [_sublayers indexOfObjectIdenticalTo:old];
    if (i == NSNotFound) return;
    [old removeFromSuperlayer];
    [self insertSublayer:layer atIndex:(unsigned)i];
}
- (void)removeFromSuperlayer {
    CALayer *s = _superlayer;
    if (!s) return;
    [s->_sublayers removeObjectIdenticalTo:self];
    _superlayer = nil;
    [s setNeedsLayout];
    [s _bn_changed];
}

/* ---- coordinates ---- */

/* From this layer's coordinates to its superlayer's. */
- (CGAffineTransform)_bn_toSuper { return [self _bn_toSuperFlipped:_geometryFlipped]; }
- (CGAffineTransform)_bn_toSuperFlipped:(BOOL)flipped {
    CGAffineTransform t = CGAffineTransformMakeTranslation(-_bounds.origin.x - _anchorPoint.x * _bounds.size.width,
                                                           -_bounds.origin.y - _anchorPoint.y * _bounds.size.height);
    if (flipped) /* its own coordinates run down from its top */
        t = CGAffineTransformConcat(t, CGAffineTransformMake(1, 0, 0, -1, 0, (1 - 2 * _anchorPoint.y) * _bounds.size.height));
    t = CGAffineTransformConcat(t, CATransform3DGetAffineTransform(_transform));
    t = CGAffineTransformConcat(t, CGAffineTransformMakeTranslation(_position.x, _position.y));
    CALayer *s = _superlayer;
    if (s && !CATransform3DIsIdentity(s->_sublayerTransform)) {
        CGPoint c = CGPointMake(s->_bounds.origin.x + s->_bounds.size.width / 2, s->_bounds.origin.y + s->_bounds.size.height / 2);
        CGAffineTransform st = CGAffineTransformMakeTranslation(-c.x, -c.y);
        st = CGAffineTransformConcat(st, CATransform3DGetAffineTransform(s->_sublayerTransform));
        st = CGAffineTransformConcat(st, CGAffineTransformMakeTranslation(c.x, c.y));
        t = CGAffineTransformConcat(t, st);
    }
    return t;
}
- (CGAffineTransform)_bn_toRoot {
    CGAffineTransform t = CGAffineTransformIdentity;
    for (CALayer *l = self; l.superlayer; l = l.superlayer) t = CGAffineTransformConcat(t, [l _bn_toSuper]);
    return t;
}
- (CGPoint)convertPoint:(CGPoint)p toLayer:(CALayer *)l {
    CGPoint r = CGPointApplyAffineTransform(p, [self _bn_toRoot]);
    return l ? CGPointApplyAffineTransform(r, CGAffineTransformInvert([l _bn_toRoot])) : r;
}
- (CGPoint)convertPoint:(CGPoint)p fromLayer:(CALayer *)l { return l ? [l convertPoint:p toLayer:self] :
    CGPointApplyAffineTransform(p, CGAffineTransformInvert([self _bn_toRoot])); }
- (CGRect)convertRect:(CGRect)r toLayer:(CALayer *)l {
    CGAffineTransform t = [self _bn_toRoot];
    if (l) t = CGAffineTransformConcat(t, CGAffineTransformInvert([l _bn_toRoot]));
    return CGRectApplyAffineTransform(r, t);
}
- (CGRect)convertRect:(CGRect)r fromLayer:(CALayer *)l { return l ? [l convertRect:r toLayer:self] :
    CGRectApplyAffineTransform(r, CGAffineTransformInvert([self _bn_toRoot])); }
/* What a scroll layer around it leaves of it. */
- (CGRect)visibleRect {
    for (CALayer *l = self.superlayer; l; l = l.superlayer)
        if ([l isKindOfClass:NSClassFromString(@"CAScrollLayer")])
            return CGRectIntersection(_bounds, [self convertRect:l.bounds fromLayer:l]);
    return _bounds;
}
- (BOOL)containsPoint:(CGPoint)p { return CGRectContainsPoint(_bounds, p); }
/* p is in the superlayer's coordinates. */
- (CALayer *)hitTest:(CGPoint)p {
    if (_hidden || _opacity <= 0) return nil;
    CGPoint local = CGPointApplyAffineTransform(p, CGAffineTransformInvert([self _bn_toSuper]));
    if (_masksToBounds && ![self containsPoint:local]) return nil;
    for (CALayer *l in [_sublayers reverseObjectEnumerator]) {
        CALayer *hit = [l hitTest:local];
        if (hit) return hit;
    }
    return [self containsPoint:local] ? self : nil;
}

/* ---- display and layout ---- */

static void ask_for_display(CALayer *l) {
    l->_needsDisplay = YES;
    for (CALayer *at = l; at; at = at->_superlayer) {
        if (at->_context) {
            [at->_context _bn_layersChanged];
            return;
        }
        id view = at.delegate;
        if (![view respondsToSelector:@selector(_bn_layerNeedsDisplay:)]) continue;
        [view _bn_layerNeedsDisplay:at == l];
        return;
    }
}
/* Neither calls the other: a subclass may send either one on to the other
 * and then to super, as Qt's container layer does. */
- (void)setNeedsDisplay { ask_for_display(self); }
- (void)setNeedsDisplayInRect:(CGRect)r { ask_for_display(self); }
- (BOOL)needsDisplay { return _needsDisplay; }
- (void)displayIfNeeded { if (_needsDisplay) [self display]; }
- (void)display {
    _needsDisplay = NO;
    id<CALayerDelegate> d = self.delegate;
    if ([d respondsToSelector:@selector(displayLayer:)]) [d displayLayer:self];
}
- (void)drawInContext:(CGContextRef)ctx {
    id<CALayerDelegate> d = self.delegate;
    if ([d respondsToSelector:@selector(drawLayer:inContext:)]) [d drawLayer:self inContext:ctx];
}
- (CGRect)_bn_drawnRect { return _bounds; }
- (CGSize)preferredFrameSize { return _bounds.size; }
- (void)setNeedsLayout { _needsLayout = YES; }
- (BOOL)needsLayout { return _needsLayout; }
- (void)layoutIfNeeded {
    if (_needsLayout) [self layoutSublayers];
    for (CALayer *l in [_sublayers copy]) [l layoutIfNeeded];
}
- (void)layoutSublayers {
    _needsLayout = NO;
    id<CALayerDelegate> d = self.delegate;
    if ([d respondsToSelector:@selector(layoutSublayersOfLayer:)]) [d layoutSublayersOfLayer:self];
}

- (id<CAAction>)actionForKey:(NSString *)event {
    id<CALayerDelegate> d = self.delegate;
    if ([d respondsToSelector:@selector(actionForLayer:forKey:)]) {
        id a = [d actionForLayer:self forKey:event];
        if (a) return a == [NSNull null] ? nil : a;
    }
    id a = _actions[event];
    return a == [NSNull null] ? nil : a;
}

/* ---- animations: kept for -animationForKey:, finished after their duration ---- */

- (void)addAnimation:(CAAnimation *)anim forKey:(NSString *)key {
    if (!anim) return;
    CAAnimation *a = [anim copy];
    if (!key) key = [NSString stringWithFormat:@"_bn_anim_%p", (void *)a];
    if (!_animations) { _animations = [NSMutableDictionary dictionary]; _animationOrder = [NSMutableArray array]; }
    if (!_animations[key]) [_animationOrder addObject:key];
    _animations[key] = a;
    id<CAAnimationDelegate> d = a.delegate;
    if ([d respondsToSelector:@selector(animationDidStart:)]) [d animationDidStart:a];
    CFTimeInterval dur = a.duration > 0 ? a.duration : 0.25;
    if (a.repeatCount > 0 && a.repeatCount < 1e6) dur *= a.repeatCount;
    if (a.autoreverses) dur *= 2;
    __weak CALayer *weakSelf = self;
    BOOL forever = a.repeatCount >= 1e6 || a.repeatDuration > 1e6;
    if (forever) return;                          /* runs until removed */
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(dur * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        CALayer *s = weakSelf;
        if (!s || s->_animations[key] != a) return;
        if (a.removedOnCompletion) {
            [s->_animations removeObjectForKey:key];
            [s->_animationOrder removeObject:key];
        }
        id<CAAnimationDelegate> del = a.delegate;
        if ([del respondsToSelector:@selector(animationDidStop:finished:)]) [del animationDidStop:a finished:YES];
    });
}
- (void)removeAnimationForKey:(NSString *)key {
    CAAnimation *a = _animations[key];
    if (!a) return;
    [_animations removeObjectForKey:key];
    [_animationOrder removeObject:key];
    id<CAAnimationDelegate> d = a.delegate;
    if ([d respondsToSelector:@selector(animationDidStop:finished:)]) [d animationDidStop:a finished:NO];
}
- (void)removeAllAnimations {
    for (NSString *k in [_animationOrder copy]) [self removeAnimationForKey:k];
}
- (NSArray *)animationKeys { return _animationOrder.count ? [_animationOrder copy] : nil; }
- (CAAnimation *)animationForKey:(NSString *)key { return _animations[key]; }

/* ---- drawing ---- */

- (CGPathRef)_bn_shapeOfBounds CF_RETURNS_RETAINED {
    CGFloat r = fmin(_cornerRadius, fmin(_bounds.size.width, _bounds.size.height) / 2);
    if (r > 0) return CGPathCreateWithRoundedRect(_bounds, r, r, NULL);
    return CGPathCreateWithRect(_bounds, NULL);
}

static CGRect gravity_rect(NSString *g, CGRect b, CGSize content) {
    if (content.width <= 0 || content.height <= 0 || [g isEqualToString:kCAGravityResize]) return b;
    CGFloat sx = b.size.width / content.width, sy = b.size.height / content.height;
    CGSize s = content;
    if ([g isEqualToString:kCAGravityResizeAspect]) { CGFloat k = fmin(sx, sy); s = CGSizeMake(content.width * k, content.height * k); }
    else if ([g isEqualToString:kCAGravityResizeAspectFill]) { CGFloat k = fmax(sx, sy); s = CGSizeMake(content.width * k, content.height * k); }
    CGFloat x = b.origin.x + (b.size.width - s.width) / 2, y = b.origin.y + (b.size.height - s.height) / 2;
    if ([g hasSuffix:@"eft"] || [g isEqualToString:kCAGravityLeft]) x = b.origin.x;
    if ([g hasSuffix:@"ight"]) x = CGRectGetMaxX(b) - s.width;
    if ([g hasPrefix:@"top"]) y = CGRectGetMaxY(b) - s.height;
    if ([g hasPrefix:@"bottom"]) y = b.origin.y;
    return CGRectMake(x, y, s.width, s.height);
}

CGFloat CGContextGetAlpha(CGContextRef c);
void bitten_cg_fill_shadow(CGContextRef c, CGPathRef path);
size_t bitten_cg_gstate_depth(CGContextRef c);
void bitten_cg_restore_to_depth(CGContextRef c, size_t depth);

/* The image an IOSurface shows now, or
 * NULL for another object. The pixels stay the surface's own. */
static CGImageRef surface_image(id contents) {
    if (!is_surface(contents)) return NULL;
    extern uint32_t IOSurfaceGetPixelFormat(void *);
    extern void *IOSurfaceGetBaseAddress(void *);
    extern size_t IOSurfaceGetWidth(void *), IOSurfaceGetHeight(void *), IOSurfaceGetBytesPerRow(void *);
    void *s = (__bridge void *)contents;
    CGBitmapInfo info;
    switch (IOSurfaceGetPixelFormat(s)) {
    case 'BGRA': info = kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst; break;
    case 'RGBA': info = kCGBitmapByteOrder32Big | kCGImageAlphaPremultipliedLast; break;
    default: return NULL;
    }
    size_t w = IOSurfaceGetWidth(s), h = IOSurfaceGetHeight(s), bpr = IOSurfaceGetBytesPerRow(s);
    CGDataProviderRef provider = CGDataProviderCreateWithData(NULL, IOSurfaceGetBaseAddress(s), bpr * h, NULL);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGImageRef img = CGImageCreate(w, h, 8, 32, bpr, space, info, provider, NULL, false, kCGRenderingIntentDefault);
    CGColorSpaceRelease(space);
    CGDataProviderRelease(provider);
    return img;
}

/* Draws the layer's contents image into `b`, placed by contentsGravity
 * and contentsScale (bottom is minimum Y, as on Apple's systems), upright
 * when `flipped` says the coordinates run downward. AppKit draws a
 * view's backing layer contents through this too. */
- (void)_bn_drawContents:(CGContextRef)ctx inRect:(CGRect)b flipped:(BOOL)flipped {
    id contents = _contents;
    if (!contents) return;
    CGImageRef surface = surface_image(contents);
    if (!surface && CFGetTypeID((__bridge CFTypeRef)contents) != CGImageGetTypeID()) return;
    CGImageRef img = surface ?: (__bridge CGImageRef)contents, part = NULL;
    if (!CGRectEqualToRect(_contentsRect, CGRectMake(0, 0, 1, 1))) {
        size_t w = CGImageGetWidth(img), h = CGImageGetHeight(img);
        CGRect p = CGRectMake(_contentsRect.origin.x * w, _contentsRect.origin.y * h, _contentsRect.size.width * w, _contentsRect.size.height * h);
        if (!self.contentsAreFlipped) p.origin.y = h - CGRectGetMaxY(p); /* an image's rows run down */
        img = part = CGImageCreateWithImageInRect(img, p);
        if (!part) {
            CGImageRelease(surface);
            return;
        }
    }
    CGFloat k = _contentsScale > 0 ? _contentsScale : 1;
    CGRect r = gravity_rect(_contentsGravity, b, CGSizeMake(CGImageGetWidth(img) / k, CGImageGetHeight(img) / k));
    /* Backing-aligned, as Core Animation puts contents on the display's
     * pixels: unscaled contents within a pixel of their own size land on
     * whole device pixels at their own size, not resampled a fraction off
     * (a layer at x = 366.333 would blur its text, and cost a resample). */
    CGAffineTransform m = CGContextGetCTM(ctx);
    if (m.b == 0 && m.c == 0 && fabs(m.a) == 1 && fabs(m.d) == 1) {
        CGRect dev = CGRectApplyAffineTransform(r, m);
        CGFloat iw = (CGFloat)CGImageGetWidth(img), ih = (CGFloat)CGImageGetHeight(img);
        if (fabs(dev.size.width - iw) < 1 && fabs(dev.size.height - ih) < 1) {
            CGRect snapped = CGRectMake(round(dev.origin.x), round(dev.origin.y), iw, ih);
            r = CGRectApplyAffineTransform(snapped, CGAffineTransformInvert(m));
        }
    }
    CGContextSaveGState(ctx);
    if (flipped) {
        CGContextTranslateCTM(ctx, 0, CGRectGetMinY(r) + CGRectGetMaxY(r));
        CGContextScaleCTM(ctx, 1, -1);
    }
    CGContextDrawImage(ctx, r, img);
    CGContextRestoreGState(ctx);
    CGImageRelease(part);
    CGImageRelease(surface);
}

/* What a compositingFilter goes by, and the blend mode that names: a Core Animation filter name
 * ("multiplyBlendMode", "destOut", "plusL", ...), a Core Image one
 * ("CIMultiplyBlendMode", "CISourceOutCompositing", ...), or an object with
 * such a name (CIFilter's name, CAFilter's type). -1 for none or unknown. */
NSString *bn_filter_name(id f) {
    NSString *n = [f isKindOfClass:[NSString class]] ? f : nil;
    if (!n && [f respondsToSelector:@selector(type)]) n = [f performSelector:@selector(type)];
    if (!n && [f respondsToSelector:@selector(name)]) n = [f performSelector:@selector(name)];
    return [n isKindOfClass:[NSString class]] && n.length ? n : nil;
}
static int blend_for_filter(id f) {
    NSString *n = bn_filter_name(f);
    if (!n) return -1;
    if ([n hasPrefix:@"CI"]) n = [n substringFromIndex:2];
    for (NSString *suffix in @[ @"BlendMode", @"Compositing" ])
        if ([n hasSuffix:suffix] && n.length > suffix.length) n = [n substringToIndex:n.length - suffix.length];
    n = n.lowercaseString;
    static NSDictionary<NSString *, NSNumber *> *modes;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        modes = @{
            @"normal" : @0, @"sourceover" : @0, @"multiply" : @1, @"screen" : @2, @"overlay" : @3, @"darken" : @4,
            @"lighten" : @5, @"colordodge" : @6, @"colorburn" : @7, @"softlight" : @8, @"hardlight" : @9,
            @"difference" : @10, @"exclusion" : @11, @"hue" : @12, @"saturation" : @13, @"color" : @14,
            @"luminosity" : @15, @"clear" : @16, @"copy" : @17, @"sourcein" : @18, @"sourceout" : @19,
            @"sourceatop" : @20, @"destover" : @21, @"destinationover" : @21, @"destin" : @22, @"destinationin" : @22,
            @"destout" : @23, @"destinationout" : @23, @"destatop" : @24, @"destinationatop" : @24, @"xor" : @25,
            @"plusd" : @26, @"plusdarker" : @26, @"plusl" : @27, @"pluslighter" : @27, @"addition" : @27,
        };
    });
    NSNumber *m = modes[n];
    return m ? m.intValue : -1;
}

/* Draw this layer and its sublayers, in this layer's coordinates. A layer
 * with a compositingFilter is drawn as a group and composited with that
 * blend mode onto what is under it. */
/* Sets the shadow for the transparency layer that this layer is then drawn
 * in, and returns how far it reaches; or draws the shadow its path casts,
 * and returns 0. The offset is in the layer's coordinates. */
- (CGFloat)_bn_shadowIn:(CGContextRef)ctx {
    CGFloat alpha = _shadowColor ? CGColorGetAlpha(_shadowColor) * fmin(_shadowOpacity, 1) : 0;
    if (alpha <= 0) return 0;
    CGAffineTransform m = CGContextGetCTM(ctx);
    CGFloat scale = sqrt(fabs(m.a * m.d - m.b * m.c));
    m.tx = m.ty = 0;
    CGPoint offset = CGPointApplyAffineTransform(CGPointMake(_shadowOffset.width, _shadowOffset.height), m);
    CGFloat radius = fmax(0, _shadowRadius) * scale;
    CGColorRef color = CGColorCreateCopyWithAlpha(_shadowColor, alpha);
    if (_shadowPath) CGContextSaveGState(ctx);
    CGContextSetShadowWithColor(ctx, CGSizeMake(offset.x, offset.y), 2 * radius, color);
    if (_shadowPath) {
        bitten_cg_fill_shadow(ctx, _shadowPath);
        CGContextRestoreGState(ctx);
    }
    CGColorRelease(color);
    return _shadowPath ? 0 : 3 * radius + fmax(fabs(offset.x), fabs(offset.y)) + 2;
}
- (void)_bn_render:(CGContextRef)ctx {
    if (_hidden || _opacity <= 0) return;
    [self layoutIfNeeded];
    [self displayIfNeeded];
    CGContextSaveGState(ctx);
    int mode = blend_for_filter(_compositingFilter);
    if (_masksToBounds && _shadowOpacity > 0) { /* which takes the shadow away too */
        CGPathRef shape = [self _bn_shapeOfBounds];
        CGContextAddPath(ctx, shape);
        CGContextClip(ctx);
        CGPathRelease(shape);
    }
    CGContextSetAlpha(ctx, CGContextGetAlpha(ctx) * _opacity);
    if (mode > 0) CGContextSetBlendMode(ctx, (CGBlendMode)mode);
    BOOL group = [self _bn_shadowIn:ctx] > 0 || _opacity < 1 || mode > 0;
    if (group) CGContextBeginTransparencyLayer(ctx, NULL);
    if (_backgroundColor && CGColorGetAlpha(_backgroundColor) > 0) {
        CGPathRef shape = [self _bn_shapeOfBounds];
        CGContextSetFillColorWithColor(ctx, _backgroundColor);
        CGContextAddPath(ctx, shape);
        CGContextFillPath(ctx);
        CGPathRelease(shape);
    }
    CGContextSaveGState(ctx);
    if (_masksToBounds) {
        CGPathRef shape = [self _bn_shapeOfBounds];
        CGContextAddPath(ctx, shape);
        CGContextClip(ctx);
        CGPathRelease(shape);
    }
    [self _bn_drawContents:ctx inRect:_bounds flipped:self.contentsAreFlipped];
    size_t depth = bitten_cg_gstate_depth(ctx);
    CGContextSaveGState(ctx);
    [self drawInContext:ctx];
    bitten_cg_restore_to_depth(ctx, depth); /* also any states the drawing left saved */
    NSArray *subs = [_sublayers sortedArrayUsingComparator:^NSComparisonResult(CALayer *a, CALayer *b) {
        return a.zPosition < b.zPosition ? NSOrderedAscending : a.zPosition > b.zPosition ? NSOrderedDescending : NSOrderedSame;
    }];
    for (CALayer *l in subs) {
        CGContextSaveGState(ctx);
        CGContextConcatCTM(ctx, [l _bn_toSuper]);
        [l _bn_render:ctx];
        CGContextRestoreGState(ctx);
    }
    CGContextRestoreGState(ctx);
    if (_borderWidth > 0 && _borderColor) {
        CGFloat inset = _borderWidth / 2;
        CGRect r = CGRectInset(_bounds, inset, inset);
        if (!CGRectIsNull(r) && !CGRectIsEmpty(r)) {
            CGFloat rad = fmax(0, fmin(_cornerRadius - inset, fmin(r.size.width, r.size.height) / 2));
            CGPathRef p = rad > 0 ? CGPathCreateWithRoundedRect(r, rad, rad, NULL) : CGPathCreateWithRect(r, NULL);
            CGContextSetStrokeColorWithColor(ctx, _borderColor);
            CGContextSetLineWidth(ctx, _borderWidth);
            CGContextAddPath(ctx, p);
            CGContextStrokePath(ctx);
            CGPathRelease(p);
        }
    }
    if (group) CGContextEndTransparencyLayer(ctx);
    CGContextRestoreGState(ctx);
}

- (void)renderInContext:(CGContextRef)ctx {
    if (ctx) [self _bn_render:ctx];
}

/* Layer time: each layer maps its superlayer's time t to
 * (t - beginTime) * speed + timeOffset. Converting goes up from one layer
 * to the root and back down to the other. */
static CFTimeInterval to_root(CALayer *l, CFTimeInterval t) {
    for (; l; l = l.superlayer) {
        float sp = l.speed;
        t = (sp != 0 ? (t - l.timeOffset) / sp : 0) + l.beginTime;
    }
    return t;
}
static CFTimeInterval from_root(CALayer *l, CFTimeInterval t) {
    if (!l) return t;
    t = from_root(l.superlayer, t);
    return (t - l.beginTime) * l.speed + l.timeOffset;
}
- (CFTimeInterval)convertTime:(CFTimeInterval)t fromLayer:(CALayer *)l { return from_root(self, to_root(l, t)); }
- (CFTimeInterval)convertTime:(CFTimeInterval)t toLayer:(CALayer *)l { return from_root(l, to_root(self, t)); }
@end

/* Key paths into the layer's structs, as Core Animation's KVC extensions:
 * transform.scale / .rotation / .translation (with .x .y .z) for the
 * transform and sublayer transform, and fields of the geometry structs
 * (position.x, bounds.size.width, anchorPoint.y, ...). */
static BOOL transform_field(CATransform3D *t, NSString *field, double *get, const double *set) {
    double sx = sqrt(t->m11 * t->m11 + t->m12 * t->m12), sy = sqrt(t->m21 * t->m21 + t->m22 * t->m22);
    double angle = atan2(t->m12, t->m11);
    if ([field isEqualToString:@"scale"]) {
        if (get) *get = (sx + sy + t->m33) / 3;
        if (set) { sx = sy = *set; t->m33 = *set; }
    } else if ([field isEqualToString:@"scale.x"]) {
        if (get) *get = sx;
        if (set) sx = *set;
    } else if ([field isEqualToString:@"scale.y"]) {
        if (get) *get = sy;
        if (set) sy = *set;
    } else if ([field isEqualToString:@"scale.z"]) {
        if (get) *get = t->m33;
        if (set) t->m33 = *set;
        return YES;
    } else if ([field isEqualToString:@"rotation"] || [field isEqualToString:@"rotation.z"]) {
        if (get) *get = angle;
        if (set) angle = *set;
    } else if ([field isEqualToString:@"translation.x"]) {
        if (get) *get = t->m41;
        if (set) t->m41 = *set;
        return YES;
    } else if ([field isEqualToString:@"translation.y"]) {
        if (get) *get = t->m42;
        if (set) t->m42 = *set;
        return YES;
    } else if ([field isEqualToString:@"translation.z"]) {
        if (get) *get = t->m43;
        if (set) t->m43 = *set;
        return YES;
    } else return NO;
    if (set) {
        t->m11 = sx * cos(angle); t->m12 = sx * sin(angle);
        t->m21 = -sy * sin(angle); t->m22 = sy * cos(angle);
    }
    return YES;
}
/* A field of a point, size or rect: x y, width height, origin(.x) size(.width). */
static double *geometry_field(void *base, const char *type, NSString *field) {
    double *d = base;
    BOOL rect = !strncmp(type, "{CGRect=", 8), point = !strncmp(type, "{CGPoint=", 9), size = !strncmp(type, "{CGSize=", 8);
    if (rect) {
        if ([field hasPrefix:@"origin."]) { field = [field substringFromIndex:7]; point = YES; }
        else if ([field hasPrefix:@"size."]) { field = [field substringFromIndex:5]; size = YES; d += 2; }
        else return NULL;
    }
    if (point && [field isEqualToString:@"x"]) return d;
    if (point && [field isEqualToString:@"y"]) return d + 1;
    if (size && [field isEqualToString:@"width"]) return d;
    if (size && [field isEqualToString:@"height"]) return d + 1;
    return NULL;
}
@implementation CALayer (BittenKeyPaths)
- (BOOL)_bn_structKeyPath:(NSString *)keyPath get:(id *)get set:(id)set {
    NSRange dot = [keyPath rangeOfString:@"."];
    if (dot.location == NSNotFound) return NO;
    NSString *key = [keyPath substringToIndex:dot.location], *field = [keyPath substringFromIndex:dot.location + 1];
    if ([key isEqualToString:@"transform"] || [key isEqualToString:@"sublayerTransform"]) {
        BOOL sub = key.length > 9;
        CATransform3D t = sub ? self.sublayerTransform : self.transform;
        double v = [set doubleValue], out = 0;
        if (!transform_field(&t, field, get ? &out : NULL, set ? &v : NULL)) return NO;
        if (get) *get = @(out);
        if (set) { if (sub) self.sublayerTransform = t; else self.transform = t; }
        return YES;
    }
    double buf[4] = {0};
    const char *type;
    if ([key isEqualToString:@"position"]) { *(CGPoint *)buf = self.position; type = @encode(CGPoint); }
    else if ([key isEqualToString:@"anchorPoint"]) { *(CGPoint *)buf = self.anchorPoint; type = @encode(CGPoint); }
    else if ([key isEqualToString:@"bounds"]) { *(CGRect *)buf = self.bounds; type = @encode(CGRect); }
    else if ([key isEqualToString:@"frame"]) { *(CGRect *)buf = self.frame; type = @encode(CGRect); }
    else return NO;
    double *f = geometry_field(buf, type, field);
    if (!f) return NO;
    if (get) *get = @(*f);
    if (set) {
        *f = [set doubleValue];
        if ([key isEqualToString:@"position"]) self.position = *(CGPoint *)buf;
        else if ([key isEqualToString:@"anchorPoint"]) self.anchorPoint = *(CGPoint *)buf;
        else if ([key isEqualToString:@"bounds"]) self.bounds = *(CGRect *)buf;
        else self.frame = *(CGRect *)buf;
    }
    return YES;
}
- (id)valueForKeyPath:(NSString *)keyPath {
    id v = nil;
    if ([self _bn_structKeyPath:keyPath get:&v set:nil]) return v;
    return [super valueForKeyPath:keyPath];
}
- (void)setValue:(id)value forKeyPath:(NSString *)keyPath {
    if ([self _bn_structKeyPath:keyPath get:NULL set:value ?: @0]) return;
    [super setValue:value forKeyPath:keyPath];
}
@end
