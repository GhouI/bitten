/* Bindings keep a view's property and a model's the same: the model's
 * changes are observed and shown, and what the user does to the view is
 * written back. Object, array and tree controllers stand between the two
 * with an order, a filter and a selection of their own. */
#import <AppKit/AppKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <stdlib.h>
#import "AppKitFieldEditor.h"

@interface NSObject (BittenBindingParts)
- (id)transformedValue:(id)value;
- (id)reverseTransformedValue:(id)value;
+ (BOOL)allowsReverseTransformation;
+ (id)valueTransformerForName:(NSString *)name;
- (BOOL)evaluateWithObject:(id)object;
- (NSArray *)sortedArrayUsingDescriptors:(NSArray *)descriptors;
- (void)addItemsWithObjectValues:(NSArray *)values;
- (void)selectItemAtIndex:(NSInteger)index;
- (BOOL)selectSegmentWithTag:(NSInteger)tag;
- (BOOL)selectItemWithTag:(NSInteger)tag;
- (NSInteger)selectedTag;
@end
@interface NSTableView (BittenBinding)
- (void)_bn_setBoundContent:(id)content;
- (NSArray<NSIndexPath *> *)_bn_selectedPaths;
- (void)_bn_selectPaths:(NSArray<NSIndexPath *> *)paths;
@end

@interface BNBinding : NSObject {
  @public
    __weak id owner, observed;
    NSString *name, *path, *watched;    /* watched: the part of path that is observed */
    NSDictionary *options;
    id transformer;
    BOOL busy, watching;
}
@end

@interface NSObject (BittenShowBinding)
- (void)_bn_showBinding:(BNBinding *)b;
@end

static const char kBindings;
static NSMutableDictionary<NSString *, BNBinding *> *bindings_of(id object) { return objc_getAssociatedObject(object, &kBindings); }
/* enabled2, enabled3... go with enabled. */
static NSString *base_name(NSString *name) {
    NSUInteger n = name.length;
    while (n > 1 && [name characterAtIndex:n - 1] >= '0' && [name characterAtIndex:n - 1] <= '9') n--;
    return [name substringToIndex:n];
}

@implementation BNBinding
- (id)modelValue {
    id o = observed, v = nil;
    if (!o) return nil;
    @try {
        v = path.length ? [o valueForKeyPath:path] : o;
    } @catch (NSException *e) {
        if (getenv("BITTEN_NIB_DEBUG")) fprintf(stderr, "bitten: binding %s: %s\n", name.UTF8String, e.reason.UTF8String);
    }
    if (v == [NSNull null]) v = nil;
    return transformer ? [transformer transformedValue:v] : v;
}
/* What to show for no value: a controller may have nothing selected, or
 * things that differ, and an object may not have the property. */
- (id)placeholder {
    id o = observed, own = options[@"NSNullPlaceholder"];
    if (![path hasPrefix:@"selection."] || ![o respondsToSelector:@selector(selectedObjects)]) return own;
    NSString *key = [path substringFromIndex:10];
    NSArray *selected = [o selectedObjects];
    if (!selected.count) return options[@"NSNoSelectionPlaceholder"] ?: own;
    @try {
        id first = [selected[0] valueForKeyPath:key];
        for (id other in selected) {
            id v = [other valueForKeyPath:key];
            if (v != first && ![v isEqual:first]) return options[@"NSMultipleValuesPlaceholder"] ?: own;
        }
    } @catch (NSException *e) {
        return options[@"NSNotApplicablePlaceholder"] ?: own;
    }
    return own;
}
- (void)show {
    id o = owner;
    if (!o || busy) return;
    busy = YES;
    [o _bn_showBinding:self];
    busy = NO;
}
- (void)push:(id)value {
    id o = observed;
    if (!o || busy || !path.length) return;
    if (transformer) {
        if ([[transformer class] respondsToSelector:@selector(allowsReverseTransformation)] &&
            ![[transformer class] allowsReverseTransformation])
            return;
        value = [transformer reverseTransformedValue:value];
    }
    busy = YES;
    @try {
        [o setValue:value forKeyPath:path];
    } @catch (NSException *e) {
        if (getenv("BITTEN_NIB_DEBUG")) fprintf(stderr, "bitten: binding %s: %s\n", name.UTF8String, e.reason.UTF8String);
    }
    busy = NO;
}
- (void)observeValueForKeyPath:(NSString *)p ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    if ([NSThread isMainThread]) [self show];
    else dispatch_async(dispatch_get_main_queue(), ^{ [self show]; });
}
- (void)textChanged:(NSNotification *)n {
    if ([n.name isEqualToString:NSTextDidChangeNotification] && ![options[@"NSContinuouslyUpdatesValue"] boolValue]) return;
    NSTextView *t = n.object;
    [self push:[name isEqualToString:@"attributedString"] ? [t.textStorage copy] : [t.string copy]];
}
- (void)stop {
    if (watching) [observed removeObserver:self forKeyPath:watched];
    watching = NO;
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}
- (void)dealloc { [self stop]; }
@end

/* ---- showing a model's value ---- */

static NSString *text_of(id v) { return [v isKindOfClass:[NSString class]] ? v : [v isKindOfClass:[NSAttributedString class]] ? [v string] : [v description]; }

/* A pop-up's (or combo box's) items: "content" has the objects, and
 * "contentValues" what is shown for them. */
static void show_items(id menu, NSDictionary<NSString *, BNBinding *> *all) {
    NSArray *objects = [all[@"content"] ?: all[@"contentObjects"] modelValue], *shown = [all[@"contentValues"] modelValue];
    if (![objects isKindOfClass:[NSArray class]]) objects = nil;
    if (![shown isKindOfClass:[NSArray class]]) shown = objects;
    [menu removeAllItems];
    NSString *none = (all[@"content"] ?: all[@"contentValues"])->options[@"NSNullPlaceholder"];
    if ([menu isKindOfClass:[NSPopUpButton class]]) {
        NSMenu *m = ((NSPopUpButton *)menu).menu;
        if ([(all[@"content"] ?: all[@"contentValues"])->options[@"NSInsertsNullPlaceholder"] boolValue])
            [m addItem:[[NSMenuItem alloc] initWithTitle:none ?: @"" action:NULL keyEquivalent:@""]];
        for (NSUInteger i = 0; i < shown.count; i++) {
            NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:text_of(shown[i]) ?: @"" action:NULL keyEquivalent:@""];
            item.representedObject = i < objects.count ? objects[i] : shown[i];
            [m addItem:item];
        }
    } else if ([menu respondsToSelector:@selector(addItemsWithObjectValues:)]) {
        [menu addItemsWithObjectValues:shown ?: @[]];
    }
    for (NSString *n in @[ @"selectedObject", @"selectedValue", @"selectedTag", @"selectedIndex" ]) [all[n] show];
}

@implementation NSObject (NSKeyValueBindingCreation)
- (void)_bn_showBinding:(BNBinding *)b {
    NSDictionary<NSString *, BNBinding *> *all = bindings_of(self);
    NSString *name = b->name, *base = base_name(name);
    BOOL enabled = [base isEqualToString:@"enabled"], hidden = [base isEqualToString:@"hidden"], editable = [base isEqualToString:@"editable"];
    if (enabled || hidden || editable) {
        /* All of enabled, enabled2... must allow it; any of hidden, hidden2... hides. */
        BOOL on = !hidden;
        for (NSString *n in all) {
            if (![base_name(n) isEqualToString:base]) continue;
            BOOL one = [[all[n] modelValue] boolValue];
            on = hidden ? on || one : on && one;
        }
        [self setValue:@(on) forKey:base];
        return;
    }
    id v = [b modelValue];
    if ([base isEqualToString:@"displayPatternValue"]) {
        NSString *s = b->options[@"NSDisplayPattern"] ?: @"%{value1}@";
        for (int i = 1; i < 10; i++) {
            BNBinding *part = all[[NSString stringWithFormat:@"displayPatternValue%d", i]];
            if (part) s = [s stringByReplacingOccurrencesOfString:[NSString stringWithFormat:@"%%{value%d}@", i]
                                                       withString:text_of([part modelValue]) ?: @""];
        }
        [(id)self setStringValue:s];
        return;
    }
    if (v) {
        [self setValue:v forKey:name];
    } else if ([name isEqualToString:@"title"]) {
        [(id)self setTitle:[b placeholder] ?: @""];
    } else {
        id setter = [NSString stringWithFormat:@"set%@%@:", [name substringToIndex:1].uppercaseString, [name substringFromIndex:1]];
        SEL set = NSSelectorFromString(setter);
        NSMethodSignature *m = [self respondsToSelector:set] ? [self methodSignatureForSelector:set] : nil;
        const char *type = m ? [m getArgumentTypeAtIndex:2] : "";
        /* colours and fonts keep what they were */
        if (type[0] == '@' && ![name isEqualToString:@"textColor"] && ![name isEqualToString:@"font"]) [self setValue:nil forKey:name];
        else if (m && type[0] != '@') [self setValue:@0 forKey:name];
    }
}
- (NSArray<NSString *> *)exposedBindings { return @[]; }
- (NSDictionary *)infoForBinding:(NSString *)name {
    BNBinding *b = name ? bindings_of(self)[name] : nil;
    id o = b ? b->observed : nil;
    return o ? @{@"NSObservedObject" : o, @"NSObservedKeyPath" : b->path, @"NSOptions" : b->options} : nil;
}
- (void)unbind:(NSString *)name {
    BNBinding *b = name ? bindings_of(self)[name] : nil;
    if (!b) return;
    [b stop];
    [bindings_of(self) removeObjectForKey:name];
}
- (void)bind:(NSString *)name toObject:(id)observable withKeyPath:(NSString *)path options:(NSDictionary *)options {
    if (!name.length || !observable) return;
    [self unbind:name];
    if (!bindings_of(self)) objc_setAssociatedObject(self, &kBindings, [NSMutableDictionary dictionary], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    BNBinding *b = [BNBinding new];
    b->owner = self;
    b->observed = observable;
    b->name = [name copy];
    b->path = [path copy] ?: @"";
    b->options = [options copy] ?: @{};
    id t = options[@"NSValueTransformer"];
    NSString *tn = options[@"NSValueTransformerName"];
    if (![t respondsToSelector:@selector(transformedValue:)]) t = nil;
    if (!t && [tn isKindOfClass:[NSString class]] && tn.length) {
        Class transformers = NSClassFromString(@"NSValueTransformer"), c = NSClassFromString(tn);
        if ([transformers respondsToSelector:@selector(valueTransformerForName:)]) t = [transformers valueTransformerForName:tn];
        if (!t && [c instancesRespondToSelector:@selector(transformedValue:)]) t = [c new];
    }
    b->transformer = t;
    bindings_of(self)[name] = b;
    if (b->path.length) {
        /* an array cannot be observed for a key of what is in it */
        b->watched = [b->path hasPrefix:@"arrangedObjects."] ? @"arrangedObjects" : b->path;
        [observable addObserver:b forKeyPath:b->watched options:0 context:NULL];
        b->watching = YES;
    }
    if ([self isKindOfClass:[NSTextView class]]) {
        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        [nc addObserver:b selector:@selector(textChanged:) name:NSTextDidChangeNotification object:self];
        [nc addObserver:b selector:@selector(textChanged:) name:NSTextDidEndEditingNotification object:self];
    }
    [b show];
}
@end

static void show_value(NSControl *c, BNBinding *b, id v) {
    if ([c isKindOfClass:[NSPathControl class]]) {
        c.objectValue = v;
    } else if ([c isKindOfClass:[NSImageView class]]) {
        ((NSImageView *)c).image = [v isKindOfClass:[NSImage class]] ? v : nil;
    } else if ([c isKindOfClass:[NSButton class]] && ![c isKindOfClass:[NSPopUpButton class]]) {
        ((NSButton *)c).state = [v respondsToSelector:@selector(integerValue)] ? [v integerValue] : NSControlStateValueOff;
    } else if ([c isKindOfClass:[NSTextField class]]) {
        NSString *none = [b placeholder];
        if (!v && [none isKindOfClass:[NSString class]]) ((NSTextField *)c).placeholderString = none;
        c.objectValue = v ?: @"";
    } else if ([c isKindOfClass:[NSTextField class]] || [v isKindOfClass:[NSString class]]) {
        c.objectValue = v;
    } else {
        c.doubleValue = [v respondsToSelector:@selector(doubleValue)] ? [v doubleValue] : 0;
    }
}

@implementation NSControl (BittenBinding)
- (void)_bn_showBinding:(BNBinding *)b {
    NSString *name = b->name;
    NSDictionary *all = bindings_of(self);
    BOOL popup = [self isKindOfClass:[NSPopUpButton class]];
    if ([name isEqualToString:@"value"]) {
        show_value(self, b, [b modelValue]);
    } else if ([name hasPrefix:@"content"] && ![self isKindOfClass:[NSTableView class]]) {
        show_items(self, all);
    } else if ([name isEqualToString:@"selectedTag"]) {
        NSInteger tag = [[b modelValue] integerValue];
        if ([self respondsToSelector:@selector(selectSegmentWithTag:)]) [(id)self selectSegmentWithTag:tag];
        else if ([self respondsToSelector:@selector(selectItemWithTag:)]) [(id)self selectItemWithTag:tag];
        else if ([self isKindOfClass:[NSMatrix class]]) [(NSMatrix *)self selectCellWithTag:tag];
    } else if ([name isEqualToString:@"selectedIndex"]) {
        id v = [b modelValue];
        NSInteger i = v ? [v integerValue] : -1;
        if ([self isKindOfClass:[NSSegmentedControl class]]) ((NSSegmentedControl *)self).selectedSegment = i;
        else if ([self respondsToSelector:@selector(selectItemAtIndex:)]) [(id)self selectItemAtIndex:i];
        else if ([self isKindOfClass:[NSMatrix class]]) {
            NSInteger columns = MAX(1, ((NSMatrix *)self).numberOfColumns);
            [(NSMatrix *)self selectCellAtRow:i < 0 ? -1 : i / columns column:i < 0 ? -1 : i % columns];
        }
    } else if (popup && ([name isEqualToString:@"selectedValue"] || [name isEqualToString:@"selectedObject"])) {
        NSPopUpButton *p = (NSPopUpButton *)self;
        id v = [b modelValue];
        BOOL title = [name isEqualToString:@"selectedValue"];
        NSInteger found = -1;
        if (title && !v) {
            /* The item put in for no value, or the one the placeholder names. */
            BNBinding *content = bindings_of(self)[@"content"] ?: bindings_of(self)[@"contentValues"];
            if (content && [content->options[@"NSInsertsNullPlaceholder"] boolValue]) found = p.numberOfItems ? 0 : -1;
            else v = b->options[@"NSNullPlaceholder"];
        }
        for (NSInteger i = 0; i < p.numberOfItems && found < 0; i++) {
            NSMenuItem *item = [p itemAtIndex:i];
            if (title ? v && [item.title isEqualToString:text_of(v)] : v == item.representedObject || [v isEqual:item.representedObject]) found = i;
        }
        [p selectItemAtIndex:found];
    } else if ([name isEqualToString:@"fontBold"]) {
        NSFontManager *m = [NSFontManager sharedFontManager];
        self.font = [[b modelValue] boolValue] ? [m convertFont:self.font toHaveTrait:NSBoldFontMask]
                                              : [m convertFont:self.font toNotHaveTrait:NSBoldFontMask];
        self.needsDisplay = YES;
    } else {
        [super _bn_showBinding:b];
    }
}
/* The user changed the control: the model hears before its action goes out. */
- (void)_bn_pushBindings {
    NSDictionary<NSString *, BNBinding *> *all = bindings_of(self);
    if (!all.count) return;
    BNBinding *b;
    BOOL text = [self isKindOfClass:[NSTextField class]], popup = [self isKindOfClass:[NSPopUpButton class]];
    if ((b = all[@"value"])) {
        id v;
        if (text) v = self.stringValue.length || !b->options[@"NSNullPlaceholder"] ? self.objectValue : nil;
        else if ([self isKindOfClass:[NSButton class]] && !popup) v = @(((NSButton *)self).state);
        else if ([self isKindOfClass:[NSImageView class]]) v = ((NSImageView *)self).image;
        else if ([self isKindOfClass:[NSPathControl class]]) v = ((NSPathControl *)self).URL;
        else v = @(self.doubleValue);
        [b push:v];
    }
    if ((b = all[@"selectedTag"]) && [self respondsToSelector:@selector(selectedTag)]) [b push:@([(id)self selectedTag])];
    if ((b = all[@"selectedIndex"]))
        [b push:@([self isKindOfClass:[NSSegmentedControl class]] ? ((NSSegmentedControl *)self).selectedSegment
                  : popup ? ((NSPopUpButton *)self).indexOfSelectedItem
                  : [self isKindOfClass:[NSMatrix class]] ? ((NSMatrix *)self).selectedRow * ((NSMatrix *)self).numberOfColumns +
                                                                ((NSMatrix *)self).selectedColumn
                  : self.integerValue)];
    if (popup && (b = all[@"selectedValue"])) [b push:((NSPopUpButton *)self).titleOfSelectedItem];
    if (popup && (b = all[@"selectedObject"])) [b push:((NSPopUpButton *)self).selectedItem.representedObject];
}
- (BOOL)_bn_updatesContinuously {
    BNBinding *b = bindings_of(self)[@"value"];
    return b && [b->options[@"NSContinuouslyUpdatesValue"] boolValue];
}
@end

/* A nib may bind the cell of a control; that binds the control. A cell on its
 * own, as a table column's is, shows the value itself. */
@implementation NSCell (BittenBinding)
- (NSControl *)_bn_boundControl {
    NSView *v = self.controlView;
    return [v isKindOfClass:[NSControl class]] && ((NSControl *)v).cell == self ? (NSControl *)v : nil;
}
- (void)bind:(NSString *)name toObject:(id)observable withKeyPath:(NSString *)path options:(NSDictionary *)options {
    NSControl *c = [self _bn_boundControl];
    if (c) [c bind:name toObject:observable withKeyPath:path options:options];
    else [super bind:name toObject:observable withKeyPath:path options:options];
}
- (void)unbind:(NSString *)name {
    [[self _bn_boundControl] unbind:name];
    [super unbind:name];
}
- (NSDictionary *)infoForBinding:(NSString *)name { return [super infoForBinding:name] ?: [[self _bn_boundControl] infoForBinding:name]; }
- (void)_bn_showBinding:(BNBinding *)b {
    if ([b->name isEqualToString:@"value"]) self.objectValue = [b modelValue];
    else [super _bn_showBinding:b];
}
@end

@implementation NSTextView (BittenBinding)
- (void)_bn_showBinding:(BNBinding *)b {
    id v = [b modelValue];
    if ([b->name isEqualToString:@"attributedString"] || ([b->name isEqualToString:@"value"] && [v isKindOfClass:[NSAttributedString class]])) {
        [self.textStorage setAttributedString:v ?: [[NSAttributedString alloc] initWithString:@""]];
        self.needsDisplay = YES;
    } else if ([b->name isEqualToString:@"value"]) {
        if (![self.string isEqualToString:text_of(v) ?: @""]) self.string = text_of(v) ?: @"";
    } else {
        [super _bn_showBinding:b];
    }
}
@end

@implementation NSTabView (BittenBinding)
- (void)_bn_pushSelection {
    NSDictionary<NSString *, BNBinding *> *all = bindings_of(self);
    [all[@"selectedIndex"] push:@([self indexOfTabViewItem:self.selectedTabViewItem])];
    [all[@"selectedIdentifier"] push:self.selectedTabViewItem.identifier];
    [all[@"selectedLabel"] push:self.selectedTabViewItem.label];
}
- (void)_bn_showBinding:(BNBinding *)b {
    if ([b->name isEqualToString:@"selectedIndex"]) [self selectTabViewItemAtIndex:[[b modelValue] integerValue]];
    else if ([b->name isEqualToString:@"selectedIdentifier"]) [self selectTabViewItemWithIdentifier:[b modelValue]];
    else [super _bn_showBinding:b];
}
@end

/* ---- tables ---- */

@implementation NSTableColumn (BittenBinding)
/* What a column shows of each object, when it is bound. */
- (NSString *)_bn_boundPath {
    BNBinding *b = bindings_of(self)[@"value"];
    if (!b) return nil;
    return [b->path hasPrefix:@"arrangedObjects."] ? [b->path substringFromIndex:16] : @"self";
}
- (id)_bn_boundValueOf:(id)object {
    BNBinding *b = bindings_of(self)[@"value"];
    id v = [object valueForKeyPath:[self _bn_boundPath]];
    return b->transformer ? [b->transformer transformedValue:v] : v;
}
- (id)_bn_boundContent {
    BNBinding *b = bindings_of(self)[@"value"];
    if (!b) return nil;
    return [b->path hasPrefix:@"arrangedObjects"] ? [b->observed valueForKey:@"arrangedObjects"] : nil;
}
- (void)_bn_showBinding:(BNBinding *)b {
    if (![b->name isEqualToString:@"value"]) {
        [super _bn_showBinding:b];
        return;
    }
    NSTableView *t = self.tableView;
    if (!bindings_of(t)[@"content"]) [t _bn_setBoundContent:[self _bn_boundContent]];
}
@end

@implementation NSTableView (BittenShowBinding)
- (void)_bn_showBinding:(BNBinding *)b {
    if ([b->name isEqualToString:@"content"]) {
        [self _bn_setBoundContent:[b modelValue]];
        for (NSString *n in @[ @"selectionIndexes", @"selectionIndexPaths" ]) [bindings_of(self)[n] show];
    } else if ([b->name isEqualToString:@"selectionIndexes"]) {
        [self selectRowIndexes:[b modelValue] ?: [NSIndexSet indexSet] byExtendingSelection:NO];
    } else if ([b->name isEqualToString:@"selectionIndexPaths"]) {
        [self _bn_selectPaths:[b modelValue] ?: @[]];
    } else if ([b->name isEqualToString:@"sortDescriptors"]) {
        self.sortDescriptors = [b modelValue] ?: @[];
    } else {
        [super _bn_showBinding:b];
    }
}
- (void)_bn_pushSelection {
    NSDictionary<NSString *, BNBinding *> *all = bindings_of(self);
    if (!all.count) return;
    [all[@"selectionIndexes"] push:self.selectedRowIndexes];
    if (all[@"selectionIndexPaths"]) [all[@"selectionIndexPaths"] push:[self _bn_selectedPaths]];
}
- (void)_bn_pushSorting { [bindings_of(self)[@"sortDescriptors"] push:self.sortDescriptors]; }
@end

/* ---- controllers ---- */

@implementation NSController {
    NSHashTable *_editors;
}
- (instancetype)initWithCoder:(NSCoder *)c { return [self init]; }
- (void)objectDidBeginEditing:(id)e {
    if (!_editors) _editors = [NSHashTable weakObjectsHashTable];
    if (e) [_editors addObject:e];
}
- (void)objectDidEndEditing:(id)e {
    if (e) [_editors removeObject:e];
}
- (BOOL)isEditing { return _editors.allObjects.count > 0; }
- (void)discardEditing {
    for (id e in _editors.allObjects) [e discardEditing];
    [_editors removeAllObjects];
}
- (BOOL)commitEditing {
    for (id e in _editors.allObjects)
        if (![e commitEditing]) return NO;
    [_editors removeAllObjects];
    return YES;
}
@end

static void change(id object, NSArray<NSString *> *keys, void (^block)(void)) {
    for (NSString *k in keys) [object willChangeValueForKey:k];
    block();
    for (NSString *k in keys.reverseObjectEnumerator) [object didChangeValueForKey:k];
}

/* Several selected objects as one: a value they share, or none. */
@interface BNSelection : NSObject {
  @public
    NSArray *objects;
}
@end
@implementation BNSelection
- (id)valueForKey:(NSString *)key {
    id v = [objects.firstObject valueForKey:key];
    for (id o in objects) {
        id other = [o valueForKey:key];
        if (other != v && ![other isEqual:v]) return nil;
    }
    return v;
}
- (void)setValue:(id)v forKey:(NSString *)key {
    change(self, @[ key ], ^{ for (id o in self->objects) [o setValue:v forKey:key]; });
}
@end
static id selection_of(NSArray *objects) {
    if (objects.count < 2) return objects.firstObject;
    BNSelection *s = [BNSelection new];
    s->objects = objects;
    return s;
}

@interface NSObjectController ()
- (void)_bn_contentChanged;
- (void)_bn_setContent:(id)content;
- (void)_bn_pushContent;
@end

@implementation NSObjectController {
    id _content;
    Class _objectClass;
}
@synthesize automaticallyPreparesContent = _automaticallyPreparesContent, editable = _editable;
- (instancetype)init { return [self initWithContent:nil]; }
- (instancetype)initWithContent:(id)content {
    if ((self = [super init])) {
        _editable = YES;
        _objectClass = [NSMutableDictionary class];
        if (content) self.content = content;
    }
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super initWithCoder:c])) return nil;
    NSString *name = [c decodeObjectForKey:@"NSObjectClassName"];
    Class k = [name isKindOfClass:[NSString class]] ? NSClassFromString(name) : Nil;
    if (k) _objectClass = k;
    _editable = [c decodeBoolForKey:@"NSEditable"];
    _automaticallyPreparesContent = [c decodeBoolForKey:@"NSAutomaticallyPreparesContent"];
    return self;
}
- (void)awakeFromNib {
    [super awakeFromNib];
    if (_automaticallyPreparesContent && !_content) [self prepareContent];
}
- (Class)objectClass { return _objectClass; }
- (void)setObjectClass:(Class)c { _objectClass = c; }
- (NSArray *)_bn_keys { return @[ @"content", @"selection", @"selectedObjects", @"canRemove" ]; }
- (id)content { return _content; }
- (void)_bn_setContent:(id)content { _content = content; }
- (void)setContent:(id)content {
    change(self, self._bn_keys, ^{
        [self _bn_setContent:content];
        [self _bn_contentChanged];
    });
}
- (void)_bn_contentChanged {}
- (void)_bn_pushContent {
    NSDictionary<NSString *, BNBinding *> *all = bindings_of(self);
    BNBinding *b = all[@"contentArray"] ?: all[@"contentObject"] ?: all[@"content"];
    [b push:_content];
}
- (void)_bn_showBinding:(BNBinding *)b {
    if ([b->name hasPrefix:@"content"]) self.content = [b modelValue];
    else [super _bn_showBinding:b];
}
- (NSArray *)selectedObjects { return _content ? @[ _content ] : @[]; }
- (id)selection { return selection_of(self.selectedObjects); }
- (id)newObject { return [_objectClass new]; }
- (void)prepareContent { self.content = [self newObject]; }
- (BOOL)canAdd { return _editable; }
- (BOOL)canRemove { return _editable && self.selectedObjects.count > 0; }
- (void)addObject:(id)o {
    self.content = o;
    [self _bn_pushContent];
}
- (void)removeObject:(id)o {
    if (o != _content) return;
    self.content = nil;
    [self _bn_pushContent];
}
- (void)add:(id)sender { [self addObject:[self newObject]]; }
- (void)remove:(id)sender {
    if (_content) [self removeObject:_content];
}
@end

@implementation NSArrayController {
    NSArray *_arranged, *_sort;
    NSMutableIndexSet *_selection;
    id _filter;
}
@synthesize avoidsEmptySelection = _avoidsEmptySelection, preservesSelection = _preservesSelection,
            selectsInsertedObjects = _selectsInsertedObjects, clearsFilterPredicateOnInsertion = _clearsFilterPredicateOnInsertion,
            automaticallyRearrangesObjects = _automaticallyRearrangesObjects,
            alwaysUsesMultipleValuesMarker = _alwaysUsesMultipleValuesMarker;
- (instancetype)initWithContent:(id)content {
    _avoidsEmptySelection = _preservesSelection = _selectsInsertedObjects = _clearsFilterPredicateOnInsertion = YES;
    _arranged = @[];
    _selection = [NSMutableIndexSet indexSet];
    return [super initWithContent:content];
}
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super initWithCoder:c])) return nil;
    _avoidsEmptySelection = [c decodeBoolForKey:@"NSAvoidsEmptySelection"];
    _preservesSelection = [c decodeBoolForKey:@"NSPreservesSelection"];
    _selectsInsertedObjects = [c decodeBoolForKey:@"NSSelectsInsertedObjects"];
    _clearsFilterPredicateOnInsertion = [c decodeBoolForKey:@"NSClearsFilterPredicateOnInsertion"];
    return self;
}
- (NSArray *)_bn_keys {
    return @[ @"content", @"arrangedObjects", @"selectionIndexes", @"selectionIndex", @"selectedObjects", @"selection", @"canRemove",
              @"canSelectNext", @"canSelectPrevious" ];
}
- (NSArray *)_bn_selectionKeys {
    return @[ @"selectionIndexes", @"selectionIndex", @"selectedObjects", @"selection", @"canRemove", @"canSelectNext", @"canSelectPrevious" ];
}
- (NSArray *)_bn_objects {
    id c = self.content;
    return [c isKindOfClass:[NSArray class]] ? c : [c isKindOfClass:[NSSet class]] ? [c allObjects] : c ? @[ c ] : @[];
}
- (id)arrangedObjects { return _arranged; }
- (NSArray *)arrangeObjects:(NSArray *)objects {
    NSArray *shown = [objects copy];
    if (_filter) {
        NSMutableArray *kept = [NSMutableArray array];
        for (id o in objects)
            if ([_filter evaluateWithObject:o]) [kept addObject:o];
        shown = kept;
    }
    return _sort.count ? [shown sortedArrayUsingDescriptors:_sort] : shown;
}
- (void)_bn_arrangeSelecting:(NSArray *)objects {
    _arranged = [self arrangeObjects:self._bn_objects] ?: @[];
    NSMutableIndexSet *set = [NSMutableIndexSet indexSet];
    for (id o in objects) {
        NSUInteger i = [_arranged indexOfObjectIdenticalTo:o];
        if (i != NSNotFound) [set addIndex:i];
    }
    if (!set.count && _avoidsEmptySelection && _arranged.count) [set addIndex:0];
    _selection = set;
}
- (void)_bn_contentChanged { [self _bn_arrangeSelecting:_preservesSelection ? self.selectedObjects : @[]]; }
- (void)rearrangeObjects { change(self, self._bn_keys, ^{ [self _bn_contentChanged]; }); }
- (NSArray *)sortDescriptors { return _sort ?: @[]; }
- (void)setSortDescriptors:(NSArray *)s {
    _sort = [s copy];
    [self rearrangeObjects];
}
- (id)filterPredicate { return _filter; }
- (void)setFilterPredicate:(id)p {
    _filter = p;
    [self rearrangeObjects];
}

- (NSIndexSet *)selectionIndexes { return [_selection copy]; }
- (NSUInteger)selectionIndex { return _selection.firstIndex; }
- (NSArray *)selectedObjects {
    NSMutableArray *a = [NSMutableArray array];
    [_selection enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
        if (i < self->_arranged.count) [a addObject:self->_arranged[i]];
    }];
    return a;
}
- (BOOL)setSelectionIndexes:(NSIndexSet *)indexes {
    NSMutableIndexSet *set = [NSMutableIndexSet indexSet];
    [indexes enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
        if (i < self->_arranged.count) [set addIndex:i];
    }];
    if (!set.count && _avoidsEmptySelection && _arranged.count) [set addIndex:_selection.count ? MIN(_selection.firstIndex, _arranged.count - 1) : 0];
    if ([set isEqual:_selection]) return NO;
    change(self, self._bn_selectionKeys, ^{ self->_selection = set; });
    return YES;
}
- (BOOL)setSelectionIndex:(NSUInteger)i {
    return [self setSelectionIndexes:i == NSNotFound ? [NSIndexSet indexSet] : [NSIndexSet indexSetWithIndex:i]];
}
- (BOOL)addSelectionIndexes:(NSIndexSet *)i {
    NSMutableIndexSet *set = [_selection mutableCopy];
    [set addIndexes:i];
    return [self setSelectionIndexes:set];
}
- (BOOL)removeSelectionIndexes:(NSIndexSet *)i {
    NSMutableIndexSet *set = [_selection mutableCopy];
    [set removeIndexes:i];
    return [self setSelectionIndexes:set];
}
- (NSIndexSet *)_bn_indexesOf:(NSArray *)objects {
    NSMutableIndexSet *set = [NSMutableIndexSet indexSet];
    for (id o in objects) {
        NSUInteger i = [_arranged indexOfObject:o];
        if (i != NSNotFound) [set addIndex:i];
    }
    return set;
}
- (BOOL)setSelectedObjects:(NSArray *)o { return [self setSelectionIndexes:[self _bn_indexesOf:o]]; }
- (BOOL)addSelectedObjects:(NSArray *)o { return [self addSelectionIndexes:[self _bn_indexesOf:o]]; }
- (BOOL)removeSelectedObjects:(NSArray *)o { return [self removeSelectionIndexes:[self _bn_indexesOf:o]]; }
- (BOOL)canInsert { return self.isEditable; }
- (BOOL)canSelectNext { return _selection.count && _selection.lastIndex + 1 < _arranged.count; }
- (BOOL)canSelectPrevious { return _selection.count && _selection.firstIndex > 0; }
- (void)selectNext:(id)s {
    if (self.canSelectNext) [self setSelectionIndex:_selection.lastIndex + 1];
}
- (void)selectPrevious:(id)s {
    if (self.canSelectPrevious) [self setSelectionIndex:_selection.firstIndex - 1];
}

/* The content after a change, shown here and written to what it is bound to. */
- (void)_bn_replace:(NSArray *)objects selecting:(NSArray *)selected {
    change(self, self._bn_keys, ^{
        [self _bn_setContent:[objects mutableCopy]];
        [self _bn_arrangeSelecting:selected];
    });
    [self _bn_pushContent];
}
- (void)insertObjects:(NSArray *)objects atArrangedObjectIndexes:(NSIndexSet *)indexes {
    if (!objects.count) return;
    if (_filter && _clearsFilterPredicateOnInsertion) {
        _filter = nil;
        [self rearrangeObjects];
    }
    NSMutableArray *all = [self._bn_objects mutableCopy], *shown = [_arranged mutableCopy];
    __block NSUInteger n = 0;
    [indexes enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
        if (n >= objects.count) return;
        /* before what is there now, wherever that is in the content */
        NSUInteger at = i < shown.count ? [all indexOfObjectIdenticalTo:shown[i]] : all.count;
        [all insertObject:objects[n] atIndex:at == NSNotFound ? all.count : at];
        [shown insertObject:objects[n++] atIndex:MIN(i, shown.count)];
    }];
    [self _bn_replace:all selecting:_selectsInsertedObjects ? objects : self.selectedObjects];
}
- (void)insertObject:(id)o atArrangedObjectIndex:(NSUInteger)i {
    if (o) [self insertObjects:@[ o ] atArrangedObjectIndexes:[NSIndexSet indexSetWithIndex:i]];
}
- (void)addObjects:(NSArray *)objects {
    [self insertObjects:objects
        atArrangedObjectIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(_arranged.count, objects.count)]];
}
- (void)addObject:(id)o {
    if (o) [self addObjects:@[ o ]];
}
- (void)removeObjects:(NSArray *)objects {
    NSMutableArray *all = [self._bn_objects mutableCopy], *selected = [self.selectedObjects mutableCopy];
    NSUInteger at = _selection.firstIndex;
    for (id o in objects) {
        [all removeObjectIdenticalTo:o];
        [selected removeObjectIdenticalTo:o];
    }
    [self _bn_replace:all selecting:selected];
    if (!selected.count && _avoidsEmptySelection && at != NSNotFound && _arranged.count) [self setSelectionIndex:MIN(at, _arranged.count - 1)];
}
- (void)removeObject:(id)o {
    if (o) [self removeObjects:@[ o ]];
}
- (void)removeObjectsAtArrangedObjectIndexes:(NSIndexSet *)indexes {
    NSMutableArray *a = [NSMutableArray array];
    [indexes enumerateIndexesUsingBlock:^(NSUInteger i, BOOL *stop) {
        if (i < self->_arranged.count) [a addObject:self->_arranged[i]];
    }];
    [self removeObjects:a];
}
- (void)removeObjectAtArrangedObjectIndex:(NSUInteger)i { [self removeObjectsAtArrangedObjectIndexes:[NSIndexSet indexSetWithIndex:i]]; }
- (void)insert:(id)sender {
    [self insertObject:[self newObject] atArrangedObjectIndex:_selection.count ? _selection.firstIndex : _arranged.count];
}
- (void)remove:(id)sender { [self removeObjectsAtArrangedObjectIndexes:_selection]; }
- (void)prepareContent { self.content = [NSMutableArray array]; }
@end

/* ---- trees ---- */

@implementation NSTreeNode {
    @public
    NSMutableArray<NSTreeNode *> *_children;
    __weak NSTreeNode *_parent;
    BOOL _isLeaf;
}
@synthesize representedObject = _representedObject;
+ (instancetype)treeNodeWithRepresentedObject:(id)o { return [[self alloc] initWithRepresentedObject:o]; }
- (instancetype)initWithRepresentedObject:(id)o {
    if ((self = [super init])) {
        _representedObject = o;
        _children = [NSMutableArray array];
    }
    return self;
}
- (NSArray *)childNodes { return [_children copy]; }
- (NSMutableArray *)mutableChildNodes { return _children; }
- (NSTreeNode *)parentNode { return _parent; }
- (BOOL)isLeaf { return _isLeaf || !_children.count; }
- (NSIndexPath *)indexPath {
    NSMutableArray<NSNumber *> *steps = [NSMutableArray array];
    for (NSTreeNode *n = self, *p = _parent; p; n = p, p = p->_parent) [steps insertObject:@([p->_children indexOfObjectIdenticalTo:n]) atIndex:0];
    NSIndexPath *path = [NSIndexPath new];
    for (NSNumber *s in steps) path = [path indexPathByAddingIndex:s.unsignedIntegerValue];
    return path;
}
- (NSTreeNode *)descendantNodeAtIndexPath:(NSIndexPath *)path {
    NSTreeNode *n = self;
    for (NSUInteger i = 0; i < path.length; i++) {
        NSUInteger at = [path indexAtPosition:i];
        if (at >= n->_children.count) return nil;
        n = n->_children[at];
    }
    return n;
}
@end

@implementation NSTreeController {
    NSTreeNode *_root;
    NSMapTable *_nodes;                 /* the node made for each object, kept as the tree changes */
    NSArray<NSTreeNode *> *_selected;
    NSMutableArray *_watched;           /* the objects whose children are observed */
    NSArray *_sort;
    BOOL _changing;
}
@synthesize childrenKeyPath = _childrenKeyPath, countKeyPath = _countKeyPath, leafKeyPath = _leafKeyPath,
            avoidsEmptySelection = _avoidsEmptySelection, preservesSelection = _preservesSelection,
            selectsInsertedObjects = _selectsInsertedObjects, alwaysUsesMultipleValuesMarker = _alwaysUsesMultipleValuesMarker;
- (instancetype)initWithContent:(id)content {
    _avoidsEmptySelection = _preservesSelection = _selectsInsertedObjects = YES;
    _root = [NSTreeNode treeNodeWithRepresentedObject:nil];
    _selected = @[];
    return [super initWithContent:content];
}
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super initWithCoder:c])) return nil;
    _avoidsEmptySelection = [c decodeBoolForKey:@"NSAvoidsEmptySelection"];
    _preservesSelection = [c decodeBoolForKey:@"NSPreservesSelection"];
    _selectsInsertedObjects = [c decodeBoolForKey:@"NSSelectsInsertedObjects"];
    _childrenKeyPath = [[c decodeObjectForKey:@"NSTreeContentChildrenKey"] copy];
    _countKeyPath = [[c decodeObjectForKey:@"NSTreeContentCountKey"] copy];
    _leafKeyPath = [[c decodeObjectForKey:@"NSTreeContentLeafKey"] copy];
    return self;
}
- (void)dealloc { [self _bn_unwatch]; }
- (NSArray *)_bn_selectionKeys { return @[ @"selectionIndexPaths", @"selectionIndexPath", @"selectedObjects", @"selectedNodes", @"selection", @"canRemove" ]; }
- (NSArray *)_bn_keys { return [@[ @"content", @"arrangedObjects" ] arrayByAddingObjectsFromArray:self._bn_selectionKeys]; }
- (void)_bn_unwatch {
    for (id o in _watched) [o removeObserver:self forKeyPath:_childrenKeyPath];
    _watched = nil;
}
- (void)_bn_fill:(NSTreeNode *)parent with:(id)objects old:(NSMapTable *)old depth:(int)depth {
    [parent->_children removeAllObjects];
    if ([objects isKindOfClass:[NSSet class]]) objects = [objects allObjects];
    if (![objects isKindOfClass:[NSArray class]] || depth > 200) return;
    if (_sort.count) objects = [objects sortedArrayUsingDescriptors:_sort];
    for (id o in objects) {
        NSTreeNode *n = [old objectForKey:o];
        if (!n || [_nodes objectForKey:o]) n = [NSTreeNode treeNodeWithRepresentedObject:o];
        [_nodes setObject:n forKey:o];
        n->_parent = parent;
        n->_isLeaf = _leafKeyPath.length && [[o valueForKeyPath:_leafKeyPath] boolValue];
        [parent->_children addObject:n];
        if (_childrenKeyPath.length) {
            [o addObserver:self forKeyPath:_childrenKeyPath options:0 context:NULL];
            [_watched addObject:o];
            [self _bn_fill:n with:n->_isLeaf ? nil : [o valueForKeyPath:_childrenKeyPath] old:old depth:depth + 1];
        }
    }
}
- (void)_bn_contentChanged {
    NSArray<NSTreeNode *> *before = _preservesSelection ? _selected : @[];
    NSMapTable *old = _nodes;
    [self _bn_unwatch];
    _watched = [NSMutableArray array];
    _nodes = [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsObjectPointerPersonality valueOptions:NSPointerFunctionsStrongMemory];
    id c = self.content;
    [self _bn_fill:_root with:!c || [c isKindOfClass:[NSArray class]] || [c isKindOfClass:[NSSet class]] ? c : @[ c ] old:old depth:0];
    NSMutableArray *kept = [NSMutableArray array];
    for (NSTreeNode *n in before)
        if ([_nodes objectForKey:n.representedObject] == n) [kept addObject:n];
    if (!kept.count && _avoidsEmptySelection && _root->_children.count) [kept addObject:_root->_children[0]];
    _selected = kept;
}
- (void)observeValueForKeyPath:(NSString *)p ofObject:(id)o change:(NSDictionary *)c context:(void *)x {
    if (!_changing) [self rearrangeObjects];
}
- (void)rearrangeObjects { change(self, self._bn_keys, ^{ [self _bn_contentChanged]; }); }
- (NSTreeNode *)arrangedObjects { return _root; }
- (NSArray *)sortDescriptors { return _sort ?: @[]; }
- (void)setSortDescriptors:(NSArray *)s {
    _sort = [s copy];
    [self rearrangeObjects];
}
- (NSArray *)selectedNodes { return _selected; }
- (NSArray *)selectedObjects {
    NSMutableArray *a = [NSMutableArray array];
    for (NSTreeNode *n in _selected) [a addObject:n.representedObject];
    return a;
}
- (NSArray *)selectionIndexPaths {
    NSMutableArray *a = [NSMutableArray array];
    for (NSTreeNode *n in _selected) [a addObject:n.indexPath];
    return a;
}
- (NSIndexPath *)selectionIndexPath { return _selected.firstObject.indexPath; }
- (BOOL)setSelectionIndexPaths:(NSArray *)paths {
    NSMutableArray *nodes = [NSMutableArray array];
    for (NSIndexPath *p in paths) {
        NSTreeNode *n = p.length ? [_root descendantNodeAtIndexPath:p] : nil;
        if (n) [nodes addObject:n];
    }
    if (!nodes.count && _avoidsEmptySelection && _root->_children.count) [nodes addObject:_selected.firstObject ?: _root->_children[0]];
    if ([nodes isEqualToArray:_selected]) return NO;
    change(self, self._bn_selectionKeys, ^{ self->_selected = nodes; });
    return YES;
}
- (BOOL)setSelectionIndexPath:(NSIndexPath *)p { return [self setSelectionIndexPaths:p ? @[ p ] : @[]]; }

/* Changes the children of a node's object (or the content), by the
 * object's own insert and remove methods when it has them. */
- (void)_bn_edit:(NSTreeNode *)parent at:(NSUInteger)i insert:(id)o {
    id owner = parent.representedObject;
    NSArray *now = owner ? [owner valueForKeyPath:_childrenKeyPath] : self.content;
    if (![now isKindOfClass:[NSArray class]]) now = @[];
    i = MIN(i, now.count);
    if (!o && i >= now.count) return;
    _changing = YES;
    if (owner) {
        NSString *k = [[_childrenKeyPath substringToIndex:1].uppercaseString stringByAppendingString:[_childrenKeyPath substringFromIndex:1]];
        SEL insert = NSSelectorFromString([NSString stringWithFormat:@"insertObject:in%@AtIndex:", k]);
        SEL remove = NSSelectorFromString([NSString stringWithFormat:@"removeObjectFrom%@AtIndex:", k]);
        if (o && [owner respondsToSelector:insert]) {
            ((void (*)(id, SEL, id, NSUInteger))objc_msgSend)(owner, insert, o, i);
        } else if (!o && [owner respondsToSelector:remove]) {
            ((void (*)(id, SEL, NSUInteger))objc_msgSend)(owner, remove, i);
        } else {
            NSMutableArray *a = [now mutableCopy];
            if (o) [a insertObject:o atIndex:i];
            else [a removeObjectAtIndex:i];
            [owner setValue:a forKeyPath:_childrenKeyPath];
        }
    } else {
        NSMutableArray *a = [now mutableCopy];
        if (o) [a insertObject:o atIndex:i];
        else [a removeObjectAtIndex:i];
        [self _bn_setContent:a];
        [self _bn_pushContent];
    }
    _changing = NO;
}
static NSIndexPath *parent_path(NSIndexPath *p) { return p.length > 1 ? [p indexPathByRemovingLastIndex] : [NSIndexPath new]; }
- (void)insertObject:(id)o atArrangedObjectIndexPath:(NSIndexPath *)p {
    NSTreeNode *parent = p.length ? [_root descendantNodeAtIndexPath:parent_path(p)] : nil;
    if (!o || !parent) return;
    [self _bn_edit:parent at:[p indexAtPosition:p.length - 1] insert:o];
    [self rearrangeObjects];
    NSTreeNode *n = [_nodes objectForKey:o];
    if (_selectsInsertedObjects && n) [self setSelectionIndexPath:n.indexPath];
}
- (void)insertObjects:(NSArray *)o atArrangedObjectIndexPaths:(NSArray<NSIndexPath *> *)p {
    for (NSUInteger i = 0; i < MIN(o.count, p.count); i++) [self insertObject:o[i] atArrangedObjectIndexPath:p[i]];
}
- (void)removeObjectsAtArrangedObjectIndexPaths:(NSArray<NSIndexPath *> *)paths {
    for (NSIndexPath *p in [paths sortedArrayUsingSelector:@selector(compare:)].reverseObjectEnumerator) {
        NSTreeNode *parent = p.length ? [_root descendantNodeAtIndexPath:parent_path(p)] : nil;
        if (parent) [self _bn_edit:parent at:[p indexAtPosition:p.length - 1] insert:nil];
    }
    [self rearrangeObjects];
}
- (void)removeObjectAtArrangedObjectIndexPath:(NSIndexPath *)p { [self removeObjectsAtArrangedObjectIndexPaths:@[ p ]]; }
- (void)moveNode:(NSTreeNode *)node toIndexPath:(NSIndexPath *)to {
    NSIndexPath *from = node.indexPath;
    NSTreeNode *target = to.length ? [_root descendantNodeAtIndexPath:parent_path(to)] : nil, *source = node.parentNode;
    for (NSTreeNode *n = target; n; n = n.parentNode)
        if (n == node) return;
    if (!target || !source || !from.length) return;
    NSUInteger at = [to indexAtPosition:to.length - 1], was = [from indexAtPosition:from.length - 1];
    [self _bn_edit:source at:was insert:nil];
    [self _bn_edit:target at:at insert:node.representedObject];
    [self rearrangeObjects];
}
- (void)moveNodes:(NSArray<NSTreeNode *> *)nodes toIndexPath:(NSIndexPath *)to {
    NSUInteger last = to.length ? [to indexAtPosition:to.length - 1] : 0;
    for (NSTreeNode *n in nodes) [self moveNode:n toIndexPath:[parent_path(to) indexPathByAddingIndex:last++]];
}
- (void)addObject:(id)o { [self insertObject:o atArrangedObjectIndexPath:[NSIndexPath indexPathWithIndex:_root->_children.count]]; }
- (void)addChild:(id)sender {
    NSTreeNode *n = _selected.firstObject ?: _root;
    [self insertObject:[self newObject] atArrangedObjectIndexPath:[n.indexPath indexPathByAddingIndex:n->_children.count]];
}
- (void)remove:(id)sender { [self removeObjectsAtArrangedObjectIndexPaths:self.selectionIndexPaths]; }
- (void)prepareContent { self.content = [NSMutableArray array]; }
@end
