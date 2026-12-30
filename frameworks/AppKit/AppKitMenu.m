/* NSMenu and NSMenuItem. Menus on the screen are in AppKitMenuWindow.m. */
#import <AppKit/AppKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <stdlib.h>
#include <math.h>
#import "AppKitAssociated.h"
#import "AppKitMenuBar.h"

@interface NSMenuItem (BittenOwner)
- (void)_bn_setMenu:(NSMenu *)menu;
@end
@interface NSMenu (BittenOwner)
- (void)_bn_setSupermenu:(NSMenu *)menu;
@end

static void set_weak(id o, const void *k, id v) { objc_setAssociatedObject(o, k, v, OBJC_ASSOCIATION_ASSIGN); }
static const char k_delegate, k_min_width, k_font, k_selection_mode, k_view, k_subtitle, k_highlighted,
    k_on_image, k_off_image, k_mixed_image;

@implementation NSMenu {
    NSMutableArray *_items;
    __weak NSMenu *_supermenu;
    BOOL _manual;
}
/* Items know their menu, and submenus the menu holding them. */
- (void)_bn_takeSubview:(NSMenuItem *)item {
    [item _bn_setMenu:self];
    [item.submenu _bn_setSupermenu:self];
    bn_menu_changed(self);
}
- (void)_bn_release:(NSMenuItem *)item {
    if (item.menu == self) [item _bn_setMenu:nil];
    if (item.submenu.supermenu == self) [item.submenu _bn_setSupermenu:nil];
    bn_menu_changed(self);
}
- (void)_bn_setSupermenu:(NSMenu *)menu { _supermenu = menu; }
@synthesize title = _title;
- (NSString *)title { return _title; }
- (void)setTitle:(NSString *)title {
    _title = [title copy];
    if (_supermenu && _supermenu == NSApp.mainMenu) bn_menu_bar_changed();
}
- (instancetype)init { return [self initWithTitle:@""]; }
- (instancetype)initWithTitle:(NSString *)title {
    if ((self = [super init])) {
        _title = [title copy];
        _items = [NSMutableArray array];
    }
    return self;
}
/* The copy has items, and submenus, of its own. */
- (id)copyWithZone:(NSZone *)zone {
    NSMenu *c = [[[self class] allocWithZone:zone] initWithTitle:_title];
    c.autoenablesItems = self.autoenablesItems;
    c.minimumWidth = self.minimumWidth;
    c.font = self.font;
    for (NSMenuItem *item in _items) [c addItem:[item copy]];
    return c;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    if (!coder.allowsKeyedCoding) return;
    if (_title) [coder encodeObject:_title forKey:@"NSTitle"];
    [coder encodeObject:[_items copy] forKey:@"NSMenuItems"];
    [coder encodeBool:self.autoenablesItems forKey:@"NSAutoenablesItems"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    NSString *title = @"";
    if (coder.allowsKeyedCoding && [coder containsValueForKey:@"NSTitle"]) {
        id t = [coder decodeObjectForKey:@"NSTitle"];
        if ([t isKindOfClass:[NSString class]]) title = t;
    }
    if (!(self = [super init])) return nil;
    _title = [title copy];
    _items = [NSMutableArray array];
    if (!coder.allowsKeyedCoding) return self;
    if ([coder decodeBoolForKey:@"NSNoAutoenable"]) self.autoenablesItems = NO;
    if ([coder containsValueForKey:@"NSAutoenablesItems"])
        self.autoenablesItems = [coder decodeBoolForKey:@"NSAutoenablesItems"];
    id items = [coder containsValueForKey:@"NSMenuItems"] ? [coder decodeObjectForKey:@"NSMenuItems"] : nil;
    if ([items isKindOfClass:[NSArray class]]) {
        for (id item in items)
            if ([item isKindOfClass:[NSMenuItem class]]) [self addItem:item];
    }
    /* the menus the application knows by their place */
    id name = [coder decodeObjectForKey:@"NSName"];
    if ([name isKindOfClass:[NSString class]]) [self _setMenuName:name];
    return self;
}
- (NSArray *)itemArray { return [_items copy]; }
- (NSInteger)numberOfItems { return (NSInteger)_items.count; }
- (void)addItem:(NSMenuItem *)item {
    if (!item) return;
    [_items addObject:item];
    [self _bn_takeSubview:item];
}
- (NSMenuItem *)addItemWithTitle:(NSString *)title action:(SEL)action keyEquivalent:(NSString *)key {
    NSMenuItem *i = [[NSMenuItem alloc] initWithTitle:title action:action keyEquivalent:key];
    [self addItem:i];
    return i;
}
- (NSMenuItem *)insertItemWithTitle:(NSString *)title action:(SEL)action keyEquivalent:(NSString *)key atIndex:(NSInteger)index {
    NSMenuItem *i = [[NSMenuItem alloc] initWithTitle:title action:action keyEquivalent:key];
    [self insertItem:i atIndex:index];
    return i;
}
- (void)removeAllItems {
    for (NSMenuItem *i in _items) [self _bn_release:i];
    [_items removeAllObjects];
}
- (void)insertItem:(NSMenuItem *)item atIndex:(NSInteger)index {
    if (!item) return;
    [_items insertObject:item atIndex:(NSUInteger)MAX(0, MIN(index, (NSInteger)_items.count))];
    [self _bn_takeSubview:item];
}
- (void)removeItem:(NSMenuItem *)item {
    if ([_items indexOfObjectIdenticalTo:item] == NSNotFound) return;
    [_items removeObjectIdenticalTo:item];
    [self _bn_release:item];
}
- (void)removeItemAtIndex:(NSInteger)index {
    if (index < 0 || (NSUInteger)index >= _items.count) return;
    NSMenuItem *item = _items[(NSUInteger)index];
    [_items removeObjectAtIndex:(NSUInteger)index];
    [self _bn_release:item];
}
- (NSMenuItem *)itemAtIndex:(NSInteger)index {
    return index >= 0 && (NSUInteger)index < _items.count ? _items[(NSUInteger)index] : nil;
}
- (NSMenuItem *)itemWithTitle:(NSString *)title {
    for (NSMenuItem *i in _items) if ([i.title isEqualToString:title]) return i;
    return nil;
}
- (NSMenuItem *)itemWithTag:(NSInteger)tag {
    for (NSMenuItem *i in _items) if (i.tag == tag) return i;
    return nil;
}
- (NSInteger)indexOfItem:(NSMenuItem *)item {
    NSUInteger i = [_items indexOfObjectIdenticalTo:item];
    return i == NSNotFound ? -1 : (NSInteger)i;
}
- (NSArray<NSMenuItem *> *)items { return [_items copy]; }
- (void)setItemArray:(NSArray<NSMenuItem *> *)items { [self setItems:items]; }
- (void)setItems:(NSArray<NSMenuItem *> *)items {
    for (NSMenuItem *i in _items) [self _bn_release:i];
    _items = [items mutableCopy] ?: [NSMutableArray array];
    for (NSMenuItem *i in _items) [self _bn_takeSubview:i];
}
- (NSMenu *)supermenu { return _supermenu; }
- (void)setSupermenu:(NSMenu *)m { _supermenu = m; }
- (BOOL)autoenablesItems { return !_manual; }
- (void)setAutoenablesItems:(BOOL)a { _manual = !a; }
static const NSEventModifierFlags bn_shortcut_mask = NSEventModifierFlagCommand | NSEventModifierFlagShift |
                                                     NSEventModifierFlagOption | NSEventModifierFlagControl;
/* As menus auto-enable their items (AppKit validates them before a key
 * equivalent is matched): an item counts when something handles its
 * action, its target or else the responder chain, and that something's
 * validateMenuItem: (or validateUserInterfaceItem:) agrees. */
static BOOL bn_item_valid(NSMenuItem *item) {
    SEL a = item.action;
    if (!a) return NO;
    id t = item.target;
    if (t && ![t respondsToSelector:a]) return NO;
    if (!t) t = [NSApp targetForAction:a to:nil from:item];
    if (!t) return NO;
    SEL v = @selector(validateMenuItem:);
    if (![t respondsToSelector:v]) v = @selector(validateUserInterfaceItem:);
    if ([t respondsToSelector:v]) return ((BOOL (*)(id, SEL, id))objc_msgSend)(t, v, item);
    return YES;
}
- (void)update {
    if (!self.autoenablesItems) return;
    for (NSMenuItem *item in self.itemArray)
        if (item.action && !item.submenu && !item.isSeparatorItem)
            item.enabled = bn_item_valid(item);
}
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    if (event.type != NSEventTypeKeyDown) return NO;
    NSString *key = event.charactersIgnoringModifiers.lowercaseString;
    NSEventModifierFlags mods = event.modifierFlags & bn_shortcut_mask;
    for (NSMenuItem *item in [_items copy]) {
        if (item.submenu && [item.submenu performKeyEquivalent:event]) return YES;
        if (!item.keyEquivalent.length || (!item.isEnabled && !self.autoenablesItems)) continue;
        if (item.isHidden && !item.allowsKeyEquivalentWhenHidden) continue;
        NSString *want = item.keyEquivalent;
        NSEventModifierFlags wantMods = item.keyEquivalentModifierMask & bn_shortcut_mask;
        /* An uppercase key equivalent implies shift. */
        if (![want.lowercaseString isEqualToString:want]) wantMods |= NSEventModifierFlagShift;
        if ([want.lowercaseString isEqualToString:key] && wantMods == mods) {
            if (self.autoenablesItems) item.enabled = bn_item_valid(item);
            if (!item.isEnabled || !item.action) continue;
            [self performActionForItemAtIndex:[self indexOfItem:item]];
            return YES;
        }
    }
    return NO;
}
- (void)performActionForItemAtIndex:(NSInteger)index {
    NSMenuItem *item = [self itemAtIndex:index];
    if (getenv("BITTEN_EVENT_DEBUG"))
        fprintf(stderr, "bitten: menu '%s' performs item %ld '%s' (%s) action %p target %s\n", self.title.UTF8String ?: "",
                (long)index, item.title.UTF8String ?: "", object_getClassName(item), (void *)item.action,
                item.target ? object_getClassName(item.target) : "nil");
    if (!item.action) return;
    if (item.target) ((void (*)(id, SEL, id))objc_msgSend)(item.target, item.action, item);
    else [NSApp sendAction:item.action to:nil from:item];
}
- (id<NSMenuDelegate>)delegate { return assoc(self, &k_delegate); }
- (void)setDelegate:(id<NSMenuDelegate>)d { set_weak(self, &k_delegate, d); }
- (CGFloat)minimumWidth { return [assoc(self, &k_min_width) doubleValue]; }
- (void)setMinimumWidth:(CGFloat)w { set_assoc(self, &k_min_width, @(w)); }
- (NSFont *)font { return assoc(self, &k_font) ?: [NSFont menuFontOfSize:0]; }
- (void)setFont:(NSFont *)f { set_assoc(self, &k_font, f); }
- (NSMenuSelectionMode)selectionMode { return [assoc(self, &k_selection_mode) integerValue]; }
- (void)setSelectionMode:(NSMenuSelectionMode)m { set_assoc(self, &k_selection_mode, @(m)); }
- (CGFloat)menuBarHeight { return self == NSApp.mainMenu && bn_menu_bar_visible() ? NSStatusBar.systemStatusBar.thickness : 0; }
- (NSSize)size {
    CGFloat w = self.minimumWidth, h = 8;
    NSDictionary *attrs = @{NSFontAttributeName : self.font};
    for (NSMenuItem *i in self.itemArray) {
        if (i.isHidden) continue;
        if (i.isSeparatorItem) { h += 10; continue; }
        NSAttributedString *at = i.attributedTitle;
        NSSize ts = at ? at.size : [i.title sizeWithAttributes:attrs];
        h += MAX(22, ceil(ts.height) + 4);
        w = MAX(w, ts.width + 60);
    }
    return NSMakeSize(w, h);
}
- (NSInteger)indexOfItemWithTitle:(NSString *)title {
    NSArray *items = self.itemArray;
    for (NSUInteger i = 0; i < items.count; i++)
        if ([[items[i] title] isEqualToString:title]) return (NSInteger)i;
    return -1;
}
- (void)setSubmenu:(NSMenu *)submenu forItem:(NSMenuItem *)item {
    if (item) item.submenu = submenu;
}
/* Lets the delegate fill the menu, as AppKit does before showing it. */
- (void)_bn_prepareForDisplay {
    id<NSMenuDelegate> d = self.delegate;
    if ([d respondsToSelector:@selector(numberOfItemsInMenu:)] &&
        [d respondsToSelector:@selector(menu:updateItem:atIndex:shouldCancel:)]) {
        NSInteger n = [d numberOfItemsInMenu:self];
        while (self.numberOfItems < n) [self addItem:[[NSMenuItem alloc] initWithTitle:@"" action:NULL keyEquivalent:@""]];
        while (self.numberOfItems > n && n >= 0) [self removeItemAtIndex:self.numberOfItems - 1];
        for (NSInteger i = 0; i < n; i++)
            if (![d menu:self updateItem:[self itemAtIndex:i] atIndex:i shouldCancel:NO]) break;
    }
    if ([d respondsToSelector:@selector(menuNeedsUpdate:)]) [d menuNeedsUpdate:self];
}
/* Showing menus: AppKitMenuWindow.m. */
/* Private, and what AppKit itself uses to find the special menus. */
- (NSString *)_menuName { return assoc(self, @selector(_menuName)); }
- (NSInteger)indexOfItemWithSubmenu:(NSMenu *)submenu {
    NSInteger i = 0;
    for (NSMenuItem *item in self.itemArray) {
        if (item.submenu == submenu) return i;
        i++;
    }
    return -1;
}
- (void)submenuAction:(id)sender {}
static BOOL bar_visible = YES;
BOOL bn_menu_bar_requested(void) { return bar_visible; }
+ (BOOL)menuBarVisible { return bn_menu_bar_visible(); }
+ (BOOL)isMenuBarVisible { return bn_menu_bar_visible(); }
+ (void)setMenuBarVisible:(BOOL)visible { bar_visible = visible; bn_menu_bar_changed(); }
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
- (void)itemChanged:(NSMenuItem *)item {
    bn_menu_changed(self);
}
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
- (BOOL)isAttached { return self.supermenu != nil; }
- (NSMenu *)attachedMenu { return self.highlightedItem.submenu; }
- (void)sizeToFit {}
ASSOC_NUMBER(NSInteger, presentationStyle, setPresentationStyle, 0, integerValue)
ASSOC_NUMBER(NSUserInterfaceLayoutDirection, userInterfaceLayoutDirection, setUserInterfaceLayoutDirection, NSApp.userInterfaceLayoutDirection, integerValue)
/* The items that are on. */
- (NSArray<NSMenuItem *> *)selectedItems {
    return [_items filteredArrayUsingPredicate:[NSPredicate predicateWithBlock:^BOOL(NSMenuItem *i, NSDictionary *b) { return i.state == NSControlStateValueOn; }]];
}
- (void)setSelectedItems:(NSArray<NSMenuItem *> *)selected {
    for (NSMenuItem *item in _items) item.state = [selected containsObject:item] ? NSControlStateValueOn : NSControlStateValueOff;
}
@end

@implementation NSMenuItem {
    BOOL _disabled, _hidden, _separator, _alternate, _header;
    __weak NSMenu *_menu;
    NSEventModifierFlags _mask;
    NSInteger _state;
    NSImage *_image;
    NSString *_toolTip;
}
@synthesize title = _title, attributedTitle = _attributedTitle, action = _action, target = _target,
            keyEquivalent = _keyEquivalent, submenu = _submenu, tag = _tag, representedObject = _representedObject;
+ (NSMenuItem *)separatorItem {
    NSMenuItem *i = [[self alloc] initWithTitle:@"" action:NULL keyEquivalent:@""];
    i->_separator = YES;
    return i;
}
- (instancetype)init { return [self initWithTitle:@"" action:NULL keyEquivalent:@""]; }
- (instancetype)initWithTitle:(NSString *)title action:(SEL)action keyEquivalent:(NSString *)key {
    if ((self = [super init])) {
        _title = [title copy] ?: @"";
        _action = action;
        _keyEquivalent = [key copy] ?: @"";
        _mask = NSEventModifierFlagCommand;
    }
    return self;
}
- (id)copyWithZone:(NSZone *)zone {
    NSMenuItem *c = [[[self class] allocWithZone:zone] initWithTitle:_title ?: @"" action:_action
                                                       keyEquivalent:_keyEquivalent ?: @""];
    c->_attributedTitle = [_attributedTitle copy];
    c->_target = _target;
    c->_mask = _mask;
    c->_state = _state;
    c->_tag = _tag;
    c->_disabled = _disabled;
    c->_hidden = _hidden;
    c->_separator = _separator;
    c->_alternate = _alternate;
    c->_header = _header;
    c.identifier = self.identifier;
    c->_image = _image;
    c.badge = self.badge;
    c->_toolTip = [_toolTip copy];
    c->_representedObject = _representedObject;
    c->_submenu = [_submenu copy];
    return c;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    if (!coder.allowsKeyedCoding) return;
    [coder encodeObject:_title ?: @"" forKey:@"NSTitle"];
    [coder encodeObject:_keyEquivalent ?: @"" forKey:@"NSKeyEquiv"];
    [coder encodeInteger:(NSInteger)_mask forKey:@"NSKeyEquivModMask"];
    [coder encodeInteger:_tag forKey:@"NSTag"];
    [coder encodeInteger:_state forKey:@"NSState"];
    [coder encodeBool:_disabled forKey:@"NSIsDisabled"];
    [coder encodeBool:_hidden forKey:@"NSIsHidden"];
    [coder encodeBool:_separator forKey:@"NSIsSeparator"];
    [coder encodeBool:_alternate forKey:@"NSIsAlternate"];
    if (_toolTip) [coder encodeObject:_toolTip forKey:@"NSToolTip"];
    if (_submenu) [coder encodeObject:_submenu forKey:@"NSSubmenu"];
    if (_representedObject) [coder encodeObject:_representedObject forKey:@"NSRepObject"];
    if (self.identifier) [coder encodeObject:self.identifier forKey:@"NSUserInterfaceItemIdentifier"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    NSString *title = @"";
    NSString *ke = @"";
    if (coder.allowsKeyedCoding) {
        id t = [coder containsValueForKey:@"NSTitle"] ? [coder decodeObjectForKey:@"NSTitle"] : nil;
        if ([t isKindOfClass:[NSString class]]) title = t;
        id k = [coder containsValueForKey:@"NSKeyEquiv"] ? [coder decodeObjectForKey:@"NSKeyEquiv"] : nil;
        if ([k isKindOfClass:[NSString class]]) ke = k;
    }
    if (!(self = [super init])) return nil;
    _title = [title copy];
    _keyEquivalent = [ke copy];
    _mask = NSEventModifierFlagCommand;
    if (!coder.allowsKeyedCoding) return self;
    if ([coder containsValueForKey:@"NSKeyEquivModMask"])
        _mask = (NSEventModifierFlags)[coder decodeIntegerForKey:@"NSKeyEquivModMask"];
    if ([coder containsValueForKey:@"NSTag"]) _tag = [coder decodeIntegerForKey:@"NSTag"];
    if ([coder containsValueForKey:@"NSState"]) _state = [coder decodeIntegerForKey:@"NSState"];
    if ([coder containsValueForKey:@"NSIsDisabled"]) _disabled = [coder decodeBoolForKey:@"NSIsDisabled"];
    if ([coder containsValueForKey:@"NSIsHidden"]) _hidden = [coder decodeBoolForKey:@"NSIsHidden"];
    if ([coder containsValueForKey:@"NSIsSeparator"]) _separator = [coder decodeBoolForKey:@"NSIsSeparator"];
    if ([coder containsValueForKey:@"NSIsAlternate"]) _alternate = [coder decodeBoolForKey:@"NSIsAlternate"];
    if ([coder containsValueForKey:@"NSToolTip"]) _toolTip = [[coder decodeObjectForKey:@"NSToolTip"] copy];
    if ([coder containsValueForKey:@"NSSubmenu"]) {
        id sub = [coder decodeObjectForKey:@"NSSubmenu"];
        if ([sub isKindOfClass:[NSMenu class]]) _submenu = sub;
    }
    id image = [coder decodeObjectForKey:@"NSImage"], attributed = [coder decodeObjectForKey:@"NSAttributedTitle"];
    if ([image isKindOfClass:[NSImage class]]) _image = image;
    if ([attributed isKindOfClass:[NSAttributedString class]]) _attributedTitle = attributed;
    _representedObject = [coder decodeObjectForKey:@"NSRepObject"];
    self.identifier = [coder decodeObjectForKey:@"NSUserInterfaceItemIdentifier"];
    id action = [coder decodeObjectForKey:@"NSAction"];
    /* (a pop-up's items name the pop-up's own private action) */
    if ([action isKindOfClass:[NSString class]] && ![action isEqualToString:@"_popUpItemAction:"]) {
        _action = NSSelectorFromString(action);
        _target = [coder decodeObjectForKey:@"NSTarget"];
    }
    return self;
}
- (NSMenu *)menu { return _menu; }
- (NSString *)title { return _title; }
- (NSAttributedString *)attributedTitle { return _attributedTitle; }
- (NSString *)keyEquivalent { return _keyEquivalent; }
- (NSMenu *)submenu { return _submenu; }
- (void)setTitle:(NSString *)title {
    if ([_title isEqualToString:title]) return;
    _title = [title copy];
    [_menu itemChanged:self];
}
- (void)setAttributedTitle:(NSAttributedString *)title { _attributedTitle = [title copy]; [_menu itemChanged:self]; }
- (void)setKeyEquivalent:(NSString *)key { _keyEquivalent = [key copy]; [_menu itemChanged:self]; }
- (void)_bn_setMenu:(NSMenu *)menu { _menu = menu; }
- (void)setSubmenu:(NSMenu *)submenu {
    if (_submenu.supermenu == _menu) [_submenu _bn_setSupermenu:nil];
    _submenu = submenu;
    if (_menu) [submenu _bn_setSupermenu:_menu];
    [_menu itemChanged:self];
}
- (NSEventModifierFlags)keyEquivalentModifierMask { return _mask; }
- (void)setKeyEquivalentModifierMask:(NSEventModifierFlags)m { _mask = m; [_menu itemChanged:self]; }
- (BOOL)hasSubmenu { return _submenu != nil; }
- (BOOL)isSeparatorItem { return _separator; }
- (NSInteger)state { return _state; }
- (void)setState:(NSInteger)s { if (s != _state) { _state = s; [_menu itemChanged:self]; } }
- (BOOL)isHidden { return _hidden; }
- (void)setHidden:(BOOL)h { if (h != _hidden) { _hidden = h; [_menu itemChanged:self]; } }
- (BOOL)isAlternate { return _alternate; }
- (void)setAlternate:(BOOL)a { _alternate = a; [_menu itemChanged:self]; }
- (NSImage *)image { return _image; }
- (void)setImage:(NSImage *)i { _image = i; [_menu itemChanged:self]; }
/* A menu calls this for an item it takes in or gives up. */
- (void)setMenu:(NSMenu *)menu { _menu = menu; }
- (NSString *)toolTip { return _toolTip; }
- (void)setToolTip:(NSString *)t { _toolTip = [t copy]; }
- (BOOL)isEnabled { return !_disabled; }
- (void)setEnabled:(BOOL)e {
    if (_disabled == !e) return;
    _disabled = !e;
    [_menu itemChanged:self];
}
- (NSView *)view { return assoc(self, &k_view); }
- (void)setView:(NSView *)v { set_assoc(self, &k_view, v); }
- (NSString *)subtitle { return assoc(self, &k_subtitle); }
- (void)setSubtitle:(NSString *)s { set_assoc(self, &k_subtitle, [s copy]); }
- (BOOL)isHighlighted { return [assoc(self, &k_highlighted) boolValue]; }
/* Shortcuts set in System Settings: there are none. */
+ (BOOL)usesUserKeyEquivalents { return NO; }
+ (void)setUsesUserKeyEquivalents:(BOOL)v {}
- (NSString *)userKeyEquivalent { return @""; }
- (NSImage *)onStateImage { return assoc(self, &k_on_image); }
- (void)setOnStateImage:(NSImage *)i { set_assoc(self, &k_on_image, i); }
- (NSImage *)offStateImage { return assoc(self, &k_off_image); }
- (void)setOffStateImage:(NSImage *)i { set_assoc(self, &k_off_image, i); }
- (NSImage *)mixedStateImage { return assoc(self, &k_mixed_image); }
- (void)setMixedStateImage:(NSImage *)i { set_assoc(self, &k_mixed_image, i); }
/* The item whose submenu holds this item. */
- (NSMenuItem *)parentItem {
    NSMenu *m = self.menu, *sup = m.supermenu;
    for (NSMenuItem *i in sup.itemArray)
        if (i.submenu == m) return i;
    return nil;
}
- (BOOL)isHiddenOrHasHiddenAncestor {
    if (self.isHidden) return YES;
    for (NSMenuItem *p = self.parentItem; p; p = p.parentItem)
        if (p.isHidden) return YES;
    return NO;
}
+ (instancetype)sectionHeaderWithTitle:(NSString *)title {
    NSMenuItem *i = [[self alloc] initWithTitle:title action:NULL keyEquivalent:@""];
    i.enabled = NO;
    i->_header = YES;
    return i;
}
- (BOOL)isSectionHeader { return _header; }
ASSOC_PROPERTY(NSUserInterfaceItemIdentifier, identifier, setIdentifier, OBJC_ASSOCIATION_COPY_NONATOMIC)
/* Shortcuts are not changed for the keyboard in use, whatever these say. */
ASSOC_NUMBER(BOOL, allowsAutomaticKeyEquivalentLocalization, setAllowsAutomaticKeyEquivalentLocalization, YES, boolValue)
ASSOC_NUMBER(BOOL, allowsAutomaticKeyEquivalentMirroring, setAllowsAutomaticKeyEquivalentMirroring, YES, boolValue)
- (NSString *)mnemonic { return @""; }
- (NSUInteger)mnemonicLocation { return NSNotFound; }
- (NSInteger)indentationLevel { return [objc_getAssociatedObject(self, @selector(indentationLevel)) integerValue]; }
- (void)setIndentationLevel:(NSInteger)level {
    objc_setAssociatedObject(self, @selector(indentationLevel), @(MAX(0, MIN(level, 15))), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
/* An ampersand marks the letter after it; menus here do not show it. */
- (void)setTitleWithMnemonic:(NSString *)title { self.title = [title stringByReplacingOccurrencesOfString:@"&" withString:@""]; }
- (void)setMnemonicLocation:(NSUInteger)location {}
@end
