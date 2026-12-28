/* CoreFoundation language character and line layout directions (BCP-47 / POSIX / ISO 639 & 15924). */
#include <ctype.h>
#include <string.h>

#include "cf.h"

/* Values match Apple's CFLocaleLanguageDirection in CFLocale.h. */
enum {
    dir_unknown = 0,
    dir_ltr = 1,
    dir_rtl = 2,
    dir_top_to_bottom = 3,
    dir_bottom_to_top = 4
};

static int all_alpha(const char *s, size_t n) {
    for (size_t i = 0; i < n; i++)
        if (!isalpha((unsigned char)s[i])) return 0;
    return n > 0;
}

static int all_digit(const char *s, size_t n) {
    for (size_t i = 0; i < n; i++)
        if (!isdigit((unsigned char)s[i])) return 0;
    return n > 0;
}

/* Extract lowercase language subtag and optional TitleCase 4-letter ISO 15924 script subtag. */
static int parse_lang_script(const char *tag, char lang[9], char script[5]) {
    lang[0] = '\0';
    script[0] = '\0';
    if (!tag || !*tag) return 0;

    size_t n = strcspn(tag, "_-.@");
    if (n < 2 || n > 8 || !all_alpha(tag, n)) return 0;
    for (size_t i = 0; i < n; i++) lang[i] = (char)tolower((unsigned char)tag[i]);
    lang[n] = '\0';

    int has_region = 0;
    const char *p = tag + n;
    while (*p == '_' || *p == '-') {
        p++;
        size_t len = strcspn(p, "_-.@");
        if (len == 0 || len == 1) break; /* empty subtag or BCP-47 extension singleton (-u-, -x-, -t-) */
        if (!script[0] && !has_region && len == 4 && all_alpha(p, len)) {
            script[0] = (char)toupper((unsigned char)p[0]);
            for (size_t i = 1; i < 4; i++) script[i] = (char)tolower((unsigned char)p[i]);
            script[4] = '\0';
        } else if (!has_region && ((len == 2 && all_alpha(p, len)) || (len == 3 && all_digit(p, len)))) {
            has_region = 1;
        } else {
            break;
        }
        p += len;
    }
    return 1;
}

static int in_sorted_list(const char *const *list, size_t count, const char *key) {
    size_t lo = 0, hi = count;
    while (lo < hi) {
        size_t mid = lo + (hi - lo) / 2;
        int cmp = strcmp(key, list[mid]);
        if (cmp == 0) return 1;
        if (cmp < 0) hi = mid;
        else lo = mid + 1;
    }
    return 0;
}

static int is_rtl_script(const char *script) {
    /* ISO 15924 right-to-left scripts (sorted). */
    static const char *const rtl_scripts[] = {
        "Adlm", "Arab", "Aran", "Armi", "Avst", "Chrs", "Cprt", "Elym",
        "Gara", "Hatr", "Hebr", "Hung", "Khar", "Lydi", "Mand", "Mani",
        "Mend", "Merc", "Mero", "Narb", "Nbat", "Nkoo", "Orkh", "Ougr",
        "Palm", "Phli", "Phlp", "Phnx", "Prti", "Rohg", "Samr", "Sarb",
        "Sogd", "Sogo", "Syrc", "Syre", "Syrj", "Syrn", "Thaa", "Yezi",
    };
    return in_sorted_list(rtl_scripts, sizeof rtl_scripts / sizeof *rtl_scripts, script);
}

static int is_rtl_language(const char *lang) {
    /* ISO 639-1, 639-2 (T and B), and 639-3 predominantly RTL languages (sorted). */
    static const char *const rtl_langs[] = {
        "aeb", "aii", "ar", "ara", "arc", "arq", "ars", "ary", "arz",
        "bal", "bcc", "bgn", "bgp", "bqi", "brh", "ckb", "cld", "div",
        "dv", "fa", "fas", "glk", "he", "heb", "iw", "ji", "jpr", "jrb",
        "kas", "khw", "ks", "lah", "lrc", "luz", "mid", "mzn", "nqo",
        "pbt", "pbu", "per", "pes", "pnb", "prs", "ps", "pst", "pus",
        "rhg", "sam", "sd", "sdh", "shu", "snd", "syc", "syr", "ug",
        "uig", "ur", "urd", "ydd", "yi", "yid", "yih",
    };
    return in_sorted_list(rtl_langs, sizeof rtl_langs / sizeof *rtl_langs, lang);
}

static CFIndex d_CFLocaleGetLanguageCharacterDirection(const struct cf_string *language) {
    const char *tag = d_CFStringGetCStringPtr(language, CF_UTF8);
    char lang[9], script[5];
    if (!parse_lang_script(tag, lang, script)) return dir_unknown;
    if (script[0]) return is_rtl_script(script) ? dir_rtl : dir_ltr;
    return is_rtl_language(lang) ? dir_rtl : dir_ltr;
}
DX_FN(CFLocaleGetLanguageCharacterDirection);

static CFIndex d_CFLocaleGetLanguageLineDirection(const struct cf_string *language) {
    const char *tag = d_CFStringGetCStringPtr(language, CF_UTF8);
    char lang[9], script[5];
    if (!parse_lang_script(tag, lang, script)) return dir_unknown;
    return dir_top_to_bottom;
}
DX_FN(CFLocaleGetLanguageLineDirection);
