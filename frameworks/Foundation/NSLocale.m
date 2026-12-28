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
+ (NSString *)canonicalLanguageIdentifierFromString:(NSString *)string {
    return (__bridge_transfer NSString *)CFLocaleCreateCanonicalLanguageIdentifierFromString(NULL, (__bridge CFStringRef)string);
}
@end
