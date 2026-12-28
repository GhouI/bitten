/* bitten SDK: patterns, functions and shadings (src/frameworks/coregraphics/pattern.c). */
#ifndef BITTEN_CGPATTERN_H
#define BITTEN_CGPATTERN_H
#include <CoreGraphics/CGContext.h>
typedef struct CGPattern *CGPatternRef;
typedef struct CGFunction *CGFunctionRef;
typedef struct CGShading *CGShadingRef;
typedef struct {
    unsigned int version;
    void (*drawPattern)(void *info, CGContextRef context);
    void (*releaseInfo)(void *info);
} CGPatternCallbacks;
typedef struct {
    unsigned int version;
    void (*evaluate)(void *info, const CGFloat *in, CGFloat *out);
    void (*releaseInfo)(void *info);
} CGFunctionCallbacks;
CGPatternRef CGPatternCreate(void *info, CGRect bounds, CGAffineTransform matrix, CGFloat xStep, CGFloat yStep, int tiling,
                             bool isColored, const CGPatternCallbacks *callbacks);
void CGPatternRelease(CGPatternRef pattern);
CGColorSpaceRef CGColorSpaceCreatePattern(CGColorSpaceRef baseSpace);
CGColorRef CGColorCreateWithPattern(CGColorSpaceRef space, CGPatternRef pattern, const CGFloat *components);
void CGContextSetFillPattern(CGContextRef c, CGPatternRef pattern, const CGFloat *components);
void CGContextSetStrokePattern(CGContextRef c, CGPatternRef pattern, const CGFloat *components);
void CGContextSetPatternPhase(CGContextRef c, CGSize phase);
CGFunctionRef CGFunctionCreate(void *info, size_t domainDimension, const CGFloat *domain, size_t rangeDimension,
                               const CGFloat *range, const CGFunctionCallbacks *callbacks);
void CGFunctionRelease(CGFunctionRef function);
CGShadingRef CGShadingCreateAxial(CGColorSpaceRef space, CGPoint start, CGPoint end, CGFunctionRef function, bool extendStart,
                                  bool extendEnd);
CGShadingRef CGShadingCreateRadial(CGColorSpaceRef space, CGPoint start, CGFloat startRadius, CGPoint end, CGFloat endRadius,
                                   CGFunctionRef function, bool extendStart, bool extendEnd);
void CGShadingRelease(CGShadingRef shading);
void CGContextDrawShading(CGContextRef c, CGShadingRef shading);
#endif
