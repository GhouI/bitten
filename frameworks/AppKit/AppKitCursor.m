/* NSCursor. */
#import <AppKit/AppKit.h>
#import "AppKitAssociated.h"

@implementation NSCursor {
    NSImage *_image;
    NSPoint _hotSpot;
    NSString *_name;
}
static NSCursor *current_cursor;
static NSMutableArray *cursor_stack;
static NSCursor *named(NSString *name) {
    static NSMutableDictionary *all;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ all = [NSMutableDictionary dictionary]; });
    @synchronized(all) {
        NSCursor *c = all[name];
        if (!c) {
            c = [[NSCursor alloc] initWithImage:nil hotSpot:NSZeroPoint];
            c->_name = name;
            all[name] = c;
        }
        return c;
    }
}
+ (NSCursor *)arrowCursor { return named(@"arrow"); }
+ (NSCursor *)IBeamCursor { return named(@"IBeam"); }
+ (NSCursor *)IBeamCursorForVerticalLayout { return named(@"IBeamVertical"); }
+ (NSCursor *)pointingHandCursor { return named(@"pointingHand"); }
+ (NSCursor *)closedHandCursor { return named(@"closedHand"); }
+ (NSCursor *)openHandCursor { return named(@"openHand"); }
+ (NSCursor *)resizeLeftCursor { return named(@"resizeLeft"); }
+ (NSCursor *)resizeRightCursor { return named(@"resizeRight"); }
+ (NSCursor *)resizeLeftRightCursor { return named(@"resizeLeftRight"); }
+ (NSCursor *)resizeUpCursor { return named(@"resizeUp"); }
+ (NSCursor *)resizeDownCursor { return named(@"resizeDown"); }
+ (NSCursor *)resizeUpDownCursor { return named(@"resizeUpDown"); }
+ (NSCursor *)crosshairCursor { return named(@"crosshair"); }
+ (NSCursor *)disappearingItemCursor { return named(@"disappearingItem"); }
+ (NSCursor *)operationNotAllowedCursor { return named(@"operationNotAllowed"); }
+ (NSCursor *)dragLinkCursor { return named(@"dragLink"); }
+ (NSCursor *)dragCopyCursor { return named(@"dragCopy"); }
+ (NSCursor *)contextualMenuCursor { return named(@"contextualMenu"); }
+ (NSCursor *)columnResizeCursor { return named(@"columnResize"); }
+ (NSCursor *)rowResizeCursor { return named(@"rowResize"); }
+ (NSCursor *)zoomInCursor { return named(@"zoomIn"); }
+ (NSCursor *)zoomOutCursor { return named(@"zoomOut"); }
+ (NSCursor *)columnResizeCursorInDirections:(NSCursorFrameResizeDirections)d { return named(@"columnResize"); }
+ (NSCursor *)rowResizeCursorInDirections:(NSCursorFrameResizeDirections)d { return named(@"rowResize"); }
+ (NSCursor *)frameResizeCursorFromPosition:(NSCursorFrameResizePosition)p inDirections:(NSCursorFrameResizeDirections)d {
    return named([NSString stringWithFormat:@"frameResize%lu", (unsigned long)p]);
}
/* AppKit's own window-edge cursors, which Qt asks for by name. */
+ (NSCursor *)_windowResizeEastWestCursor { return named(@"resizeLeftRight"); }
+ (NSCursor *)_windowResizeNorthSouthCursor { return named(@"resizeUpDown"); }
+ (NSCursor *)_windowResizeNorthEastSouthWestCursor {
    return [self frameResizeCursorFromPosition:NSCursorFrameResizePositionTopRight inDirections:NSCursorFrameResizeDirectionsAll];
}
+ (NSCursor *)_windowResizeNorthWestSouthEastCursor {
    return [self frameResizeCursorFromPosition:NSCursorFrameResizePositionTopLeft inDirections:NSCursorFrameResizeDirectionsAll];
}
+ (NSCursor *)currentCursor { return current_cursor ?: [self arrowCursor]; }
+ (NSCursor *)currentSystemCursor { return [self currentCursor]; }
+ (void)hide {}
+ (void)unhide {}
+ (void)setHiddenUntilMouseMoves:(BOOL)flag {}
+ (void)pop {
    if (cursor_stack.count) {
        current_cursor = cursor_stack.lastObject;
        [cursor_stack removeLastObject];
    }
}
- (instancetype)initWithImage:(NSImage *)image hotSpot:(NSPoint)hotSpot {
    self = [super init];
    _image = image;
    _hotSpot = hotSpot;
    return self;
}
- (NSImage *)image { return _image; }
- (NSPoint)hotSpot { return _hotSpot; }
- (void)set { current_cursor = self; }
- (void)push {
    if (!cursor_stack) cursor_stack = [NSMutableArray array];
    [cursor_stack addObject:[NSCursor currentCursor]];
    current_cursor = self;
}
- (void)pop { [NSCursor pop]; }
ASSOC_NUMBER(BOOL, isSetOnMouseEntered, setOnMouseEntered, NO, boolValue)
ASSOC_NUMBER(BOOL, isSetOnMouseExited, setOnMouseExited, NO, boolValue)
- (void)mouseEntered:(NSEvent *)event { if (self.isSetOnMouseEntered) [self set]; }
- (void)mouseExited:(NSEvent *)event { if (self.isSetOnMouseExited) [self set]; }
- (NSString *)description { return [NSString stringWithFormat:@"<NSCursor %@>", _name ?: @"custom"]; }
@end
