/* NSPopUpButton and its cell, which holds the menu. */
#import <AppKit/AppKit.h>
#include <math.h>
#import "AppKitThemedCell.h"
#import "AppKitControlsPrivate.h"
#import "AppKitAssociated.h"
#import "AppKitFieldEditor.h"
#import "AppKitItemsPrivate.h"
#import "AppKitTablePrivate.h"

NSNotificationName const NSPopUpButtonWillPopUpNotification = @"NSPopUpButtonWillPopUpNotification";
NSNotificationName const NSPopUpButtonCellWillPopUpNotification = @"NSPopUpButtonCellWillPopUpNotification";

@interface BNPopUpState : NSObject {
  @public
    NSMenu *menu;
    NSInteger selectedIndex;
    BOOL pullsDown, autoenablesItems, usesItemFromMenu, altersStateOfSelectedItem;
    NSRectEdge preferredEdge;
}
@end
@implementation BNPopUpState
- (instancetype)init {
    if ((self = [super init])) {
        menu = [[NSMenu alloc] initWithTitle:@""];
        selectedIndex = -1;
        autoenablesItems = YES;
        usesItemFromMenu = YES;
        altersStateOfSelectedItem = YES;
        preferredEdge = NSRectEdgeMaxY;
    }
    return self;
}
@end
static const char kPopUpKey;

@interface NSPopUpButtonCell (BittenArrow)
@property NSInteger arrowPosition;
@end
@interface NSPopUpButton (BittenPopUpSync)
- (void)_bn_syncDisplayedTitle:(NSString *)title;
@end

/* What an item shows: its title, or an attributed one given alone. */
static NSString *title_of(NSMenuItem *item) {
    return item.title.length ? item.title : item.attributedTitle.string ?: item.title;
}

@implementation NSPopUpButtonCell
- (BNPopUpState *)_bn_pu { return assoc_box(self, &kPopUpKey, [BNPopUpState class]); }
- (instancetype)initTextCell:(NSString *)title pullsDown:(BOOL)flag {
    self = [super initTextCell:title];
    if (self) self._bn_pu->pullsDown = flag;
    return self;
}
- (instancetype)initTextCell:(NSString *)title {
    return [self initTextCell:title pullsDown:NO];
}
- (id)copyWithZone:(NSZone *)zone {
    NSPopUpButtonCell *c = [super copyWithZone:zone];
    BNPopUpState *src = self._bn_pu, *dst = c._bn_pu;
    dst->pullsDown = src->pullsDown;
    dst->autoenablesItems = src->autoenablesItems;
    dst->usesItemFromMenu = src->usesItemFromMenu;
    dst->altersStateOfSelectedItem = src->altersStateOfSelectedItem;
    dst->preferredEdge = src->preferredEdge;
    NSMenu *m = [[NSMenu alloc] initWithTitle:src->menu.title ?: @""];
    for (NSMenuItem *item in src->menu.itemArray) [m addItem:[item copy]];
    dst->menu = m;
    dst->selectedIndex = (src->selectedIndex >= 0 && src->selectedIndex < (NSInteger)m.numberOfItems) ? src->selectedIndex : -1;
    [c synchronizeTitleAndSelectedItem];
    return c;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    if (!coder.allowsKeyedCoding) return;
    BNPopUpState *st = self._bn_pu;
    [coder encodeBool:st->pullsDown forKey:@"NSPullDown"];
    [coder encodeBool:st->autoenablesItems forKey:@"NSAutoenablesItems"];
    [coder encodeBool:st->usesItemFromMenu forKey:@"NSUsesItemFromMenu"];
    [coder encodeBool:st->altersStateOfSelectedItem forKey:@"NSAltersStateOfSelectedItem"];
    [coder encodeInteger:(NSInteger)st->preferredEdge forKey:@"NSPreferredEdge"];
    if (st->menu) [coder encodeObject:st->menu forKey:@"NSMenu"];
    [coder encodeInteger:self.indexOfSelectedItem forKey:@"NSSelectedIndex"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if (!(self = [super initWithCoder:coder])) return nil;
    if (!coder.allowsKeyedCoding) return self;
    BNPopUpState *st = self._bn_pu;
    if ([coder containsValueForKey:@"NSPullDown"]) st->pullsDown = [coder decodeBoolForKey:@"NSPullDown"];
    if ([coder containsValueForKey:@"NSAutoenablesItems"]) st->autoenablesItems = [coder decodeBoolForKey:@"NSAutoenablesItems"];
    if ([coder containsValueForKey:@"NSUsesItemFromMenu"]) st->usesItemFromMenu = [coder decodeBoolForKey:@"NSUsesItemFromMenu"];
    if ([coder containsValueForKey:@"NSAltersStateOfSelectedItem"])
        st->altersStateOfSelectedItem = [coder decodeBoolForKey:@"NSAltersStateOfSelectedItem"];
    if ([coder containsValueForKey:@"NSPreferredEdge"])
        st->preferredEdge = (NSRectEdge)[coder decodeIntegerForKey:@"NSPreferredEdge"];
    /* a nib leaves it out for a button without arrows */
    if ([coder containsValueForKey:@"NSCellFlags"]) self.arrowPosition = [coder decodeIntegerForKey:@"NSArrowPosition"];
    id decodedMenu = [coder containsValueForKey:@"NSMenu"] ? [coder decodeObjectForKey:@"NSMenu"] : nil;
    if ([decodedMenu isKindOfClass:[NSMenu class]]) st->menu = decodedMenu;
    if ([coder containsValueForKey:@"NSSelectedIndex"]) {
        NSInteger idx = [coder decodeIntegerForKey:@"NSSelectedIndex"];
        st->selectedIndex = (idx >= 0 && idx < (NSInteger)st->menu.numberOfItems) ? idx : -1;
    } else if (!st->pullsDown && st->menu.numberOfItems > 0) {
        st->selectedIndex = 0;
    }
    [self synchronizeTitleAndSelectedItem];
    return self;
}
- (void)drawBezelWithFrame:(NSRect)frame inView:(NSView *)view {
    if (self.isBordered && !self.isTransparent) [self _bn_drawThemed:self.pullsDown ? BNThemedPullDown : BNThemedPopUp 
                                                    inFrame:bn_bezel_rect(frame, bn_popup_insets(self.controlSize), bn_push_height(self.controlSize), view.isFlipped)];
}
- (BOOL)pullsDown { return self._bn_pu->pullsDown; }
- (void)setPullsDown:(BOOL)b {
    self._bn_pu->pullsDown = b;
    [self synchronizeTitleAndSelectedItem];
    self.controlView.needsDisplay = YES;
}
- (BOOL)autoenablesItems { return self._bn_pu->autoenablesItems; }
- (void)setAutoenablesItems:(BOOL)b { self._bn_pu->autoenablesItems = b; }
- (BOOL)usesItemFromMenu { return self._bn_pu->usesItemFromMenu; }
- (void)setUsesItemFromMenu:(BOOL)b {
    self._bn_pu->usesItemFromMenu = b;
    [self synchronizeTitleAndSelectedItem];
}
- (BOOL)altersStateOfSelectedItem { return self._bn_pu->altersStateOfSelectedItem; }
- (void)setAltersStateOfSelectedItem:(BOOL)b { self._bn_pu->altersStateOfSelectedItem = b; }
- (NSRectEdge)preferredEdge { return self._bn_pu->preferredEdge; }
- (void)setPreferredEdge:(NSRectEdge)edge { self._bn_pu->preferredEdge = edge; }
- (NSMenu *)menu { return self._bn_pu->menu; }
- (void)setMenu:(NSMenu *)m {
    BNPopUpState *st = self._bn_pu;
    st->menu = m ?: [[NSMenu alloc] initWithTitle:@""];
    NSInteger count = (NSInteger)st->menu.numberOfItems;
    if (count == 0) {
        st->selectedIndex = -1;
    } else if (st->selectedIndex < 0 || st->selectedIndex >= count) {
        NSInteger found = -1;
        NSArray<NSMenuItem *> *items = st->menu.itemArray;
        for (NSUInteger i = 0; i < items.count; i++) {
            if (items[i].state == NSControlStateValueOn) { found = (NSInteger)i; break; }
        }
        if (found >= 0) st->selectedIndex = found;
        else st->selectedIndex = st->pullsDown ? -1 : 0;
    }
    if (!st->pullsDown && st->altersStateOfSelectedItem && st->selectedIndex >= 0) {
        NSArray<NSMenuItem *> *items = st->menu.itemArray;
        for (NSUInteger i = 0; i < items.count; i++)
            items[i].state = ((NSInteger)i == st->selectedIndex) ? NSControlStateValueOn : NSControlStateValueOff;
    }
    [self synchronizeTitleAndSelectedItem];
    self.controlView.needsDisplay = YES;
}
- (NSArray<NSMenuItem *> *)itemArray { return self._bn_pu->menu.itemArray; }
- (NSInteger)numberOfItems { return self._bn_pu->menu.numberOfItems; }
- (NSArray<NSString *> *)itemTitles {
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    for (NSMenuItem *it in self.itemArray) [out addObject:title_of(it) ?: @""];
    return out;
}
- (void)addItemWithTitle:(NSString *)title {
    [self insertItemWithTitle:title atIndex:self.numberOfItems];
}
- (void)addItemsWithTitles:(NSArray<NSString *> *)titles {
    for (NSString *t in titles) [self addItemWithTitle:t];
}
- (void)insertItemWithTitle:(NSString *)title atIndex:(NSInteger)index {
    BNPopUpState *st = self._bn_pu;
    NSInteger count = self.numberOfItems;
    if (index < 0) index = 0;
    if (index > count) index = count;
    NSMenuItem *it = [[NSMenuItem alloc] initWithTitle:title ?: @"" action:NULL keyEquivalent:@""];
    [st->menu insertItem:it atIndex:index];
    if (st->selectedIndex < 0) {
        if (!st->pullsDown) {
            st->selectedIndex = 0;
            if (st->altersStateOfSelectedItem) it.state = NSControlStateValueOn;
        }
    } else if (index <= st->selectedIndex) {
        st->selectedIndex++;
    }
    [self synchronizeTitleAndSelectedItem];
    self.controlView.needsDisplay = YES;
}
- (void)removeAllItems {
    BNPopUpState *st = self._bn_pu;
    [st->menu removeAllItems];
    st->selectedIndex = -1;
    [self synchronizeTitleAndSelectedItem];
    self.controlView.needsDisplay = YES;
}
- (void)removeItemAtIndex:(NSInteger)index {
    BNPopUpState *st = self._bn_pu;
    NSInteger count = self.numberOfItems;
    if (index < 0 || index >= count) return;
    [st->menu removeItemAtIndex:index];
    NSInteger remaining = self.numberOfItems;
    if (remaining == 0) {
        st->selectedIndex = -1;
    } else if (index < st->selectedIndex) {
        st->selectedIndex--;
    } else if (index == st->selectedIndex) {
        st->selectedIndex = MIN(index, remaining - 1);
        if (!st->pullsDown && st->altersStateOfSelectedItem)
            [self itemAtIndex:st->selectedIndex].state = NSControlStateValueOn;
    }
    [self synchronizeTitleAndSelectedItem];
    self.controlView.needsDisplay = YES;
}
- (void)removeItemWithTitle:(NSString *)title {
    NSInteger idx = [self indexOfItemWithTitle:title];
    if (idx >= 0) [self removeItemAtIndex:idx];
}
- (NSInteger)indexOfSelectedItem {
    NSInteger idx = self._bn_pu->selectedIndex;
    return (idx >= 0 && idx < self.numberOfItems) ? idx : -1;
}
- (NSMenuItem *)itemAtIndex:(NSInteger)index {
    return (index >= 0 && index < self.numberOfItems) ? self.itemArray[(NSUInteger)index] : nil;
}
- (NSString *)itemTitleAtIndex:(NSInteger)index {
    return title_of([self itemAtIndex:index]) ?: @"";
}
- (NSMenuItem *)selectedItem { return [self itemAtIndex:self.indexOfSelectedItem]; }
- (NSMenuItem *)lastItem { return self.itemArray.lastObject; }
- (NSString *)titleOfSelectedItem { return title_of(self.selectedItem); }
- (NSInteger)selectedTag { return self.selectedItem ? self.selectedItem.tag : -1; }
- (NSInteger)indexOfItem:(NSMenuItem *)item {
    if (!item) return -1;
    NSUInteger idx = [self.itemArray indexOfObjectIdenticalTo:item];
    return idx == NSNotFound ? -1 : (NSInteger)idx;
}
- (NSInteger)indexOfItemWithTitle:(NSString *)title {
    if (!title) return -1;
    NSArray<NSMenuItem *> *items = self.itemArray;
    for (NSUInteger i = 0; i < items.count; i++)
        if ([title_of(items[i]) isEqualToString:title]) return (NSInteger)i;
    return -1;
}
- (NSInteger)indexOfItemWithTag:(NSInteger)tag {
    NSArray<NSMenuItem *> *items = self.itemArray;
    for (NSUInteger i = 0; i < items.count; i++)
        if (items[i].tag == tag) return (NSInteger)i;
    return -1;
}
- (NSInteger)indexOfItemWithRepresentedObject:(id)obj {
    NSArray<NSMenuItem *> *items = self.itemArray;
    for (NSUInteger i = 0; i < items.count; i++)
        if (items[i].representedObject == obj || [items[i].representedObject isEqual:obj]) return (NSInteger)i;
    return -1;
}
- (NSMenuItem *)itemWithTitle:(NSString *)title { return [self itemAtIndex:[self indexOfItemWithTitle:title]]; }
- (void)selectItemAtIndex:(NSInteger)index {
    BNPopUpState *st = self._bn_pu;
    NSInteger oldIdx = self.indexOfSelectedItem;
    if (!st->pullsDown && st->altersStateOfSelectedItem && oldIdx >= 0)
        [self itemAtIndex:oldIdx].state = NSControlStateValueOff;
    st->selectedIndex = (index >= 0 && index < self.numberOfItems) ? index : -1;
    if (!st->pullsDown && st->altersStateOfSelectedItem && st->selectedIndex >= 0)
        [self itemAtIndex:st->selectedIndex].state = NSControlStateValueOn;
    [self synchronizeTitleAndSelectedItem];
    self.controlView.needsDisplay = YES;
}
- (void)selectItem:(NSMenuItem *)item {
    [self selectItemAtIndex:[self indexOfItem:item]];
}
- (void)selectItemWithTitle:(NSString *)title { [self selectItemAtIndex:[self indexOfItemWithTitle:title]]; }
- (BOOL)selectItemWithTag:(NSInteger)tag {
    NSInteger idx = [self indexOfItemWithTag:tag];
    if (idx < 0) return NO;
    [self selectItemAtIndex:idx];
    return YES;
}
- (void)synchronizeTitleAndSelectedItem {
    BNPopUpState *st = self._bn_pu;
    if (!st->usesItemFromMenu) return;
    NSMenuItem *item = st->pullsDown ? [self itemAtIndex:0] : self.selectedItem;
    if (item) {
        [super setTitle:title_of(item) ?: @""];
        if ([self.controlView isKindOfClass:[NSPopUpButton class]])
            [(NSPopUpButton *)self.controlView _bn_syncDisplayedTitle:title_of(item) ?: @""];
    }
}
- (NSString *)title {
    BNPopUpState *st = self._bn_pu;
    if (st->pullsDown && !st->usesItemFromMenu) return [super title];
    return title_of(st->pullsDown ? [self itemAtIndex:0] : self.selectedItem) ?: [super title];
}
- (void)setTitle:(NSString *)title {
    if (self.pullsDown) {
        /* the first item is what a pull-down button shows */
        if (self._bn_pu->usesItemFromMenu && self.numberOfItems) [self itemAtIndex:0].title = title ?: @"";
        [super setTitle:title ?: @""];
        return;
    }
    if (!title.length) {
        [super setTitle:@""];
        return;
    }
    NSInteger idx = [self indexOfItemWithTitle:title];
    if (idx >= 0) {
        [self selectItemAtIndex:idx];
    } else {
        [self addItemWithTitle:title];
        [self selectItemAtIndex:self.numberOfItems - 1];
    }
}
ASSOC_NUMBER(NSInteger, arrowPosition, setArrowPosition, 2, integerValue)
/* The menu opens over the button, the selected item on top of it, or below
 * a button that pulls down. */
- (void)performClickWithFrame:(NSRect)frame inView:(NSView *)view {
    BNPopUpState *st = self._bn_pu;
    BOOL pulls = st->pullsDown;
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center postNotificationName:NSPopUpButtonCellWillPopUpNotification object:self];
    if ([view isKindOfClass:[NSPopUpButton class]]) [center postNotificationName:NSPopUpButtonWillPopUpNotification object:view];
    if (!st->autoenablesItems) self.menu.autoenablesItems = NO;
    NSPoint at = frame.origin;
    if (pulls && view.isFlipped) at.y = NSMaxY(frame);
    [self.menu _bn_popUpPositioningItem:pulls ? nil : self.selectedItem atLocation:at inView:view
                           withoutLabel:pulls && st->usesItemFromMenu
                                 chosen:^(NSMenuItem *item) { [self _bn_chose:item inView:view]; }];
}
- (void)performClick:(id)sender {
    if (self.isEnabled && self.controlView) [self performClickWithFrame:self.controlView.bounds inView:self.controlView];
}
/* The user chose an item, whose own action, if it has one, goes out next
 * instead of the button's. */
- (void)_bn_chose:(NSMenuItem *)item inView:(NSView *)view {
    if ([self indexOfItem:item] >= 0) [self selectItem:item];
    if ([view isKindOfClass:[NSTableView class]]) [(NSTableView *)view _bn_popUpCellChose:self];
    if ([view isKindOfClass:[NSPopUpButton class]]) {
        NSPopUpButton *button = (NSPopUpButton *)view;
        if (item.action) [button _bn_pushBindings];
        else [button sendAction:button.action to:button.target];
    } else if (!item.action && self.action) {
        [NSApp sendAction:self.action to:self.target from:view];
    }
}
@end

@implementation NSPopUpButton
- (NSPopUpButtonCell *)_bn_popupCell {
    id cell = self.cell;
    if ([cell isKindOfClass:[NSPopUpButtonCell class]]) return cell;
    NSPopUpButtonCell *state = assoc_box(self, @selector(_bn_popupCell), [NSPopUpButtonCell class]);
    state.controlView = self;
    return state;
}
- (void)_bn_syncDisplayedTitle:(NSString *)title {
    [super setTitle:title ?: @""];
}
- (instancetype)initWithFrame:(NSRect)frame pullsDown:(BOOL)flag {
    self = [super initWithFrame:frame];
    if (self) self._bn_popupCell.pullsDown = flag;
    return self;
}
- (void)setCell:(NSCell *)cell {
    [super setCell:cell];
    if ([cell isKindOfClass:[NSPopUpButtonCell class]])
        [(NSPopUpButtonCell *)cell synchronizeTitleAndSelectedItem];
    self.needsDisplay = YES;
}
- (BOOL)pullsDown { return self._bn_popupCell.pullsDown; }
- (void)setPullsDown:(BOOL)b { self._bn_popupCell.pullsDown = b; }
- (BOOL)autoenablesItems { return self._bn_popupCell.autoenablesItems; }
- (void)setAutoenablesItems:(BOOL)b { self._bn_popupCell.autoenablesItems = b; }
- (NSRectEdge)preferredEdge { return self._bn_popupCell.preferredEdge; }
- (void)setPreferredEdge:(NSRectEdge)edge { self._bn_popupCell.preferredEdge = edge; }
- (NSMenu *)menu { return self._bn_popupCell.menu; }
- (void)setMenu:(NSMenu *)menu { self._bn_popupCell.menu = menu; }
- (NSArray<NSMenuItem *> *)itemArray { return self._bn_popupCell.itemArray; }
- (NSArray<NSString *> *)itemTitles { return self._bn_popupCell.itemTitles; }
- (NSInteger)numberOfItems { return self._bn_popupCell.numberOfItems; }
- (void)addItemWithTitle:(NSString *)title { [self._bn_popupCell addItemWithTitle:title]; }
- (void)addItemsWithTitles:(NSArray<NSString *> *)titles { [self._bn_popupCell addItemsWithTitles:titles]; }
- (void)insertItemWithTitle:(NSString *)title atIndex:(NSInteger)i { [self._bn_popupCell insertItemWithTitle:title atIndex:i]; }
- (void)removeAllItems { [self._bn_popupCell removeAllItems]; }
- (void)removeItemAtIndex:(NSInteger)i { [self._bn_popupCell removeItemAtIndex:i]; }
- (void)removeItemWithTitle:(NSString *)title { [self._bn_popupCell removeItemWithTitle:title]; }
- (NSInteger)indexOfSelectedItem { return self._bn_popupCell.indexOfSelectedItem; }
- (NSMenuItem *)itemAtIndex:(NSInteger)i { return [self._bn_popupCell itemAtIndex:i]; }
- (NSString *)itemTitleAtIndex:(NSInteger)i { return [self._bn_popupCell itemTitleAtIndex:i]; }
- (NSMenuItem *)selectedItem { return self._bn_popupCell.selectedItem; }
- (NSMenuItem *)lastItem { return self._bn_popupCell.lastItem; }
- (NSString *)titleOfSelectedItem { return self._bn_popupCell.titleOfSelectedItem; }
- (NSInteger)selectedTag { return self._bn_popupCell.selectedTag; }
- (NSInteger)indexOfItem:(NSMenuItem *)item { return [self._bn_popupCell indexOfItem:item]; }
- (NSInteger)indexOfItemWithTitle:(NSString *)title { return [self._bn_popupCell indexOfItemWithTitle:title]; }
- (NSInteger)indexOfItemWithTag:(NSInteger)tag { return [self._bn_popupCell indexOfItemWithTag:tag]; }
- (NSInteger)indexOfItemWithRepresentedObject:(id)obj { return [self._bn_popupCell indexOfItemWithRepresentedObject:obj]; }
- (NSMenuItem *)itemWithTitle:(NSString *)title { return [self._bn_popupCell itemWithTitle:title]; }
- (void)selectItemAtIndex:(NSInteger)i { [self._bn_popupCell selectItemAtIndex:i]; }
- (void)selectItem:(NSMenuItem *)item { [self._bn_popupCell selectItem:item]; }
- (void)selectItemWithTitle:(NSString *)title { [self._bn_popupCell selectItemWithTitle:title]; }
- (BOOL)selectItemWithTag:(NSInteger)tag { return [self._bn_popupCell selectItemWithTag:tag]; }
- (void)synchronizeTitleAndSelectedItem { [self._bn_popupCell synchronizeTitleAndSelectedItem]; }
- (NSString *)title { return self._bn_popupCell.title ?: [super title]; }
- (void)performClick:(id)sender {
    if (self.isEnabled) [self._bn_popupCell performClickWithFrame:self.bounds inView:self];
}
- (void)mouseDown:(NSEvent *)event { [self performClick:nil]; }
- (void)mouseUp:(NSEvent *)event {}
/* The item shown: the first one of a pull-down menu, which is its label. */
- (NSMenuItem *)_bn_shownItem { return self.pullsDown ? [self itemAtIndex:0] : self.selectedItem; }
- (NSImage *)_bn_shownImage {
    if (self.imagePosition == NSNoImage && self.image) return nil;
    return self._bn_shownItem.image ?: self.image;
}
- (BOOL)_bn_hasArrow { return self._bn_popupCell.arrowPosition != 0; }
- (void)drawRect:(NSRect)dirty {
    if (self.isTransparent) return;
    NSRect face = self.isBordered ? NSInsetRect(bn_bezel_rect(self.bounds, self.alignmentRectInsets, self.intrinsicContentSize.height,
                                                              self.isFlipped), 1, 1) : self.bounds;
    BOOL arrow = self._bn_hasArrow, enabled = self.isEnabled;
    NSColor *ink = enabled ? self.contentTintColor ?: NSColor.controlTextColor : NSColor.disabledControlTextColor;
    CGFloat arrows = arrow ? 16 : 0, margin = self.isBordered ? 8 : 2;
    if (self.isBordered) {
        NSBezierPath *bezel = [NSBezierPath bezierPathWithRoundedRect:face xRadius:5 yRadius:5];
        NSColor *fill = self.bezelColor ?: NSColor.controlColor;
        [(self.isHighlighted ? [fill blendedColorWithFraction:0.15 ofColor:NSColor.blackColor] : fill) setFill];
        [bezel fill];
        [bn_control_edge() setStroke];
        [bezel stroke];
    }
    if (arrow) bn_draw_menu_arrows(face, self.pullsDown, ink);
    NSRect room = NSMakeRect(NSMinX(face) + margin, face.origin.y, MAX(0, face.size.width - margin - MAX(arrows, margin)), face.size.height);
    if (room.size.width <= 0) return;
    NSImage *image = self._bn_shownImage;
    NSCellImagePosition position = self.imagePosition;
    NSString *title = position == NSImageOnly && image ? @"" : self.title ?: @"";
    NSMutableParagraphStyle *line = [NSMutableParagraphStyle new];
    line.lineBreakMode = NSLineBreakByTruncatingTail;
    NSAttributedString *text = [[NSAttributedString alloc] initWithString:title attributes:@{
        NSFontAttributeName : self.font, NSForegroundColorAttributeName : ink, NSParagraphStyleAttributeName : line}];
    NSAttributedString *own = self._bn_shownItem.attributedTitle;
    if (own.length && title.length && enabled) text = own;
    NSSize ts = title.length ? text.size : NSZeroSize, is = image ? image.size : NSZeroSize;
    if (is.width > room.size.width || is.height > room.size.height) is = fit(is, room.size);
    CGFloat total = ts.width + is.width + (ts.width && is.width ? 4 : 0), x = NSMinX(room);
    if (self.alignment == NSTextAlignmentCenter || (!title.length && !arrow)) x += MAX(0, (room.size.width - total) / 2);
    else if (self.alignment == NSTextAlignmentRight) x += MAX(0, room.size.width - total);
    if (is.width) {
        [image _bn_drawTemplateInRect:NSMakeRect(x, NSMidY(room) - is.height / 2, is.width, is.height) color:ink];
        x += is.width + 4;
    }
    if (ts.width) [text drawInRect:NSMakeRect(x, NSMidY(room) - ts.height / 2, NSMaxX(room) - x, ts.height)];
}
- (NSEdgeInsets)alignmentRectInsets { return self.isBordered ? bn_popup_insets(self.controlSize) : NSEdgeInsetsZero; }
/* Wide enough for any of its items. */
- (NSSize)intrinsicContentSize {
    NSDictionary *attributes = @{NSFontAttributeName : self.font};
    NSImage *image = self._bn_shownImage;
    BOOL plain = !self.isBordered, bare = image && self.imagePosition == NSImageOnly;
    NSSize text = bare ? NSZeroSize : [self.title ?: @"" sizeWithAttributes:attributes];
    if (!bare && !self.pullsDown)
        for (NSMenuItem *item in self.itemArray)
            text.width = MAX(text.width, [title_of(item) ?: @"" sizeWithAttributes:attributes].width);
    CGFloat w = ceil(text.width) + image.size.width + (text.width && image ? 4 : 0), h = MAX(text.height, image.size.height);
    w += plain ? 4 : 18;
    if (self._bn_hasArrow) w += plain ? 14 : 10;
    return NSMakeSize(w, plain ? h + 2 : bn_push_height_for(h, self.controlSize));
}
- (void)setTitle:(NSString *)title {
    [self._bn_popupCell setTitle:title];
    [super setTitle:self.title ?: @""];
}
@end
