/* Apple event descriptors as the C Apple Event Manager hands them out: a type
 * code and a private handle, to a copy of the data or, for lists, records and
 * events, to the descriptors they hold. An event a program sends to itself
 * reaches the handlers it installed; there is no other process to send to. */
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "aedesc.h"

enum {
    procNotFound = -600, errAECoercionFail = -1700, errAEDescNotFound = -1701,
    errAEWrongDataType = -1703, errAENotAEDesc = -1704, errAEEventNotHandled = -1708, errAEUnknownAddressType = -1716,
    errAEHandlerNotFound = -1717, errAEIllegalIndex = -1719,
};
#define TYPE_NULL FOUR("null")
#define ANY FOUR("****")
#define LIST FOUR("list")
#define RECORD FOUR("reco")
#define EVENT FOUR("aevt")

_Static_assert(sizeof(struct ae_desc) == 12, "AEDesc");
struct item { uint32_t key; bool attribute; struct ae_desc desc; };          /* an attribute is an event's own: who, what, which */
struct ae_data {
    CFIndex size, count;
    struct item *items;
    uint8_t bytes[];
};

void d_AEInitializeDesc(struct ae_desc *desc) { *desc = (struct ae_desc){TYPE_NULL, NULL}; }
DX_FN(AEInitializeDesc);
static bool holds_items(uint32_t type) { return type == LIST || type == RECORD || type == EVENT; }

OSErr d_AECreateDesc(uint32_t type, const void *bytes, CFIndex size, struct ae_desc *out) {
    if (!out || size < 0 || (size && !bytes)) return paramErr;
    struct ae_data *data = NULL;
    if (type != TYPE_NULL) {
        if (!(data = calloc(1, sizeof *data + (size_t)size))) return memFullErr;
        data->size = size;
        if (size) memcpy(data->bytes, bytes, (size_t)size);
    }
    *out = (struct ae_desc){type, data};
    return noErr;
}
DX_FN(AECreateDesc);
DX_EXPORT("_AECreateDescFromExternalPtr", d_AECreateDesc);

OSErr d_AEDisposeDesc(struct ae_desc *desc) {
    if (!desc) return paramErr;
    for (CFIndex i = 0; desc->data && i < desc->data->count; i++) d_AEDisposeDesc(&desc->data->items[i].desc);
    if (desc->data) free(desc->data->items);
    free(desc->data);
    d_AEInitializeDesc(desc);
    return noErr;
}
DX_FN(AEDisposeDesc);

static OSErr add_item(struct ae_desc *to, uint32_t key, bool attribute, const struct ae_desc *desc);
OSErr d_AEDuplicateDesc(const struct ae_desc *desc, struct ae_desc *out) {
    if (!desc || !out) return paramErr;
    const struct ae_data *d = desc->data;
    struct ae_desc made;
    OSErr error = d_AECreateDesc(desc->type, d ? d->bytes : NULL, d ? d->size : 0, &made);
    for (CFIndex i = 0; d && i < d->count && !error; i++) error = add_item(&made, d->items[i].key, d->items[i].attribute, &d->items[i].desc);
    if (error) d_AEDisposeDesc(&made);
    else *out = made;
    return error;
}
DX_FN(AEDuplicateDesc);

static CFIndex d_AEGetDescDataSize(const struct ae_desc *desc) { return desc && desc->data ? desc->data->size : 0; }
DX_FN(AEGetDescDataSize);

static OSErr d_AEGetDescData(const struct ae_desc *desc, void *out, CFIndex capacity) {
    if (!desc || capacity < 0 || (capacity && !out)) return paramErr;
    CFIndex size = d_AEGetDescDataSize(desc);
    if (size > capacity) size = capacity;
    if (size) memcpy(out, desc->data->bytes, (size_t)size);
    return noErr;
}
DX_FN(AEGetDescData);

static OSErr d_AEReplaceDescData(uint32_t type, const void *bytes, CFIndex size, struct ae_desc *desc) {
    struct ae_desc fresh;
    OSErr error = desc ? d_AECreateDesc(type, bytes, size, &fresh) : paramErr;
    if (error) return error;
    d_AEDisposeDesc(desc);
    *desc = fresh;
    return noErr;
}
DX_FN(AEReplaceDescData);

/* ---- from one type to another ---- */

enum kind { NOT_A_NUMBER, SHORT, LONG, UNSIGNED, WIDE, SINGLE, DOUBLE, TRUTH };
static const struct { const char *code; enum kind kind; uint8_t size; } numbers[] = {
    {"shor", SHORT, 2}, {"long", LONG, 4}, {"magn", UNSIGNED, 4}, {"comp", WIDE, 8}, {"sing", SINGLE, 4}, {"doub", DOUBLE, 8}, {"bool", TRUTH, 1}};
static enum kind kind_of(uint32_t type) {
    for (size_t i = 0; i < sizeof numbers / sizeof *numbers; i++) if (type == FOUR(numbers[i].code)) return numbers[i].kind;
    return NOT_A_NUMBER;
}
static bool read_number(uint32_t type, const uint8_t *p, CFIndex n, double *out, int64_t *whole) {
    union { int16_t s; int32_t l; uint32_t u; int64_t w; float f; double d; uint8_t t; } v = {0};
    enum kind k = kind_of(type);
    if (type == FOUR("true") || type == FOUR("fals")) { *whole = type == FOUR("true"), *out = (double)*whole; return true; }
    if (!k || n != numbers[k - 1].size) return false;
    memcpy(&v, p, (size_t)n);
    if (k == SINGLE || k == DOUBLE) { *out = k == SINGLE ? (double)v.f : v.d; *whole = (int64_t)*out; return true; }
    *whole = k == SHORT ? v.s : k == LONG ? v.l : k == UNSIGNED ? (int64_t)v.u : k == WIDE ? v.w : v.t != 0;
    *out = (double)*whole;
    return true;
}
static OSErr write_number(uint32_t type, double d, int64_t w, struct ae_desc *out) {
    union { int16_t s; int32_t l; uint32_t u; int64_t w; float f; double d; uint8_t t; } v = {0};
    enum kind k = kind_of(type);
    if ((k == SHORT && w != (int16_t)w) || (k == LONG && w != (int32_t)w) || (k == UNSIGNED && w != (uint32_t)w)) return errAECoercionFail;
    switch (k) {
    case SHORT: v.s = (int16_t)w; break;
    case LONG: v.l = (int32_t)w; break;
    case UNSIGNED: v.u = (uint32_t)w; break;
    case WIDE: v.w = w; break;
    case SINGLE: v.f = (float)d; break;
    case DOUBLE: v.d = d; break;
    case TRUTH: v.t = w != 0; break;
    default: return errAECoercionFail;
    }
    return d_AECreateDesc(type, &v, numbers[k - 1].size, out);
}
/* The CFString encoding of a text type. */
static uint32_t encoding_of(uint32_t type) {
    return type == FOUR("TEXT") ? 0 /* Mac Roman */ : type == FOUR("utf8") ? CF_UTF8 : type == FOUR("utxt") ? CF_UTF16LE : ~0u;
}
/* NULL data is a missing one; the answer is a new descriptor. */
static OSErr convert(const struct ae_desc *desc, uint32_t wanted, struct ae_desc *out) {
    if (wanted == ANY || wanted == desc->type || (wanted == RECORD && desc->type == EVENT)) {
        OSErr error = d_AEDuplicateDesc(desc, out);
        if (!error && wanted == RECORD) out->type = RECORD;
        return error;
    }
    const uint8_t *p = desc->data ? desc->data->bytes : NULL;
    CFIndex n = d_AEGetDescDataSize(desc);
    if (wanted == RECORD ? !holds_items(desc->type) && desc->data && desc->data->count
                         : desc->type == RECORD && wanted != LIST && encoding_of(wanted) == ~0u && !kind_of(wanted)) {
        /* a record can go by any type, as an object specifier does, and back */
        OSErr error = d_AEDuplicateDesc(desc, out);
        if (!error) out->type = wanted;
        return error;
    }
    if (wanted == LIST) {                                   /* a list of it alone */
        struct ae_desc list;
        OSErr error = d_AECreateDesc(LIST, NULL, 0, &list);
        if (!error) error = add_item(&list, 0, false, desc);
        if (!error) *out = list;
        return error;
    }
    if ((wanted == FOUR("type") && desc->type == FOUR("enum")) || (wanted == FOUR("enum") && desc->type == FOUR("type"))) return d_AECreateDesc(wanted, p, n, out);
    double d = 0;
    int64_t w = 0;
    bool number = !holds_items(desc->type) && read_number(desc->type, p, n, &d, &w);
    if (number && kind_of(wanted)) return write_number(wanted, d, w, out);
    uint32_t from = encoding_of(desc->type), to = encoding_of(wanted);
    struct cf_string *s = NULL;
    if (from != ~0u) s = d_CFStringCreateWithBytes(NULL, p, n, from, 0);
    else if (number && to != ~0u) {
        char text[40];
        enum kind k = kind_of(desc->type);
        if (k == SINGLE || k == DOUBLE) snprintf(text, sizeof text, "%.15g", d);
        else if (!k || k == TRUTH) snprintf(text, sizeof text, "%s", w ? "true" : "false");
        else snprintf(text, sizeof text, "%lld", (long long)w);
        s = d_CFStringCreateWithCString(NULL, text, CF_UTF8);
    }
    if (!s) return errAECoercionFail;
    OSErr error = errAECoercionFail;
    if (to != ~0u) {
        CFIndex length = d_CFStringGetLength(s), size = 0;
        d_CFStringGetBytes(s, (CFRange){0, length}, to, 0, 0, NULL, 0, &size);
        uint8_t *bytes = malloc((size_t)size + 1);
        if (bytes && d_CFStringGetBytes(s, (CFRange){0, length}, to, 0, 0, bytes, size, &size) == length) error = d_AECreateDesc(wanted, bytes, size, out);
        free(bytes);
    } else if (kind_of(wanted)) {
        char text[64], *end = text;
        if (d_CFStringGetCString(s, text, sizeof text, CF_UTF8)) d = strtod(text, &end);
        if (end != text && !*end) error = write_number(wanted, d, (int64_t)d, out);
    }
    d_CFRelease(s);
    return error;
}
OSErr d_AECoerceDesc(const struct ae_desc *desc, uint32_t wanted, struct ae_desc *out) {
    if (!desc || !out) return paramErr;
    struct ae_desc made;
    OSErr error = convert(desc, wanted, &made);
    if (error) d_AEInitializeDesc(out);
    else *out = made;
    return error;
}
DX_FN(AECoerceDesc);
static OSErr d_AECoercePtr(uint32_t type, const void *bytes, CFIndex size, uint32_t wanted, struct ae_desc *out) {
    struct ae_desc from;
    OSErr error = d_AECreateDesc(type, bytes, size, &from);
    if (!error) error = d_AECoerceDesc(&from, wanted, out), d_AEDisposeDesc(&from);
    return error;
}
DX_FN(AECoercePtr);

/* ---- lists, records and events ---- */

static OSErr put_item(struct ae_desc *to, CFIndex at, uint32_t key, bool attribute, const struct ae_desc *desc) {
    struct ae_desc copy;
    OSErr error = d_AEDuplicateDesc(desc, &copy);
    if (error) return error;
    struct ae_data *d = to->data;
    if (at < d->count) d_AEDisposeDesc(&d->items[at].desc);
    else {
        struct item *more = realloc(d->items, (size_t)(d->count + 1) * sizeof *more);
        if (!more) { d_AEDisposeDesc(&copy); return memFullErr; }
        d->items = more;
        at = d->count++;
    }
    d->items[at] = (struct item){key, attribute, copy};
    return noErr;
}
static OSErr add_item(struct ae_desc *to, uint32_t key, bool attribute, const struct ae_desc *desc) {
    return put_item(to, to->data->count, key, attribute, desc);
}
static CFIndex find(const struct ae_desc *in, uint32_t key, bool attribute) {
    CFIndex i = 0, n = in->data->count;
    while (i < n && (in->data->items[i].key != key || in->data->items[i].attribute != attribute)) i++;
    return i;
}
static OSErr d_AECreateList(const void *common, CFIndex common_size, Boolean record, struct ae_desc *out) {
    return d_AECreateDesc(record ? RECORD : LIST, NULL, 0, out);
}
DX_FN(AECreateList);
static OSErr d_AECountItems(const struct ae_desc *list, long *count) {
    if (!list || !count) return paramErr;
    *count = 0;
    if (!list->data || !(holds_items(list->type) || list->data->count)) return errAEWrongDataType;
    for (CFIndex i = 0; i < list->data->count; i++) *count += !list->data->items[i].attribute;
    return noErr;
}
DX_FN(AECountItems);

static OSErr put_keyed(struct ae_desc *in, uint32_t key, bool attribute, const struct ae_desc *desc) {
    if (!in || !desc) return paramErr;
    if (!in->data || (in->type != EVENT && (attribute || in->type != RECORD))) return errAEWrongDataType;
    return put_item(in, find(in, key, attribute), key, attribute, desc);
}
OSErr d_AEPutParamDesc(struct ae_desc *event, uint32_t key, const struct ae_desc *desc) { return put_keyed(event, key, false, desc); }
DX_FN(AEPutParamDesc);
DX_EXPORT("_AEPutKeyDesc", d_AEPutParamDesc);
static OSErr d_AEPutAttributeDesc(struct ae_desc *event, uint32_t key, const struct ae_desc *desc) { return put_keyed(event, key, true, desc); }
DX_FN(AEPutAttributeDesc);
static OSErr put_bytes(struct ae_desc *in, uint32_t key, bool attribute, uint32_t type, const void *bytes, CFIndex size) {
    struct ae_desc made;
    OSErr error = d_AECreateDesc(type, bytes, size, &made);
    if (!error) error = put_keyed(in, key, attribute, &made), d_AEDisposeDesc(&made);
    return error;
}
OSErr d_AEPutParamPtr(struct ae_desc *event, uint32_t key, uint32_t type, const void *bytes, CFIndex size) { return put_bytes(event, key, false, type, bytes, size); }
DX_FN(AEPutParamPtr);
DX_EXPORT("_AEPutKeyPtr", d_AEPutParamPtr);
static OSErr d_AEPutAttributePtr(struct ae_desc *event, uint32_t key, uint32_t type, const void *bytes, CFIndex size) { return put_bytes(event, key, true, type, bytes, size); }
DX_FN(AEPutAttributePtr);
static OSErr d_AEDeleteParam(struct ae_desc *event, uint32_t key) {
    if (!event || !event->data) return paramErr;
    CFIndex at = find(event, key, false);
    if (at == event->data->count) return errAEDescNotFound;
    d_AEDisposeDesc(&event->data->items[at].desc);
    memmove(event->data->items + at, event->data->items + at + 1, (size_t)(--event->data->count - at) * sizeof(struct item));
    return noErr;
}
DX_FN(AEDeleteParam);
DX_EXPORT("_AEDeleteKeyDesc", d_AEDeleteParam);

static OSErr get_desc(const struct ae_desc *in, uint32_t key, bool attribute, uint32_t wanted, struct ae_desc *out) {
    if (out) d_AEInitializeDesc(out);
    if (!in || !out) return paramErr;
    if (!in->data || !(holds_items(in->type) || in->data->count)) return errAENotAEDesc;
    CFIndex at = find(in, key, attribute);
    return at < in->data->count ? d_AECoerceDesc(&in->data->items[at].desc, wanted, out) : errAEDescNotFound;
}
static OSErr give(struct ae_desc *found, OSErr error, uint32_t *type, void *out, CFIndex capacity, CFIndex *size) {
    if (error) return error;
    if (type) *type = found->type;
    if (size) *size = d_AEGetDescDataSize(found);
    if (out) error = d_AEGetDescData(found, out, capacity);
    d_AEDisposeDesc(found);
    return error;
}
static OSErr d_AEGetParamDesc(const struct ae_desc *event, uint32_t key, uint32_t wanted, struct ae_desc *out) { return get_desc(event, key, false, wanted, out); }
DX_FN(AEGetParamDesc);
DX_EXPORT("_AEGetKeyDesc", d_AEGetParamDesc);
static OSErr d_AEGetAttributeDesc(const struct ae_desc *event, uint32_t key, uint32_t wanted, struct ae_desc *out) { return get_desc(event, key, true, wanted, out); }
DX_FN(AEGetAttributeDesc);
static OSErr d_AEGetParamPtr(const struct ae_desc *event, uint32_t key, uint32_t wanted, uint32_t *type, void *out, CFIndex capacity, CFIndex *size) {
    struct ae_desc found;
    return give(&found, get_desc(event, key, false, wanted, &found), type, out, capacity, size);
}
DX_FN(AEGetParamPtr);
DX_EXPORT("_AEGetKeyPtr", d_AEGetParamPtr);
static OSErr d_AEGetAttributePtr(const struct ae_desc *event, uint32_t key, uint32_t wanted, uint32_t *type, void *out, CFIndex capacity, CFIndex *size) {
    struct ae_desc found;
    return give(&found, get_desc(event, key, true, wanted, &found), type, out, capacity, size);
}
DX_FN(AEGetAttributePtr);

/* By place, from 1. */
static OSErr nth(const struct ae_desc *list, long index, const struct item **out) {
    if (!list || !list->data || !(holds_items(list->type) || list->data->count)) return errAEWrongDataType;
    for (CFIndex i = 0; i < list->data->count; i++)
        if (!list->data->items[i].attribute && --index == 0) { *out = &list->data->items[i]; return noErr; }
    return errAEDescNotFound;
}
static OSErr d_AEGetNthDesc(const struct ae_desc *list, long index, uint32_t wanted, uint32_t *key, struct ae_desc *out) {
    const struct item *found;
    if (out) d_AEInitializeDesc(out);
    OSErr error = out ? nth(list, index, &found) : paramErr;
    if (error) return error;
    if (key) *key = list->type == LIST ? ANY : found->key;
    return d_AECoerceDesc(&found->desc, wanted, out);
}
DX_FN(AEGetNthDesc);
static OSErr d_AEGetNthPtr(const struct ae_desc *list, long index, uint32_t wanted, uint32_t *key, uint32_t *type, void *out, CFIndex capacity, CFIndex *size) {
    struct ae_desc found;
    return give(&found, d_AEGetNthDesc(list, index, wanted, key, &found), type, out, capacity, size);
}
DX_FN(AEGetNthPtr);
/* Place 0, or one past the last, is at the end. */
OSErr d_AEPutDesc(struct ae_desc *list, long index, const struct ae_desc *desc) {
    if (!list || !desc) return paramErr;
    if (!list->data || list->type != LIST) return errAEWrongDataType;
    if (index < 0 || index > list->data->count + 1) return errAEIllegalIndex;
    return put_item(list, index ? index - 1 : list->data->count, 0, false, desc);
}
DX_FN(AEPutDesc);
static OSErr d_AEPutPtr(struct ae_desc *list, long index, uint32_t type, const void *bytes, CFIndex size) {
    struct ae_desc made;
    OSErr error = d_AECreateDesc(type, bytes, size, &made);
    if (!error) error = d_AEPutDesc(list, index, &made), d_AEDisposeDesc(&made);
    return error;
}
DX_FN(AEPutPtr);

OSErr d_AECreateAppleEvent(uint32_t class, uint32_t id, const struct ae_desc *target, int16_t return_id, int32_t transaction, struct ae_desc *out) {
    static int16_t last;
    if (!out) return paramErr;
    struct ae_desc event;
    OSErr error = d_AECreateDesc(EVENT, NULL, 0, &event);
    int32_t answer = return_id == -1 /* kAutoGenerateReturnID */ ? ++last & 0x7fff : return_id;
    if (!error) error = put_bytes(&event, FOUR("evcl"), true, FOUR("type"), &class, 4);
    if (!error) error = put_bytes(&event, FOUR("evid"), true, FOUR("type"), &id, 4);
    if (!error) error = put_bytes(&event, FOUR("rtid"), true, FOUR("long"), &answer, 4);
    if (!error) error = put_bytes(&event, FOUR("tran"), true, FOUR("long"), &transaction, 4);
    if (!error && target) error = put_keyed(&event, FOUR("addr"), true, target);
    if (error) { d_AEDisposeDesc(&event); d_AEInitializeDesc(out); }
    else *out = event;
    return error;
}
DX_FN(AECreateAppleEvent);

/* ---- one built a part at a time ---- */

struct stream { struct ae_desc event; OSErr error; };
static struct stream *d_AEStreamCreateEvent(uint32_t class, uint32_t id, uint32_t target_type, const void *target, CFIndex target_size,
                                            int16_t return_id, int32_t transaction) {
    struct stream *s = calloc(1, sizeof *s);
    struct ae_desc to;
    if (!s) return NULL;
    s->error = d_AECreateDesc(target_type, target, target_size, &to);
    if (!s->error) s->error = d_AECreateAppleEvent(class, id, &to, return_id, transaction, &s->event), d_AEDisposeDesc(&to);
    if (!s->error) return s;
    free(s);
    return NULL;
}
DX_FN(AEStreamCreateEvent);
static int32_t d_AEStreamWriteKeyDesc(struct stream *s, uint32_t key, uint32_t type, const void *bytes, CFIndex size) {
    if (!s) return paramErr;
    if (!s->error) s->error = d_AEPutParamPtr(&s->event, key, type, bytes, size);
    return s->error;
}
DX_FN(AEStreamWriteKeyDesc);
/* Ends it, into a descriptor or, without one, into nothing. */
static int32_t d_AEStreamClose(struct stream *s, struct ae_desc *out) {
    if (!s) return paramErr;
    OSErr error = s->error;
    if (out && !error) *out = s->event;
    else d_AEDisposeDesc(&s->event);
    if (out && error) d_AEInitializeDesc(out);
    free(s);
    return error;
}
DX_FN(AEStreamClose);

/* ---- handlers and sending ---- */

typedef OSErr (*handler_fn)(const struct ae_desc *event, struct ae_desc *reply, void *context);
static struct handler { uint32_t class, id; handler_fn call; void *context; struct handler *next; } *handlers;
static struct handler **handler_for(uint32_t class, uint32_t id) {
    struct handler **at = &handlers;
    while (*at && ((*at)->class != class || (*at)->id != id)) at = &(*at)->next;
    return at;
}
static OSErr d_AEInstallEventHandler(uint32_t class, uint32_t id, handler_fn call, void *context, Boolean system) {
    if (!call) return paramErr;
    struct handler **at = handler_for(class, id);
    if (!*at && !(*at = calloc(1, sizeof **at))) return memFullErr;
    (*at)->class = class, (*at)->id = id, (*at)->call = call, (*at)->context = context;
    return noErr;
}
DX_FN(AEInstallEventHandler);
static OSErr d_AERemoveEventHandler(uint32_t class, uint32_t id, handler_fn call, Boolean system) {
    struct handler **at = handler_for(class, id), *gone = *at;
    if (!gone || (call && gone->call != call)) return errAEHandlerNotFound;
    *at = gone->next;
    free(gone);
    return noErr;
}
DX_FN(AERemoveEventHandler);
static OSErr d_AEGetEventHandler(uint32_t class, uint32_t id, handler_fn *call, void **context, Boolean system) {
    struct handler *h = *handler_for(class, id);
    if (!h) return errAEHandlerNotFound;
    if (call) *call = h->call;
    if (context) *context = h->context;
    return noErr;
}
DX_FN(AEGetEventHandler);

static bool to_ourselves(const struct ae_desc *target) {
    uint32_t word[2] = {0, 0};
    d_AEGetDescData(target, word, sizeof word);
    if (target->type == FOUR("kpid")) return word[0] == (uint32_t)getpid();
    return target->type == FOUR("psn ") && !word[0] && (word[1] == 2 /* kCurrentProcess */ || word[1] == (uint32_t)getpid());
}
static int32_t send_event(const struct ae_desc *event, struct ae_desc *reply) {
    if (reply) d_AEInitializeDesc(reply);
    if (!event) return paramErr;
    if (!event->data || event->type != EVENT) return errAENotAEDesc;
    CFIndex at = find(event, FOUR("addr"), true);
    if (at == event->data->count) return errAEUnknownAddressType;
    if (!to_ourselves(&event->data->items[at].desc)) return procNotFound;
    uint32_t class = 0, id = 0;
    d_AEGetAttributePtr(event, FOUR("evcl"), FOUR("type"), NULL, &class, 4, NULL);
    d_AEGetAttributePtr(event, FOUR("evid"), FOUR("type"), NULL, &id, 4, NULL);
    struct handler *h = *handler_for(class, id);
    if (!h) h = *handler_for(class, ANY);
    if (!h) h = *handler_for(ANY, ANY);
    struct ae_desc answer;
    OSErr error = d_AECreateAppleEvent(FOUR("aevt"), FOUR("ansr"), NULL, 0, 0, &answer);
    if (error) return error;
    int32_t result = h ? h->call(event, &answer, h->context) : errAEEventNotHandled;
    /* what went wrong is said in the answer, unless the handler has */
    if (result && find(&answer, FOUR("errn"), false) == answer.data->count) d_AEPutParamPtr(&answer, FOUR("errn"), FOUR("long"), &result, 4);
    if (reply) *reply = answer;
    else d_AEDisposeDesc(&answer);
    return h ? noErr : errAEEventNotHandled;
}
static int32_t d_AESendMessage(const struct ae_desc *event, struct ae_desc *reply, int32_t mode, long timeout) { return send_event(event, reply); }
DX_FN(AESendMessage);
static OSErr d_AESend(const struct ae_desc *event, struct ae_desc *reply, int32_t mode, int16_t priority, int32_t timeout, void *idle, void *filter) {
    return (OSErr)send_event(event, reply);
}
DX_FN(AESend);

/* No application that takes Apple events is ever running. */
static int32_t d_AEDeterminePermissionToAutomateTarget(const struct ae_desc *target, uint32_t event_class, uint32_t event_id, Boolean ask) {
    return target ? procNotFound : paramErr;
}
DX_FN(AEDeterminePermissionToAutomateTarget);
