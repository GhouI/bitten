#define _GNU_SOURCE
#include <ctype.h>
#include <errno.h>
#include <langinfo.h>
#include <locale.h>
#include <math.h>
#include <pthread.h>
#include <stdbool.h>
#include <string.h>
#include <strings.h>
#include <sys/random.h>
#include <sys/stat.h>
#include <sys/statfs.h>
#include <sys/statvfs.h>
#include <time.h>
#include <unistd.h>

#include "cf.h"
#include "dx_objc.h"
#include "locale_ids.h"
#include "../../../frameworks/Foundation/NSNumberLocales.h"

#define CF_STRING_CONSTANT(name) \
    static const struct cf_string *d_##name; \
    DX_EXPORT("_" #name, &d_##name)

const struct cf_string *d_kCFErrorDomainPOSIX;
DX_EXPORT("_kCFErrorDomainPOSIX", &d_kCFErrorDomainPOSIX);
const struct cf_string *d_kCFErrorDomainOSStatus;
DX_EXPORT("_kCFErrorDomainOSStatus", &d_kCFErrorDomainOSStatus);
CF_STRING_CONSTANT(kCFErrorDomainMach);
CF_STRING_CONSTANT(kCFErrorDomainCocoa);
const struct cf_string *d_kCFErrorLocalizedDescriptionKey;
DX_EXPORT("_kCFErrorLocalizedDescriptionKey", &d_kCFErrorLocalizedDescriptionKey);
CF_STRING_CONSTANT(kCFErrorLocalizedFailureReasonKey);
CF_STRING_CONSTANT(kCFErrorDescriptionKey);
CF_STRING_CONSTANT(kCFLocaleIdentifier);
CF_STRING_CONSTANT(kCFLocaleVariantCode);
CF_STRING_CONSTANT(kCFLocaleCalendarIdentifier);
CF_STRING_CONSTANT(kCFLocaleCollatorIdentifier);
CF_STRING_CONSTANT(kCFJapaneseCalendar);
CF_STRING_CONSTANT(kCFLocaleLanguageCode);
CF_STRING_CONSTANT(kCFLocaleCountryCode);
CF_STRING_CONSTANT(kCFLocaleScriptCode);
CF_STRING_CONSTANT(kCFLocaleDecimalSeparator);
CF_STRING_CONSTANT(kCFLocaleGroupingSeparator);
CF_STRING_CONSTANT(kCFLocaleCurrencySymbol);
CF_STRING_CONSTANT(kCFLocaleCurrencyCode);
CF_STRING_CONSTANT(kCFLocaleMeasurementSystem);
CF_STRING_CONSTANT(kCFLocaleUsesMetricSystem);
CF_STRING_CONSTANT(kCFLocaleQuotationBeginDelimiterKey);
CF_STRING_CONSTANT(kCFLocaleQuotationEndDelimiterKey);
CF_STRING_CONSTANT(kCFLocaleAlternateQuotationBeginDelimiterKey);
CF_STRING_CONSTANT(kCFLocaleAlternateQuotationEndDelimiterKey);
CF_STRING_CONSTANT(kCFURLNameKey);
CF_STRING_CONSTANT(kCFURLLocalizedNameKey);
CF_STRING_CONSTANT(kCFURLIsDirectoryKey);
CF_STRING_CONSTANT(kCFURLIsRegularFileKey);
CF_STRING_CONSTANT(kCFURLIsSymbolicLinkKey);
CF_STRING_CONSTANT(kCFURLIsVolumeKey);
CF_STRING_CONSTANT(kCFURLIsPackageKey);
CF_STRING_CONSTANT(kCFURLIsAliasFileKey);
CF_STRING_CONSTANT(kCFURLIsHiddenKey);
CF_STRING_CONSTANT(kCFURLVolumeLocalizedNameKey);
CF_STRING_CONSTANT(kCFURLVolumeNameKey);
CF_STRING_CONSTANT(kCFURLVolumeIsLocalKey);
CF_STRING_CONSTANT(kCFURLVolumeIsEjectableKey);
CF_STRING_CONSTANT(kCFURLVolumeIsReadOnlyKey);
CF_STRING_CONSTANT(kCFURLVolumeURLKey);
CF_STRING_CONSTANT(kCFURLVolumeTotalCapacityKey);
CF_STRING_CONSTANT(kCFURLVolumeAvailableCapacityKey);
CF_STRING_CONSTANT(kCFURLVolumeSupportsCaseSensitiveNamesKey);
CF_STRING_CONSTANT(kCFURLQuarantinePropertiesKey);

__attribute__((constructor)) static void cf_init_strings(void) {
    d_kCFErrorDomainPOSIX = d___CFStringMakeConstantString("NSPOSIXErrorDomain");
    d_kCFErrorDomainOSStatus = d___CFStringMakeConstantString("NSOSStatusErrorDomain");
    d_kCFErrorDomainMach = d___CFStringMakeConstantString("NSMachErrorDomain");
    d_kCFErrorDomainCocoa = d___CFStringMakeConstantString("NSCocoaErrorDomain");
    d_kCFErrorLocalizedDescriptionKey = d___CFStringMakeConstantString("NSLocalizedDescription");
    d_kCFErrorLocalizedFailureReasonKey = d___CFStringMakeConstantString("NSLocalizedFailureReason");
    d_kCFErrorDescriptionKey = d___CFStringMakeConstantString("NSDescription");
    d_kCFLocaleVariantCode = d___CFStringMakeConstantString("kCFLocaleVariantCodeKey");
    d_kCFLocaleCalendarIdentifier = d___CFStringMakeConstantString("calendar");
    d_kCFLocaleCollatorIdentifier = d___CFStringMakeConstantString("kCFLocaleCollatorIdentifierKey");
    d_kCFJapaneseCalendar = d___CFStringMakeConstantString("japanese");
    d_kCFLocaleIdentifier = d___CFStringMakeConstantString("kCFLocaleIdentifierKey");
    d_kCFLocaleLanguageCode = d___CFStringMakeConstantString("kCFLocaleLanguageCodeKey");
    d_kCFLocaleCountryCode = d___CFStringMakeConstantString("kCFLocaleCountryCodeKey");
    d_kCFLocaleScriptCode = d___CFStringMakeConstantString("kCFLocaleScriptCodeKey");
    d_kCFLocaleDecimalSeparator = d___CFStringMakeConstantString("kCFLocaleDecimalSeparatorKey");
    d_kCFLocaleGroupingSeparator = d___CFStringMakeConstantString("kCFLocaleGroupingSeparatorKey");
    d_kCFLocaleCurrencySymbol = d___CFStringMakeConstantString("kCFLocaleCurrencySymbolKey");
    d_kCFLocaleCurrencyCode = d___CFStringMakeConstantString("currency");
    d_kCFLocaleMeasurementSystem = d___CFStringMakeConstantString("kCFLocaleMeasurementSystemKey");
    d_kCFLocaleUsesMetricSystem = d___CFStringMakeConstantString("kCFLocaleUsesMetricSystemKey");
    d_kCFLocaleQuotationBeginDelimiterKey = d___CFStringMakeConstantString("kCFLocaleQuotationBeginDelimiterKey");
    d_kCFLocaleQuotationEndDelimiterKey = d___CFStringMakeConstantString("kCFLocaleQuotationEndDelimiterKey");
    d_kCFLocaleAlternateQuotationBeginDelimiterKey = d___CFStringMakeConstantString("kCFLocaleAlternateQuotationBeginDelimiterKey");
    d_kCFLocaleAlternateQuotationEndDelimiterKey = d___CFStringMakeConstantString("kCFLocaleAlternateQuotationEndDelimiterKey");
    d_kCFURLNameKey = d___CFStringMakeConstantString("NSURLNameKey");
    d_kCFURLLocalizedNameKey = d___CFStringMakeConstantString("NSURLLocalizedNameKey");
    d_kCFURLIsDirectoryKey = d___CFStringMakeConstantString("NSURLIsDirectoryKey");
    d_kCFURLIsRegularFileKey = d___CFStringMakeConstantString("NSURLIsRegularFileKey");
    d_kCFURLIsSymbolicLinkKey = d___CFStringMakeConstantString("NSURLIsSymbolicLinkKey");
    d_kCFURLIsVolumeKey = d___CFStringMakeConstantString("NSURLIsVolumeKey");
    d_kCFURLIsPackageKey = d___CFStringMakeConstantString("NSURLIsPackageKey");
    d_kCFURLIsAliasFileKey = d___CFStringMakeConstantString("NSURLIsAliasFileKey");
    d_kCFURLIsHiddenKey = d___CFStringMakeConstantString("NSURLIsHiddenKey");
    d_kCFURLVolumeLocalizedNameKey = d___CFStringMakeConstantString("NSURLVolumeLocalizedNameKey");
    d_kCFURLVolumeNameKey = d___CFStringMakeConstantString("NSURLVolumeNameKey");
    d_kCFURLVolumeIsLocalKey = d___CFStringMakeConstantString("NSURLVolumeIsLocalKey");
    d_kCFURLVolumeIsEjectableKey = d___CFStringMakeConstantString("NSURLVolumeIsEjectableKey");
    d_kCFURLVolumeIsReadOnlyKey = d___CFStringMakeConstantString("NSURLVolumeIsReadOnlyKey");
    d_kCFURLVolumeURLKey = d___CFStringMakeConstantString("NSURLVolumeURLKey");
    d_kCFURLVolumeTotalCapacityKey = d___CFStringMakeConstantString("NSURLVolumeTotalCapacityKey");
    d_kCFURLVolumeAvailableCapacityKey = d___CFStringMakeConstantString("NSURLVolumeAvailableCapacityKey");
    d_kCFURLVolumeSupportsCaseSensitiveNamesKey = d___CFStringMakeConstantString("NSURLVolumeSupportsCaseSensitiveNamesKey");
    d_kCFURLQuarantinePropertiesKey = d___CFStringMakeConstantString("NSURLQuarantinePropertiesKey");
}

struct cf_date {
    struct cf_object base;
    double time;
};

static Boolean date_equal(const void *left, const void *right) {
    const struct cf_date *a = left, *b = right;
    return a->time == b->time;
}
static CFHashCode date_hash(const void *object) {
    const struct cf_date *d = object;
    double time = d->time == 0 ? 0 : d->time;
    return cf_hash_bytes(&time, sizeof time);
}
static const struct cf_ops date_ops = {.equal = date_equal, .hash = date_hash};
CF_TYPE_ID(CFDate, CF_DATE);

static struct cf_date *d_CFDateCreate(const void *allocator, double time) {
    struct cf_date *d = cf_alloc(allocator, sizeof *d, CF_DATE, &date_ops);
    if (d) d->time = time;
    return d;
}
DX_FN(CFDateCreate);

static const double d_since_1970 = 978307200.0, d_since_1904 = 3061152000.0;
DX_EXPORT("_kCFAbsoluteTimeIntervalSince1970", &d_since_1970);
DX_EXPORT("_kCFAbsoluteTimeIntervalSince1904", &d_since_1904);

static double d_CFAbsoluteTimeGetCurrent(void) {
    struct timespec now;
    if (clock_gettime(CLOCK_REALTIME, &now)) return 0;
    return (double)now.tv_sec - 978307200.0 + now.tv_nsec / 1e9;
}
DX_FN(CFAbsoluteTimeGetCurrent);

/* Calendar arithmetic. Years and months move by the calendar, and a day past
 * the end of the month they land in stops at its last. The rest is seconds. */
struct cf_gregorian_units { int32_t years, months, days, hours, minutes; double seconds; };
/* A CFTimeZone is an NSTimeZone. */
static double zone_offset(const void *zone, double at) {
    long (*send)(const void *, dx_sel, const void *) = dx_registry_lookup("_objc_msgSend");
    if (!zone || !send) return 0;
    struct cf_date *date = d_CFDateCreate(NULL, at);
    double offset = (double)send(zone, dx_sel_register("secondsFromGMTForDate:"), date);
    d_CFRelease(date);
    return offset;
}
static double d_CFAbsoluteTimeAddGregorianUnits(double at, const void *zone, struct cf_gregorian_units u) {
    double local = at + zone_offset(zone, at), whole = floor(local), fraction = local - whole;
    if (u.years || u.months || u.days) {
        time_t t = (time_t)whole + 978307200;
        struct tm tm;
        gmtime_r(&t, &tm);
        static const int lengths[] = {31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31};
        long month = (tm.tm_year + 1900L + u.years) * 12 + tm.tm_mon + u.months, year = month / 12;
        month %= 12;
        int last = lengths[month] + (month == 1 && year % 4 == 0 && (year % 100 || year % 400 == 0));
        tm.tm_year = (int)(year - 1900);
        tm.tm_mon = (int)month;
        if (tm.tm_mday > last) tm.tm_mday = last;
        tm.tm_mday += u.days;
        local = (double)(timegm(&tm) - 978307200) + fraction;
        /* The offset that holds at the wall-clock time arrived at. */
        double guess = local - zone_offset(zone, at);
        at = local - zone_offset(zone, guess);
    }
    return at + u.hours * 3600.0 + u.minutes * 60.0 + u.seconds;
}
DX_FN(CFAbsoluteTimeAddGregorianUnits);

double d_CFDateGetAbsoluteTime(const struct cf_date *d) { return d ? d->time : 0; }
DX_FN(CFDateGetAbsoluteTime);

static CFIndex d_CFDateCompare(const struct cf_date *a, const struct cf_date *b, void *context) {
    double left = d_CFDateGetAbsoluteTime(a), right = d_CFDateGetAbsoluteTime(b);
    return (left > right) - (left < right);
}
DX_FN(CFDateCompare);
static double d_CFDateGetTimeIntervalSinceDate(const struct cf_date *a, const struct cf_date *b) {
    return a->time - b->time;
}
DX_FN(CFDateGetTimeIntervalSinceDate);

struct cf_error {
    struct cf_object base;
    struct cf_string *domain;
    CFIndex code;
    struct cf_dict *info;
};

static struct cf_string *d_CFErrorCopyDescription(const struct cf_error *error);
static struct cf_string *error_desc(const void *object) { return d_CFErrorCopyDescription(object); }
static void error_destroy(void *object) {
    struct cf_error *e = object;
    d_CFRelease(e->domain);
    d_CFRelease(e->info);
}
static Boolean error_equal(const void *left, const void *right) {
    const struct cf_error *a = left, *b = right;
    return a->code == b->code && d_CFEqual(a->domain, b->domain) && d_CFEqual(a->info, b->info);
}
static CFHashCode error_hash(const void *object) {
    const struct cf_error *e = object;
    return d_CFHash(e->domain) ^ (CFHashCode)e->code;
}
static const struct cf_ops error_ops = {
    .destroy = error_destroy, .equal = error_equal, .hash = error_hash, .describe = error_desc,
};
CF_TYPE_ID(CFError, CF_ERROR);

struct cf_error *d_CFErrorCreate(const void *allocator, const struct cf_string *domain,
                               CFIndex code, const struct cf_dict *info) {
    domain = CF_STR(domain);
    if (d_CFGetTypeID(domain) != CF_STRING || (info && d_CFGetTypeID(info) != CF_DICTIONARY))
        return NULL;
    struct cf_error *e = cf_alloc(allocator, sizeof *e, CF_ERROR, &error_ops);
    if (!e) return NULL;
    e->domain = d_CFStringCreateCopy(allocator, domain);
    e->info = info ? d_CFDictionaryCreateCopy(allocator, info)
                   : d_CFDictionaryCreate(allocator, NULL, NULL, 0, &d_kCFTypeDictionaryKeyCallBacks,
                                          &d_kCFTypeDictionaryValueCallBacks);
    if (!e->domain || !e->info) { d_CFRelease(e); return NULL; }
    e->code = code;
    return e;
}
DX_FN(CFErrorCreate);

static CFIndex d_CFErrorGetCode(const struct cf_error *e) { return e ? e->code : 0; }
DX_FN(CFErrorGetCode);

static const struct cf_string *d_CFErrorGetDomain(const struct cf_error *e) { return e ? e->domain : NULL; }
DX_FN(CFErrorGetDomain);

static const struct cf_dict *d_CFErrorCopyUserInfo(const struct cf_error *e) {
    return e ? d_CFRetain(e->info) : NULL;
}
DX_FN(CFErrorCopyUserInfo);

static struct cf_string *d_CFErrorCopyDescription(const struct cf_error *e) {
    if (!e) return NULL;
    const void *message = d_CFDictionaryGetValue(e->info, d_kCFErrorLocalizedDescriptionKey);
    if (d_CFGetTypeID(message) == CF_STRING) return d_CFStringCreateCopy(NULL, message);
    message = d_CFDictionaryGetValue(e->info, d_kCFErrorLocalizedFailureReasonKey);
    if (d_CFGetTypeID(message) != CF_STRING)
        message = d_CFDictionaryGetValue(e->info, d_kCFErrorDescriptionKey);
    const char *detail = d_CFGetTypeID(message) == CF_STRING ? d_CFStringGetCStringPtr(message, CF_UTF8) : NULL;
    if (!detail && d_CFEqual(e->domain, d_kCFErrorDomainPOSIX) && e->code > 0 && e->code <= INT_MAX)
        detail = strerror(dx_errno_from_darwin(e->code));
    const char *domain = d_CFStringGetCStringPtr(e->domain, CF_UTF8);
    char *text = NULL;
    if (asprintf(&text, "The operation couldn’t be completed. (%s error %ld%s%s)",
                 domain ? domain : "CFError", e->code, detail ? " - " : "", detail ? detail : "") < 0)
        return NULL;
    struct cf_string *description = d_CFStringCreateWithCString(NULL, text, CF_UTF8);
    free(text);
    return description;
}
DX_FN(CFErrorCopyDescription);
static const void *d_CFErrorCopyFailureReason(const struct cf_error *e) {
    const void *reason = e ? d_CFDictionaryGetValue(e->info, d_kCFErrorLocalizedFailureReasonKey) : NULL;
    return reason ? d_CFRetain(reason) : NULL;
}
DX_FN(CFErrorCopyFailureReason);

struct cf_locale {
    struct cf_object base;
    struct cf_string *language, *country, *script, *identifier;
};

static void locale_destroy(void *object) {
    struct cf_locale *locale = object;
    d_CFRelease(locale->language);
    d_CFRelease(locale->country);
    d_CFRelease(locale->script);
    d_CFRelease(locale->identifier);
}
static Boolean locale_equal(const void *left, const void *right) {
    const struct cf_locale *a = left, *b = right;
    return d_CFEqual(a->identifier, b->identifier);
}
static CFHashCode locale_hash(const void *object) {
    const struct cf_locale *locale = object;
    return d_CFHash(locale->identifier);
}
static const struct cf_ops locale_ops = {.destroy = locale_destroy, .equal = locale_equal, .hash = locale_hash};
CF_TYPE_ID(CFLocale, CF_LOCALE);

static int locale_all_alpha(const char *s, size_t n) {
    for (size_t i = 0; i < n; i++)
        if (!isalpha((unsigned char)s[i])) return 0;
    return n > 0;
}

static int locale_all_digit(const char *s, size_t n) {
    for (size_t i = 0; i < n; i++)
        if (!isdigit((unsigned char)s[i])) return 0;
    return n > 0;
}

/* Parse a BCP-47 or POSIX locale identifier into normalized language, script, and region. */
static int locale_parse(const char *raw, char language[9], char script[5], char country[4]) {
    language[0] = '\0';
    script[0] = '\0';
    country[0] = '\0';
    if (!raw || !*raw) return 0;

    size_t n = strcspn(raw, "_-.@");
    if (n < 2 || n > 8 || !locale_all_alpha(raw, n)) return 0;
    if ((n == 5 && !strncasecmp(raw, "POSIX", 5)) && (raw[n] == '\0' || raw[n] == '.' || raw[n] == '@'))
        return 0;

    for (size_t i = 0; i < n; i++) language[i] = (char)tolower((unsigned char)raw[i]);
    language[n] = '\0';

    const char *p = raw + n;
    while (*p == '_' || *p == '-') {
        p++;
        size_t len = strcspn(p, "_-.@");
        if (len == 0 || len == 1) break; /* empty subtag or BCP-47 extension singleton (-u-, -x-, -t-) */
        if (!script[0] && !country[0] && len == 4 && locale_all_alpha(p, len)) {
            script[0] = (char)toupper((unsigned char)p[0]);
            for (size_t i = 1; i < 4; i++) script[i] = (char)tolower((unsigned char)p[i]);
            script[4] = '\0';
        } else if (!country[0] && len == 2 && locale_all_alpha(p, len)) {
            country[0] = (char)toupper((unsigned char)p[0]);
            country[1] = (char)toupper((unsigned char)p[1]);
            country[2] = '\0';
        } else if (!country[0] && len == 3 && locale_all_digit(p, len)) {
            memcpy(country, p, 3);
            country[3] = '\0';
        } else {
            break;
        }
        p += len;
    }

    /* POSIX script modifiers such as sr_RS@latin or sr_RS@cyrillic. */
    if (!script[0]) {
        const char *at = strchr(p, '@');
        if (at) {
            at++;
            size_t mlen = strcspn(at, ";=");
            if (mlen == 5 && !strncasecmp(at, "latin", 5)) memcpy(script, "Latn", 5);
            else if (mlen == 8 && !strncasecmp(at, "cyrillic", 8)) memcpy(script, "Cyrl", 5);
        }
    }
    return 1;
}

static struct cf_locale *locale_build(const void *allocator, const char *language,
                                      const char *script, const char *country) {
    char identifier[32];
    if (*language && *script && *country)
        snprintf(identifier, sizeof identifier, "%s_%s_%s", language, script, country);
    else if (*language && *script)
        snprintf(identifier, sizeof identifier, "%s_%s", language, script);
    else if (*language && *country)
        snprintf(identifier, sizeof identifier, "%s_%s", language, country);
    else
        snprintf(identifier, sizeof identifier, "%s", language);

    struct cf_locale *locale = cf_alloc(allocator, sizeof *locale, CF_LOCALE, &locale_ops);
    if (!locale) return NULL;
    locale->language = *language ? d_CFStringCreateWithCString(allocator, language, CF_UTF8) : NULL;
    locale->country = *country ? d_CFStringCreateWithCString(allocator, country, CF_UTF8) : NULL;
    locale->script = *script ? d_CFStringCreateWithCString(allocator, script, CF_UTF8) : NULL;
    locale->identifier = d_CFStringCreateWithCString(allocator, identifier, CF_UTF8);
    if ((*language && !locale->language) || (*country && !locale->country) ||
        (*script && !locale->script) || !locale->identifier) {
        d_CFRelease(locale);
        return NULL;
    }
    return locale;
}

static pthread_once_t system_locale_once = PTHREAD_ONCE_INIT;
static struct cf_locale *system_locale;
static void init_system_locale(void) {
    system_locale = locale_build(NULL, "", "", "");
    if (system_locale)
        atomic_store_explicit(&system_locale->base.refs, LONG_MAX, memory_order_relaxed);
}

static const struct cf_locale *d_CFLocaleGetSystem(void) {
    pthread_once(&system_locale_once, init_system_locale);
    return system_locale;
}
DX_FN(CFLocaleGetSystem);

static struct cf_locale *d_CFLocaleCreate(const void *allocator, const struct cf_string *ident) {
    ident = CF_STR(ident);
    if (!ident) return NULL;
    const char *raw = d_CFStringGetCStringPtr(ident, CF_UTF8);
    if (!raw) return NULL;
    char language[9], script[5], country[4];
    if (!locale_parse(raw, language, script, country))
        return locale_build(allocator, "", "", "");
    return locale_build(allocator, language, script, country);
}
DX_FN(CFLocaleCreate);

static struct cf_locale *d_CFLocaleCopyCurrent(void) {
    const char *env = getenv("LC_ALL");
    if (!env || !*env) env = getenv("LC_MESSAGES");
    if (!env || !*env) env = getenv("LANG");
    char language[9], script[5], country[4];
    if (!locale_parse(env, language, script, country)) {
        memcpy(language, "en", 3);
        script[0] = '\0';
        memcpy(country, "US", 3);
    }
    return locale_build(NULL, language, script, country);
}
DX_FN(CFLocaleCopyCurrent);

static struct cf_array *cf_string_array_from_cstrings(const char *const *list, size_t capacity) {
    const void **items = calloc(capacity, sizeof *items);
    if (!items) return NULL;
    size_t count = 0;
    while (count < capacity) {
        items[count] = d_CFStringCreateWithCString(NULL, list[count], CF_UTF8);
        if (!items[count]) break;
        count++;
    }
    struct cf_array *result = count == capacity ?
        d_CFArrayCreate(NULL, items, (CFIndex)count, &d_kCFTypeArrayCallBacks) : NULL;
    for (size_t i = 0; i < count; i++) d_CFRelease(items[i]);
    free(items);
    return result;
}

static struct cf_array *d_CFLocaleCopyAvailableLocaleIdentifiers(void) {
    return cf_string_array_from_cstrings(cf_locale_ids, sizeof cf_locale_ids / sizeof *cf_locale_ids);
}
DX_FN(CFLocaleCopyAvailableLocaleIdentifiers);

static struct cf_array *d_CFLocaleCopyISOLanguageCodes(void) {
    return cf_string_array_from_cstrings(cf_iso_language_codes,
                                         sizeof cf_iso_language_codes / sizeof *cf_iso_language_codes);
}
DX_FN(CFLocaleCopyISOLanguageCodes);

static struct cf_array *d_CFLocaleCopyISOCountryCodes(void) {
    return cf_string_array_from_cstrings(cf_iso_country_codes,
                                         sizeof cf_iso_country_codes / sizeof *cf_iso_country_codes);
}
DX_FN(CFLocaleCopyISOCountryCodes);

static struct cf_array *d_CFLocaleCopyISOCurrencyCodes(void) {
    return cf_string_array_from_cstrings(cf_iso_currency_codes,
                                         sizeof cf_iso_currency_codes / sizeof *cf_iso_currency_codes);
}
DX_FN(CFLocaleCopyISOCurrencyCodes);

static struct cf_array *d_CFLocaleCopyCommonISOCurrencyCodes(void) {
    return cf_string_array_from_cstrings(cf_common_iso_currency_codes,
                                         sizeof cf_common_iso_currency_codes / sizeof *cf_common_iso_currency_codes);
}
DX_FN(CFLocaleCopyCommonISOCurrencyCodes);

static struct cf_array *d_CFLocaleCopyPreferredLanguages(void) {
    struct cf_locale *locale = d_CFLocaleCopyCurrent();
    if (!locale) return NULL;
    const char *identifier = d_CFStringGetCStringPtr(locale->identifier, CF_UTF8);
    char *lang = identifier ? strdup(identifier) : NULL;
    d_CFRelease(locale);
    if (!lang) return NULL;
    for (char *p = lang; *p; p++) if (*p == '_') *p = '-';
    const void *name = d_CFStringCreateWithCString(NULL, lang, CF_UTF8);
    free(lang);
    if (!name) return NULL;
    struct cf_array *result = d_CFArrayCreate(NULL, &name, 1, &d_kCFTypeArrayCallBacks);
    d_CFRelease(name);
    return result;
}
DX_FN(CFLocaleCopyPreferredLanguages);

static const struct cf_string *d_CFLocaleGetIdentifier(const struct cf_locale *locale) {
    if (!locale || !cf_is_cf(locale) || d_CFGetTypeID(locale) != CF_LOCALE) return NULL;
    return locale->identifier;
}
DX_FN(CFLocaleGetIdentifier);

/* How the locale writes numbers and money; the currency comes from the host's
 * description of the locale, when that is installed. */
static const void *locale_convention(const struct cf_locale *locale, const struct cf_string *key) {
    const char *country = locale->country ? d_CFStringGetCStringPtr(locale->country, CF_UTF8) : NULL;
    int us = country && (!strcmp(country, "US") || !strcmp(country, "LR") || !strcmp(country, "MM"));
    if (d_CFEqual(key, d_kCFLocaleMeasurementSystem))
        return d___CFStringMakeConstantString(us ? "U.S." : country && !strcmp(country, "GB") ? "U.K." : "Metric");
    if (d_CFEqual(key, d_kCFLocaleUsesMetricSystem)) return us ? d_kCFBooleanFalse : d_kCFBooleanTrue;
    if (d_CFEqual(key, d_kCFLocaleQuotationBeginDelimiterKey)) return d___CFStringMakeConstantString("\u201c");
    if (d_CFEqual(key, d_kCFLocaleQuotationEndDelimiterKey)) return d___CFStringMakeConstantString("\u201d");
    if (d_CFEqual(key, d_kCFLocaleAlternateQuotationBeginDelimiterKey)) return d___CFStringMakeConstantString("\u2018");
    if (d_CFEqual(key, d_kCFLocaleAlternateQuotationEndDelimiterKey)) return d___CFStringMakeConstantString("\u2019");

    if (d_CFEqual(key, d_kCFLocaleDecimalSeparator) || d_CFEqual(key, d_kCFLocaleGroupingSeparator)) {
        /* The table NSNumberFormatter uses: this very locale, or another of its language. */
        const char *id = d_CFStringGetCStringPtr(locale->identifier, CF_UTF8);
        const NumberLocaleRow *row = NULL;
        size_t language = id ? strcspn(id, "_-") : 0;
        for (size_t i = 0; language && i < sizeof number_locale_rows / sizeof *number_locale_rows; i++) {
            const NumberLocaleRow *r = &number_locale_rows[i];
            if (!strcmp(r->id, id)) {
                row = r;
                break;
            }
            if (!row && !strncmp(r->id, id, language) && (!r->id[language] || r->id[language] == '_')) row = r;
        }
        if (!row) row = &number_locale_rows[0];
        return d___CFStringMakeConstantString(d_CFEqual(key, d_kCFLocaleDecimalSeparator) ? row->decimal : row->group);
    }
    char name[64], text[16] = "";
    const char *identifier = d_CFStringGetCStringPtr(locale->identifier, CF_UTF8);
    snprintf(name, sizeof name, "%s.UTF-8", identifier ? identifier : "");
    locale_t host = newlocale(LC_ALL_MASK, name, (locale_t)0);
    if (d_CFEqual(key, d_kCFLocaleCurrencyCode))
        snprintf(text, sizeof text, "%.3s", host ? nl_langinfo_l(__INT_CURR_SYMBOL, host) : us ? "USD" : "");
    else if (d_CFEqual(key, d_kCFLocaleCurrencySymbol))
        snprintf(text, sizeof text, "%s", host ? nl_langinfo_l(__CURRENCY_SYMBOL, host) : us ? "$" : "");
    if (host) freelocale(host);
    return *text ? d___CFStringMakeConstantString(text) : NULL;
}

static const void *d_CFLocaleGetValue(const struct cf_locale *locale, const struct cf_string *key) {
    key = CF_STR(key);
    if (!locale || !cf_is_cf(locale) || d_CFGetTypeID(locale) != CF_LOCALE || !key) return NULL;
    if (d_CFEqual(key, d_kCFLocaleLanguageCode)) return locale->language;
    if (d_CFEqual(key, d_kCFLocaleCountryCode)) return locale->country;
    if (d_CFEqual(key, d_kCFLocaleScriptCode)) return locale->script;
    if (d_CFEqual(key, d_kCFLocaleIdentifier)) return locale->identifier;
    const void *value = locale_convention(locale, key);
    return value ? value : cf_locale_value(locale->identifier, key);
}
DX_FN(CFLocaleGetValue);

static struct cf_string *d_CFLocaleCreateCanonicalLanguageIdentifierFromString(const void *allocator, const struct cf_string *ident) {
    const char *raw = d_CFStringGetCStringPtr(CF_STR(ident), CF_UTF8);
    char language[9], script[5], country[4], out[32];
    if (!raw) return NULL;
    if (!locale_parse(raw, language, script, country)) return d_CFStringCreateCopy(allocator, CF_STR(ident));
    snprintf(out, sizeof out, "%s%s%s%s%s", language, *script ? "-" : "", script, *country ? "-" : "", country);
    return d_CFStringCreateWithCString(allocator, out, CF_UTF8);
}
DX_FN(CFLocaleCreateCanonicalLanguageIdentifierFromString);

struct cf_uuid {
    struct cf_object base;
    uint8_t bytes[16];
};
static Boolean uuid_equal(const void *left, const void *right) {
    const struct cf_uuid *a = left, *b = right;
    return !memcmp(a->bytes, b->bytes, sizeof a->bytes);
}
static CFHashCode uuid_hash(const void *object) {
    const struct cf_uuid *u = object;
    return cf_hash_bytes(u->bytes, sizeof u->bytes);
}
static const struct cf_ops uuid_ops = {.equal = uuid_equal, .hash = uuid_hash};
CF_TYPE_ID(CFUUID, CF_UUID);

static struct cf_uuid *d_CFUUIDCreate(const void *allocator) {
    struct cf_uuid *u = cf_alloc(allocator, sizeof *u, CF_UUID, &uuid_ops);
    if (!u) return NULL;
    size_t filled = 0;
    while (filled < sizeof u->bytes) {
        ssize_t n = getrandom(u->bytes + filled, sizeof u->bytes - filled, 0);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) { d_CFRelease(u); return NULL; }
        filled += n;
    }
    u->bytes[6] = (u->bytes[6] & 0xf) | 0x40;
    u->bytes[8] = (u->bytes[8] & 0x3f) | 0x80;
    return u;
}
DX_FN(CFUUIDCreate);

static const char hex[] = "0123456789ABCDEF";

static int hex_value(unsigned char c) {
    if (c >= '0' && c <= '9') return c - '0';
    if ((c | 32) >= 'a' && (c | 32) <= 'f') return (c | 32) - 'a' + 10;
    return -1;
}

static struct cf_string *d_CFUUIDCreateString(const void *allocator, const struct cf_uuid *u) {
    if (!u) return NULL;
    char text[37], *p = text;
    for (size_t i = 0; i < sizeof u->bytes; i++) {
        if (i == 4 || i == 6 || i == 8 || i == 10) *p++ = '-';
        *p++ = hex[u->bytes[i] >> 4];
        *p++ = hex[u->bytes[i] & 15];
    }
    *p = 0;
    return d_CFStringCreateWithCString(allocator, text, CF_ASCII);
}
DX_FN(CFUUIDCreateString);

static struct cf_uuid *d_CFUUIDCreateFromString(const void *allocator, const struct cf_string *s) {
    s = CF_STR(s);
    const char *p = d_CFStringGetCStringPtr(s, CF_ASCII);
    if (!p || strlen(p) != 36) return NULL;
    uint8_t bytes[16];
    for (size_t i = 0; i < sizeof bytes; i++) {
        if ((i == 4 || i == 6 || i == 8 || i == 10) && *p++ != '-') return NULL;
        int hi = hex_value(*p++), lo = hex_value(*p++);
        if (hi < 0 || lo < 0) return NULL;
        bytes[i] = (hi << 4) | lo;
    }
    struct cf_uuid *u = cf_alloc(allocator, sizeof *u, CF_UUID, &uuid_ops);
    if (u) memcpy(u->bytes, bytes, sizeof bytes);
    return u;
}
DX_FN(CFUUIDCreateFromString);

struct cf_url {
    struct cf_object base;
    struct cf_string *string;
    const struct cf_url *relative_to;
};

static void url_destroy(void *object) {
    struct cf_url *url = object;
    d_CFRelease(url->string);
    d_CFRelease(url->relative_to);
}
static Boolean url_equal(const void *left, const void *right) {
    const struct cf_url *a = left, *b = right;
    return d_CFEqual(a->string, b->string) && d_CFEqual(a->relative_to, b->relative_to);
}
static CFHashCode url_hash(const void *object) {
    const struct cf_url *url = object;
    return d_CFHash(url->string) ^ d_CFHash(url->relative_to);
}
static struct cf_string *url_desc(const void *object) {
    return d_CFStringCreateCopy(NULL, ((const struct cf_url *)object)->string);
}
static const struct cf_ops url_ops = {.destroy = url_destroy, .equal = url_equal, .hash = url_hash,
                                      .describe = url_desc};
CF_TYPE_ID(CFURL, CF_URL);

static const char *url_scheme_end(const char *p) {
    if (!isalpha((unsigned char)*p)) return NULL;
    p++;
    while (*p && (isalnum((unsigned char)*p) || *p == '+' || *p == '-' || *p == '.')) p++;
    return *p == ':' ? p : NULL;
}

struct cf_url *d_CFURLCreateWithString(const void *allocator, const struct cf_string *string,
                                              const struct cf_url *base) {
    string = CF_STR(string);
    const char *s = d_CFStringGetCStringPtr(string, CF_UTF8);
    if (!s) return NULL;
    struct cf_url *url = cf_alloc(allocator, sizeof *url, CF_URL, &url_ops);
    if (!url) return NULL;
    url->string = d_CFStringCreateCopy(allocator, string);
    if (!url->string) { d_CFRelease(url); return NULL; }
    if (!url_scheme_end(s)) url->relative_to = d_CFRetain(base);
    return url;
}
DX_FN(CFURLCreateWithString);

static struct cf_url *file_url(const void *allocator, const char *path, Boolean dir,
                               const struct cf_url *base) {
    static const char prefix[] = "file://";
    size_t n = strlen(path);
    if (!n || n > (SIZE_MAX - sizeof prefix - 2) / 3) return NULL;
    char *text = malloc(3 * n + sizeof prefix + 2);
    if (!text) return NULL;
    char *out = text;
    if (*path == '/') {
        memcpy(out, prefix, sizeof prefix - 1);
        out += sizeof prefix - 1;
    }
    for (const unsigned char *p = (const unsigned char *)path; *p; p++) {
        unsigned char c = *p;
        if ((c < 128 && isalnum(c)) || c == '-' || c == '_' || c == '.' || c == '~' || c == '/') {
            *out++ = c;
        } else {
            *out++ = '%';
            *out++ = hex[c >> 4];
            *out++ = hex[c & 15];
        }
    }
    if (dir && out[-1] != '/') *out++ = '/';
    *out = 0;
    struct cf_string *s = d_CFStringCreateWithCString(NULL, text, CF_UTF8);
    struct cf_url *url = d_CFURLCreateWithString(allocator, s, base);
    d_CFRelease(s);
    free(text);
    return url;
}

struct cf_url *d_CFURLCreateWithFileSystemPath(const void *allocator,
                                                      const struct cf_string *path, CFIndex style,
                                                      Boolean dir) {
    path = CF_STR(path);
    const char *text = d_CFStringGetCStringPtr(path, CF_UTF8);
    if (style != 0 || !text || !*text) return NULL;
    if (*text == '/') return file_url(allocator, text, dir, NULL);
    char *cwd = getcwd(NULL, 0);
    struct cf_url *base = cwd ? file_url(NULL, cwd, 1, NULL) : NULL;
    free(cwd);
    if (!base) return NULL;
    struct cf_url *url = file_url(allocator, text, dir, base);
    d_CFRelease(base);
    return url;
}
DX_FN(CFURLCreateWithFileSystemPath);

const struct cf_string *d_CFURLGetString(const struct cf_url *url) { return url ? url->string : NULL; }
DX_FN(CFURLGetString);

const struct cf_url *d_CFURLGetBaseURL(const struct cf_url *url) {
    return url ? url->relative_to : NULL;
}
DX_FN(CFURLGetBaseURL);

static char *url_path(const struct cf_url *url, Boolean resolve) {
    if (!url) return NULL;
    const char *text = d_CFStringGetCStringPtr(url->string, CF_UTF8);
    const char *scheme = url_scheme_end(text);
    if (scheme) {
        if (scheme - text != 4 || strncasecmp(text, "file", 4)) return NULL;
        text = scheme + 1;
    }
    if (text[0] == '/' && text[1] == '/') {
        const char *slash = strchr(text + 2, '/');
        if (!slash || (slash != text + 2 &&
                       (slash - text != 11 || strncasecmp(text + 2, "localhost", 9)))) return NULL;
        text = slash;
    }
    size_t n = strcspn(text, "?#");
    char *base = NULL;
    size_t prefix = 0;
    if (resolve && url->relative_to && *text != '/') {
        base = url_path(url->relative_to, 1);
        if (!base) return NULL;
        char *slash = strrchr(base, '/');
        if (slash) prefix = slash - base + 1;
    }
    if (n >= SIZE_MAX - prefix) { free(base); return NULL; }
    char *path = malloc(prefix + n + 1);
    if (!path) { free(base); return NULL; }
    if (prefix) memcpy(path, base, prefix);
    free(base);
    char *out = path + prefix;
    for (size_t i = 0; i < n; i++) {
        unsigned char c = text[i];
        if (c == '%' && n - i >= 3) {
            int hi = hex_value(text[i + 1]), lo = hex_value(text[i + 2]);
            if (hi >= 0 && lo >= 0) {
                c = (hi << 4) | lo;
                if (!c) { free(path); return NULL; }
                i += 2;
            }
        }
        *out++ = c;
    }
    *out = 0;
    return path;
}

static struct cf_string *d_CFURLCopyFileSystemPath(const struct cf_url *url, CFIndex style) {
    if (style != 0) return NULL;
    char *path = url_path(url, 0);
    if (!path) return NULL;
    size_t size = strlen(path);
    if (size > 1 && path[size - 1] == '/') path[size - 1] = 0;
    struct cf_string *s = d_CFStringCreateWithCString(NULL, path, CF_UTF8);
    free(path);
    return s;
}
DX_FN(CFURLCopyFileSystemPath);

const double d_kCFCoreFoundationVersionNumber = 2400.0;
DX_EXPORT("_kCFCoreFoundationVersionNumber", &d_kCFCoreFoundationVersionNumber);

Boolean d_CFURLGetFileSystemRepresentation(const struct cf_url *url, Boolean resolve,
                                                  uint8_t *buffer, CFIndex capacity) {
    if (!buffer || capacity <= 0) return 0;
    char *path = url_path(url, resolve);
    if (!path) return 0;
    size_t size = strlen(path);
    if (size > 1 && path[size - 1] == '/') path[--size] = 0;
    Boolean fits = size < (size_t)capacity;
    if (fits) memcpy(buffer, path, size + 1);
    free(path);
    return fits;
}
DX_FN(CFURLGetFileSystemRepresentation);

typedef struct {
    uint8_t byte0, byte1, byte2, byte3, byte4, byte5, byte6, byte7;
    uint8_t byte8, byte9, byte10, byte11, byte12, byte13, byte14, byte15;
} CFUUIDBytes;

static struct cf_uuid *uuid_from_bytes(const void *allocator, const uint8_t bytes[16]) {
    struct cf_uuid *u = cf_alloc(allocator, sizeof *u, CF_UUID, &uuid_ops);
    if (u) memcpy(u->bytes, bytes, sizeof u->bytes);
    return u;
}

static struct cf_uuid *d_CFUUIDCreateFromUUIDBytes(const void *allocator, CFUUIDBytes bytes) {
    uint8_t raw[16];
    memcpy(raw, &bytes, sizeof raw);
    return uuid_from_bytes(allocator, raw);
}
DX_FN(CFUUIDCreateFromUUIDBytes);

static struct cf_uuid *d_CFUUIDCreateWithBytes(const void *allocator,
    uint8_t b0, uint8_t b1, uint8_t b2, uint8_t b3, uint8_t b4, uint8_t b5, uint8_t b6, uint8_t b7,
    uint8_t b8, uint8_t b9, uint8_t b10, uint8_t b11, uint8_t b12, uint8_t b13, uint8_t b14, uint8_t b15) {
    const uint8_t raw[16] = {b0, b1, b2, b3, b4, b5, b6, b7, b8, b9, b10, b11, b12, b13, b14, b15};
    return uuid_from_bytes(allocator, raw);
}
DX_FN(CFUUIDCreateWithBytes);

static CFUUIDBytes d_CFUUIDGetUUIDBytes(const struct cf_uuid *u) {
    CFUUIDBytes out;
    memset(&out, 0, sizeof out);
    if (u) memcpy(&out, u->bytes, 16);
    return out;
}
DX_FN(CFUUIDGetUUIDBytes);

static struct cf_uuid *d_CFUUIDGetConstantUUIDWithBytes(const void *allocator,
    uint8_t b0, uint8_t b1, uint8_t b2, uint8_t b3, uint8_t b4, uint8_t b5, uint8_t b6, uint8_t b7,
    uint8_t b8, uint8_t b9, uint8_t b10, uint8_t b11, uint8_t b12, uint8_t b13, uint8_t b14, uint8_t b15) {
    const uint8_t raw[16] = {b0, b1, b2, b3, b4, b5, b6, b7, b8, b9, b10, b11, b12, b13, b14, b15};
    return uuid_from_bytes(allocator, raw);
}
DX_FN(CFUUIDGetConstantUUIDWithBytes);

static void d_CFMachPortInvalidate(void *port) { (void)port; }
DX_FN(CFMachPortInvalidate);
static Boolean d_CFMachPortIsValid(void *port) { return port != NULL; }
DX_FN(CFMachPortIsValid);
static void *d_CFMachPortCreateRunLoopSource(const void *allocator, void *port, CFIndex order) {
    if (!port) return NULL;
    void *(*fn)(const void *, CFIndex, void *) = (void *(*)(const void *, CFIndex, void *))dx_global_lookup("_CFRunLoopSourceCreate");
    return fn ? fn(allocator, order, NULL) : NULL;
}
DX_FN(CFMachPortCreateRunLoopSource);

static void *d_CFMessagePortCreateLocal(const void *allocator, const struct cf_string *name,
                                        void *callout, void *context, Boolean *shouldFreeInfo) {
    (void)allocator; (void)name; (void)callout; (void)context;
    if (shouldFreeInfo) *shouldFreeInfo = 0;
    static const uint8_t tag[4] = {'M', 'P', 'L', 'C'};
    return (void *)d_CFDataCreate(NULL, tag, sizeof tag);
}
DX_FN(CFMessagePortCreateLocal);
static void *d_CFMessagePortCreateRemote(const void *allocator, const struct cf_string *name) {
    (void)allocator; (void)name;
    return NULL;
}
DX_FN(CFMessagePortCreateRemote);
static void *d_CFMessagePortCreateRunLoopSource(const void *allocator, void *local, CFIndex order) {
    return d_CFMachPortCreateRunLoopSource(allocator, local, order);
}
DX_FN(CFMessagePortCreateRunLoopSource);
static void d_CFMessagePortInvalidate(void *ms) { (void)ms; }
DX_FN(CFMessagePortInvalidate);
static Boolean d_CFMessagePortIsValid(void *ms) { return ms != NULL; }
DX_FN(CFMessagePortIsValid);
static int32_t d_CFMessagePortSendRequest(void *remote, int32_t msgid, const void *data,
                                          double sendTimeout, double rcvTimeout,
                                          const void *replyMode, void **returnData) {
    (void)remote; (void)msgid; (void)data; (void)sendTimeout; (void)rcvTimeout; (void)replyMode;
    if (returnData) *returnData = NULL;
    return -1; /* kCFMessagePortSendTimeout */
}
DX_FN(CFMessagePortSendRequest);

static const uint32_t cf_available_encodings[] = {0x08000100u /* UTF-8 */, 0x0600u /* ASCII */, 0x0501u /* Latin1 */, 0xffffffffu};
static const uint32_t *d_CFStringGetListOfAvailableEncodings(void) { return cf_available_encodings; }
DX_FN(CFStringGetListOfAvailableEncodings);

static struct cf_url *d_CFURLCreateFromFileSystemRepresentation(const void *allocator, const uint8_t *buf,
                                                                CFIndex bufLen, Boolean isDirectory) {
    if (!buf || bufLen < 0) return NULL;
    char *p = malloc((size_t)bufLen + 1);
    if (!p) return NULL;
    memcpy(p, buf, (size_t)bufLen);
    p[bufLen] = 0;
    struct cf_string *s = d_CFStringCreateWithCString(allocator, p, CF_UTF8);
    free(p);
    if (!s) return NULL;
    struct cf_url *u = d_CFURLCreateWithFileSystemPath(allocator, s, 0, isDirectory);
    d_CFRelease(s);
    return u;
}
DX_FN(CFURLCreateFromFileSystemRepresentation);

struct cf_volume_enumerator {
    struct cf_object head;
    struct cf_url **urls;
    size_t count, index, capacity;
    int skip_hidden, failed;
};

static void volume_enum_destroy(void *object) {
    struct cf_volume_enumerator *e = object;
    for (size_t i = 0; i < e->count; i++) d_CFRelease(e->urls[i]);
    free(e->urls);
}
static const struct cf_ops volume_enum_ops = { .destroy = volume_enum_destroy };
CF_TYPE_ID(CFURLEnumerator, CF_URL_ENUMERATOR);

static int add_volume(const char *path, int hidden, int local, void *context) {
    (void)local;
    struct cf_volume_enumerator *e = context;
    if (hidden && e->skip_hidden) return 1;
    struct cf_url *url = file_url(e->head.allocator, path, 1, NULL);
    if (!url) { e->failed = 1; return 0; }
    for (size_t i = 0; i < e->count; i++) {
        if (d_CFEqual(url, e->urls[i])) { d_CFRelease(url); return 1; }
    }
    if (e->count == e->capacity) {
        size_t cap = e->capacity ? 2 * e->capacity : 8;
        struct cf_url **new_urls = realloc(e->urls, cap * sizeof *new_urls);
        if (!new_urls) {
            d_CFRelease(url);
            e->failed = 1;
            return 0;
        }
        e->urls = new_urls;
        e->capacity = cap;
    }
    e->urls[e->count++] = url;
    return 1;
}

static struct cf_volume_enumerator *d_CFURLEnumeratorCreateForMountedVolumes(
    const void *allocator, unsigned long options, const struct cf_array *property_keys) {
    /* Metadata is queried on demand via CFURLCopyResourcePropertyForKey. */
    (void)property_keys;
    struct cf_volume_enumerator *e = cf_alloc(allocator, sizeof *e, CF_URL_ENUMERATOR, &volume_enum_ops);
    if (!e) return NULL;
    e->skip_hidden = (options & (1UL << 1)) != 0; /* kCFURLEnumeratorSkipInvisibles */
    if (dx_visit_directory_mounts(add_volume, e) < 0 || e->failed) {
        d_CFRelease(e);
        return NULL;
    }
    return e;
}
DX_FN(CFURLEnumeratorCreateForMountedVolumes);

static CFIndex d_CFURLEnumeratorGetNextURL(struct cf_volume_enumerator *e,
                                           const struct cf_url **url, const void **error) {
    enum { enum_success = 1, enum_end = 2 };
    if (error) *error = NULL;
    if (url) *url = NULL;
    if (!e || !cf_is_cf(e) || d_CFGetTypeID(e) != CF_URL_ENUMERATOR || e->index >= e->count)
        return enum_end;
    if (url) *url = e->urls[e->index];
    ++e->index;
    return enum_success;
}
DX_FN(CFURLEnumeratorGetNextURL);

struct found_volume {
    const char *url_path;
    char *root;
    size_t length;
    int local;
};

static int find_volume(const char *path, int hidden, int local, void *arg) {
    (void)hidden;
    struct found_volume *found = arg;
    size_t n = strlen(path);
    if (n <= found->length || strncmp(path, found->url_path, n) != 0 ||
        (n != 1 && found->url_path[n] != '/' && found->url_path[n] != '\0'))
        return 1;
    char *root = strdup(path);
    if (!root) return 0;
    free(found->root);
    found->root = root;
    found->length = n;
    found->local = local;
    return 1;
}

static Boolean path_is_package_ext(const char *name) {
    const char *dot = strrchr(name, '.');
    if (!dot || !dot[1]) return 0;
    const char *ext = dot + 1;
    static const char *const exts[] = {
        "app", "appex", "bundle", "framework", "kext", "plugin", "xpc"
    };
    for (size_t i = 0; i < sizeof exts / sizeof *exts; i++)
        if (!strcasecmp(ext, exts[i])) return 1;
    return 0;
}

static bool ignores_case(const char *host_path) {
    struct statfs fs;
    if (statfs(host_path, &fs)) return false;
    switch ((uint32_t)fs.f_type) {
    case 0x4d44:                                           /* FAT */
    case 0x2011bab0:                                       /* exFAT */
    case 0x517b: case 0xff534d42: case 0xfe534d42:         /* SMB */
    case 0x4244: case 0x482b:                              /* HFS, HFS+ */
        return true;
    }
    return false;
}

static Boolean d_CFURLCopyResourcePropertyForKey(const struct cf_url *url,
                                                 const struct cf_string *key,
                                                 const void **value,
                                                 const void **error) {
    if (value) *value = NULL;
    if (error) *error = NULL;
    key = CF_STR(key);
    if (!url || !key || !cf_is_cf(url) || d_CFGetTypeID(url) != CF_URL) {
        if (error) *error = d_CFErrorCreate(NULL, d_kCFErrorDomainPOSIX, dx_errno_to_darwin(EINVAL), NULL);
        return 0;
    }

    char *path = url_path(url, 1);
    if (!path || path[0] != '/') {
        free(path);
        if (error) *error = d_CFErrorCreate(NULL, d_kCFErrorDomainPOSIX, dx_errno_to_darwin(EINVAL), NULL);
        return 0;
    }
    size_t plen = strlen(path);
    while (plen > 1 && path[plen - 1] == '/') path[--plen] = '\0';

    char mapped[PATH_MAX];
    const char *host_path = dx_path(path, mapped, sizeof mapped);
    struct stat lst, st;
    if (lstat(host_path, &lst) != 0) {
        int err = errno;
        free(path);
        if (error) *error = d_CFErrorCreate(NULL, d_kCFErrorDomainPOSIX, dx_errno_to_darwin(err), NULL);
        return 0;
    }
    if (stat(host_path, &st) != 0) st = lst;

    const char *slash = strrchr(path, '/');
    const char *basename = (slash && slash[1]) ? slash + 1 : path;
    Boolean handled = 1;
    const void *result = NULL;

    if (d_CFEqual(key, d_kCFURLNameKey) || d_CFEqual(key, d_kCFURLLocalizedNameKey)) {
        result = d_CFStringCreateWithCString(NULL, basename, CF_UTF8);
    } else if (d_CFEqual(key, d_kCFURLIsDirectoryKey)) {
        result = d_CFRetain(S_ISDIR(st.st_mode) ? d_kCFBooleanTrue : d_kCFBooleanFalse);
    } else if (d_CFEqual(key, d_kCFURLIsRegularFileKey)) {
        result = d_CFRetain(S_ISREG(st.st_mode) ? d_kCFBooleanTrue : d_kCFBooleanFalse);
    } else if (d_CFEqual(key, d_kCFURLIsSymbolicLinkKey) || d_CFEqual(key, d_kCFURLIsAliasFileKey)) {
        result = d_CFRetain(S_ISLNK(lst.st_mode) ? d_kCFBooleanTrue : d_kCFBooleanFalse);
    } else if (d_CFEqual(key, d_kCFURLIsPackageKey)) {
        Boolean pkg = S_ISDIR(st.st_mode) && path_is_package_ext(basename);
        result = d_CFRetain(pkg ? d_kCFBooleanTrue : d_kCFBooleanFalse);
    } else if (d_CFEqual(key, d_kCFURLIsHiddenKey)) {
        result = d_CFRetain(basename[0] == '.' ? d_kCFBooleanTrue : d_kCFBooleanFalse);
    } else if (d_CFEqual(key, d_kCFURLVolumeLocalizedNameKey) || d_CFEqual(key, d_kCFURLVolumeNameKey) ||
               d_CFEqual(key, d_kCFURLVolumeIsLocalKey) || d_CFEqual(key, d_kCFURLVolumeIsEjectableKey) ||
               d_CFEqual(key, d_kCFURLVolumeIsReadOnlyKey) || d_CFEqual(key, d_kCFURLIsVolumeKey) ||
               d_CFEqual(key, d_kCFURLVolumeURLKey)) {
        char resolved[PATH_MAX];
        const char *mount_query = realpath(host_path, resolved) ? resolved : host_path;
        struct found_volume found = { .url_path = mount_query };
        dx_visit_directory_mounts(find_volume, &found);
        if (d_CFEqual(key, d_kCFURLVolumeIsReadOnlyKey)) {
            struct statvfs vfs;
            Boolean ro = statvfs(host_path, &vfs) == 0 && (vfs.f_flag & ST_RDONLY) != 0;
            result = d_CFRetain(ro ? d_kCFBooleanTrue : d_kCFBooleanFalse);
        } else if (d_CFEqual(key, d_kCFURLVolumeIsEjectableKey)) {
            result = d_CFRetain(d_kCFBooleanFalse);
        } else if (found.root) {
            if (d_CFEqual(key, d_kCFURLVolumeLocalizedNameKey) || d_CFEqual(key, d_kCFURLVolumeNameKey)) {
                const char *vname = strrchr(found.root, '/');
                if (!vname || !vname[1]) vname = found.root;
                else vname++;
                result = d_CFStringCreateWithCString(NULL, vname, CF_UTF8);
            } else if (d_CFEqual(key, d_kCFURLVolumeIsLocalKey)) {
                result = d_CFRetain(found.local ? d_kCFBooleanTrue : d_kCFBooleanFalse);
            } else if (d_CFEqual(key, d_kCFURLVolumeURLKey)) {
                result = d_CFURLCreateFromFileSystemRepresentation(NULL, (const uint8_t *)found.root,
                                                                   (CFIndex)strlen(found.root), 1);
            } else { /* kCFURLIsVolumeKey */
                Boolean is_vol = strcmp(mount_query, found.root) == 0;
                result = d_CFRetain(is_vol ? d_kCFBooleanTrue : d_kCFBooleanFalse);
            }
        }
        free(found.root);
    } else if (d_CFEqual(key, d_kCFURLVolumeTotalCapacityKey) || d_CFEqual(key, d_kCFURLVolumeAvailableCapacityKey)) {
        struct statvfs vfs;
        if (statvfs(host_path, &vfs) == 0) {
            Boolean total = d_CFEqual(key, d_kCFURLVolumeTotalCapacityKey);
            int64_t bytes = (int64_t)((total ? vfs.f_blocks : vfs.f_bavail) * vfs.f_frsize);
            result = d_CFNumberCreate(NULL, 4 /* kCFNumberSInt64Type */, &bytes);
        }
    } else if (d_CFEqual(key, d_kCFURLVolumeSupportsCaseSensitiveNamesKey)) {
        result = d_CFRetain(ignores_case(host_path) ? d_kCFBooleanFalse : d_kCFBooleanTrue);
    } else {
        handled = 0;
    }

    free(path);
    if (handled) {
        if (value) *value = result;
        else d_CFRelease(result);
        return 1;
    }

    /* Delegate any remaining NSURL resource keys to Foundation when loaded. */
    dx_class nsurl = dx_objc_lookup_class("NSURL");
    Boolean (*responds)(dx_class, dx_sel) =
        (Boolean (*)(dx_class, dx_sel))dx_registry_lookup("_class_respondsToSelector");
    void (*msg)(void) = (void (*)(void))dx_registry_lookup("_objc_msgSend");
    dx_sel sel = dx_sel_register("getResourceValue:forKey:error:");
    if (nsurl && responds && msg && responds(nsurl, sel)) {
        void *ns_val = NULL, *ns_err = NULL;
        Boolean ok = ((Boolean (*)(void *, dx_sel, void **, void *, void **))msg)(
            (void *)url, sel, &ns_val, (void *)key, &ns_err);
        if (ok && value && ns_val) *value = d_CFRetain(ns_val);
        if (!ok && error && ns_err) *error = d_CFRetain(ns_err);
        return ok;
    }
    return 1;
}
DX_FN(CFURLCopyResourcePropertyForKey);

/* Keys that have no value for this file are left out. */
static struct cf_dict *d_CFURLCopyResourcePropertiesForKeys(const struct cf_url *url, const struct cf_array *keys,
                                                            const void **error) {
    if (error) *error = NULL;
    CFIndex wanted = keys ? d_CFArrayGetCount(keys) : 0, found = 0;
    const void **names = calloc((size_t)wanted * 2 + 1, sizeof *names), **values = names + wanted;
    if (!names) return NULL;
    Boolean ok = 1;
    for (CFIndex i = 0; ok && i < wanted; i++) {
        names[found] = d_CFArrayGetValueAtIndex(keys, i);
        ok = d_CFURLCopyResourcePropertyForKey(url, names[found], &values[found], error);
        if (ok && values[found]) found++;
    }
    struct cf_dict *result = ok ? d_CFDictionaryCreate(NULL, names, values, found, &d_kCFTypeDictionaryKeyCallBacks,
                                                       &d_kCFTypeDictionaryValueCallBacks) : NULL;
    while (found) d_CFRelease(values[--found]);
    free(names);
    return result;
}
DX_FN(CFURLCopyResourcePropertiesForKeys);

static struct cf_string *d_CFURLCopyLastPathComponent(const struct cf_url *url) {
    char *path = url_path(url, 0);
    if (!path) return NULL;
    size_t len = strlen(path);
    while (len > 1 && path[len - 1] == '/') path[--len] = 0;
    const char *slash = strrchr(path, '/');
    const char *last = (slash && slash[1]) ? slash + 1 : path;
    struct cf_string *s = d_CFStringCreateWithCString(NULL, last, CF_UTF8);
    free(path);
    return s;
}
DX_FN(CFURLCopyLastPathComponent);

static struct cf_url *d_CFURLCreateCopyAppendingPathComponent(const void *allocator, const struct cf_url *url,
                                                              const struct cf_string *component, Boolean isDirectory) {
    char *base = url_path(url, 0);
    if (!base) return NULL;
    component = CF_STR(component);
    char comp[1024] = {0};
    if (component) d_CFStringGetCString(component, comp, sizeof comp, CF_UTF8);
    size_t bl = strlen(base);
    while (bl > 1 && base[bl - 1] == '/') base[--bl] = 0;
    size_t need = bl + 1 + strlen(comp) + 2;
    char *joined = malloc(need);
    if (!joined) { free(base); return NULL; }
    snprintf(joined, need, "%s%s%s", base, (bl == 1 && base[0] == '/') ? "" : "/", comp);
    free(base);
    struct cf_string *s = d_CFStringCreateWithCString(allocator, joined, CF_UTF8);
    free(joined);
    if (!s) return NULL;
    struct cf_url *u = d_CFURLCreateWithFileSystemPath(allocator, s, 0, isDirectory);
    d_CFRelease(s);
    return u;
}
DX_FN(CFURLCreateCopyAppendingPathComponent);

static struct cf_url *d_CFURLCreateCopyDeletingLastPathComponent(const void *allocator, const struct cf_url *url) {
    char *base = url_path(url, 0);
    if (!base) return NULL;
    size_t bl = strlen(base);
    while (bl > 1 && base[bl - 1] == '/') base[--bl] = 0;
    char *slash = strrchr(base, '/');
    if (slash) {
        if (slash == base) slash[1] = 0;
        else *slash = 0;
    }
    struct cf_string *s = d_CFStringCreateWithCString(allocator, base, CF_UTF8);
    free(base);
    if (!s) return NULL;
    struct cf_url *u = d_CFURLCreateWithFileSystemPath(allocator, s, 0, 1);
    d_CFRelease(s);
    return u;
}
DX_FN(CFURLCreateCopyDeletingLastPathComponent);

static Boolean d_CFURLResourceIsReachable(const struct cf_url *url, const void **error) {
    if (error) *error = NULL;
    char *path = url_path(url, 0);
    if (!path) return 0;
    Boolean ok = access(path, F_OK) == 0;
    free(path);
    return ok;
}
DX_FN(CFURLResourceIsReachable);

static struct cf_url *d_CFURLCreateFilePathURL(const void *allocator, const struct cf_url *url, const void **error) {
    (void)allocator;
    if (error) *error = NULL;
    return url ? (struct cf_url *)d_CFRetain(url) : NULL;
}
DX_FN(CFURLCreateFilePathURL);

static struct cf_url *d_CFURLCreateFileReferenceURL(const void *allocator, const struct cf_url *url, const void **error) {
    (void)allocator;
    if (error) *error = NULL;
    return url ? (struct cf_url *)d_CFRetain(url) : NULL;
}
DX_FN(CFURLCreateFileReferenceURL);

/* The alert is AppKit's (frameworks/AppKit/HITheme.m), which a program that
 * only asks for one has not loaded. */
static int32_t d_CFUserNotificationDisplayAlert(double timeout, unsigned long flags, const void *icon, const void *sound, const void *strings,
                                                const void *header, const void *message, const void *button, const void *alternate,
                                                const void *other, unsigned long *response) {
    void *(*open)(const char *, int) = (void *(*)(const char *, int))dx_registry_lookup("_dlopen");
    void *(*find)(void *, const char *) = (void *(*)(void *, const char *))dx_registry_lookup("_dlsym");
    void *appkit = open("/System/Library/Frameworks/AppKit.framework/AppKit", 1);
    __typeof__(&d_CFUserNotificationDisplayAlert) show =
        appkit ? (__typeof__(show))find(appkit, "CFUserNotificationDisplayAlert") : NULL;
    if (!show || show == d_CFUserNotificationDisplayAlert) return -1;
    return show(timeout, flags, icon, sound, strings, header, message, button, alternate, other, response);
}
DX_FN(CFUserNotificationDisplayAlert);
