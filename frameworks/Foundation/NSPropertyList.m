/* Property lists: reading XML and binary ("bplist00") plists, writing XML.
 * Bundles' Info.plist files and preferences are property lists. Formats are
 * the documented ones; the parsers are written here. */
#import "FoundationInternal.h"
#import "NSBinaryListReader.h"
#include <ctype.h>

/* ---- binary ---------------------------------------------------------------------- */

/* A list being read: each object is made once, however many times it is
 * referred to, and one that holds itself is refused. */
typedef struct {
    struct binary_list at;
    CFTypeRef *made;
    uint8_t *begun;
} bplist;

static id bplist_object(bplist *b, uint64_t ref, int depth);

static id bplist_make(bplist *b, const struct binary_item *item, int depth) {
    const uint8_t *p = item->data;
    const uint64_t n = item->count;
    switch (item->kind) {
    case 0x0:
        if (item->low == 0x08) return @NO;
        if (item->low == 0x09) return @YES;
        return [NSNull null];
    case 0x1: {
        uint64_t v = n > 8 ? binary_list_number(p + n - 8, 8) : binary_list_number(p, n); /* (16 bytes: an unsigned one of 8) */
        return n == 8 ? [NSNumber numberWithLongLong:(long long)v] : [NSNumber numberWithUnsignedLongLong:v];
    }
    case 0x2: {
        uint64_t v = binary_list_number(p, n);
        if (n == 4) {
            uint32_t w = (uint32_t)v;
            float f;
            memcpy(&f, &w, 4);
            return [NSNumber numberWithFloat:f];
        }
        double d;
        memcpy(&d, &v, 8);
        return [NSNumber numberWithDouble:d];
    }
    case 0x3: {
        uint64_t v = binary_list_number(p, 8);
        double d;
        memcpy(&d, &v, 8);
        return [NSDate dateWithTimeIntervalSinceReferenceDate:d];
    }
    case 0x4: return [NSData dataWithBytes:p length:n];
    case 0x5: return [[NSString alloc] initWithBytes:p length:n encoding:NSASCIIStringEncoding];
    case 0x6: {
        unichar *u = malloc(n * sizeof(unichar) + 1);
        if (!u) return nil;
        for (uint64_t i = 0; i < n; i++) u[i] = (unichar)binary_list_number(p + 2 * i, 2);
        NSString *s = [[NSString alloc] initWithCharacters:u length:n];
        free(u);
        return s;
    }
    case 0x8: return @{@"CF$UID" : [NSNumber numberWithUnsignedLongLong:binary_list_number(p, n)]};
    case 0xA:
    case 0xC: {
        NSMutableArray *a = [NSMutableArray arrayWithCapacity:n];
        for (uint64_t i = 0; i < n; i++) {
            id o = bplist_object(b, binary_list_member(&b->at, item, i), depth + 1);
            if (!o) return nil;
            [a addObject:o];
        }
        return item->kind == 0xC ? [NSSet setWithArray:a] : a;
    }
    case 0xD: {
        NSMutableDictionary *d = [NSMutableDictionary dictionaryWithCapacity:n];
        for (uint64_t i = 0; i < n; i++) {
            id k = bplist_object(b, binary_list_member(&b->at, item, i), depth + 1);
            id v = bplist_object(b, binary_list_member(&b->at, item, n + i), depth + 1);
            if (!k || !v) return nil;
            [d setObject:v forKey:k];
        }
        return d;
    }
    }
    return nil;
}
static id bplist_object(bplist *b, uint64_t ref, int depth) {
    struct binary_item item;
    if (depth > 512 || ref >= b->at.count) return nil;
    if (b->begun[ref]) return (__bridge id)b->made[ref]; /* nil while it is being made */
    b->begun[ref] = 1;
    id made = binary_list_item(&b->at, ref, &item) ? bplist_make(b, &item, depth) : nil;
    b->made[ref] = (__bridge_retained CFTypeRef)made;
    return made;
}

static id parse_binary(const uint8_t *bytes, size_t length) {
    bplist b;
    if (!binary_list_open(&b.at, bytes, length)) return nil;
    b.made = calloc(b.at.count, sizeof *b.made);
    b.begun = calloc(b.at.count, 1);
    id top = b.made && b.begun ? bplist_object(&b, b.at.top, 0) : nil;
    for (uint64_t i = 0; b.made && i < b.at.count; i++)
        if (b.made[i]) CFRelease(b.made[i]);
    free(b.made);
    free(b.begun);
    return top;
}

/* ---- XML --------------------------------------------------------------------------- */

typedef struct {
    const char *p, *end;
} xml;

static void skip_space(xml *x) {
    for (;;) {
        while (x->p < x->end && (*x->p == ' ' || *x->p == '\t' || *x->p == '\n' || *x->p == '\r')) x->p++;
        if (x->end - x->p >= 4 && !strncmp(x->p, "<!--", 4)) {
            const char *e = strstr(x->p, "-->");
            x->p = e ? e + 3 : x->end;
            continue;
        }
        if (x->end - x->p >= 2 && (!strncmp(x->p, "<?", 2) || !strncmp(x->p, "<!", 2))) {
            const char *e = memchr(x->p, '>', x->end - x->p);
            x->p = e ? e + 1 : x->end;
            continue;
        }
        return;
    }
}

/* Reads "<name ...>" or "<name/>"; returns the name length, sets *empty. */
static size_t open_tag(xml *x, const char **name, BOOL *empty) {
    skip_space(x);
    if (x->p >= x->end || *x->p != '<' || (x->p + 1 < x->end && x->p[1] == '/')) return 0;
    const char *n = x->p + 1, *q = n;
    while (q < x->end && *q != '>' && *q != ' ' && *q != '/') q++;
    const char *close = memchr(q, '>', x->end - q);
    if (!close) return 0;
    *empty = close > x->p && close[-1] == '/';
    *name = n;
    x->p = close + 1;
    return (size_t)(q - n);
}

static BOOL close_tag(xml *x, const char *name, size_t len) {
    skip_space(x);
    if (x->end - x->p < (long)len + 3 || strncmp(x->p, "</", 2) || strncmp(x->p + 2, name, len)) return NO;
    x->p += 2 + len;
    while (x->p < x->end && *x->p != '>') x->p++;
    if (x->p >= x->end) return NO;
    x->p++;
    return YES;
}

/* Text up to the next '<', with the five predefined entities decoded. */
static NSString *text_until_tag(xml *x) {
    const char *start = x->p;
    while (x->p < x->end && *x->p != '<') x->p++;
    NSMutableString *s = [NSMutableString string];
    const char *run = start;
    for (const char *c = start; c < x->p; c++) {
        if (*c != '&') continue;
        [s appendString:[[NSString alloc] initWithBytes:run length:c - run encoding:NSUTF8StringEncoding]];
        const char *semi = memchr(c, ';', x->p - c);
        if (!semi) { run = c; break; }
        size_t n = semi - c - 1;
        const char *e = c + 1;
        if (n == 3 && !strncmp(e, "amp", 3)) [s appendString:@"&"];
        else if (n == 2 && !strncmp(e, "lt", 2)) [s appendString:@"<"];
        else if (n == 2 && !strncmp(e, "gt", 2)) [s appendString:@">"];
        else if (n == 4 && !strncmp(e, "quot", 4)) [s appendString:@"\""];
        else if (n == 4 && !strncmp(e, "apos", 4)) [s appendString:@"'"];
        else if (*e == '#') {
            unsigned long v = e[1] == 'x' ? strtoul(e + 2, NULL, 16) : strtoul(e + 1, NULL, 10);
            unichar u = (unichar)v;
            [s appendString:[NSString stringWithCharacters:&u length:1]];
        }
        c = semi;
        run = semi + 1;
    }
    if (run < x->p) [s appendString:[[NSString alloc] initWithBytes:run length:x->p - run encoding:NSUTF8StringEncoding]];
    return s;
}

static id xml_value(xml *x, int depth);

static NSData *base64(NSString *s) {
    return BNDecodeBase64(s, YES, NO);
}

static id xml_value(xml *x, int depth) {
    const char *name;
    BOOL empty;
    size_t len = open_tag(x, &name, &empty);
    if (!len || depth > 512) return nil;
#define IS(t) (len == sizeof(t) - 1 && !strncmp(name, t, len))
    if (IS("true")) return empty || close_tag(x, name, len) ? @YES : nil;
    if (IS("false")) return empty || close_tag(x, name, len) ? @NO : nil;
    if (IS("array")) {
        NSMutableArray *a = [NSMutableArray array];
        if (empty) return a;
        for (;;) {
            if (close_tag(x, "array", 5)) return a;
            id v = xml_value(x, depth + 1);
            if (!v) return nil;
            [a addObject:v];
        }
    }
    if (IS("dict")) {
        NSMutableDictionary *d = [NSMutableDictionary dictionary];
        if (empty) return d;
        for (;;) {
            if (close_tag(x, "dict", 4)) return d;
            const char *kn;
            BOOL ke;
            size_t kl = open_tag(x, &kn, &ke);
            if (kl != 3 || strncmp(kn, "key", 3)) return nil;
            NSString *key = ke ? @"" : text_until_tag(x);
            if (!ke && !close_tag(x, "key", 3)) return nil;
            id v = xml_value(x, depth + 1);
            if (!v) return nil;
            [d setObject:v forKey:key];
        }
    }
    NSString *t = empty ? @"" : text_until_tag(x);
    if (!empty && !close_tag(x, name, len)) return nil;
    if (IS("string")) return t;
    if (IS("integer")) {
        const char *digits = t.UTF8String;
        while (isspace((unsigned char)*digits)) digits++;
        const char *first = digits + (*digits == '-' || *digits == '+');
        int base = first[0] == '0' && (first[1] | 32) == 'x' ? 16 : 10;
        return *digits == '-' ? [NSNumber numberWithLongLong:strtoll(digits, NULL, base)]
                              : [NSNumber numberWithUnsignedLongLong:strtoull(digits, NULL, base)];
    }
    if (IS("real")) return [NSNumber numberWithDouble:strtod(t.UTF8String, NULL)];
    if (IS("data")) return base64(t);
    if (IS("date")) {
        struct tm tm = {0};
        if (sscanf(t.UTF8String, "%d-%d-%dT%d:%d:%dZ", &tm.tm_year, &tm.tm_mon, &tm.tm_mday, &tm.tm_hour, &tm.tm_min,
                   &tm.tm_sec) == 6) {
            tm.tm_year -= 1900;
            tm.tm_mon -= 1;
            return [NSDate dateWithTimeIntervalSince1970:(double)timegm(&tm)];
        }
        return nil;
    }
#undef IS
    return nil;
}

static id parse_xml(const char *bytes, size_t length) {
    xml x = {bytes, bytes + length};
    const char *name;
    BOOL empty;
    size_t len = open_tag(&x, &name, &empty);
    if (len == 5 && !strncmp(name, "plist", 5)) {
        if (empty) return nil;
        id v = xml_value(&x, 0);
        /* (a document cut off before its end is damaged) */
        return close_tag(&x, "plist", 5) ? v : nil;
    }
    x.p = bytes; /* a bare value */
    return xml_value(&x, 0);
}

/* ---- writing (XML) --------------------------------------------------------------------- */

static void xml_escape(NSMutableString *out, NSString *s) {
    NSUInteger n = s.length;
    for (NSUInteger i = 0; i < n; i++) {
        unichar c = [s characterAtIndex:i];
        if (c == '&') [out appendString:@"&amp;"];
        else if (c == '<') [out appendString:@"&lt;"];
        else if (c == '>') [out appendString:@"&gt;"];
        else [out appendString:[NSString stringWithCharacters:&c length:1]];
    }
}

static BOOL xml_write(NSMutableString *out, id v, int indent) {
    NSMutableString *pad = [NSMutableString string];
    for (int i = 0; i < indent; i++) [pad appendString:@"\t"];
    if ([v isKindOfClass:[NSString class]]) {
        [out appendFormat:@"%@<string>", pad];
        xml_escape(out, v);
        [out appendString:@"</string>\n"];
    } else if ([v isKindOfClass:[NSNumber class]]) {
        const char *type = [v objCType];
        if (v == (id)kCFBooleanTrue || v == (id)kCFBooleanFalse)
            [out appendFormat:@"%@<%@/>\n", pad, [v boolValue] ? @"true" : @"false"];
        else if (!strcmp(type, "f") || !strcmp(type, "d"))
            [out appendFormat:@"%@<real>%.17g</real>\n", pad, [v doubleValue]];
        else
            [out appendFormat:@"%@<integer>%@</integer>\n", pad, [v stringValue]];
    } else if ([v isKindOfClass:[NSData class]]) {
        [out appendFormat:@"%@<data>%@</data>\n", pad, [v base64EncodedStringWithOptions:0]];
    } else if ([v isKindOfClass:[NSDate class]]) {
        time_t t = (time_t)[v timeIntervalSince1970];
        struct tm tm;
        gmtime_r(&t, &tm);
        char buf[32];
        strftime(buf, sizeof buf, "%Y-%m-%dT%H:%M:%SZ", &tm);
        [out appendFormat:@"%@<date>%s</date>\n", pad, buf];
    } else if ([v isKindOfClass:[NSArray class]]) {
        [out appendFormat:@"%@<array>\n", pad];
        for (id e in (NSArray *)v)
            if (!xml_write(out, e, indent + 1)) return NO;
        [out appendFormat:@"%@</array>\n", pad];
    } else if ([v isKindOfClass:[NSDictionary class]]) {
        [out appendFormat:@"%@<dict>\n", pad];
        NSArray *keys = [[(NSDictionary *)v allKeys] sortedArrayUsingSelector:@selector(compare:)];
        for (id k in keys) {
            if (![k isKindOfClass:[NSString class]]) return NO;
            [out appendFormat:@"%@\t<key>", pad];
            xml_escape(out, k);
            [out appendString:@"</key>\n"];
            if (!xml_write(out, [(NSDictionary *)v objectForKey:k], indent + 1)) return NO;
        }
        [out appendFormat:@"%@</dict>\n", pad];
    } else {
        return NO;
    }
    return YES;
}

/* ---- NSPropertyListSerialization ----------------------------------------------------------- */

/* ---- writing binary plists ("bplist00") ----
 * Objects are numbered as they are first met (the top object first, then a
 * container's members in order), equal strings, numbers, dates and data
 * shared as CoreFoundation shares them; then each object is written, then
 * the offset table and the trailer. */

typedef struct {
    NSMutableArray *objects;          /* by number */
    NSArray<NSMutableDictionary *> *unique; /* for each kind of value, value -> number */
} bp_writer;

static BOOL bp_is_bool(id v) {
    return v == (id)kCFBooleanTrue || v == (id)kCFBooleanFalse;
}
static BOOL bp_is_real(id v) {
    const char *t = [v objCType];
    return !strcmp(t, "d") || !strcmp(t, "f");
}
static BOOL bp_is_uid(id v) {
    if (![v isKindOfClass:[NSDictionary class]] || [v count] != 1) return NO;
    id n = [v objectForKey:@"CF$UID"];
    return [n isKindOfClass:[NSNumber class]];
}
/* What equal values of a kind share (nil: containers, which are never shared). */
static id bp_key(id v, int *kind) {
    if (bp_is_uid(v)) return *kind = 0, [v objectForKey:@"CF$UID"];
    if ([v isKindOfClass:[NSString class]]) return *kind = 1, v;
    if (bp_is_bool(v)) return *kind = 2, @([v boolValue]);
    if ([v isKindOfClass:[NSNumber class]]) return *kind = bp_is_real(v) ? 3 : 4, v;
    if ([v isKindOfClass:[NSDate class]]) return *kind = 5, @([v timeIntervalSinceReferenceDate]);
    if ([v isKindOfClass:[NSData class]]) return *kind = 6, v;
    return nil;
}
static NSInteger bp_number(bp_writer *w, id v) {
    int kind;
    id key = bp_key(v, &kind);
    if (key) {
        NSMutableDictionary *unique = w->unique[(NSUInteger)kind];
        NSNumber *n = unique[key];
        if (n) return n.integerValue;
        unique[key] = @(w->objects.count);
    }
    [w->objects addObject:v];
    return (NSInteger)w->objects.count - 1;
}
/* Numbers each container's members (refs[number] = its member numbers),
 * members of nested containers after their parent's. */
static BOOL bp_collect(bp_writer *w, id v, NSInteger number, NSMutableDictionary *refs, int depth) {
    if (depth > 512) return NO;
    if (bp_is_uid(v)) return YES;
    if ([v isKindOfClass:[NSDictionary class]]) {
        NSDictionary *d = v;
        NSArray *keys = d.allKeys;
        NSMutableArray *kr = [NSMutableArray array], *vr = [NSMutableArray array];
        for (id k in keys) {
            if (![k isKindOfClass:[NSString class]]) return NO;
            [kr addObject:@(bp_number(w, k))];
        }
        for (id k in keys) [vr addObject:@(bp_number(w, d[k]))];
        refs[@(number)] = @[ kr, vr ];
        for (NSUInteger i = 0; i < keys.count; i++)
            if (!bp_collect(w, d[keys[i]], [vr[i] integerValue], refs, depth + 1)) return NO;
        return YES;
    }
    if ([v isKindOfClass:[NSArray class]]) {
        NSArray *a = v;
        NSMutableArray *er = [NSMutableArray array];
        for (id e in a) [er addObject:@(bp_number(w, e))];
        refs[@(number)] = er;
        for (NSUInteger i = 0; i < a.count; i++)
            if (!bp_collect(w, a[i], [er[i] integerValue], refs, depth + 1)) return NO;
        return YES;
    }
    int kind;
    return bp_key(v, &kind) != nil;
}
static void bp_be(NSMutableData *d, uint64_t v, int size) {
    uint8_t b[8];
    for (int i = 0; i < size; i++) b[i] = (uint8_t)(v >> (8 * (size - 1 - i)));
    [d appendBytes:b length:(NSUInteger)size];
}
static void bp_int(NSMutableData *d, int64_t v) {
    if (v >= 0 && v <= 0xFF) { uint8_t m = 0x10; [d appendBytes:&m length:1]; bp_be(d, (uint64_t)v, 1); }
    else if (v >= 0 && v <= 0xFFFF) { uint8_t m = 0x11; [d appendBytes:&m length:1]; bp_be(d, (uint64_t)v, 2); }
    else if (v >= 0 && v <= 0xFFFFFFFFLL) { uint8_t m = 0x12; [d appendBytes:&m length:1]; bp_be(d, (uint64_t)v, 4); }
    else { uint8_t m = 0x13; [d appendBytes:&m length:1]; bp_be(d, (uint64_t)v, 8); }
}
static void bp_marker(NSMutableData *d, uint8_t kind, NSUInteger count) {
    if (count < 15) {
        uint8_t m = (uint8_t)(kind | count);
        [d appendBytes:&m length:1];
    } else {
        uint8_t m = kind | 0x0F;
        [d appendBytes:&m length:1];
        bp_int(d, (int64_t)count);
    }
}
static NSData *bplist_write(id plist) {
    NSMutableArray *unique = [NSMutableArray array];
    for (int kind = 0; kind < 7; kind++) [unique addObject:[NSMutableDictionary dictionary]];
    bp_writer w = {[NSMutableArray array], unique};
    bp_number(&w, plist);
    NSMutableDictionary *containerRefs = [NSMutableDictionary dictionary];   /* object number -> member numbers */
    if (!bp_collect(&w, plist, 0, containerRefs, 0)) return nil;
    NSUInteger count = w.objects.count;
    int refSize = count <= 0xFF ? 1 : count <= 0xFFFF ? 2 : 4;
    NSMutableData *out = [NSMutableData dataWithBytes:"bplist00" length:8];
    NSMutableArray *offsets = [NSMutableArray array];
    for (NSUInteger i = 0; i < count; i++) {
        [offsets addObject:@(out.length)];
        id v = w.objects[i];
        if (bp_is_uid(v)) {
            uint64_t u = [[v objectForKey:@"CF$UID"] unsignedLongLongValue];
            int n = u <= 0xFF ? 1 : u <= 0xFFFF ? 2 : u <= 0xFFFFFFFFULL ? 4 : 8;
            uint8_t m = (uint8_t)(0x80 | (n - 1));
            [out appendBytes:&m length:1];
            bp_be(out, u, n);
        } else if ([v isKindOfClass:[NSDictionary class]]) {
            NSArray *r = containerRefs[@(i)];
            NSArray *kr = r ? r[0] : @[], *vr = r ? r[1] : @[];
            bp_marker(out, 0xD0, kr.count);
            for (NSNumber *n in kr) bp_be(out, n.unsignedLongLongValue, refSize);
            for (NSNumber *n in vr) bp_be(out, n.unsignedLongLongValue, refSize);
        } else if ([v isKindOfClass:[NSArray class]]) {
            NSArray *er = containerRefs[@(i)] ?: @[];
            bp_marker(out, 0xA0, er.count);
            for (NSNumber *n in er) bp_be(out, n.unsignedLongLongValue, refSize);
        } else if ([v isKindOfClass:[NSString class]]) {
            NSString *s = v;
            BOOL ascii = [s canBeConvertedToEncoding:NSASCIIStringEncoding];
            if (ascii) {
                NSData *b = [s dataUsingEncoding:NSASCIIStringEncoding];
                bp_marker(out, 0x50, b.length);
                [out appendData:b];
            } else {
                NSUInteger n = s.length;
                bp_marker(out, 0x60, n);
                for (NSUInteger k = 0; k < n; k++) bp_be(out, [s characterAtIndex:k], 2);
            }
        } else if (bp_is_bool(v)) {
            uint8_t m = [v boolValue] ? 0x09 : 0x08;
            [out appendBytes:&m length:1];
        } else if ([v isKindOfClass:[NSNumber class]]) {
            if (bp_is_real(v)) {
                double dv = [v doubleValue];
                uint64_t bits;
                memcpy(&bits, &dv, 8);
                uint8_t m = 0x23;
                [out appendBytes:&m length:1];
                bp_be(out, bits, 8);
            } else {
                if (*[v objCType] == 'Q') {
                    uint8_t m = 0x14;
                    [out appendBytes:&m length:1];
                    bp_be(out, 0, 8);
                    bp_be(out, [v unsignedLongLongValue], 8);
                } else {
                    bp_int(out, [v longLongValue]);
                }
            }
        } else if ([v isKindOfClass:[NSDate class]]) {
            double dv = [v timeIntervalSinceReferenceDate];
            uint64_t bits;
            memcpy(&bits, &dv, 8);
            uint8_t m = 0x33;
            [out appendBytes:&m length:1];
            bp_be(out, bits, 8);
        } else if ([v isKindOfClass:[NSData class]]) {
            bp_marker(out, 0x40, [v length]);
            [out appendData:v];
        }
    }
    uint64_t tableOffset = out.length;
    uint64_t maxOffset = [offsets.lastObject unsignedLongLongValue];
    int offSize = maxOffset <= 0xFF ? 1 : maxOffset <= 0xFFFF ? 2 : maxOffset <= 0xFFFFFFFFULL ? 4 : 8;
    for (NSNumber *o in offsets) bp_be(out, o.unsignedLongLongValue, offSize);
    uint8_t trailer[6] = {0};
    [out appendBytes:trailer length:6];
    uint8_t sizes[2] = {(uint8_t)offSize, (uint8_t)refSize};
    [out appendBytes:sizes length:2];
    bp_be(out, count, 8);
    bp_be(out, 0, 8);
    bp_be(out, tableOffset, 8);
    return out;
}

static BOOL looks_like_xml(const char *b, size_t n) {
    size_t i = n >= 3 && !memcmp(b, "\xef\xbb\xbf", 3) ? 3 : 0;
    while (i < n && isspace((unsigned char)b[i])) i++;
    return i + 1 < n && b[i] == '<' && (b[i + 1] == '?' || b[i + 1] == '!' || (n - i >= 6 && !memcmp(b + i, "<plist", 6)));
}

/* The list with every array and dictionary in it mutable, and the strings
 * and data too if `leaves`. A binary list can name one container in many
 * places; it is copied once, and `copies` has it for the other places, or a
 * few of them inside each other would take forever. Empty ones are always
 * copied anew, since all of them may be one object. */
static id editable(id v, BOOL leaves, NSMapTable *copies) {
    BOOL map = [v isKindOfClass:[NSDictionary class]];
    if (map || [v isKindOfClass:[NSArray class]]) {
        id copy = [v count] ? [copies objectForKey:v] : nil;
        if (copy) return copy;
        copy = map ? [NSMutableDictionary dictionaryWithCapacity:[v count]] : [NSMutableArray arrayWithCapacity:[v count]];
        if (map) for (id key in v) copy[key] = editable(v[key], leaves, copies);
        else for (id item in v) [copy addObject:editable(item, leaves, copies)];
        if ([v count]) [copies setObject:copy forKey:v];
        return copy;
    }
    return leaves && ([v isKindOfClass:[NSString class]] || [v isKindOfClass:[NSData class]]) ? [v mutableCopy] : v;
}

@implementation NSPropertyListSerialization
/* How many bytes went out, or 0. */
+ (NSInteger)writePropertyList:(id)plist toStream:(NSOutputStream *)stream format:(NSPropertyListFormat)format
                       options:(NSPropertyListWriteOptions)opt error:(NSError **)error {
    NSData *data = [self dataWithPropertyList:plist format:format options:opt error:error];
    if (!data) return 0;
    for (NSUInteger done = 0; done < data.length;) {
        NSInteger n = [stream write:(const uint8_t *)data.bytes + done maxLength:data.length - done];
        if (n <= 0) {
            if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSPropertyListWriteStreamError
                                                userInfo:stream.streamError ? @{NSUnderlyingErrorKey : stream.streamError} : nil];
            return 0;
        }
        done += (NSUInteger)n;
    }
    return (NSInteger)data.length;
}
+ (id)propertyListWithStream:(NSInputStream *)stream options:(NSPropertyListReadOptions)opt format:(NSPropertyListFormat *)format
                       error:(NSError **)error {
    NSMutableData *data = [NSMutableData data];
    uint8_t part[16384];
    NSInteger n;
    while ((n = [stream read:part maxLength:sizeof part]) > 0) [data appendBytes:part length:(NSUInteger)n];
    if (n < 0) {
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSPropertyListReadStreamError
                                            userInfo:stream.streamError ? @{NSUnderlyingErrorKey : stream.streamError} : nil];
        return nil;
    }
    return [self propertyListWithData:data options:opt format:format error:error];
}
/* XML in UTF-16 as UTF-8, whatever encoding its declaration names (Xcode
 * writes strings files that say UTF-8); other data as it is. */
static NSData *xml_as_utf8(NSData *data) {
    const uint8_t *b = data.bytes;
    if (data.length < 4) return data;
    BOOL little = (b[0] == 0xff && b[1] == 0xfe) || (b[0] == '<' && !b[1]), big = (b[0] == 0xfe && b[1] == 0xff) || (!b[0] && b[1] == '<');
    if (!little && !big) return data;
    NSUInteger mark = b[0] == '<' || b[1] == '<' ? 0 : 2;
    NSString *text = [[NSString alloc] initWithBytes:b + mark length:data.length - mark
                                            encoding:little ? NSUTF16LittleEndianStringEncoding : NSUTF16BigEndianStringEncoding];
    return [text dataUsingEncoding:NSUTF8StringEncoding] ?: data;
}
+ (id)propertyListWithData:(NSData *)data options:(NSPropertyListReadOptions)opt
                    format:(NSPropertyListFormat *)format error:(NSError **)error {
    const uint8_t *b = data.bytes;
    size_t n = data.length;
    id v = nil;
    NSPropertyListFormat f = NSPropertyListXMLFormat_v1_0;
    if (n >= 8 && !memcmp(b, "bplist00", 8)) {
        v = parse_binary(b, n);
        f = NSPropertyListBinaryFormat_v1_0;
    } else {
        NSData *xml = xml_as_utf8(data);
        b = xml.bytes;
        n = xml.length;
        v = parse_xml((const char *)b, n);
        if (!v && !looks_like_xml((const char *)b, n) && (v = BNOpenStepPropertyList(data))) f = NSPropertyListOpenStepFormat;
    }
    if (!v) {
        if (error)
            *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSPropertyListReadCorruptError
                                     userInfo:@{NSLocalizedDescriptionKey : @"The data couldn’t be read because it isn’t in the correct format."}];
        return nil;
    }
    if (format) *format = f;
    return opt & (NSPropertyListMutableContainers | NSPropertyListMutableContainersAndLeaves)
               ? editable(v, (opt & NSPropertyListMutableContainersAndLeaves) != 0,
                          [NSMapTable mapTableWithKeyOptions:NSPointerFunctionsObjectPointerPersonality valueOptions:NSPointerFunctionsStrongMemory]) : v;
}
+ (NSData *)dataWithPropertyList:(id)plist format:(NSPropertyListFormat)format
                         options:(NSPropertyListWriteOptions)opt error:(NSError **)error {
    if (format == NSPropertyListBinaryFormat_v1_0) {
        NSData *d = bplist_write(plist);
        if (!d && error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSPropertyListWriteInvalidError userInfo:nil];
        return d;
    }
    if (format != NSPropertyListXMLFormat_v1_0) { /* the old format is only read */
        if (error) *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSPropertyListWriteInvalidError userInfo:nil];
        return nil;
    }
    NSMutableString *out = [NSMutableString stringWithString:
        @"<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        @"<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n"
        @"<plist version=\"1.0\">\n"];
    if (!xml_write(out, plist, 0)) {
        if (error)
            *error = [NSError errorWithDomain:NSCocoaErrorDomain code:NSPropertyListWriteInvalidError userInfo:nil];
        return nil;
    }
    [out appendString:@"</plist>\n"];
    return [out dataUsingEncoding:NSUTF8StringEncoding];
}
+ (BOOL)propertyList:(id)plist isValidForFormat:(NSPropertyListFormat)format {
    NSMutableString *scratch = [NSMutableString string];
    return xml_write(scratch, plist, 0);
}
+ (id)propertyListFromData:(NSData *)data mutabilityOption:(NSPropertyListMutabilityOptions)options
                    format:(NSPropertyListFormat *)format errorDescription:(NSString **)description {
    __autoreleasing NSError *error = nil;
    id list = data ? [self propertyListWithData:data options:options format:format error:&error] : nil;
    if (description) *description = list ? nil : error.localizedDescription ?: @"no data";
    return list;
}
@end
