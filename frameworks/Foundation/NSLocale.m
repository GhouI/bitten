/* NSLocale, as its identifier. */
#import "FoundationInternal.h"

extern CFStringRef CFLocaleCreateCanonicalLanguageIdentifierFromString(CFAllocatorRef allocator, CFStringRef string);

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
NSString *const NSLocaleExemplarCharacterSet = @"kCFLocaleExemplarCharacterSetKey";
NSString *const NSLocaleQuotationBeginDelimiterKey = @"kCFLocaleQuotationBeginDelimiterKey";
NSString *const NSLocaleQuotationEndDelimiterKey = @"kCFLocaleQuotationEndDelimiterKey";
NSString *const NSLocaleAlternateQuotationBeginDelimiterKey = @"kCFLocaleAlternateQuotationBeginDelimiterKey";
NSString *const NSLocaleAlternateQuotationEndDelimiterKey = @"kCFLocaleAlternateQuotationEndDelimiterKey";
static NSString *const CalendarKeyword = @"calendar"; /* kCFLocaleCalendarIdentifier */

NSNotificationName const NSCurrentLocaleDidChangeNotification = @"kCFLocaleCurrentLocaleDidChangeNotification";
const CFStringRef kCFLocaleCurrentLocaleDidChangeNotification = (CFStringRef)@"kCFLocaleCurrentLocaleDidChangeNotification";
CFStringRef CFLocaleCopyDisplayNameForPropertyValue(CFLocaleRef locale, CFStringRef key, CFStringRef value) {
    NSLocale *l = [NSLocale localeWithLocaleIdentifier:(__bridge NSString *)CFLocaleGetIdentifier(locale)];
    return (__bridge_retained CFStringRef)[l displayNameForKey:(__bridge NSString *)key value:(__bridge NSString *)value];
}

/* what an identifier says and implies, from Foundation's tables (Swift) */
char *_bn_locale_value(const char *identifier, char kind);
static NSString *value_of(NSString *identifier, char kind) {
    char *c = _bn_locale_value(identifier.UTF8String ?: "", kind);
    if (!c) return nil;
    NSString *s = [NSString stringWithUTF8String:c];
    free(c);
    return s;
}

/* An identifier taken apart, and put together: the CoreFoundation functions
 * and NSLocale's methods are the same. */
static NSDictionary<NSString *, NSString *> *components_of(NSString *identifier) {
    NSMutableDictionary<NSString *, NSString *> *d = [NSMutableDictionary dictionary];
    for (NSString *pair in [value_of(identifier, 'k') componentsSeparatedByString:@";"]) {
        NSRange equals = [pair rangeOfString:@"="];
        if (equals.length && !d[[pair substringToIndex:equals.location]])
            d[[pair substringToIndex:equals.location]] = [pair substringFromIndex:NSMaxRange(equals)];
    }
    d[NSLocaleLanguageCode] = value_of(identifier, 'l');
    d[NSLocaleScriptCode] = value_of(identifier, 's');
    d[NSLocaleCountryCode] = value_of(identifier, 'r');
    d[NSLocaleVariantCode] = value_of(identifier, 'v');
    return d;
}
static NSString *identifier_of(NSDictionary<NSString *, NSString *> *components) {
    NSString *script = components[NSLocaleScriptCode], *country = components[NSLocaleCountryCode], *variant = components[NSLocaleVariantCode];
    NSMutableString *s = [components[NSLocaleLanguageCode] mutableCopy] ?: [NSMutableString string];
    if (script.length) [s appendFormat:@"_%@", script];
    if (country.length) [s appendFormat:@"_%@", country];
    if (variant.length) [s appendFormat:country.length ? @"_%@" : @"__%@", variant];
    NSMutableDictionary<NSString *, NSString *> *keywords = [NSMutableDictionary dictionary];
    for (NSString *key in components) {
        id value = components[key];
        if ([key isEqual:NSLocaleCalendar]) {
            if ([value isKindOfClass:[NSCalendar class]]) value = [value calendarIdentifier];
            keywords[CalendarKeyword] = value;
        } else if (![key hasPrefix:@"kCFLocale"]) keywords[key] = value;
    }
    NSString *mark = @"@";
    for (NSString *key in [keywords.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        [s appendFormat:@"%@%@=%@", mark, key, keywords[key]];
        mark = @";";
    }
    return s;
}
/* "English" and "iw-IL" are "en" and "he_IL". */
static NSString *canonical(NSString *string) {
    NSString *named = value_of(string, 'n');
    if (named) return named;
    NSMutableDictionary<NSString *, NSString *> *d = [components_of(string) mutableCopy];
    NSString *renamed = @{@"iw" : @"he", @"in" : @"id", @"ji" : @"yi", @"jw" : @"jv", @"no" : @"nb", @"tl" : @"fil"}[d[NSLocaleLanguageCode] ?: @""];
    if (renamed) d[NSLocaleLanguageCode] = renamed;
    return identifier_of(d);
}
CFDictionaryRef CFLocaleCreateComponentsFromLocaleIdentifier(CFAllocatorRef allocator, CFStringRef identifier) {
    return identifier ? (__bridge_retained CFDictionaryRef)[components_of((__bridge NSString *)identifier) copy] : NULL;
}
CFStringRef CFLocaleCreateLocaleIdentifierFromComponents(CFAllocatorRef allocator, CFDictionaryRef components) {
    return components ? (__bridge_retained CFStringRef)[identifier_of((__bridge NSDictionary *)components) copy] : NULL;
}
CFStringRef CFLocaleCreateCanonicalLocaleIdentifierFromString(CFAllocatorRef allocator, CFStringRef string) {
    return string ? (__bridge_retained CFStringRef)[canonical((__bridge NSString *)string) copy] : NULL;
}
/* src/frameworks/corefoundation/locale_windows.c */
extern CFStringRef CFLocaleCreateLocaleIdentifierFromWindowsLocaleCode(CFAllocatorRef allocator, uint32_t code);
extern uint32_t CFLocaleGetWindowsLocaleCodeFromLocaleIdentifier(CFStringRef identifier);

@implementation NSLocale (Foundation)
+ (NSDictionary<NSString *, NSString *> *)componentsFromLocaleIdentifier:(NSString *)string { return [components_of(string) copy]; }
+ (NSString *)localeIdentifierFromComponents:(NSDictionary<NSString *, NSString *> *)components { return [identifier_of(components) copy]; }
+ (NSString *)canonicalLocaleIdentifierFromString:(NSString *)string { return [canonical(string) copy]; }
+ (NSString *)localeIdentifierFromWindowsLocaleCode:(uint32_t)code {
    return (__bridge_transfer NSString *)CFLocaleCreateLocaleIdentifierFromWindowsLocaleCode(NULL, code);
}
+ (uint32_t)windowsLocaleCodeFromLocaleIdentifier:(NSString *)identifier {
    return CFLocaleGetWindowsLocaleCodeFromLocaleIdentifier((__bridge CFStringRef)identifier);
}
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
- (NSString *)languageCode { return value_of(self.localeIdentifier, 'l') ?: @""; }
- (NSString *)scriptCode { return value_of(self.localeIdentifier, 's'); }
- (NSString *)countryCode { return value_of(self.localeIdentifier, 'r'); }
- (NSString *)variantCode { return value_of(self.localeIdentifier, 'v'); }
- (NSString *)regionCode { return value_of(self.localeIdentifier, 'g'); }
- (NSString *)languageIdentifier {
    NSMutableArray<NSString *> *tags = [NSMutableArray arrayWithObject:self.languageCode];
    if (self.scriptCode) [tags addObject:self.scriptCode];
    if (self.countryCode) [tags addObject:self.countryCode];
    return [tags componentsJoinedByString:@"-"];
}
- (NSString *)calendarIdentifier { return value_of(self.localeIdentifier, 'c'); }
- (NSString *)collationIdentifier { return value_of(self.localeIdentifier, 'o'); }
- (NSString *)collatorIdentifier { return self.localeIdentifier; }
- (BOOL)usesMetricSystem { return [value_of(self.localeIdentifier, 'm') isEqual:@"Metric"]; }
- (NSString *)decimalSeparator { return [self objectForKey:NSLocaleDecimalSeparator]; }
- (NSString *)groupingSeparator { return [self objectForKey:NSLocaleGroupingSeparator]; }
- (NSString *)currencyCode { return [self objectForKey:NSLocaleCurrencyCode]; }
- (NSString *)currencySymbol { return [self objectForKey:NSLocaleCurrencySymbol]; }
- (NSString *)quotationBeginDelimiter { return value_of(self.localeIdentifier, 'Q'); }
- (NSString *)quotationEndDelimiter { return value_of(self.localeIdentifier, 'q'); }
- (NSString *)alternateQuotationBeginDelimiter { return value_of(self.localeIdentifier, 'A'); }
- (NSString *)alternateQuotationEndDelimiter { return value_of(self.localeIdentifier, 'a'); }
- (NSCharacterSet *)exemplarCharacterSet {
    NSMutableCharacterSet *set = [NSMutableCharacterSet new];
    for (NSString *range in [value_of(self.localeIdentifier, 'x') componentsSeparatedByString:@" "]) {
        char *end;
        unsigned long first = strtoul(range.UTF8String, &end, 16), last = *end == '-' ? strtoul(end + 1, NULL, 16) : first;
        [set addCharactersInRange:NSMakeRange(first, last - first + 1)];
    }
    return [set copy];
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
    if ([key isEqual:NSLocaleVariantCode]) return self.variantCode;
    if ([key isEqual:NSLocaleExemplarCharacterSet]) return self.exemplarCharacterSet;
    if ([key isEqual:NSLocaleCalendar]) return [NSCalendar calendarWithIdentifier:self.calendarIdentifier];
    if ([key isEqual:CalendarKeyword]) return self.calendarIdentifier;
    if ([key isEqual:NSLocaleCollationIdentifier]) return self.collationIdentifier;
    if ([key isEqual:NSLocaleCollatorIdentifier]) return self.collatorIdentifier;
    if ([key isEqual:NSLocaleUsesMetricSystem]) return @(self.usesMetricSystem);
    if ([key isEqual:NSLocaleMeasurementSystem]) return value_of(self.localeIdentifier, 'm');
    if ([key isEqual:NSLocaleQuotationBeginDelimiterKey]) return self.quotationBeginDelimiter;
    if ([key isEqual:NSLocaleQuotationEndDelimiterKey]) return self.quotationEndDelimiter;
    if ([key isEqual:NSLocaleAlternateQuotationBeginDelimiterKey]) return self.alternateQuotationBeginDelimiter;
    if ([key isEqual:NSLocaleAlternateQuotationEndDelimiterKey]) return self.alternateQuotationEndDelimiter;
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
+ (NSString *)canonicalLanguageIdentifierFromString:(NSString *)string {
    return (__bridge_transfer NSString *)CFLocaleCreateCanonicalLanguageIdentifierFromString(NULL, (__bridge CFStringRef)string);
}
@end
