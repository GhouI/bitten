/* Minimal compiled NIB / Storyboard bootstrapper for NSApplicationMain
 * plus NSBundle (NSNibLoading).
 * Supports both NIBArchive (compiled .storyboardc/MainMenu.nib and modern
 * single-file .nib) and NSKeyedArchiver bplist00 (keyedobjects.nib):
 * instantiates the app's delegate, hydrates NSMenu/NSMenuItem objects, wires
 * delegate and menu IBOutlets, sets NSApp.mainMenu, and calls -awakeFromNib. */
#import <AppKit/AppKit.h>
#import <objc/message.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static NSMutableArray *bn_nib_retained_roots;

static void bn_retain_root(id obj) {
    if (!obj) return;
    if (!bn_nib_retained_roots) bn_nib_retained_roots = [NSMutableArray array];
    [bn_nib_retained_roots addObject:obj];
}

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

/* ---- NIBArchive parser ---- */

static BOOL nib_read_varint(const uint8_t *buf, size_t len, size_t *pos, uint64_t *out) {
    uint64_t v = 0;
    unsigned shift = 0;
    while (*pos < len && shift < 64) {
        uint8_t b = buf[(*pos)++];
        v |= (uint64_t)(b & 0x7fu) << shift;
        if (b & 0x80u) { *out = v; return YES; }
        shift += 7;
    }
    return NO;
}

static uint32_t nib_u32(const uint8_t *p) {
    uint32_t v;
    memcpy(&v, p, 4);
    return v;
}

struct nib_obj {
    uint32_t cls_idx;
    uint32_t val_idx;
    uint32_t val_cnt;
};

struct nib_val {
    uint32_t key_idx;
    uint8_t type;
    uint64_t intval;
    double fval;
    uint32_t ref_idx;
    const uint8_t *bytes;
    size_t blen;
};

struct nib_ctx {
    struct nib_obj *objs;
    uint32_t obj_cnt;
    struct nib_val *vals;
    uint32_t val_cnt;
    NSArray<NSString *> *classes;
    NSArray<NSString *> *keys;
    NSMutableDictionary<NSNumber *, id> *instances;
    __unsafe_unretained id owner;
    uint32_t owner_idx;
};

static NSString *nib_obj_string(struct nib_ctx *ctx, uint32_t idx) {
    if (idx >= ctx->obj_cnt) return nil;
    uint32_t start = ctx->objs[idx].val_idx, end = start + ctx->objs[idx].val_cnt;
    if (end > ctx->val_cnt) return nil;
    for (uint32_t i = start; i < end; i++) {
        if (ctx->vals[i].key_idx < ctx->keys.count &&
            [ctx->keys[ctx->vals[i].key_idx] isEqualToString:@"NS.bytes"] &&
            ctx->vals[i].type == 8 && ctx->vals[i].bytes) {
            return [[NSString alloc] initWithBytes:ctx->vals[i].bytes length:ctx->vals[i].blen encoding:NSUTF8StringEncoding];
        }
    }
    return nil;
}

static BOOL nib_obj_ref(struct nib_ctx *ctx, uint32_t idx, NSString *key, uint32_t *ref_out) {
    if (idx >= ctx->obj_cnt) return NO;
    uint32_t start = ctx->objs[idx].val_idx, end = start + ctx->objs[idx].val_cnt;
    if (end > ctx->val_cnt) return NO;
    for (uint32_t i = start; i < end; i++) {
        if (ctx->vals[i].key_idx < ctx->keys.count &&
            [ctx->keys[ctx->vals[i].key_idx] isEqualToString:key] &&
            ctx->vals[i].type == 10) {
            *ref_out = ctx->vals[i].ref_idx;
            return YES;
        }
    }
    return NO;
}

static BOOL nib_obj_bool(struct nib_ctx *ctx, uint32_t idx, NSString *key, BOOL *out) {
    if (idx >= ctx->obj_cnt) return NO;
    uint32_t start = ctx->objs[idx].val_idx, end = start + ctx->objs[idx].val_cnt;
    if (end > ctx->val_cnt) return NO;
    for (uint32_t i = start; i < end; i++) {
        if (ctx->vals[i].key_idx < ctx->keys.count &&
            [ctx->keys[ctx->vals[i].key_idx] isEqualToString:key]) {
            if (ctx->vals[i].type == 4) { *out = NO; return YES; }
            if (ctx->vals[i].type == 5) { *out = YES; return YES; }
            if (ctx->vals[i].type <= 3) { *out = ctx->vals[i].intval != 0; return YES; }
        }
    }
    return NO;
}

static BOOL nib_obj_int(struct nib_ctx *ctx, uint32_t idx, NSString *key, int64_t *out) {
    if (idx >= ctx->obj_cnt) return NO;
    uint32_t start = ctx->objs[idx].val_idx, end = start + ctx->objs[idx].val_cnt;
    if (end > ctx->val_cnt) return NO;
    for (uint32_t i = start; i < end; i++) {
        if (ctx->vals[i].key_idx < ctx->keys.count &&
            [ctx->keys[ctx->vals[i].key_idx] isEqualToString:key] &&
            ctx->vals[i].type <= 3) {
            *out = (int64_t)ctx->vals[i].intval;
            return YES;
        }
    }
    return NO;
}

static BOOL nib_obj_double(struct nib_ctx *ctx, uint32_t idx, NSString *key, double *out) {
    if (idx >= ctx->obj_cnt) return NO;
    uint32_t start = ctx->objs[idx].val_idx, end = start + ctx->objs[idx].val_cnt;
    if (end > ctx->val_cnt) return NO;
    for (uint32_t i = start; i < end; i++) {
        if (ctx->vals[i].key_idx < ctx->keys.count &&
            [ctx->keys[ctx->vals[i].key_idx] isEqualToString:key]) {
            if (ctx->vals[i].type == 6 || ctx->vals[i].type == 7) { *out = ctx->vals[i].fval; return YES; }
            if (ctx->vals[i].type <= 3) { *out = (double)(int64_t)ctx->vals[i].intval; return YES; }
        }
    }
    return NO;
}

static NSString *nib_obj_prop_string(struct nib_ctx *ctx, uint32_t idx, NSString *key) {
    uint32_t ref = 0;
    if (!nib_obj_ref(ctx, idx, key, &ref)) return nil;
    NSString *s = nib_obj_string(ctx, ref);
    if (s) return s;
    /* NSLocalizableString stores NSDev / NSKey. */
    uint32_t dev = 0;
    if (nib_obj_ref(ctx, ref, @"NSDev", &dev)) return nib_obj_string(ctx, dev);
    return nil;
}

static NSRect nib_obj_rect(struct nib_ctx *ctx, uint32_t idx) {
    NSString *fr = nib_obj_prop_string(ctx, idx, @"NSFrame");
    if (fr.length) return NSRectFromString(fr);
    NSString *sz = nib_obj_prop_string(ctx, idx, @"NSFrameSize");
    if (sz.length) {
        NSSize s = NSSizeFromString(sz);
        return NSMakeRect(0, 0, s.width, s.height);
    }
    return NSZeroRect;
}

static NSArray<NSNumber *> *nib_array_refs(struct nib_ctx *ctx, uint32_t arrIdx) {
    NSMutableArray<NSNumber *> *res = [NSMutableArray array];
    if (arrIdx >= ctx->obj_cnt) return res;
    uint32_t s = ctx->objs[arrIdx].val_idx, e = s + ctx->objs[arrIdx].val_cnt;
    if (e > ctx->val_cnt) return res;
    for (uint32_t j = s; j < e; j++) {
        if (ctx->vals[j].type == 10 && ctx->vals[j].key_idx < ctx->keys.count &&
            [ctx->keys[ctx->vals[j].key_idx] isEqualToString:@"UINibEncoderEmptyKey"]) {
            [res addObject:@(ctx->vals[j].ref_idx)];
        }
    }
    return res;
}

static NSFont *nib_obj_font(struct nib_ctx *ctx, uint32_t fontIdx) {
    if (fontIdx >= ctx->obj_cnt) return nil;
    double sz = 13.0;
    nib_obj_double(ctx, fontIdx, @"NSSize", &sz);
    if (sz <= 0) sz = 13.0;
    NSString *name = nib_obj_prop_string(ctx, fontIdx, @"NSName");
    if (name.length) {
        if ([name containsString:@"Bold"] || [name containsString:@"Semibold"] || [name containsString:@"Medium"])
            return [NSFont boldSystemFontOfSize:sz];
        NSFont *f = [NSFont fontWithName:name size:sz];
        if (f) return f;
    }
    return [NSFont systemFontOfSize:sz];
}

static NSColor *nib_obj_color(struct nib_ctx *ctx, uint32_t colIdx) {
    if (colIdx >= ctx->obj_cnt) return nil;
    NSString *name = nib_obj_prop_string(ctx, colIdx, @"NSColorName");
    if (name.length) {
        SEL sel = NSSelectorFromString(name);
        if ([[NSColor class] respondsToSelector:sel])
            return ((NSColor *(*)(id, SEL))objc_msgSend)([NSColor class], sel);
        if ([name isEqualToString:@"controlTextColor"] || [name isEqualToString:@"textColor"])
            return [NSColor labelColor];
    }
    return nil;
}

static NSImage *nib_obj_image(struct nib_ctx *ctx, uint32_t imgIdx) {
    if (imgIdx >= ctx->obj_cnt) return nil;
    NSString *name = nib_obj_prop_string(ctx, imgIdx, @"NSImageName")
                  ?: nib_obj_prop_string(ctx, imgIdx, @"NSResourceName");
    if (!name.length) return nil;
    NSImage *img = [NSImage imageNamed:name];
    if (!img && [[NSImage class] respondsToSelector:@selector(imageWithSystemSymbolName:accessibilityDescription:)])
        img = [NSImage imageWithSystemSymbolName:name accessibilityDescription:nil];
    return img;
}

static void nib_populate_subviews(struct nib_ctx *ctx, uint32_t idx, NSView *view);

static id nib_instantiate(struct nib_ctx *ctx, uint32_t idx) {
    if (idx >= ctx->obj_cnt) return nil;
    id existing = ctx->instances[@(idx)];
    if (existing) return existing;
    if (ctx->objs[idx].cls_idx >= ctx->classes.count) return nil;
    NSString *clsName = ctx->classes[ctx->objs[idx].cls_idx];

    if (idx == ctx->owner_idx && ctx->owner) return ctx->owner;
    if ([clsName isEqualToString:@"NSNibExternalObjectPlaceholder"]) {
        NSString *pid = nib_obj_prop_string(ctx, idx, @"NSExternalObjectPlaceholderIdentifier");
        if (ctx->owner && (!pid.length || [pid hasPrefix:@"UpstreamPlaceholder"])) return ctx->owner;
        return nil;
    }

    NSString *effectiveCls = clsName;
    Class swapClass = nil;
    if ([clsName isEqualToString:@"NSClassSwapper"]) {
        NSString *custom = nib_obj_prop_string(ctx, idx, @"NSClassName");
        NSString *orig = nib_obj_prop_string(ctx, idx, @"NSOriginalClassName");
        swapClass = custom.length ? NSClassFromString(custom) : nil;
        if (orig.length) {
            effectiveCls = orig;
        } else if (swapClass) {
            id obj = [swapClass isSubclassOfClass:[NSView class]]
                   ? [[swapClass alloc] initWithFrame:nib_obj_rect(ctx, idx)]
                   : [[swapClass alloc] init];
            if (obj) ctx->instances[@(idx)] = obj;
            return obj;
        }
    }
    if ([effectiveCls isEqualToString:@"NSCustomView"]) {
        NSString *custom = nib_obj_prop_string(ctx, idx, @"NSClassName");
        Class candidate = custom.length ? NSClassFromString(custom) : nil;
        if (!swapClass && candidate && [candidate isSubclassOfClass:[NSView class]]) swapClass = candidate;
        effectiveCls = @"NSView";
    }

    if ([effectiveCls isEqualToString:@"NSMenu"]) {
        NSString *title = nib_obj_prop_string(ctx, idx, @"NSTitle") ?: @"";
        Class menuCls = (swapClass && [swapClass isSubclassOfClass:[NSMenu class]]) ? swapClass : [NSMenu class];
        NSMenu *menu = [[menuCls alloc] initWithTitle:title];
        ctx->instances[@(idx)] = menu;
        uint32_t items_ref = 0;
        if (nib_obj_ref(ctx, idx, @"NSMenuItems", &items_ref)) {
            for (NSNumber *n in nib_array_refs(ctx, items_ref)) {
                id item = nib_instantiate(ctx, n.unsignedIntValue);
                if ([item isKindOfClass:[NSMenuItem class]]) [menu addItem:item];
            }
        }
        return menu;
    }

    if ([effectiveCls isEqualToString:@"NSMenuItem"]) {
        BOOL isSep = NO;
        nib_obj_bool(ctx, idx, @"NSIsSeparator", &isSep);
        Class itemCls = (swapClass && [swapClass isSubclassOfClass:[NSMenuItem class]]) ? swapClass : [NSMenuItem class];
        NSMenuItem *item = isSep ? [NSMenuItem separatorItem] : [[itemCls alloc] init];
        ctx->instances[@(idx)] = item;
        if (!isSep) {
            NSString *title = nib_obj_prop_string(ctx, idx, @"NSTitle");
            if (title) item.title = title;
            NSString *ke = nib_obj_prop_string(ctx, idx, @"NSKeyEquiv");
            if (ke) item.keyEquivalent = ke;
            int64_t mod = 0, tag = 0;
            if (nib_obj_int(ctx, idx, @"NSKeyEquivModMask", &mod)) item.keyEquivalentModifierMask = (NSEventModifierFlags)mod;
            if (nib_obj_int(ctx, idx, @"NSTag", &tag)) item.tag = (NSInteger)tag;
            BOOL hidden = NO, disabled = NO;
            if (nib_obj_bool(ctx, idx, @"NSIsHidden", &hidden) || nib_obj_bool(ctx, idx, @"NSHidden", &hidden))
                item.hidden = hidden;
            if (nib_obj_bool(ctx, idx, @"NSIsDisabled", &disabled)) item.enabled = !disabled;
            uint32_t sub_ref = 0;
            if (nib_obj_ref(ctx, idx, @"NSSubmenu", &sub_ref)) {
                id sub = nib_instantiate(ctx, sub_ref);
                if ([sub isKindOfClass:[NSMenu class]]) item.submenu = sub;
            }
        }
        return item;
    }

    if ([clsName isEqualToString:@"NSCustomObject"]) {
        NSString *custom = nib_obj_prop_string(ctx, idx, @"NSClassName");
        if ([custom isEqualToString:@"NSApplication"]) return [NSApplication sharedApplication];
        if ([custom isEqualToString:@"NSFontManager"]) return [NSFontManager sharedFontManager];
        if ([custom isEqualToString:@"NSFirstResponder"]) return nil;
        if (ctx->owner) {
            Class oc = custom.length ? NSClassFromString(custom) : nil;
            if (!oc || [ctx->owner isKindOfClass:oc]) return ctx->owner;
        }
        Class c = custom.length ? NSClassFromString(custom) : nil;
        if (c) {
            id obj = [[c alloc] init];
            if (obj) ctx->instances[@(idx)] = obj;
            return obj;
        }
        return nil;
    }

    if ([effectiveCls isEqualToString:@"NSGridRow"]) {
        Class grCls = NSClassFromString(@"NSGridRow");
        if (!grCls) return nil;
        id row = [[grCls alloc] init];
        ctx->instances[@(idx)] = row;
        uint32_t cells_ref = 0;
        if (nib_obj_ref(ctx, idx, @"NSGrid_cells", &cells_ref)) {
            NSMutableArray *cells = [row valueForKey:@"cells"];
            for (NSNumber *n in nib_array_refs(ctx, cells_ref)) {
                id cell = nib_instantiate(ctx, n.unsignedIntValue);
                if (cell && [cells isKindOfClass:[NSMutableArray class]]) [cells addObject:cell];
            }
        }
        BOOL hidden = NO;
        if (nib_obj_bool(ctx, idx, @"NSGrid_hidden", &hidden) && hidden)
            ((void (*)(id, SEL, BOOL))objc_msgSend)(row, @selector(setHidden:), YES);
        return row;
    }

    if ([effectiveCls isEqualToString:@"NSGridCell"]) {
        Class gcCls = NSClassFromString(@"NSGridCell");
        if (!gcCls) return nil;
        id cell = [[gcCls alloc] init];
        ctx->instances[@(idx)] = cell;
        uint32_t cv_ref = 0;
        if (nib_obj_ref(ctx, idx, @"NSGrid_content", &cv_ref)) {
            id cv = nib_instantiate(ctx, cv_ref);
            if ([cv isKindOfClass:[NSView class]])
                ((void (*)(id, SEL, id))objc_msgSend)(cell, @selector(setContentView:), cv);
        }
        return cell;
    }

    if ([effectiveCls isEqualToString:@"NSLayoutConstraint"]) {
        uint32_t first_ref = 0, second_ref = 0;
        if (!nib_obj_ref(ctx, idx, @"NSFirstItem", &first_ref)) return nil;
        id firstItem = nib_instantiate(ctx, first_ref);
        if (!firstItem) return nil;
        int64_t firstAttr = NSLayoutAttributeNotAnAttribute, secondAttr = NSLayoutAttributeNotAnAttribute,
                rel = NSLayoutRelationEqual;
        nib_obj_int(ctx, idx, @"NSFirstAttribute", &firstAttr);
        nib_obj_int(ctx, idx, @"NSRelation", &rel);
        id secondItem = nil;
        if (nib_obj_ref(ctx, idx, @"NSSecondItem", &second_ref)) {
            secondItem = nib_instantiate(ctx, second_ref);
            nib_obj_int(ctx, idx, @"NSSecondAttribute", &secondAttr);
        }
        double mult = 1.0, constant = 0.0, prio = NSLayoutPriorityRequired;
        nib_obj_double(ctx, idx, @"NSMultiplier", &mult);
        nib_obj_double(ctx, idx, @"NSConstant", &constant);
        NSLayoutConstraint *c = [NSLayoutConstraint constraintWithItem:firstItem
                                                             attribute:(NSLayoutAttribute)firstAttr
                                                             relatedBy:(NSLayoutRelation)rel
                                                                toItem:secondItem
                                                             attribute:(NSLayoutAttribute)secondAttr
                                                            multiplier:mult
                                                              constant:constant];
        if (nib_obj_double(ctx, idx, @"NSPriority", &prio)) c.priority = (NSLayoutPriority)prio;
        NSString *ident = nib_obj_prop_string(ctx, idx, @"NSIdentifier");
        if (ident.length) c.identifier = ident;
        if (c) ctx->instances[@(idx)] = c;
        return c;
    }

    if ([effectiveCls isEqualToString:@"NSWindowTemplate"]) {
        NSRect fr = nib_obj_rect(ctx, idx);
        NSString *wr = nib_obj_prop_string(ctx, idx, @"NSWindowRect");
        if (wr.length) fr = NSRectFromString(wr);
        if (fr.size.width <= 0) fr.size.width = 480;
        if (fr.size.height <= 0) fr.size.height = 320;
        int64_t style = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable;
        nib_obj_int(ctx, idx, @"NSWindowStyleMask", &style);
        NSString *winClsName = nib_obj_prop_string(ctx, idx, @"NSWindowClass");
        Class winCls = winClsName.length ? NSClassFromString(winClsName) : nil;
        if (!winCls || ![winCls isSubclassOfClass:[NSWindow class]])
            winCls = [NSWindow class];
        NSWindow *win = [[winCls alloc] initWithContentRect:fr styleMask:(NSWindowStyleMask)style
                                                    backing:NSBackingStoreBuffered defer:NO];
        ctx->instances[@(idx)] = win;
        NSString *title = nib_obj_prop_string(ctx, idx, @"NSWindowTitle");
        if (title) win.title = title;
        NSString *minStr = nib_obj_prop_string(ctx, idx, @"NSMinSize");
        if (minStr.length) win.minSize = NSSizeFromString(minStr);
        NSString *cminStr = nib_obj_prop_string(ctx, idx, @"NSWindowContentMinSize");
        if (cminStr.length) win.contentMinSize = NSSizeFromString(cminStr);
        NSString *autosave = nib_obj_prop_string(ctx, idx, @"NSFrameAutosaveName");
        if (autosave.length) [win setFrameAutosaveName:autosave];
        uint32_t cv_ref = 0;
        if (nib_obj_ref(ctx, idx, @"NSWindowView", &cv_ref)) {
            id cv = nib_instantiate(ctx, cv_ref);
            if ([cv isKindOfClass:[NSView class]]) win.contentView = cv;
        }
        return win;
    }

    /* ---- NSView & NSControl subclasses ---- */
    Class viewCls = (swapClass && [swapClass isSubclassOfClass:[NSView class]]) ? swapClass : NSClassFromString(effectiveCls);
    if (!viewCls && ([effectiveCls hasSuffix:@"View"] || [effectiveCls hasSuffix:@"Control"] || [effectiveCls hasSuffix:@"Button"] || [effectiveCls hasSuffix:@"Field"]))
        viewCls = [NSView class];
    if (viewCls && [viewCls isSubclassOfClass:[NSView class]]) {
        NSRect fr = nib_obj_rect(ctx, idx);
        NSView *v = [[viewCls alloc] initWithFrame:fr];
        if (!v) return nil;
        ctx->instances[@(idx)] = v;

        int64_t vflags = 0, tag = 0;
        if (nib_obj_int(ctx, idx, @"NSvFlags", &vflags)) {
            if (vflags & 0x80000000LL) v.hidden = YES;
        }
        BOOL hidden = NO;
        if (nib_obj_bool(ctx, idx, @"NSHidden", &hidden) && hidden) v.hidden = YES;
        if ([v isKindOfClass:[NSControl class]]) {
            NSControl *ctl = (NSControl *)v;
            BOOL enabled = YES;
            if (nib_obj_bool(ctx, idx, @"NSEnabled", &enabled)) ctl.enabled = enabled;
            if (nib_obj_int(ctx, idx, @"NSTag", &tag)) ctl.tag = (NSInteger)tag;
        }

        uint32_t cell_ref = 0;
        BOOL hasCell = nib_obj_ref(ctx, idx, @"NSCell", &cell_ref);
        if (hasCell) {
            int64_t ctag = 0;
            if (nib_obj_int(ctx, cell_ref, @"NSTag", &ctag) && [v isKindOfClass:[NSControl class]])
                ((NSControl *)v).tag = (NSInteger)ctag;
        }

        if ([v isKindOfClass:[NSPopUpButton class]]) {
            NSPopUpButton *pu = (NSPopUpButton *)v;
            if (hasCell) {
                uint32_t m_ref = 0;
                if (nib_obj_ref(ctx, cell_ref, @"NSMenu", &m_ref)) {
                    id m = nib_instantiate(ctx, m_ref);
                    if ([m isKindOfClass:[NSMenu class]]) pu.menu = m;
                }
                uint32_t sel_ref = 0;
                if (nib_obj_ref(ctx, cell_ref, @"NSMenuItem", &sel_ref)) {
                    id selItem = nib_instantiate(ctx, sel_ref);
                    if ([selItem isKindOfClass:[NSMenuItem class]] && [pu respondsToSelector:@selector(selectItem:)])
                        ((void (*)(id, SEL, id))objc_msgSend)(pu, @selector(selectItem:), selItem);
                }
            }
        } else if ([v isKindOfClass:[NSButton class]]) {
            NSButton *btn = (NSButton *)v;
            if (hasCell) {
                NSString *title = nib_obj_prop_string(ctx, cell_ref, @"NSContents");
                if (title) btn.title = title;
                int64_t auxType = -1, bezel = -1, cflags = 0, bflags = 0, bflags2 = 0;
                if (nib_obj_int(ctx, cell_ref, @"NSAuxButtonType", &auxType)) {
                    if (auxType == 3) btn.buttonType = NSButtonTypeSwitch;
                    else if (auxType == 4) btn.buttonType = NSButtonTypeRadio;
                    else if (auxType == 1) btn.buttonType = NSButtonTypePushOnPushOff;
                    else if (auxType == 7) btn.buttonType = NSButtonTypeMomentaryPushIn;
                }
                if (nib_obj_int(ctx, cell_ref, @"NSBezelStyle", &bezel) && bezel >= 0)
                    btn.bezelStyle = (NSBezelStyle)bezel;
                if (nib_obj_int(ctx, cell_ref, @"NSButtonFlags", &bflags)) {
                    if ((bflags & 0x00800000LL) == 0 && auxType != 3 && auxType != 4) {
                        /* Bordered bit in NSButtonFlags (0x800000 = bordered in IB nibs). */
                    }
                    if (bflags & 0x40000000LL) btn.state = NSControlStateValueOn;
                }
                (void)bflags2;
                if (nib_obj_int(ctx, cell_ref, @"NSCellFlags", &cflags)) {
                    if (cflags & 0x80000000LL) btn.state = NSControlStateValueOn;
                }
                uint32_t f_ref = 0;
                if (nib_obj_ref(ctx, cell_ref, @"NSSupport", &f_ref)) {
                    NSFont *f = nib_obj_font(ctx, f_ref);
                    if (f) btn.font = f;
                }
                uint32_t img_ref = 0;
                if (nib_obj_ref(ctx, cell_ref, @"NSNormalImage", &img_ref)) {
                    NSImage *img = nib_obj_image(ctx, img_ref);
                    if (img) btn.image = img;
                }
            }
        } else if ([v isKindOfClass:[NSTextField class]]) {
            NSTextField *tf = (NSTextField *)v;
            if (hasCell) {
                NSString *str = nib_obj_prop_string(ctx, cell_ref, @"NSContents");
                if (str) tf.stringValue = str;
                NSString *ph = nib_obj_prop_string(ctx, cell_ref, @"NSPlaceholderString");
                if (ph) tf.placeholderString = ph;
                int64_t cflags = 0, cflags2 = 0;
                BOOL editable = NO, bezeled = NO, drawsBg = NO;
                if (nib_obj_int(ctx, cell_ref, @"NSCellFlags", &cflags)) {
                    editable = (cflags & 0x08000000LL) != 0;
                    bezeled = (cflags & 0x40000000LL) != 0;
                    drawsBg = (cflags & 0x00200000LL) != 0;
                }
                if (nib_obj_int(ctx, cell_ref, @"NSCellFlags2", &cflags2)) {
                    NSInteger alignBits = (NSInteger)((cflags2 >> 26) & 0x7);
                    if (alignBits == 1) tf.alignment = NSTextAlignmentRight;
                    else if (alignBits == 2) tf.alignment = NSTextAlignmentCenter;
                }
                tf.editable = editable;
                tf.selectable = editable;
                tf.bezeled = bezeled;
                if (!bezeled) tf.bordered = NO;
                tf.drawsBackground = drawsBg || bezeled;
                uint32_t f_ref = 0;
                if (nib_obj_ref(ctx, cell_ref, @"NSSupport", &f_ref)) {
                    NSFont *f = nib_obj_font(ctx, f_ref);
                    if (f) tf.font = f;
                }
                uint32_t col_ref = 0;
                if (nib_obj_ref(ctx, cell_ref, @"NSTextColor", &col_ref)) {
                    NSColor *c = nib_obj_color(ctx, col_ref);
                    if (c) tf.textColor = c;
                }
            }
        } else if ([v isKindOfClass:[NSSlider class]]) {
            NSSlider *sl = (NSSlider *)v;
            if (hasCell) {
                double mn = 0, mx = 100, val = 50;
                if (nib_obj_double(ctx, cell_ref, @"NSMinValue", &mn))
                    ((void (*)(id, SEL, double))objc_msgSend)(sl, @selector(setMinValue:), mn);
                if (nib_obj_double(ctx, cell_ref, @"NSMaxValue", &mx))
                    ((void (*)(id, SEL, double))objc_msgSend)(sl, @selector(setMaxValue:), mx);
                if (nib_obj_double(ctx, cell_ref, @"NSValue", &val)) sl.doubleValue = val;
                int64_t ticks = 0;
                if (nib_obj_int(ctx, cell_ref, @"NSNumberOfTickMarks", &ticks) && ticks > 0 &&
                    [sl respondsToSelector:@selector(setNumberOfTickMarks:)])
                    ((void (*)(id, SEL, NSInteger))objc_msgSend)(sl, @selector(setNumberOfTickMarks:), (NSInteger)ticks);
            }
        } else if ([v isKindOfClass:[NSImageView class]]) {
            NSImageView *iv = (NSImageView *)v;
            if (hasCell) {
                uint32_t img_ref = 0;
                if (nib_obj_ref(ctx, cell_ref, @"NSContents", &img_ref)) {
                    NSImage *img = nib_obj_image(ctx, img_ref);
                    if (img) iv.image = img;
                }
            }
        } else if ([effectiveCls isEqualToString:@"NSBox"] && [v respondsToSelector:@selector(setBoxType:)]) {
            int64_t bt = 0;
            if (nib_obj_int(ctx, idx, @"NSBoxType", &bt))
                ((void (*)(id, SEL, NSInteger))objc_msgSend)(v, @selector(setBoxType:), (NSInteger)bt);
            NSString *t = nib_obj_prop_string(ctx, idx, @"NSTitle");
            if (t && [v respondsToSelector:@selector(setTitle:)])
                ((void (*)(id, SEL, id))objc_msgSend)(v, @selector(setTitle:), t);
        } else if ([v isKindOfClass:[NSScrollView class]]) {
            NSScrollView *sv = (NSScrollView *)v;
            int64_t sflags = 0;
            BOOL hasFlags = nib_obj_int(ctx, idx, @"NSsFlags", &sflags);
            if (hasFlags) {
                sv.borderType = (NSBorderType)(sflags & 0x3);
                sv.hasVerticalScroller = (sflags & 0x10) != 0;
                sv.hasHorizontalScroller = (sflags & 0x20) != 0;
                sv.autohidesScrollers = (sflags & 0x200) != 0;
            }
            uint32_t cv_ref = 0;
            if (nib_obj_ref(ctx, idx, @"NSContentView", &cv_ref)) {
                id cv = nib_instantiate(ctx, cv_ref);
                if ([cv isKindOfClass:[NSClipView class]]) sv.contentView = cv;
            }
            uint32_t vs_ref = 0, hs_ref = 0;
            if (nib_obj_ref(ctx, idx, @"NSVScroller", &vs_ref)) {
                id vs = nib_instantiate(ctx, vs_ref);
                if ([vs isKindOfClass:[NSScroller class]]) {
                    sv.verticalScroller = vs;
                    if (!hasFlags) sv.hasVerticalScroller = YES;
                }
            }
            if (nib_obj_ref(ctx, idx, @"NSHScroller", &hs_ref)) {
                id hs = nib_instantiate(ctx, hs_ref);
                if ([hs isKindOfClass:[NSScroller class]]) {
                    sv.horizontalScroller = hs;
                    if (!hasFlags) sv.hasHorizontalScroller = YES;
                }
            }
            uint32_t doc_ref = 0;
            if (nib_obj_ref(ctx, idx, @"NSDocumentView", &doc_ref) ||
                nib_obj_ref(ctx, idx, @"NSDocView", &doc_ref)) {
                id dv = nib_instantiate(ctx, doc_ref);
                if ([dv isKindOfClass:[NSView class]] && dv != sv) sv.documentView = dv;
            }
        } else if ([v isKindOfClass:[NSClipView class]]) {
            uint32_t doc_ref = 0;
            if (nib_obj_ref(ctx, idx, @"NSDocView", &doc_ref) ||
                nib_obj_ref(ctx, idx, @"NSDocumentView", &doc_ref)) {
                id doc = nib_instantiate(ctx, doc_ref);
                if ([doc isKindOfClass:[NSView class]] && doc != v) ((NSClipView *)v).documentView = doc;
            }
        }

        nib_populate_subviews(ctx, idx, v);
        NSString *boundsStr = nib_obj_prop_string(ctx, idx, @"NSBounds");
        if (boundsStr.length) v.bounds = NSRectFromString(boundsStr);
        BOOL tamic = YES;
        if (nib_obj_bool(ctx, idx, @"NSViewTranslatesAutoresizingMaskIntoConstraints", &tamic))
            v.translatesAutoresizingMaskIntoConstraints = tamic;
        uint32_t cons_ref = 0;
        if (nib_obj_ref(ctx, idx, @"NSViewConstraints", &cons_ref)) {
            for (NSNumber *n in nib_array_refs(ctx, cons_ref)) {
                id c = nib_instantiate(ctx, n.unsignedIntValue);
                if ([c isKindOfClass:[NSLayoutConstraint class]]) [v addConstraint:c];
            }
        }
        if ([effectiveCls isEqualToString:@"NSGridView"]) {
            uint32_t rows_ref = 0;
            if (nib_obj_ref(ctx, idx, @"NSGrid_rows", &rows_ref)) {
                for (NSNumber *n in nib_array_refs(ctx, rows_ref))
                    (void)nib_instantiate(ctx, n.unsignedIntValue);
            }
        }
        return v;
    }

    return nil;
}

static void nib_populate_subviews(struct nib_ctx *ctx, uint32_t idx, NSView *view) {
    uint32_t subs_ref = 0;
    if (!nib_obj_ref(ctx, idx, @"NSSubviews", &subs_ref)) return;
    for (NSNumber *n in nib_array_refs(ctx, subs_ref)) {
        id sub = nib_instantiate(ctx, n.unsignedIntValue);
        if ([sub isKindOfClass:[NSView class]] && sub != view && ((NSView *)sub).superview != view) {
            if ([view isKindOfClass:[NSScrollView class]] && [sub isKindOfClass:[NSClipView class]]) {
                ((NSScrollView *)view).contentView = sub;
            } else if ([view isKindOfClass:[NSClipView class]] && !((NSClipView *)view).documentView) {
                ((NSClipView *)view).documentView = sub;
            } else {
                [view addSubview:sub];
            }
        }
    }
}

static void nib_load_archive(NSData *data, NSApplication *app) {
    const uint8_t *buf = data.bytes;
    size_t len = data.length;
    if (len < 50 || memcmp(buf, "NIBArchive", 10) != 0) return;

    uint32_t obj_cnt = nib_u32(buf + 18), obj_off = nib_u32(buf + 22);
    uint32_t key_cnt = nib_u32(buf + 26), key_off = nib_u32(buf + 30);
    uint32_t val_cnt = nib_u32(buf + 34), val_off = nib_u32(buf + 38);
    uint32_t cls_cnt = nib_u32(buf + 42), cls_off = nib_u32(buf + 46);
    if (obj_cnt > 100000 || key_cnt > 100000 || val_cnt > 500000 || cls_cnt > 50000) return;

    NSMutableArray<NSString *> *classes = [NSMutableArray arrayWithCapacity:cls_cnt];
    size_t pos = cls_off;
    for (uint32_t i = 0; i < cls_cnt; i++) {
        uint64_t nlen = 0, ec = 0;
        if (!nib_read_varint(buf, len, &pos, &nlen) || !nib_read_varint(buf, len, &pos, &ec)) return;
        if (ec > 1024 || pos + ec * 4 + nlen > len) return;
        pos += (size_t)ec * 4;
        size_t slen = nlen > 0 && buf[pos + nlen - 1] == 0 ? (size_t)nlen - 1 : (size_t)nlen;
        NSString *s = [[NSString alloc] initWithBytes:buf + pos length:slen encoding:NSUTF8StringEncoding] ?: @"";
        [classes addObject:s];
        pos += (size_t)nlen;
    }

    NSMutableArray<NSString *> *keys = [NSMutableArray arrayWithCapacity:key_cnt];
    pos = key_off;
    for (uint32_t i = 0; i < key_cnt; i++) {
        uint64_t klen = 0;
        if (!nib_read_varint(buf, len, &pos, &klen) || pos + klen > len) return;
        NSString *s = [[NSString alloc] initWithBytes:buf + pos length:(size_t)klen encoding:NSUTF8StringEncoding] ?: @"";
        [keys addObject:s];
        pos += (size_t)klen;
    }

    struct nib_obj *objs = calloc(obj_cnt ?: 1, sizeof *objs);
    struct nib_val *vals = calloc(val_cnt ?: 1, sizeof *vals);
    if (!objs || !vals) { free(objs); free(vals); return; }

    pos = obj_off;
    BOOL ok = YES;
    for (uint32_t i = 0; i < obj_cnt; i++) {
        uint64_t ci = 0, vi = 0, vc = 0;
        if (!nib_read_varint(buf, len, &pos, &ci) ||
            !nib_read_varint(buf, len, &pos, &vi) ||
            !nib_read_varint(buf, len, &pos, &vc)) { ok = NO; break; }
        objs[i] = (struct nib_obj){ (uint32_t)ci, (uint32_t)vi, (uint32_t)vc };
    }

    pos = val_off;
    for (uint32_t i = 0; ok && i < val_cnt; i++) {
        uint64_t ki = 0;
        if (!nib_read_varint(buf, len, &pos, &ki) || pos >= len) { ok = NO; break; }
        uint8_t vt = buf[pos++];
        vals[i].key_idx = (uint32_t)ki;
        vals[i].type = vt;
        switch (vt) {
        case 0: if (pos + 1 > len) ok = NO; else { vals[i].intval = buf[pos]; pos += 1; } break;
        case 1: if (pos + 2 > len) ok = NO; else { uint16_t v; memcpy(&v, buf + pos, 2); vals[i].intval = v; pos += 2; } break;
        case 2: if (pos + 4 > len) ok = NO; else { vals[i].intval = nib_u32(buf + pos); pos += 4; } break;
        case 3: if (pos + 8 > len) ok = NO; else { uint64_t v; memcpy(&v, buf + pos, 8); vals[i].intval = v; pos += 8; } break;
        case 4: case 5: case 9: break;
        case 6: if (pos + 4 > len) ok = NO; else { float v; memcpy(&v, buf + pos, 4); vals[i].fval = v; pos += 4; } break;
        case 7: if (pos + 8 > len) ok = NO; else { double v; memcpy(&v, buf + pos, 8); vals[i].fval = v; pos += 8; } break;
        case 8: {
            uint64_t blen = 0;
            if (!nib_read_varint(buf, len, &pos, &blen) || pos + blen > len) { ok = NO; break; }
            vals[i].bytes = buf + pos;
            vals[i].blen = (size_t)blen;
            pos += (size_t)blen;
            break;
        }
        case 10:
            if (pos + 4 > len) { ok = NO; break; }
            vals[i].ref_idx = nib_u32(buf + pos);
            pos += 4;
            break;
        default: ok = NO; break;
        }
    }

    if (ok) {
        struct nib_ctx ctx = { objs, obj_cnt, vals, val_cnt, classes, keys, [NSMutableDictionary dictionary], nil, UINT32_MAX };
        uint32_t delegate_idx = UINT32_MAX;
        id delegate = nil;

        /* 1. Find NSApplication -> delegate outlet and instantiate delegate. */
        for (uint32_t i = 0; i < obj_cnt; i++) {
            if (objs[i].cls_idx >= classes.count) continue;
            if (![classes[objs[i].cls_idx] isEqualToString:@"NSNibOutletConnector"]) continue;
            NSString *lbl = nib_obj_prop_string(&ctx, i, @"NSLabel");
            if (![lbl isEqualToString:@"delegate"]) continue;
            uint32_t src_ref = 0, dst_ref = 0;
            if (!nib_obj_ref(&ctx, i, @"NSSource", &src_ref) ||
                !nib_obj_ref(&ctx, i, @"NSDestination", &dst_ref)) continue;
            NSString *src_cls = nib_obj_prop_string(&ctx, src_ref, @"NSClassName");
            if (!src_cls.length) continue;
            if (![src_cls isEqualToString:@"NSApplication"]) {
                Class c = NSClassFromString(src_cls);
                if (!c || ![c isSubclassOfClass:[NSApplication class]]) continue;
            }
            delegate = nib_instantiate(&ctx, dst_ref);
            if (delegate) {
                delegate_idx = dst_ref;
                ctx.instances[@(src_ref)] = app;
                break;
            }
        }

        /* 1b. Instantiate any other top-level custom controller objects (e.g. KYAAppController). */
        NSMutableArray *extraControllers = [NSMutableArray array];
        for (uint32_t i = 0; i < obj_cnt; i++) {
            if (i == delegate_idx || objs[i].cls_idx >= classes.count) continue;
            NSString *cname = classes[objs[i].cls_idx];
            if (![cname isEqualToString:@"NSCustomObject"] && ![cname isEqualToString:@"NSClassSwapper"]) continue;
            NSString *origCls = nib_obj_prop_string(&ctx, i, @"NSOriginalClassName");
            if (origCls.length && ![origCls isEqualToString:@"NSObject"]) continue;
            NSString *clsName = nib_obj_prop_string(&ctx, i, @"NSClassName");
            if (!clsName.length || [clsName isEqualToString:@"NSApplication"] ||
                [clsName isEqualToString:@"NSObject"] || [clsName isEqualToString:@"NSFontManager"] ||
                [clsName isEqualToString:@"NSFirstResponder"]) continue;
            Class c = NSClassFromString(clsName);
            if (!c || [c isSubclassOfClass:[NSApplication class]] || [c isSubclassOfClass:[NSMenu class]] ||
                [c isSubclassOfClass:[NSMenuItem class]] || [c isSubclassOfClass:[NSView class]] ||
                [c isSubclassOfClass:[NSWindow class]]) continue;
            id obj = nib_instantiate(&ctx, i);
            if (obj) {
                bn_retain_root(obj);
                [extraControllers addObject:obj];
                if (getenv("BITTEN_NIB_DEBUG"))
                    fprintf(stderr, "bitten: nib instantiated controller %s (%p)\n", clsName.UTF8String, (__bridge void *)obj);
            }
        }

        /* 2. Wire mainMenu and all delegate/controller IBOutlets (NSMenu, NSMenuItem, etc.). */
        for (uint32_t i = 0; i < obj_cnt; i++) {
            if (objs[i].cls_idx >= classes.count) continue;
            NSString *cname = classes[objs[i].cls_idx];
            if ([cname isEqualToString:@"NSNibOutletConnector"]) {
                NSString *lbl = nib_obj_prop_string(&ctx, i, @"NSLabel");
                uint32_t src_ref = 0, dst_ref = 0;
                if (!lbl.length || !nib_obj_ref(&ctx, i, @"NSSource", &src_ref) ||
                    !nib_obj_ref(&ctx, i, @"NSDestination", &dst_ref)) continue;
                id srcObj = (src_ref == delegate_idx) ? delegate : ctx.instances[@(src_ref)];
                if (srcObj && srcObj != app) {
                    id dst = nib_instantiate(&ctx, dst_ref);
                    if (dst) {
                        bn_retain_root(dst);
                        bn_set_outlet(srcObj, lbl, dst);
                    }
                } else if ([lbl isEqualToString:@"mainMenu"] && !app.mainMenu) {
                    id dst = nib_instantiate(&ctx, dst_ref);
                    if ([dst isKindOfClass:[NSMenu class]]) app.mainMenu = dst;
                }
            } else if ([cname isEqualToString:@"NSNibControlConnector"]) {
                NSString *lbl = nib_obj_prop_string(&ctx, i, @"NSLabel");
                uint32_t src_ref = 0, dst_ref = 0;
                if (!lbl.length || !nib_obj_ref(&ctx, i, @"NSSource", &src_ref) ||
                    !nib_obj_ref(&ctx, i, @"NSDestination", &dst_ref)) continue;
                id src = ctx.instances[@(src_ref)];
                id dst = ctx.instances[@(dst_ref)];
                if ([src isKindOfClass:[NSMenuItem class]]) {
                    ((NSMenuItem *)src).action = NSSelectorFromString(lbl);
                    if (dst) ((NSMenuItem *)src).target = dst;
                }
            }
        }

        if (delegate) {
            bn_retain_root(delegate);
            app.delegate = delegate;
            if (getenv("BITTEN_NIB_DEBUG"))
                fprintf(stderr, "bitten: nib set delegate %s (%p)\n", object_getClassName(delegate), (__bridge void *)delegate);
            if ([delegate respondsToSelector:@selector(awakeFromNib)])
                ((void (*)(id, SEL))objc_msgSend)(delegate, @selector(awakeFromNib));
        }
        for (id ctrl in extraControllers) {
            if (ctrl != delegate && [ctrl respondsToSelector:@selector(awakeFromNib)])
                ((void (*)(id, SEL))objc_msgSend)(ctrl, @selector(awakeFromNib));
        }
    }

    free(objs);
    free(vals);
}

/* ---- NSKeyedArchiver (bplist00) parser ---- */

static id plist_deref(NSArray *objs, id v) {
    if ([v isKindOfClass:[NSDictionary class]]) {
        NSNumber *uid = ((NSDictionary *)v)[@"CF$UID"];
        if ([uid isKindOfClass:[NSNumber class]]) {
            NSUInteger idx = uid.unsignedIntegerValue;
            if (idx < objs.count) return objs[idx];
        }
    }
    return v;
}

static void nib_load_bplist(NSData *data, NSApplication *app) {
    id plist = [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:NULL];
    if (![plist isKindOfClass:[NSDictionary class]]) return;
    NSArray *objs = plist[@"$objects"];
    if (![objs isKindOfClass:[NSArray class]]) return;
    for (id item in objs) {
        if (![item isKindOfClass:[NSDictionary class]]) continue;
        NSDictionary *d = item;
        id cls = plist_deref(objs, d[@"$class"]);
        if (![cls isKindOfClass:[NSDictionary class]]) continue;
        if (![cls[@"$classname"] isEqualToString:@"NSNibOutletConnector"]) continue;
        id lbl = plist_deref(objs, d[@"NSLabel"]);
        if (![lbl isKindOfClass:[NSString class]] || ![lbl isEqualToString:@"delegate"]) continue;
        id src = plist_deref(objs, d[@"NSSource"]);
        id dst = plist_deref(objs, d[@"NSDestination"]);
        if (![src isKindOfClass:[NSDictionary class]] || ![dst isKindOfClass:[NSDictionary class]]) continue;
        id srcCls = plist_deref(objs, ((NSDictionary *)src)[@"NSClassName"]);
        if (![srcCls isKindOfClass:[NSString class]]) continue;
        if (![srcCls isEqualToString:@"NSApplication"]) {
            Class c = NSClassFromString(srcCls);
            if (!c || ![c isSubclassOfClass:[NSApplication class]]) continue;
        }
        id dstCls = plist_deref(objs, ((NSDictionary *)dst)[@"NSClassName"]);
        if ([dstCls isKindOfClass:[NSString class]] && ((NSString *)dstCls).length) {
            Class delClass = NSClassFromString(dstCls);
            id delegate = delClass ? [[delClass alloc] init] : nil;
            if (delegate) {
                bn_retain_root(delegate);
                app.delegate = delegate;
                if ([delegate respondsToSelector:@selector(awakeFromNib)])
                    ((void (*)(id, SEL))objc_msgSend)(delegate, @selector(awakeFromNib));
            }
            return;
        }
    }
}

void _bn_load_main_nib_or_storyboard(NSApplication *app) {
    if (getenv("BITTEN_NIB_DEBUG"))
        fprintf(stderr, "bitten: _bn_load_main_nib_or_storyboard app=%p del=%p\n", (__bridge void *)app, (__bridge void *)app.delegate);
    if (!app || app.delegate) return;
    NSBundle *bundle = [NSBundle mainBundle];
    NSDictionary *info = bundle.infoDictionary;
    NSString *nibPath = nil;

    NSString *sb = info[@"NSMainStoryboardFile"];
    if ([sb isKindOfClass:[NSString class]] && sb.length) {
        NSString *sbDir = [bundle pathForResource:sb ofType:@"storyboardc"];
        if (sbDir) {
            NSString *cand = [sbDir stringByAppendingPathComponent:@"MainMenu.nib"];
            if ([[NSFileManager defaultManager] fileExistsAtPath:cand]) nibPath = cand;
        }
    }
    if (!nibPath) {
        NSString *nib = info[@"NSMainNibFile"];
        if ([nib isKindOfClass:[NSString class]] && nib.length) {
            NSString *p = [bundle pathForResource:nib ofType:@"nib"];
            if (p) {
                BOOL isDir = NO;
                if ([[NSFileManager defaultManager] fileExistsAtPath:p isDirectory:&isDir]) {
                    if (isDir) {
                        NSString *k1 = [p stringByAppendingPathComponent:@"keyedobjects.nib"];
                        NSString *k2 = [p stringByAppendingPathComponent:@"keyedobjects-101300.nib"];
                        if ([[NSFileManager defaultManager] fileExistsAtPath:k1]) nibPath = k1;
                        else if ([[NSFileManager defaultManager] fileExistsAtPath:k2]) nibPath = k2;
                    } else {
                        nibPath = p;
                    }
                }
            }
        }
    }
    if (getenv("BITTEN_NIB_DEBUG"))
        fprintf(stderr, "bitten: nibPath=%s (sb=%s nib=%s)\n", nibPath.UTF8String ?: "(nil)",
                [sb isKindOfClass:[NSString class]] ? sb.UTF8String : "(nil)",
                [info[@"NSMainNibFile"] isKindOfClass:[NSString class]] ? [info[@"NSMainNibFile"] UTF8String] : "(nil)");
    if (!nibPath) return;

    NSData *data = [NSData dataWithContentsOfFile:nibPath];
    if (!data) return;
    if (data.length >= 10 && memcmp(data.bytes, "NIBArchive", 10) == 0)
        nib_load_archive(data, app);
    else if (data.length >= 8 && memcmp(data.bytes, "bplist00", 8) == 0)
        nib_load_bplist(data, app);
}

static NSString *nib_resolve_file(NSString *path) {
    if (!path.length) return nil;
    BOOL isDir = NO;
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:path isDirectory:&isDir]) return nil;
    if (!isDir) return path;
    NSArray<NSString *> *cands = @[@"keyedobjects.nib", @"keyedobjects-110000.nib", @"keyedobjects-101300.nib", @"runtime.nib"];
    for (NSString *c in cands) {
        NSString *p = [path stringByAppendingPathComponent:c];
        if ([fm fileExistsAtPath:p]) return p;
    }
    return nil;
}

static BOOL nib_parse_archive(NSData *data, struct nib_ctx *out_ctx) {
    const uint8_t *buf = data.bytes;
    size_t len = data.length;
    if (len < 50 || memcmp(buf, "NIBArchive", 10) != 0) return NO;

    uint32_t obj_cnt = nib_u32(buf + 18), obj_off = nib_u32(buf + 22);
    uint32_t key_cnt = nib_u32(buf + 26), key_off = nib_u32(buf + 30);
    uint32_t val_cnt = nib_u32(buf + 34), val_off = nib_u32(buf + 38);
    uint32_t cls_cnt = nib_u32(buf + 42), cls_off = nib_u32(buf + 46);
    if (obj_cnt > 100000 || key_cnt > 100000 || val_cnt > 500000 || cls_cnt > 50000) return NO;

    NSMutableArray<NSString *> *classes = [NSMutableArray arrayWithCapacity:cls_cnt];
    size_t pos = cls_off;
    for (uint32_t i = 0; i < cls_cnt; i++) {
        uint64_t nlen = 0, ec = 0;
        if (!nib_read_varint(buf, len, &pos, &nlen) || !nib_read_varint(buf, len, &pos, &ec)) return NO;
        if (ec > 1024 || pos + ec * 4 + nlen > len) return NO;
        pos += (size_t)ec * 4;
        size_t slen = nlen > 0 && buf[pos + nlen - 1] == 0 ? (size_t)nlen - 1 : (size_t)nlen;
        NSString *s = [[NSString alloc] initWithBytes:buf + pos length:slen encoding:NSUTF8StringEncoding] ?: @"";
        [classes addObject:s];
        pos += (size_t)nlen;
    }

    NSMutableArray<NSString *> *keys = [NSMutableArray arrayWithCapacity:key_cnt];
    pos = key_off;
    for (uint32_t i = 0; i < key_cnt; i++) {
        uint64_t klen = 0;
        if (!nib_read_varint(buf, len, &pos, &klen) || pos + klen > len) return NO;
        NSString *s = [[NSString alloc] initWithBytes:buf + pos length:(size_t)klen encoding:NSUTF8StringEncoding] ?: @"";
        [keys addObject:s];
        pos += (size_t)klen;
    }

    struct nib_obj *objs = calloc(obj_cnt ?: 1, sizeof *objs);
    struct nib_val *vals = calloc(val_cnt ?: 1, sizeof *vals);
    if (!objs || !vals) { free(objs); free(vals); return NO; }

    pos = obj_off;
    BOOL ok = YES;
    for (uint32_t i = 0; i < obj_cnt; i++) {
        uint64_t ci = 0, vi = 0, vc = 0;
        if (!nib_read_varint(buf, len, &pos, &ci) ||
            !nib_read_varint(buf, len, &pos, &vi) ||
            !nib_read_varint(buf, len, &pos, &vc)) { ok = NO; break; }
        objs[i] = (struct nib_obj){ (uint32_t)ci, (uint32_t)vi, (uint32_t)vc };
    }

    pos = val_off;
    for (uint32_t i = 0; ok && i < val_cnt; i++) {
        uint64_t ki = 0;
        if (!nib_read_varint(buf, len, &pos, &ki) || pos >= len) { ok = NO; break; }
        uint8_t vt = buf[pos++];
        vals[i].key_idx = (uint32_t)ki;
        vals[i].type = vt;
        switch (vt) {
        case 0: if (pos + 1 > len) ok = NO; else { vals[i].intval = buf[pos]; pos += 1; } break;
        case 1: if (pos + 2 > len) ok = NO; else { uint16_t v; memcpy(&v, buf + pos, 2); vals[i].intval = v; pos += 2; } break;
        case 2: if (pos + 4 > len) ok = NO; else { vals[i].intval = nib_u32(buf + pos); pos += 4; } break;
        case 3: if (pos + 8 > len) ok = NO; else { uint64_t v; memcpy(&v, buf + pos, 8); vals[i].intval = v; pos += 8; } break;
        case 4: case 5: case 9: break;
        case 6: if (pos + 4 > len) ok = NO; else { float v; memcpy(&v, buf + pos, 4); vals[i].fval = v; pos += 4; } break;
        case 7: if (pos + 8 > len) ok = NO; else { double v; memcpy(&v, buf + pos, 8); vals[i].fval = v; pos += 8; } break;
        case 8: {
            uint64_t blen = 0;
            if (!nib_read_varint(buf, len, &pos, &blen) || pos + blen > len) { ok = NO; break; }
            vals[i].bytes = buf + pos;
            vals[i].blen = (size_t)blen;
            pos += (size_t)blen;
            break;
        }
        case 10:
            if (pos + 4 > len) { ok = NO; break; }
            vals[i].ref_idx = nib_u32(buf + pos);
            pos += 4;
            break;
        default: ok = NO; break;
        }
    }
    if (!ok) { free(objs); free(vals); return NO; }
    *out_ctx = (struct nib_ctx){ objs, obj_cnt, vals, val_cnt, classes, keys, [NSMutableDictionary dictionary], nil, UINT32_MAX };
    return YES;
}

id _bn_storyboard_instantiate_nib(NSString *nibDirOrFile, NSBundle *bundle, NSString **outViewNibName) {
    NSString *file = nib_resolve_file(nibDirOrFile);
    if (!file) return nil;
    NSData *data = [NSData dataWithContentsOfFile:file];
    if (!data) return nil;

    NSString *clsName = nil;
    NSString *origClsName = nil;
    NSString *viewNibName = nil;

    if (data.length >= 10 && memcmp(data.bytes, "NIBArchive", 10) == 0) {
        struct nib_ctx ctx;
        if (!nib_parse_archive(data, &ctx)) return nil;
        /* Look for NSClassSwapper first (compiled storyboard scene controller), then NSViewController/NSWindowController. */
        for (uint32_t i = 0; i < ctx.obj_cnt; i++) {
            if (ctx.objs[i].cls_idx >= ctx.classes.count) continue;
            NSString *c = ctx.classes[ctx.objs[i].cls_idx];
            if ([c isEqualToString:@"NSClassSwapper"]) {
                NSString *cn = nib_obj_prop_string(&ctx, i, @"NSClassName");
                NSString *on = nib_obj_prop_string(&ctx, i, @"NSOriginalClassName");
                NSString *vn = nib_obj_prop_string(&ctx, i, @"NSNibName");
                if (cn.length) {
                    clsName = cn;
                    origClsName = on;
                    viewNibName = vn;
                    break;
                }
            }
        }
        if (!clsName) {
            for (uint32_t i = 0; i < ctx.obj_cnt; i++) {
                if (ctx.objs[i].cls_idx >= ctx.classes.count) continue;
                NSString *c = ctx.classes[ctx.objs[i].cls_idx];
                if ([c isEqualToString:@"NSViewController"] || [c isEqualToString:@"NSWindowController"] ||
                    [c isEqualToString:@"NSTabViewController"] || [c isEqualToString:@"NSSplitViewController"]) {
                    clsName = c;
                    viewNibName = nib_obj_prop_string(&ctx, i, @"NSNibName");
                    break;
                }
            }
        }
        free(ctx.objs);
        free(ctx.vals);
    } else if (data.length >= 8 && memcmp(data.bytes, "bplist00", 8) == 0) {
        id plist = [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:NULL];
        NSArray *objs = [plist isKindOfClass:[NSDictionary class]] ? plist[@"$objects"] : nil;
        if ([objs isKindOfClass:[NSArray class]]) {
            for (id item in objs) {
                if (![item isKindOfClass:[NSDictionary class]]) continue;
                NSDictionary *d = item;
                id cls = plist_deref(objs, d[@"$class"]);
                if (![cls isKindOfClass:[NSDictionary class]]) continue;
                if ([cls[@"$classname"] isEqualToString:@"NSClassSwapper"]) {
                    id cn = plist_deref(objs, d[@"NSClassName"]);
                    id on = plist_deref(objs, d[@"NSOriginalClassName"]);
                    id vn = plist_deref(objs, d[@"NSNibName"]);
                    if ([cn isKindOfClass:[NSString class]] && ((NSString *)cn).length) {
                        clsName = cn;
                        if ([on isKindOfClass:[NSString class]]) origClsName = on;
                        if ([vn isKindOfClass:[NSString class]]) viewNibName = vn;
                        break;
                    }
                }
            }
        }
    }

    if (outViewNibName) *outViewNibName = viewNibName;
    Class cls = clsName.length ? NSClassFromString(clsName) : nil;
    if (!cls && origClsName.length) cls = NSClassFromString(origClsName);
    if (!cls) return nil;

    id obj = nil;
    if ([cls isSubclassOfClass:[NSViewController class]]) {
        obj = [[cls alloc] initWithNibName:viewNibName bundle:bundle];
    } else if ([cls isSubclassOfClass:[NSWindowController class]] && viewNibName.length) {
        obj = [[cls alloc] initWithWindowNibName:viewNibName];
    } else {
        obj = [[cls alloc] init];
    }
    return obj;
}

/* Translate an NSKeyedArchiver property-list graph into the same object and
 * property tables used by the NIBArchive decoder, preserving object indices so
 * outlets, actions and view hierarchy share identity. */
static uint32_t nib_keyed_index(id value, NSUInteger count) {
    if (![value isKindOfClass:[NSDictionary class]] || [value count] != 1) return 0;
    NSNumber *uid = value[@"CF$UID"];
    if (![uid isKindOfClass:[NSNumber class]]) return 0;
    NSUInteger i = uid.unsignedIntegerValue;
    return i < count ? (uint32_t)i : 0;
}

static BOOL nib_parse_keyed(NSData *data, struct nib_ctx *ctx, NSMutableArray *backing) {
    id plist = [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:NULL];
    if (![plist isKindOfClass:[NSDictionary class]] ||
        ![plist[@"$archiver"] isEqual:@"NSKeyedArchiver"]) return NO;
    NSArray *objects = plist[@"$objects"];
    if (![objects isKindOfClass:[NSArray class]] || objects.count < 2 || objects.count > 100000) return NO;
    id top = plist[@"$top"];
    if (![top isKindOfClass:[NSDictionary class]]) return NO;

    uint32_t root = nib_keyed_index(top[@"IB.objectdata"], objects.count);
    if (!root) {
        for (id val in ((NSDictionary *)top).allValues) {
            uint32_t cand = nib_keyed_index(val, objects.count);
            if (!cand || ![objects[cand] isKindOfClass:[NSDictionary class]]) continue;
            uint32_t ci = nib_keyed_index(objects[cand][@"$class"], objects.count);
            id cls = ci ? objects[ci] : nil;
            if ([cls isKindOfClass:[NSDictionary class]] &&
                [cls[@"$classname"] isEqual:@"NSIBObjectData"]) {
                root = cand;
                break;
            }
        }
    }
    if (!root) return NO;

    size_t capacity = objects.count;
    for (id object in objects) {
        if (![object isKindOfClass:[NSDictionary class]]) continue;
        capacity += [object count];
        id members = object[@"NS.objects"];
        if ([members isKindOfClass:[NSArray class]]) capacity += [members count];
        if (capacity > 500000) return NO;
    }

    struct nib_obj *objs = calloc(objects.count, sizeof(*objs));
    struct nib_val *vals = calloc(capacity ?: 1, sizeof(*vals));
    if (!objs || !vals) { free(objs); free(vals); return NO; }

    NSMutableArray<NSString *> *classes = [NSMutableArray arrayWithObject:@""];
    NSMutableArray<NSString *> *keys = [NSMutableArray arrayWithArray:@[@"NS.bytes", @"UINibEncoderEmptyKey"]];
    NSMutableDictionary<NSString *, NSNumber *> *classIndices = [NSMutableDictionary dictionaryWithObject:@0 forKey:@""];
    NSMutableDictionary<NSString *, NSNumber *> *keyIndices =
        [NSMutableDictionary dictionaryWithDictionary:@{@"NS.bytes" : @0, @"UINibEncoderEmptyKey" : @1}];
    uint32_t n = 0;

    for (uint32_t i = 1; i < objects.count; i++) {
        id object = objects[i];
        objs[i].val_idx = n;
        if ([object isKindOfClass:[NSString class]]) {
            NSData *utf8 = [object dataUsingEncoding:NSUTF8StringEncoding];
            if (utf8 && n < capacity) {
                [backing addObject:utf8];
                vals[n++] = (struct nib_val){ .key_idx = 0, .type = 8, .bytes = utf8.bytes, .blen = utf8.length };
            }
        } else if ([object isKindOfClass:[NSData class]]) {
            NSData *raw = object;
            if (n < capacity) {
                [backing addObject:raw];
                vals[n++] = (struct nib_val){ .key_idx = 0, .type = 8, .bytes = raw.bytes, .blen = raw.length };
            }
        } else if ([object isKindOfClass:[NSDictionary class]]) {
            uint32_t ci = nib_keyed_index(object[@"$class"], objects.count);
            id cls = ci ? objects[ci] : nil;
            id name = [cls isKindOfClass:[NSDictionary class]] ? cls[@"$classname"] : nil;
            if ([name isKindOfClass:[NSString class]]) {
                NSNumber *index = classIndices[name];
                if (!index) {
                    classIndices[name] = index = @(classes.count);
                    [classes addObject:name];
                }
                objs[i].cls_idx = index.unsignedIntValue;
            }
            for (NSString *key in object) {
                if ([key isEqualToString:@"$class"]) continue;
                id value = object[key];
                if ([key isEqualToString:@"NS.objects"] && [value isKindOfClass:[NSArray class]]) {
                    for (id member in value) {
                        uint32_t ref = nib_keyed_index(member, objects.count);
                        if (ref && n < capacity)
                            vals[n++] = (struct nib_val){ .key_idx = 1, .type = 10, .ref_idx = ref };
                    }
                    continue;
                }
                if ([key isEqualToString:@"NS.string"] && [value isKindOfClass:[NSString class]]) {
                    NSData *utf8 = [value dataUsingEncoding:NSUTF8StringEncoding];
                    if (utf8 && n < capacity) {
                        [backing addObject:utf8];
                        vals[n++] = (struct nib_val){ .key_idx = 0, .type = 8, .bytes = utf8.bytes, .blen = utf8.length };
                    }
                    continue;
                }
                if ([value isKindOfClass:[NSData class]]) {
                    NSNumber *index = keyIndices[key];
                    if (!index) {
                        keyIndices[key] = index = @(keys.count);
                        [keys addObject:key];
                    }
                    NSData *raw = value;
                    if (n < capacity) {
                        [backing addObject:raw];
                        vals[n++] = (struct nib_val){ .key_idx = index.unsignedIntValue, .type = 8,
                                                      .bytes = raw.bytes, .blen = raw.length };
                    }
                    continue;
                }
                uint32_t ref = nib_keyed_index(value, objects.count);
                BOOL number = [value isKindOfClass:[NSNumber class]];
                if (!ref && !number) continue;
                NSNumber *index = keyIndices[key];
                if (!index) {
                    keyIndices[key] = index = @(keys.count);
                    [keys addObject:key];
                }
                struct nib_val v = { .key_idx = index.unsignedIntValue };
                if (ref) {
                    v.type = 10;
                    v.ref_idx = ref;
                } else {
                    const char *t = [value objCType];
                    if (t && (t[0] == 'f' || t[0] == 'd')) {
                        v.type = 7;
                        v.fval = [value doubleValue];
                    } else {
                        v.type = 3;
                        v.intval = (uint64_t)[value longLongValue];
                    }
                }
                if (n < capacity) vals[n++] = v;
            }
        }
        objs[i].val_cnt = n - objs[i].val_idx;
    }

    if (![classes[objs[root].cls_idx] isEqualToString:@"NSIBObjectData"]) {
        free(objs);
        free(vals);
        return NO;
    }
    *ctx = (struct nib_ctx){ objs, (uint32_t)objects.count, vals, n, classes, keys,
                             [NSMutableDictionary dictionary], nil, UINT32_MAX };
    return YES;
}

BOOL _bn_load_nib_at_path(NSString *nibDirOrFile, id owner, NSArray **topLevelObjects) {
    NSString *file = nib_resolve_file(nibDirOrFile);
    if (!file) return NO;
    NSData *data = [NSData dataWithContentsOfFile:file];
    if (!data) return NO;

    struct nib_ctx ctx;
    __attribute__((objc_precise_lifetime)) NSMutableArray *backing = [NSMutableArray array];
    if (data.length >= 10 && memcmp(data.bytes, "NIBArchive", 10) == 0) {
        if (!nib_parse_archive(data, &ctx)) return NO;
    } else if ((data.length >= 8 && memcmp(data.bytes, "bplist00", 8) == 0) ||
               (data.length >= 5 && memcmp(data.bytes, "<?xml", 5) == 0)) {
        if (!nib_parse_keyed(data, &ctx, backing)) return NO;
    } else {
        return NO;
    }
    ctx.owner = owner;

    /* Find File's Owner object index (NSIBObjectData.NSRoot). */
    for (uint32_t i = 0; i < ctx.obj_cnt; i++) {
        if (ctx.objs[i].cls_idx >= ctx.classes.count) continue;
        if ([ctx.classes[ctx.objs[i].cls_idx] isEqualToString:@"NSIBObjectData"]) {
            uint32_t root_ref = 0;
            if (nib_obj_ref(&ctx, i, @"NSRoot", &root_ref)) {
                ctx.owner_idx = root_ref;
                if (owner) ctx.instances[@(root_ref)] = owner;
            }
            break;
        }
    }

    /* 1. Wire all NSNibOutletConnector connections (instantiating views/controls on demand). */
    NSMutableArray *topObjs = [NSMutableArray array];
    for (uint32_t i = 0; i < ctx.obj_cnt; i++) {
        if (ctx.objs[i].cls_idx >= ctx.classes.count) continue;
        if (![ctx.classes[ctx.objs[i].cls_idx] isEqualToString:@"NSNibOutletConnector"]) continue;
        NSString *lbl = nib_obj_prop_string(&ctx, i, @"NSLabel");
        uint32_t src_ref = 0, dst_ref = 0;
        if (!lbl.length || !nib_obj_ref(&ctx, i, @"NSSource", &src_ref) ||
            !nib_obj_ref(&ctx, i, @"NSDestination", &dst_ref)) continue;
        id src = nib_instantiate(&ctx, src_ref);
        id dst = nib_instantiate(&ctx, dst_ref);
        if (src && dst) {
            bn_set_outlet(src, lbl, dst);
            if (src == owner && ![topObjs containsObject:dst]) [topObjs addObject:dst];
        }
    }

    /* 2. Instantiate any remaining top-level NSWindowTemplate or root NSView not reached by outlets. */
    for (uint32_t i = 0; i < ctx.obj_cnt; i++) {
        if (ctx.objs[i].cls_idx >= ctx.classes.count) continue;
        NSString *c = ctx.classes[ctx.objs[i].cls_idx];
        if ([c isEqualToString:@"NSWindowTemplate"]) {
            id w = nib_instantiate(&ctx, i);
            if (w && ![topObjs containsObject:w]) [topObjs addObject:w];
        }
    }

    /* 3. Wire all NSNibControlConnector target/action connections. */
    for (uint32_t i = 0; i < ctx.obj_cnt; i++) {
        if (ctx.objs[i].cls_idx >= ctx.classes.count) continue;
        if (![ctx.classes[ctx.objs[i].cls_idx] isEqualToString:@"NSNibControlConnector"]) continue;
        NSString *lbl = nib_obj_prop_string(&ctx, i, @"NSLabel");
        uint32_t src_ref = 0, dst_ref = 0;
        if (!lbl.length || !nib_obj_ref(&ctx, i, @"NSSource", &src_ref) ||
            !nib_obj_ref(&ctx, i, @"NSDestination", &dst_ref)) continue;
        id src = nib_instantiate(&ctx, src_ref);
        id dst = nib_instantiate(&ctx, dst_ref);
        SEL sel = NSSelectorFromString(lbl);
        if (src && sel) {
            if ([src respondsToSelector:@selector(setAction:)])
                ((void (*)(id, SEL, SEL))objc_msgSend)(src, @selector(setAction:), sel);
            if (dst && [src respondsToSelector:@selector(setTarget:)])
                ((void (*)(id, SEL, id))objc_msgSend)(src, @selector(setTarget:), dst);
        }
    }

    /* 4. Call -awakeFromNib once on each instantiated object, then on owner. */
    NSHashTable *awakened = [NSHashTable hashTableWithOptions:NSPointerFunctionsObjectPointerPersonality];
    for (id obj in [ctx.instances.allValues copy]) {
        if (obj == owner || [awakened containsObject:obj]) continue;
        [awakened addObject:obj];
        if ([obj respondsToSelector:@selector(awakeFromNib)])
            ((void (*)(id, SEL))objc_msgSend)(obj, @selector(awakeFromNib));
    }
    if (owner && [owner respondsToSelector:@selector(awakeFromNib)])
        ((void (*)(id, SEL))objc_msgSend)(owner, @selector(awakeFromNib));

    if (topLevelObjects) *topLevelObjects = topObjs;
    free(ctx.objs);
    free(ctx.vals);
    return YES;
}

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
@end
