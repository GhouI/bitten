/* The coder nib objects are decoded with, for the classes' -initWithCoder:.
 * Its keys are those Interface Builder writes. */
#import <AppKit/AppKit.h>
#import "AppKitControlsPrivate.h"

@interface NSView (BittenNibCoding)
- (instancetype)initWithCoder:(NSCoder *)coder;
@end

@interface BNNibCoder : NSCoder
@property (strong) NSBundle *bundle;
@property (copy) NSString *stringsTable;
/* The view has constraints or a next key view: they name other objects,
 * so they are read once every object exists. */
- (void)deferLinksOfView:(NSView *)view;
@end

/* Inside -initWithCoder:, the set-up a view's (or cell's, menu's...)
 * designated initializer does, without calling a program's override of it:
 * an object read from a nib gets -initWithCoder: only. */
id bn_framework_init_frame(__attribute__((ns_consumed)) id obj, NSRect frame) __attribute__((ns_returns_retained));
id bn_framework_init(__attribute__((ns_consumed)) id obj) __attribute__((ns_returns_retained));

/* The keys every view has in a nib. */
void bn_nib_decode_view(NSView *view, NSCoder *coder, BOOL customView);
