/* Methods of the core classes that programs rely on being there, whether or
 * not they do much here: hooks subclasses call super in, questions with a
 * plain answer, and older names of things done elsewhere. */
#import <AppKit/AppKit.h>
#include <math.h>
#include <objc/runtime.h>

@interface NSWindow (BittenBacking)
- (CGContextRef)_bn_backingContext;
- (NSRect)_bn_clientRect;
- (void)_bn_present:(CGContextRef)c rect:(NSRect)dirty full:(BOOL)full;
@end

@interface NSScreen (BittenDevice)
@property (readonly) NSDictionary *deviceDescription;
@end
@interface NSView (BittenOldDragging)
- (void)dragImage:(NSImage *)image at:(NSPoint)at offset:(NSSize)offset event:(NSEvent *)event
       pasteboard:(NSPasteboard *)pasteboard source:(id)source slideBack:(BOOL)slide;
@end

static NSRect aligned(NSRect r, CGFloat scale) {
    CGFloat x = round(NSMinX(r) * scale) / scale, y = round(NSMinY(r) * scale) / scale;
    return NSMakeRect(x, y, round(NSMaxX(r) * scale) / scale - x, round(NSMaxY(r) * scale) / scale - y);
}

/* ---- views ---- */

@implementation NSView (BittenDocumented)
- (BOOL)isOpaque { return NO; }
- (NSView *)opaqueAncestor {
    for (NSView *v = self; v; v = v.superview)
        if (v.isOpaque || !v.superview) return v;
    return self;
}
- (void)viewWillDraw {
    for (NSView *v in self.subviews)
        if (!v.isHidden) [v viewWillDraw];
}

/* Coordinate systems move; they do not turn. */
- (void)setFrameRotation:(CGFloat)angle {}
- (CGFloat)frameRotation { return 0; }
- (CGFloat)frameCenterRotation { return 0; }
- (void)setFrameCenterRotation:(CGFloat)angle {}
- (void)setBoundsRotation:(CGFloat)angle {}
- (CGFloat)boundsRotation { return 0; }
- (void)rotateByAngle:(CGFloat)angle {}
- (BOOL)isRotatedFromBase { return NO; }
- (BOOL)isRotatedOrScaledFromBase { return NO; }
- (void)translateOriginToPoint:(NSPoint)p {
    NSPoint o = self.bounds.origin;
    [self setBoundsOrigin:NSMakePoint(o.x - p.x, o.y - p.y)];
}
- (void)scaleUnitSquareToSize:(NSSize)unit {
    NSSize s = self.bounds.size;
    if (unit.width > 0 && unit.height > 0) [self setBoundsSize:NSMakeSize(s.width / unit.width, s.height / unit.height)];
}
- (NSSize)convertSize:(NSSize)s fromView:(NSView *)view { return s; }
- (NSSize)convertSize:(NSSize)s toView:(NSView *)view { return s; }
- (NSRect)centerScanRect:(NSRect)r { return aligned(r, self.window ? self.window.backingScaleFactor : 1); }
- (NSRect)convertRectToLayer:(NSRect)r { return r; }
- (NSRect)convertRectFromLayer:(NSRect)r { return r; }
- (NSSize)convertSizeToLayer:(NSSize)s { return s; }
- (NSSize)convertSizeFromLayer:(NSSize)s { return s; }
- (NSPoint)convertPointToBase:(NSPoint)p { return [self convertPoint:p toView:nil]; }
- (NSPoint)convertPointFromBase:(NSPoint)p { return [self convertPoint:p fromView:nil]; }
- (NSSize)convertSizeToBase:(NSSize)s { return s; }
- (NSSize)convertSizeFromBase:(NSSize)s { return s; }
- (NSRect)convertRectToBase:(NSRect)r { return [self convertRect:r toView:nil]; }
- (NSRect)convertRectFromBase:(NSRect)r { return [self convertRect:r fromView:nil]; }

/* ---- drawing outside drawRect: ---- */
static NSMutableArray<NSView *> *focused;
- (BOOL)canDraw { return self.window.isVisible && !self.isHiddenOrHasHiddenAncestor && self.window._bn_backingContext; }
+ (NSView *)focusView { return focused.lastObject; }
- (void)lockFocus {
    if (!focused) focused = [NSMutableArray array];
    [focused addObject:self];
    [NSGraphicsContext saveGraphicsState];
    CGContextRef c = self.window._bn_backingContext;
    if (!c) return;
    CGContextSaveGState(c);
    NSRect inWindow = [self convertRect:self.visibleRect toView:nil];
    NSPoint origin = [self convertPoint:NSZeroPoint toView:nil];
    CGContextClipToRect(c, inWindow);
    CGContextTranslateCTM(c, origin.x, origin.y);
    if ([self convertPoint:NSMakePoint(0, 1) toView:nil].y < origin.y) CGContextScaleCTM(c, 1, -1);
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:self.isFlipped]];
}
- (void)unlockFocus {
    if (focused.lastObject != self) return;
    [focused removeLastObject];
    CGContextRef c = self.window._bn_backingContext;
    if (c) CGContextRestoreGState(c);
    [NSGraphicsContext restoreGraphicsState];
    if (c && !focused.count && self.window.isVisible) [self.window _bn_present:c rect:NSZeroRect full:YES];
}
- (void)displayIfNeeded { [self.window displayIfNeeded]; }
- (void)displayIfNeededIgnoringOpacity { [self.window displayIfNeeded]; }
- (void)displayIfNeededInRect:(NSRect)r { [self.window displayIfNeeded]; }
- (void)displayIfNeededInRectIgnoringOpacity:(NSRect)r { [self.window displayIfNeeded]; }
- (void)displayRect:(NSRect)r {
    [self setNeedsDisplayInRect:r];
    [self.window displayIfNeeded];
}
- (void)displayRectIgnoringOpacity:(NSRect)r { [self displayRect:r]; }
- (void)translateRectsNeedingDisplayInRect:(NSRect)r by:(NSSize)delta { [self setNeedsDisplayInRect:r]; }
- (BOOL)needsToDrawRect:(NSRect)r { return NSIntersectsRect(r, self.visibleRect); }
- (void)getRectsBeingDrawn:(const NSRect **)rects count:(NSInteger *)count {
    static const char key;
    NSMutableData *one = [NSMutableData dataWithLength:sizeof(NSRect)];
    *(NSRect *)one.mutableBytes = self.visibleRect;
    objc_setAssociatedObject(self, &key, one, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (rects) *rects = one.bytes;
    if (count) *count = 1;
}
- (BOOL)shouldDrawColor { return YES; }
- (BOOL)layerUsesCoreImageFilters { return NO; }
- (void)setLayerUsesCoreImageFilters:(BOOL)flag {}
- (BOOL)preservesContentDuringLiveResize { return NO; }
- (NSRect)rectPreservedDuringLiveResize { return NSZeroRect; }
- (void)getRectsExposedDuringLiveResize:(NSRect[4])rects count:(NSInteger *)count {
    rects[0] = self.visibleRect;
    if (count) *count = 1;
}

/* ---- focus rings, scrolling, full screen ---- */
- (void)setKeyboardFocusRingNeedsDisplayInRect:(NSRect)r { [self setNeedsDisplayInRect:r]; }
- (void)drawFocusRingMask {}
- (NSRect)focusRingMaskBounds { return NSZeroRect; }
- (void)noteFocusRingMaskChanged { self.needsDisplay = YES; }
- (void)reflectScrolledClipView:(NSClipView *)clip {}
- (NSRect)rectForSmartMagnificationAtPoint:(NSPoint)p inRect:(NSRect)visible { return NSZeroRect; }
- (BOOL)needsPanelToBecomeKey { return NO; }
- (id)pressureConfiguration { return objc_getAssociatedObject(self, @selector(pressureConfiguration)); }
- (void)setPressureConfiguration:(id)c { objc_setAssociatedObject(self, @selector(pressureConfiguration), c, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (BOOL)enterFullScreenMode:(NSScreen *)screen withOptions:(NSDictionary *)options { return NO; }
- (void)exitFullScreenModeWithOptions:(NSDictionary *)options {}
- (BOOL)isInFullScreenMode { return NO; }
- (BOOL)dragFile:(NSString *)path fromRect:(NSRect)r slideBack:(BOOL)slide event:(NSEvent *)event { return NO; }
- (BOOL)dragPromisedFilesOfTypes:(NSArray *)types fromRect:(NSRect)r source:(id)source slideBack:(BOOL)slide event:(NSEvent *)event {
    return NO;
}

/* ---- printing: hooks of a print operation, and there is no printer ---- */
- (void)print:(id)sender {
    [((id (*)(id, SEL, id))objc_msgSend)(NSClassFromString(@"NSPrintOperation"), @selector(printOperationWithView:), self)
        performSelector:@selector(runOperation)];
}
- (void)writeEPSInsideRect:(NSRect)r toPasteboard:(NSPasteboard *)pasteboard {}
- (void)writePDFInsideRect:(NSRect)r toPasteboard:(NSPasteboard *)pasteboard {}
- (BOOL)knowsPageRange:(NSRange *)range { return NO; }
- (CGFloat)heightAdjustLimit { return 0.2; }
- (CGFloat)widthAdjustLimit { return 0.2; }
- (NSRect)rectForPage:(NSInteger)page { return NSZeroRect; }
- (NSPoint)locationOfPrintRect:(NSRect)r { return NSZeroPoint; }
- (void)beginDocument {}
- (void)endDocument {}
- (void)beginPageInRect:(NSRect)r atPlacement:(NSPoint)p {}
- (void)endPage {}
@end

@implementation NSResponder (BittenDocumented)
- (id)validRequestorForSendType:(NSPasteboardType)sendType returnType:(NSPasteboardType)returnType {
    return [self.nextResponder validRequestorForSendType:sendType returnType:returnType];
}
@end

/* ---- windows ---- */

@implementation NSWindow (BittenDocumented)
- (NSTimeInterval)animationResizeTime:(NSRect)frame {
    CGFloat change = fmax(fabs(frame.size.width - self.frame.size.width), fabs(frame.size.height - self.frame.size.height));
    return 0.2 * change / 150;
}
- (NSUInteger)resizeFlags { return NSApp.currentEvent.modifierFlags; }
- (NSDockTile *)dockTile { return NSApp.dockTile; }
- (BOOL)worksWhenModal { return NO; }
- (NSRect)backingAlignedRect:(NSRect)r options:(NSUInteger)options { return aligned(r, self.backingScaleFactor); }
- (NSPoint)convertPointToBacking:(NSPoint)p { return NSMakePoint(p.x * self.backingScaleFactor, p.y * self.backingScaleFactor); }
- (NSPoint)convertPointFromBacking:(NSPoint)p { return NSMakePoint(p.x / self.backingScaleFactor, p.y / self.backingScaleFactor); }
- (NSData *)dataWithEPSInsideRect:(NSRect)r { return nil; }
- (NSData *)dataWithPDFInsideRect:(NSRect)r { return nil; }
- (NSBackingStoreType)backingType { return NSBackingStoreBuffered; }
- (void)setBackingType:(NSBackingStoreType)type {}
- (NSScreen *)deepestScreen { return self.screen; }
- (NSDictionary *)deviceDescription { return (self.screen ?: NSScreen.mainScreen).deviceDescription; }
- (NSGraphicsContext *)graphicsContext {
    CGContextRef c = self._bn_backingContext;
    return c ? [NSGraphicsContext graphicsContextWithCGContext:c flipped:NO] : nil;
}
- (void)runToolbarCustomizationPalette:(id)sender {}
- (NSEvent *)currentEvent { return NSApp.currentEvent; }
- (void)postEvent:(NSEvent *)event atStart:(BOOL)first { [NSApp postEvent:event atStart:first]; }
- (void)discardEventsMatchingMask:(NSEventMask)mask beforeEvent:(NSEvent *)last { [NSApp discardEventsMatchingMask:mask beforeEvent:last]; }
- (void)disableKeyEquivalentForDefaultButtonCell {}
- (void)enableKeyEquivalentForDefaultButtonCell {}
- (void)dragImage:(NSImage *)image at:(NSPoint)at offset:(NSSize)offset event:(NSEvent *)event pasteboard:(NSPasteboard *)pasteboard
           source:(id)source slideBack:(BOOL)slide {
    NSView *content = self.contentView;
    [content dragImage:image at:[content convertPoint:at fromView:nil] offset:offset event:event pasteboard:pasteboard source:source
             slideBack:slide];
}
- (NSDraggingSession *)beginDraggingSessionWithItems:(NSArray<NSDraggingItem *> *)items event:(NSEvent *)event
                                              source:(id<NSDraggingSource>)source {
    return [self.contentView beginDraggingSessionWithItems:items event:event source:source];
}
- (void)cacheImageInRect:(NSRect)r {}
- (void)restoreCachedImage {}
- (void)discardCachedImage {}
- (void)discardCursorRects {}
- (NSInteger)gState { return 0; }
- (void *)windowRef { return NULL; }
- (BOOL)canBeVisibleOnAllSpaces { return (self.collectionBehavior & NSWindowCollectionBehaviorCanJoinAllSpaces) != 0; }
- (void)setCanBeVisibleOnAllSpaces:(BOOL)flag {
    NSWindowCollectionBehavior all = NSWindowCollectionBehaviorCanJoinAllSpaces;
    self.collectionBehavior = flag ? self.collectionBehavior | all : self.collectionBehavior & ~all;
}
- (void)layoutIfNeeded { [self.contentView layoutSubtreeIfNeeded]; }
- (NSInteger)anchorAttributeForOrientation:(NSInteger)orientation { return 0; }
- (void)setAnchorAttribute:(NSInteger)attribute forOrientation:(NSInteger)orientation {}
@end

@implementation NSScreen (BittenDocumented)
- (NSRect)backingAlignedRect:(NSRect)r options:(NSUInteger)options { return aligned(r, self.backingScaleFactor); }
@end

/* ---- menus ---- */

@implementation NSMenu (BittenDocumented)
- (NSInteger)_bn_indexWhere:(BOOL (^)(NSMenuItem *))matches {
    NSArray<NSMenuItem *> *items = self.itemArray;
    for (NSUInteger i = 0; i < items.count; i++)
        if (matches(items[i])) return (NSInteger)i;
    return -1;
}
- (NSInteger)indexOfItemWithTag:(NSInteger)tag { return [self _bn_indexWhere:^BOOL(NSMenuItem *i) { return i.tag == tag; }]; }
- (NSInteger)indexOfItemWithRepresentedObject:(id)object {
    return [self _bn_indexWhere:^BOOL(NSMenuItem *i) { return i.representedObject == object || [i.representedObject isEqual:object]; }];
}
- (NSInteger)indexOfItemWithTarget:(id)target andAction:(SEL)action {
    return [self _bn_indexWhere:^BOOL(NSMenuItem *i) { return i.target == target && (!action || i.action == action); }];
}
- (void)itemChanged:(NSMenuItem *)item {}
- (NSMenuItem *)highlightedItem {
    for (NSMenuItem *i in self.itemArray)
        if (i.isHighlighted) return i;
    return nil;
}
- (BOOL)allowsContextMenuPlugIns { return NO; }
- (void)setAllowsContextMenuPlugIns:(BOOL)flag {}
- (BOOL)showsStateColumn { return YES; }
- (void)setShowsStateColumn:(BOOL)flag {}
- (BOOL)isTornOff { return NO; }
@end

@implementation NSMenuItem (BittenDocumented)
- (NSInteger)indentationLevel { return [objc_getAssociatedObject(self, @selector(indentationLevel)) integerValue]; }
- (void)setIndentationLevel:(NSInteger)level {
    objc_setAssociatedObject(self, @selector(indentationLevel), @(MAX(0, MIN(level, 15))), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
/* An ampersand marks the letter after it; menus here do not show it. */
- (void)setTitleWithMnemonic:(NSString *)title { self.title = [title stringByReplacingOccurrencesOfString:@"&" withString:@""]; }
- (void)setMnemonicLocation:(NSUInteger)location {}
@end

/* ---- the pasteboard, the application, images ---- */

@implementation NSPasteboard (BittenDocumented)
- (NSUInteger)indexOfPasteboardItem:(NSPasteboardItem *)item { return [self.pasteboardItems indexOfObjectIdenticalTo:item]; }
- (NSInteger)prepareForNewContentsWithOptions:(NSUInteger)options { return [self clearContents]; }
- (BOOL)writeFileContents:(NSString *)path {
    NSData *data = [NSData dataWithContentsOfFile:path];
    return data && [self setData:data forType:@"NXFileContentsPboardType"];
}
- (NSString *)readFileContentsType:(NSPasteboardType)type toFile:(NSString *)path {
    NSData *data = [self dataForType:type ?: @"NXFileContentsPboardType"];
    return [data writeToFile:path atomically:YES] ? path : nil;
}
@end

@implementation NSApplication (BittenDocumented)
- (NSGraphicsContext *)context { return NSGraphicsContext.currentContext; }
- (void)preventWindowOrdering {}
- (void)reportException:(NSException *)exception { NSLog(@"%@: %@", exception.name, exception.reason); }
- (void)updateWindowsItem:(NSWindow *)window {}
- (void)runPageLayout:(id)sender {}
- (void)endSheet:(NSWindow *)sheet returnCode:(NSInteger)code {
    if (sheet.sheetParent) [sheet.sheetParent endSheet:sheet returnCode:code];
    else if (NSApp.modalWindow == sheet) [NSApp stopModalWithCode:code];
}
- (void)endSheet:(NSWindow *)sheet { [self endSheet:sheet returnCode:NSModalResponseStop]; }
- (NSWindow *)makeWindowsPerform:(SEL)selector inOrder:(BOOL)ordered {
    for (NSWindow *w in self.windows)
        if ([w respondsToSelector:selector] && ((id (*)(id, SEL))objc_msgSend)(w, selector)) return w;
    return nil;
}
- (NSUInteger)enabledRemoteNotificationTypes { return 0; }
- (void)activateContextHelpMode:(id)sender {}
- (void)extendStateRestoration {}
- (void)completeStateRestoration {}
- (BOOL)isProtectedDataAvailable { return YES; }
@end

@implementation NSImage (BittenDocumented)
- (void)lockFocusFlipped:(BOOL)flipped {
    [self lockFocus];
    if (!flipped) return;
    CGContextRef c = NSGraphicsContext.currentContext.CGContext;
    CGContextTranslateCTM(c, 0, self.size.height);
    CGContextScaleCTM(c, 1, -1);
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:YES]];
}
- (BOOL)drawRepresentation:(NSImageRep *)rep inRect:(NSRect)r { return [rep drawInRect:r]; }
- (NSData *)TIFFRepresentationUsingCompression:(NSUInteger)compression factor:(float)factor { return self.TIFFRepresentation; }
- (BOOL)hitTestRect:(NSRect)test withImageDestinationRect:(NSRect)image context:(NSGraphicsContext *)context
              hints:(NSDictionary *)hints flipped:(BOOL)flipped { return NSIntersectsRect(test, image); }
- (void)dissolveToPoint:(NSPoint)p fraction:(CGFloat)fraction {
    [self drawAtPoint:p fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:fraction];
}
- (id)delegate { return objc_getAssociatedObject(self, @selector(delegate)); }
- (void)setDelegate:(id)delegate { objc_setAssociatedObject(self, @selector(delegate), delegate, OBJC_ASSOCIATION_ASSIGN); }
- (void)setDataRetained:(BOOL)flag {}
- (BOOL)isDataRetained { return YES; }
- (void)setCachedSeparately:(BOOL)flag {}
- (void)setCacheDepthMatchesImageDepth:(BOOL)flag {}
@end
