/* CFLocale: identifiers in their BCP-47, POSIX and Apple spellings, the
 * lists of codes, and how a locale writes numbers. */
#define _GNU_SOURCE
#include <ctype.h>
#include <langinfo.h>
#include <locale.h>
#include <pthread.h>
#include <string.h>

#include "locale_ids.h"
#include "../../../frameworks/Foundation/NSNumberLocales.h"
#include "cf_internal.h"

struct cf_locale {
    struct cf_object base;
    struct cf_string *language, *country, *script, *identifier;
    struct cf_dict *values; /* what was asked of it, which lives as long as it does */
};
static pthread_mutex_t values_lock = PTHREAD_MUTEX_INITIALIZER;

static void locale_destroy(void *object) {
    struct cf_locale *locale = object;
    d_CFRelease(locale->language);
    d_CFRelease(locale->country);
    d_CFRelease(locale->script);
    d_CFRelease(locale->identifier);
    d_CFRelease(locale->values);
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
static int locale_parse(const char *raw, char language[9], char script[5], char country[4], const char **rest) {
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
        const char *tag = p + 1;
        size_t len = strcspn(tag, "_-.@");
        if (len == 0 || len == 1) break; /* empty subtag or BCP-47 extension singleton (-u-, -x-, -t-) */
        if (!script[0] && !country[0] && len == 4 && locale_all_alpha(tag, len)) {
            script[0] = (char)toupper((unsigned char)tag[0]);
            for (size_t i = 1; i < 4; i++) script[i] = (char)tolower((unsigned char)tag[i]);
            script[4] = '\0';
        } else if (!country[0] && len == 2 && locale_all_alpha(tag, len)) {
            country[0] = (char)toupper((unsigned char)tag[0]);
            country[1] = (char)toupper((unsigned char)tag[1]);
            country[2] = '\0';
        } else if (!country[0] && len == 3 && locale_all_digit(tag, len)) {
            memcpy(country, tag, 3);
            country[3] = '\0';
        } else {
            break;
        }
        p = tag + len;
    }

    if (rest) *rest = p;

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
                                      const char *script, const char *country, const char *rest) {
    char identifier[256];
    if (*language && *script && *country)
        snprintf(identifier, sizeof identifier, "%s_%s_%s", language, script, country);
    else if (*language && *script)
        snprintf(identifier, sizeof identifier, "%s_%s", language, script);
    else if (*language && *country)
        snprintf(identifier, sizeof identifier, "%s_%s", language, country);
    else
        snprintf(identifier, sizeof identifier, "%s", language);
    /* what follows: a variant, and keywords ("en_US_POSIX@calendar=japanese") */
    size_t at = strlen(identifier);
    const char *keywords = rest ? strchr(rest, '@') : NULL;
    size_t variant = rest ? strcspn(rest, ".@") : 0;
    if (variant > 1 && rest[0] == '_' && variant < 64) {
        if (!*country && rest[1] != '_') identifier[at++] = '_';
        for (size_t i = 0; i < variant; i++) identifier[at++] = (char)toupper((unsigned char)rest[i]);
        identifier[at] = '\0';
    }
    if (keywords && strchr(keywords, '=')) snprintf(identifier + at, sizeof identifier - at, "%s", keywords);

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
    system_locale = locale_build(NULL, "", "", "", NULL);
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
    const char *rest = NULL;
    if (!locale_parse(raw, language, script, country, &rest))
        return locale_build(allocator, "", "", "", NULL);
    return locale_build(allocator, language, script, country, rest);
}
DX_FN(CFLocaleCreate);
/* A locale never changes. */
static const void *d_CFLocaleCreateCopy(const void *allocator, const struct cf_locale *locale) { return d_CFRetain(locale); }
DX_FN(CFLocaleCreateCopy);

static struct cf_locale *d_CFLocaleCopyCurrent(void) {
    const char *env = getenv("LC_ALL");
    if (!env || !*env) env = getenv("LC_MESSAGES");
    if (!env || !*env) env = getenv("LANG");
    char language[9], script[5], country[4];
    if (!locale_parse(env, language, script, country, NULL)) {
        memcpy(language, "en", 3);
        script[0] = '\0';
        memcpy(country, "US", 3);
    }
    return locale_build(NULL, language, script, country, NULL);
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

/* How the locale writes numbers and money for a program without Foundation;
 * the currency comes from the host's description of the locale, when that is
 * installed. */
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
    struct cf_locale *keeper = (struct cf_locale *)locale;
    pthread_mutex_lock(&values_lock);
    const void *value = locale->values ? d_CFDictionaryGetValue(locale->values, key) : NULL;
    pthread_mutex_unlock(&values_lock);
    if (value) return value;
    value = cf_locale_value(locale->identifier, key);
    if (!value) return locale_convention(locale, key);
    pthread_mutex_lock(&values_lock);
    if (!keeper->values)
        keeper->values = d_CFDictionaryCreateMutable(NULL, 0, &d_kCFTypeDictionaryKeyCallBacks, &d_kCFTypeDictionaryValueCallBacks);
    if (!d_CFDictionaryGetValue(keeper->values, key)) d_CFDictionarySetValue(keeper->values, key, value);
    value = d_CFDictionaryGetValue(keeper->values, key);
    pthread_mutex_unlock(&values_lock);
    return value;
}
DX_FN(CFLocaleGetValue);

static struct cf_string *d_CFLocaleCreateCanonicalLanguageIdentifierFromString(const void *allocator, const struct cf_string *ident) {
    const char *raw = d_CFStringGetCStringPtr(CF_STR(ident), CF_UTF8);
    char language[9], script[5], country[4], out[32];
    if (!raw) return NULL;
    if (!locale_parse(raw, language, script, country, NULL)) return d_CFStringCreateCopy(allocator, CF_STR(ident));
    snprintf(out, sizeof out, "%s%s%s%s%s", language, *script ? "-" : "", script, *country ? "-" : "", country);
    return d_CFStringCreateWithCString(allocator, out, CF_UTF8);
}
DX_FN(CFLocaleCreateCanonicalLanguageIdentifierFromString);
