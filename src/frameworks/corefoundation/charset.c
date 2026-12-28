/* CFCharacterSet is NSCharacterSet under another name: questions about a set
 * go to its Objective-C methods. */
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

static Boolean d_CFCharacterSetIsLongCharacterMember(const void *set, uint32_t character) {
    return character <= 0x10ffff && ask(set, "longCharacterIsMember:", character);
}
DX_FN(CFCharacterSetIsLongCharacterMember);
