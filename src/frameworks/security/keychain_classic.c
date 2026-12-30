/* The older keychain calls, by FourCharCode: passwords for a service or an
 * internet server, and the certificates and keys that other calls find.
 * The login keychain's passwords are the ones of SecItem calls, in the
 * same store; those of a keychain that the program made are here. */
#include <pthread.h>
#include <string.h>

#include "access.h"
#include "keychain.h"

typedef int32_t OSStatus;
enum { ACCOUNT = 'acct', SERVICE = 'svce', LABEL = 'labl', SERVER = 'srvr', DOMAIN = 'sdmn', PATH = 'path', PORT = 'port',
       PROTOCOL = 'ptcl', AUTHENTICATION = 'atyp', NOT_READABLE = -25243 };

struct bytes { uint32_t length; char *data; };
struct field { uint32_t tag; struct bytes value; };
struct item {
    struct cf_object base;
    uint32_t class, count;
    struct field *fields;   /* as they were last read */
    struct bytes secret;    /* of one outside the store; the store is asked each time */
    const void *reference;  /* of one in the store */
    struct item *next;
};
struct wanted { uint32_t count, *tags, *formats; };

static struct item *known; /* those of the store: one object each, as on a Mac */
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;

/* ---- items ---- */

static void wipe(struct bytes *b) {
    if (b->data) explicit_bzero(b->data, b->length);
    free(b->data);
    *b = (struct bytes){0, NULL};
}
static bool set(struct bytes *b, uint32_t length, const void *data) {
    char *copy = malloc((size_t)length + 1);
    if (!copy) return false;
    if (length) memcpy(copy, data, length);
    copy[length] = 0;
    wipe(b);
    *b = (struct bytes){length, copy};
    return true;
}
static struct bytes *field(const struct item *i, uint32_t tag) {
    for (uint32_t k = 0; k < i->count; k++)
        if (i->fields[k].tag == tag) return &i->fields[k].value;
    return NULL;
}
static bool set_field(struct item *i, uint32_t tag, uint32_t length, const void *data) {
    struct bytes *old = field(i, tag);
    if (!old) {
        struct field *more = realloc(i->fields, (i->count + 1) * sizeof *more);
        if (!more) return false;
        i->fields = more;
        more[i->count] = (struct field){tag, {0, NULL}};
        old = &more[i->count++].value;
    }
    return set(old, length, data);
}
static void item_destroy(void *o) {
    struct item *i = o;
    for (uint32_t k = 0; k < i->count; k++) wipe(&i->fields[k].value);
    free(i->fields);
    wipe(&i->secret);
    d_CFRelease(i->reference);
}
static Boolean item_equal(const void *left, const void *right) {
    const struct item *a = left, *b = right;
    return a == b || (a->reference && b->reference && d_CFEqual(a->reference, b->reference));
}
static CFHashCode item_hash(const void *object) {
    const struct item *i = object;
    return i->reference ? d_CFHash(i->reference) : (CFHashCode)(uintptr_t)i;
}
static const struct cf_ops item_ops = {.destroy = item_destroy, .equal = item_equal, .hash = item_hash};
CF_TYPE_ID(SecKeychainItem, CF_SEC_KEYCHAIN_ITEM);

/* ---- the same items as SecItem has them: attributes by name ---- */

/* Text there is text here, but codes are numbers here and their four
 * letters there, and a port is a number of either size. */
static bool is_number(uint32_t tag) { return tag == PORT || tag == 'crtr' || tag == 'type'; }
static const void *value_of(uint32_t tag, uint32_t length, const void *data) {
    uint32_t number = 0;
    if (length <= 4 && data) memcpy(&number, data, length);
    if (is_number(tag)) return d_CFNumberCreate(NULL, 3 /* 32 bits */, &number);
    if (tag == PROTOCOL || tag == AUTHENTICATION) {
        number = __builtin_bswap32(number);
        return d_CFStringCreateWithBytes(NULL, (const uint8_t *)&number, 4, CF_MAC_ROMAN, false);
    }
    static const uint32_t text[] = {ACCOUNT, SERVICE, LABEL, SERVER, DOMAIN, PATH, 'desc', 'icmt'};
    for (size_t i = 0; i < sizeof text / sizeof *text; i++)
        if (text[i] == tag) {
            const void *string = d_CFStringCreateWithBytes(NULL, length ? data : "", length, CF_UTF8, false);
            if (string) return string;
        }
    return d_CFDataCreate(NULL, data, length);
}
static void set_value(struct item *i, uint32_t tag, const void *value) {
    if (!value) return;
    if (sec_is(value, CF_NUMBER)) {
        uint32_t number = 0;
        d_CFNumberGetValue(value, 3, &number);
        set_field(i, tag, sizeof number, &number);
        return;
    }
    struct cf_data *data = sec_is(value, CF_DATA) ? (struct cf_data *)d_CFRetain(value)
                         : sec_is(value, CF_STRING) ? d_CFStringCreateExternalRepresentation(NULL, value, CF_UTF8, 0) : NULL;
    if (!data) return;
    uint32_t length = (uint32_t)d_CFDataGetLength(data), code;
    if ((tag == PROTOCOL || tag == AUTHENTICATION) && length == 4) {
        memcpy(&code, d_CFDataGetBytePtr(data), 4);
        code = __builtin_bswap32(code);
        set_field(i, tag, 4, &code);
    } else set_field(i, tag, length, d_CFDataGetBytePtr(data));
    d_CFRelease(data);
}
static void four(uint32_t tag, char out[5]) {
    tag = __builtin_bswap32(tag);
    memcpy(out, &tag, 4);
    out[4] = 0;
}
static const char *name_of(uint32_t tag, char out[5]) {
    switch (tag) { /* a certificate's have other names there */
    case 'hpky': return "pkhh";
    case 'issu': return "issr";
    case 'snbr': return "slnr";
    default: four(tag, out); return out;
    }
}
struct cf_dict *sec_attribute_query(uint32_t class, const struct attributes *wanted) {
    struct cf_dict *query = sec_dict();
    char name[5];
    four(class, name);
    if (class == (uint32_t)CLASS_CERTIFICATE) strcpy(name, "cert");
    else if (class == CLASS_PRIVATE_KEY || class == CLASS_PUBLIC_KEY) {
        strcpy(name, "keys");
        sec_set(query, "kcls", d___CFStringMakeConstantString(class == CLASS_PRIVATE_KEY ? "1" : "0"));
    }
    sec_set(query, "class", d___CFStringMakeConstantString(name));
    for (uint32_t k = 0; wanted && k < wanted->count; k++) {
        const struct attribute *a = &wanted->list[k];
        const void *value = value_of(a->tag, a->length, a->data);
        sec_set(query, name_of(a->tag, name), value);
        d_CFRelease(value);
    }
    return query;
}
static const uint32_t tags[] = {ACCOUNT, SERVICE, LABEL, SERVER, DOMAIN, PATH, PORT, PROTOCOL, AUTHENTICATION,
                                'desc', 'icmt', 'gena', 'crtr', 'type', 'scrp', 'invi', 'nega', 'cusi', 'prot', 'acls'};
static void take_attributes(struct item *i, const struct cf_dict *from) {
    char name[5];
    for (size_t k = 0; k < sizeof tags / sizeof *tags; k++) set_value(i, tags[k], sec_get(from, name_of(tags[k], name)));
}
static void take_secret(struct item *i, const struct cf_dict *from) {
    const void *secret = sec_get(from, "v_Data");
    if (sec_is(secret, CF_DATA)) set(&i->secret, (uint32_t)d_CFDataGetLength(secret), d_CFDataGetBytePtr(secret));
}
const void *sec_password_from(const struct cf_dict *from) {
    const void *reference = sec_get(from, "v_PersistentRef");
    pthread_mutex_lock(&lock);
    struct item *i = reference ? known : NULL;
    while (i && !d_CFEqual(i->reference, reference)) i = i->next;
    if (i) {
        for (uint32_t k = 0; k < i->count; k++) wipe(&i->fields[k].value);
        i->count = 0;
        d_CFRetain(i);
    } else if ((i = cf_alloc(NULL, sizeof *i, CF_SEC_KEYCHAIN_ITEM, &item_ops))) {
        i->class = d_CFEqual(sec_get(from, "class"), d___CFStringMakeConstantString("inet")) ? CLASS_INTERNET : CLASS_GENERIC;
        if (reference) {
            i->reference = d_CFRetain(reference);
            i->next = known;
            known = (struct item *)d_CFRetain(i);
        } else take_secret(i, from);
    }
    if (i) take_attributes(i, from);
    pthread_mutex_unlock(&lock);
    return i;
}
const void *sec_password_reference(const void *object) {
    return sec_is(object, CF_SEC_KEYCHAIN_ITEM) ? ((const struct item *)object)->reference : NULL;
}
struct cf_dict *sec_password_attributes(const void *object) {
    const struct item *i = object;
    struct cf_dict *all = sec_dict();
    char name[5];
    four(i->class, name);
    sec_set(all, "class", d___CFStringMakeConstantString(name));
    pthread_mutex_lock(&lock);
    for (uint32_t k = 0; k < i->count; k++) {
        const void *value = value_of(i->fields[k].tag, i->fields[k].value.length, i->fields[k].value.data);
        sec_set(all, name_of(i->fields[k].tag, name), value);
        d_CFRelease(value);
    }
    struct cf_data *secret = d_CFDataCreate(NULL, i->secret.data, i->secret.length);
    pthread_mutex_unlock(&lock);
    sec_set(all, "v_Data", secret);
    d_CFRelease(secret);
    return all;
}
void sec_password_change(const void *object, const struct cf_dict *change) {
    struct item *i = (struct item *)object;
    pthread_mutex_lock(&lock);
    take_attributes(i, change);
    take_secret(i, change);
    pthread_mutex_unlock(&lock);
}
bool sec_same_password(const void *left, const void *right) {
    static const uint32_t generic[] = {ACCOUNT, SERVICE, 0}, internet[] = {ACCOUNT, SERVER, DOMAIN, PATH, PORT, PROTOCOL, AUTHENTICATION, 0};
    const struct item *a = left, *b = right;
    if (!sec_is(a, CF_SEC_KEYCHAIN_ITEM) || !sec_is(b, CF_SEC_KEYCHAIN_ITEM) || a->class != b->class) return false;
    for (const uint32_t *tag = a->class == CLASS_INTERNET ? internet : generic; *tag; tag++) {
        const struct bytes *x = field(a, *tag), *y = field(b, *tag);
        if (!x != !y || (x && (x->length != y->length || memcmp(x->data, y->data, x->length)))) return false;
    }
    return true;
}

/* ---- finding and adding passwords ---- */

static OSStatus hand_out(const void *secret, uint32_t *length, void **data) {
    uint32_t size = sec_is(secret, CF_DATA) ? (uint32_t)d_CFDataGetLength(secret) : 0;
    if (length) *length = size;
    if (!data) return 0;
    struct bytes copy = {0, NULL};
    if (!set(&copy, size, size ? d_CFDataGetBytePtr(secret) : NULL)) return SEC_ALLOCATE;
    *data = copy.data;
    return 0;
}
static OSStatus find(const void *where, uint32_t class, const struct attributes *wanted, uint32_t *length, void **data, struct item **found) {
    if (length) *length = 0;
    if (data) *data = NULL;
    if (found) *found = NULL;
    struct cf_dict *query = sec_attribute_query(class, wanted);
    sec_set(query, "m_SearchList", where);
    struct cf_array *all;
    OSStatus status = sec_items(query, true, &all);
    const struct cf_dict *first = !status && d_CFArrayGetCount(all) ? d_CFArrayGetValueAtIndex(all, 0) : NULL;
    if (!status && first && (length || data)) status = sec_item_allows(first, NULL, "ACLAuthorizationDecrypt");
    if (!status) status = first ? hand_out(sec_get(first, "v_Data"), length, data) : SEC_ITEM_NOT_FOUND;
    if (!status && found) *found = (struct item *)d_CFRetain(sec_get(first, "v_Ref"));
    d_CFRelease(all);
    d_CFRelease(query);
    return status;
}
static OSStatus add(const void *keychain, uint32_t class, const struct attributes *given, const struct attribute *label, uint32_t length,
                    const void *data, struct item **added) {
    if (added) *added = NULL;
    if (length && !data) return SEC_PARAM;
    for (uint32_t k = 0; k < given->count; k++)
        if (given->list[k].length && !given->list[k].data) return SEC_PARAM;
    struct cf_dict *item = sec_attribute_query(class, given);
    const void *name = value_of(LABEL, label->length, label->data), *reference = NULL, *object = NULL;
    struct cf_data *secret = d_CFDataCreate(NULL, data, length);
    sec_set(item, "labl", name);
    sec_set(item, "v_Data", secret);
    struct sec_keychain *target = sec_target(keychain);
    OSStatus status;
    if (target->login) {
        sec_set(item, "r_PersistentRef", d_kCFBooleanTrue);
        status = d_SecItemAdd(item, &reference);
        sec_set(item, "v_PersistentRef", reference);
        if (!status && added) object = sec_password_from(item);
    } else {
        object = sec_password_from(item);
        status = object ? sec_keychain_put(target, object) : SEC_ALLOCATE;
    }
    if (!status && added) *added = (struct item *)d_CFRetain(object);
    d_CFRelease(object);
    d_CFRelease(reference);
    d_CFRelease(secret);
    d_CFRelease(name);
    d_CFRelease(item);
    return status;
}

/* Nothing given for a service or an account matches any. */
static OSStatus d_SecKeychainFindGenericPassword(const void *keychains, uint32_t service_length, const char *service, uint32_t account_length,
                                                 const char *account, uint32_t *length, void **data, struct item **found) {
    struct attribute list[2];
    struct attributes wanted = {0, list};
    if (service) list[wanted.count++] = (struct attribute){SERVICE, service_length, (void *)service};
    if (account) list[wanted.count++] = (struct attribute){ACCOUNT, account_length, (void *)account};
    return find(keychains, CLASS_GENERIC, &wanted, length, data, found);
}
DX_FN(SecKeychainFindGenericPassword);
static OSStatus d_SecKeychainAddGenericPassword(const void *keychain, uint32_t service_length, const char *service, uint32_t account_length,
                                                const char *account, uint32_t length, const void *data, struct item **added) {
    struct attribute list[] = {{SERVICE, service_length, (void *)service}, {ACCOUNT, account_length, (void *)account}};
    return add(keychain, CLASS_GENERIC, &(struct attributes){2, list}, &list[0], length, data, added);
}
DX_FN(SecKeychainAddGenericPassword);

struct internet { struct attribute list[7]; struct attributes all; uint32_t port, protocol, authentication; };
static void put(struct internet *to, uint32_t tag, uint32_t length, const void *data) {
    if (length && data) to->list[to->all.count++] = (struct attribute){tag, length, (void *)data};
}
/* Whatever is empty or zero is not asked for, and not kept. */
#define INTERNET_ARGUMENTS                                                                                                        \
    uint32_t server_length, const char *server, uint32_t domain_length, const char *domain, uint32_t account_length,              \
        const char *account, uint32_t path_length, const char *path, uint16_t port, uint32_t protocol, uint32_t authentication
#define INTERNET(name)                                                                                                            \
    struct internet name = {.all = {0, name.list}, .port = port, .protocol = protocol, .authentication = authentication};         \
    put(&name, SERVER, server_length, server);                                                                                    \
    put(&name, DOMAIN, domain_length, domain);                                                                                    \
    put(&name, ACCOUNT, account_length, account);                                                                                 \
    put(&name, PATH, path_length, path);                                                                                          \
    put(&name, PORT, port ? 4 : 0, &name.port);                                                                                   \
    put(&name, PROTOCOL, protocol ? 4 : 0, &name.protocol);                                                                       \
    put(&name, AUTHENTICATION, authentication ? 4 : 0, &name.authentication);
static OSStatus d_SecKeychainFindInternetPassword(const void *keychains, INTERNET_ARGUMENTS, uint32_t *length, void **data, struct item **found) {
    INTERNET(wanted)
    return find(keychains, CLASS_INTERNET, &wanted.all, length, data, found);
}
DX_FN(SecKeychainFindInternetPassword);
static OSStatus d_SecKeychainAddInternetPassword(const void *keychain, INTERNET_ARGUMENTS, uint32_t length, const void *data, struct item **added) {
    INTERNET(given)
    if (!server_length || !server) return SEC_PARAM;
    return add(keychain, CLASS_INTERNET, &given.all, &(struct attribute){LABEL, server_length, (void *)server}, length, data, added);
}
DX_FN(SecKeychainAddInternetPassword);

/* ---- an item: a password, a certificate or a key ---- */

static struct cf_dict *query_for(const void *object) {
    struct cf_dict *query = sec_dict();
    const void *reference = sec_password_reference(object);
    sec_set(query, reference ? "v_PersistentRef" : "v_Ref", reference ? reference : object);
    return query;
}
static bool is_credential(const void *object) { return sec_is(object, CF_SEC_CERTIFICATE) || sec_is(object, CF_SEC_KEY); }
static struct cf_string **label_of(const void *object) {
    return sec_is(object, CF_SEC_KEY) ? &((struct sec_key *)object)->label : &((struct sec_certificate *)object)->label;
}
/* A password as it is now, or an error when it is no longer in a keychain. */
static OSStatus current(const void *object, struct cf_dict **out) {
    *out = NULL;
    if (!sec_password_reference(object)) {
        if (sec_keychain_holds(object)) *out = sec_password_attributes(object);
        return *out ? 0 : SEC_ITEM_NOT_FOUND;
    }
    struct cf_dict *query = query_for(object);
    struct cf_array *all;
    OSStatus status = sec_items(query, true, &all); /* which brings `object` up to date */
    if (!status && !d_CFArrayGetCount(all)) status = SEC_ITEM_NOT_FOUND;
    if (!status) *out = (struct cf_dict *)d_CFRetain(d_CFArrayGetValueAtIndex(all, 0));
    d_CFRelease(all);
    d_CFRelease(query);
    return status;
}

int32_t sec_item_now(const void *object, struct cf_dict **out) {
    if (!is_credential(object)) return current(object, out);
    struct cf_dict *query = query_for(object);
    struct cf_array *all;
    int32_t status = sec_found_by(query, &all);
    if (!status && !d_CFArrayGetCount(all)) status = SEC_ITEM_NOT_FOUND;
    *out = status ? NULL : (struct cf_dict *)d_CFRetain(d_CFArrayGetValueAtIndex(all, 0));
    d_CFRelease(all);
    d_CFRelease(query);
    return status;
}
int32_t sec_item_change(const void *object, const struct cf_dict *change) {
    struct cf_dict *query = query_for(object);
    int32_t status = d_SecItemUpdate(query, change);
    d_CFRelease(query);
    if (!status && sec_is(object, CF_SEC_KEY) && sec_get(change, "acls")) {
        struct cf_data *access = sec_access_data(sec_get(change, "acls"));
        sec_key_set_access(object, access);
        d_CFRelease(access);
    }
    return status;
}

static OSStatus d_SecKeychainItemModifyContent(void *object, const struct attributes *attributes, uint32_t length, const void *data) {
    if (!object || (length && !data)) return object ? SEC_PARAM : INVALID_ITEM;
    bool password = sec_is(object, CF_SEC_KEYCHAIN_ITEM);
    if (!password && !is_credential(object)) return INVALID_ITEM;
    if (!password && data) return SEC_PARAM;
    struct cf_dict *change = sec_attribute_query(CLASS_GENERIC, attributes), *query = NULL;
    d_CFDictionaryRemoveValue(change, d___CFStringMakeConstantString("class"));
    struct cf_data *secret = data ? d_CFDataCreate(NULL, data, length) : NULL;
    sec_set(change, "v_Data", secret);
    OSStatus status = 0;
    if (password && !sec_password_reference(object)) {
        if (sec_keychain_holds(object)) sec_password_change(object, change);
        else status = SEC_ITEM_NOT_FOUND;
    } else status = d_SecItemUpdate(query = query_for(object), change);
    for (uint32_t k = 0; !status && !password && attributes && k < attributes->count; k++) {
        if (attributes->list[k].tag != LABEL) continue;
        struct cf_string **label = label_of(object);
        d_CFRelease(*label);
        *label = (struct cf_string *)value_of(LABEL, attributes->list[k].length, attributes->list[k].data);
    }
    d_CFRelease(secret);
    d_CFRelease(change);
    d_CFRelease(query);
    return status;
}
DX_FN(SecKeychainItemModifyContent);
DX_EXPORT("_SecKeychainItemModifyAttributesAndData", d_SecKeychainItemModifyContent);

static OSStatus d_SecKeychainItemDelete(void *object) {
    if (!object) return INVALID_ITEM;
    if (is_credential(object) || sec_password_reference(object)) {
        struct cf_dict *query = query_for(object);
        OSStatus status = d_SecItemDelete(query);
        d_CFRelease(query);
        return status;
    }
    if (!sec_is(object, CF_SEC_KEYCHAIN_ITEM)) return INVALID_ITEM;
    return sec_keychain_take(object) ? 0 : SEC_ITEM_NOT_FOUND;
}
DX_FN(SecKeychainItemDelete);

static OSStatus d_SecKeychainItemFreeAttributesAndData(struct attributes *attributes, void *data) {
    for (uint32_t k = 0; attributes && k < attributes->count; k++) free(attributes->list[k].data);
    if (attributes) free(attributes->list);
    free(attributes);
    free(data);
    return 0;
}
DX_FN(SecKeychainItemFreeAttributesAndData);
/* This list's own memory is the caller's. */
static OSStatus d_SecKeychainItemFreeContent(struct attributes *attributes, void *data) {
    for (uint32_t k = 0; attributes && k < attributes->count; k++) {
        free(attributes->list[k].data);
        attributes->list[k].data = NULL;
    }
    free(data);
    return 0;
}
DX_FN(SecKeychainItemFreeContent);

/* A copy of an attribute; one the item lacks is empty. */
static void copy_attribute(const void *object, struct attribute *a) {
    struct bytes copy = {0, NULL};
    if (sec_is(object, CF_SEC_KEYCHAIN_ITEM)) {
        const struct bytes *from = field(object, a->tag);
        if (from) set(&copy, from->length, from->data);
    } else {
        struct cf_dict *all = sec_is(object, CF_SEC_KEY) ? d_SecKeyCopyAttributes(object) : sec_dict();
        if (sec_is(object, CF_SEC_CERTIFICATE)) sec_certificate_attributes(object, all);
        char name[5];
        const void *value = sec_get(all, name_of(a->tag, name));
        struct cf_data *data = sec_is(value, CF_STRING) ? d_CFStringCreateExternalRepresentation(NULL, value, CF_UTF8, 0)
                             : sec_is(value, CF_DATA) ? (struct cf_data *)d_CFRetain(value) : NULL;
        if (data) set(&copy, (uint32_t)d_CFDataGetLength(data), d_CFDataGetBytePtr(data));
        d_CFRelease(data);
        d_CFRelease(all);
    }
    a->length = copy.length;
    a->data = copy.data;
}
static OSStatus d_SecKeychainItemCopyContent(void *object, uint32_t *class, struct attributes *attributes, uint32_t *length, void **data) {
    bool password = sec_is(object, CF_SEC_KEYCHAIN_ITEM), certificate = sec_is(object, CF_SEC_CERTIFICATE), whole = length || data;
    if (!password && !is_credential(object)) return INVALID_ITEM;
    struct cf_dict *now = NULL;
    OSStatus status = password ? current(object, &now) : 0;
    if (!status && password && whole) status = sec_item_allows(now, NULL, "ACLAuthorizationDecrypt");
    if (status && (whole || status == SEC_ITEM_NOT_FOUND)) { /* attributes are known also when locked */
        d_CFRelease(now);
        return status;
    }
    if (class) *class = password ? ((const struct item *)object)->class : certificate ? (uint32_t)CLASS_CERTIFICATE
                      : ((struct sec_key *)object)->private ? CLASS_PRIVATE_KEY : CLASS_PUBLIC_KEY;
    if (!password && !certificate && whole) return NOT_READABLE; /* keys are exported, not read */
    pthread_mutex_lock(&lock);
    for (uint32_t k = 0; attributes && k < attributes->count; k++) copy_attribute(object, &attributes->list[k]);
    pthread_mutex_unlock(&lock);
    status = whole ? hand_out(certificate ? ((struct sec_certificate *)object)->der : sec_get(now, "v_Data"), length, data) : 0;
    d_CFRelease(now);
    return status;
}
DX_FN(SecKeychainItemCopyContent);
static OSStatus d_SecKeychainItemCopyAttributesAndData(void *object, const struct wanted *wanted, uint32_t *class, struct attributes **out,
                                                       uint32_t *length, void **data) {
    if (out) *out = NULL;
    struct attributes *a = out && wanted ? calloc(1, sizeof *a) : NULL;
    if (a) {
        a->list = calloc(wanted->count, sizeof *a->list);
        a->count = a->list ? wanted->count : 0;
        for (uint32_t k = 0; k < a->count; k++) a->list[k].tag = wanted->tags[k];
    }
    OSStatus status = d_SecKeychainItemCopyContent(object, class, a, length, data);
    if (status) d_SecKeychainItemFreeAttributesAndData(a, NULL);
    else if (out) *out = a;
    return status;
}
DX_FN(SecKeychainItemCopyAttributesAndData);
