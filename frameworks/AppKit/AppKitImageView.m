/* NSImageView. */
#import <AppKit/AppKit.h>
#import "AppKitControlsPrivate.h"
#import "AppKitFieldEditor.h"

@implementation NSImageView {
    NSImage *_image;
    NSImageScaling _scaling;
    NSImageAlignment _imageAlignment;
    NSColor *_tint;
    NSImageSymbolConfiguration *_symbolConfiguration;
    BOOL _editable, _animates;
    NSImageFrameStyle _frameStyle;
    BOOL _onSelection;
    NSBitmapImageRep *_animation; /* the picture, when it has frames */
    NSTimer *_next;
    NSInteger _rounds;            /* left, or -1 for ever */
}
+ (instancetype)imageViewWithImage:(NSImage *)image {
    NSImageView *v = [[self alloc] initWithFrame:NSMakeRect(0, 0, image.size.width, image.size.height)];
    v.image = image;
    return v;
}
- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    _scaling = NSImageScaleProportionallyDown;
    _imageAlignment = NSImageAlignCenter;
    _animates = YES;
    return self;
}
- (NSImage *)image { return _image; }
- (void)setImage:(NSImage *)image {
    if (image != _image) {
        _animation = nil;
        for (NSBitmapImageRep *rep in image.representations)
            if (!_animation && [rep isKindOfClass:[NSBitmapImageRep class]] && [[rep valueForProperty:NSImageFrameCount] integerValue] > 1)
                _animation = rep;
        _rounds = [[_animation valueForProperty:NSImageLoopCount] integerValue] ?: -1;
    }
    _image = image;
    [self _bn_animate];
    self.needsDisplay = YES;
}
/* An animated picture's frames, each for as long as it says, while the view
 * is on a window. */
- (void)_bn_animate {
    [_next invalidate];
    _next = nil;
    if (!_animates || !_animation || !_rounds || !self.window) return;
    __weak NSImageView *view = self;
    const NSTimeInterval wait = [[_animation valueForProperty:NSImageCurrentFrameDuration] doubleValue];
    _next = [NSTimer timerWithTimeInterval:wait > 0 ? wait : 0.1 repeats:NO block:^(NSTimer *timer) { [view _bn_showNextFrame]; }];
    [[NSRunLoop currentRunLoop] addTimer:_next forMode:NSRunLoopCommonModes];
}
- (void)_bn_showNextFrame {
    const NSInteger count = [[_animation valueForProperty:NSImageFrameCount] integerValue],
                    frame = [[_animation valueForProperty:NSImageCurrentFrame] integerValue] + 1;
    if (frame >= count && _rounds > 0) _rounds--;
    if (_rounds) {
        [_animation setProperty:NSImageCurrentFrame withValue:@(frame < count ? frame : 0)];
        self.needsDisplay = YES;
    }
    [self _bn_animate];
}
- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    [self _bn_animate];
}
- (void)dealloc { [_next invalidate]; }
- (NSImageScaling)imageScaling { return _scaling; }
- (void)setImageScaling:(NSImageScaling)s { _scaling = s; }
- (NSImageAlignment)imageAlignment { return _imageAlignment; }
- (void)setImageAlignment:(NSImageAlignment)a { _imageAlignment = a; }
- (NSImageFrameStyle)imageFrameStyle { return _frameStyle; }
- (void)setImageFrameStyle:(NSImageFrameStyle)s { _frameStyle = s; }
- (NSColor *)contentTintColor { return _tint; }
- (void)setContentTintColor:(NSColor *)c {
    _tint = c;
    self.needsDisplay = YES;
}
- (void)_bn_setOnSelection:(BOOL)b {
    if (b == _onSelection) return;
    _onSelection = b;
    self.needsDisplay = YES;
}
/* On a selected row a template is white, as text is, unless it has a colour
 * of the program's own. */
- (NSColor *)_bn_drawnTint {
    BOOL usual = !_tint || bn_is_text_color(_tint) || [_tint isEqual:NSColor.controlAccentColor];
    return _onSelection && usual ? NSColor.alternateSelectedControlTextColor : _tint;
}
- (NSImageSymbolConfiguration *)symbolConfiguration { return _symbolConfiguration; }
- (void)setSymbolConfiguration:(NSImageSymbolConfiguration *)c { _symbolConfiguration = c; }
- (BOOL)isEditable { return _editable; }
- (void)setEditable:(BOOL)b { _editable = b; }
- (BOOL)animates { return _animates; }
- (void)setAnimates:(BOOL)b {
    _animates = b;
    [self _bn_animate];
}
- (NSSize)intrinsicContentSize { return _image ? _image.size : NSMakeSize(NSViewNoIntrinsicMetric, NSViewNoIntrinsicMetric); }
- (void)drawRect:(NSRect)dirty {
    if (!_image) return;
    NSRect b = self.bounds;
    NSSize s = _image.size;
    switch (_scaling) {
    case NSImageScaleAxesIndependently: s = b.size; break;
    case NSImageScaleProportionallyUpOrDown: s = fit(s, b.size); break;
    case NSImageScaleProportionallyDown:
        if (s.width > b.size.width || s.height > b.size.height) s = fit(s, b.size);
        break;
    default: break;
    }
    NSRect r = NSMakeRect(NSMidX(b) - s.width / 2, NSMidY(b) - s.height / 2, s.width, s.height);
    [_image _bn_drawTemplateInRect:r color:self._bn_drawnTint];
}
@end
