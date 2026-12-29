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

@implementation QLPreviewPanel {
    BNQLRequest *_work;
}
@synthesize dataSource = _dataSource;
+ (QLPreviewPanel *)sharedPreviewPanel {
    if (!shared) {
        shared = [[QLPreviewPanel alloc] initWithContentRect:NSMakeRect(200, 200, 640, 480)
                                                   styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                                             NSWindowStyleMaskResizable
                                                     backing:NSBackingStoreBuffered
                                                       defer:YES];
        shared.title = @"Quick Look";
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
    NSString *title = [item respondsToSelector:@selector(previewItemTitle)] ? item.previewItemTitle : nil;
    if (!title) title = item.previewItemURL.lastPathComponent;
    self.title = title.length ? title : @"Quick Look";
    [_work cancel];
    NSURL *url = item.previewItemURL;
    BNQLRequest *work = url.isFileURL ? [[BNQLRequest alloc] initForPreview:YES ofURL:url size:CGSizeMake(1e4, 1e4) scale:1 icon:NO] : nil;
    _work = work;
    if (!work.type) {
        self.contentView = [[NSView alloc] initWithFrame:self.contentView.frame];
        return;
    }
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        BOOL made = [work run];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self->_work == work) [self bn_show:made ? work : nil];
        });
    });
}
- (void)bn_show:(BNQLRequest *)made {
    NSImage *image = nil;
    CGImageRef picture = made && !made.text ? [made copyPicture] : NULL;
    if (picture) image = [[NSImage alloc] initWithCGImage:picture size:NSZeroSize];
    CGImageRelease(picture);
    NSDictionary *said = made.properties, *info = made.generatorBundle.infoDictionary;
    CGFloat width = [said[(__bridge id)kQLPreviewPropertyWidthKey] doubleValue] ?: [info[@"QLPreviewWidth"] doubleValue] ?: image.size.width;
    CGFloat height = [said[(__bridge id)kQLPreviewPropertyHeightKey] doubleValue] ?: [info[@"QLPreviewHeight"] doubleValue] ?: image.size.height;
    NSSize screen = (self.screen ?: NSScreen.mainScreen).visibleFrame.size;
    if (width > 0 && height > 0) {
        CGFloat fit = screen.width > 0 ? MIN(1, MIN(screen.width * 0.8 / width, screen.height * 0.8 / height)) : 1;
        [self setContentSize:NSMakeSize(MAX(160, width * fit), MAX(120, height * fit))];
    }
    NSString *name = said[(__bridge id)kQLPreviewPropertyDisplayNameKey], *text = made.text;
    if ([name isKindOfClass:[NSString class]] && name.length) self.title = name;
    NSRect frame = {NSZeroPoint, self.contentView.frame.size};
    self.contentView = image ? picture_view(frame, image)
                       : text ? text_view(frame, text)
                       : BNQLDistance(made.dataType, @"public.html") != NSNotFound ? web_view(frame, made)
                       : [[NSView alloc] initWithFrame:frame];
}
- (void)reloadData { [self refreshCurrentPreviewItem]; }
- (void)updateController {}
- (BOOL)isInFullScreenMode { return NO; }
- (BOOL)enterFullScreenMode:(NSScreen *)screen withOptions:(NSDictionary *)options { return NO; }
- (void)exitFullScreenModeWithOptions:(NSDictionary *)options {}
@end
