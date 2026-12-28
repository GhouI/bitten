/* AppKit's older calls, which programs built on wxWidgets (Audacity, Poedit,
 * PrusaSlicer) still make: colours by role from before Yosemite, panels run
 * for a directory and file name, images composited to a point, and the
 * pieces of search fields and tab views they reach into. */

#import <AppKit/AppKit.h>
#import <objc/message.h>
#import <objc/runtime.h>

@interface NSColor (BittenElsewhere)
- (NSInteger)type;
- (NSImage *)patternImage;
@end
@interface NSTabView (BittenElsewhere)
- (NSArray<NSTabViewItem *> *)tabViewItems;
- (NSRect)contentRect;
@end

static id kept(id self, SEL key) { return objc_getAssociatedObject(self, key); }
static void keep(id self, SEL key, id value) { objc_setAssociatedObject(self, key, value, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }

/* ---- colours -------------------------------------------------------------------- */

@implementation NSColor (BittenClassic)
static BOOL ignores_alpha = YES;
+ (BOOL)ignoresAlpha { return ignores_alpha; }
+ (void)setIgnoresAlpha:(BOOL)flag { ignores_alpha = flag; }
#define ROLE(name, other) +(NSColor *)name { return [self other]; }
ROLE(controlHighlightColor, highlightColor)
ROLE(controlLightHighlightColor, highlightColor)
ROLE(controlShadowColor, separatorColor)
ROLE(controlDarkShadowColor, separatorColor)
ROLE(secondarySelectedControlColor, unemphasizedSelectedContentBackgroundColor)
ROLE(selectedMenuItemColor, selectedContentBackgroundColor)
ROLE(alternateSelectedControlColor, selectedContentBackgroundColor)
ROLE(selectedKnobColor, selectedControlColor)
ROLE(scrollBarColor, controlBackgroundColor)
ROLE(knobColor, controlColor)
ROLE(headerColor, controlBackgroundColor)
ROLE(windowFrameColor, separatorColor)
- (NSColor *)colorUsingColorSpaceName:(NSString *)name device:(NSDictionary *)device { return [self colorUsingColorSpaceName:name]; }
- (NSColor *)colorUsingColorSpaceName:(NSString *)name {
    if ([name isEqualToString:@"NSNamedColorSpace"]) return self.type == 2 ? self : nil;
    if ([name isEqualToString:@"NSPatternColorSpace"]) return self.patternImage ? self : nil;
    if ([name rangeOfString:@"White"].location != NSNotFound) return [self colorUsingColorSpace:NSColorSpace.deviceGrayColorSpace];
    if ([name rangeOfString:@"RGB"].location != NSNotFound) return [self colorUsingColorSpace:NSColorSpace.sRGBColorSpace];
    return name ? nil : self;
}
@end

/* ---- images ---------------------------------------------------------------------- */

@implementation NSImage (BittenClassic)
- (BOOL)scalesWhenResized { return YES; }
- (void)setScalesWhenResized:(BOOL)flag {}
- (void)compositeToPoint:(NSPoint)p operation:(NSCompositingOperation)op {
    [self compositeToPoint:p fromRect:NSZeroRect operation:op fraction:1];
}
- (void)compositeToPoint:(NSPoint)p operation:(NSCompositingOperation)op fraction:(CGFloat)fraction {
    [self compositeToPoint:p fromRect:NSZeroRect operation:op fraction:fraction];
}
- (void)compositeToPoint:(NSPoint)p fromRect:(NSRect)from operation:(NSCompositingOperation)op {
    [self compositeToPoint:p fromRect:from operation:op fraction:1];
}
/* Unlike drawing, compositing keeps the image upright in a flipped view:
 * the point is its bottom left as seen. */
- (void)compositeToPoint:(NSPoint)p fromRect:(NSRect)from operation:(NSCompositingOperation)op fraction:(CGFloat)fraction {
    NSSize size = NSIsEmptyRect(from) ? self.size : from.size;
    NSGraphicsContext *context = NSGraphicsContext.currentContext;
    if (!context.isFlipped) {
        [self drawInRect:NSMakeRect(p.x, p.y, size.width, size.height) fromRect:from operation:op fraction:fraction];
        return;
    }
    CGContextRef cg = context.CGContext;
    CGContextSaveGState(cg);
    CGContextTranslateCTM(cg, p.x, p.y);
    CGContextScaleCTM(cg, 1, -1);
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:cg flipped:NO];
    [self drawInRect:NSMakeRect(0, 0, size.width, size.height) fromRect:from operation:op fraction:fraction];
    [NSGraphicsContext restoreGraphicsState];
    CGContextRestoreGState(cg);
}
- (BOOL)lockFocusIfCanDraw {
    if (self.size.width <= 0 || self.size.height <= 0) return NO;
    [self lockFocus];
    return YES;
}
/* There is no icon database: GetIconRef and its kin find no icon either. */
- (instancetype)initWithIconRef:(void *)icon { return nil; }
@end

@implementation NSBitmapImageRep (BittenClassic)
/* The pixels of the focused view (or locked image) under a rectangle. */
- (instancetype)initWithFocusedViewRect:(NSRect)rect {
    CGContextRef cg = NSGraphicsContext.currentContext.CGContext;
    CGImageRef whole = cg ? CGBitmapContextCreateImage(cg) : NULL;
    if (!whole) return nil;
    CGRect device = CGContextConvertRectToDeviceSpace(cg, rect);
    device.origin.y = CGImageGetHeight(whole) - CGRectGetMaxY(device);
    CGImageRef part = CGImageCreateWithImageInRect(whole, CGRectIntegral(device));
    CGImageRelease(whole);
    if (!part) return nil;
    self = [self initWithCGImage:part];
    CGImageRelease(part);
    self.size = rect.size;
    return self;
}
@end

@implementation NSGraphicsContext (BittenClassic)
+ (NSGraphicsContext *)graphicsContextWithGraphicsPort:(void *)port flipped:(BOOL)flipped {
    return port ? [self graphicsContextWithCGContext:port flipped:flipped] : nil;
}
@end

/* ---- open and save panels --------------------------------------------------------- */

@implementation NSSavePanel (BittenClassic)
- (void)_bn_startAt:(NSString *)directory file:(NSString *)name {
    if (directory.length) self.directoryURL = [NSURL fileURLWithPath:directory isDirectory:YES];
    if (name.length) self.nameFieldStringValue = name.lastPathComponent;
}
- (NSString *)filename { return self.URL.path; }
- (NSString *)directory { return self.directoryURL.path; }
- (void)setDirectory:(NSString *)path { self.directoryURL = path ? [NSURL fileURLWithPath:path isDirectory:YES] : nil; }
- (NSString *)requiredFileType { return self.allowedFileTypes.firstObject; }
- (void)setRequiredFileType:(NSString *)type { self.allowedFileTypes = type ? @[ type ] : nil; }
- (NSInteger)runModalForDirectory:(NSString *)directory file:(NSString *)name {
    [self _bn_startAt:directory file:name];
    return [self runModal];
}
- (void)_bn_sheetFor:(NSWindow *)window delegate:(id)delegate ended:(SEL)ended context:(void *)info {
    [self beginSheetModalForWindow:window completionHandler:^(NSModalResponse code) {
        if (delegate && ended) ((void (*)(id, SEL, id, NSInteger, void *))objc_msgSend)(delegate, ended, self, code, info);
    }];
}
- (void)beginSheetForDirectory:(NSString *)directory file:(NSString *)name modalForWindow:(NSWindow *)window
                 modalDelegate:(id)delegate didEndSelector:(SEL)ended contextInfo:(void *)info {
    [self _bn_startAt:directory file:name];
    [self _bn_sheetFor:window delegate:delegate ended:ended context:info];
}
@end
@implementation NSOpenPanel (BittenClassic)
- (NSArray<NSString *> *)filenames { return [self.URLs valueForKey:@"path"]; }
- (NSInteger)runModalForDirectory:(NSString *)directory file:(NSString *)name types:(NSArray *)types {
    self.allowedFileTypes = types;
    return [self runModalForDirectory:directory file:name];
}
- (NSInteger)runModalForTypes:(NSArray *)types { return [self runModalForDirectory:nil file:nil types:types]; }
- (void)beginSheetForDirectory:(NSString *)directory file:(NSString *)name types:(NSArray *)types modalForWindow:(NSWindow *)window
                 modalDelegate:(id)delegate didEndSelector:(SEL)ended contextInfo:(void *)info {
    self.allowedFileTypes = types;
    [self beginSheetForDirectory:directory file:name modalForWindow:window modalDelegate:delegate didEndSelector:ended contextInfo:info];
}
@end

/* ---- views and controls ------------------------------------------------------------- */

@implementation NSView (BittenClassic)
- (BOOL)acceptsTouchEvents { return [kept(self, @selector(acceptsTouchEvents)) boolValue]; }
- (void)setAcceptsTouchEvents:(BOOL)flag { keep(self, @selector(acceptsTouchEvents), @(flag)); }
@end

@implementation NSApplication (BittenClassic)
/* The menu to use as the application menu; ours is always the first. */
- (void)setAppleMenu:(NSMenu *)menu { keep(self, @selector(setAppleMenu:), menu); }
@end

/* Private, and what AppKit itself uses to find the special menus. */
@implementation NSMenu (BittenClassic)
- (NSString *)_menuName { return kept(self, @selector(_menuName)); }
- (void)_setMenuName:(NSString *)name {
    keep(self, @selector(_menuName), [name copy]);
    if ([name isEqualToString:@"NSWindowsMenu"]) NSApp.windowsMenu = self;
    else if ([name isEqualToString:@"NSServicesMenu"]) NSApp.servicesMenu = self;
}
@end

@implementation NSToolbar (BittenClassic)
- (NSUInteger)sizeMode { return [kept(self, @selector(sizeMode)) unsignedIntegerValue]; }
- (void)setSizeMode:(NSUInteger)mode { keep(self, @selector(sizeMode), @(mode)); }
@end

@implementation NSTabView (BittenClassic)
- (NSTabViewItem *)tabViewItemAtPoint:(NSPoint)p { return nil; }
@end

@implementation NSSearchFieldCell (BittenClassic)
- (NSButtonCell *)_bn_button:(SEL)key symbol:(NSString *)symbol {
    NSButtonCell *cell = kept(self, key);
    if (cell) return cell;
    cell = [[NSButtonCell alloc] initImageCell:[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil]];
    cell.bordered = NO;
    keep(self, key, cell);
    return cell;
}
/* NSNull stands for a button the program took away. */
static NSButtonCell *shown(NSButtonCell *cell) { return (id)cell == NSNull.null ? nil : cell; }
- (NSButtonCell *)searchButtonCell { return shown([self _bn_button:@selector(searchButtonCell) symbol:@"magnifyingglass"]); }
- (void)setSearchButtonCell:(NSButtonCell *)cell { keep(self, @selector(searchButtonCell), cell ?: (id)NSNull.null); }
- (void)resetSearchButtonCell { keep(self, @selector(searchButtonCell), nil); }
- (NSButtonCell *)cancelButtonCell { return shown([self _bn_button:@selector(cancelButtonCell) symbol:@"xmark.circle.fill"]); }
- (void)setCancelButtonCell:(NSButtonCell *)cell { keep(self, @selector(cancelButtonCell), cell ?: (id)NSNull.null); }
- (void)resetCancelButtonCell { keep(self, @selector(cancelButtonCell), nil); }
- (NSMenu *)searchMenuTemplate { return kept(self, @selector(searchMenuTemplate)); }
- (void)setSearchMenuTemplate:(NSMenu *)menu { keep(self, @selector(searchMenuTemplate), menu); }
- (NSRect)searchButtonRectForBounds:(NSRect)r { return NSMakeRect(NSMinX(r) + 4, NSMidY(r) - 8, 16, 16); }
- (NSRect)cancelButtonRectForBounds:(NSRect)r { return NSMakeRect(NSMaxX(r) - 20, NSMidY(r) - 8, 16, 16); }
- (NSRect)searchTextRectForBounds:(NSRect)r { return NSMakeRect(NSMinX(r) + 22, NSMinY(r), MAX(NSWidth(r) - 44, 0), NSHeight(r)); }
@end
@implementation NSSearchField (BittenClassic)
- (BOOL)centersPlaceholder { return [kept(self, @selector(centersPlaceholder)) boolValue]; }
- (void)setCentersPlaceholder:(BOOL)flag { keep(self, @selector(centersPlaceholder), @(flag)); }
- (void)setCenteredLook:(BOOL)flag { self.centersPlaceholder = flag; }
- (NSMenu *)searchMenuTemplate { return [(NSSearchFieldCell *)self.cell searchMenuTemplate]; }
- (void)setSearchMenuTemplate:(NSMenu *)menu { [(NSSearchFieldCell *)self.cell setSearchMenuTemplate:menu]; }
@end

/* ---- controls --------------------------------------------------------------------- */

@implementation NSControl (BittenClassic)
- (float)floatValue { return (float)self.doubleValue; }
- (void)setFloatValue:(float)v { self.doubleValue = v; }
/* Drops the edit in progress, if there is one. */
- (BOOL)abortEditing {
    NSText *editor = [self currentEditor];
    if (!editor) return NO;
    [self.window makeFirstResponder:nil];
    return YES;
}
@end

/* ---- text layout -------------------------------------------------------------------- */

@implementation NSLayoutManager (BittenClassic)
- (NSInteger)typesetterBehavior { return [kept(self, @selector(typesetterBehavior)) integerValue]; }
- (void)setTypesetterBehavior:(NSInteger)behavior { keep(self, @selector(typesetterBehavior), @(behavior)); }
- (BOOL)usesScreenFonts { return [kept(self, @selector(usesScreenFonts)) boolValue]; }
- (void)setUsesScreenFonts:(BOOL)flag { keep(self, @selector(usesScreenFonts), @(flag)); }
@end
@implementation NSParagraphStyle (BittenClassic)
- (float)tighteningFactorForTruncation {
    NSNumber *n = kept(self, @selector(tighteningFactorForTruncation));
    return n ? n.floatValue : 0.05f;
}
@end
@implementation NSMutableParagraphStyle (BittenClassic)
- (void)setTighteningFactorForTruncation:(float)f { keep(self, @selector(tighteningFactorForTruncation), @(f)); }
@end

/* ---- menus and panels ----------------------------------------------------------------- */

@implementation NSMenuItem (BittenClassic)
- (BOOL)allowsKeyEquivalentWhenHidden { return [kept(self, @selector(allowsKeyEquivalentWhenHidden)) boolValue]; }
- (void)setAllowsKeyEquivalentWhenHidden:(BOOL)flag { keep(self, @selector(allowsKeyEquivalentWhenHidden), @(flag)); }
@end
