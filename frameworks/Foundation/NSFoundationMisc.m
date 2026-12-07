/* Smaller Foundation classes: NSLocale (as its identifier), NSCache,
 * NSAssertionHandler, NSValueTransformer's names, NSUserActivity,
 * NSAffineTransform, NSDecimalNumber over double, NSInvocation's
 * argument storage, and keyed archiving through property lists. */

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

/* ---- NSLocale ---- */

NSString *const NSLocaleIdentifier = @"kCFLocaleIdentifierKey";
NSString *const NSLocaleLanguageCode = @"kCFLocaleLanguageCodeKey";
NSString *const NSLocaleCountryCode = @"kCFLocaleCountryCodeKey";
NSString *const NSLocaleScriptCode = @"kCFLocaleScriptCodeKey";
NSString *const NSLocaleVariantCode = @"kCFLocaleVariantCodeKey";
NSString *const NSLocaleCalendar = @"kCFLocaleCalendarKey";
NSString *const NSLocaleCollationIdentifier = @"collation";
NSString *const NSLocaleCollatorIdentifier = @"kCFLocaleCollatorIdentifierKey";
NSString *const NSLocaleCurrencyCode = @"currency";

@implementation NSLocale (Foundation)
static const char k_locale_ident;
+ (instancetype)localeWithLocaleIdentifier:(NSString *)ident { return [[self alloc] initWithLocaleIdentifier:ident]; }
- (instancetype)initWithLocaleIdentifier:(NSString *)ident {
    self = [super init];
    objc_setAssociatedObject(self, &k_locale_ident, [ident copy] ?: @"en_US", OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return self;
}
- (NSString *)localeIdentifier { return objc_getAssociatedObject(self, &k_locale_ident) ?: @"en_US"; }
static NSString *env_locale(void) {
    const char *l = getenv("LC_ALL");
    if (!l || !*l) l = getenv("LANG");
    if (!l || !*l || !strcmp(l, "C") || !strcmp(l, "POSIX")) return @"en_US";
    NSString *s = [NSString stringWithUTF8String:l];
    NSRange dot = [s rangeOfString:@"."];
    return dot.location == NSNotFound ? s : [s substringToIndex:dot.location];
}
+ (NSLocale *)currentLocale { return [self localeWithLocaleIdentifier:env_locale()]; }
+ (NSLocale *)autoupdatingCurrentLocale { return [self currentLocale]; }
+ (NSLocale *)systemLocale { return [self localeWithLocaleIdentifier:@""]; }
+ (NSArray<NSString *> *)availableLocaleIdentifiers { return @[ @"en_US", @"en_GB", @"de_DE", @"fr_FR", @"ja_JP" ]; }
+ (NSArray<NSString *> *)preferredLanguages {
    NSString *l = env_locale();
    return @[ [l stringByReplacingOccurrencesOfString:@"_" withString:@"-"] ];
}
- (NSString *)languageCode {
    NSString *i = self.localeIdentifier;
    NSRange u = [i rangeOfString:@"_"];
    return u.location == NSNotFound ? i : [i substringToIndex:u.location];
}
- (NSString *)countryCode {
    NSString *i = self.localeIdentifier;
    NSRange u = [i rangeOfString:@"_"];
    return u.location == NSNotFound ? nil : [i substringFromIndex:NSMaxRange(u)];
}
/* names in this locale's language, from Foundation's tables (Swift) */
char *_bn_locale_display_name(const char *display, char kind, const char *code);
static NSString *display_name(NSLocale *l, char kind, NSString *code) {
    if (!code.length) return nil;
    char *c = _bn_locale_display_name(l.localeIdentifier.UTF8String ?: "", kind, code.UTF8String);
    if (!c) return nil;
    NSString *s = [NSString stringWithUTF8String:c];
    free(c);
    return s;
}
- (NSString *)localizedStringForLocaleIdentifier:(NSString *)ident { return display_name(self, 'I', ident); }
- (NSString *)localizedStringForLanguageCode:(NSString *)code { return display_name(self, 'L', code); }
- (NSString *)localizedStringForCountryCode:(NSString *)code { return display_name(self, 'R', code); }
- (NSString *)localizedStringForScriptCode:(NSString *)code { return display_name(self, 'S', code); }
- (NSString *)localizedStringForVariantCode:(NSString *)code { return display_name(self, 'V', code); }
- (NSString *)localizedStringForCalendarIdentifier:(NSString *)ident { return display_name(self, 'C', ident); }
- (NSString *)localizedStringForCollationIdentifier:(NSString *)ident { return display_name(self, 'O', ident); }
- (NSString *)localizedStringForCollatorIdentifier:(NSString *)ident { return display_name(self, 'I', ident); }
- (NSString *)localizedStringForCurrencyCode:(NSString *)code { return display_name(self, '$', code); }
- (NSString *)displayNameForKey:(NSString *)key value:(id)value {
    if (![value isKindOfClass:[NSString class]]) return nil;
    if ([key isEqual:NSLocaleIdentifier] || [key isEqual:NSLocaleCollatorIdentifier]) return display_name(self, 'I', value);
    if ([key isEqual:NSLocaleLanguageCode]) return display_name(self, 'L', value);
    if ([key isEqual:NSLocaleCountryCode]) return display_name(self, 'R', value);
    if ([key isEqual:NSLocaleScriptCode]) return display_name(self, 'S', value);
    if ([key isEqual:NSLocaleVariantCode]) return display_name(self, 'V', value);
    if ([key isEqual:NSLocaleCalendar]) return display_name(self, 'C', value);
    if ([key isEqual:NSLocaleCollationIdentifier]) return display_name(self, 'O', value);
    if ([key isEqual:NSLocaleCurrencyCode]) return display_name(self, '$', value);
    return nil;
}
- (id)objectForKey:(id)key { return nil; }
- (id)copyWithZone:(NSZone *)zone { return self; }
- (BOOL)isEqual:(id)o { return [o isKindOfClass:[NSLocale class]] && [[o localeIdentifier] isEqual:self.localeIdentifier]; }
- (NSUInteger)hash { return self.localeIdentifier.hash; }
- (NSString *)description { return [NSString stringWithFormat:@"%@ (fixed)", self.localeIdentifier]; }
@end

/* ---- NSCache: a dictionary with limits that evicts the oldest ---- */

/* Keys are retained, not copied (unlike a dictionary's): programs key
 * caches with their own objects, which need not be copyable. */
@implementation NSCache {
    CFMutableDictionaryRef _objects, _costs;
    NSMutableArray *_order;
    NSUInteger _totalCost, _countLimit, _totalCostLimit;
    NSString *_name;
    BOOL _evicts;
    __weak id<NSCacheDelegate> _delegate;
}
- (instancetype)init {
    self = [super init];
    _objects = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    _costs = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, NULL);
    _order = [NSMutableArray array];
    _name = @"";
    _evicts = YES;
    return self;
}
- (void)dealloc {
    CFRelease(_objects);
    CFRelease(_costs);
}
- (NSString *)name { return _name; }
- (void)setName:(NSString *)n { _name = [n copy] ?: @""; }
- (id<NSCacheDelegate>)delegate { return _delegate; }
- (void)setDelegate:(id<NSCacheDelegate>)d { _delegate = d; }
- (NSUInteger)countLimit { return _countLimit; }
- (void)setCountLimit:(NSUInteger)l {
    _countLimit = l;
    [self _bn_trim];
}
- (NSUInteger)totalCostLimit { return _totalCostLimit; }
- (void)setTotalCostLimit:(NSUInteger)l {
    _totalCostLimit = l;
    [self _bn_trim];
}
- (BOOL)evictsObjectsWithDiscardedContent { return _evicts; }
- (void)setEvictsObjectsWithDiscardedContent:(BOOL)b { _evicts = b; }
- (id)objectForKey:(id)key {
    if (!key) return nil;
    @synchronized(self) {
        id found = (__bridge id)CFDictionaryGetValue(_objects, (__bridge const void *)key);
        if (getenv("BITTEN_CACHE_DEBUG"))
            fprintf(stderr, "bitten: cache %p '%s' %s key %s %s (%lu entries)\n", (__bridge void *)self, _name.UTF8String,
                    found ? "hit" : "miss", object_getClassName(key), [[key description] UTF8String] ?: "",
                    (unsigned long)CFDictionaryGetCount(_objects));
        return found;
    }
}
- (void)setObject:(id)obj forKey:(id)key { [self setObject:obj forKey:key cost:0]; }
- (void)_bn_forget:(id)key {
    _totalCost -= (NSUInteger)CFDictionaryGetValue(_costs, (__bridge const void *)key);
    CFDictionaryRemoveValue(_objects, (__bridge const void *)key);
    CFDictionaryRemoveValue(_costs, (__bridge const void *)key);
    for (NSUInteger i = 0; i < _order.count; i++)
        if ([_order[i] isEqual:key]) {
            [_order removeObjectAtIndex:i];
            break;
        }
}
- (void)setObject:(id)obj forKey:(id)key cost:(NSUInteger)cost {
    if (!key) return;
    if (!obj) {
        [self removeObjectForKey:key];
        return;
    }
    @synchronized(self) {
        if (CFDictionaryContainsKey(_objects, (__bridge const void *)key)) [self _bn_forget:key];
        CFDictionarySetValue(_objects, (__bridge const void *)key, (__bridge const void *)obj);
        CFDictionarySetValue(_costs, (__bridge const void *)key, (const void *)cost);
        _totalCost += cost;
        [_order addObject:key];
    }
    [self _bn_trim];
}
- (void)removeObjectForKey:(id)key {
    if (!key) return;
    @synchronized(self) {
        if (CFDictionaryContainsKey(_objects, (__bridge const void *)key)) [self _bn_forget:key];
    }
}
- (void)removeAllObjects {
    @synchronized(self) {
        CFDictionaryRemoveAllValues(_objects);
        CFDictionaryRemoveAllValues(_costs);
        [_order removeAllObjects];
        _totalCost = 0;
    }
}
- (void)_bn_trim {
    for (;;) {
        id key, obj;
        @synchronized(self) {
            NSUInteger n = (NSUInteger)CFDictionaryGetCount(_objects);
            BOOL over = (_countLimit && n > _countLimit) || (_totalCostLimit && _totalCost > _totalCostLimit);
            if (!over || !_order.count) return;
            key = _order.firstObject;
            obj = (__bridge id)CFDictionaryGetValue(_objects, (__bridge const void *)key);
        }
        id<NSCacheDelegate> d = _delegate;
        if ([d respondsToSelector:@selector(cache:willEvictObject:)]) [d cache:self willEvictObject:obj];
        [self removeObjectForKey:key];
    }
}
@end

/* ---- NSAssertionHandler ---- */

@implementation NSAssertionHandler
+ (NSAssertionHandler *)currentHandler {
    NSMutableDictionary *t = [NSThread currentThread].threadDictionary;
    NSAssertionHandler *h = t[@"NSAssertionHandler"];
    if (!h) t[@"NSAssertionHandler"] = h = [NSAssertionHandler new];
    return h;
}
- (void)handleFailureInMethod:(SEL)selector object:(id)object file:(NSString *)file lineNumber:(NSInteger)line
                  description:(NSString *)format, ... {
    va_list ap;
    va_start(ap, format);
    NSString *d = format ? [[NSString alloc] initWithFormat:format arguments:ap] : @"";
    va_end(ap);
    NSLog(@"*** Assertion failure in -[%@ %@], %@:%ld", [object class], NSStringFromSelector(selector), file, (long)line);
    [NSException raise:NSInternalInconsistencyException format:@"%@", d];
}
- (void)handleFailureInFunction:(NSString *)function file:(NSString *)file lineNumber:(NSInteger)line
                    description:(NSString *)format, ... {
    va_list ap;
    va_start(ap, format);
    NSString *d = format ? [[NSString alloc] initWithFormat:format arguments:ap] : @"";
    va_end(ap);
    NSLog(@"*** Assertion failure in %@(), %@:%ld", function, file, (long)line);
    [NSException raise:NSInternalInconsistencyException format:@"%@", d];
}
@end

NSValueTransformerName const NSNegateBooleanTransformerName = @"NSNegateBoolean";
NSValueTransformerName const NSIsNilTransformerName = @"NSIsNil";
NSValueTransformerName const NSIsNotNilTransformerName = @"NSIsNotNil";
NSValueTransformerName const NSUnarchiveFromDataTransformerName = @"NSUnarchiveFromData";
NSValueTransformerName const NSKeyedUnarchiveFromDataTransformerName = @"NSKeyedUnarchiveFromData";
NSValueTransformerName const NSSecureUnarchiveFromDataTransformerName = @"NSSecureUnarchiveFromData";

/* ---- NSUserActivity: handoff and indexing state, not published ---- */

@implementation NSUserActivity {
    NSString *_activityType, *_title, *_persistentIdentifier;
    NSMutableDictionary *_userInfo;
    NSURL *_webpageURL;
    BOOL _eligibleForHandoff, _eligibleForSearch, _eligibleForPublicIndexing, _needsSave, _current;
    NSSet<NSString *> *_requiredUserInfoKeys, *_keywords;
    __weak id<NSUserActivityDelegate> _delegate;
}
- (instancetype)initWithActivityType:(NSString *)type {
    self = [super init];
    _activityType = [type copy];
    _userInfo = [NSMutableDictionary dictionary];
    _eligibleForHandoff = YES;
    return self;
}
- (instancetype)init { return [self initWithActivityType:[NSBundle mainBundle].bundleIdentifier ?: @"activity"]; }
- (NSString *)activityType { return _activityType; }
- (NSString *)title { return _title; }
- (void)setTitle:(NSString *)t { _title = [t copy]; }
- (NSDictionary *)userInfo { return [_userInfo copy]; }
- (void)setUserInfo:(NSDictionary *)u { _userInfo = [u mutableCopy] ?: [NSMutableDictionary dictionary]; }
- (void)addUserInfoEntriesFromDictionary:(NSDictionary *)d { [_userInfo addEntriesFromDictionary:d]; }
- (NSSet *)requiredUserInfoKeys { return _requiredUserInfoKeys; }
- (void)setRequiredUserInfoKeys:(NSSet *)k { _requiredUserInfoKeys = [k copy]; }
- (NSSet *)keywords { return _keywords ?: [NSSet set]; }
- (void)setKeywords:(NSSet *)k { _keywords = [k copy]; }
- (NSURL *)webpageURL { return _webpageURL; }
- (void)setWebpageURL:(NSURL *)u { _webpageURL = u; }
- (NSString *)persistentIdentifier { return _persistentIdentifier; }
- (void)setPersistentIdentifier:(NSString *)p { _persistentIdentifier = [p copy]; }
- (BOOL)isEligibleForHandoff { return _eligibleForHandoff; }
- (void)setEligibleForHandoff:(BOOL)b { _eligibleForHandoff = b; }
- (BOOL)isEligibleForSearch { return _eligibleForSearch; }
- (void)setEligibleForSearch:(BOOL)b { _eligibleForSearch = b; }
- (BOOL)isEligibleForPublicIndexing { return _eligibleForPublicIndexing; }
- (void)setEligibleForPublicIndexing:(BOOL)b { _eligibleForPublicIndexing = b; }
- (BOOL)needsSave { return _needsSave; }
- (void)setNeedsSave:(BOOL)b { _needsSave = b; }
- (id<NSUserActivityDelegate>)delegate { return _delegate; }
- (void)setDelegate:(id<NSUserActivityDelegate>)d { _delegate = d; }
- (void)becomeCurrent { _current = YES; }
- (void)resignCurrent { _current = NO; }
- (void)invalidate { _current = NO; }
@end

/* ---- NSAffineTransform ---- */

@implementation NSAffineTransform {
    NSAffineTransformStruct _t;
}
+ (NSAffineTransform *)transform { return [self new]; }
- (instancetype)init {
    self = [super init];
    _t = (NSAffineTransformStruct){1, 0, 0, 1, 0, 0};
    return self;
}
- (instancetype)initWithTransform:(NSAffineTransform *)t {
    self = [super init];
    _t = t ? t.transformStruct : (NSAffineTransformStruct){1, 0, 0, 1, 0, 0};
    return self;
}
- (NSAffineTransformStruct)transformStruct { return _t; }
- (void)setTransformStruct:(NSAffineTransformStruct)t { _t = t; }
- (void)prependTransform:(NSAffineTransform *)o {
    NSAffineTransformStruct a = o.transformStruct, b = _t;
    _t = (NSAffineTransformStruct){a.m11 * b.m11 + a.m12 * b.m21, a.m11 * b.m12 + a.m12 * b.m22,
                                   a.m21 * b.m11 + a.m22 * b.m21, a.m21 * b.m12 + a.m22 * b.m22,
                                   a.tX * b.m11 + a.tY * b.m21 + b.tX, a.tX * b.m12 + a.tY * b.m22 + b.tY};
}
- (void)appendTransform:(NSAffineTransform *)o {
    NSAffineTransformStruct a = _t, b = o.transformStruct;
    _t = (NSAffineTransformStruct){a.m11 * b.m11 + a.m12 * b.m21, a.m11 * b.m12 + a.m12 * b.m22,
                                   a.m21 * b.m11 + a.m22 * b.m21, a.m21 * b.m12 + a.m22 * b.m22,
                                   a.tX * b.m11 + a.tY * b.m21 + b.tX, a.tX * b.m12 + a.tY * b.m22 + b.tY};
}
- (void)translateXBy:(CGFloat)x yBy:(CGFloat)y {
    NSAffineTransform *t = [NSAffineTransform new];
    t.transformStruct = (NSAffineTransformStruct){1, 0, 0, 1, x, y};
    [self prependTransform:t];
}
- (void)scaleBy:(CGFloat)s { [self scaleXBy:s yBy:s]; }
- (void)scaleXBy:(CGFloat)x yBy:(CGFloat)y {
    NSAffineTransform *t = [NSAffineTransform new];
    t.transformStruct = (NSAffineTransformStruct){x, 0, 0, y, 0, 0};
    [self prependTransform:t];
}
- (void)rotateByRadians:(CGFloat)a {
    NSAffineTransform *t = [NSAffineTransform new];
    t.transformStruct = (NSAffineTransformStruct){cos(a), sin(a), -sin(a), cos(a), 0, 0};
    [self prependTransform:t];
}
- (void)rotateByDegrees:(CGFloat)a { [self rotateByRadians:a * M_PI / 180]; }
- (void)invert {
    NSAffineTransformStruct t = _t;
    CGFloat det = t.m11 * t.m22 - t.m12 * t.m21;
    if (det == 0) return;
    _t = (NSAffineTransformStruct){t.m22 / det, -t.m12 / det, -t.m21 / det, t.m11 / det,
                                   (t.m21 * t.tY - t.m22 * t.tX) / det, (t.m12 * t.tX - t.m11 * t.tY) / det};
}
- (NSPoint)transformPoint:(NSPoint)p {
    return NSMakePoint(_t.m11 * p.x + _t.m21 * p.y + _t.tX, _t.m12 * p.x + _t.m22 * p.y + _t.tY);
}
- (NSSize)transformSize:(NSSize)s {
    return NSMakeSize(_t.m11 * s.width + _t.m21 * s.height, _t.m12 * s.width + _t.m22 * s.height);
}
- (id)copyWithZone:(NSZone *)zone { return [[NSAffineTransform alloc] initWithTransform:self]; }
@end

/* ---- NSDecimalNumber: an NSDecimal (38 decimal digits), its arithmetic
 * Swift's Decimal (NSDecimalAdd and the rest, exported from it) ---- */

NSCalculationError NSDecimalAdd(NSDecimal *, const NSDecimal *, const NSDecimal *, NSRoundingMode);
NSCalculationError NSDecimalSubtract(NSDecimal *, const NSDecimal *, const NSDecimal *, NSRoundingMode);
NSCalculationError NSDecimalMultiply(NSDecimal *, const NSDecimal *, const NSDecimal *, NSRoundingMode);
NSCalculationError NSDecimalDivide(NSDecimal *, const NSDecimal *, const NSDecimal *, NSRoundingMode);
NSCalculationError NSDecimalPower(NSDecimal *, const NSDecimal *, NSUInteger, NSRoundingMode);
NSComparisonResult NSDecimalCompare(const NSDecimal *, const NSDecimal *);
long _bn_decimal_description(const NSDecimal *, char *, long);
BOOL _bn_decimal_from_string(NSDecimal *, const char *);

@implementation NSDecimalNumber {
    NSDecimal _d;
}
/* the mantissa's words, then the power of ten, as Foundation computes it
 * (not always the nearest double: 1.234567890123457e+19) */
static double decimal_to_double(const NSDecimal *d) {
    if (d->_length == 0) return d->_isNegative ? NAN : 0;
    double m = 0;
    for (int i = d->_length - 1; i >= 0; i--) m = m * 65536.0 + d->_mantissa[i];
    double v = m * pow(10.0, d->_exponent);
    return d->_isNegative ? -v : v;
}
static NSDecimal decimal_from_double(double v) {
    NSDecimal d;
    memset(&d, 0, sizeof d);
    d._isCompact = 1;
    if (isnan(v) || isinf(v)) { d._isNegative = 1; return d; }
    if (v == 0) return d;
    /* the shortest digits that read back as v */
    char buf[40];
    for (int prec = 1; prec <= 17; prec++) {
        snprintf(buf, sizeof buf, "%.*e", prec - 1, v);
        if (strtod(buf, NULL) == v) break;
    }
    _bn_decimal_from_string(&d, buf);
    return d;
}
+ (NSDecimalNumber *)zero { return [[self alloc] initWithDouble:0]; }
+ (NSDecimalNumber *)one { return [[self alloc] initWithDouble:1]; }
+ (NSDecimalNumber *)notANumber { return [[self alloc] initWithDouble:NAN]; }
+ (NSDecimalNumber *)decimalNumberWithString:(NSString *)s { return [[self alloc] initWithString:s]; }
+ (NSDecimalNumber *)decimalNumberWithMantissa:(unsigned long long)m exponent:(short)e isNegative:(BOOL)neg {
    return [[self alloc] initWithMantissa:m exponent:e isNegative:neg];
}
+ (NSDecimalNumber *)decimalNumberWithDecimal:(NSDecimal)dcm { return [[self alloc] initWithDecimal:dcm]; }
- (instancetype)initWithDecimal:(NSDecimal)dcm {
    self = [super init];
    _d = dcm;
    return self;
}
- (instancetype)initWithDouble:(double)v { return [self initWithDecimal:decimal_from_double(v)]; }
- (instancetype)initWithString:(NSString *)s {
    NSDecimal d;
    memset(&d, 0, sizeof d);
    if (!s || !_bn_decimal_from_string(&d, s.UTF8String)) { memset(&d, 0, sizeof d); d._isNegative = 1; }
    return [self initWithDecimal:d];
}
- (instancetype)initWithMantissa:(unsigned long long)m exponent:(short)e isNegative:(BOOL)neg {
    char buf[48];
    snprintf(buf, sizeof buf, "%s%llue%d", neg ? "-" : "", m, (int)e);
    return [self initWithString:@(buf)];
}
- (NSDecimal)decimalValue { return _d; }
- (double)doubleValue { return decimal_to_double(&_d); }
- (float)floatValue { return (float)self.doubleValue; }
- (long long)longLongValue { return (long long)self.doubleValue; }
- (NSInteger)integerValue { return (NSInteger)self.doubleValue; }
- (int)intValue { return (int)self.doubleValue; }
- (BOOL)boolValue { return self.doubleValue != 0; }
- (const char *)objCType { return "d"; }
- (NSString *)stringValue {
    char buf[64];
    _bn_decimal_description(&_d, buf, sizeof buf);
    return @(buf);
}
- (NSString *)description { return self.stringValue; }
- (NSString *)descriptionWithLocale:(id)locale { return self.stringValue; }
typedef NSCalculationError (*decimal_op)(NSDecimal *, const NSDecimal *, const NSDecimal *, NSRoundingMode);
- (NSDecimalNumber *)_with:(NSDecimalNumber *)o op:(decimal_op)op {
    NSDecimal r, b = o.decimalValue;
    op(&r, &_d, &b, NSRoundPlain);
    return [[NSDecimalNumber alloc] initWithDecimal:r];
}
- (NSDecimalNumber *)decimalNumberByAdding:(NSDecimalNumber *)o { return [self _with:o op:NSDecimalAdd]; }
- (NSDecimalNumber *)decimalNumberBySubtracting:(NSDecimalNumber *)o { return [self _with:o op:NSDecimalSubtract]; }
- (NSDecimalNumber *)decimalNumberByMultiplyingBy:(NSDecimalNumber *)o { return [self _with:o op:NSDecimalMultiply]; }
- (NSDecimalNumber *)decimalNumberByDividingBy:(NSDecimalNumber *)o { return [self _with:o op:NSDecimalDivide]; }
- (NSDecimalNumber *)decimalNumberByRaisingToPower:(NSUInteger)p {
    NSDecimal r;
    NSDecimalPower(&r, &_d, p, NSRoundPlain);
    return [[NSDecimalNumber alloc] initWithDecimal:r];
}
- (NSComparisonResult)compare:(NSNumber *)o {
    if ([o isKindOfClass:[NSDecimalNumber class]]) {
        NSDecimal b = [(NSDecimalNumber *)o decimalValue];
        return NSDecimalCompare(&_d, &b);
    }
    double a = self.doubleValue, v = o.doubleValue;
    return a < v ? NSOrderedAscending : a > v ? NSOrderedDescending : NSOrderedSame;
}
- (BOOL)isEqual:(id)o { return [o isKindOfClass:[NSNumber class]] && [self compare:o] == NSOrderedSame; }
- (NSUInteger)hash { return (NSUInteger)self.doubleValue; }
- (id)copyWithZone:(NSZone *)zone { return self; }
@end

/* ---- NSValueTransformer, NSIndexSet, NSBackgroundActivityScheduler, legacy helpers ---- */

NSString *const NSFileExtensionHidden = @"NSFileExtensionHidden";
NSString *const NSFileBusy = @"NSFileBusy";
NSString *const NSProgressKindFile = @"NSProgressKindFile";

@interface NSValueTransformer : NSObject
+ (void)setValueTransformer:(NSValueTransformer *)transformer forName:(NSString *)name;
+ (NSValueTransformer *)valueTransformerForName:(NSString *)name;
+ (NSArray<NSString *> *)valueTransformerNames;
+ (Class)transformedValueClass;
+ (BOOL)allowsReverseTransformation;
- (id)transformedValue:(id)value;
- (id)reverseTransformedValue:(id)value;
@end

@implementation NSValueTransformer
static NSMutableDictionary<NSString *, NSValueTransformer *> *vt_registry;
+ (void)setValueTransformer:(NSValueTransformer *)transformer forName:(NSString *)name {
    if (!name) return;
    if (!vt_registry) vt_registry = [NSMutableDictionary dictionary];
    if (transformer) vt_registry[name] = transformer;
    else [vt_registry removeObjectForKey:name];
}
+ (NSValueTransformer *)valueTransformerForName:(NSString *)name {
    if (!name) return nil;
    NSValueTransformer *vt = vt_registry[name];
    if (!vt) {
        Class cls = NSClassFromString(name);
        if (cls && [cls isSubclassOfClass:[NSValueTransformer class]]) {
            vt = [[cls alloc] init];
            if (vt) [self setValueTransformer:vt forName:name];
        }
    }
    return vt;
}
+ (NSArray<NSString *> *)valueTransformerNames {
    return vt_registry ? vt_registry.allKeys : @[];
}
+ (Class)transformedValueClass { return [NSObject class]; }
+ (BOOL)allowsReverseTransformation { return NO; }
- (id)transformedValue:(id)value { return value; }
- (id)reverseTransformedValue:(id)value { return value; }
@end

@interface NSFileAccessIntent : NSObject
@property (readonly, copy) NSURL *URL;
+ (instancetype)readingIntentWithURL:(NSURL *)url options:(NSUInteger)options;
+ (instancetype)writingIntentWithURL:(NSURL *)url options:(NSUInteger)options;
@end

@implementation NSFileAccessIntent {
    NSURL *_URL;
    NSUInteger _options;
    BOOL _writing;
}
+ (instancetype)readingIntentWithURL:(NSURL *)url options:(NSUInteger)options {
    NSFileAccessIntent *i = [self new];
    i->_URL = [url copy];
    i->_options = options;
    return i;
}
+ (instancetype)writingIntentWithURL:(NSURL *)url options:(NSUInteger)options {
    NSFileAccessIntent *i = [self new];
    i->_URL = [url copy];
    i->_options = options;
    i->_writing = YES;
    return i;
}
- (NSURL *)URL { return _URL; }
@end

@interface NSFileCoordinator : NSObject
@property (copy) NSString *purposeIdentifier;
- (instancetype)initWithFilePresenter:(id)filePresenterOrNil;
@end

@implementation NSFileCoordinator {
    NSString *_purposeIdentifier;
    id _presenter;
}
+ (void)addFilePresenter:(id)filePresenter {}
+ (void)removeFilePresenter:(id)filePresenter {}
+ (NSArray *)filePresenters { return @[]; }
- (instancetype)initWithFilePresenter:(id)filePresenterOrNil {
    self = [super init];
    _presenter = filePresenterOrNil;
    return self;
}
- (NSString *)purposeIdentifier { return _purposeIdentifier; }
- (void)setPurposeIdentifier:(NSString *)p { _purposeIdentifier = [p copy]; }
- (void)coordinateReadingItemAtURL:(NSURL *)url options:(NSUInteger)options error:(NSError **)outError
                        byAccessor:(void (^)(NSURL *newURL))reader {
    (void)options;
    if (outError) *outError = nil;
    if (reader) reader(url);
}
- (void)coordinateWritingItemAtURL:(NSURL *)url options:(NSUInteger)options error:(NSError **)outError
                        byAccessor:(void (^)(NSURL *newURL))writer {
    (void)options;
    if (outError) *outError = nil;
    if (writer) writer(url);
}
- (void)coordinateReadingItemAtURL:(NSURL *)readingURL options:(NSUInteger)readingOptions
                  writingItemAtURL:(NSURL *)writingURL options:(NSUInteger)writingOptions
                             error:(NSError **)outError
                        byAccessor:(void (^)(NSURL *newReadingURL, NSURL *newWritingURL))readerWriter {
    (void)readingOptions; (void)writingOptions;
    if (outError) *outError = nil;
    if (readerWriter) readerWriter(readingURL, writingURL);
}
- (void)coordinateWritingItemAtURL:(NSURL *)url1 options:(NSUInteger)options1
                  writingItemAtURL:(NSURL *)url2 options:(NSUInteger)options2
                             error:(NSError **)outError
                        byAccessor:(void (^)(NSURL *newURL1, NSURL *newURL2))writer {
    (void)options1; (void)options2;
    if (outError) *outError = nil;
    if (writer) writer(url1, url2);
}
- (void)coordinateAccessWithIntents:(NSArray<NSFileAccessIntent *> *)intents queue:(NSOperationQueue *)queue
                         byAccessor:(void (^)(NSError *error))accessor {
    (void)intents;
    if (!accessor) return;
    if (queue) [queue addOperationWithBlock:^{ accessor(nil); }];
    else accessor(nil);
}
- (void)prepareForReadingItemsAtURLs:(NSArray<NSURL *> *)readingURLs options:(NSUInteger)readingOptions
                  writingItemsAtURLs:(NSArray<NSURL *> *)writingURLs options:(NSUInteger)writingOptions
                               error:(NSError **)outError byAccessor:(void (^)(void (^completionHandler)(void)))batchAccessor {
    (void)readingURLs; (void)readingOptions; (void)writingURLs; (void)writingOptions;
    if (outError) *outError = nil;
    if (batchAccessor) batchAccessor(^{});
}
- (void)itemAtURL:(NSURL *)oldURL willMoveToURL:(NSURL *)newURL {}
- (void)itemAtURL:(NSURL *)oldURL didMoveToURL:(NSURL *)newURL {}
- (void)cancel {}
@end

@interface NSIndexSet : NSObject <NSCopying> {
  @protected
    NSMutableArray<NSNumber *> *_items;
}
+ (instancetype)indexSet;
+ (instancetype)indexSetWithIndex:(NSUInteger)value;
+ (instancetype)indexSetWithIndexesInRange:(NSRange)range;
- (instancetype)initWithIndex:(NSUInteger)value;
- (instancetype)initWithIndexesInRange:(NSRange)range;
- (instancetype)initWithIndexSet:(NSIndexSet *)indexSet;
@property (readonly) NSUInteger count;
@property (readonly) NSUInteger firstIndex;
@property (readonly) NSUInteger lastIndex;
- (BOOL)containsIndex:(NSUInteger)value;
- (NSUInteger)indexGreaterThanIndex:(NSUInteger)value;
- (void)enumerateIndexesUsingBlock:(void (^)(NSUInteger idx, BOOL *stop))block;
@end

@implementation NSIndexSet
+ (instancetype)indexSet { return [[self alloc] init]; }
+ (instancetype)indexSetWithIndex:(NSUInteger)value { return [[self alloc] initWithIndex:value]; }
+ (instancetype)indexSetWithIndexesInRange:(NSRange)range { return [[self alloc] initWithIndexesInRange:range]; }
- (instancetype)init {
    self = [super init];
    if (self) _items = [NSMutableArray array];
    return self;
}
- (instancetype)initWithIndex:(NSUInteger)value {
    self = [self init];
    if (self) [_items addObject:@(value)];
    return self;
}
- (instancetype)initWithIndexesInRange:(NSRange)range {
    self = [self init];
    if (self) {
        for (NSUInteger i = 0; i < range.length; i++) [_items addObject:@(range.location + i)];
    }
    return self;
}
- (instancetype)initWithIndexSet:(NSIndexSet *)indexSet {
    self = [self init];
    if (self && indexSet) [_items addObjectsFromArray:indexSet->_items];
    return self;
}
- (NSUInteger)count { return _items.count; }
- (NSUInteger)firstIndex { return _items.count ? _items.firstObject.unsignedIntegerValue : NSNotFound; }
- (NSUInteger)lastIndex { return _items.count ? _items.lastObject.unsignedIntegerValue : NSNotFound; }
- (BOOL)containsIndex:(NSUInteger)value { return [_items containsObject:@(value)]; }
- (NSUInteger)indexGreaterThanIndex:(NSUInteger)value {
    for (NSNumber *n in _items) {
        NSUInteger v = n.unsignedIntegerValue;
        if (v > value) return v;
    }
    return NSNotFound;
}
- (void)enumerateIndexesUsingBlock:(void (^)(NSUInteger idx, BOOL *stop))block {
    if (!block) return;
    BOOL stop = NO;
    for (NSNumber *n in [_items copy]) {
        block(n.unsignedIntegerValue, &stop);
        if (stop) break;
    }
}
- (id)copyWithZone:(NSZone *)zone { return [[NSIndexSet alloc] initWithIndexSet:self]; }
- (BOOL)isEqual:(id)other {
    if (other == self) return YES;
    if (![other isKindOfClass:[NSIndexSet class]]) return NO;
    return [_items isEqualToArray:((NSIndexSet *)other)->_items];
}
@end

@interface NSMutableIndexSet : NSIndexSet
- (void)addIndex:(NSUInteger)value;
- (void)removeIndex:(NSUInteger)value;
- (void)addIndexesInRange:(NSRange)range;
- (void)removeAllIndexes;
@end

@implementation NSMutableIndexSet
- (void)addIndex:(NSUInteger)value {
    NSNumber *n = @(value);
    if ([_items containsObject:n]) return;
    NSUInteger i = 0;
    while (i < _items.count && _items[i].unsignedIntegerValue < value) i++;
    [_items insertObject:n atIndex:i];
}
- (void)removeIndex:(NSUInteger)value { [_items removeObject:@(value)]; }
- (void)addIndexesInRange:(NSRange)range {
    for (NSUInteger i = 0; i < range.length; i++) [self addIndex:range.location + i];
}
- (void)removeAllIndexes { [_items removeAllObjects]; }
@end

@interface NSBackgroundActivityScheduler : NSObject {
    NSString *_identifier;
    NSQualityOfService _qos;
    BOOL _repeats;
    NSTimeInterval _interval;
    NSTimeInterval _tolerance;
}
- (instancetype)initWithIdentifier:(NSString *)identifier;
@property (readonly, copy) NSString *identifier;
@property NSQualityOfService qualityOfService;
@property BOOL repeats;
@property NSTimeInterval interval;
@property NSTimeInterval tolerance;
@property (readonly) BOOL shouldDefer;
- (void)scheduleWithBlock:(void (^)(void (^completionHandler)(NSInteger result)))block;
- (void)invalidate;
@end

@implementation NSBackgroundActivityScheduler
- (instancetype)initWithIdentifier:(NSString *)identifier {
    self = [super init];
    if (self) _identifier = [identifier copy];
    return self;
}
- (NSString *)identifier { return _identifier; }
- (NSQualityOfService)qualityOfService { return _qos; }
- (void)setQualityOfService:(NSQualityOfService)q { _qos = q; }
- (BOOL)repeats { return _repeats; }
- (void)setRepeats:(BOOL)r { _repeats = r; }
- (NSTimeInterval)interval { return _interval; }
- (void)setInterval:(NSTimeInterval)i { _interval = i; }
- (NSTimeInterval)tolerance { return _tolerance; }
- (void)setTolerance:(NSTimeInterval)t { _tolerance = t; }
- (BOOL)shouldDefer { return NO; }
- (void)scheduleWithBlock:(void (^)(void (^completionHandler)(NSInteger result)))block {}
- (void)invalidate {}
@end

@interface NSUserNotification : NSObject
@property (copy) NSString *title;
@property (copy) NSString *subtitle;
@property (copy) NSString *informativeText;
@property (copy) NSString *identifier;
@property (copy) NSDictionary *userInfo;
@property (copy) NSString *soundName;
@end
@implementation NSUserNotification
@end

@interface NSUserNotificationCenter : NSObject
+ (NSUserNotificationCenter *)defaultUserNotificationCenter;
@property (assign) id delegate;
@property (readonly, copy) NSArray<NSUserNotification *> *deliveredNotifications;
- (void)deliverNotification:(NSUserNotification *)notification;
- (void)removeDeliveredNotification:(NSUserNotification *)notification;
- (void)removeAllDeliveredNotifications;
@end
@implementation NSUserNotificationCenter
+ (NSUserNotificationCenter *)defaultUserNotificationCenter {
    static NSUserNotificationCenter *shared;
    if (!shared) shared = [self new];
    return shared;
}
- (NSArray<NSUserNotification *> *)deliveredNotifications { return @[]; }
- (void)deliverNotification:(NSUserNotification *)notification {}
- (void)removeDeliveredNotification:(NSUserNotification *)notification {}
- (void)removeAllDeliveredNotifications {}
@end

@interface NSURLConnection : NSObject
+ (NSData *)sendSynchronousRequest:(NSURLRequest *)request returningResponse:(NSURLResponse **)response error:(NSError **)error;
- (instancetype)initWithRequest:(NSURLRequest *)request delegate:(id)delegate;
- (instancetype)initWithRequest:(NSURLRequest *)request delegate:(id)delegate startImmediately:(BOOL)startImmediately;
- (void)start;
- (void)cancel;
@end
@implementation NSURLConnection
+ (NSData *)sendSynchronousRequest:(NSURLRequest *)request returningResponse:(NSURLResponse **)response error:(NSError **)error {
    __block NSData *outData = nil;
    __block NSURLResponse *outResp = nil;
    __block NSError *outErr = nil;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    [[[NSURLSession sharedSession] dataTaskWithRequest:request completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
        outData = d;
        outResp = r;
        outErr = e;
        dispatch_semaphore_signal(sem);
    }] resume];
    dispatch_semaphore_wait(sem, DISPATCH_TIME_FOREVER);
    if (response) *response = outResp;
    if (error) *error = outErr;
    return outData;
}
- (instancetype)initWithRequest:(NSURLRequest *)request delegate:(id)delegate {
    return [self initWithRequest:request delegate:delegate startImmediately:YES];
}
- (instancetype)initWithRequest:(NSURLRequest *)request delegate:(id)delegate startImmediately:(BOOL)startImmediately {
    return [super init];
}
- (void)start {}
- (void)cancel {}
@end

@interface NSMeasurement : NSObject <NSCopying>
@property (readonly) double doubleValue;
@property (readonly, copy) id unit;
- (instancetype)initWithDoubleValue:(double)doubleValue unit:(id)unit;
@end
@implementation NSMeasurement
- (instancetype)initWithDoubleValue:(double)doubleValue unit:(id)unit {
    if ((self = [super init])) { _doubleValue = doubleValue; _unit = unit; }
    return self;
}
- (id)copyWithZone:(NSZone *)zone { return self; }
@end

@implementation NSMeasurementFormatter {
    NSMeasurementFormatterUnitOptions _unitOptions;
    NSFormattingUnitStyle _unitStyle;
    NSLocale *_locale;
    NSNumberFormatter *_numberFormatter;
}
- (instancetype)init {
    if ((self = [super init])) {
        _unitStyle = NSFormattingUnitStyleMedium;
        _locale = [NSLocale currentLocale];
        _numberFormatter = [NSNumberFormatter new];
        _numberFormatter.numberStyle = NSNumberFormatterDecimalStyle;
    }
    return self;
}
- (NSMeasurementFormatterUnitOptions)unitOptions { return _unitOptions; }
- (void)setUnitOptions:(NSMeasurementFormatterUnitOptions)o { _unitOptions = o; }
- (NSFormattingUnitStyle)unitStyle { return _unitStyle; }
- (void)setUnitStyle:(NSFormattingUnitStyle)s { _unitStyle = s; }
- (NSLocale *)locale { return _locale ?: [NSLocale currentLocale]; }
- (void)setLocale:(NSLocale *)l { _locale = l ? [l copy] : [NSLocale currentLocale]; }
- (NSNumberFormatter *)numberFormatter { return _numberFormatter ?: [NSNumberFormatter new]; }
- (void)setNumberFormatter:(NSNumberFormatter *)nf { _numberFormatter = nf ?: [NSNumberFormatter new]; }
- (NSString *)stringFromUnit:(id)unit {
    if ([unit respondsToSelector:@selector(symbol)]) {
        NSString *sym = [unit performSelector:@selector(symbol)];
        if ([sym isKindOfClass:[NSString class]]) return sym;
    }
    return @"";
}
- (NSString *)stringFromMeasurement:(id)measurement {
    double val = [measurement respondsToSelector:@selector(doubleValue)]
        ? ((double (*)(id, SEL))objc_msgSend)(measurement, @selector(doubleValue)) : 0.0;
    id unit = [measurement respondsToSelector:@selector(unit)] ? [measurement performSelector:@selector(unit)] : nil;
    NSString *num = [self.numberFormatter stringFromNumber:@(val)] ?: [NSString stringWithFormat:@"%g", val];
    NSString *sym = [self stringFromUnit:unit];
    if (_unitOptions & NSMeasurementFormatterUnitOptionsTemperatureWithoutUnit) {
        if ([sym isEqualToString:@"°C"] || [sym isEqualToString:@"°F"]) sym = @"°";
    }
    return sym.length ? [NSString stringWithFormat:@"%@%@", num, sym] : num;
}
- (NSString *)stringForObjectValue:(id)obj {
    return [self stringFromMeasurement:obj];
}
@end

@interface NSCalendar : NSObject <NSCopying>
@property (class, readonly, copy) NSCalendar *currentCalendar;
@property (class, readonly, strong) NSCalendar *autoupdatingCurrentCalendar;
@property (readonly, copy) NSString *calendarIdentifier;
@property (copy) NSLocale *locale;
@property (copy) NSTimeZone *timeZone;
@property NSUInteger firstWeekday;
@property NSUInteger minimumDaysInFirstWeek;
+ (NSCalendar *)calendarWithIdentifier:(NSString *)ident;
- (instancetype)initWithCalendarIdentifier:(NSString *)ident;
@end
@implementation NSCalendar {
    NSString *_identifier;
    NSLocale *_locale;
    NSTimeZone *_timeZone;
    NSUInteger _firstWeekday, _minimumDaysInFirstWeek;
}
+ (NSCalendar *)currentCalendar {
    static NSCalendar *c;
    if (!c) c = [[self alloc] initWithCalendarIdentifier:@"gregorian"];
    return c;
}
+ (NSCalendar *)autoupdatingCurrentCalendar { return [self currentCalendar]; }
+ (NSCalendar *)calendarWithIdentifier:(NSString *)ident { return [[self alloc] initWithCalendarIdentifier:ident]; }
- (instancetype)initWithCalendarIdentifier:(NSString *)ident {
    if ((self = [super init])) {
        _identifier = [ident copy] ?: @"gregorian";
        _locale = [NSLocale currentLocale];
        _timeZone = [NSTimeZone defaultTimeZone];
        _firstWeekday = 1;
        _minimumDaysInFirstWeek = 1;
    }
    return self;
}
- (instancetype)init { return [self initWithCalendarIdentifier:@"gregorian"]; }
- (NSString *)calendarIdentifier { return _identifier; }
- (NSLocale *)locale { return _locale; }
- (void)setLocale:(NSLocale *)l { _locale = [l copy]; }
- (NSTimeZone *)timeZone { return _timeZone; }
- (void)setTimeZone:(NSTimeZone *)tz { _timeZone = [tz copy]; }
- (NSUInteger)firstWeekday { return _firstWeekday; }
- (void)setFirstWeekday:(NSUInteger)d { _firstWeekday = d; }
- (NSUInteger)minimumDaysInFirstWeek { return _minimumDaysInFirstWeek; }
- (void)setMinimumDaysInFirstWeek:(NSUInteger)d { _minimumDaysInFirstWeek = d; }
- (id)copyWithZone:(NSZone *)zone {
    NSCalendar *c = [[NSCalendar alloc] initWithCalendarIdentifier:_identifier];
    c->_locale = [_locale copy];
    c->_timeZone = [_timeZone copy];
    c->_firstWeekday = _firstWeekday;
    c->_minimumDaysInFirstWeek = _minimumDaysInFirstWeek;
    return c;
}
@end

@interface NSSortDescriptor : NSObject <NSCopying>
@property (readonly, copy) NSString *key;
@property (readonly) BOOL ascending;
@property (readonly) SEL selector;
@property (readonly) NSComparator comparator;
@property (readonly, strong) id reversedSortDescriptor;
+ (instancetype)sortDescriptorWithKey:(NSString *)key ascending:(BOOL)ascending;
+ (instancetype)sortDescriptorWithKey:(NSString *)key ascending:(BOOL)ascending selector:(SEL)selector;
+ (instancetype)sortDescriptorWithKey:(NSString *)key ascending:(BOOL)ascending comparator:(NSComparator)cmptr;
- (instancetype)initWithKey:(NSString *)key ascending:(BOOL)ascending;
- (instancetype)initWithKey:(NSString *)key ascending:(BOOL)ascending selector:(SEL)selector;
- (instancetype)initWithKey:(NSString *)key ascending:(BOOL)ascending comparator:(NSComparator)cmptr;
- (NSComparisonResult)compareObject:(id)object1 toObject:(id)object2;
- (void)allowEvaluation;
@end

@implementation NSSortDescriptor {
    NSString *_key;
    BOOL _ascending;
    SEL _selector;
    NSComparator _comparator;
}
+ (BOOL)supportsSecureCoding { return YES; }
+ (instancetype)sortDescriptorWithKey:(NSString *)key ascending:(BOOL)ascending {
    return [[self alloc] initWithKey:key ascending:ascending selector:@selector(compare:)];
}
+ (instancetype)sortDescriptorWithKey:(NSString *)key ascending:(BOOL)ascending selector:(SEL)selector {
    return [[self alloc] initWithKey:key ascending:ascending selector:selector];
}
+ (instancetype)sortDescriptorWithKey:(NSString *)key ascending:(BOOL)ascending comparator:(NSComparator)cmptr {
    return [[self alloc] initWithKey:key ascending:ascending comparator:cmptr];
}
- (instancetype)initWithKey:(NSString *)key ascending:(BOOL)ascending {
    return [self initWithKey:key ascending:ascending selector:@selector(compare:)];
}
- (instancetype)initWithKey:(NSString *)key ascending:(BOOL)ascending selector:(SEL)selector {
    if ((self = [super init])) {
        _key = [key copy];
        _ascending = ascending;
        _selector = selector ?: @selector(compare:);
    }
    return self;
}
- (instancetype)initWithKey:(NSString *)key ascending:(BOOL)ascending comparator:(NSComparator)cmptr {
    if ((self = [super init])) {
        _key = [key copy];
        _ascending = ascending;
        _comparator = [cmptr copy];
    }
    return self;
}
- (NSString *)key { return _key; }
- (BOOL)ascending { return _ascending; }
- (SEL)selector { return _selector; }
- (NSComparator)comparator { return _comparator; }
- (void)allowEvaluation {}
- (id)reversedSortDescriptor {
    if (_comparator) return [[NSSortDescriptor alloc] initWithKey:_key ascending:!_ascending comparator:_comparator];
    return [[NSSortDescriptor alloc] initWithKey:_key ascending:!_ascending selector:_selector];
}
- (NSComparisonResult)compareObject:(id)object1 toObject:(id)object2 {
    id v1 = _key.length ? [object1 valueForKeyPath:_key] : object1;
    id v2 = _key.length ? [object2 valueForKeyPath:_key] : object2;
    NSComparisonResult r = NSOrderedSame;
    if (v1 == v2) {
        r = NSOrderedSame;
    } else if (!v1 || v1 == [NSNull null]) {
        r = NSOrderedAscending;
    } else if (!v2 || v2 == [NSNull null]) {
        r = NSOrderedDescending;
    } else if (_comparator) {
        r = _comparator(v1, v2);
    } else {
        SEL s = _selector ?: @selector(compare:);
        if ([v1 respondsToSelector:s])
            r = ((NSComparisonResult (*)(id, SEL, id))objc_msgSend)(v1, s, v2);
    }
    if (!_ascending) r = (NSComparisonResult)(-r);
    return r;
}
- (id)copyWithZone:(NSZone *)zone {
    if (_comparator) return [[NSSortDescriptor alloc] initWithKey:_key ascending:_ascending comparator:_comparator];
    return [[NSSortDescriptor alloc] initWithKey:_key ascending:_ascending selector:_selector];
}
@end

@implementation NSSet (BittenSortDescriptors)
- (NSArray *)sortedArrayUsingDescriptors:(NSArray *)sortDescriptors {
    return [[self allObjects] sortedArrayUsingComparator:^NSComparisonResult(id a, id b) {
        for (NSSortDescriptor *sd in sortDescriptors) {
            NSComparisonResult r = [sd compareObject:a toObject:b];
            if (r != NSOrderedSame) return r;
        }
        return NSOrderedSame;
    }];
}
@end
