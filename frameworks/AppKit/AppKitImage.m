/* NSImage: images from data and files (decoded by ImageIO into CGImages),
 * from bundles by name, drawn by handlers or with lockFocus, and SF Symbols,
 * which have no glyphs here: a symbol image is a small rounded square in
 * the current text colour, at the symbol's size, so layouts keep their
 * shape. */
#import <objc/runtime.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#import "AppKitImagePrivate.h"

NSString *const NSImageNameCaution = @"NSCaution";
NSString *const NSImageNameFolder = @"NSFolder";
NSString *const NSImageNameMultipleDocuments = @"NSMultipleDocuments";
NSString *const NSImageNameQuickLookTemplate = @"NSQuickLookTemplate";
NSString *const NSImageNameShareTemplate = @"NSShareTemplate";
NSString *const NSImageNameStatusAvailable = @"NSStatusAvailable";
NSString *const NSImageNameStatusPartiallyAvailable = @"NSStatusPartiallyAvailable";
NSString *const NSImageNameStatusUnavailable = @"NSStatusUnavailable";

int bn_blend_mode_for_operation(NSCompositingOperation op);
NSImage *bn_asset_catalog_image(NSBundle *bundle, NSString *name);
BOOL bn_asset_catalog_has(NSBundle *bundle, NSString *name);
void bn_draw_symbol(CGContextRef c, const char *name, double x, double y, double w, double h, double r,
                    double g, double b, double a, int flipped);

@implementation NSImageSymbolConfiguration {
  @public
    CGFloat _pointSize;
    NSImageSymbolScale _scale;
}
- (id)copyWithZone:(NSZone *)zone { return self; }
+ (instancetype)configurationWithPointSize:(CGFloat)pointSize weight:(NSFontWeight)weight {
    NSImageSymbolConfiguration *c = [self new];
    c->_pointSize = pointSize;
    return c;
}
+ (instancetype)configurationWithPointSize:(CGFloat)pointSize weight:(NSFontWeight)weight scale:(NSImageSymbolScale)scale {
    NSImageSymbolConfiguration *c = [self configurationWithPointSize:pointSize weight:weight];
    c->_scale = scale;
    return c;
}
+ (instancetype)configurationWithScale:(NSImageSymbolScale)scale {
    NSImageSymbolConfiguration *c = [self new];
    c->_scale = scale;
    return c;
}
+ (instancetype)configurationWithTextStyle:(NSString *)style { return [self new]; }
+ (instancetype)configurationWithHierarchicalColor:(NSColor *)color { return [self new]; }
+ (instancetype)configurationWithPaletteColors:(NSArray<NSColor *> *)colors { return [self new]; }
+ (instancetype)configurationPreferringMonochrome { return [self new]; }
+ (instancetype)configurationPreferringHierarchical { return [self new]; }
+ (instancetype)configurationWithTextStyle:(NSString *)style scale:(NSImageSymbolScale)scale {
    NSImageSymbolConfiguration *c = [self new];
    c->_scale = scale;
    return c;
}
+ (instancetype)configurationPreferringMulticolor { return [self new]; }
- (instancetype)configurationByApplyingConfiguration:(NSImageSymbolConfiguration *)other {
    NSImageSymbolConfiguration *c = [NSImageSymbolConfiguration new];
    c->_pointSize = other->_pointSize ?: _pointSize;
    c->_scale = other->_scale ?: _scale;
    return c;
}
@end

static NSMutableDictionary<NSString *, NSImage *> *named_images;

NSImage *bn_program_icon(void); /* AppKitFileIcons.m */
@implementation NSImage {
    NSSize _size;
    BOOL _template;
    NSString *_description, *_name, *_symbol;
    NSMutableArray<NSImageRep *> *_reps;
    BOOL (^_handler)(NSRect);
    BOOL _handlerFlipped;
    NSImageSymbolConfiguration *_symbolConfiguration;
    CGContextRef _focus;
    NSGraphicsContext *_savedContext;
    NSRect _alignmentRect;
    BOOL _hasAlignmentRect;
    NSEdgeInsets _capInsets;
    NSInteger _resizingMode;
    NSColor *_backgroundColor;
}
- (NSRect)alignmentRect { return _hasAlignmentRect ? _alignmentRect : NSMakeRect(0, 0, _size.width, _size.height); }
- (void)setAlignmentRect:(NSRect)r {
    _alignmentRect = r;
    _hasAlignmentRect = YES;
}
- (NSEdgeInsets)capInsets { return _capInsets; }
- (void)setCapInsets:(NSEdgeInsets)i { _capInsets = i; }
- (NSInteger)resizingMode { return _resizingMode; }
- (void)setResizingMode:(NSInteger)m { _resizingMode = m; }
- (BOOL)matchesOnlyOnBestFittingAxis { return NO; }
- (void)setMatchesOnlyOnBestFittingAxis:(BOOL)b {}
- (NSUInteger)cacheMode { return 0; }
- (void)setCacheMode:(NSUInteger)m {}
- (NSColor *)backgroundColor { return _backgroundColor ?: [NSColor clearColor]; }
- (void)setBackgroundColor:(NSColor *)c { _backgroundColor = [c copy]; }
- (BOOL)usesEPSOnResolutionMismatch { return NO; }
- (void)setUsesEPSOnResolutionMismatch:(BOOL)b {}
- (BOOL)prefersColorMatch { return YES; }
- (void)setPrefersColorMatch:(BOOL)b {}
- (BOOL)matchesOnMultipleResolution { return YES; }
- (void)setMatchesOnMultipleResolution:(BOOL)b {}
- (BOOL)isFlipped { return NO; }
- (void)setFlipped:(BOOL)f {}
- (void)recache {}
/* The representation to show so many pixels wide: the smallest that has
 * them, or else the largest. */
- (NSImageRep *)_bn_representationForPixels:(CGFloat)wide {
    NSImageRep *best = _reps.firstObject;
    for (NSImageRep *rep in _reps) {
        NSInteger has = best.pixelsWide, offers = rep.pixelsWide;
        if (has < wide ? offers > has : offers >= wide && offers < has) best = rep;
    }
    return best;
}
- (NSImageRep *)bestRepresentationForRect:(NSRect)rect context:(NSGraphicsContext *)c hints:(NSDictionary *)h {
    CGRect pixels = c.CGContext ? CGContextConvertRectToDeviceSpace(c.CGContext, rect) : rect;
    return [self _bn_representationForPixels:pixels.size.width];
}
- (NSImage *)imageWithLocale:(id)locale { return self; }
- (instancetype)init { return [self initWithSize:NSZeroSize]; }
- (instancetype)initWithSize:(NSSize)size {
    if ((self = [super init])) {
        _size = size;
        _reps = [NSMutableArray array];
    }
    return self;
}
- (void)dealloc {
    if (_focus) CGContextRelease(_focus);
}
- (id)copyWithZone:(NSZone *)zone {
    NSImage *c = [[NSImage alloc] initWithSize:_size];
    c->_template = _template;
    c->_description = _description;
    c->_symbol = _symbol;
    c->_reps = [_reps mutableCopy];
    c->_handler = _handler;
    c->_handlerFlipped = _handlerFlipped;
    c->_symbolConfiguration = _symbolConfiguration;
    return c;
}
- (instancetype)initWithCGImage:(CGImageRef)cgImage size:(NSSize)size {
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:cgImage];
    if (size.width == 0 && size.height == 0) size = rep.size;
    if ((self = [self initWithSize:size])) [self addRepresentation:rep];
    return self;
}

- (instancetype)initWithData:(NSData *)data {
    if (data.length >= 8 && memcmp(data.bytes, "icns", 4) == 0) return bn_icns_image(self, data);
    if (data.length >= 5 && memcmp(data.bytes, "%PDF-", 5) == 0) return bn_pdf_image(self, data);
    NSArray<NSImageRep *> *reps = [NSBitmapImageRep imageRepsWithData:data];
    if (!reps.count) return nil;
    if ((self = [self initWithSize:reps[0].size])) [self addRepresentations:reps];
    return self;
}
- (instancetype)initWithContentsOfFile:(NSString *)file { return [self initWithData:[NSData dataWithContentsOfFile:file]]; }
- (instancetype)initWithContentsOfURL:(NSURL *)url { return [self initWithData:(url.isFileURL ? [NSData dataWithContentsOfFile:url.path] : nil)]; }
- (instancetype)initByReferencingFile:(NSString *)file { return [self initWithContentsOfFile:file]; }
- (instancetype)initByReferencingURL:(NSURL *)url { return [self initWithContentsOfURL:url]; }

/* Whether a bundle's Assets.car names an asset: O(1) lookup in the parsed
 * catalog's FACETKEYS table. */
static BOOL asset_catalog_has(NSBundle *bundle, NSString *name) {
    return bn_asset_catalog_has(bundle, name);
}

/* The marks and arrows of menus, by the names AppKit keeps them under, and
 * the background of a chosen item. */
static NSImage *menu_image(NSString *name) {
    static NSDictionary<NSString *, NSArray *> *shapes; /* points of a 9 point square, to fill or, if open, to stroke */
    if (!shapes)
        shapes = @{
            @"NSMenuSubmenu" : @[ @2, @1, @2, @8, @8, @4.5 ],
            @"NSMenuSubmenuLeft" : @[ @7, @1, @7, @8, @1, @4.5 ],
            @"NSMenuScrollDown" : @[ @1, @7, @8, @7, @4.5, @1.5 ],
            @"NSMenuScrollUp" : @[ @1, @2, @8, @2, @4.5, @7.5 ],
            @"NSMenuMixedState" : @[ @1, @4, @8, @4, @8, @5.5, @1, @5.5 ],
            @"NSMenuCheckmark" : @[ @1, @4, @3.5, @1, @8, @8, @3.5, @3 ],
            @"NSMenuItemSelection" : @[ @0, @0, @9, @0, @9, @9, @0, @9 ],
        };
    NSArray<NSNumber *> *points = shapes[name];
    if (!points) return nil;
    BOOL selection = [name isEqualToString:@"NSMenuItemSelection"];
    NSImage *image = [NSImage imageWithSize:NSMakeSize(9, 9) flipped:NO drawingHandler:^BOOL(NSRect r) {
        NSBezierPath *path = [NSBezierPath bezierPath];
        for (NSUInteger i = 0; i < points.count; i += 2) {
            NSPoint p = NSMakePoint(r.origin.x + points[i].doubleValue * r.size.width / 9, r.origin.y + points[i + 1].doubleValue * r.size.height / 9);
            if (i) [path lineToPoint:p];
            else [path moveToPoint:p];
        }
        [path closePath];
        [selection ? NSColor.selectedContentBackgroundColor : NSColor.blackColor setFill];
        [path fill];
        return YES;
    }];
    image.template = !selection;
    return image;
}

/* Names looked up and not found: asked again, they cost nothing (until
 * an image takes the name). */
static NSMutableSet<NSString *> *missing_images;
+ (NSImage *)imageNamed:(NSImageName)name {
    if (!name) return nil;
    NSImage *cached = named_images[name];
    if (cached) return cached;
    if ([name isEqualToString:NSImageNameApplicationIcon]) return NSApp ? NSApp.applicationIconImage : bn_program_icon();
    if ([missing_images containsObject:name]) return nil;
    NSBundle *b = [NSBundle mainBundle];
    NSString *path = nil;
    for (NSString *ext in @[ @"png", @"tiff", @"tif", @"jpg", @"icns", @"pdf" ]) {
        path = [b pathForResource:name ofType:ext];
        if (path) break;
    }
    if (!path && name.pathExtension.length) path = [b pathForResource:name ofType:nil];
    NSImage *img = path ? [[NSImage alloc] initWithContentsOfFile:path] : nil;
    if (!img) img = bn_asset_catalog_image(b, name);
    if ([name.stringByDeletingPathExtension hasSuffix:@"Template"]) img.template = YES;
    if (!img && asset_catalog_has(b, name)) {
        /* Named in the catalog but not decodable here (a vector rendition):
         * an empty image of the usual icon size stands in (callers may rely
         * on the image existing, as it does on macOS). */
        img = [[NSImage alloc] initWithSize:NSMakeSize(16, 16)];
    }
    if (!img) img = menu_image(name);
    if (!img) {
        static NSDictionary<NSString *, NSString *> *nsTemplateToSymbol;
        if (!nsTemplateToSymbol) {
            nsTemplateToSymbol = @{
                @"NSShareTemplate" : @"square.and.arrow.up",
                @"NSQuickLookTemplate" : @"eye",
                @"NSActionTemplate" : @"gearshape",
                @"NSAddTemplate" : @"plus",
                @"NSRemoveTemplate" : @"minus",
                @"NSRefreshTemplate" : @"arrow.clockwise",
                @"NSRefreshFreestandingTemplate" : @"arrow.clockwise",
                @"NSStopProgressTemplate" : @"xmark",
                @"NSStopProgressFreestandingTemplate" : @"xmark.circle",
                @"NSInfo" : @"info.circle",
                @"NSFolder" : @"folder",
                @"NSTrashEmpty" : @"trash",
                @"NSTrashFull" : @"trash.fill",
                @"NSPreferencesGeneral" : @"gearshape",
                @"NSAdvanced" : @"slider.horizontal.3",
                @"NSUserAccounts" : @"person.2",
                @"NSUserGroup" : @"person.2",
                @"NSNetwork" : @"globe",
                @"NSGoBackTemplate" : @"chevron.left",
                @"NSGoForwardTemplate" : @"chevron.right",
                @"NSGoLeftTemplate" : @"chevron.left",
                @"NSGoRightTemplate" : @"chevron.right",
                @"NSRevealFreestandingTemplate" : @"magnifyingglass",
                @"NSFollowLinkFreestandingTemplate" : @"arrow.right.circle",
                @"NSInvalidDataFreestandingTemplate" : @"exclamationmark.circle",
                @"NSLockLockedTemplate" : @"lock.fill",
                @"NSSecurity" : @"lock.fill",
                @"NSLockUnlockedTemplate" : @"lock.open",
                @"NSTouchBarAddDetailTemplate" : @"plus.circle",
                @"NSTouchBarAddTemplate" : @"plus",
                @"NSTouchBarAlarmTemplate" : @"clock",
                @"NSTouchBarAudioInputMuteTemplate" : @"speaker.slash",
                @"NSTouchBarAudioInputTemplate" : @"speaker",
                @"NSTouchBarAudioOutputMuteTemplate" : @"speaker.slash",
                @"NSTouchBarAudioOutputVolumeHighTemplate" : @"speaker.wave.3",
                @"NSTouchBarAudioOutputVolumeLowTemplate" : @"speaker.wave.1",
                @"NSTouchBarAudioOutputVolumeMediumTemplate" : @"speaker.wave.2",
                @"NSTouchBarAudioOutputVolumeOffTemplate" : @"speaker.slash",
                @"NSTouchBarBookmarksTemplate" : @"star",
                @"NSTouchBarColorPickerFill" : @"square.fill",
                @"NSTouchBarCommunicationAudioTemplate" : @"speaker",
                @"NSTouchBarComposeTemplate" : @"square.and.pencil",
                @"NSTouchBarDeleteTemplate" : @"trash",
                @"NSTouchBarDownloadTemplate" : @"arrow.down.circle",
                @"NSTouchBarEnterFullScreenTemplate" : @"arrow.up.left.and.arrow.down.right",
                @"NSTouchBarExitFullScreenTemplate" : @"arrow.down.right.and.arrow.up.left",
                @"NSTouchBarFastForwardTemplate" : @"forward.fill",
                @"NSTouchBarFolderCopyToTemplate" : @"folder",
                @"NSTouchBarFolderMoveToTemplate" : @"folder",
                @"NSTouchBarFolderTemplate" : @"folder",
                @"NSTouchBarGetInfoTemplate" : @"info.circle",
                @"NSTouchBarGoBackTemplate" : @"chevron.left",
                @"NSTouchBarGoDownTemplate" : @"chevron.down",
                @"NSTouchBarGoForwardTemplate" : @"chevron.right",
                @"NSTouchBarGoUpTemplate" : @"chevron.up",
                @"NSTouchBarHistoryTemplate" : @"clock",
                @"NSTouchBarIconViewTemplate" : @"square.grid.2x2",
                @"NSTouchBarListViewTemplate" : @"list.bullet",
                @"NSTouchBarNewFolderTemplate" : @"folder",
                @"NSTouchBarOpenInBrowserTemplate" : @"arrow.up.right",
                @"NSTouchBarPauseTemplate" : @"pause.fill",
                @"NSTouchBarPlayheadTemplate" : @"play.fill",
                @"NSTouchBarPlayPauseTemplate" : @"play.fill",
                @"NSTouchBarPlayTemplate" : @"play.fill",
                @"NSTouchBarQuickLookTemplate" : @"eye",
                @"NSTouchBarRecordStartTemplate" : @"circle.fill",
                @"NSTouchBarRecordStopTemplate" : @"stop.fill",
                @"NSTouchBarRefreshTemplate" : @"arrow.clockwise",
                @"NSTouchBarRewindTemplate" : @"backward.fill",
                @"NSTouchBarRotateLeftTemplate" : @"arrow.counterclockwise",
                @"NSTouchBarRotateRightTemplate" : @"arrow.clockwise",
                @"NSTouchBarSearchTemplate" : @"magnifyingglass",
                @"NSTouchBarShareTemplate" : @"square.and.arrow.up",
                @"NSTouchBarSidebarTemplate" : @"sidebar.left",
                @"NSTouchBarSkipAheadTemplate" : @"forward.end.fill",
                @"NSTouchBarSkipBackTemplate" : @"backward.end.fill",
                @"NSTouchBarSkipToEndTemplate" : @"forward.end.fill",
                @"NSTouchBarSkipToStartTemplate" : @"backward.end.fill",
                @"NSTouchBarSlideshowTemplate" : @"play.rectangle",
                @"NSTouchBarTagIconTemplate" : @"tag",
                @"NSTouchBarTextBoldTemplate" : @"bold",
                @"NSTouchBarTextBoxTemplate" : @"textformat",
                @"NSTouchBarTextCenterAlignTemplate" : @"text.aligncenter",
                @"NSTouchBarTextItalicTemplate" : @"italic",
                @"NSTouchBarTextJustifiedAlignTemplate" : @"text.justify",
                @"NSTouchBarTextLeftAlignTemplate" : @"text.alignleft",
                @"NSTouchBarTextListTemplate" : @"list.bullet",
                @"NSTouchBarTextRightAlignTemplate" : @"text.alignright",
                @"NSTouchBarTextStrikethroughTemplate" : @"strikethrough",
                @"NSTouchBarTextUnderlineTemplate" : @"underline",
                @"NSTouchBarUserAddTemplate" : @"person.badge.plus",
                @"NSTouchBarUserGroupTemplate" : @"person.2",
                @"NSTouchBarUserTemplate" : @"person",
                @"NSTouchBarVolumeDownTemplate" : @"speaker.wave.1",
                @"NSTouchBarVolumeUpTemplate" : @"speaker.wave.3",
            };
        }
        NSString *sym = nsTemplateToSymbol[name];
        if (sym) img = [NSImage imageWithSystemSymbolName:sym accessibilityDescription:name];
    }
    if (!img) {
        if (!missing_images) missing_images = [NSMutableSet set];
        [missing_images addObject:[name copy]];
        return nil;
    }
    img->_name = [name copy];
    if (!named_images) named_images = [NSMutableDictionary dictionary];
    named_images[name] = img;
    return img;
}
/* System symbols are named in lowercase letters, digits and dots; a program
 * that asks for its own picture this way first is told there is none. */
static BOOL is_symbol_name(NSString *name) {
    static NSCharacterSet *others;
    if (!others) others = [NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyz0123456789."].invertedSet;
    return name.length && [name rangeOfCharacterFromSet:others].location == NSNotFound;
}
+ (instancetype)imageWithSystemSymbolName:(NSString *)name accessibilityDescription:(NSString *)description {
    if (!is_symbol_name(name)) return nil;
    NSImage *img = [[self alloc] initWithSize:NSMakeSize(16, 16)];
    img->_symbol = [name copy];
    img->_description = [description copy];
    img->_template = YES;
    return img;
}
+ (instancetype)imageWithSystemSymbolName:(NSString *)name variableValue:(double)value
                 accessibilityDescription:(NSString *)description {
    return [self imageWithSystemSymbolName:name accessibilityDescription:description];
}
/* A symbol of the program's own, from its asset catalog. */
+ (instancetype)imageWithSymbolName:(NSString *)name variableValue:(double)value { return [self imageNamed:name]; }
+ (instancetype)imageWithSize:(NSSize)size flipped:(BOOL)flipped drawingHandler:(BOOL (^)(NSRect))handler {
    NSImage *img = [[self alloc] initWithSize:size];
    img->_handler = [handler copy];
    img->_handlerFlipped = flipped;
    return img;
}
- (NSSize)size { return _size; }
- (void)setSize:(NSSize)s { _size = s; }
- (BOOL)isTemplate { return _template; }
- (void)setTemplate:(BOOL)t { _template = t; }
- (NSString *)accessibilityDescription { return _description; }
- (void)setAccessibilityDescription:(NSString *)d { _description = [d copy]; }
- (NSArray<NSImageRep *> *)representations { return [_reps copy]; }
- (BOOL)isValid { return _reps.count || _handler || _symbol || (_size.width > 0 && _size.height > 0); }
- (NSImageName)name { return _name; }
- (BOOL)setName:(NSImageName)n {
    if (n) [missing_images removeObject:n];
    if (_name) [named_images removeObjectForKey:_name];
    _name = [n copy];
    if (n) {
        if (!named_images) named_images = [NSMutableDictionary dictionary];
        named_images[n] = self;
    }
    return YES;
}
- (void)addRepresentation:(NSImageRep *)rep {
    if (!rep) return;
    [_reps addObject:rep];
    /* an image made without a size has its first representation's */
    if (_size.width <= 0 || _size.height <= 0) _size = rep.size;
}
- (void)addRepresentations:(NSArray<NSImageRep *> *)reps {
    for (NSImageRep *rep in reps) [self addRepresentation:rep];
}
- (void)removeRepresentation:(NSImageRep *)rep { [_reps removeObjectIdenticalTo:rep]; }
- (NSImageSymbolConfiguration *)symbolConfiguration { return _symbolConfiguration ?: [NSImageSymbolConfiguration new]; }
- (NSImage *)imageWithSymbolConfiguration:(NSImageSymbolConfiguration *)configuration {
    NSImage *c = [self copy];
    c->_symbolConfiguration = configuration;
    if (configuration && configuration->_pointSize > 0)
        c->_size = NSMakeSize(configuration->_pointSize, configuration->_pointSize);
    return c;
}

/* A bitmap of the image, rendering a drawing handler or symbol if needed. */
- (CGImageRef)CGImageForProposedRect:(NSRect *)proposed context:(NSGraphicsContext *)context hints:(NSDictionary *)hints {
    NSRect whole = {NSZeroPoint, _size};
    NSImageRep *best = [self bestRepresentationForRect:proposed ? *proposed : whole context:context hints:hints];
    CGImageRef made = [best CGImageForProposedRect:proposed context:context hints:hints];
    if (made) return made;
    size_t w = (size_t)(_size.width > 0 ? _size.width : 1), h = (size_t)(_size.height > 0 ? _size.height : 1);
    if (getenv("BITTEN_IMAGE_DEBUG"))
        fprintf(stderr, "bitten: image %p (%s) rendered %zux%zu, %lu reps\n", (__bridge void *)self,
                self.name.UTF8String ?: "-", w, h, (unsigned long)_reps.count);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(NULL, w, h, 8, 0, space, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(space);
    if (!c) return NULL;
    NSGraphicsContext *saved = [NSGraphicsContext currentContext];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:NO]];
    [self _bn_drawImageContentsInRect:NSMakeRect(0, 0, w, h)];
    [NSGraphicsContext setCurrentContext:saved];
    CGImageRef img = CGBitmapContextCreateImage(c);
    CGContextRelease(c);
    if (!img) return NULL;
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:img];
    CGImageRelease(img);
    [_reps addObject:rep];
    if (getenv("BITTEN_IMAGE_DEBUG"))
        fprintf(stderr, "bitten: image %p's CGImage %p\n", (__bridge void *)self, (void *)rep.CGImage);
    return rep.CGImage;
}
- (NSData *)TIFFRepresentation {
    [self CGImageForProposedRect:NULL context:nil hints:nil]; /* draws one when it has none */
    return [NSBitmapImageRep TIFFRepresentationOfImageRepsInArray:_reps];
}

- (void)drawInRect:(NSRect)rect {
    [self _bn_drawImageContentsInRect:rect];
}
/* Base rendering shared by all NSImage drawing entry points so subclasses can
 * override any public draw selector and call another on super without
 * triggering infinite recursion. */
- (void)_bn_drawImageContentsInRect:(NSRect)rect {
    NSGraphicsContext *gc = [NSGraphicsContext currentContext];
    CGContextRef c = gc.CGContext;
    if (!c) return;
    if (_reps.count) {
        CGImageRef img = [[self bestRepresentationForRect:rect context:gc hints:nil] CGImageForProposedRect:NULL context:nil hints:nil];
        if (img) {
            if (gc.isFlipped) {
                CGContextSaveGState(c);
                CGContextTranslateCTM(c, 0, NSMinY(rect) + NSMaxY(rect));
                CGContextScaleCTM(c, 1, -1);
                CGContextDrawImage(c, rect, img);
                CGContextRestoreGState(c);
            } else {
                CGContextDrawImage(c, rect, img);
            }
        }
        return;
    }
    if (_handler) {
        /* The handler draws into the image's own buffer, as on macOS: in a
         * transparency layer clipped to the image, so its compositing (a
         * tint filled source-atop over what it drew) sees only its own
         * drawing, not what is behind the image. */
        CGContextSaveGState(c);
        CGContextClipToRect(c, rect);
        CGContextBeginTransparencyLayerWithRect(c, rect, NULL);
        CGContextTranslateCTM(c, rect.origin.x, rect.origin.y);
        if (_size.width > 0 && _size.height > 0)
            CGContextScaleCTM(c, rect.size.width / _size.width, rect.size.height / _size.height);
        /* The handler draws in the image's own orientation (as on macOS,
         * where it draws into the image's buffer) and its context says so. */
        NSGraphicsContext *outer = [NSGraphicsContext currentContext];
        if (outer.isFlipped != _handlerFlipped) {
            CGContextTranslateCTM(c, 0, _size.height);
            CGContextScaleCTM(c, 1, -1);
        }
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:_handlerFlipped]];
        CGContextSaveGState(c);
        _handler(NSMakeRect(0, 0, _size.width, _size.height));
        CGContextRestoreGState(c);
        [NSGraphicsContext setCurrentContext:outer];
        CGContextEndTransparencyLayer(c);
        CGContextRestoreGState(c);
        return;
    }
    if (_symbol) {
        /* Templates draw black (views tint them); see AppKitSymbols.m. */
        BOOL flipped = [NSGraphicsContext currentContext].isFlipped;
        bn_draw_symbol(c, _symbol.UTF8String, rect.origin.x, rect.origin.y, rect.size.width, rect.size.height, 0, 0, 0,
                       0.85, flipped);
    }
}
/* A template image drawn as AppKit's views draw one: its shape (alpha)
 * filled with `color` (the view's tint, or the label colour of the current
 * appearance). Other images draw as they are. */
- (void)_bn_drawTemplateInRect:(NSRect)rect color:(NSColor *)color {
    CGContextRef c = [NSGraphicsContext currentContext].CGContext;
    if (!c || !_template) {
        [self drawInRect:rect];
        return;
    }
    CGContextSaveGState(c);
    /* a layer the size of the image, not of the whole context */
    CGContextClipToRect(c, rect);
    CGContextBeginTransparencyLayerWithRect(c, rect, NULL);
    [self drawInRect:rect];
    /* The colour where the image has coverage, at the colour's own opacity
     * (source-in: a translucent tint, like a disabled control's, lightens
     * the image instead of leaving its own colour showing). */
    CGContextSetBlendMode(c, kCGBlendModeSourceIn);
    CGContextSetFillColorWithColor(c, (color ?: NSColor.labelColor).CGColor);
    CGContextFillRect(c, rect);
    CGContextEndTransparencyLayer(c);
    CGContextRestoreGState(c);
}
/* Takes no notice of a flipped context, as on macOS: programs turn the
 * context over themselves, or see the image upside down. */
- (void)drawInRect:(NSRect)dst fromRect:(NSRect)src operation:(NSCompositingOperation)op fraction:(CGFloat)alpha {
    [self _bn_drawInRect:dst fromRect:src operation:op fraction:alpha upright:NO];
}
- (void)_bn_drawInRect:(NSRect)dst fromRect:(NSRect)src operation:(NSCompositingOperation)op fraction:(CGFloat)alpha {
    NSGraphicsContext *gc = [NSGraphicsContext currentContext];
    CGContextRef c = gc.CGContext;
    if (c) {
        CGContextSaveGState(c);
        CGContextSetAlpha(c, alpha);
        CGContextSetBlendMode(c, (CGBlendMode)bn_blend_mode_for_operation(op));
    }
    if (c && !NSIsEmptyRect(src) && _size.width > 0 && _size.height > 0 &&
        !(src.origin.x == 0 && src.origin.y == 0 && src.size.width == _size.width && src.size.height == _size.height)) {
        CGImageRef full = [self CGImageForProposedRect:NULL context:gc hints:nil];
        if (full) {
            CGFloat pw = (CGFloat)CGImageGetWidth(full), ph = (CGFloat)CGImageGetHeight(full);
            CGFloat sx = pw / _size.width, sy = ph / _size.height;
            CGRect crop = CGRectMake(src.origin.x * sx, ph - (src.origin.y + src.size.height) * sy,
                                     src.size.width * sx, src.size.height * sy);
            CGImageRef sub = CGImageCreateWithImageInRect(full, crop);
            if (sub) {
                if (gc.isFlipped) {
                    CGContextTranslateCTM(c, 0, NSMinY(dst) + NSMaxY(dst));
                    CGContextScaleCTM(c, 1, -1);
                }
                CGContextDrawImage(c, dst, sub);
                CGImageRelease(sub);
                CGContextRestoreGState(c);
                return;
            }
        }
    }
    [self _bn_drawImageContentsInRect:dst];
    if (c) CGContextRestoreGState(c);
}
- (void)drawAtPoint:(NSPoint)p fromRect:(NSRect)src operation:(NSCompositingOperation)op fraction:(CGFloat)alpha {
    NSSize sz = NSIsEmptyRect(src) ? _size : src.size;
    [self drawInRect:NSMakeRect(p.x, p.y, sz.width, sz.height) fromRect:src operation:op fraction:alpha];
}

/* lockFocus: drawing goes into a bitmap that becomes the image. */
- (void)lockFocus {
    size_t w = (size_t)MAX(1, _size.width), h = (size_t)MAX(1, _size.height);
    if (_focus) CGContextRelease(_focus);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    _focus = CGBitmapContextCreate(NULL, w, h, 8, 0, space, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
    CGColorSpaceRelease(space);
    _savedContext = [NSGraphicsContext currentContext];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:_focus flipped:NO]];
    if (_reps.count) [self _bn_drawImageContentsInRect:NSMakeRect(0, 0, w, h)];
}
- (void)unlockFocus {
    [NSGraphicsContext setCurrentContext:_savedContext];
    _savedContext = nil;
    if (!_focus) return;
    CGImageRef img = CGBitmapContextCreateImage(_focus);
    CGContextRelease(_focus);
    _focus = NULL;
    [_reps removeAllObjects];
    if (img) {
        [_reps addObject:[[NSBitmapImageRep alloc] initWithCGImage:img]];
        CGImageRelease(img);
    }
}
- (NSImageRep *)bestRepresentationForDevice:(NSDictionary *)device { return [self _bn_representationForPixels:_size.width]; }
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
static NSString *image_type(NSPasteboard *board) {
    return [board availableTypeFromArray:@[NSPasteboardTypePNG, @"public.jpeg", NSPasteboardTypeTIFF]];
}
+ (BOOL)canInitWithPasteboard:(NSPasteboard *)board { return image_type(board) != nil; }
- (instancetype)initWithPasteboard:(NSPasteboard *)board {
    NSString *type = image_type(board);
    return [self initWithData:type ? [board dataForType:type] : nil];
}
+ (NSArray<NSPasteboardType> *)readableTypesForPasteboard:(NSPasteboard *)board { return @[NSPasteboardTypePNG, @"public.jpeg", NSPasteboardTypeTIFF]; }
- (instancetype)initWithPasteboardPropertyList:(id)list ofType:(NSPasteboardType)type {
    return [self initWithData:[list isKindOfClass:NSData.class] ? list : nil];
}
- (NSArray<NSPasteboardType> *)writableTypesForPasteboard:(NSPasteboard *)board { return @[NSPasteboardTypeTIFF]; }
- (id)pasteboardPropertyListForType:(NSPasteboardType)type { return self.TIFFRepresentation; }
- (void)drawInRect:(NSRect)dst fromRect:(NSRect)src operation:(NSCompositingOperation)op fraction:(CGFloat)alpha
    respectFlipped:(BOOL)respect hints:(NSDictionary *)hints {
    [self _bn_drawInRect:dst fromRect:src operation:op fraction:alpha upright:respect];
}
- (void)_bn_drawInRect:(NSRect)dst fromRect:(NSRect)src operation:(NSCompositingOperation)op fraction:(CGFloat)alpha
               upright:(BOOL)upright {
    NSGraphicsContext *g = [NSGraphicsContext currentContext];
    CGContextRef c = g.CGContext;
    if (!g.isFlipped || !c) {
        [self _bn_drawInRect:dst fromRect:src operation:op fraction:alpha];
        return;
    }
    CGContextSaveGState(c);
    if (upright) { /* turned over about its own rect */
        CGContextTranslateCTM(c, 0, NSMinY(dst) + NSMaxY(dst));
        CGContextScaleCTM(c, 1, -1);
    }
    /* What draws by the context's flippedness (bitmaps, symbols, drawing
     * handlers) draws as if y ran up: upside down here unless turned over. */
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithCGContext:c flipped:NO]];
    [self _bn_drawInRect:dst fromRect:src operation:op fraction:alpha];
    [NSGraphicsContext setCurrentContext:g];
    CGContextRestoreGState(c);
}
- (id)layerContentsForContentsScale:(CGFloat)scale {
    NSRect r = NSMakeRect(0, 0, self.size.width, self.size.height);
    return (__bridge id)[self CGImageForProposedRect:&r context:nil hints:nil];
}
- (CGFloat)recommendedLayerContentsScale:(CGFloat)preferred { return preferred > 0 ? preferred : 1; }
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

@interface NSImage (BittenDrawInternal)
- (void)_bn_drawInRect:(NSRect)dst fromRect:(NSRect)src operation:(NSCompositingOperation)op fraction:(CGFloat)alpha;
@end

@implementation NSBundle (BittenImage)
- (NSImage *)imageForResource:(NSImageName)name {
    NSString *path = [self pathForImageResource:name];
    if (path) return [[NSImage alloc] initWithContentsOfFile:path];
    /* then this bundle's asset catalog (framework and package bundles have
     * their own); only the main bundle's lookups go through imageNamed: */
    NSImage *image = bn_asset_catalog_image(self, name);
    return image ?: (self == [NSBundle mainBundle] ? [NSImage imageNamed:name] : nil);
}
- (NSString *)pathForImageResource:(NSImageName)name {
    if (name.pathExtension.length) return [self pathForResource:name ofType:nil];
    for (NSString *ext in @[ @"png", @"pdf", @"jpg", @"jpeg", @"tiff", @"tif", @"icns", @"svg" ]) {
        NSString *p = [self pathForResource:name ofType:ext];
        if (p) return p;
    }
    return nil;
}
@end
