/* CFString formatting. Formats may name objects (%@), whose descriptions
 * Foundation makes, so the work is NSString's; a program that links only
 * CoreFoundation gets Foundation loaded the first time it formats. */
#include <pthread.h>
#include <stdarg.h>

#include "cf.h"
#include "dx_objc.h"

static struct cf_string *(*format_string)(const struct cf_string *format, va_list args);
static pthread_once_t once = PTHREAD_ONCE_INIT;
void cf_load_foundation(void) {
    void *(*load)(const char *, int) = dx_registry_lookup("_dlopen");
    load("/System/Library/Frameworks/Foundation.framework/Versions/C/Foundation", 2);
}
void *cf_foundation_class(const char *name) {
    void *c = dx_objc_lookup_class(name);
    if (c) return c;
    cf_load_foundation();
    return dx_objc_lookup_class(name);
}
void *cf_foundation_function(const char *name) {
    void *f = dx_global_lookup(name);
    if (f) return f;
    cf_load_foundation();
    f = dx_global_lookup(name);
    if (!f) dx_fatal("%s needs Foundation.framework", name);
    return f;
}
static void find_formatter(void) { format_string = cf_foundation_function("_bitten_CFStringFormat"); }

static struct cf_string *d_CFStringCreateWithFormatAndArguments(const void *allocator, const struct cf_dict *options,
                                                                const struct cf_string *format, va_list args) {
    (void)allocator; (void)options;
    pthread_once(&once, find_formatter);
    return format ? format_string(format, args) : NULL;
}
DX_FN(CFStringCreateWithFormatAndArguments);
static struct cf_string *d_CFStringCreateWithFormat(const void *allocator, const struct cf_dict *options,
                                                    const struct cf_string *format, ...) {
    va_list args;
    va_start(args, format);
    struct cf_string *s = d_CFStringCreateWithFormatAndArguments(allocator, options, format, args);
    va_end(args);
    return s;
}
DX_FN(CFStringCreateWithFormat);
static void d_CFStringAppendFormatAndArguments(struct cf_string *s, const struct cf_dict *options,
                                               const struct cf_string *format, va_list args) {
    struct cf_string *text = d_CFStringCreateWithFormatAndArguments(NULL, options, format, args);
    if (!text) return;
    d_CFStringAppend(s, text);
    d_CFRelease(text);
}
DX_FN(CFStringAppendFormatAndArguments);
static void d_CFStringAppendFormat(struct cf_string *s, const struct cf_dict *options, const struct cf_string *format, ...) {
    va_list args;
    va_start(args, format);
    d_CFStringAppendFormatAndArguments(s, options, format, args);
    va_end(args);
}
DX_FN(CFStringAppendFormat);
