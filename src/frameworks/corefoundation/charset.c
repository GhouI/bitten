/* CFCharacterSet is NSCharacterSet under another name: questions about a set
 * go to its Objective-C methods. */
#include "../hostlib/hostlib.h"
#include "cf.h"

extern void *dx_sel_register(const char *name);

static Boolean ask(const void *set, const char *selector, uint32_t character) {
    Boolean (*send)(const void *, void *, uint32_t) = dx_registry_lookup("_objc_msgSend");
    return set && send && send(set, dx_sel_register(selector), character);
}

static Boolean d_CFCharacterSetIsCharacterMember(const void *set, uint16_t character) {
    return ask(set, "characterIsMember:", character);
}
DX_FN(CFCharacterSetIsCharacterMember);

Boolean d_CFCharacterSetIsLongCharacterMember(const void *set, uint32_t character) {
    return character <= 0x10ffff && ask(set, "longCharacterIsMember:", character);
}
DX_FN(CFCharacterSetIsLongCharacterMember);

/* Unicode's general categories, one bit each in ICU's order, from the host's
 * ICU: `add` is told of every range with one of them. No without ICU. */
struct category_search { uint32_t wanted; void (*add)(void *, uint32_t, uint32_t); void *context; };
static signed char category_range(const void *context, int32_t start, int32_t past, int category) {
    const struct category_search *search = context;
    if (search->wanted >> category & 1) search->add(search->context, (uint32_t)start, (uint32_t)past);
    return 1;
}
static Boolean bitten_characters_in_categories(uint32_t wanted, void (*add)(void *, uint32_t, uint32_t), void *context) {
    void (*each)(signed char (*)(const void *, int32_t, int32_t, int), const void *) =
        dx_host_library_symbol("/usr/lib/libicucore.A.dylib", "_u_enumCharTypes");
    if (!each) return 0;
    struct category_search search = {wanted, add, context};
    each(category_range, &search);
    return 1;
}
DX_EXPORT("_bitten_characters_in_categories", bitten_characters_in_categories);
