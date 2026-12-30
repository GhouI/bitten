/* Windows' numbers for locales, which ICU knows; CoreFoundation asks it too. */
#include "../hostlib/hostlib.h"
#include "cf_internal.h"

#define ICU(name) dx_host_library_symbol("/usr/lib/libicucore.A.dylib", "_" name)

static struct cf_string *d_CFLocaleCreateLocaleIdentifierFromWindowsLocaleCode(const void *allocator, uint32_t code) {
    int (*locale)(uint32_t, char *, int, int *) = (int (*)(uint32_t, char *, int, int *))ICU("uloc_getLocaleForLCID");
    char name[128];
    int error = 0, n = locale ? locale(code, name, sizeof name, &error) : 0;
    return n > 0 && error <= 0 && n < (int)sizeof name ? d_CFStringCreateWithCString(allocator, name, CF_UTF8) : NULL;
}
DX_FN(CFLocaleCreateLocaleIdentifierFromWindowsLocaleCode);
static uint32_t d_CFLocaleGetWindowsLocaleCodeFromLocaleIdentifier(const struct cf_string *identifier) {
    uint32_t (*code)(const char *) = (uint32_t (*)(const char *))ICU("uloc_getLCID");
    char name[128];
    return code && d_CFStringGetCString(CF_STR(identifier), name, sizeof name, CF_UTF8) ? code(name) : 0;
}
DX_FN(CFLocaleGetWindowsLocaleCodeFromLocaleIdentifier);
