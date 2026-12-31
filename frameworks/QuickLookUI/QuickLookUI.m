/* QuickLookUI's preview panel (see the header). */
#import <QuickLookUI/QuickLookUI.h>
#import <WebKit/WebKit.h>
#import "../QuickLook/QLHost.h"

static QLPreviewPanel *shared;

@implementation NSURL (QLPreviewConvenienceAdditions)
- (NSURL *)previewItemURL { return self; }
@end

/* WebKit is loaded for the first web page only: every program with a preview panel would start with it. */
static NSView *web_view(NSRect frame, BNQLRequest *made) {
    [[NSBundle bundleWithIdentifier:@"com.apple.WebKit"] load];
    WKWebView *web = [[NSClassFromString(@"WKWebView") alloc] initWithFrame:frame];
    [web loadData:made.data MIMEType:@"text/html"
        characterEncodingName:made.properties[(__bridge id)kQLPreviewPropertyTextEncodingNameKey] ?: @"utf-8" baseURL:made.url];
    return web;
}
static NSView *text_view(NSRect frame, NSString *text) {
    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:frame];
    NSTextView *view = [[NSTextView alloc] initWithFrame:(NSRect){NSZeroPoint, scroll.contentSize}];
    view.editable = NO;
    view.font = [NSFont userFixedPitchFontOfSize:11];
    view.autoresizingMask = NSViewWidthSizable;
    view.string = text;
    scroll.hasVerticalScroller = YES;
    scroll.documentView = view;
    return scroll;
}
static NSView *picture_view(NSRect frame, NSImage *image) {
    NSImageView *view = [[NSImageView alloc] initWithFrame:frame];
    view.imageScaling = NSImageScaleProportionallyDown;
    view.image = image;
    return view;
}

static NSString *title_of(id<QLPreviewItem> item) {
    NSString *title = [item respondsToSelector:@selector(previewItemTitle)] ? item.previewItemTitle : nil;
    return title ?: item.previewItemURL.lastPathComponent;
}

/* One item being made into a view, away from the main thread. */
@interface BNPreview : NSObject
- (void)show:(id<QLPreviewItem>)item then:(void (^)(BNQLRequest *made, NSImage *image))then; /* made is nil for what cannot be shown */
- (void)cancel;
@end
@implementation BNPreview {
    BNQLRequest *_work;
}
- (void)cancel {
    [_work cancel];
    _work = nil;
}
- (void)show:(id<QLPreviewItem>)item then:(void (^)(BNQLRequest *, NSImage *))then {
    [self cancel];
    NSURL *url = item.previewItemURL;
    BNQLRequest *work = url.isFileURL ? [[BNQLRequest alloc] initForPreview:YES ofURL:url size:CGSizeMake(1e4, 1e4) scale:1 icon:NO] : nil;
    if (!work.type) {
        then(nil, nil);
        return;
    }
    _work = work;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        BOOL made = [work run];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self->_work != work) return;
            NSImage *image = nil;
            CGImageRef picture = made && !work.text ? [work copyPicture] : NULL;
            if (picture) image = [[NSImage alloc] initWithCGImage:picture size:NSZeroSize];
            CGImageRelease(picture);
            then(made ? work : nil, image);
        });
    });
}
@end
static NSView *view_of(NSRect frame, BNQLRequest *made, NSImage *image) {
    return image ? picture_view(frame, image)
         : made.text ? text_view(frame, made.text)
         : BNQLDistance(made.dataType, @"public.html") != NSNotFound ? web_view(frame, made)
         : [[NSView alloc] initWithFrame:frame];
}

@implementation QLPreviewView {
    BNPreview *_preview;
    BOOL _closed;
}
@synthesize previewItem = _previewItem;
- (instancetype)initWithFrame:(NSRect)frame style:(QLPreviewViewStyle)style {
    if ((self = [super initWithFrame:frame])) {
        _preview = [BNPreview new];
        _shouldCloseWithWindow = YES;
    }
    return self;
}
- (instancetype)initWithFrame:(NSRect)frame { return [self initWithFrame:frame style:QLPreviewViewStyleNormal]; }
- (void)setPreviewItem:(id<QLPreviewItem>)item {
    if (_closed) return;
    _previewItem = item;
    _displayState = [item respondsToSelector:@selector(previewItemDisplayState)] ? item.previewItemDisplayState : nil;
    [self refreshPreviewItem];
}
- (void)bn_fill:(NSView *)view {
    for (NSView *old in self.subviews.copy) [old removeFromSuperview];
    view.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    if (view) [self addSubview:view];
}
- (void)refreshPreviewItem {
    if (_closed) return;
    [self bn_fill:nil];
    __weak QLPreviewView *weak = self;
    [_preview show:_previewItem then:^(BNQLRequest *made, NSImage *image) {
        QLPreviewView *view = weak;
        if (made) [view bn_fill:view_of(view.bounds, made, image)];
    }];
}
- (void)close {
    _closed = YES;
    _previewItem = nil;
    [_preview cancel];
    [self bn_fill:nil];
}
- (void)viewWillMoveToWindow:(NSWindow *)window {
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center removeObserver:self name:NSWindowWillCloseNotification object:nil];
    if (window) [center addObserver:self selector:@selector(bn_windowCloses:) name:NSWindowWillCloseNotification object:window];
    [super viewWillMoveToWindow:window];
}
- (void)bn_windowCloses:(NSNotification *)note {
    if (_shouldCloseWithWindow) [self close];
}
@end

@implementation NSObject (QLPreviewPanelController)
- (BOOL)acceptsPreviewPanelControl:(QLPreviewPanel *)panel { return NO; }
- (void)beginPreviewPanelControl:(QLPreviewPanel *)panel {}
- (void)endPreviewPanelControl:(QLPreviewPanel *)panel {}
@end

@implementation QLPreviewPanel {
    BNPreview *_preview;
}
@synthesize dataSource = _dataSource;
@dynamic delegate;
+ (QLPreviewPanel *)sharedPreviewPanel {
    if (!shared) {
        shared = [[QLPreviewPanel alloc] initWithContentRect:NSMakeRect(200, 200, 640, 480)
                                                   styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                                             NSWindowStyleMaskResizable
                                                     backing:NSBackingStoreBuffered
                                                       defer:YES];
        shared.title = @"Quick Look";
        shared.releasedWhenClosed = NO;
        shared->_preview = [BNPreview new];
        [NSNotificationCenter.defaultCenter addObserver:shared selector:@selector(bn_mainWindowChanged:)
                                                   name:NSWindowDidBecomeMainNotification object:nil];
    }
    return shared;
}
+ (BOOL)sharedPreviewPanelExists { return shared != nil; }

- (id<QLPreviewItem>)currentPreviewItem {
    id<QLPreviewPanelDataSource> ds = self.dataSource;
    NSInteger n = ds ? [ds numberOfPreviewItemsInPreviewPanel:self] : 0;
    if (_currentPreviewItemIndex < 0 || _currentPreviewItemIndex >= n) return nil;
    return [ds previewPanel:self previewItemAtIndex:_currentPreviewItemIndex];
}
@synthesize currentPreviewItemIndex = _currentPreviewItemIndex;
- (void)setCurrentPreviewItemIndex:(NSInteger)i {
    _currentPreviewItemIndex = i;
    [self refreshCurrentPreviewItem];
}

- (void)refreshCurrentPreviewItem {
    id<QLPreviewItem> item = self.currentPreviewItem;
    NSString *title = title_of(item);
    self.title = title.length ? title : @"Quick Look";
    self.displayState = [item respondsToSelector:@selector(previewItemDisplayState)] ? item.previewItemDisplayState : nil;
    [_preview show:item then:^(BNQLRequest *made, NSImage *image) { [self bn_show:made image:image]; }];
}
- (void)bn_show:(BNQLRequest *)made image:(NSImage *)image {
    NSDictionary *said = made.properties, *info = made.generatorBundle.infoDictionary;
    CGFloat width = [said[(__bridge id)kQLPreviewPropertyWidthKey] doubleValue] ?: [info[@"QLPreviewWidth"] doubleValue] ?: image.size.width;
    CGFloat height = [said[(__bridge id)kQLPreviewPropertyHeightKey] doubleValue] ?: [info[@"QLPreviewHeight"] doubleValue] ?: image.size.height;
    NSSize screen = (self.screen ?: NSScreen.mainScreen).visibleFrame.size;
    if (width > 0 && height > 0) {
        CGFloat fit = screen.width > 0 ? MIN(1, MIN(screen.width * 0.8 / width, screen.height * 0.8 / height)) : 1;
        [self setContentSize:NSMakeSize(MAX(160, width * fit), MAX(120, height * fit))];
    }
    NSString *name = said[(__bridge id)kQLPreviewPropertyDisplayNameKey];
    if ([name isKindOfClass:[NSString class]] && name.length) self.title = name;
    self.contentView = view_of((NSRect){NSZeroPoint, self.contentView.frame.size}, made, image);
}
- (void)reloadData {
    NSInteger n = [self.dataSource numberOfPreviewItemsInPreviewPanel:self];
    self.currentPreviewItemIndex = MAX(0, MIN(_currentPreviewItemIndex, n - 1));
}
- (BOOL)isInFullScreenMode { return NO; }
- (BOOL)enterFullScreenMode:(NSScreen *)screen withOptions:(NSDictionary *)options { return NO; }
- (void)exitFullScreenModeWithOptions:(NSDictionary *)options {}

/* ---- who says what it shows ---- */

- (id)bn_nextController {
    NSWindow *window = NSApp.mainWindow ?: NSApp.keyWindow;
    if (window == self) window = nil;
    for (NSResponder *each = window.firstResponder ?: window; each; each = each.nextResponder)
        if ([each acceptsPreviewPanelControl:self]) return each;
    for (id each in @[ window ?: NSNull.null, window.delegate ?: NSNull.null, window.windowController ?: NSNull.null, NSApp, NSApp.delegate ?: NSNull.null ])
        if ([each respondsToSelector:@selector(acceptsPreviewPanelControl:)] && [each acceptsPreviewPanelControl:self]) return each;
    return nil;
}
- (void)bn_setController:(id)next {
    if (next == _currentController) return;
    id old = _currentController;
    _currentController = nil;
    [old endPreviewPanelControl:self];
    if (!next) return;
    _currentController = next;
    _currentPreviewItemIndex = 0;
    [next beginPreviewPanelControl:self];
    [self reloadData];
}
- (void)updateController { [self bn_setController:[self bn_nextController]]; }
- (void)bn_mainWindowChanged:(NSNotification *)note {
    if (self.visible && note.object != self) [self updateController];
}
- (void)orderFront:(id)sender {
    if (!self.visible) [self updateController];
    [super orderFront:sender];
}
- (void)makeKeyAndOrderFront:(id)sender {
    if (!self.visible) [self updateController];
    [super makeKeyAndOrderFront:sender];
}
- (void)orderOut:(id)sender {
    [super orderOut:sender];
    [self bn_setController:nil];
}
- (void)close {
    [super close];
    [self bn_setController:nil];
}
/* Space and Escape put it away and the arrows go through its items; other
 * keys are the delegate's first, so that a list can move its selection. */
- (void)sendEvent:(NSEvent *)event {
    if (event.type == NSEventTypeKeyDown && !(event.modifierFlags & (NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption))) {
        unichar key = event.charactersIgnoringModifiers.length ? [event.charactersIgnoringModifiers characterAtIndex:0] : 0;
        if (key == ' ' || key == 0x1b) {
            [self close];
            return;
        }
        NSInteger n = [self.dataSource numberOfPreviewItemsInPreviewPanel:self];
        if (n > 1 && (key == NSLeftArrowFunctionKey || key == NSRightArrowFunctionKey)) {
            self.currentPreviewItemIndex = (_currentPreviewItemIndex + (key == NSRightArrowFunctionKey ? 1 : n - 1)) % n;
            return;
        }
    }
    id<QLPreviewPanelDelegate> delegate = self.delegate;
    if ((event.type == NSEventTypeKeyDown || event.type == NSEventTypeKeyUp) && [delegate respondsToSelector:@selector(previewPanel:handleEvent:)] &&
        [delegate previewPanel:self handleEvent:event])
        return;
    [super sendEvent:event];
}
@end
