/* NSAttributedString and NSMutableAttributedString, toll-free bridged to
 * CFAttributedString: the concrete class (__NSCFAttributedString) is the
 * CF type's, and these methods call CF. For a program's own subclass they
 * are written in terms of the methods a subclass must provide: -string,
 * -attributesAtIndex:effectiveRange:, and when mutable
 * -replaceCharactersInRange:withString: and -setAttributes:range:. */

#import <Foundation/Foundation.h>
#import <objc/runtime.h>

static CFAttributedStringRef CF(id s) { return (__bridge CFAttributedStringRef)s; }
static CFMutableAttributedStringRef MCF(id s) { return (__bridge CFMutableAttributedStringRef)s; }
static BOOL is_cf(id s) {
    static Class concrete;
    if (!concrete) concrete = objc_getClass("__NSCFAttributedString");
    return [s isKindOfClass:concrete];
}
/* A program's subclass; +alloc on the two public classes gives the
 * concrete one. */
static BOOL is_subclass(id s) { return !is_cf(s); }
extern CFAttributedStringRef _bn_attributed_allocate(Boolean mutable) CF_RETURNS_RETAINED;
extern void _bn_attributed_fill(CFAttributedStringRef string, CFAttributedStringRef from);
static void abstract(id self, SEL sel) {
    [NSException raise:NSInvalidArgumentException format:@"-%s only defined for abstract class.  Define -[%s %s]!",
                                                         sel_getName(sel), object_getClassName(self), sel_getName(sel)];
}

/* Gives the object +alloc made the contents of a +1 CF attributed string.
 * It stays the same object, as on a Mac: bridges from other languages
 * (Rococoa) keep and release what +alloc returned. */
static id adopt(id self, CFAttributedStringRef a) {
    if (!a) return nil;
    _bn_attributed_fill(CF(self), a);
    CFRelease(a);
    return self;
}
static void check(id s, NSRange r, const char *what) {
    if (NSMaxRange(r) > [s length])
        [NSException raise:NSRangeException format:@"-[NSAttributedString %s]: range {%lu, %lu} out of bounds; length %lu",
                                                    what, (unsigned long)r.location, (unsigned long)r.length,
                                                    (unsigned long)[s length]];
}

/* A CF attributed string (+1) with the contents of any attributed string. */
static CFMutableAttributedStringRef create_cf(NSAttributedString *a) {
    if (!a) return NULL;
    if (is_cf(a)) return CFAttributedStringCreateMutableCopy(NULL, 0, CF(a));
    CFMutableAttributedStringRef m = CFAttributedStringCreateMutable(NULL, 0);
    NSString *s = a.string;
    CFAttributedStringReplaceString(m, CFRangeMake(0, 0), (__bridge CFStringRef)s);
    for (NSUInteger i = 0, n = s.length; i < n;) {
        NSRange r;
        NSDictionary *d = [a attributesAtIndex:i effectiveRange:&r];
        NSUInteger end = MIN(NSMaxRange(r), n);
        CFAttributedStringSetAttributes(m, CFRangeMake((CFIndex)i, (CFIndex)(end - i)), (__bridge CFDictionaryRef)(d ?: @{}), true);
        i = end;
    }
    return m;
}
/* Gives each run in `range` the attributes `change` makes of its own. */
static void change_runs(NSMutableAttributedString *s, NSRange range, void (NS_NOESCAPE ^change)(NSMutableDictionary *)) {
    [s beginEditing];
    for (NSUInteger i = range.location; i < NSMaxRange(range);) {
        NSRange r;
        NSMutableDictionary *d = [NSMutableDictionary dictionaryWithDictionary:[s attributesAtIndex:i effectiveRange:&r] ?: @{}];
        NSUInteger end = MIN(NSMaxRange(r), NSMaxRange(range));
        change(d);
        [s setAttributes:d range:NSMakeRange(i, end - i)];
        i = end;
    }
    [s endEditing];
}

@implementation NSAttributedString (Foundation)
+ (instancetype)allocWithZone:(NSZone *)zone {
    BOOL fixed = self == [NSAttributedString class];
    if (!fixed && self != [NSMutableAttributedString class] && self != objc_getClass("__NSCFAttributedString"))
        return [super allocWithZone:zone];
    return (__bridge_transfer id)_bn_attributed_allocate(!fixed);
}
- (instancetype)init {
    if (is_subclass(self)) return [super init];
    return [self initWithString:@""];
}
- (instancetype)initWithString:(NSString *)str { return [self initWithString:str attributes:nil]; }
- (instancetype)initWithString:(NSString *)str attributes:(NSDictionary *)attrs {
    if (is_subclass(self))
        [NSException raise:NSInvalidArgumentException
                    format:@"-[%s initWithString:attributes:]: a subclass must initialise its own storage", object_getClassName(self)];
    return adopt(self, CFAttributedStringCreate(NULL, (__bridge CFStringRef)(str ?: @""),
                                                (__bridge CFDictionaryRef)(attrs ?: @{})));
}
- (instancetype)initWithAttributedString:(NSAttributedString *)a {
    if (is_subclass(self))
        [NSException raise:NSInvalidArgumentException
                    format:@"-[%s initWithAttributedString:]: a subclass must initialise its own storage", object_getClassName(self)];
    if (a && !is_cf(a)) return adopt(self, create_cf(a));
    return adopt(self, CFAttributedStringCreateCopy(NULL, CF(a)));
}
- (NSString *)string {
    if (!is_cf(self)) abstract(self, _cmd);
    return [(__bridge NSString *)CFAttributedStringGetString(CF(self)) copy];
}
- (NSUInteger)length {
    if (!is_cf(self)) return self.string.length;
    return (NSUInteger)CFAttributedStringGetLength(CF(self));
}
- (NSDictionary *)attributesAtIndex:(NSUInteger)i effectiveRange:(NSRangePointer)range {
    if (!is_cf(self)) abstract(self, _cmd);
    if (i >= self.length) check(self, NSMakeRange(i, 1), "attributesAtIndex:effectiveRange:");
    CFRange r;
    CFDictionaryRef d = CFAttributedStringGetAttributes(CF(self), (CFIndex)i, &r);
    if (range) *range = NSMakeRange((NSUInteger)r.location, (NSUInteger)r.length);
    return d ? (__bridge NSDictionary *)d : @{};
}
- (id)attribute:(NSAttributedStringKey)name atIndex:(NSUInteger)i effectiveRange:(NSRangePointer)range {
    if (!is_cf(self)) return [self attributesAtIndex:i effectiveRange:range][name];
    if (i >= self.length) check(self, NSMakeRange(i, 1), "attribute:atIndex:effectiveRange:");
    CFRange r;
    CFTypeRef v = CFAttributedStringGetAttribute(CF(self), (CFIndex)i, (__bridge CFStringRef)name, &r);
    if (range) *range = NSMakeRange((NSUInteger)r.location, (NSUInteger)r.length);
    return (__bridge id)v;
}
/* The longest range around `i`, within `limit`, with the same attributes. */
- (NSDictionary *)attributesAtIndex:(NSUInteger)i longestEffectiveRange:(NSRangePointer)range inRange:(NSRange)limit {
    NSRange r;
    NSDictionary *d = [self attributesAtIndex:i effectiveRange:&r];
    if (range) {
        NSUInteger lo = r.location, hi = NSMaxRange(r);
        while (lo > limit.location) {
            NSRange p;
            if (![[self attributesAtIndex:lo - 1 effectiveRange:&p] isEqual:d]) break;
            lo = p.location;
        }
        while (hi < NSMaxRange(limit)) {
            NSRange n;
            if (![[self attributesAtIndex:hi effectiveRange:&n] isEqual:d]) break;
            hi = NSMaxRange(n);
        }
        lo = MAX(lo, limit.location);
        hi = MIN(hi, NSMaxRange(limit));
        *range = NSMakeRange(lo, hi - lo);
    }
    return d;
}
- (id)attribute:(NSAttributedStringKey)name atIndex:(NSUInteger)i longestEffectiveRange:(NSRangePointer)range
        inRange:(NSRange)limit {
    NSRange r;
    id v = [self attribute:name atIndex:i effectiveRange:&r];
    if (range) {
        NSUInteger lo = r.location, hi = NSMaxRange(r);
        while (lo > limit.location) {
            NSRange p;
            id w = [self attribute:name atIndex:lo - 1 effectiveRange:&p];
            if (!(w == v || [w isEqual:v])) break;
            lo = p.location;
        }
        while (hi < NSMaxRange(limit)) {
            NSRange n;
            id w = [self attribute:name atIndex:hi effectiveRange:&n];
            if (!(w == v || [w isEqual:v])) break;
            hi = NSMaxRange(n);
        }
        lo = MAX(lo, limit.location);
        hi = MIN(hi, NSMaxRange(limit));
        *range = NSMakeRange(lo, hi - lo);
    }
    return v;
}
- (NSAttributedString *)attributedSubstringFromRange:(NSRange)range {
    check(self, range, "attributedSubstringFromRange:");
    NSMutableAttributedString *m = [[NSMutableAttributedString alloc]
        initWithString:[self.string substringWithRange:range]];
    NSUInteger i = range.location;
    while (i < NSMaxRange(range)) {
        NSRange r;
        NSDictionary *d = [self attributesAtIndex:i effectiveRange:&r];
        NSUInteger end = MIN(NSMaxRange(r), NSMaxRange(range));
        [m setAttributes:d range:NSMakeRange(i - range.location, end - i)];
        i = end;
    }
    return [m copy];
}
- (void)enumerateAttributesInRange:(NSRange)range options:(NSAttributedStringEnumerationOptions)opts
                        usingBlock:(void (NS_NOESCAPE ^)(NSDictionary *, NSRange, BOOL *))block {
    check(self, range, "enumerateAttributesInRange:options:usingBlock:");
    NSMutableArray *runs = [NSMutableArray array];
    NSUInteger i = range.location;
    while (i < NSMaxRange(range)) {
        NSRange r;
        NSDictionary *d = (opts & NSAttributedStringEnumerationLongestEffectiveRangeNotRequired)
                              ? [self attributesAtIndex:i effectiveRange:&r]
                              : [self attributesAtIndex:i longestEffectiveRange:&r inRange:range];
        NSUInteger start = MAX(r.location, i), end = MIN(NSMaxRange(r), NSMaxRange(range));
        [runs addObject:@[ d, [NSValue valueWithRange:NSMakeRange(start, end - start)] ]];
        i = end;
    }
    NSEnumerator *e = (opts & NSAttributedStringEnumerationReverse) ? runs.reverseObjectEnumerator : runs.objectEnumerator;
    BOOL stop = NO;
    for (NSArray *run in e) {
        block(run[0], [run[1] rangeValue], &stop);
        if (stop) break;
    }
}
- (void)enumerateAttribute:(NSAttributedStringKey)name inRange:(NSRange)range
                   options:(NSAttributedStringEnumerationOptions)opts
                usingBlock:(void (NS_NOESCAPE ^)(id, NSRange, BOOL *))block {
    check(self, range, "enumerateAttribute:inRange:options:usingBlock:");
    NSMutableArray *runs = [NSMutableArray array];
    NSUInteger i = range.location;
    while (i < NSMaxRange(range)) {
        NSRange r;
        id v = (opts & NSAttributedStringEnumerationLongestEffectiveRangeNotRequired)
                   ? [self attribute:name atIndex:i effectiveRange:&r]
                   : [self attribute:name atIndex:i longestEffectiveRange:&r inRange:range];
        NSUInteger start = MAX(r.location, i), end = MIN(NSMaxRange(r), NSMaxRange(range));
        [runs addObject:@[ v ?: [NSNull null], [NSValue valueWithRange:NSMakeRange(start, end - start)] ]];
        i = end;
    }
    NSEnumerator *e = (opts & NSAttributedStringEnumerationReverse) ? runs.reverseObjectEnumerator : runs.objectEnumerator;
    BOOL stop = NO;
    for (NSArray *run in e) {
        id v = run[0] == [NSNull null] ? nil : run[0];
        block(v, [run[1] rangeValue], &stop);
        if (stop) break;
    }
}
- (BOOL)isEqualToAttributedString:(NSAttributedString *)o {
    if (o == self) return YES;
    if (![o isKindOfClass:[NSAttributedString class]] || ![self.string isEqualToString:o.string]) return NO;
    NSUInteger i = 0, n = self.length;
    while (i < n) {
        NSRange a, b;
        NSDictionary *x = [self attributesAtIndex:i effectiveRange:&a], *y = [o attributesAtIndex:i effectiveRange:&b];
        if (![x isEqual:y]) return NO;
        i = MIN(NSMaxRange(a), NSMaxRange(b));
    }
    return YES;
}
- (BOOL)isEqual:(id)o { return [o isKindOfClass:[NSAttributedString class]] && [self isEqualToAttributedString:o]; }
- (NSUInteger)hash { return self.string.hash; }
- (id)copyWithZone:(NSZone *)zone {
    if (is_cf(self)) return (__bridge_transfer id)CFAttributedStringCreateCopy(NULL, CF(self));
    return [(__bridge_transfer NSMutableAttributedString *)create_cf(self) copy];
}
- (id)mutableCopyWithZone:(NSZone *)zone {
    return (__bridge_transfer id)create_cf(self);
}
- (NSString *)description {
    NSMutableString *s = [NSMutableString string];
    NSUInteger i = 0, n = self.length;
    while (i < n) {
        NSRange r;
        NSDictionary *d = [self attributesAtIndex:i effectiveRange:&r];
        [s appendFormat:@"%@%@", [self.string substringWithRange:r], d];
        i = NSMaxRange(r);
    }
    return s;
}
@end

@implementation NSMutableAttributedString (Foundation)
- (NSMutableString *)mutableString {
    /* A snapshot: edits to it do not reach the attributed string. */
    return [self.string mutableCopy];
}
- (void)replaceCharactersInRange:(NSRange)range withString:(NSString *)str {
    if (!is_cf(self)) abstract(self, _cmd);
    check(self, range, "replaceCharactersInRange:withString:");
    CFAttributedStringReplaceString(MCF(self), CFRangeMake((CFIndex)range.location, (CFIndex)range.length),
                                    (__bridge CFStringRef)(str ?: @""));
}
- (void)replaceCharactersInRange:(NSRange)range withAttributedString:(NSAttributedString *)a {
    check(self, range, "replaceCharactersInRange:withAttributedString:");
    if (!is_cf(self)) {
        a = [a copy]; /* it may be this string */
        [self beginEditing];
        [self replaceCharactersInRange:range withString:a.string ?: @""];
        for (NSUInteger i = 0, n = a.length; i < n;) {
            NSRange r;
            NSDictionary *d = [a attributesAtIndex:i effectiveRange:&r];
            [self setAttributes:d range:NSMakeRange(range.location + i, NSMaxRange(r) - i)];
            i = NSMaxRange(r);
        }
        [self endEditing];
        return;
    }
    CFMutableAttributedStringRef other = a && !is_cf(a) ? create_cf(a) : NULL;
    CFAttributedStringReplaceAttributedString(MCF(self), CFRangeMake((CFIndex)range.location, (CFIndex)range.length),
                                              other ?: CF(a));
    if (other) CFRelease(other);
}
- (void)setAttributes:(NSDictionary *)attrs range:(NSRange)range {
    if (!is_cf(self)) abstract(self, _cmd);
    check(self, range, "setAttributes:range:");
    CFAttributedStringSetAttributes(MCF(self), CFRangeMake((CFIndex)range.location, (CFIndex)range.length),
                                    (__bridge CFDictionaryRef)(attrs ?: @{}), true);
}
- (void)addAttribute:(NSAttributedStringKey)name value:(id)value range:(NSRange)range {
    if (!value) [NSException raise:NSInvalidArgumentException format:@"-[NSMutableAttributedString addAttribute:value:range:]: nil value"];
    check(self, range, "addAttribute:value:range:");
    if (!is_cf(self)) return change_runs(self, range, ^(NSMutableDictionary *d) { d[name] = value; });
    CFAttributedStringSetAttribute(MCF(self), CFRangeMake((CFIndex)range.location, (CFIndex)range.length),
                                   (__bridge CFStringRef)name, (__bridge CFTypeRef)value);
}
- (void)addAttributes:(NSDictionary *)attrs range:(NSRange)range {
    check(self, range, "addAttributes:range:");
    if (!is_cf(self)) return change_runs(self, range, ^(NSMutableDictionary *d) { [d addEntriesFromDictionary:attrs]; });
    CFAttributedStringSetAttributes(MCF(self), CFRangeMake((CFIndex)range.location, (CFIndex)range.length),
                                    (__bridge CFDictionaryRef)attrs, false);
}
- (void)removeAttribute:(NSAttributedStringKey)name range:(NSRange)range {
    check(self, range, "removeAttribute:range:");
    if (!is_cf(self)) return change_runs(self, range, ^(NSMutableDictionary *d) { [d removeObjectForKey:name]; });
    CFAttributedStringRemoveAttribute(MCF(self), CFRangeMake((CFIndex)range.location, (CFIndex)range.length),
                                      (__bridge CFStringRef)name);
}
- (void)insertAttributedString:(NSAttributedString *)a atIndex:(NSUInteger)loc {
    [self replaceCharactersInRange:NSMakeRange(loc, 0) withAttributedString:a];
}
- (void)appendAttributedString:(NSAttributedString *)a {
    [self replaceCharactersInRange:NSMakeRange(self.length, 0) withAttributedString:a];
}
- (void)deleteCharactersInRange:(NSRange)range { [self replaceCharactersInRange:range withString:@""]; }
- (void)setAttributedString:(NSAttributedString *)a {
    [self replaceCharactersInRange:NSMakeRange(0, self.length) withAttributedString:a];
}
- (void)beginEditing { if (is_cf(self)) CFAttributedStringBeginEditing(MCF(self)); }
- (void)endEditing { if (is_cf(self)) CFAttributedStringEndEditing(MCF(self)); }
@end
