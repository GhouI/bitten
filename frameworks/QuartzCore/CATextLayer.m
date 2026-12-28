/* CATextLayer: text laid out by CoreText. */
#import "CALayerInternal.h"
#include <CoreText/CoreText.h>

@implementation CATextLayer {
    CFTypeRef _font;
    CGColorRef _foregroundColor;
}
@synthesize string = _string, fontSize = _fontSize, wrapped = _wrapped, truncationMode = _truncationMode,
            alignmentMode = _alignmentMode, allowsFontSubpixelQuantization = _allowsFontSubpixelQuantization;
- (instancetype)init {
    if ((self = [super init])) {
        _fontSize = 36;
        _foregroundColor = CGColorCreateGenericGray(1, 1);
        _truncationMode = kCATruncationNone;
        _alignmentMode = kCAAlignmentNatural;
    }
    return self;
}
- (void)dealloc {
    ca_set_retained(&_font, NULL);
    ca_set_retained((CFTypeRef *)&_foregroundColor, NULL);
}
- (CFTypeRef)font { return _font; }
- (void)setFont:(CFTypeRef)f { ca_set_retained(&_font, f); }
- (CGColorRef)foregroundColor { return _foregroundColor; }
- (void)setForegroundColor:(CGColorRef)c { ca_set_retained((CFTypeRef *)&_foregroundColor, c); }

/* One line, at the top of the bounds (with alignment), in CoreText. */
- (void)drawInContext:(CGContextRef)ctx {
    [super drawInContext:ctx];
    if (!_string) return;
    CTFontRef font = NULL;
    if (_font && CFGetTypeID(_font) == CTFontGetTypeID()) font = CTFontCreateCopyWithAttributes(_font, _fontSize, NULL, NULL);
    else if (_font && CFGetTypeID(_font) == CFStringGetTypeID()) font = CTFontCreateWithName(_font, _fontSize, NULL);
    else font = CTFontCreateWithName((__bridge CFStringRef)@"Helvetica", _fontSize, NULL);
    CFAttributedStringRef text;
    if ([_string isKindOfClass:[NSString class]]) {
        const void *keys[] = {kCTFontAttributeName, kCTForegroundColorAttributeName};
        const void *vals[] = {font, _foregroundColor};
        CFDictionaryRef attrs = CFDictionaryCreate(NULL, keys, vals, _foregroundColor ? 2 : 1,
                                                   &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
        text = CFAttributedStringCreate(NULL, (__bridge CFStringRef)_string, attrs);
        CFRelease(attrs);
    } else {
        text = CFRetain((__bridge CFTypeRef)_string);
    }
    CTLineRef line = CTLineCreateWithAttributedString(text);
    CGFloat ascent, descent, leading;
    double width = CTLineGetTypographicBounds(line, &ascent, &descent, &leading);
    CGRect b = self.bounds;
    CGFloat x = b.origin.x;
    if ([_alignmentMode isEqualToString:kCAAlignmentCenter]) x += (b.size.width - width) / 2;
    else if ([_alignmentMode isEqualToString:kCAAlignmentRight]) x += b.size.width - width;
    CGContextSaveGState(ctx);
    BOOL flipped = self.contentsAreFlipped;
    CGContextSetTextMatrix(ctx, flipped ? CGAffineTransformMakeScale(1, -1) : CGAffineTransformIdentity);
    CGContextSetTextPosition(ctx, x, flipped ? b.origin.y + ascent : CGRectGetMaxY(b) - ascent);
    CTLineDraw(line, ctx);
    CGContextRestoreGState(ctx);
    CFRelease(line);
    CFRelease(text);
    if (font) CFRelease(font);
}
@end
