/* NSComboBox and its cell: a text field with a list to choose from. */
#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <math.h>
#import "AppKitControlsPrivate.h"

NSNotificationName const NSComboBoxSelectionDidChangeNotification = @"NSComboBoxSelectionDidChangeNotification";

NSNotificationName const NSComboBoxSelectionIsChangingNotification = @"NSComboBoxSelectionIsChangingNotification";

NSNotificationName const NSComboBoxWillPopUpNotification = @"NSComboBoxWillPopUpNotification";

NSNotificationName const NSComboBoxWillDismissNotification = @"NSComboBoxWillDismissNotification";

@interface NSComboBoxCell : NSTextFieldCell
@end

@interface NSComboBox : NSTextField
@property BOOL usesDataSource, completes, hasVerticalScroller, buttonBordered;
@property (nullable, weak) id dataSource;
@property NSInteger numberOfVisibleItems;
@property CGFloat itemHeight;
@property NSSize intercellSpacing;
@property (readonly) NSInteger indexOfSelectedItem, numberOfItems;
@property (nullable, readonly) id objectValueOfSelectedItem;
@property (readonly, copy) NSArray *objectValues;
- (void)selectItemAtIndex:(NSInteger)index;
@end

static NSRect combo_button(NSRect frame) {
    CGFloat w = fmin(18, frame.size.width);
    return NSMakeRect(NSMaxX(frame) - w - 1, frame.origin.y + 1, w, fmax(0, frame.size.height - 2));
}
static void draw_combo_button(NSRect frame, BOOL flipped, BOOL enabled, BOOL pressed) {
    NSRect r = combo_button(frame);
    NSColor *fill = enabled ? [NSColor controlAccentColor] : [NSColor quaternaryLabelColor];
    [(pressed ? [fill blendedColorWithFraction:0.2 ofColor:NSColor.blackColor] ?: fill : fill) setFill];
    [[NSBezierPath bezierPathWithRoundedRect:r xRadius:4 yRadius:4] fill];
    CGFloat x = NSMidX(r), y = NSMidY(r), down = flipped ? 1 : -1;
    NSBezierPath *arrow = [NSBezierPath bezierPath];
    [arrow moveToPoint:NSMakePoint(x - 3.5, y - down * 1.5)];
    [arrow lineToPoint:NSMakePoint(x, y + down * 2)];
    [arrow lineToPoint:NSMakePoint(x + 3.5, y - down * 1.5)];
    [[NSColor whiteColor] setStroke];
    arrow.lineWidth = 1.5;
    [arrow stroke];
}
@interface NSControl (BittenDefaultCell)
+ (Class)_bn_defaultCellClass;
@end

@implementation NSComboBox {
    NSMutableArray *_items;
    NSInteger _selected;
}
- (NSMutableArray *)_bn_items {
    if (!_items) {
        _items = [NSMutableArray array];
        _selected = -1;
    }
    return _items;
}
- (NSInteger)numberOfItems {
    if (_usesDataSource) {
        id s = _dataSource;
        return [s respondsToSelector:@selector(numberOfItemsInComboBox:)]
            ? ((NSInteger (*)(id, SEL, id))objc_msgSend)(s, @selector(numberOfItemsInComboBox:), self) : 0;
    }
    return (NSInteger)self._bn_items.count;
}
- (id)itemObjectValueAtIndex:(NSInteger)i {
    if (i < 0 || i >= self.numberOfItems) return nil;
    if (_usesDataSource)
        return ((id (*)(id, SEL, id, NSInteger))objc_msgSend)(_dataSource, @selector(comboBox:objectValueForItemAtIndex:), self, i);
    return self._bn_items[(NSUInteger)i];
}
- (NSArray *)objectValues { return [self._bn_items copy]; }
- (void)addItemWithObjectValue:(id)v { [self._bn_items addObject:v]; }
- (void)addItemsWithObjectValues:(NSArray *)a { [self._bn_items addObjectsFromArray:a]; }
- (void)insertItemWithObjectValue:(id)v atIndex:(NSInteger)i { [self._bn_items insertObject:v atIndex:(NSUInteger)i]; }
- (void)removeAllItems {
    [self._bn_items removeAllObjects];
    _selected = -1;
}
- (void)removeItemAtIndex:(NSInteger)i {
    [self._bn_items removeObjectAtIndex:(NSUInteger)i];
    if (_selected == i) _selected = -1;
    else if (_selected > i) _selected--;
}
- (void)removeItemWithObjectValue:(id)v {
    NSUInteger i = [self._bn_items indexOfObject:v];
    if (i != NSNotFound) [self removeItemAtIndex:(NSInteger)i];
}
- (NSInteger)indexOfItemWithObjectValue:(id)v {
    NSUInteger i = [self._bn_items indexOfObject:v];
    return i == NSNotFound ? NSNotFound : (NSInteger)i;
}
- (NSInteger)indexOfSelectedItem { [self _bn_items]; return _selected; }
- (id)objectValueOfSelectedItem { return [self itemObjectValueAtIndex:self.indexOfSelectedItem]; }
- (void)selectItemAtIndex:(NSInteger)i {
    [self _bn_items];
    if (i < 0 || i >= self.numberOfItems || i == _selected) return;
    _selected = i;
    [[NSNotificationCenter defaultCenter] postNotificationName:NSComboBoxSelectionDidChangeNotification object:self];
}
- (void)selectItemWithObjectValue:(id)v {
    NSInteger i = [self indexOfItemWithObjectValue:v];
    if (i != NSNotFound) [self selectItemAtIndex:i];
}
- (void)deselectItemAtIndex:(NSInteger)i { if (_selected == i) _selected = -1; }
- (void)reloadData { self.needsDisplay = YES; }
- (void)noteNumberOfItemsChanged { self.needsDisplay = YES; }
- (void)scrollItemAtIndexToTop:(NSInteger)i {}
- (void)scrollItemAtIndexToVisible:(NSInteger)i {}
+ (Class)_bn_defaultCellClass {
    Class usual = [super _bn_defaultCellClass];
    return usual == [NSTextFieldCell class] ? (Class)[NSComboBoxCell class] : usual;
}
- (NSRect)_bn_button { return combo_button(self.bounds); }
- (void)drawRect:(NSRect)dirty {
    [super drawRect:dirty];
    draw_combo_button(self.bounds, self.isFlipped, self.isEnabled, NO);
}
- (void)_bn_choose:(NSMenuItem *)item {
    [self selectItemAtIndex:item.tag];
    self.objectValue = [self itemObjectValueAtIndex:item.tag];
    if (self.action) [NSApp sendAction:self.action to:self.target from:self];
}
- (void)mouseDown:(NSEvent *)event {
    NSPoint p = [self convertPoint:event.locationInWindow fromView:nil];
    if (!self.isEnabled || !NSPointInRect(p, self._bn_button)) { [super mouseDown:event]; return; }
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center postNotificationName:NSComboBoxWillPopUpNotification object:self];
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
    for (NSInteger i = 0, n = self.numberOfItems; i < n; i++) {
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:[[self itemObjectValueAtIndex:i] description] ?: @""
                                                      action:@selector(_bn_choose:) keyEquivalent:@""];
        item.target = self;
        item.tag = i;
        item.state = i == self.indexOfSelectedItem;
        [menu addItem:item];
    }
    menu.minimumWidth = self.bounds.size.width;
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, self.isFlipped ? NSMaxY(self.bounds) : 0) inView:self];
    [center postNotificationName:NSComboBoxWillDismissNotification object:self];
}
@end

/* Qt draws combo boxes with the cell alone, and presses its button through
 * the private _buttonCell. */
@implementation NSComboBoxCell {
    NSButtonCell *_button;
}
- (NSButtonCell *)_buttonCell {
    if (!_button) _button = [[NSButtonCell alloc] initTextCell:@""];
    return _button;
}
- (NSArray *)objectValues {
    NSComboBox *box = (NSComboBox *)self.controlView;
    return [box isKindOfClass:[NSComboBox class]] ? box.objectValues : @[];
}
- (void)drawWithFrame:(NSRect)frame inView:(NSView *)view {
    [super drawWithFrame:frame inView:view];
    draw_combo_button(frame, NSGraphicsContext.currentContext.isFlipped, self.isEnabled, _button.isHighlighted);
}
- (NSRect)drawingRectForBounds:(NSRect)bounds {
    NSRect r = [super drawingRectForBounds:bounds];
    r.size.width = fmax(0, r.size.width - combo_button(bounds).size.width);
    return r;
}
@end
