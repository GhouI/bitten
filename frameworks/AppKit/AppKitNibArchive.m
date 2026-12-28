/* Compiled nib files read into one table of objects and values (struct
 * nib_ctx): NIBArchive (single-file nibs) and the property lists
 * NSKeyedArchiver makes (keyedobjects.nib). */
#include <stdlib.h>
#include <string.h>
#import "AppKitNibArchive.h"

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

NSString *bn_nib_resolve_file(NSString *path) {
    if (!path.length) return nil;
    BOOL isDir = NO;
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:path isDirectory:&isDir]) return nil;
    if (!isDir) return path;
    NSArray<NSString *> *cands = @[@"keyedobjects-110000.nib", @"keyedobjects-101300.nib", @"keyedobjects.nib", @"runtime.nib"];
    for (NSString *c in cands) {
        NSString *p = [path stringByAppendingPathComponent:c];
        if ([fm fileExistsAtPath:p]) return p;
    }
    return nil;
}

BOOL bn_nib_parse_archive(NSData *data, struct nib_ctx *out_ctx) {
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
        case 0: if (pos + 1 > len) ok = NO; else { vals[i].intval = (uint64_t)(int8_t)buf[pos]; pos += 1; } break;
        case 1: if (pos + 2 > len) ok = NO; else { int16_t v; memcpy(&v, buf + pos, 2); vals[i].intval = (uint64_t)v; pos += 2; } break;
        case 2: if (pos + 4 > len) ok = NO; else { vals[i].intval = (uint64_t)(int32_t)nib_u32(buf + pos); pos += 4; } break;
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
    *out_ctx = (struct nib_ctx){ objs, obj_cnt, vals, val_cnt, classes, keys };
    return YES;
}

id _bn_storyboard_instantiate_nib(NSString *nibDirOrFile, NSBundle *bundle, NSString **outViewNibName) {
    NSString *file = bn_nib_resolve_file(nibDirOrFile);
    if (!file) return nil;
    NSData *data = [NSData dataWithContentsOfFile:file];
    if (!data) return nil;

    NSString *clsName = nil;
    NSString *origClsName = nil;
    NSString *viewNibName = nil;

    if (data.length >= 10 && memcmp(data.bytes, "NIBArchive", 10) == 0) {
        struct nib_ctx ctx;
        if (!bn_nib_parse_archive(data, &ctx)) return nil;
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

BOOL bn_nib_parse_keyed(NSData *data, struct nib_ctx *ctx, NSMutableArray *backing) {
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
        if ([members isKindOfClass:[NSArray class]]) capacity += 2 * [members count];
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
    uint32_t (^classIndex)(NSString *) = ^uint32_t(NSString *name) {
        NSNumber *index = classIndices[name];
        if (!index) {
            classIndices[name] = index = @(classes.count);
            [classes addObject:name];
        }
        return index.unsignedIntValue;
    };

    for (uint32_t i = 1; i < objects.count; i++) {
        id object = objects[i];
        objs[i].val_idx = n;
        if ([object isKindOfClass:[NSNumber class]]) {
            objs[i].cls_idx = classIndex(@"NSNumber");
            const char *t = [object objCType];
            BOOL real = t && (t[0] == 'f' || t[0] == 'd');
            NSString *key = real ? @"NS.dblval" : @"NS.intval";
            NSNumber *ki = keyIndices[key];
            if (!ki) {
                keyIndices[key] = ki = @(keys.count);
                [keys addObject:key];
            }
            if (n < capacity)
                vals[n++] = real ? (struct nib_val){ .key_idx = ki.unsignedIntValue, .type = 7, .fval = [object doubleValue] }
                                 : (struct nib_val){ .key_idx = ki.unsignedIntValue, .type = 3,
                                                     .intval = (uint64_t)[object longLongValue] };
        } else if ([object isKindOfClass:[NSString class]]) {
            objs[i].cls_idx = classIndex(@"NSString");
            NSData *utf8 = [object dataUsingEncoding:NSUTF8StringEncoding];
            if (utf8 && n < capacity) {
                [backing addObject:utf8];
                vals[n++] = (struct nib_val){ .key_idx = 0, .type = 8, .bytes = utf8.bytes, .blen = utf8.length };
            }
        } else if ([object isKindOfClass:[NSData class]]) {
            NSData *raw = object;
            objs[i].cls_idx = classIndex(@"NSData");
            if (n < capacity) {
                [backing addObject:raw];
                vals[n++] = (struct nib_val){ .key_idx = 0, .type = 8, .bytes = raw.bytes, .blen = raw.length };
            }
        } else if ([object isKindOfClass:[NSDictionary class]]) {
            uint32_t ci = nib_keyed_index(object[@"$class"], objects.count);
            id cls = ci ? objects[ci] : nil;
            id name = [cls isKindOfClass:[NSDictionary class]] ? cls[@"$classname"] : nil;
            if ([name isKindOfClass:[NSString class]]) {
                objs[i].cls_idx = classIndex(name);
            }
            id dictKeys = object[@"NS.keys"], dictObjects = object[@"NS.objects"];
            BOOL dictionary = [dictKeys isKindOfClass:[NSArray class]] && [dictObjects isKindOfClass:[NSArray class]];
            if (dictionary) {
                /* as in a NIBArchive: keys and values in turn */
                for (NSUInteger k = 0; k < [dictKeys count] && k < [dictObjects count]; k++) {
                    uint32_t kr = nib_keyed_index(dictKeys[k], objects.count), vr = nib_keyed_index(dictObjects[k], objects.count);
                    if (!kr || !vr || n + 2 > capacity) continue;
                    vals[n++] = (struct nib_val){ .key_idx = 1, .type = 10, .ref_idx = kr };
                    vals[n++] = (struct nib_val){ .key_idx = 1, .type = 10, .ref_idx = vr };
                }
            }
            for (NSString *key in object) {
                if ([key isEqualToString:@"$class"]) continue;
                if (dictionary && ([key isEqualToString:@"NS.keys"] || [key isEqualToString:@"NS.objects"])) continue;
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
    *ctx = (struct nib_ctx){ objs, (uint32_t)objects.count, vals, n, classes, keys };
    return YES;
}
