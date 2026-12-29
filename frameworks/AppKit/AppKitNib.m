/* Nib loading: compiled .nib files, storyboard scenes, NSNib and NSBundle's
 * NSNibLoading.
 * Both on-disk forms are read into one table of objects and values
 * (AppKitNibArchive.m). BNNibCoder is an NSCoder over that table: every object
 * in the nib is made by its class's -initWithCoder:, the program's own classes
 * included. Then the nib's connectors (outlets, actions, bindings, tool tips,
 * runtime attributes) are established in order and the objects hear
 * -awakeFromNib. */
#import <AppKit/AppKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#import "AppKitNibArchive.h"
#import "AppKitNibCoder.h"
#import "AppKitLayoutPrivate.h"

static void bn_set_outlet(id target, NSString *label, id value) {
    if (!target || !label.length || !value) return;
    /* Try standard setter set<Label>: first, then KVC setValue:forKey:. */
    NSString *cap = [[[label substringToIndex:1] uppercaseString] stringByAppendingString:[label substringFromIndex:1]];
    SEL setter = NSSelectorFromString([NSString stringWithFormat:@"set%@:", cap]);
    if ([target respondsToSelector:setter]) {
        ((void (*)(id, SEL, id))objc_msgSend)(target, setter, value);
        return;
    }
    Ivar iv = class_getInstanceVariable([target class], label.UTF8String);
    if (!iv) {
        NSString *under = [@"_" stringByAppendingString:label];
        iv = class_getInstanceVariable([target class], under.UTF8String);
    }
    if (iv) {
        object_setIvar(target, iv, value);
        return;
    }
}

/* ---- the coder ---- */

enum { NIB_NEW, NIB_DECODING, NIB_DONE };

@interface BNNibCoder ()
- (instancetype)initWithTable:(struct nib_ctx)table owner:(id)owner;
- (id)objectAtIndex:(uint32_t)idx;
- (BOOL)value:(NSString *)key into:(struct nib_val *)out of:(uint32_t)idx;
- (uint32_t)refForKey:(NSString *)key of:(uint32_t)idx;
@end

/* A table view's cell prototypes are nibs inside the nib. */
@interface NSNib (BittenNibData)
- (instancetype)initWithNibCoder:(NSCoder *)coder bundle:(NSBundle *)bundle;
@end

NSExpression *bn_nib_expression(NSString *name, NSCoder *c); /* AppKitRowTemplate.m */

@implementation BNNibCoder {
    struct nib_ctx _t;
    NSMutableArray *_objects;          /* per object: itself, or NSNull */
    uint8_t *_state;
    NSDictionary<NSString *, NSNumber *> *_keyIndex;
    NSMutableArray *_deferred;         /* view, index in turn */
    uint32_t _current, _root;
    id _owner;
}
- (instancetype)initWithTable:(struct nib_ctx)table owner:(id)owner {
    if (!(self = [super init])) return nil;
    _t = table;
    _owner = owner;
    _root = UINT32_MAX;
    _state = calloc(table.obj_cnt ?: 1, 1);
    _objects = [NSMutableArray arrayWithCapacity:table.obj_cnt];
    for (uint32_t i = 0; i < table.obj_cnt; i++) [_objects addObject:[NSNull null]];
    NSMutableDictionary *ki = [NSMutableDictionary dictionaryWithCapacity:table.keys.count];
    for (NSUInteger i = 0; i < table.keys.count; i++) ki[table.keys[i]] = @(i);
    _keyIndex = ki;
    _deferred = [NSMutableArray array];
    return self;
}
- (void)dealloc {
    free(_state);
    free(_t.objs);
    free(_t.vals);
}

- (NSString *)classNameAtIndex:(uint32_t)idx {
    return idx < _t.obj_cnt && _t.objs[idx].cls_idx < _t.classes.count ? _t.classes[_t.objs[idx].cls_idx] : @"";
}
- (BOOL)value:(NSString *)key into:(struct nib_val *)out of:(uint32_t)idx {
    NSNumber *k = _keyIndex[key];
    if (!k || idx >= _t.obj_cnt) return NO;
    uint32_t start = _t.objs[idx].val_idx, cnt = _t.objs[idx].val_cnt, want = k.unsignedIntValue;
    if (start > _t.val_cnt || cnt > _t.val_cnt - start) return NO;
    for (uint32_t i = start; i < start + cnt; i++) {
        if (_t.vals[i].key_idx != want) continue;
        *out = _t.vals[i];
        return YES;
    }
    return NO;
}
- (uint32_t)refForKey:(NSString *)key of:(uint32_t)idx {
    struct nib_val v;
    return [self value:key into:&v of:idx] && v.type == 10 && v.ref_idx < _t.obj_cnt ? v.ref_idx : UINT32_MAX;
}
- (id)objectForKey:(NSString *)key of:(uint32_t)idx {
    uint32_t saved = _current;
    _current = idx;
    id o = [self decodeObjectForKey:key];
    _current = saved;
    return o;
}
/* An array's (or dictionary's) members, in order. */
- (NSMutableArray *)membersOf:(uint32_t)idx {
    NSMutableArray *a = [NSMutableArray array];
    NSNumber *k = _keyIndex[@"UINibEncoderEmptyKey"];
    if (!k || idx >= _t.obj_cnt) return a;
    uint32_t start = _t.objs[idx].val_idx, cnt = _t.objs[idx].val_cnt;
    if (start > _t.val_cnt || cnt > _t.val_cnt - start) return a;
    for (uint32_t i = start; i < start + cnt; i++) {
        if (_t.vals[i].key_idx != k.unsignedIntValue) continue;
        id o = _t.vals[i].type == 10 ? [self objectAtIndex:_t.vals[i].ref_idx] : nil;
        [a addObject:o ?: [NSNull null]];
    }
    return a;
}
static NSMutableArray *without_nulls(NSMutableArray *a) {
    [a removeObjectIdenticalTo:[NSNull null]];
    return a;
}

- (void)deferLinksOfView:(NSView *)view {
    [_deferred addObject:view];
    [_deferred addObject:@(_current)];
}
- (void)finishDeferredLinks {
    uint32_t saved = _current;
    while (_deferred.count) {
        NSView *view = _deferred[0];
        _current = [_deferred[1] unsignedIntValue];
        [_deferred removeObjectAtIndex:0];
        [_deferred removeObjectAtIndex:0];
        NSArray *guides = [self decodeObjectForKey:@"NSViewLayoutGuides"];
        if ([guides isKindOfClass:[NSArray class]])
            for (id g in guides)
                if ([g isKindOfClass:[NSLayoutGuide class]] && ![g owningView]) [view addLayoutGuide:g];
        NSArray *constraints = [self decodeObjectForKey:@"NSViewConstraints"];
        if ([constraints isKindOfClass:[NSArray class]])
            for (id c in constraints)
                if ([c isKindOfClass:[NSLayoutConstraint class]]) [view addConstraint:c];
        NSView *next = [self decodeObjectForKey:@"NSNextKeyView"];
        if ([next isKindOfClass:[NSView class]]) view.nextKeyView = next;
    }
    _current = saved;
}

/* ---- making objects ---- */

static Class nib_class(NSString *name) {
    if (!name.length) return Nil;
    Class c = NSClassFromString(name);
    if (!c && getenv("BITTEN_NIB_DEBUG")) fprintf(stderr, "bitten: nib: no class %s\n", name.UTF8String);
    return c;
}
static double ascii_numbers(NSData *d, double out[5]) {
    char buf[256];
    NSUInteger n = MIN(d.length, sizeof buf - 1);
    memcpy(buf, d.bytes, n);
    buf[n] = 0;
    int k = 0;
    for (char *p = buf, *e; k < 5; k++, p = e) {
        double v = strtod(p, &e);
        if (e == p) break;
        out[k] = v;
    }
    return k;
}
- (NSData *)bytesForKey:(NSString *)key {
    struct nib_val v;
    if (![self value:key into:&v of:_current]) return nil;
    if (v.type == 8) return [NSData dataWithBytes:v.bytes length:v.blen];
    id o = v.type == 10 ? [self objectAtIndex:v.ref_idx] : nil;
    return [o isKindOfClass:[NSData class]] ? o : nil;
}
- (id)decodeColor {
    double v[5] = {0, 0, 0, 1, 1};
    int space = [self decodeIntForKey:@"NSColorSpace"];
    if (space == 6) {
        NSString *name = [self decodeObjectForKey:@"NSColorName"];
        NSString *catalog = [self decodeObjectForKey:@"NSCatalogName"];
        if ([name isKindOfClass:[NSString class]] && name.length) {
            NSColor *c = nil;
            SEL sel = NSSelectorFromString(name);
            if ([catalog isEqual:@"System"] && [NSColor respondsToSelector:sel])
                c = ((NSColor * (*)(id, SEL))objc_msgSend)([NSColor class], sel);
            else if ([NSColor respondsToSelector:@selector(colorNamed:bundle:)])
                c = ((NSColor * (*)(id, SEL, id, id))objc_msgSend)([NSColor class], @selector(colorNamed:bundle:), name, self.bundle);
            if (c) return c;
        }
        return [self decodeObjectForKey:@"NSColor"];
    }
    if (space == 10) return nil;
    NSData *d = [self bytesForKey:@"NSComponents"];
    int n = d ? (int)ascii_numbers(d, v) : 0;
    if (n == 2) return [NSColor colorWithWhite:v[0] alpha:v[1]];
    if (n == 4) return [NSColor colorWithSRGBRed:v[0] green:v[1] blue:v[2] alpha:v[3]];
    if ((d = [self bytesForKey:@"NSWhite"])) {
        v[1] = 1;
        ascii_numbers(d, v);
        return [NSColor colorWithWhite:v[0] alpha:v[1]];
    }
    if ((d = [self bytesForKey:@"NSRGB"])) {
        v[3] = 1;
        ascii_numbers(d, v);
        return [NSColor colorWithSRGBRed:v[0] green:v[1] blue:v[2] alpha:v[3]];
    }
    if ((d = [self bytesForKey:@"NSCMYK"])) {
        v[4] = 1;
        ascii_numbers(d, v);
        return [NSColor colorWithSRGBRed:(1 - v[0]) * (1 - v[3]) green:(1 - v[1]) * (1 - v[3]) blue:(1 - v[2]) * (1 - v[3])
                                   alpha:v[4]];
    }
    return nil;
}
/* The system font goes by private names in a nib. */
- (id)decodeFont {
    NSString *name = [self decodeObjectForKey:@"NSName"];
    double size = [self decodeDoubleForKey:@"NSSize"];
    if (size <= 0) size = [NSFont systemFontSize];
    if (![name isKindOfClass:[NSString class]] || !name.length) return [NSFont systemFontOfSize:size];
    if ([name hasPrefix:@"."] || [name hasPrefix:@"SFPro"] || [name hasPrefix:@"LucidaGrande"]) {
        static const struct { const char *name; CGFloat weight; } weights[] = {
            {"UltraLight", -0.8}, {"Thin", -0.6}, {"Light", -0.4}, {"Medium", 0.23}, {"Semibold", 0.3},
            {"Demi", 0.3}, {"Emphasized", 0.4}, {"Bold", 0.4}, {"Heavy", 0.56}, {"Black", 0.62},
        };
        for (size_t i = 0; i < sizeof weights / sizeof *weights; i++)
            if ([name rangeOfString:[NSString stringWithUTF8String:weights[i].name]].location != NSNotFound)
                return [NSFont systemFontOfSize:size weight:weights[i].weight];
        return [NSFont systemFontOfSize:size];
    }
    return [NSFont fontWithName:name size:size] ?: [NSFont systemFontOfSize:size];
}
- (id)decodeResource {
    NSString *cls = [self decodeObjectForKey:@"NSClassName"], *name = [self decodeObjectForKey:@"NSResourceName"];
    if (![name isKindOfClass:[NSString class]] || !name.length) return nil;
    if ([cls isEqual:@"NSSound"]) return [NSSound soundNamed:name];
    if (![cls isEqual:@"NSImage"]) return nil;
    NSImage *image = nil;
    if (![[self decodeObjectForKey:@"NSCatalogName"] isEqual:@"system"])
        image = [self.bundle imageForResource:name] ?: [NSImage imageNamed:name];
    return image ?: [NSImage imageWithSystemSymbolName:name accessibilityDescription:nil];
}
- (id)decodeArchivedImage {
    NSArray *reps = [self decodeObjectForKey:@"NSReps"];
    if (![reps isKindOfClass:[NSArray class]]) return nil;
    NSString *size = [self decodeObjectForKey:@"NSSize"];
    NSImage *image = nil;
    for (id entry in reps)
        for (id rep in [entry isKindOfClass:[NSArray class]] ? entry : @[ entry ])
            if (!image && [rep isKindOfClass:[NSImage class]]) image = rep;
    if (image && [size isKindOfClass:[NSString class]]) image.size = NSSizeFromString(size);
    return image;
}
- (id)decodeNumber {
    struct nib_val v;
    if ([self value:@"NS.boolval" into:&v of:_current]) return @((BOOL)[self decodeBoolForKey:@"NS.boolval"]);
    if ([self value:@"NS.intval" into:&v of:_current]) return @([self decodeInt64ForKey:@"NS.intval"]);
    if ([self value:@"NS.dblval" into:&v of:_current]) return @([self decodeDoubleForKey:@"NS.dblval"]);
    return nil;
}
- (id)decodeValue {
    NSString *s;
    if ([(s = [self decodeObjectForKey:@"NS.pointval"]) isKindOfClass:[NSString class]])
        return [NSValue valueWithPoint:NSPointFromString(s)];
    if ([(s = [self decodeObjectForKey:@"NS.sizeval"]) isKindOfClass:[NSString class]])
        return [NSValue valueWithSize:NSSizeFromString(s)];
    if ([(s = [self decodeObjectForKey:@"NS.rectval"]) isKindOfClass:[NSString class]])
        return [NSValue valueWithRect:NSRectFromString(s)];
    return nil;
}
- (id)decodeAttributedString:(BOOL)mutable {
    NSString *s = [self decodeObjectForKey:@"NSString"];
    if (![s isKindOfClass:[NSString class]]) s = @"";
    id attrs = [self decodeObjectForKey:@"NSAttributes"];
    NSMutableAttributedString *a = [[NSMutableAttributedString alloc] initWithString:s];
    if ([attrs isKindOfClass:[NSDictionary class]]) {
        [a setAttributes:attrs range:NSMakeRange(0, s.length)];
    } else if ([attrs isKindOfClass:[NSArray class]]) {
        /* runs: length and attributes index, as variable-length numbers */
        NSData *info = [self bytesForKey:@"NSAttributeInfo"];
        const uint8_t *p = info.bytes, *end = p + info.length;
        NSUInteger at = 0;
        while (p < end && at < s.length) {
            NSUInteger n[2] = {0, 0};
            for (int k = 0; k < 2; k++)
                for (unsigned shift = 0; p < end; shift += 7) {
                    uint8_t b = *p++;
                    if (shift < 63) n[k] |= (NSUInteger)(b & 0x7f) << shift;
                    if (!(b & 0x80)) break;
                }
            NSUInteger len = MIN(n[0], s.length - at);
            if (!len) break;
            if (n[1] < [attrs count] && [attrs[n[1]] isKindOfClass:[NSDictionary class]])
                [a setAttributes:attrs[n[1]] range:NSMakeRange(at, len)];
            at += len;
        }
    }
    return mutable ? a : [a copy];
}
static void set_formatter_values(NSFormatter *f, NSDictionary *attrs) {
    if (![attrs isKindOfClass:[NSDictionary class]]) return;
    /* a style first: it resets what the others then set */
    for (int pass = 0; pass < 2; pass++)
        for (NSString *key in attrs) {
            if (![key isKindOfClass:[NSString class]] || !key.length) continue;
            BOOL style = [key hasSuffix:@"Style"] || [key isEqualToString:@"locale"];
            if (style != (pass == 0) || [key isEqualToString:@"formatterBehavior"]) continue;
            SEL set = NSSelectorFromString([NSString stringWithFormat:@"set%@%@:", [key substringToIndex:1].uppercaseString,
                                                                      [key substringFromIndex:1]]);
            if (![f respondsToSelector:set]) continue;
            id v = attrs[key];
            [f setValue:v == [NSNull null] ? nil : v forKey:key];
        }
}
- (id)decodeNumberFormatter {
    NSNumberFormatter *f = [NSNumberFormatter new];
    NSDictionary *attrs = [self decodeObjectForKey:@"NS.attributes"];
    set_formatter_values(f, attrs);
    NSString *positive = [self decodeObjectForKey:@"NS.positiveformat"], *negative = [self decodeObjectForKey:@"NS.negativeformat"];
    if (![attrs isKindOfClass:[NSDictionary class]] || !attrs.count) {
        if ([positive isKindOfClass:[NSString class]] && positive.length) f.positiveFormat = positive;
        if ([negative isKindOfClass:[NSString class]] && negative.length) f.negativeFormat = negative;
    }
    return f;
}
- (id)decodeDateFormatter {
    NSDateFormatter *f = [NSDateFormatter new];
    set_formatter_values(f, [self decodeObjectForKey:@"NS.attributes"]);
    NSString *format = [self decodeObjectForKey:@"NS.format"];
    if ([format isKindOfClass:[NSString class]] && format.length) f.dateFormat = format;
    return f;
}
- (id)decodeURL {
    NSString *s = [self decodeObjectForKey:@"NS.relative"];
    NSURL *base = [self decodeObjectForKey:@"NS.base"];
    if (![s isKindOfClass:[NSString class]]) return nil;
    return [NSURL URLWithString:s relativeToURL:[base isKindOfClass:[NSURL class]] ? base : nil];
}
- (id)decodeSortDescriptor {
    NSString *key = [self decodeObjectForKey:@"NSKey"], *sel = [self decodeObjectForKey:@"NSSelector"];
    SEL s = [sel isKindOfClass:[NSString class]] && sel.length ? NSSelectorFromString(sel) : NULL;
    BOOL up = [self decodeBoolForKey:@"NSAscending"];
    Class c = NSClassFromString(@"NSSortDescriptor");
    if (![c instancesRespondToSelector:@selector(initWithKey:ascending:selector:)]) return nil;
    return ((id (*)(id, SEL, id, BOOL, SEL))objc_msgSend)([c alloc], @selector(initWithKey:ascending:selector:), key, up, s);
}
/* File's Owner, the application, or an object the nib makes. */
- (id)decodeCustomObject {
    NSString *name = [self decodeObjectForKey:@"NSClassName"];
    if ([name isEqual:@"NSApplication"]) return [NSApplication sharedApplication];
    if ([name isEqual:@"NSFontManager"]) return [NSFontManager sharedFontManager];
    if ([name isEqual:@"FirstResponder"] || [name isEqual:@"NSFirstResponder"]) return nil;
    Class c = nib_class(name);
    if (!c) return name.length && ![name isEqual:@"NSObject"] ? nil : [NSObject new];
    if ([c isSubclassOfClass:[NSApplication class]]) return [NSApplication sharedApplication];
    return [[c alloc] init];
}
- (id)decodeCustomView {
    Class c = nib_class([self decodeObjectForKey:@"NSClassName"]);
    if (![c isSubclassOfClass:[NSView class]]) c = [NSView class];
    NSString *s = [self decodeObjectForKey:@"NSFrame"];
    NSRect frame = NSZeroRect;
    if ([s isKindOfClass:[NSString class]]) frame = NSRectFromString(s);
    else if ([(s = [self decodeObjectForKey:@"NSFrameSize"]) isKindOfClass:[NSString class]]) frame.size = NSSizeFromString(s);
    uint32_t idx = _current;
    NSView *v = [[c alloc] initWithFrame:frame];
    if (!v) return nil;
    _objects[idx] = v;
    bn_nib_decode_view(v, self);
    return v;
}
- (id)decodeWindow {
    NSString *s = [self decodeObjectForKey:@"NSWindowRect"];
    NSRect r = [s isKindOfClass:[NSString class]] ? NSRectFromString(s) : NSMakeRect(0, 0, 480, 320);
    /* The rect is for the screen the nib was made on: keep the window's
     * place relative to the free space around it. */
    s = [self decodeObjectForKey:@"NSScreenRect"];
    NSRect made = [s isKindOfClass:[NSString class]] ? NSRectFromString(s) : NSZeroRect;
    NSScreen *screen = [NSScreen mainScreen];
    if (made.size.width > 0 && screen) {
        NSRect now = screen.visibleFrame;
        CGFloat fw = made.size.width - r.size.width, fh = made.size.height - r.size.height;
        CGFloat kx = fw > 0 ? MAX(0, MIN(1, (r.origin.x - made.origin.x) / fw)) : 0.5;
        CGFloat ky = fh > 0 ? MAX(0, MIN(1, (r.origin.y - made.origin.y) / fh)) : 0.5;
        r.origin.x = round(now.origin.x + kx * MAX(0, now.size.width - r.size.width));
        r.origin.y = round(now.origin.y + ky * MAX(0, now.size.height - 28 - r.size.height));
    }
    NSUInteger style = (NSUInteger)[self decodeIntegerForKey:@"NSWindowStyleMask"];
    Class c = nib_class([self decodeObjectForKey:@"NSWindowClass"]);
    if (![c isSubclassOfClass:[NSWindow class]]) c = [NSWindow class];
    uint32_t idx = _current;
    uint32_t flags = (uint32_t)[self decodeIntForKey:@"NSWTFlags"];
    NSWindow *w = [[c alloc] initWithContentRect:r styleMask:(NSWindowStyleMask)style backing:NSBackingStoreBuffered
                                           defer:(flags & 0x20000000u) != 0];
    if (!w) return nil;
    _objects[idx] = w;
    if ([self containsValueForKey:@"NSWTFlags"]) {
        w.releasedWhenClosed = !(flags & 0x40000000u);
        w.hidesOnDeactivate = (flags & 0x80000000u) != 0;
    }
    if ([(s = [self decodeObjectForKey:@"NSWindowTitle"]) isKindOfClass:[NSString class]]) w.title = s;
    if ([(s = [self decodeObjectForKey:@"NSWindowSubtitle"]) isKindOfClass:[NSString class]] && s.length) w.subtitle = s;
    NSString *min = [self decodeObjectForKey:@"NSWindowContentMinSize"], *max = [self decodeObjectForKey:@"NSWindowContentMaxSize"];
    if ([(s = [self decodeObjectForKey:@"NSMinSize"]) isKindOfClass:[NSString class]]) w.minSize = NSSizeFromString(s);
    if ([min isKindOfClass:[NSString class]]) w.contentMinSize = NSSizeFromString(min);
    if ([(s = [self decodeObjectForKey:@"NSMaxSize"]) isKindOfClass:[NSString class]]) w.maxSize = NSSizeFromString(s);
    if ([max isKindOfClass:[NSString class]]) w.contentMaxSize = NSSizeFromString(max);
    if ([self containsValueForKey:@"NSWindowCollectionBehavior"])
        w.collectionBehavior = (NSWindowCollectionBehavior)[self decodeIntegerForKey:@"NSWindowCollectionBehavior"];
    if ([self containsValueForKey:@"NSWindowToolbarStyle"])
        w.toolbarStyle = (NSWindowToolbarStyle)[self decodeIntegerForKey:@"NSWindowToolbarStyle"];
    if ([self containsValueForKey:@"NSTitlebarAppearsTransparent"])
        w.titlebarAppearsTransparent = [self decodeBoolForKey:@"NSTitlebarAppearsTransparent"];
    if ([self containsValueForKey:@"NSWindowTitleVisibility"])
        w.titleVisibility = (NSWindowTitleVisibility)[self decodeIntegerForKey:@"NSWindowTitleVisibility"];
    if ([self containsValueForKey:@"NSWindowTabbingMode"])
        w.tabbingMode = (NSWindowTabbingMode)[self decodeIntegerForKey:@"NSWindowTabbingMode"];
    if ([(s = [self decodeObjectForKey:@"NSUserInterfaceItemIdentifier"]) isKindOfClass:[NSString class]]) w.identifier = s;
    id view = [self decodeObjectForKey:@"NSWindowView"];
    if ([view isKindOfClass:[NSView class]]) w.contentView = view;
    if ([(s = [self decodeObjectForKey:@"NSFrameAutosaveName"]) isKindOfClass:[NSString class]] && s.length)
        [w setFrameAutosaveName:s];
    return w;
}
/* A view's own guides belong to the view that lists them; the rest are
 * plain guides, added to theirs with its constraints. */
- (id)decodeGuide:(uint32_t)idx {
    NSString *ident = [self decodeObjectForKey:@"NSLayoutGuideIdentifier"];
    if (![ident isKindOfClass:[NSString class]]) ident = nil;
    BOOL safe = [ident isEqual:@"NSViewSafeAreaLayoutGuide"] || [self decodeIntForKey:@"IBNSLayoutGuideSystemType"] == 2;
    BOOL margins = [ident isEqual:@"NSViewLayoutMarginsGuide"] || [self decodeIntForKey:@"IBNSLayoutGuideSystemType"] == 1;
    if (safe || margins) {
        for (uint32_t i = 0; i < _t.obj_cnt; i++) {
            if ([self refForKey:safe ? @"IBNSSafeAreaLayoutGuide" : @"IBNSLayoutMarginsGuide" of:i] != idx &&
                ![[self indicesForKey:@"NSViewLayoutGuides" of:i] containsObject:@(idx)])
                continue;
            id view = [self objectAtIndex:i];
            if ([view isKindOfClass:[NSView class]]) return safe ? [view safeAreaLayoutGuide] : [view layoutMarginsGuide];
        }
        return nil;
    }
    NSLayoutGuide *g = [NSLayoutGuide new];
    if (ident) g.identifier = ident;
    return g;
}
/* A constraint kept by its views' array. */
- (id)decodeConstraint {
    id first = [self decodeObjectForKey:@"NSFirstItem"], second = [self decodeObjectForKey:@"NSSecondItem"];
    if (!first) return nil;
    NSInteger a1 = [self decodeIntegerForKey:@"NSFirstAttribute"], a2 = [self decodeIntegerForKey:@"NSSecondAttribute"];
    if ([self containsValueForKey:@"NSFirstAttributeV2"]) a1 = [self decodeIntegerForKey:@"NSFirstAttributeV2"];
    if ([self containsValueForKey:@"NSSecondAttributeV2"]) a2 = [self decodeIntegerForKey:@"NSSecondAttributeV2"];
    if (!second && a2 != NSLayoutAttributeNotAnAttribute) return nil;
    double m = [self containsValueForKey:@"NSMultiplier"] ? [self decodeDoubleForKey:@"NSMultiplier"] : 1, k = 0;
    if ([self containsValueForKey:@"NSConstantV2"]) k = [self decodeDoubleForKey:@"NSConstantV2"];
    else if ([self containsValueForKey:@"NSConstant"]) k = [self decodeDoubleForKey:@"NSConstant"];
    else if ([self containsValueForKey:@"NSSymbolicConstant"])
        k = bn_layout_standard_gap(first, second, a1 != NSLayoutAttributeLeft && a1 != NSLayoutAttributeRight &&
                                                      a1 != NSLayoutAttributeLeading && a1 != NSLayoutAttributeTrailing);
    Class c = nib_class([self decodeObjectForKey:@"NSClassName"]);
    if (![c isSubclassOfClass:[NSLayoutConstraint class]]) c = [NSLayoutConstraint class];
    NSLayoutConstraint *lc = [c constraintWithItem:first attribute:(NSLayoutAttribute)a1
                                         relatedBy:(NSLayoutRelation)[self decodeIntegerForKey:@"NSRelation"] toItem:second
                                         attribute:(NSLayoutAttribute)a2 multiplier:m constant:k];
    if ([self containsValueForKey:@"NSPriority"]) lc.priority = (NSLayoutPriority)[self decodeDoubleForKey:@"NSPriority"];
    NSString *ident = [self decodeObjectForKey:@"NSLayoutIdentifier"] ?: [self decodeObjectForKey:@"NSIdentifier"];
    if ([ident isKindOfClass:[NSString class]]) lc.identifier = ident;
    return lc;
}
- (id)decodeStringAt:(uint32_t)idx mutable:(BOOL)mutable {
    struct nib_val v;
    if ([self value:@"NS.bytes" into:&v of:idx] && v.type == 8) {
        Class c = mutable ? [NSMutableString class] : [NSString class];
        return [[c alloc] initWithBytes:v.bytes length:v.blen encoding:NSUTF8StringEncoding];
    }
    return nil;
}
/* A string with a key in the nib's strings table. */
- (id)decodeLocalizableStringAt:(uint32_t)idx {
    NSString *dev = [self decodeStringAt:idx mutable:NO];
    if (!dev) {
        id d = [self objectForKey:@"NSDev" of:idx];
        dev = [d isKindOfClass:[NSString class]] ? d : @"";
    }
    NSString *key = [self objectForKey:@"NSKey" of:idx];
    if (![key isKindOfClass:[NSString class]] || !key.length || !self.stringsTable.length || !self.bundle) return dev;
    NSString *s = [self.bundle localizedStringForKey:key value:dev table:self.stringsTable];
    return s.length ? s : dev;
}

- (id)makeObject:(uint32_t)idx {
    if (idx == _root) return _owner;
    NSString *name = [self classNameAtIndex:idx];
    if ([name isEqualToString:@"NSString"]) return [self decodeStringAt:idx mutable:NO];
    if ([name isEqualToString:@"NSMutableString"]) return [self decodeStringAt:idx mutable:YES];
    if ([name isEqualToString:@"NSLocalizableString"]) return [self decodeLocalizableStringAt:idx];
    if ([name isEqualToString:@"NSArray"]) return [without_nulls([self membersOf:idx]) copy];
    if ([name isEqualToString:@"NSMutableArray"] || !name.length) return without_nulls([self membersOf:idx]);
    if ([name hasSuffix:@"Set"] && [name hasPrefix:@"NS"] && ![name hasSuffix:@"IndexSet"] && ![name hasSuffix:@"CharacterSet"])
        return [NSMutableSet setWithArray:without_nulls([self membersOf:idx])];
    if ([name isEqualToString:@"NSDictionary"] || [name isEqualToString:@"NSMutableDictionary"]) {
        NSArray *kv = [self membersOf:idx];
        NSMutableDictionary *d = [NSMutableDictionary dictionary];
        for (NSUInteger i = 0; i + 1 < kv.count; i += 2)
            if (kv[i] != [NSNull null] && kv[i + 1] != [NSNull null]) d[kv[i]] = kv[i + 1];
        return d;
    }
    if ([name isEqualToString:@"NSData"] || [name isEqualToString:@"NSMutableData"])
        return [self bytesForKey:@"NS.bytes"] ?: [self bytesForKey:@"NS.data"];
    if ([name isEqualToString:@"NSNumber"]) return [self decodeNumber];
    if ([name isEqualToString:@"NSValue"]) return [self decodeValue];
    if ([name isEqualToString:@"NSDate"]) return [NSDate dateWithTimeIntervalSinceReferenceDate:[self decodeDoubleForKey:@"NS.time"]];
    if ([name isEqualToString:@"NSURL"]) return [self decodeURL];
    if ([name isEqualToString:@"NSLocale"]) {
        NSString *ident = [self decodeObjectForKey:@"NS.identifier"];
        return ident.length ? [NSLocale localeWithLocaleIdentifier:ident] : [NSLocale currentLocale];
    }
    if ([name isEqualToString:@"NSAttributedString"]) return [self decodeAttributedString:NO];
    if ([name isEqualToString:@"NSMutableAttributedString"]) return [self decodeAttributedString:YES];
    if ([name isEqualToString:@"NSNumberFormatter"]) return [self decodeNumberFormatter];
    if ([name isEqualToString:@"NSDateFormatter"]) return [self decodeDateFormatter];
    if ([name isEqualToString:@"NSSortDescriptor"]) return [self decodeSortDescriptor];
    if ([name isEqualToString:@"NSColor"]) return [self decodeColor];
    if ([name isEqualToString:@"NSFont"]) return [self decodeFont];
    if ([name isEqualToString:@"NSCustomResource"]) return [self decodeResource];
    if ([name isEqualToString:@"NSImage"]) return [self decodeArchivedImage];
    if ([name isEqualToString:@"NSBitmapImageRep"]) {
        NSData *tiff = [self bytesForKey:@"NSTIFFRepresentation"];
        return tiff ? [[NSImage alloc] initWithData:tiff] : nil;
    }
    if ([name hasSuffix:@"Expression"] && [name hasPrefix:@"NS"]) return bn_nib_expression(name, self);
    if ([name isEqualToString:@"NSCustomObject"]) return [self decodeCustomObject];
    if ([name isEqualToString:@"NSNibExternalObjectPlaceholder"]) {
        NSString *ident = [self decodeObjectForKey:@"NSExternalObjectPlaceholderIdentifier"];
        return !ident.length || [ident hasPrefix:@"UpstreamPlaceholder"] ? _owner : nil;
    }
    if ([name isEqualToString:@"NSCustomView"]) return [self decodeCustomView];
    if ([name isEqualToString:@"NSWindowTemplate"]) return [self decodeWindow];
    if ([name isEqualToString:@"NSLayoutConstraint"]) return [self decodeConstraint];
    if ([name isEqualToString:@"NSLayoutGuide"] || [name isEqualToString:@"IBNSViewAutolayoutGuide"]) return [self decodeGuide:idx];
    if ([name isEqualToString:@"NSCursor"]) return [NSCursor arrowCursor];
    if ([name isEqualToString:@"NSNib"]) return [[NSNib alloc] initWithNibCoder:self bundle:self.bundle];
    if ([name isEqualToString:@"NSUserDefaultsController"]) return [NSUserDefaultsController sharedUserDefaultsController];

    Class c = Nil;
    if ([name isEqualToString:@"NSClassSwapper"]) {
        NSString *original = [self decodeObjectForKey:@"NSOriginalClassName"];
        if ([original isEqual:@"NSLayoutConstraint"]) return [self decodeConstraint];
        c = nib_class([self decodeObjectForKey:@"NSClassName"]) ?: nib_class(original);
        if (c && [self decodeBoolForKey:@"NSInitializeWithInit"]) return [[c alloc] init];
    } else {
        c = NSClassFromString(name);
    }
    if (!c || ![c instancesRespondToSelector:@selector(initWithCoder:)]) {
        if (getenv("BITTEN_NIB_DEBUG")) fprintf(stderr, "bitten: nib: %s not decoded\n", name.UTF8String);
        return nil;
    }
    /* Its parts may refer back to it while it is being read. */
    id obj = [c alloc];
    _objects[idx] = obj;
    obj = [obj initWithCoder:self];
    return [obj respondsToSelector:@selector(awakeAfterUsingCoder:)] ? [obj awakeAfterUsingCoder:self] : obj;
}
- (id)objectAtIndex:(uint32_t)idx {
    if (idx >= _t.obj_cnt) return nil;
    id o = _objects[idx];
    if (_state[idx] != NIB_NEW) return o == [NSNull null] ? nil : o;
    _state[idx] = NIB_DECODING;
    uint32_t saved = _current;
    _current = idx;
    o = [self makeObject:idx];
    _current = saved;
    _state[idx] = NIB_DONE;
    _objects[idx] = o ?: [NSNull null];
    return o;
}

/* ---- NSCoder ---- */

- (BOOL)allowsKeyedCoding { return YES; }
- (BOOL)containsValueForKey:(NSString *)key {
    struct nib_val v;
    return [self value:key into:&v of:_current];
}
- (id)decodeObjectForKey:(NSString *)key {
    struct nib_val v;
    if (![self value:key into:&v of:_current]) return nil;
    if (v.type == 10) return [self objectAtIndex:v.ref_idx];
    if (v.type == 8) return [NSData dataWithBytes:v.bytes length:v.blen];
    if (v.type == 9) return nil;
    if (v.type == 4 || v.type == 5) return @(v.type == 5);
    return v.type == 6 || v.type == 7 ? @(v.fval) : @((int64_t)v.intval);
}
- (int64_t)decodeInt64ForKey:(NSString *)key {
    struct nib_val v;
    if (![self value:key into:&v of:_current]) return 0;
    if (v.type <= 3) return (int64_t)v.intval;
    if (v.type == 6 || v.type == 7) return (int64_t)v.fval;
    if (v.type == 10) {
        id o = [self objectAtIndex:v.ref_idx];
        return [o respondsToSelector:@selector(longLongValue)] ? [o longLongValue] : 0;
    }
    return v.type == 5;
}
- (double)decodeDoubleForKey:(NSString *)key {
    struct nib_val v;
    if (![self value:key into:&v of:_current]) return 0;
    if (v.type == 6 || v.type == 7) return v.fval;
    return (double)[self decodeInt64ForKey:key];
}
- (BOOL)decodeBoolForKey:(NSString *)key { return [self decodeInt64ForKey:key] != 0; }
- (int)decodeIntForKey:(NSString *)key { return (int)[self decodeInt64ForKey:key]; }
- (int32_t)decodeInt32ForKey:(NSString *)key { return (int32_t)[self decodeInt64ForKey:key]; }
- (NSInteger)decodeIntegerForKey:(NSString *)key { return (NSInteger)[self decodeInt64ForKey:key]; }
- (float)decodeFloatForKey:(NSString *)key { return (float)[self decodeDoubleForKey:key]; }
- (const uint8_t *)decodeBytesForKey:(NSString *)key returnedLength:(NSUInteger *)length {
    struct nib_val v;
    BOOL ok = [self value:key into:&v of:_current] && v.type == 8;
    if (length) *length = ok ? v.blen : 0;
    return ok ? v.bytes : NULL;
}

/* ---- loading ---- */

static BOOL is_label(id o) { return [o isKindOfClass:[NSString class]] && [o length]; }

- (void)establish:(uint32_t)idx {
    NSString *kind = [self classNameAtIndex:idx];
    id source = [self objectForKey:@"NSSource" of:idx], destination = [self objectForKey:@"NSDestination" of:idx];
    NSString *label = [self objectForKey:@"NSLabel" of:idx];
    if ([kind isEqualToString:@"NSNibOutletConnector"]) {
        if (source && destination && is_label(label)) bn_set_outlet(source, label, destination);
    } else if ([kind isEqualToString:@"NSNibOutletCollectionConnector"]) {
        if (!source || !destination || !is_label(label)) return;
        id have = [source valueForKey:label];
        [source setValue:have ? [have arrayByAddingObject:destination] : @[ destination ] forKey:label];
    } else if ([kind isEqualToString:@"NSNibControlConnector"]) {
        if (!source || !is_label(label)) return;
        if ([source respondsToSelector:@selector(setAction:)])
            ((void (*)(id, SEL, SEL))objc_msgSend)(source, @selector(setAction:), NSSelectorFromString(label));
        if ([source respondsToSelector:@selector(setTarget:)])
            ((void (*)(id, SEL, id))objc_msgSend)(source, @selector(setTarget:), destination);
    } else if ([kind isEqualToString:@"NSNibAuxiliaryActionConnector"]) {
        NSString *trigger = [self objectForKey:@"NSTrigger" of:idx];
        if (!source || !is_label(label) || !is_label(trigger)) return;
        SEL set = NSSelectorFromString([NSString stringWithFormat:@"set%@%@:", [trigger substringToIndex:1].uppercaseString,
                                                                  [trigger substringFromIndex:1]]);
        if ([source respondsToSelector:set]) ((void (*)(id, SEL, SEL))objc_msgSend)(source, set, NSSelectorFromString(label));
        if ([source respondsToSelector:@selector(target)] && ![source target] && [source respondsToSelector:@selector(setTarget:)])
            ((void (*)(id, SEL, id))objc_msgSend)(source, @selector(setTarget:), destination);
    } else if ([kind isEqualToString:@"NSIBHelpConnector"]) {
        NSString *tip = [self objectForKey:@"NSMarker" of:idx];
        if (![[self objectForKey:@"NSFile" of:idx] isEqual:@"NSToolTipHelpKey"] || !is_label(tip)) return;
        if ([destination isKindOfClass:[NSTableColumn class]]) [(NSTableColumn *)destination setHeaderToolTip:tip];
        else if ([destination respondsToSelector:@selector(setToolTip:)]) [(NSView *)destination setToolTip:tip];
    } else if ([kind isEqualToString:@"NSIBUserDefinedRuntimeAttributesConnector"]) {
        id object = [self objectForKey:@"NSObject" of:idx];
        NSArray *values = [self objectForKey:@"NSValues" of:idx], *paths = [self objectForKey:@"NSKeyPaths" of:idx];
        for (NSUInteger i = 0; object && i < paths.count && i < values.count; i++) {
            /* an attribute the class doesn't have is reported and skipped */
            NSString *path = paths[i];
            NSRange dot = [path rangeOfString:@"." options:NSBackwardsSearch];
            id holder = dot.location == NSNotFound ? object : [object valueForKeyPath:[path substringToIndex:dot.location]];
            NSString *key = dot.location == NSNotFound ? path : [path substringFromIndex:dot.location + 1];
            NSString *cap = [[key substringToIndex:1].uppercaseString stringByAppendingString:[key substringFromIndex:1]];
            if ([holder respondsToSelector:NSSelectorFromString([NSString stringWithFormat:@"set%@:", cap])] ||
                class_getInstanceVariable([holder class], key.UTF8String) ||
                class_getInstanceVariable([holder class], [@"_" stringByAppendingString:key].UTF8String))
                [holder setValue:values[i] forKey:key];
            else if (getenv("BITTEN_NIB_DEBUG"))
                fprintf(stderr, "bitten: nib: %s has no key %s\n", object_getClassName(object), path.UTF8String);
        }
    } else if ([kind isEqualToString:@"NSNibBindingConnector"]) {
        NSString *binding = [self objectForKey:@"NSBinding" of:idx], *path = [self objectForKey:@"NSKeyPath" of:idx];
        NSDictionary *options = [self objectForKey:@"NSOptions" of:idx];
        if (source && destination && is_label(binding))
            [source bind:binding toObject:destination withKeyPath:path
                 options:[options isKindOfClass:[NSDictionary class]] ? options : nil];
    } else if ([kind isEqualToString:@"NSNibAXAttributeConnector"]) {
        id object = [self objectForKey:@"AXDestinationArchiveKey" of:idx];
        NSString *type = [self objectForKey:@"AXAttributeTypeArchiveKey" of:idx];
        NSString *value = [self objectForKey:@"AXAttributeValueArchiveKey" of:idx];
        if (![value isKindOfClass:[NSString class]]) return;
        if ([type isEqual:@"AXDescription"] && [object respondsToSelector:@selector(setAccessibilityLabel:)])
            [object setAccessibilityLabel:value];
        else if ([type isEqual:@"AXHelp"] && [object respondsToSelector:@selector(setAccessibilityHelp:)])
            [object setAccessibilityHelp:value];
    }
}
- (NSArray<NSNumber *> *)indicesForKey:(NSString *)key of:(uint32_t)idx {
    NSMutableArray *a = [NSMutableArray array];
    uint32_t arr = [self refForKey:key of:idx];
    NSNumber *k = _keyIndex[@"UINibEncoderEmptyKey"];
    if (arr == UINT32_MAX || !k) return a;
    for (uint32_t i = _t.objs[arr].val_idx, e = i + _t.objs[arr].val_cnt; i < e && i < _t.val_cnt; i++)
        if (_t.vals[i].key_idx == k.unsignedIntValue && _t.vals[i].type == 10) [a addObject:@(_t.vals[i].ref_idx)];
    return a;
}
- (BOOL)loadTopLevelObjects:(NSArray **)topLevelObjects {
    uint32_t data = UINT32_MAX;
    for (uint32_t i = 0; i < _t.obj_cnt && data == UINT32_MAX; i++)
        if ([[self classNameAtIndex:i] isEqualToString:@"NSIBObjectData"]) data = i;
    if (data == UINT32_MAX) return NO;
    _root = [self refForKey:@"NSRoot" of:data];

    NSArray<NSNumber *> *objects = [self indicesForKey:@"NSObjectsKeys" of:data];
    NSArray<NSNumber *> *parents = [self indicesForKey:@"NSObjectsValues" of:data];
    NSMutableArray<NSNumber *> *connections = [[self indicesForKey:@"NSConnections" of:data] mutableCopy];
    if (!connections.count)
        for (uint32_t i = 0; i < _t.obj_cnt; i++)
            if ([[self classNameAtIndex:i] hasSuffix:@"Connector"]) [connections addObject:@(i)];
    for (NSNumber *n in objects) [self objectAtIndex:n.unsignedIntValue];
    for (NSNumber *n in connections) {
        uint32_t c = n.unsignedIntValue;
        for (NSString *key in @[ @"NSSource", @"NSDestination", @"NSObject" ]) {
            uint32_t r = [self refForKey:key of:c];
            if (r != UINT32_MAX) [self objectAtIndex:r];
        }
    }
    [self finishDeferredLinks];

    NSMutableArray *top = [NSMutableArray array];
    for (NSUInteger i = 0; i < objects.count; i++) {
        id o = _objects[objects[i].unsignedIntValue];
        BOOL child = i < parents.count && parents[i].unsignedIntValue != _root;
        if (!child && o != [NSNull null] && o != _owner && o != NSApp && [top indexOfObjectIdenticalTo:o] == NSNotFound)
            [top addObject:o];
    }
    /* (a nib with no list of its objects: the windows are at the top) */
    for (uint32_t i = 0; !objects.count && i < _t.obj_cnt; i++)
        if ([[self classNameAtIndex:i] isEqualToString:@"NSWindowTemplate"]) {
            id w = [self objectAtIndex:i];
            if (w && [top indexOfObjectIdenticalTo:w] == NSNotFound) [top addObject:w];
        }
    [self finishDeferredLinks];

    for (NSNumber *n in connections) [self establish:n.unsignedIntValue];
    for (NSNumber *n in [self indicesForKey:@"NSAccessibilityConnectors" of:data]) [self establish:n.unsignedIntValue];

    /* Each object the nib made hears it once, then the owner. */
    NSHashTable *told = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    void (^awake)(id) = ^(id o) {
        if (o == [NSNull null] || o == self->_owner || o == NSApp || [told containsObject:o]) return;
        [told addObject:o];
        if ([o respondsToSelector:@selector(awakeFromNib)]) [o awakeFromNib];
    };
    for (NSNumber *n in objects) awake(_objects[n.unsignedIntValue]);
    for (uint32_t i = 0; i < _t.obj_cnt; i++) {
        id o = _objects[i];
        if ([o isKindOfClass:[NSResponder class]] || [o isKindOfClass:[NSMenu class]]) awake(o);
    }
    if ([_owner respondsToSelector:@selector(awakeFromNib)]) [_owner awakeFromNib];

    for (NSNumber *n in [self indicesForKey:@"NSVisibleWindows" of:data]) {
        id w = _objects[n.unsignedIntValue];
        if ([w isKindOfClass:[NSWindow class]]) [w makeKeyAndOrderFront:nil];
    }
    /* Whoever asks for the top-level objects keeps them; otherwise they
     * live as long as the owner. */
    if (topLevelObjects) {
        *topLevelObjects = top;
    } else if (_owner) {
        static const char kNibObjects;
        NSArray *held = objc_getAssociatedObject(_owner, &kNibObjects);
        objc_setAssociatedObject(_owner, &kNibObjects, held ? [held arrayByAddingObjectsFromArray:top] : top,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return YES;
}
@end

static BOOL load_nib_data(NSData *data, NSBundle *bundle, NSString *table, id owner, NSArray **topLevelObjects) {
    struct nib_ctx ctx;
    __attribute__((objc_precise_lifetime)) NSMutableArray *backing = [NSMutableArray array];
    if (data.length >= 10 && memcmp(data.bytes, "NIBArchive", 10) == 0) {
        if (!bn_nib_parse_archive(data, &ctx)) return NO;
    } else if ((data.length >= 8 && memcmp(data.bytes, "bplist00", 8) == 0) ||
               (data.length >= 5 && memcmp(data.bytes, "<?xml", 5) == 0)) {
        if (!bn_nib_parse_keyed(data, &ctx, backing)) return NO;
    } else {
        return NO;
    }
    BNNibCoder *coder = [[BNNibCoder alloc] initWithTable:ctx owner:owner];
    coder.bundle = bundle;
    coder.stringsTable = table;
    return [coder loadTopLevelObjects:topLevelObjects];
}

/* The bundle a nib file is in. */
static NSBundle *bundle_of_nib(NSString *path) {
    NSRange r = [path rangeOfString:@"/Contents/Resources/" options:NSBackwardsSearch];
    if (r.location == NSNotFound) r = [path rangeOfString:@"/Resources/" options:NSBackwardsSearch];
    NSString *dir = r.location == NSNotFound ? nil : [path substringToIndex:r.location];
    NSRange v = [dir rangeOfString:@"/Versions/" options:NSBackwardsSearch];
    if (v.location != NSNotFound) dir = [dir substringToIndex:v.location];
    return (dir ? [NSBundle bundleWithPath:dir] : nil) ?: [NSBundle mainBundle];
}

BOOL _bn_load_nib_at_path(NSString *nibDirOrFile, id owner, NSArray **topLevelObjects) {
    NSString *file = bn_nib_resolve_file(nibDirOrFile);
    NSData *data = file ? [NSData dataWithContentsOfFile:file] : nil;
    if (!data) return NO;
    if (getenv("BITTEN_NIB_DEBUG")) fprintf(stderr, "bitten: nib: %s\n", file.UTF8String);
    return load_nib_data(data, bundle_of_nib(nibDirOrFile), nibDirOrFile.lastPathComponent.stringByDeletingPathExtension, owner,
                         topLevelObjects);
}

void _bn_load_main_nib_or_storyboard(NSApplication *app) {
    if (!app) return;
    NSBundle *bundle = [NSBundle mainBundle];
    NSDictionary *info = bundle.infoDictionary;
    NSString *sb = info[@"NSMainStoryboardFile"], *nib = info[@"NSMainNibFile"], *path = nil;
    if ([sb isKindOfClass:[NSString class]] && sb.length) {
        path = [[bundle pathForResource:sb ofType:@"storyboardc"] stringByAppendingPathComponent:@"MainMenu.nib"];
        if (path && ![[NSFileManager defaultManager] fileExistsAtPath:path]) path = nil;
    }
    if (!path && [nib isKindOfClass:[NSString class]] && nib.length) path = [bundle pathForResource:nib ofType:@"nib"];
    if (path) _bn_load_nib_at_path(path, app, NULL);
}

/* ---- NSNib ---- */

@implementation NSNib {
    NSData *_data;
    NSBundle *_bundle;
    NSString *_table;
}
- (instancetype)initWithNibNamed:(NSString *)name bundle:(NSBundle *)bundle {
    NSBundle *b = bundle ?: [NSBundle mainBundle];
    NSString *file = bn_nib_resolve_file([b pathForResource:name.stringByDeletingPathExtension ofType:@"nib"]);
    NSData *d = file ? [NSData dataWithContentsOfFile:file] : nil;
    if (!d) return nil;
    self = [self initWithNibData:d bundle:b];
    _table = [name.lastPathComponent.stringByDeletingPathExtension copy];
    return self;
}
- (instancetype)initWithNibData:(NSData *)data bundle:(NSBundle *)bundle {
    if ((self = [super init])) {
        _data = [data copy];
        _bundle = bundle ?: [NSBundle mainBundle];
    }
    return self;
}
- (instancetype)initWithNibCoder:(NSCoder *)coder bundle:(NSBundle *)bundle {
    NSData *d = [coder decodeObjectForKey:@"NSNibFileData"];
    if (![d isKindOfClass:[NSData class]]) return nil;
    self = [self initWithNibData:d bundle:bundle];
    if (self && [coder isKindOfClass:[BNNibCoder class]]) _table = ((BNNibCoder *)coder).stringsTable;
    return self;
}
- (BOOL)instantiateWithOwner:(id)owner topLevelObjects:(NSArray **)topLevelObjects {
    NSArray *top = nil;
    BOOL ok = load_nib_data(_data, _bundle, _table, owner, &top);
    if (topLevelObjects) *topLevelObjects = top ?: @[];
    return ok;
}
@end

/* ---- NSObject (NSNibAwaking) & NSBundle (NSNibLoading) ---- */

@implementation NSObject (BittenNibAwaking)
- (void)awakeFromNib {}
- (void)prepareForInterfaceBuilder {}
@end

@implementation NSBundle (BittenNibLoading)
+ (BOOL)loadNibNamed:(NSString *)nibName owner:(id)owner {
    return [[NSBundle mainBundle] loadNibNamed:nibName owner:owner topLevelObjects:NULL];
}
- (BOOL)loadNibNamed:(NSString *)nibName owner:(id)owner topLevelObjects:(NSArray **)topLevelObjects {
    if (topLevelObjects) *topLevelObjects = @[];
    if (!nibName.length) return NO;
    NSString *p = [self pathForResource:nibName ofType:@"nib"];
    if (!p) return NO;
    return _bn_load_nib_at_path(p, owner, topLevelObjects);
}
/* The table gives the owner and takes the objects at the top level. */
+ (BOOL)loadNibFile:(NSString *)path externalNameTable:(NSDictionary *)table withZone:(void *)zone {
    if (!path.length) return NO;
    NSArray *top = nil;
    BOOL ok = _bn_load_nib_at_path(path, table[@"NSOwner"], &top);
    id list = table[@"NSTopLevelObjects"];
    if ([list isKindOfClass:[NSMutableArray class]]) [list addObjectsFromArray:top ?: @[]];
    return ok;
}
- (BOOL)loadNibFile:(NSString *)name externalNameTable:(NSDictionary *)table withZone:(void *)zone {
    NSString *path = name.length ? [self pathForResource:name.stringByDeletingPathExtension ofType:@"nib"] : nil;
    return [NSBundle loadNibFile:path externalNameTable:table withZone:zone];
}
@end
