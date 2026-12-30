/* What NSScroller, NSScrollView and the views inside one share. */
#import <AppKit/AppKit.h>

/* AppKitScroller.m: overlay scrollers show while something scrolls, and then
 * fade. A scroller on its own is always there. */
@interface NSScroller (BittenOverlay)
/* Puts the scroller in the care of a view that scrolls; the partner is the
 * scroller across, which stays as long as this one does. */
- (void)_bn_fadeWith:(NSScroller *)partner;
- (void)_bn_reveal;
@end

/* AppKitScroll.m */
@interface NSScrollView (BittenScrollers)
- (void)_bn_takeStyle:(NSScrollerStyle)style;
/* The user took hold of a scroller's knob, or let it go. */
- (void)_bn_knobHeld:(BOOL)held;
@end
@interface NSClipView (BittenScrollers)
/* The document is being measured: its frame is not its size yet. */
- (void)_bn_measureDocument:(BOOL)measuring;
@end
@interface NSView (BittenDocument)
- (void)_bn_subviewFrameChanged:(NSView *)view;
/* What the view needs of a clip view's room, in each direction; 0 where it
 * takes the room there is. */
- (NSSize)_bn_neededSize;
@end
