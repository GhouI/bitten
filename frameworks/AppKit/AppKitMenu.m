/* NSMenu and NSMenuItem. Menus on the screen are in AppKitMenuWindow.m. */
#import <AppKit/AppKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <stdlib.h>

@interface NSMenuItem (BittenOwner)
- (void)_bn_setMenu:(NSMenu *)menu;
@end
@interface NSMenu (BittenOwner)
- (void)_bn_setSupermenu:(NSMenu *)menu;
@end

@implementation NSMenu {
    NSMutableArray *_items;
    __weak NSMenu *_supermenu;
}
/* Items know their menu, and submenus the menu holding them. */
- (void)_bn_takeSubview:(NSMenuItem *)item {
    [item _bn_setMenu:self];
    [item.submenu _bn_setSupermenu:self];
}
- (void)_bn_release:(NSMenuItem *)item {
    if (item.menu == self) [item _bn_setMenu:nil];
    if (item.submenu.supermenu == self) [item.submenu _bn_setSupermenu:nil];
}
- (void)_bn_setSupermenu:(NSMenu *)menu { _supermenu = menu; }
@synthesize title = _title;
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
- (BOOL)autoenablesItems { return YES; }
- (void)setAutoenablesItems:(BOOL)a {}
- (void)update {}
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
- (BOOL)performKeyEquivalent:(NSEvent *)event {
    if (event.type != NSEventTypeKeyDown) return NO;
    NSString *key = event.charactersIgnoringModifiers.lowercaseString;
    NSEventModifierFlags mods = event.modifierFlags & bn_shortcut_mask;
    for (NSMenuItem *item in [_items copy]) {
        if (item.submenu && [item.submenu performKeyEquivalent:event]) return YES;
        if (!item.keyEquivalent.length || !item.isEnabled) continue;
        if (item.isHidden && !item.allowsKeyEquivalentWhenHidden) continue;
        NSString *want = item.keyEquivalent;
        NSEventModifierFlags wantMods = item.keyEquivalentModifierMask & bn_shortcut_mask;
        /* An uppercase key equivalent implies shift. */
        if (![want.lowercaseString isEqualToString:want]) wantMods |= NSEventModifierFlagShift;
        if ([want.lowercaseString isEqualToString:key] && wantMods == mods) {
            if (!bn_item_valid(item)) continue;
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
@end

@implementation NSMenuItem {
    BOOL _disabled, _hidden, _separator, _alternate;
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
    c->_image = _image;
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
    id action = [coder decodeObjectForKey:@"NSAction"];
    /* (a pop-up's items name the pop-up's own private action) */
    if ([action isKindOfClass:[NSString class]] && ![action isEqualToString:@"_popUpItemAction:"]) {
        _action = NSSelectorFromString(action);
        _target = [coder decodeObjectForKey:@"NSTarget"];
    }
    return self;
}
- (NSMenu *)menu { return _menu; }
- (void)_bn_setMenu:(NSMenu *)menu { _menu = menu; }
- (void)setSubmenu:(NSMenu *)submenu {
    if (_submenu.supermenu == _menu) [_submenu _bn_setSupermenu:nil];
    _submenu = submenu;
    if (_menu) [submenu _bn_setSupermenu:_menu];
}
- (NSEventModifierFlags)keyEquivalentModifierMask { return _mask; }
- (void)setKeyEquivalentModifierMask:(NSEventModifierFlags)m { _mask = m; }
- (BOOL)hasSubmenu { return _submenu != nil; }
- (BOOL)isSeparatorItem { return _separator; }
- (NSInteger)state { return _state; }
- (void)setState:(NSInteger)s { _state = s; }
- (BOOL)isHidden { return _hidden; }
- (void)setHidden:(BOOL)h { _hidden = h; }
- (BOOL)isAlternate { return _alternate; }
- (void)setAlternate:(BOOL)a { _alternate = a; }
- (NSImage *)image { return _image; }
- (void)setImage:(NSImage *)i { _image = i; }
- (NSString *)toolTip { return _toolTip; }
- (void)setToolTip:(NSString *)t { _toolTip = [t copy]; }
- (BOOL)isEnabled { return !_disabled; }
- (void)setEnabled:(BOOL)e { _disabled = !e; }
@end
