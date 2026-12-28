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
NSString *const NSLocaleCurrencySymbol = @"kCFLocaleCurrencySymbolKey";
NSString *const NSLocaleDecimalSeparator = @"kCFLocaleDecimalSeparatorKey";
NSString *const NSLocaleGroupingSeparator = @"kCFLocaleGroupingSeparatorKey";
NSString *const NSLocaleUsesMetricSystem = @"kCFLocaleUsesMetricSystemKey";
NSString *const NSLocaleMeasurementSystem = @"kCFLocaleMeasurementSystemKey";

NSNotificationName const NSCurrentLocaleDidChangeNotification = @"kCFLocaleCurrentLocaleDidChangeNotification";
const CFStringRef kCFLocaleCurrentLocaleDidChangeNotification = (CFStringRef)@"kCFLocaleCurrentLocaleDidChangeNotification";
CFStringRef CFLocaleCopyDisplayNameForPropertyValue(CFLocaleRef locale, CFStringRef key, CFStringRef value) {
    NSLocale *l = [NSLocale localeWithLocaleIdentifier:(__bridge NSString *)CFLocaleGetIdentifier(locale)];
    return (__bridge_retained CFStringRef)[l displayNameForKey:(__bridge NSString *)key value:(__bridge NSString *)value];
}

@implementation NSLocale (Foundation)
static const char k_locale_ident;
+ (instancetype)localeWithLocaleIdentifier:(NSString *)ident { return [[self alloc] initWithLocaleIdentifier:ident]; }
- (instancetype)initWithLocaleIdentifier:(NSString *)ident {
    self = [super init];
    objc_setAssociatedObject(self, &k_locale_ident, [ident copy] ?: @"en_US", OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return self;
}
/* A locale CoreFoundation made (CFLocaleCreate) carries its identifier itself. */
- (NSString *)localeIdentifier {
    return objc_getAssociatedObject(self, &k_locale_ident)
        ?: (__bridge NSString *)CFLocaleGetIdentifier((__bridge CFLocaleRef)self) ?: @"en_US";
}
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
+ (NSArray<NSString *> *)availableLocaleIdentifiers {
    return (__bridge_transfer NSArray<NSString *> *)CFLocaleCopyAvailableLocaleIdentifiers() ?: @[];
}
+ (NSArray<NSString *> *)ISOLanguageCodes {
    return (__bridge_transfer NSArray<NSString *> *)CFLocaleCopyISOLanguageCodes() ?: @[];
}
+ (NSArray<NSString *> *)ISOCountryCodes {
    return (__bridge_transfer NSArray<NSString *> *)CFLocaleCopyISOCountryCodes() ?: @[];
}
+ (NSArray<NSString *> *)ISOCurrencyCodes {
    return (__bridge_transfer NSArray<NSString *> *)CFLocaleCopyISOCurrencyCodes() ?: @[];
}
+ (NSArray<NSString *> *)commonISOCurrencyCodes {
    return (__bridge_transfer NSArray<NSString *> *)CFLocaleCopyCommonISOCurrencyCodes() ?: @[];
}
+ (NSLocaleLanguageDirection)characterDirectionForLanguage:(NSString *)language {
    return (NSLocaleLanguageDirection)CFLocaleGetLanguageCharacterDirection((__bridge CFStringRef)language);
}
+ (NSLocaleLanguageDirection)lineDirectionForLanguage:(NSString *)language {
    return (NSLocaleLanguageDirection)CFLocaleGetLanguageLineDirection((__bridge CFStringRef)language);
}
+ (NSArray<NSString *> *)preferredLanguages {
    return (__bridge_transfer NSArray<NSString *> *)CFLocaleCopyPreferredLanguages() ?: @[ @"en-US" ];
}
/* language[_Script][_REGION] */
- (NSString *)languageCode { return [self.localeIdentifier componentsSeparatedByString:@"_"].firstObject; }
- (NSString *)scriptCode {
    NSArray<NSString *> *parts = [self.localeIdentifier componentsSeparatedByString:@"_"];
    return parts.count > 1 && parts[1].length == 4 ? parts[1] : nil;
}
- (NSString *)countryCode {
    NSArray<NSString *> *parts = [self.localeIdentifier componentsSeparatedByString:@"_"];
    return parts.count > 1 && parts.lastObject.length != 4 ? parts.lastObject : nil;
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
- (id)objectForKey:(id)key {
    if ([key isEqual:NSLocaleIdentifier]) return self.localeIdentifier;
    if ([key isEqual:NSLocaleLanguageCode]) return self.languageCode;
    if ([key isEqual:NSLocaleCountryCode]) return self.countryCode;
    if ([key isEqual:NSLocaleScriptCode]) return self.scriptCode;
    NSString *country = self.countryCode;
    BOOL american = [country isEqualToString:@"US"], british = [country isEqualToString:@"GB"];
    if ([key isEqual:NSLocaleUsesMetricSystem]) return @(!american);
    if ([key isEqual:NSLocaleMeasurementSystem]) return american ? @"U.S." : british ? @"U.K." : @"Metric";
    NSNumberFormatter *f = [NSNumberFormatter new];
    f.locale = self;
    if ([key isEqual:NSLocaleDecimalSeparator]) return f.decimalSeparator;
    if ([key isEqual:NSLocaleGroupingSeparator]) return f.groupingSeparator;
    if ([key isEqual:NSLocaleCurrencyCode]) return f.currencyCode;
    if ([key isEqual:NSLocaleCurrencySymbol]) return f.currencySymbol;
    return nil;
}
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

@interface BNNegateBoolean : NSValueTransformer
@end
@implementation BNNegateBoolean
+ (Class)transformedValueClass { return [NSNumber class]; }
- (id)transformedValue:(id)value { return @(![value boolValue]); }
@end
@interface BNIsNil : NSValueTransformer
@end
@implementation BNIsNil
+ (Class)transformedValueClass { return [NSNumber class]; }
+ (BOOL)allowsReverseTransformation { return NO; }
- (id)transformedValue:(id)value { return @(value == nil); }
@end
@interface BNIsNotNil : BNIsNil
@end
@implementation BNIsNotNil
- (id)transformedValue:(id)value { return @(value != nil); }
@end
@interface BNUnarchiveFromData : NSValueTransformer
@end
@implementation BNUnarchiveFromData
- (id)transformedValue:(id)value {
    return [value isKindOfClass:[NSData class]] ? [NSKeyedUnarchiver unarchiveObjectWithData:value] : nil;
}
- (id)reverseTransformedValue:(id)value { return value ? [NSKeyedArchiver archivedDataWithRootObject:value] : nil; }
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
        Class cls = [name isEqualToString:NSNegateBooleanTransformerName] ? [BNNegateBoolean class]
                    : [name isEqualToString:NSIsNilTransformerName]       ? [BNIsNil class]
                    : [name isEqualToString:NSIsNotNilTransformerName]    ? [BNIsNotNil class]
                    : [name isEqualToString:NSUnarchiveFromDataTransformerName] ||
                              [name isEqualToString:NSKeyedUnarchiveFromDataTransformerName] ||
                              [name isEqualToString:NSSecureUnarchiveFromDataTransformerName]
                        ? [BNUnarchiveFromData class]
                        : NSClassFromString(name);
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
+ (BOOL)allowsReverseTransformation { return YES; }
- (id)transformedValue:(id)value { return value; }
- (id)reverseTransformedValue:(id)value { return [self transformedValue:value]; }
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

@interface NSIndexSet () {
  @protected
    NSMutableArray<NSNumber *> *_items;
}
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
    if (range.length > 0 && range.location > NSUIntegerMax - range.length) {
        [NSException raise:NSRangeException format:@"NSIndexSet range {%lu, %lu} overflows",
                     (unsigned long)range.location, (unsigned long)range.length];
        return nil;
    }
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
- (void)enumerateIndexesWithOptions:(NSUInteger)opts usingBlock:(void (^)(NSUInteger idx, BOOL *stop))block {
    if (!block) return;
    BOOL stop = NO;
    NSArray<NSNumber *> *snap = [_items copy];
    NSUInteger count = snap.count;
    BOOL rev = (opts & 2u) != 0;
    for (NSUInteger k = 0; k < count && !stop; k++) {
        NSUInteger i = rev ? (count - 1 - k) : k;
        block(snap[i].unsignedIntegerValue, &stop);
    }
}
- (id)copyWithZone:(NSZone *)zone { return [[NSIndexSet alloc] initWithIndexSet:self]; }
- (id)mutableCopyWithZone:(NSZone *)zone { return [[NSMutableIndexSet alloc] initWithIndexSet:self]; }
- (BOOL)isEqual:(id)other {
    if (other == self) return YES;
    if (![other isKindOfClass:[NSIndexSet class]]) return NO;
    return [_items isEqualToArray:((NSIndexSet *)other)->_items];
}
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
- (void)addIndexes:(NSIndexSet *)indexSet {
    if (!indexSet) return;
    [indexSet enumerateIndexesUsingBlock:^(NSUInteger idx, BOOL *stop) { (void)stop; [self addIndex:idx]; }];
}
- (void)removeIndexes:(NSIndexSet *)indexSet {
    if (!indexSet) return;
    [indexSet enumerateIndexesUsingBlock:^(NSUInteger idx, BOOL *stop) { (void)stop; [self removeIndex:idx]; }];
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
@property (copy) id contentImage;
@property BOOL hasActionButton;
@property (copy) NSString *actionButtonTitle, *otherButtonTitle;
@property (copy) NSDate *deliveryDate;
@end
NSString *const NSUserNotificationDefaultSoundName = @"DefaultSoundName";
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

static const NSInteger BNDateComponentUndefined = NSIntegerMax;

static void bn_civil_from_days(int64_t z, NSInteger *y, NSInteger *m, NSInteger *d, NSInteger *wday) {
    /* 1970-01-01 was Thursday (5 in Sunday=1..Saturday=7). */
    int64_t wd = (z + 4) % 7;
    if (wd < 0) wd += 7;
    if (wday) *wday = (NSInteger)(wd + 1);
    z += 719468;
    int64_t era = (z >= 0 ? z : z - 146096) / 146097;
    uint64_t doe = (uint64_t)(z - era * 146097);
    uint64_t yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    int64_t yr = (int64_t)yoe + era * 400;
    uint64_t doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    uint64_t mp = (5 * doy + 2) / 153;
    uint64_t day = doy - (153 * mp + 2) / 5 + 1;
    uint64_t mon = mp < 10 ? mp + 3 : mp - 9;
    yr += (mon <= 2);
    if (y) *y = (NSInteger)yr;
    if (m) *m = (NSInteger)mon;
    if (d) *d = (NSInteger)day;
}

static int64_t bn_days_from_civil(int64_t y, int64_t m, int64_t d) {
    y -= (m <= 2);
    int64_t era = (y >= 0 ? y : y - 399) / 400;
    uint64_t yoe = (uint64_t)(y - era * 400);
    uint64_t doy = (153 * (uint64_t)(m + (m > 2 ? -3 : 9)) + 2) / 5 + (uint64_t)d - 1;
    uint64_t doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    return era * 146097 + (int64_t)doe - 719468;
}

static NSInteger bn_weekday_from_days(int64_t z) {
    /* 1970-01-01 was Thursday (5 in Sunday=1..Saturday=7). */
    int64_t wd = (z + 4) % 7;
    if (wd < 0) wd += 7;
    return (NSInteger)(wd + 1);
}

static BOOL bn_is_week_unit(NSCalendarUnit u) {
    return u == NSCalendarUnitWeekOfMonth || u == NSCalendarUnitWeekOfYear || u == (1UL << 8);
}

static NSUInteger bn_ordinality_in_days(NSCalendarUnit smaller, NSUInteger day1,
                                        NSInteger hr, NSInteger mn, NSInteger sc, NSInteger ns) {
    NSUInteger d0 = day1 - 1;
    switch (smaller) {
    case NSCalendarUnitDay: return day1;
    case NSCalendarUnitHour: return d0 * 24 + (NSUInteger)hr + 1;
    case NSCalendarUnitMinute: return (d0 * 24 + (NSUInteger)hr) * 60 + (NSUInteger)mn + 1;
    case NSCalendarUnitSecond: return ((d0 * 24 + (NSUInteger)hr) * 60 + (NSUInteger)mn) * 60 + (NSUInteger)sc + 1;
    case NSCalendarUnitNanosecond: {
        uint64_t secs = ((uint64_t)d0 * 24 + (uint64_t)hr) * 3600 + (uint64_t)mn * 60 + (uint64_t)sc;
        if (secs > (UINT64_MAX - 1 - (uint64_t)ns) / 1000000000ULL) return NSNotFound;
        return (NSUInteger)(secs * 1000000000ULL + (uint64_t)ns + 1);
    }
    default: return NSNotFound;
    }
}

@implementation NSDateComponents
- (instancetype)init {
    if ((self = [super init])) {
        _era = _year = _month = _day = _hour = _minute = _second = _nanosecond = BNDateComponentUndefined;
        _weekday = _weekdayOrdinal = _quarter = _weekOfMonth = _weekOfYear = _yearForWeekOfYear = BNDateComponentUndefined;
    }
    return self;
}
- (NSInteger)valueForComponent:(NSCalendarUnit)u {
    switch (u) {
    case NSCalendarUnitEra: return _era;
    case NSCalendarUnitYear: return _year;
    case NSCalendarUnitMonth: return _month;
    case NSCalendarUnitDay: return _day;
    case NSCalendarUnitHour: return _hour;
    case NSCalendarUnitMinute: return _minute;
    case NSCalendarUnitSecond: return _second;
    case NSCalendarUnitWeekday: return _weekday;
    case NSCalendarUnitWeekdayOrdinal: return _weekdayOrdinal;
    case NSCalendarUnitQuarter: return _quarter;
    case NSCalendarUnitWeekOfMonth: return _weekOfMonth;
    case NSCalendarUnitWeekOfYear: return _weekOfYear;
    case NSCalendarUnitYearForWeekOfYear: return _yearForWeekOfYear;
    case NSCalendarUnitNanosecond: return _nanosecond;
    default: return BNDateComponentUndefined;
    }
}
- (void)setValue:(NSInteger)v forComponent:(NSCalendarUnit)u {
    switch (u) {
    case NSCalendarUnitEra: _era = v; break;
    case NSCalendarUnitYear: _year = v; break;
    case NSCalendarUnitMonth: _month = v; break;
    case NSCalendarUnitDay: _day = v; break;
    case NSCalendarUnitHour: _hour = v; break;
    case NSCalendarUnitMinute: _minute = v; break;
    case NSCalendarUnitSecond: _second = v; break;
    case NSCalendarUnitWeekday: _weekday = v; break;
    case NSCalendarUnitWeekdayOrdinal: _weekdayOrdinal = v; break;
    case NSCalendarUnitQuarter: _quarter = v; break;
    case NSCalendarUnitWeekOfMonth: _weekOfMonth = v; break;
    case NSCalendarUnitWeekOfYear: _weekOfYear = v; break;
    case NSCalendarUnitYearForWeekOfYear: _yearForWeekOfYear = v; break;
    case NSCalendarUnitNanosecond: _nanosecond = v; break;
    default: break;
    }
}
- (id)copyWithZone:(NSZone *)zone {
    NSDateComponents *c = [[NSDateComponents alloc] init];
    c.calendar = _calendar; c.timeZone = _timeZone;
    c.era = _era; c.year = _year; c.month = _month; c.day = _day;
    c.hour = _hour; c.minute = _minute; c.second = _second; c.nanosecond = _nanosecond;
    c.weekday = _weekday; c.weekdayOrdinal = _weekdayOrdinal; c.quarter = _quarter;
    c.weekOfMonth = _weekOfMonth; c.weekOfYear = _weekOfYear; c.yearForWeekOfYear = _yearForWeekOfYear;
    c.leapMonth = _leapMonth;
    return c;
}
- (NSDate *)date {
    NSCalendar *cal = _calendar ?: [NSCalendar currentCalendar];
    return [cal dateFromComponents:self];
}
@end

NSCalendarIdentifier const NSCalendarIdentifierGregorian = @"gregorian";
NSCalendarIdentifier const NSCalendarIdentifierBuddhist = @"buddhist";
NSCalendarIdentifier const NSCalendarIdentifierChinese = @"chinese";
NSCalendarIdentifier const NSCalendarIdentifierCoptic = @"coptic";
NSCalendarIdentifier const NSCalendarIdentifierEthiopicAmeteMihret = @"ethiopic";
NSCalendarIdentifier const NSCalendarIdentifierEthiopicAmeteAlem = @"ethiopic-amete-alem";
NSCalendarIdentifier const NSCalendarIdentifierHebrew = @"hebrew";
NSCalendarIdentifier const NSCalendarIdentifierISO8601 = @"iso8601";
NSCalendarIdentifier const NSCalendarIdentifierIndian = @"indian";
NSCalendarIdentifier const NSCalendarIdentifierIslamic = @"islamic";
NSCalendarIdentifier const NSCalendarIdentifierIslamicCivil = @"islamic-civil";
NSCalendarIdentifier const NSCalendarIdentifierJapanese = @"japanese";
NSCalendarIdentifier const NSCalendarIdentifierPersian = @"persian";
NSCalendarIdentifier const NSCalendarIdentifierRepublicOfChina = @"roc";
NSCalendarIdentifier const NSCalendarIdentifierIslamicTabular = @"islamic-tbla";
NSCalendarIdentifier const NSCalendarIdentifierIslamicUmmAlQura = @"islamic-umalqura";

NSString *const NSGregorianCalendar = @"gregorian";
NSString *const NSBuddhistCalendar = @"buddhist";
NSString *const NSChineseCalendar = @"chinese";
NSString *const NSHebrewCalendar = @"hebrew";
NSString *const NSIslamicCalendar = @"islamic";
NSString *const NSIslamicCivilCalendar = @"islamic-civil";
NSString *const NSJapaneseCalendar = @"japanese";
NSString *const NSRepublicOfChinaCalendar = @"roc";
NSString *const NSPersianCalendar = @"persian";
NSString *const NSIndianCalendar = @"indian";
NSString *const NSISO8601Calendar = @"iso8601";

@implementation NSCalendar {
    NSString *_identifier;
    NSLocale *_locale;
    NSTimeZone *_timeZone;
    NSUInteger _firstWeekday, _minimumDaysInFirstWeek;
}
+ (NSCalendar *)currentCalendar {
    static NSCalendar *c;
    if (!c) c = [[self alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
    return c;
}
+ (NSCalendar *)autoupdatingCurrentCalendar { return [self currentCalendar]; }
+ (NSCalendar *)calendarWithIdentifier:(NSCalendarIdentifier)ident { return [[self alloc] initWithCalendarIdentifier:ident]; }
- (instancetype)initWithCalendarIdentifier:(NSCalendarIdentifier)ident {
    if ((self = [super init])) {
        _identifier = [ident copy] ?: NSCalendarIdentifierGregorian;
        _locale = [NSLocale currentLocale];
        _timeZone = [NSTimeZone defaultTimeZone];
        BOOL iso = [_identifier isEqualToString:NSCalendarIdentifierISO8601];
        _firstWeekday = iso ? 2 : 1;
        _minimumDaysInFirstWeek = iso ? 4 : 1;
    }
    return self;
}
- (instancetype)init { return [self initWithCalendarIdentifier:NSCalendarIdentifierGregorian]; }
- (NSCalendarIdentifier)calendarIdentifier { return _identifier; }
- (NSLocale *)locale { return _locale; }
- (void)setLocale:(NSLocale *)l { _locale = [l copy]; }
- (NSTimeZone *)timeZone { return _timeZone; }
- (void)setTimeZone:(NSTimeZone *)tz { _timeZone = [tz copy]; }
- (NSUInteger)firstWeekday { return _firstWeekday; }
- (void)setFirstWeekday:(NSUInteger)d { _firstWeekday = d; }
- (NSUInteger)minimumDaysInFirstWeek { return _minimumDaysInFirstWeek; }
- (void)setMinimumDaysInFirstWeek:(NSUInteger)d { _minimumDaysInFirstWeek = d; }
- (NSDateComponents *)components:(NSCalendarUnit)unitFlags fromDate:(NSDate *)date {
    NSDateComponents *c = [NSDateComponents new];
    if (!date) return c;
    NSTimeZone *tz = _timeZone ?: [NSTimeZone defaultTimeZone];
    NSInteger off = tz ? [tz secondsFromGMTForDate:date] : 0;
    double unixSec = date.timeIntervalSince1970 + (double)off;
    int64_t whole = (int64_t)floor(unixSec);
    NSInteger nsec = (NSInteger)((unixSec - (double)whole) * 1e9);
    if (nsec < 0) nsec = 0;
    if (nsec >= 1000000000) nsec = 999999999;
    int64_t days = whole >= 0 ? whole / 86400 : (whole - 86399) / 86400;
    int64_t rem = whole - days * 86400;
    NSInteger y = 0, m = 0, d = 0, wd = 0;
    bn_civil_from_days(days, &y, &m, &d, &wd);
    if (unitFlags & NSCalendarUnitEra) c.era = y > 0 ? 1 : 0;
    if (unitFlags & NSCalendarUnitYear) c.year = y;
    if (unitFlags & NSCalendarUnitMonth) c.month = m;
    if (unitFlags & NSCalendarUnitDay) c.day = d;
    if (unitFlags & NSCalendarUnitHour) c.hour = (NSInteger)(rem / 3600);
    if (unitFlags & NSCalendarUnitMinute) c.minute = (NSInteger)((rem % 3600) / 60);
    if (unitFlags & NSCalendarUnitSecond) c.second = (NSInteger)(rem % 60);
    if (unitFlags & NSCalendarUnitWeekday) c.weekday = wd;
    if (unitFlags & NSCalendarUnitWeekdayOrdinal) c.weekdayOrdinal = (d - 1) / 7 + 1;
    if (unitFlags & NSCalendarUnitQuarter) c.quarter = (m - 1) / 3 + 1;
    if (unitFlags & NSCalendarUnitWeekOfMonth) {
        NSInteger fw = (_firstWeekday >= 1 && _firstWeekday <= 7) ? (NSInteger)_firstWeekday : 1;
        NSInteger mon1Off = (bn_weekday_from_days(bn_days_from_civil(y, m, 1)) - fw + 7) % 7;
        c.weekOfMonth = (d - 1 + mon1Off) / 7 + 1;
    }
    if (unitFlags & NSCalendarUnitWeekOfYear) {
        NSInteger fw = (_firstWeekday >= 1 && _firstWeekday <= 7) ? (NSInteger)_firstWeekday : 1;
        int64_t jan1 = bn_days_from_civil(y, 1, 1);
        NSInteger jan1Off = (bn_weekday_from_days(jan1) - fw + 7) % 7;
        c.weekOfYear = (NSInteger)(((days - jan1) + jan1Off) / 7 + 1);
    }
    if (unitFlags & NSCalendarUnitYearForWeekOfYear) c.yearForWeekOfYear = y;
    if (unitFlags & NSCalendarUnitNanosecond) c.nanosecond = nsec;
    if (unitFlags & NSCalendarUnitCalendar) c.calendar = self;
    if (unitFlags & NSCalendarUnitTimeZone) c.timeZone = tz;
    return c;
}
- (NSInteger)component:(NSCalendarUnit)unit fromDate:(NSDate *)date {
    return [[self components:unit fromDate:date] valueForComponent:unit];
}
- (NSUInteger)ordinalityOfUnit:(NSCalendarUnit)smaller inUnit:(NSCalendarUnit)larger forDate:(NSDate *)date {
    if (!date || !smaller || !larger ||
        (smaller & (smaller - 1)) != 0 || (larger & (larger - 1)) != 0 ||
        smaller == larger || (bn_is_week_unit(smaller) && bn_is_week_unit(larger)))
        return NSNotFound;
    NSDateComponents *c = [self components:NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay |
        NSCalendarUnitHour | NSCalendarUnitMinute | NSCalendarUnitSecond |
        NSCalendarUnitWeekday | NSCalendarUnitNanosecond fromDate:date];
    NSInteger y = c.year, m = c.month, d = c.day, wd = c.weekday;
    NSInteger hr = c.hour, mn = c.minute, sc = c.second, ns = c.nanosecond;
    int64_t days = bn_days_from_civil(y, m, d);
    int64_t jan1 = bn_days_from_civil(y, 1, 1);
    NSUInteger dayOfYear = (NSUInteger)(days - jan1 + 1);
    NSInteger quarter = (m - 1) / 3 + 1;
    NSInteger qStartMonth = (quarter - 1) * 3 + 1;
    int64_t qStart = bn_days_from_civil(y, qStartMonth, 1);
    NSUInteger dayOfQuarter = (NSUInteger)(days - qStart + 1);
    int64_t mon1 = bn_days_from_civil(y, m, 1);
    NSInteger fw = (_firstWeekday >= 1 && _firstWeekday <= 7) ? (NSInteger)_firstWeekday : 1;
    NSUInteger jan1Off = (NSUInteger)((bn_weekday_from_days(jan1) - fw + 7) % 7);
    NSUInteger qStartOff = (NSUInteger)((bn_weekday_from_days(qStart) - fw + 7) % 7);
    NSUInteger mon1Off = (NSUInteger)((bn_weekday_from_days(mon1) - fw + 7) % 7);
    NSUInteger weekdayInWeek = (NSUInteger)((wd - fw + 7) % 7 + 1);

    if (larger == NSCalendarUnitEra) {
        NSUInteger yearInEra = y > 0 ? (NSUInteger)y : (NSUInteger)(1 - y);
        if (smaller == NSCalendarUnitYear || smaller == NSCalendarUnitYearForWeekOfYear) return yearInEra;
        if (smaller == NSCalendarUnitQuarter) return (yearInEra - 1) * 4 + (NSUInteger)quarter;
        if (smaller == NSCalendarUnitMonth) return (yearInEra - 1) * 12 + (NSUInteger)m;
        if (y <= 0) return NSNotFound;
        int64_t eraStart = bn_days_from_civil(1, 1, 1);
        NSUInteger dayInEra = (NSUInteger)(days - eraStart + 1);
        if (bn_is_week_unit(smaller)) {
            NSUInteger eraOff = (NSUInteger)((bn_weekday_from_days(eraStart) - fw + 7) % 7);
            return ((dayInEra - 1) + eraOff) / 7 + 1;
        }
        if (smaller == NSCalendarUnitWeekday) return (dayInEra - 1) / 7 + 1;
        return bn_ordinality_in_days(smaller, dayInEra, hr, mn, sc, ns);
    }
    if (larger == NSCalendarUnitYear || larger == NSCalendarUnitYearForWeekOfYear) {
        if (smaller == NSCalendarUnitQuarter) return (NSUInteger)quarter;
        if (smaller == NSCalendarUnitMonth) return (NSUInteger)m;
        if (bn_is_week_unit(smaller)) return ((dayOfYear - 1) + jan1Off) / 7 + 1;
        if (smaller == NSCalendarUnitWeekday) return (dayOfYear - 1) / 7 + 1;
        return bn_ordinality_in_days(smaller, dayOfYear, hr, mn, sc, ns);
    }
    if (larger == NSCalendarUnitQuarter) {
        if (smaller == NSCalendarUnitMonth) return (NSUInteger)((m - 1) % 3 + 1);
        if (bn_is_week_unit(smaller)) return ((dayOfQuarter - 1) + qStartOff) / 7 + 1;
        if (smaller == NSCalendarUnitWeekday) return (dayOfQuarter - 1) / 7 + 1;
        return bn_ordinality_in_days(smaller, dayOfQuarter, hr, mn, sc, ns);
    }
    if (larger == NSCalendarUnitMonth) {
        if (bn_is_week_unit(smaller)) return ((NSUInteger)(d - 1) + mon1Off) / 7 + 1;
        if (smaller == NSCalendarUnitWeekday) return (NSUInteger)((d - 1) / 7 + 1);
        return bn_ordinality_in_days(smaller, (NSUInteger)d, hr, mn, sc, ns);
    }
    if (bn_is_week_unit(larger)) {
        if (smaller == NSCalendarUnitWeekday) return weekdayInWeek;
        return bn_ordinality_in_days(smaller, weekdayInWeek, hr, mn, sc, ns);
    }
    if (larger == NSCalendarUnitDay || larger == NSCalendarUnitWeekday) {
        if (smaller == NSCalendarUnitDay || smaller == NSCalendarUnitWeekday) return NSNotFound;
        return bn_ordinality_in_days(smaller, 1, hr, mn, sc, ns);
    }
    if (larger == NSCalendarUnitHour) {
        if (smaller == NSCalendarUnitMinute) return (NSUInteger)mn + 1;
        if (smaller == NSCalendarUnitSecond) return (NSUInteger)mn * 60 + (NSUInteger)sc + 1;
        if (smaller == NSCalendarUnitNanosecond)
            return ((NSUInteger)mn * 60 + (NSUInteger)sc) * 1000000000ULL + (NSUInteger)ns + 1;
        return NSNotFound;
    }
    if (larger == NSCalendarUnitMinute) {
        if (smaller == NSCalendarUnitSecond) return (NSUInteger)sc + 1;
        if (smaller == NSCalendarUnitNanosecond) return (NSUInteger)sc * 1000000000ULL + (NSUInteger)ns + 1;
        return NSNotFound;
    }
    if (larger == NSCalendarUnitSecond) {
        if (smaller == NSCalendarUnitNanosecond) return (NSUInteger)ns + 1;
        return NSNotFound;
    }
    return NSNotFound;
}
- (NSDate *)dateFromComponents:(NSDateComponents *)comps {
    if (!comps) return nil;
    NSInteger y = comps.year == BNDateComponentUndefined ? 1970 : comps.year;
    NSInteger m = comps.month == BNDateComponentUndefined ? 1 : comps.month;
    NSInteger d = comps.day == BNDateComponentUndefined ? 1 : comps.day;
    NSInteger hr = comps.hour == BNDateComponentUndefined ? 0 : comps.hour;
    NSInteger mn = comps.minute == BNDateComponentUndefined ? 0 : comps.minute;
    NSInteger sc = comps.second == BNDateComponentUndefined ? 0 : comps.second;
    NSInteger ns = comps.nanosecond == BNDateComponentUndefined ? 0 : comps.nanosecond;
    while (m > 12) { m -= 12; y++; }
    while (m < 1) { m += 12; y--; }
    int64_t days = bn_days_from_civil(y, m, d);
    double localSec = (double)days * 86400.0 + (double)hr * 3600.0 + (double)mn * 60.0 + (double)sc + (double)ns * 1e-9;
    NSTimeZone *tz = comps.timeZone ?: _timeZone ?: [NSTimeZone defaultTimeZone];
    NSDate *approx = [NSDate dateWithTimeIntervalSince1970:localSec];
    NSInteger off = tz ? [tz secondsFromGMTForDate:approx] : 0;
    return [NSDate dateWithTimeIntervalSince1970:localSec - (double)off];
}
- (NSDateComponents *)components:(NSCalendarUnit)unitFlags fromDate:(NSDate *)startDate toDate:(NSDate *)endDate options:(NSUInteger)opts {
    (void)opts;
    NSDateComponents *c = [NSDateComponents new];
    if (!startDate || !endDate) return c;
    int64_t diff = (int64_t)(endDate.timeIntervalSince1970 - startDate.timeIntervalSince1970);
    if (unitFlags & NSCalendarUnitDay) { c.day = (NSInteger)(diff / 86400); diff %= 86400; }
    if (unitFlags & NSCalendarUnitHour) { c.hour = (NSInteger)(diff / 3600); diff %= 3600; }
    if (unitFlags & NSCalendarUnitMinute) { c.minute = (NSInteger)(diff / 60); diff %= 60; }
    if (unitFlags & NSCalendarUnitSecond) c.second = (NSInteger)diff;
    return c;
}
- (NSDate *)dateByAddingComponents:(NSDateComponents *)comps toDate:(NSDate *)date options:(NSUInteger)opts {
    (void)opts;
    if (!date || !comps) return date;
    NSDateComponents *base = [self components:(NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay |
        NSCalendarUnitHour | NSCalendarUnitMinute | NSCalendarUnitSecond) fromDate:date];
    if (comps.year != BNDateComponentUndefined) base.year += comps.year;
    if (comps.month != BNDateComponentUndefined) base.month += comps.month;
    if (comps.day != BNDateComponentUndefined) base.day += comps.day;
    if (comps.hour != BNDateComponentUndefined) base.hour += comps.hour;
    if (comps.minute != BNDateComponentUndefined) base.minute += comps.minute;
    if (comps.second != BNDateComponentUndefined) base.second += comps.second;
    return [self dateFromComponents:base];
}
- (NSDate *)startOfDayForDate:(NSDate *)date {
    NSDateComponents *c = [self components:(NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay) fromDate:date];
    return [self dateFromComponents:c];
}
- (BOOL)isDate:(NSDate *)date1 inSameDayAsDate:(NSDate *)date2 {
    if (!date1 || !date2) return NO;
    NSDateComponents *a = [self components:(NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay) fromDate:date1];
    NSDateComponents *b = [self components:(NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay) fromDate:date2];
    return a.year == b.year && a.month == b.month && a.day == b.day;
}
- (BOOL)isDateInToday:(NSDate *)date {
    return [self isDate:date inSameDayAsDate:[NSDate date]];
}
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
