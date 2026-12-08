/* CoreFoundation locale orientation, backed by the host ICU when present. */
#include <dlfcn.h>
#include <pthread.h>
#include <string.h>
#include <strings.h>

#include "cf.h"

enum { dir_unknown = 0, dir_ltr = 1, dir_rtl = 2, dir_top_to_bottom = 3,
       dir_bottom_to_top = 4 };
static pthread_once_t locale_icu_once = PTHREAD_ONCE_INIT;
static int32_t (*character_orientation)(const char *, int32_t *);

static void init_locale_icu(void) {
    /* Most distributions version both the shared object and exported names. */
    void *icu = dlopen("libicuuc.so", RTLD_LAZY | RTLD_LOCAL);
    for (int n = 99; n >= 60; n--) {
        char symbol[64];
        snprintf(symbol, sizeof symbol, "uloc_getCharacterOrientation_%d", n);
        if (icu) {
            character_orientation = dlsym(icu, symbol);
            if (character_orientation) return;
        }
        char library[32];
        snprintf(library, sizeof library, "libicuuc.so.%d", n);
        void *version = dlopen(library, RTLD_LAZY | RTLD_LOCAL);
        if (!version) continue;
        character_orientation = dlsym(version, symbol);
        if (!character_orientation) character_orientation = dlsym(version, "uloc_getCharacterOrientation");
        if (character_orientation) return;
        dlclose(version);
    }
    if (icu) {
        character_orientation = dlsym(icu, "uloc_getCharacterOrientation");
        if (!character_orientation) dlclose(icu);
    }
}

static CFIndex d_CFLocaleGetLanguageCharacterDirection(const struct cf_string *language) {
    const char *tag = d_CFStringGetCStringPtr(language, CF_UTF8);
    if (!tag || !*tag) return dir_unknown;
    pthread_once(&locale_icu_once, init_locale_icu);
    if (character_orientation) {
        int32_t error = 0;
        switch (character_orientation(tag, &error)) {
        case 0: if (error <= 0) return dir_ltr; break;
        case 1: if (error <= 0) return dir_rtl; break;
        case 2: if (error <= 0) return dir_top_to_bottom; break;
        case 3: if (error <= 0) return dir_bottom_to_top; break;
        }
    }

    const char *const rtl[] = {
        "ar", "arc", "bgn", "ckb", "dv", "fa", "he", "iw", "ji", "ks", "lrc", "mzn",
        "nqo", "ps", "rhg", "sd", "sdh", "syr", "ug", "ur", "yi"
    };
    size_t len = strcspn(tag, "_-.@");
    if (!len) return dir_unknown;
    for (size_t i = 0; i < sizeof rtl / sizeof *rtl; i++)
        if (len == strlen(rtl[i]) && !strncasecmp(tag, rtl[i], len)) return dir_rtl;
    return dir_ltr;
}
DX_FN(CFLocaleGetLanguageCharacterDirection);
