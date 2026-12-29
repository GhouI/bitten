// What Java's windows stand on: the private controls and menus Swing's Mac
// look draws with, OpenGL layers, line breaking, and the older calls around
// them.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <CoreText/CoreText.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

void *JRSUIRendererCreate(void);
void JRSUIRendererRelease(void *);
void *JRSUIControlCreate(Boolean);
void JRSUIControlRelease(void *);
void JRSUIControlSetWidget(void *, int), JRSUIControlSetState(void *, int), JRSUIControlSetOrientation(void *, int);
CFStringRef JRSUIGetKey(int);
void JRSUIControlSetValueByKey(void *, CFStringRef, CFTypeRef);
void JRSUIControlDraw(void *, void *, CGContextRef, CGRect);
int JRSUIControlGetHitPart(void *, void *, CGRect, CGPoint);
CTFontRef JRSFontCreateFallbackFontForCharacters(CTFontRef, const UniChar *, CFIndex);
CGFloat JRSUIControlGetScrollBarOffsetFor(void *, CGRect, CGFloat, CGFloat, CGFloat);
enum { ButtonPush = 17, ScrollBar = 60, Active = 1, Disabled = 3, Vertical = 2, Proportion = 24, Start = 25 };
enum { HitAny = 1, HitThumb, HitTrackMin, HitTrackMax };

@interface NSMenu (JavaRuntimeSupport)
+ (NSMenu *)javaMenuWithTitle:(NSString *)title;
- (BOOL)isJavaMenu;
@end
@interface NSCursor (JavaRuntimeSupport)
+ (NSCursor *)javaBusyButClickableCursor;
+ (NSCursor *)javaResizeNECursor;
@end

@interface NSStatusItem (Older)
@property (strong) NSView *view;
@end
@interface NSPointerArray : NSObject
+ (NSPointerArray *)weakObjectsPointerArray;
+ (NSPointerArray *)strongObjectsPointerArray;
- (void)addPointer:(void *)pointer;
- (void *)pointerAtIndex:(NSUInteger)i;
@property (readonly) NSUInteger count;
@property (readonly, copy) NSArray *allObjects;
@end
@interface NSPrintOperation : NSObject
+ (NSPrintOperation *)printOperationWithView:(NSView *)view;
@property (copy) NSObject *printInfo;
- (BOOL)runOperation;
@end

@interface NSEvent (JavaRuntimeSupport)
- (BOOL)willBeHandledByComplexInputMethod;
@end
@interface NSObject (InputMethods)
+ (id)controller;
- (NSString *)currentInputMethodLocale;
- (NSArray *)availableInputMethodLocales;
@end
@interface NSPropertyListSerialization (Older)
+ (id)propertyListFromData:(NSData *)data mutabilityOption:(NSUInteger)options format:(NSUInteger *)format
          errorDescription:(NSString **)description;
@end

typedef const struct typesetter *Typesetter;
Typesetter CTTypesetterCreateWithAttributedString(CFAttributedStringRef);
CFIndex CTTypesetterSuggestLineBreak(Typesetter, CFIndex, double);
CTLineRef CTTypesetterCreateLine(Typesetter, CFRange);
CFAbsoluteTime CFRunLoopGetNextTimerFireDate(CFRunLoopRef, CFRunLoopMode);

int CGLChoosePixelFormat(const unsigned *, CGLPixelFormatObj *, int *);
void glClearColor(float, float, float, float);
void glGetIntegerv(unsigned, int *);
void glClear(unsigned);
int CGLCreateContext(CGLPixelFormatObj, CGLContextObj, CGLContextObj *);
int CGLSetCurrentContext(CGLContextObj);
CGLContextObj CGLGetCurrentContext(void);
int CGLLockContext(CGLContextObj);
int CGLUnlockContext(CGLContextObj);

enum { W = 120, H = 120 };
static unsigned pixels[W * H];
static CGContextRef cg;
static int marked(int y0, int y1) {
    int n = 0;
    for (int i = y0 * W; i < y1 * W; i++) n += pixels[i] != 0;
    return n;
}

static void controls(void) {
    void *renderer = JRSUIRendererCreate(), *c = JRSUIControlCreate(true);
    JRSUIControlSetWidget(c, ButtonPush);
    JRSUIControlSetState(c, Active);
    JRSUIControlDraw(renderer, c, cg, CGRectMake(10, 10, 80, 24));
    CHECK(marked(H - 40, H) > 300 && !marked(0, H - 40));
    CHECK(JRSUIControlGetHitPart(renderer, c, CGRectMake(0, 0, 80, 24), CGPointMake(5, 5)) == HitAny);
    CHECK(!JRSUIControlGetHitPart(renderer, c, CGRectMake(0, 0, 80, 24), CGPointMake(5, 30)));

    /* half shown, at the start: the thumb is the upper half */
    memset(pixels, 0, sizeof pixels);
    CGRect bar = CGRectMake(0, 0, 16, 100);
    JRSUIControlSetWidget(c, ScrollBar);
    JRSUIControlSetOrientation(c, Vertical);
    JRSUIControlSetValueByKey(c, JRSUIGetKey(Proportion), (__bridge CFTypeRef)@0.5);
    JRSUIControlSetValueByKey(c, JRSUIGetKey(Start), (__bridge CFTypeRef)@0);
    JRSUIControlDraw(renderer, c, cg, bar);
    CHECK(marked(0, H));
    CHECK(JRSUIControlGetHitPart(renderer, c, bar, CGPointMake(8, 20)) == HitThumb);
    CHECK(JRSUIControlGetHitPart(renderer, c, bar, CGPointMake(8, 90)) == HitTrackMax);
    JRSUIControlSetValueByKey(c, JRSUIGetKey(Start), (__bridge CFTypeRef)@1);
    CHECK(JRSUIControlGetHitPart(renderer, c, bar, CGPointMake(8, 10)) == HitTrackMin);
    CHECK(JRSUIControlGetScrollBarOffsetFor(c, bar, 10, 100, 200) > 10);
    JRSUIControlRelease(c);
    JRSUIRendererRelease(renderer);
}

static void menus(void) {
    NSMenu *menu = [NSMenu javaMenuWithTitle:@"File"];
    CHECK([menu.title isEqualToString:@"File"] && menu.isJavaMenu && ![[NSMenu alloc] initWithTitle:@"x"].isJavaMenu);
    CHECK([NSCursor javaBusyButClickableCursor] && [NSCursor javaResizeNECursor]);
    /* AWT asks this of every key pressed. */
    NSEvent *key = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:0
                                     context:nil characters:@"a" charactersIgnoringModifiers:@"a" isARepeat:NO keyCode:0];
    CHECK(key && ![key willBeHandledByComplexInputMethod] && ![key performSelector:@selector(context)]); /* JavaFX, of every click */
    id methods = [NSClassFromString(@"JRSInputMethodController") controller];
    CHECK([[methods availableInputMethodLocales] containsObject:[methods currentInputMethodLocale]]);
    NSStatusItem *item = [NSStatusBar.systemStatusBar statusItemWithLength:30];
    NSView *view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 30, 22)];
    item.view = view;
    CHECK(item.view == view);
    [NSStatusBar.systemStatusBar removeStatusItem:item];
}

static void text(void) {
    /* Java names these without asking whether they are there. */
    for (NSString *name in @[@"Lucida Grande", @"Menlo", @"Helvetica"])
        CHECK([NSFontManager.sharedFontManager.availableFontFamilies containsObject:name] && [NSFont fontWithName:name size:12]);
    NSString *words = @"one two three four";
    NSAttributedString *s = [[NSAttributedString alloc] initWithString:words attributes:@{NSFontAttributeName: [NSFont systemFontOfSize:12]}];
    Typesetter setter = CTTypesetterCreateWithAttributedString((__bridge CFAttributedStringRef)s);
    CHECK(CTTypesetterSuggestLineBreak(setter, 0, 10000) == (CFIndex)words.length);
    CTLineRef line = CTTypesetterCreateLine(setter, CFRangeMake(0, 9));
    double width = CTLineGetTypographicBounds(line, NULL, NULL, NULL);
    CHECK(width > 20 && CTTypesetterSuggestLineBreak(setter, 0, width) == 8); /* "one two " and not half of three */
    CHECK(CTTypesetterSuggestLineBreak(setter, 8, 10000) == (CFIndex)words.length - 8);
    CFRelease(line);
    CFRelease(setter);
}

/* What Java does for each character its font has no glyph for: the font that
 * has it, then the glyphs. Characters after the count are not looked at. */
static void fallback_fonts(void) {
    CTFontRef font = CTFontCreateWithName((__bridge CFStringRef)@"Helvetica", 12, NULL);
    const UniChar check[] = {0x2713, 0xffff, 0xffff}, face[] = {0xd83d, 0xde00, 0xffff}, letter[] = {'a', 0x2713}, none[] = {0xffff};
    CGGlyph glyphs[2] = {0, 0};
    CHECK(font && !CTFontGetGlyphsForCharacters(font, check, glyphs, 1) && !CTFontGetGlyphsForCharacters(font, face, glyphs, 2));
    for (int i = 0; i < 1000; i++) {
        CTFontRef other = JRSFontCreateFallbackFontForCharacters(font, check, 1);
        CHECK(other && !CFEqual(other, font) && CTFontGetSize(other) == 12);
        CHECK(CTFontGetGlyphsForCharacters(other, check, glyphs, 1) && glyphs[0]);
        CFRelease(other);
    }
    CTFontRef other = JRSFontCreateFallbackFontForCharacters(font, face, 2);
    CHECK(other && CTFontGetGlyphsForCharacters(other, face, glyphs, 2) && glyphs[0]);
    CFRelease(other);
    other = JRSFontCreateFallbackFontForCharacters(font, letter, 1);
    CHECK(other && CFEqual(other, font));
    CFRelease(other);
    other = JRSFontCreateFallbackFontForCharacters(font, none, 1);
    CHECK(other && !CTFontGetGlyphsForCharacters(other, none, glyphs, 1) && !glyphs[0]);
    CFRelease(other);
    CFRelease(font);
}

static void older_calls(void) {
    NSPointerArray *weak = [NSPointerArray weakObjectsPointerArray], *strong = [NSPointerArray strongObjectsPointerArray];
    @autoreleasepool {
        NSObject *o = [NSObject new];
        [weak addPointer:(__bridge void *)o];
        [strong addPointer:(__bridge void *)[NSObject new]];
        CHECK(weak.count == 1 && weak.allObjects.count == 1);
    }
    CHECK(weak.count == 1 && [weak pointerAtIndex:0] == NULL && weak.allObjects.count == 0);
    CHECK(strong.allObjects.count == 1);

    CFRunLoopTimerRef timer = CFRunLoopTimerCreateWithHandler(NULL, CFAbsoluteTimeGetCurrent() + 50, 0, 0, 0, ^(CFRunLoopTimerRef t) {});
    CFRunLoopAddTimer(CFRunLoopGetCurrent(), timer, kCFRunLoopDefaultMode);
    CFAbsoluteTime next = CFRunLoopGetNextTimerFireDate(CFRunLoopGetCurrent(), kCFRunLoopDefaultMode);
    CHECK(next > CFAbsoluteTimeGetCurrent() + 1 && next < CFAbsoluteTimeGetCurrent() + 51);
    CFRunLoopTimerInvalidate(timer);
    CFRelease(timer);

    __autoreleasing NSString *why = nil;
    NSData *list = [@"<plist version=\"1.0\"><dict><key>a</key><string>1</string></dict></plist>" dataUsingEncoding:NSUTF8StringEncoding], *bad = [@"{" dataUsingEncoding:NSUTF8StringEncoding];
    CHECK([[NSPropertyListSerialization propertyListFromData:list mutabilityOption:0 format:NULL errorDescription:&why][@"a"] isEqual:@"1"] && !why);
    CHECK(![NSPropertyListSerialization propertyListFromData:bad mutabilityOption:0 format:NULL errorDescription:&why] && why);

    NSPrintOperation *print = [NSPrintOperation printOperationWithView:[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)]];
    CHECK(print && print.printInfo && ![print runOperation]); /* there is no printer */
}

@interface Red : CAOpenGLLayer
@end
/* Stands in for the view that shows the layer. */
@interface Shower : NSObject <CALayerDelegate> {
  @public
    int told;
}
@end
@implementation Shower
- (void)_bn_layersChanged { told++; }
@end
static int viewport[4];
@implementation Red
- (void)drawInCGLContext:(CGLContextObj)context pixelFormat:(CGLPixelFormatObj)format forLayerTime:(CFTimeInterval)time
             displayTime:(const struct CVTimeStamp *)stamp {
    int into = 0;
    glGetIntegerv(0x8CA9 - 3, &into); /* GL_DRAW_FRAMEBUFFER_BINDING */
    CHECK(into);
    glGetIntegerv(0x0BA2, viewport);
    glClearColor(1, 0, 0, self.opaque ? 0 : 1);
    glClear(0x4000);
}
@end
static void gl_layer(void) {
    unsigned any = 0;
    CGLPixelFormatObj format = NULL;
    int screens = 0;
    if (CGLChoosePixelFormat(&any, &format, &screens) || !format) return; /* no EGL on this machine */
    Red *layer = [Red layer];
    layer.frame = CGRectMake(0, 0, 40, 30);
    [layer display];
    CGImageRef frame = (__bridge CGImageRef)layer.contents;
    CHECK(frame && CGImageGetWidth(frame) == 40 && CGImageGetHeight(frame) == 30);
    memset(pixels, 0, sizeof pixels);
    CGContextDrawImage(cg, CGRectMake(0, 0, 40, 30), frame);
    CHECK((pixels[(H - 10) * W + 10] & 0xffffff) == 0xff);
    CHECK(!viewport[0] && !viewport[1] && viewport[2] == 40 && viewport[3] == 30);
    /* VLC draws each frame by calling display itself: it must show. */
    Shower *view = [Shower new];
    layer.delegate = view;
    [layer display];
    CHECK(view->told == 1);
    layer.opaque = YES; /* what it leaves in alpha is then no matter */
    [layer display];
    memset(pixels, 0, sizeof pixels);
    CGContextDrawImage(cg, CGRectMake(0, 0, 40, 30), (__bridge CGImageRef)layer.contents);
    CHECK((pixels[(H - 10) * W + 10] & 0xffffff) == 0xff);
    layer.delegate = nil;

    /* Threads that take turns with a context under its lock. */
    CGLContextObj shared = NULL;
    CHECK(!CGLCreateContext(format, NULL, &shared));
    CGLLockContext(shared);
    CHECK(!CGLSetCurrentContext(shared));
    CGLUnlockContext(shared);
    __block int failed = -1;
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        CGLLockContext(shared);
        failed = CGLSetCurrentContext(shared);
        CGLUnlockContext(shared);
        dispatch_semaphore_signal(done);
    });
    dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
    CHECK(!failed && CGLGetCurrentContext() == shared);
    CGLLockContext(shared);
    int most = 0;
    glGetIntegerv(0x0D33, &most); /* GL_MAX_TEXTURE_SIZE, 0 with no context bound */
    CHECK(most > 0);
    CGLUnlockContext(shared);

    /* One left current on a thread that sleeps, used by another. */
    CGLContextObj left = NULL;
    CHECK(!CGLCreateContext(format, NULL, &left) && !CGLSetCurrentContext(left));
    __block int seen = 0;
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        CGLLockContext(left);
        if (!CGLSetCurrentContext(left)) glGetIntegerv(0x0D33, (int *)&seen);
        CGLUnlockContext(left);
        dispatch_async(dispatch_get_main_queue(), ^{ failed = 7; });
    });
    for (int i = 0; i < 200 && failed != 7; i++) [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    CHECK(failed == 7 && seen > 0 && CGLGetCurrentContext() == left);
    CHECK(!CGLSetCurrentContext(left));
    most = 0;
    glGetIntegerv(0x0D33, &most);
    CHECK(most > 0);
    CGLSetCurrentContext(NULL);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
        cg = CGBitmapContextCreate(pixels, W, H, 8, W * 4, rgb, kCGImageAlphaPremultipliedLast);
        controls();
        menus();
        text();
        fallback_fonts();
        older_calls();
        gl_layer();
        puts("java_runtime ok");
    }
    return 0;
}
