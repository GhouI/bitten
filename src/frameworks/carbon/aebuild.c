/* AEBuild: Apple events and descriptors written as text,
 *     '----':'obj '{want:type(prop), form:prop, seld:type(@), from:null()}
 * and the object specifiers and tests CreateObjSpecifier and its like make.
 * Values are whole numbers, four character codes, "text" in curly or
 * straight quotes, «hexadecimal», [lists] and {records}; a type before
 * parentheses or a record converts it, and @ takes the next argument. */
#include <ctype.h>
#include <stdarg.h>
#include <stdlib.h>
#include <string.h>

#include "aedesc.h"

enum { errAEBuildSyntaxError = -1740 };
enum { BAD_TOKEN = 1, BAD_EOF, NO_EOF, BAD_NEGATIVE, MISSING_QUOTE, BAD_HEX, ODD_HEX, NO_CLOSE_HEX, UNCOERCED_HEX, NO_CLOSE_STRING, BAD_DESC,
       BAD_DATA, NO_CLOSE_PAREN, NO_CLOSE_BRACKET, NO_CLOSE_BRACE, NO_KEY, NO_COLON, COERCED_LIST, UNCOERCED_DOUBLE_AT }; /* aeBuildSyntax... */
struct build_error { uint32_t code, position; };
struct source { const char *start, *at; va_list *arguments; struct build_error error; };

static OSErr wrong(struct source *s, uint32_t code) {
    if (!s->error.code) s->error = (struct build_error){code, (uint32_t)(s->at - s->start)};
    return errAEBuildSyntaxError;
}
static char next(struct source *s) {
    while (isspace((unsigned char)*s->at)) s->at++;
    return *s->at;
}
static bool take(struct source *s, char c) {
    if (next(s) != c) return false;
    s->at++;
    return true;
}
/* A mark that Mac Roman has as one byte and UTF-8 as more. */
static bool take_mark(struct source *s, char roman, const char *utf8) {
    next(s);
    size_t n = strlen(utf8);
    if (!strncmp(s->at, utf8, n)) s->at += n;
    else if (*s->at == roman) s->at++;
    else return false;
    return true;
}
static uint32_t four(const char *p, size_t n) {
    char c[4] = {' ', ' ', ' ', ' '};
    memcpy(c, p, n < 4 ? n : 4);
    return FOUR(c);
}
static bool in_word(char c) { return isalnum((unsigned char)c) || (c && strchr("-_*#$%^&?/\\|<>.!=+", c)); }
static OSErr code(struct source *s, uint32_t *out) {
    char c = next(s);
    const char *from = s->at;
    if (c == '\'') {
        const char *end = strchr(++from, '\'');
        if (!end) return wrong(s, MISSING_QUOTE);
        *out = four(from, (size_t)(end - from));
        s->at = end + 1;
        return noErr;
    }
    while (in_word(*s->at)) s->at++;
    if (s->at == from) return wrong(s, c ? BAD_TOKEN : BAD_EOF);
    *out = four(from, (size_t)(s->at - from));
    return noErr;
}

/* The next argument as a type takes it. */
static OSErr argument(struct source *s, uint32_t type, struct ae_desc *out) {
    va_list *a = s->arguments;
    if (take(s, '@')) {                                     /* @@: a handle's contents */
        const struct handle *held = va_arg(*a, const struct handle *);
        return d_AECreateDesc(type, held ? held->block : NULL, held ? held->size : 0, out);
    }
    if (type == FOUR("bool")) { uint8_t v = va_arg(*a, int) != 0; return d_AECreateDesc(type, &v, 1, out); }
    if (type == FOUR("shor")) { int16_t v = (int16_t)va_arg(*a, int); return d_AECreateDesc(type, &v, 2, out); }
    if (type == FOUR("long") || type == FOUR("magn") || type == FOUR("type") || type == FOUR("enum") || type == FOUR("prop") || type == FOUR("keyw")) {
        uint32_t v = va_arg(*a, uint32_t);
        return d_AECreateDesc(type, &v, 4, out);
    }
    if (type == FOUR("sing")) { float v = (float)va_arg(*a, double); return d_AECreateDesc(type, &v, 4, out); }
    if (type == FOUR("doub")) { double v = va_arg(*a, double); return d_AECreateDesc(type, &v, 8, out); }
    if (type == FOUR("TEXT")) { const char *v = va_arg(*a, const char *); return d_AECreateDesc(type, v, v ? (CFIndex)strlen(v) : 0, out); }
    CFIndex size = va_arg(*a, CFIndex);
    return d_AECreateDesc(type, va_arg(*a, const void *), size, out);
}

static OSErr value(struct source *s, struct ae_desc *out);
static OSErr hexadecimal(struct source *s, uint32_t type, struct ae_desc *out) {
    uint8_t *bytes = malloc(strlen(s->at) / 2 + 1);
    CFIndex digits = 0;
    if (!bytes) return memFullErr;
    OSErr error = noErr;
    while (!error && !take_mark(s, (char)0xc8, "\u00bb")) {
        char c = *s->at;
        if (!isxdigit((unsigned char)c)) { error = wrong(s, c ? BAD_HEX : NO_CLOSE_HEX); break; }
        uint8_t v = (uint8_t)(isdigit((unsigned char)c) ? c - '0' : (c | 32) - 'a' + 10);
        bytes[digits / 2] = digits % 2 ? (uint8_t)(bytes[digits / 2] << 4 | v) : v;
        digits++;
        s->at++;
    }
    if (!error && digits % 2) error = wrong(s, ODD_HEX);
    if (!error) error = d_AECreateDesc(type, bytes, digits / 2, out);
    free(bytes);
    return error;
}
static OSErr members(struct source *s, bool record, struct ae_desc *out) {
    char close = record ? '}' : ']';
    OSErr error = d_AECreateDesc(FOUR(record ? "reco" : "list"), NULL, 0, out);
    if (error || take(s, close)) return error;
    do {
        struct ae_desc item;
        uint32_t key = 0;
        if (record && (error = code(s, &key))) { s->error.code = NO_KEY; break; }
        if (record && !take(s, ':')) { error = wrong(s, NO_COLON); break; }
        if ((error = value(s, &item))) break;
        error = record ? d_AEPutParamDesc(out, key, &item) : d_AEPutDesc(out, 0, &item);
        d_AEDisposeDesc(&item);
    } while (!error && take(s, ','));
    if (!error && !take(s, close)) error = wrong(s, record ? NO_CLOSE_BRACE : NO_CLOSE_BRACKET);
    if (error) d_AEDisposeDesc(out);
    return error;
}
static OSErr value(struct source *s, struct ae_desc *out) {
    char c = next(s);
    d_AEInitializeDesc(out);
    if (take(s, '[')) return members(s, false, out);
    if (take(s, '{')) return members(s, true, out);
    if (take(s, '@')) {                                     /* with no type before it, a descriptor */
        if (*s->at == '@') return wrong(s, UNCOERCED_DOUBLE_AT);
        const struct ae_desc *given = va_arg(*s->arguments, const struct ae_desc *);
        return given ? d_AEDuplicateDesc(given, out) : paramErr;
    }
    if (take_mark(s, (char)0xc7, "\u00ab")) return wrong(s, UNCOERCED_HEX);
    bool straight = c == '"';
    if (take_mark(s, (char)0xd2, "\u201c") || take(s, '"')) {
        const char *from = s->at, *end = straight ? strchr(from, '"') : strstr(from, "\u201d");
        size_t mark = straight ? 1 : 3;
        if (!end && !straight) end = strchr(from, 0xd3), mark = 1;
        if (!end) return wrong(s, NO_CLOSE_STRING);
        s->at = end + mark;
        return d_AECreateDesc(FOUR("TEXT"), from, end - from, out);
    }
    if (isdigit((unsigned char)c) || c == '-') {
        char *end;
        if (c == '-' && !isdigit((unsigned char)s->at[1])) return wrong(s, BAD_NEGATIVE);
        int32_t v = (int32_t)strtol(s->at, &end, 10);
        s->at = end;
        return d_AECreateDesc(FOUR("long"), &v, 4, out);
    }
    uint32_t type;
    OSErr error = code(s, &type);
    if (error) return error;
    if (take(s, '{')) {
        if (!(error = members(s, true, out))) out->type = type;
        return error;
    }
    if (!take(s, '(')) return d_AECreateDesc(FOUR("enum"), &type, 4, out);
    if (take(s, ')')) return d_AECreateDesc(type, NULL, 0, out);
    if (take(s, '@')) error = argument(s, type, out);
    else if (take_mark(s, (char)0xc7, "\u00ab")) error = hexadecimal(s, type, out);
    else {
        struct ae_desc from;
        if ((error = value(s, &from))) return error;
        if (from.type == FOUR("enum") && (type == FOUR("type") || type == FOUR("prop") || type == FOUR("keyw"))) *out = from, out->type = type;
        else error = d_AECoerceDesc(&from, type, out), d_AEDisposeDesc(&from);
    }
    if (!error && !take(s, ')')) { error = wrong(s, NO_CLOSE_PAREN); d_AEDisposeDesc(out); }
    return error;
}
static OSErr finish(struct source *s, OSErr error, struct build_error *told) {
    if (told) *told = s->error;
    return error;
}

static OSErr d_vAEBuildDesc(struct ae_desc *out, struct build_error *told, const char *text, va_list arguments) {
    if (!out || !text) return paramErr;
    va_list copy;
    va_copy(copy, arguments);
    struct source s = {text, text, &copy, {0}};
    OSErr error = value(&s, out);
    if (!error && next(&s)) { error = wrong(&s, NO_EOF); d_AEDisposeDesc(out); }
    va_end(copy);
    return finish(&s, error, told);
}
DX_FN(vAEBuildDesc);
static OSErr d_AEBuildDesc(struct ae_desc *out, struct build_error *told, const char *text, ...) {
    va_list arguments;
    va_start(arguments, text);
    OSErr error = d_vAEBuildDesc(out, told, text, arguments);
    va_end(arguments);
    return error;
}
DX_FN(AEBuildDesc);

/* "key:value, key:value"; ~ marks one the receiver may do without. */
static OSErr d_vAEBuildParameters(struct ae_desc *event, struct build_error *told, const char *text, va_list arguments) {
    if (!event || !text) return paramErr;
    va_list copy;
    va_copy(copy, arguments);
    struct source s = {text, text, &copy, {0}};
    struct ae_desc optional;
    OSErr error = d_AECreateDesc(FOUR("list"), NULL, 0, &optional);
    bool any = false;
    if (next(&s)) do {
        struct ae_desc item;
        uint32_t key;
        bool may = take(&s, '~');
        if ((error = code(&s, &key))) break;
        if (!take(&s, ':')) { error = wrong(&s, NO_COLON); break; }
        if ((error = value(&s, &item))) break;
        error = d_AEPutParamDesc(event, key, &item);
        d_AEDisposeDesc(&item);
        if (!error && may) {
            any = true;
            if (!(error = d_AECreateDesc(FOUR("keyw"), &key, 4, &item))) error = d_AEPutDesc(&optional, 0, &item), d_AEDisposeDesc(&item);
        }
    } while (!error && take(&s, ','));
    if (!error && next(&s)) error = wrong(&s, NO_EOF);
    OSErr (*put_attribute)(struct ae_desc *, uint32_t, const struct ae_desc *) = (OSErr (*)(struct ae_desc *, uint32_t, const struct ae_desc *))dx_registry_lookup("_AEPutAttributeDesc");
    if (!error && any) error = put_attribute(event, FOUR("optk"), &optional);
    d_AEDisposeDesc(&optional);
    va_end(copy);
    return finish(&s, error, told);
}
DX_FN(vAEBuildParameters);
static OSErr d_AEBuildParameters(struct ae_desc *event, struct build_error *told, const char *text, ...) {
    va_list arguments;
    va_start(arguments, text);
    OSErr error = d_vAEBuildParameters(event, told, text, arguments);
    va_end(arguments);
    return error;
}
DX_FN(AEBuildParameters);

static OSErr d_vAEBuildAppleEvent(uint32_t class, uint32_t id, uint32_t address_type, const void *address, CFIndex address_size, int16_t return_id,
                                  int32_t transaction, struct ae_desc *out, struct build_error *told, const char *text, va_list arguments) {
    if (!out) return paramErr;
    struct ae_desc target;
    OSErr error = d_AECreateDesc(address_type, address, address_size, &target);
    if (error) return error;
    error = d_AECreateAppleEvent(class, id, &target, return_id, transaction, out);
    d_AEDisposeDesc(&target);
    if (!error && text) error = d_vAEBuildParameters(out, told, text, arguments);
    else if (told) *told = (struct build_error){0};
    if (error) d_AEDisposeDesc(out);
    return error;
}
DX_FN(vAEBuildAppleEvent);
static OSErr d_AEBuildAppleEvent(uint32_t class, uint32_t id, uint32_t address_type, const void *address, CFIndex address_size, int16_t return_id,
                                 int32_t transaction, struct ae_desc *out, struct build_error *told, const char *text, ...) {
    va_list arguments;
    va_start(arguments, text);
    OSErr error = d_vAEBuildAppleEvent(class, id, address_type, address, address_size, return_id, transaction, out, told, text, arguments);
    va_end(arguments);
    return error;
}
DX_FN(AEBuildAppleEvent);

/* ---- object specifiers, and the tests and ranges in them ---- */

struct part { const char *key; const struct ae_desc *desc; };
static OSErr record_of(uint32_t type, const struct part *parts, int n, struct ae_desc *out) {
    OSErr error = out ? d_AECreateDesc(FOUR("reco"), NULL, 0, out) : paramErr;
    if (error) return error;
    for (int i = 0; i < n && !error; i++) error = parts[i].desc ? d_AEPutParamDesc(out, FOUR(parts[i].key), parts[i].desc) : paramErr;
    if (error) d_AEDisposeDesc(out);
    else out->type = type;
    return error;
}
static OSErr code_desc(const char *type, uint32_t v, struct ae_desc *out) { return d_AECreateDesc(FOUR(type), &v, 4, out); }
static OSErr dispose_after(OSErr error, Boolean dispose, struct ae_desc *a, struct ae_desc *b) {
    if (dispose && a) d_AEDisposeDesc(a);
    if (dispose && b) d_AEDisposeDesc(b);
    return error;
}
static OSErr d_CreateObjSpecifier(uint32_t class, struct ae_desc *container, uint32_t form, struct ae_desc *key, Boolean dispose, struct ae_desc *out) {
    struct ae_desc want, how;
    code_desc("type", class, &want);
    code_desc("enum", form, &how);
    const struct part parts[] = {{"want", &want}, {"form", &how}, {"seld", key}, {"from", container}};
    OSErr error = record_of(FOUR("obj "), parts, 4, out);
    dispose_after(error, 1, &want, &how);
    return dispose_after(error, dispose, container, key);
}
DX_FN(CreateObjSpecifier);
static OSErr d_CreateCompDescriptor(uint32_t compare, struct ae_desc *left, struct ae_desc *right, Boolean dispose, struct ae_desc *out) {
    struct ae_desc how;
    code_desc("enum", compare, &how);
    const struct part parts[] = {{"relo", &how}, {"obj1", left}, {"obj2", right}};
    OSErr error = record_of(FOUR("cmpd"), parts, 3, out);
    d_AEDisposeDesc(&how);
    return dispose_after(error, dispose, left, right);
}
DX_FN(CreateCompDescriptor);
static OSErr d_CreateLogicalDescriptor(struct ae_desc *terms, uint32_t logic, Boolean dispose, struct ae_desc *out) {
    struct ae_desc how;
    code_desc("enum", logic, &how);
    const struct part parts[] = {{"logc", &how}, {"term", terms}};
    OSErr error = record_of(FOUR("logi"), parts, 2, out);
    d_AEDisposeDesc(&how);
    return dispose_after(error, dispose, terms, NULL);
}
DX_FN(CreateLogicalDescriptor);
static OSErr d_CreateRangeDescriptor(struct ae_desc *start, struct ae_desc *stop, Boolean dispose, struct ae_desc *out) {
    const struct part parts[] = {{"star", start}, {"stop", stop}};
    return dispose_after(record_of(FOUR("rang"), parts, 2, out), dispose, start, stop);
}
DX_FN(CreateRangeDescriptor);
static OSErr d_CreateOffsetDescriptor(long offset, struct ae_desc *out) { return code_desc("long", (uint32_t)offset, out); }
DX_FN(CreateOffsetDescriptor);
