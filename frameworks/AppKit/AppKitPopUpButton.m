/* NSPopUpButton and its cell, which holds the menu. */
#import <AppKit/AppKit.h>
#import "AppKitThemedCell.h"
#import "AppKitControlsPrivate.h"
#import "AppKitAssociated.h"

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
    if (self.isBordered && !self.isTransparent) [self _bn_drawThemed:self.pullsDown ? BNThemedPullDown : BNThemedPopUp inFrame:frame];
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
    NSMenuItem *item = st->pullsDown ? (self.selectedItem ?: [self itemAtIndex:0]) : self.selectedItem;
    if (item) {
        [super setTitle:title_of(item) ?: @""];
        if ([self.controlView isKindOfClass:[NSPopUpButton class]])
            [(NSPopUpButton *)self.controlView _bn_syncDisplayedTitle:title_of(item) ?: @""];
    }
}
- (NSString *)title {
    if (self.titleOfSelectedItem) return self.titleOfSelectedItem;
    BNPopUpState *st = self._bn_pu;
    if (st->pullsDown && st->usesItemFromMenu && self.numberOfItems > 0)
        return title_of([self itemAtIndex:0]) ?: [super title];
    return [super title];
}
- (void)setTitle:(NSString *)title {
    if (self.pullsDown) {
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
- (void)performClickWithFrame:(NSRect)frame inView:(NSView *)view {
    [self.menu popUpMenuPositioningItem:self.selectedItem atLocation:frame.origin inView:view];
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
- (NSString *)title { return self.titleOfSelectedItem ?: self._bn_popupCell.title ?: [super title]; }
/* Wide enough for any of its items. */
- (NSSize)intrinsicContentSize {
    NSSize s = [super intrinsicContentSize];
    NSDictionary *attributes = @{NSFontAttributeName : self.font};
    CGFloat own = self.attributedTitle.size.width, widest = own;
    if (!self.pullsDown)
        for (NSMenuItem *item in self.itemArray) widest = MAX(widest, [title_of(item) sizeWithAttributes:attributes].width);
    s.width += widest - own;
    return s;
}
- (void)setTitle:(NSString *)title {
    [self._bn_popupCell setTitle:title];
    [super setTitle:self.title ?: @""];
}
@end
