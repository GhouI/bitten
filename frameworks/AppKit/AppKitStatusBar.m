/* The status bar: NSStatusBar, NSStatusItem and its button. */
#import <AppKit/AppKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import "AppKitMenuBar.h"

@interface NSStatusBar (BittenStatusBarLayout)
- (void)_bn_layout;
@end

@interface NSStatusItem (BittenStatusItemInternal)
- (void)_bn_buttonClicked:(id)sender;
- (void)popUpStatusItemMenu:(NSMenu *)menu;
@end

@implementation NSStatusBarButton {
  @public
    __weak NSStatusItem *_bn_item;
}
- (void)setTitle:(NSString *)title {
    [super setTitle:title];
    [_bn_item.statusBar _bn_layout];
}
- (void)setAttributedTitle:(NSAttributedString *)title {
    [super setAttributedTitle:title];
    [_bn_item.statusBar _bn_layout];
}
- (void)setImage:(NSImage *)image {
    [super setImage:image];
    [_bn_item.statusBar _bn_layout];
}
- (void)addSubview:(NSView *)view {
    [super addSubview:view];
    [_bn_item.statusBar _bn_layout];
}
- (void)setAppearsDisabled:(BOOL)disabled {
    if (_appearsDisabled == disabled) return;
    _appearsDisabled = disabled;
    self.needsDisplay = YES;
}
- (void)drawRect:(NSRect)dirtyRect {
    if (!_appearsDisabled) {
        [self _bn_drawContents:dirtyRect];
        return;
    }
    CGContextRef c = NSGraphicsContext.currentContext.CGContext;
    CGContextSaveGState(c);
    CGContextSetAlpha(c, 0.35);
    CGContextBeginTransparencyLayer(c, NULL);
    [self _bn_drawContents:dirtyRect];
    CGContextEndTransparencyLayer(c);
    CGContextRestoreGState(c);
}
- (void)_bn_drawContents:(NSRect)dirtyRect {
    BOOL hasSub = self.subviews.count > 0;
    BOOL hasImg = self.image && self.image.size.width > 1 && self.image.size.height > 1 && self.image.representations.count > 0;
    BOOL hasTitle = self.title.length > 0;
    if (hasImg || hasTitle) {
        [super drawRect:dirtyRect];
        return;
    }
    if (!hasSub) {
        NSRect r = NSInsetRect(self.bounds, 2, 3);
        [[NSColor colorWithRed:0.22 green:0.46 blue:0.86 alpha:1.0] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:r xRadius:5 yRadius:5] fill];
        NSString *app = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleName"] ?: @"App";
        NSString *lbl = app.length > 3 ? [app substringToIndex:3] : app;
        NSDictionary *attrs = @{
            NSFontAttributeName: [NSFont systemFontOfSize:10],
            NSForegroundColorAttributeName: [NSColor whiteColor],
        };
        NSSize ts = [lbl sizeWithAttributes:attrs];
        [lbl drawAtPoint:NSMakePoint(r.origin.x + (r.size.width - ts.width) / 2,
                                     r.origin.y + (r.size.height - ts.height) / 2)
          withAttributes:attrs];
    }
}
- (BOOL)_bn_shouldFireForType:(NSEventType)type {
    NSEventMask mask = 0;
    if ([self respondsToSelector:@selector(_bn_actionMask)])
        mask = ((NSEventMask (*)(id, SEL))objc_msgSend)(self, @selector(_bn_actionMask));
    if (!mask) return type == NSEventTypeLeftMouseDown || type == NSEventTypeRightMouseDown;
    return (mask & (1ULL << type)) != 0;
}
- (void)_bn_handleStatusEvent:(NSEvent *)event {
    NSStatusItem *item = _bn_item;
    if (item && item.menu) {
        if (event.type == NSEventTypeLeftMouseDown || event.type == NSEventTypeRightMouseDown)
            [item popUpStatusItemMenu:item.menu];
        return;
    }
    if (self.action && [self _bn_shouldFireForType:event.type]) {
        [NSApp sendAction:self.action to:self.target from:self];
    }
}
/* Programs whose item only sometimes has a menu set it in the button's
 * action and click the button again to open it. */
- (void)performClick:(id)sender {
    NSStatusItem *item = _bn_item;
    if (item.menu && self.isEnabled) [item popUpStatusItemMenu:item.menu];
    else [super performClick:sender];
}
- (void)mouseDown:(NSEvent *)event { [self _bn_handleStatusEvent:event]; }
- (void)mouseUp:(NSEvent *)event { [self _bn_handleStatusEvent:event]; }
- (void)rightMouseDown:(NSEvent *)event { [self _bn_handleStatusEvent:event]; }
- (void)rightMouseUp:(NSEvent *)event { [self _bn_handleStatusEvent:event]; }
@end

/* A status item's own view, from before it had a button: shown in place of
 * the button's contents. */
static const char kStatusViewKey;

@implementation NSStatusItem {
    __weak NSStatusBar *_statusBar;
    CGFloat _length;
    NSStatusBarButton *_button;
    NSMenu *_menu;
    BOOL _visible;
    BOOL _highlightMode;
    NSStatusItemBehavior _behavior;
    NSString *_autosaveName;
}
- (instancetype)initWithBNStatusBar:(NSStatusBar *)bar length:(CGFloat)length {
    self = [super init];
    _statusBar = bar;
    _length = length;
    _visible = YES;
    _button = [[NSStatusBarButton alloc] initWithFrame:NSMakeRect(0, 0, length > 0 ? length : 28, 24)];
    _button->_bn_item = self;
    _button.bordered = NO;
    _button.title = @"";
    return self;
}
- (NSStatusBar *)statusBar { return _statusBar; }
- (CGFloat)length { return _length; }
- (void)setLength:(CGFloat)l {
    _length = l;
    CGFloat w = l > 0 ? l : (_button.frame.size.width > 0 ? _button.frame.size.width : 28);
    _button.frame = NSMakeRect(_button.frame.origin.x, _button.frame.origin.y, w, 24);
    [_statusBar _bn_layout];
}
- (NSStatusBarButton *)button { return _button; }
- (NSMenu *)menu { return _menu; }
- (void)setMenu:(NSMenu *)m { _menu = m; }
- (BOOL)isVisible { return _visible; }
- (void)setVisible:(BOOL)v { _visible = v; [_statusBar _bn_layout]; }
- (BOOL)highlightMode { return _highlightMode; }
- (void)setHighlightMode:(BOOL)h { _highlightMode = h; }
- (NSImage *)image { return _button.image; }
- (void)setImage:(NSImage *)img { _button.image = img; }
- (NSImage *)alternateImage { return _button.alternateImage; }
- (void)setAlternateImage:(NSImage *)img { _button.alternateImage = img; }
- (NSString *)title { return _button.title; }
- (void)setTitle:(NSString *)t { _button.title = t; }
- (NSAttributedString *)attributedTitle { return _button.attributedTitle; }
- (void)setAttributedTitle:(NSAttributedString *)t { _button.attributedTitle = t; }
- (NSString *)toolTip { return _button.toolTip; }
- (void)setToolTip:(NSString *)t { _button.toolTip = t; }
- (id)target { return _button.target; }
- (void)setTarget:(id)t { _button.target = t; }
- (SEL)action { return _button.action; }
- (void)setAction:(SEL)a { _button.action = a; }
- (BOOL)isEnabled { return _button.isEnabled; }
- (void)setEnabled:(BOOL)e { _button.enabled = e; }
- (NSInteger)sendActionOn:(NSEventMask)mask {
    return ((NSInteger (*)(id, SEL, NSEventMask))objc_msgSend)(_button, @selector(sendActionOn:), mask);
}
- (NSStatusItemBehavior)behavior { return _behavior; }
- (void)setBehavior:(NSStatusItemBehavior)b { _behavior = b; }
- (NSStatusItemAutosaveName)autosaveName { return _autosaveName; }
- (void)setAutosaveName:(NSStatusItemAutosaveName)n { _autosaveName = [n copy]; }
- (void)popUpStatusItemMenu:(NSMenu *)menu {
    if ([_button.superview isKindOfClass:BNMenuBarView.class])
        [menu _bn_openFromBar:_button.superview at:_button.frame.origin];
    else if (menu) [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, 0) inView:_button];
}
- (void)_bn_buttonClicked:(id)sender {
    (void)sender;
    if (_menu) [self popUpStatusItemMenu:_menu];
}
- (NSView *)view { return objc_getAssociatedObject(self, &kStatusViewKey); }
- (void)setView:(NSView *)view {
    [self.view removeFromSuperview];
    objc_setAssociatedObject(self, &kStatusViewKey, view, OBJC_ASSOCIATION_RETAIN);
    if (!view) return;
    [self.button addSubview:view];
    if (view.frame.size.width > 0) self.length = view.frame.size.width;
}
- (void)drawStatusBarBackgroundInRect:(NSRect)rect withHighlight:(BOOL)highlighted {
    if (!highlighted) return;
    [NSColor.selectedContentBackgroundColor setFill];
    NSRectFill(rect);
}
@end

@implementation NSStatusBar {
    NSMutableArray<NSStatusItem *> *_items;
    NSPanel *_barPanel;
}
+ (NSStatusBar *)systemStatusBar {
    static NSStatusBar *bar;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        bar = [[NSStatusBar alloc] init];
        bar->_items = [NSMutableArray array];
    });
    return bar;
}
- (void)_bn_layout {
    if (!NSApp) return;
    if (bn_menu_area(NULL)) {
        if (_barPanel.visible) [_barPanel orderOut:nil];
        bn_menu_bar_layout(_items);
        return;
    }
    if (!NSApp.isRunning) return;
    NSMutableArray<NSStatusItem *> *vis = [NSMutableArray array];
    for (NSStatusItem *it in _items)
        if (it.isVisible && it.button) [vis addObject:it];
    if (!vis.count) {
        [_barPanel orderOut:nil];
        return;
    }
    CGFloat x = 6, h = 28;
    for (NSStatusItem *it in vis) {
        CGFloat w = it.length > 0 ? it.length : it.button.frame.size.width;
        if (w < 24) w = 28;
        if (it.button.title.length && w < (CGFloat)it.button.title.length * 8 + 14)
            w = (CGFloat)it.button.title.length * 8 + 14;
        it.button.frame = NSMakeRect(x, 2, w, 24);
        x += w + 4;
    }
    CGFloat totalW = x + 4;
    if (totalW < 120) totalW = 120;
    NSRect scr = [NSScreen mainScreen] ? [NSScreen mainScreen].frame : NSMakeRect(0, 0, 1440, 900);
    NSRect frame = NSMakeRect(MAX(0, scr.size.width - totalW - 16), MAX(0, scr.size.height - h - 8), totalW, h);
    if (!_barPanel) {
        _barPanel = [[NSPanel alloc] initWithContentRect:frame
                                               styleMask:NSWindowStyleMaskTitled
                                                 backing:NSBackingStoreBuffered defer:NO];
        NSString *appName = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleName"] ?: @"Status Bar";
        _barPanel.title = [NSString stringWithFormat:@"%@ Menu Bar", appName];
        _barPanel.level = NSStatusWindowLevel;
        _barPanel.backgroundColor = [NSColor colorWithRed:0.93 green:0.93 blue:0.94 alpha:1.0];
    } else {
        [_barPanel setFrame:[_barPanel constrainFrameRect:[_barPanel frameRectForContentRect:frame] toScreen:nil] display:NO];
    }
    NSView *cv = _barPanel.contentView;
    for (NSView *sub in [cv.subviews copy]) [sub removeFromSuperview];
    for (NSStatusItem *it in vis) {
        if (it.button.superview != cv) [cv addSubview:it.button];
    }
    [_barPanel orderFront:nil];
    cv.needsDisplay = YES;
}
- (NSStatusItem *)statusItemWithLength:(CGFloat)length {
    NSStatusItem *i = [[NSStatusItem alloc] initWithBNStatusBar:self length:length];
    [_items addObject:i];
    [self _bn_layout];
    return i;
}
- (void)removeStatusItem:(NSStatusItem *)item {
    [_items removeObjectIdenticalTo:item];
    [self _bn_layout];
}
- (BOOL)isVertical { return NO; }
- (CGFloat)thickness { return 25; }
@end
