/* SecItem*: the store is Foundation's (Keychain.m), which knows items as
 * dictionaries; here are the objects among them, certificates, keys,
 * identities and the older calls' password items, and the keychains a
 * program made for itself. A program without Foundation loads it once
 * there is something in the store. */
#include <string.h>

#include "crypto.h"
#include "access.h"
#include "keychain.h"

static const void *text(const char *s) { return d___CFStringMakeConstantString(s); }
static bool is_class(const struct cf_dict *d, const char *name) {
    const void *class = sec_get(d, "class");
    return class && d_CFEqual(class, text(name));
}
static bool is_password_class(const struct cf_dict *d) { return is_class(d, "genp") || is_class(d, "inet"); }
static const char *class_of(const void *object) {
    switch (object ? d_CFGetTypeID(object) : 0) {
    case CF_SEC_CERTIFICATE: return "cert";
    case CF_SEC_KEY: return "keys";
    case CF_SEC_IDENTITY: return "idnt";
    default: return NULL;
    }
}

/* ---- objects and their attributes ---- */

static const void *object_from(const struct cf_dict *item) {
    const void *data = sec_get(item, "v_Data"), *label = sec_get(item, "labl"), *tag = sec_get(item, "atag");
    if (is_class(item, "cert")) {
        struct sec_certificate *c = data ? d_SecCertificateCreateWithData(NULL, data) : NULL;
        if (c && label) c->label = (struct cf_string *)d_CFRetain(label);
        return c;
    }
    if (is_class(item, "keys")) {
        const void *type = sec_get(item, "type"), *class = sec_get(item, "kcls");
        if (!data || !type || !class) return NULL;
        struct sec_key *k = sec_key_with_data(data, d_CFEqual(type, text("42")) ? CRYPTO_RSA : CRYPTO_EC, d_CFEqual(class, text("1")));
        if (k && label) k->label = (struct cf_string *)d_CFRetain(label);
        if (k && tag) k->tag = (struct cf_data *)d_CFRetain(tag);
        if (k) {
            const void *access = sec_get(item, "acls"), *reference = sec_get(item, "v_PersistentRef");
            k->permanent = true;
            if (access) k->access = (struct cf_data *)d_CFRetain(access);
            if (reference) k->reference = (struct cf_data *)d_CFRetain(reference);
        }
        return k;
    }
    return is_password_class(item) ? sec_password_from(item) : NULL;
}
static struct cf_dict *attributes_of(const void *object) {
    if (sec_is(object, CF_SEC_KEY)) {
        struct cf_dict *key = d_SecKeyCopyAttributes(object);
        struct cf_data *access = sec_key_access(object);
        sec_set(key, "acls", access);
        d_CFRelease(access);
        return key;
    }
    if (sec_is(object, CF_SEC_KEYCHAIN_ITEM)) return sec_password_attributes(object);
    struct cf_dict *all = sec_dict();
    if (sec_is(object, CF_SEC_CERTIFICATE)) sec_certificate_attributes(object, all);
    return all;
}

/* ---- the store's functions ---- */

typedef int32_t finder(const struct cf_dict *, const void **);
typedef int32_t deleter(const struct cf_dict *);
typedef int32_t updater(const struct cf_dict *, const struct cf_dict *);
/* NULL when there is nothing to find with it. */
static void *store_function(const char *name) {
    void *function = dx_global_lookup(name);
    return function || !sec_store_exists() ? function : cf_foundation_function(name);
}

/* ---- finding ---- */

/* The switches of a query, which are not attributes to compare. */
static bool is_switch(const char *key) {
    return !strncmp(key, "r_", 2) || !strncmp(key, "m_", 2) || !strncmp(key, "u_", 2) || !strncmp(key, "v_", 2) || !strcmp(key, "nleg") ||
           !strcmp(key, "accc") || !strcmp(key, "pdmn") || !strcmp(key, "sync") || !strcmp(key, "acls");
}
enum { SWITCHES = 1, CLASS = 2 };
/* A copy without the switches, or the class, or both. */
static struct cf_dict *without(const struct cf_dict *query, int what) {
    struct cf_dict *copy = d_CFDictionaryCreateMutableCopy(NULL, 0, query);
    CFIndex n = d_CFDictionaryGetCount(query);
    const void **keys = calloc((size_t)n + 1, sizeof *keys);
    char key[32];
    if (keys) d_CFDictionaryGetKeysAndValues(query, keys, NULL);
    for (CFIndex i = 0; keys && i < n; i++) {
        if (!d_CFStringGetCString(CF_STR(keys[i]), key, sizeof key, CF_UTF8)) continue;
        if (((what & SWITCHES) && is_switch(key)) || ((what & CLASS) && !strcmp(key, "class"))) d_CFDictionaryRemoveValue(copy, keys[i]);
    }
    free(keys);
    return copy;
}
static bool fits(const struct cf_dict *item, const struct cf_dict *wanted) {
    CFIndex n = d_CFDictionaryGetCount(wanted);
    const void **keys = calloc((size_t)n + 1, 2 * sizeof *keys), **values = keys + n;
    if (!keys) return false;
    d_CFDictionaryGetKeysAndValues(wanted, keys, values);
    bool all = true;
    for (CFIndex i = 0; all && i < n; i++) {
        const void *have = d_CFDictionaryGetValue(item, keys[i]);
        all = have && d_CFEqual(have, values[i]);
    }
    free(keys);
    return all;
}

int32_t sec_items(const struct cf_dict *query, bool objects, struct cf_array **out) {
    struct cf_array *all = *out = d_CFArrayCreateMutable(NULL, 0, &d_kCFTypeArrayCallBacks);
    const void *reference = sec_get(query, "v_PersistentRef"), *where = sec_get(query, "m_SearchList");
    if (!where) where = sec_get(query, "u_Keychain");
    struct cf_dict *wanted = without(query, SWITCHES);
    finder *find = store_function("__BNSecItemCopyWhole"); /* whoever asks: what goes out is checked */
    const struct cf_array *stored = NULL;
    int32_t status = 0;
    if (find && sec_searches_login(where)) {
        struct cf_dict *whole = d_CFDictionaryCreateMutableCopy(NULL, 0, wanted);
        sec_set(whole, "v_PersistentRef", reference);
        sec_set(whole, "sync", sec_get(query, "sync"));
        sec_set(whole, "u_AuthUI", sec_get(query, "u_AuthUI"));
        sec_set(whole, "u_NoAuthUI", sec_get(query, "u_NoAuthUI"));
        sec_set(whole, "r_Data", d_kCFBooleanTrue);
        sec_set(whole, "r_Attributes", d_kCFBooleanTrue);
        sec_set(whole, "r_PersistentRef", d_kCFBooleanTrue);
        sec_set(whole, "m_Limit", text("m_LimitAll"));
        status = find(whole, (const void **)&stored);
        if (status == SEC_ITEM_NOT_FOUND) status = 0;
        d_CFRelease(whole);
    }
    for (CFIndex i = 0; stored && i < d_CFArrayGetCount(stored); i++) {
        struct cf_dict *item = d_CFDictionaryCreateMutableCopy(NULL, 0, d_CFArrayGetValueAtIndex(stored, i));
        const void *object = objects ? object_from(item) : NULL;
        sec_set(item, "v_Ref", object);
        if (object || !objects) d_CFArrayAppendValue(all, item);
        d_CFRelease(object);
        d_CFRelease(item);
    }
    d_CFRelease(stored);
    struct cf_array *made = reference ? NULL : sec_keychain_objects(where);
    for (CFIndex i = 0; made && i < d_CFArrayGetCount(made); i++) {
        const void *object = d_CFArrayGetValueAtIndex(made, i);
        struct cf_dict *item = attributes_of(object);
        sec_set(item, "v_Ref", object);
        if (fits(item, wanted)) d_CFArrayAppendValue(all, item);
        d_CFRelease(item);
    }
    d_CFRelease(made);
    d_CFRelease(wanted);
    return status;
}

/* Certificates whose private key is here too, by the hash both carry. The
 * query's attributes are the certificate's. */
static int32_t identities(const struct cf_dict *query, struct cf_array **out) {
    struct cf_array *all = *out = d_CFArrayCreateMutable(NULL, 0, &d_kCFTypeArrayCallBacks);
    struct cf_dict *certificate = without(query, CLASS), *key = sec_dict();
    sec_set(certificate, "class", text("cert"));
    sec_set(key, "class", text("keys"));
    sec_set(key, "kcls", text("1"));
    sec_set(key, "m_SearchList", sec_get(query, "m_SearchList") ? sec_get(query, "m_SearchList") : sec_get(query, "u_Keychain"));
    struct cf_array *certificates, *keys;
    int32_t status = sec_items(certificate, true, &certificates), other = sec_items(key, true, &keys);
    if (!status) status = other;
    for (CFIndex i = 0; !status && i < d_CFArrayGetCount(certificates); i++) {
        struct cf_dict *c = (struct cf_dict *)d_CFArrayGetValueAtIndex(certificates, i);
        const void *hash = sec_get(c, "pkhh");
        for (CFIndex j = 0; hash && j < d_CFArrayGetCount(keys); j++) {
            const struct cf_dict *k = d_CFArrayGetValueAtIndex(keys, j);
            const void *label = sec_get(k, "klbl");
            if (!label || !d_CFEqual(label, hash)) continue;
            struct sec_identity *identity = d_SecIdentityCreate(NULL, (void *)sec_get(c, "v_Ref"), (void *)sec_get(k, "v_Ref"));
            sec_set(c, "v_Ref", identity);
            sec_set(c, "klbl", label);
            sec_set(c, "class", text("idnt"));
            d_CFArrayAppendValue(all, c);
            d_CFRelease(identity);
            break;
        }
    }
    d_CFRelease(certificates);
    d_CFRelease(keys);
    d_CFRelease(certificate);
    d_CFRelease(key);
    return status;
}
int32_t d_SecIdentityCopyCertificate(const struct sec_identity *identity, struct sec_certificate **out);
/* kSecMatchTrustedOnly: whether the certificate leads to a trusted root. */
static bool trusted(const void *object, const void *policy) {
    int32_t (*make)(const void *, const void *, void **) = dx_registry_lookup("_SecTrustCreateWithCertificates");
    bool (*evaluate)(void *, struct cf_error **) = dx_registry_lookup("_SecTrustEvaluateWithError");
    const void *(*basic)(void) = dx_registry_lookup("_SecPolicyCreateBasicX509"), *own = NULL;
    const void *certificate = sec_is(object, CF_SEC_IDENTITY) ? ((const struct sec_identity *)object)->certificate : object;
    if (!sec_is(certificate, CF_SEC_CERTIFICATE)) return true;
    if (!policy) policy = own = basic();
    void *trust = NULL;
    bool yes = !make(certificate, policy, &trust) && evaluate(trust, NULL);
    d_CFRelease(trust);
    d_CFRelease(own);
    return yes;
}
static const void *answer(const struct cf_dict *item, const struct cf_dict *query) {
    static const char *const kinds[] = {"r_Ref", "r_Data", "r_PersistentRef"}, *const names[] = {"v_Ref", "v_Data", "v_PersistentRef"};
    const void *only = NULL;
    int asked = 0;
    bool attributes = sec_yes(query, "r_Attributes");
    struct cf_dict *all = attributes ? d_CFDictionaryCreateMutableCopy(NULL, 0, item) : sec_dict();
    for (int i = 0; i < 3; i++) {
        bool wanted = sec_yes(query, kinds[i]);
        const void *value = sec_get(item, names[i]);
        if (attributes && !wanted) d_CFDictionaryRemoveValue(all, text(names[i]));
        if (!wanted) continue;
        asked++;
        only = value;
        if (!attributes) sec_set(all, names[i], value);
    }
    /* The older system-wide search gives the object to a query that names nothing. */
    if (!asked && !is_password_class(item)) only = sec_get(item, "v_Ref");
    if (attributes && sec_get(all, "acls")) {
        struct sec_access *access = sec_access_from(sec_get(all, "acls"));
        if (access) sec_set(all, "acls", access);
        d_CFRelease(access);
    }
    if (attributes || asked > 1) return all;
    if (only) d_CFRetain(only);
    d_CFRelease(all);
    return only;
}

int32_t sec_item_allows(const struct cf_dict *item, const struct cf_dict *query, const char *operation) {
    const void *list = sec_get(item, "acls"), *ui = sec_get(query, "u_AuthUI");
    if (!list) return 0;
    if (!operation) operation = is_class(item, "keys") ? "ACLAuthorizationExportClear" : "ACLAuthorizationDecrypt";
    bool quiet = sec_yes(query, "u_NoAuthUI") || (ui && !d_CFEqual(ui, text("u_AuthUIA")));
    struct cf_data *changed;
    int32_t status = sec_access_allows(list, operation, !quiet, &changed);
    if (!changed) return status;
    const void *reference = sec_get(item, "v_PersistentRef"), *object = sec_get(item, "v_Ref");
    struct cf_dict *one = sec_dict(), *change = sec_dict();
    sec_set(one, "v_PersistentRef", reference);
    sec_set(change, "acls", changed);
    if (reference) ((updater *)dx_global_lookup("__BNSecItemUpdate"))(one, change);
    else if (sec_is(object, CF_SEC_KEYCHAIN_ITEM)) sec_password_change(object, change);
    if (sec_is(object, CF_SEC_KEY)) sec_key_set_access(object, changed);
    d_CFRelease(one);
    d_CFRelease(change);
    d_CFRelease(changed);
    return status;
}
/* A key has its item's list with it, wherever it goes. */
int32_t sec_key_allows(const struct sec_key *key, const char *operation) {
    struct cf_data *access = sec_key_access(key);
    if (!access) return 0;
    struct cf_dict *item = sec_dict();
    sec_set(item, "acls", access);
    sec_set(item, "v_PersistentRef", key->reference);
    sec_set(item, "v_Ref", key);
    int32_t status = sec_item_allows(item, NULL, operation);
    d_CFRelease(item);
    d_CFRelease(access);
    return status;
}
/* For the store's own answers (Keychain.m). */
DX_EXPORT("_bitten_keychain_item_allows", sec_item_allows);
DX_EXPORT("_bitten_keychain_access", sec_access_from);
/* What is given for an item, with its access list as it is kept; NULL when
 * that is not one. */
static struct cf_dict *kept(const struct cf_dict *given) {
    const void *access = sec_get(given, "acls");
    if (!access) return (struct cf_dict *)d_CFRetain(given);
    if (!sec_is(access, CF_SEC_ACCESS)) return NULL;
    struct cf_dict *copy = d_CFDictionaryCreateMutableCopy(NULL, 0, given);
    struct cf_data *data = sec_access_data(access);
    sec_set(copy, "acls", data);
    d_CFRelease(data);
    return copy;
}

/* Whether a query is about objects or keychains of the program's own,
 * which the store does not know. */
static bool about_objects(const struct cf_dict *query) {
    static const char *const signs[] = {"r_Ref", "v_Ref", "m_Policy", "m_TrustedOnly", "m_SearchList", "u_Keychain"};
    for (size_t i = 0; i < sizeof signs / sizeof *signs; i++) {
        const void *value = sec_get(query, signs[i]);
        if (value && value != d_kCFBooleanFalse) return true;
    }
    return is_class(query, "idnt") || is_class(query, "cert") || is_class(query, "keys");
}
/* The object a query names, with an identity's or key's class. */
int32_t sec_found_by(const struct cf_dict *query, struct cf_array **out) {
    const void *object = sec_get(query, "v_Ref");
    struct cf_dict *own = NULL;
    if (object && class_of(object)) {
        own = d_CFDictionaryCreateMutableCopy(NULL, 0, query);
        sec_set(own, "class", text(class_of(object)));
        query = own;
    }
    int32_t status = is_class(query, "idnt") ? identities(query, out) : sec_items(query, true, out);
    struct cf_array *all = *out;
    for (CFIndex i = d_CFArrayGetCount(all); object && i-- > 0;) {
        const void *other = sec_get(d_CFArrayGetValueAtIndex(all, i), "v_Ref");
        if (!other || !d_CFEqual(other, object)) d_CFArrayRemoveValueAtIndex(all, i);
    }
    d_CFRelease(own);
    return status;
}

/* Certificates trusted here beyond the system's are found like those in a Mac's
 * keychains; they are not the program's to change. */
static void add_trusted(const struct cf_dict *query, struct cf_array *all) {
    if (!is_class(query, "cert") || sec_get(query, "v_Ref") || sec_get(query, "v_PersistentRef") || sec_get(query, "m_SearchList") ||
        sec_get(query, "u_Keychain"))
        return;
    struct cf_dict *wanted = without(query, SWITCHES);
    for (uint32_t domain = TRUST_USER; domain <= TRUST_ADMIN; domain++) {
        struct cf_array *more = sec_trusted_in(domain);
        for (CFIndex i = 0; i < d_CFArrayGetCount(more); i++) {
            const void *object = d_CFArrayGetValueAtIndex(more, i);
            struct cf_dict *item = attributes_of(object);
            sec_set(item, "v_Ref", object);
            bool had = false;
            for (CFIndex k = 0; !had && k < d_CFArrayGetCount(all); k++)
                had = d_CFEqual(((const struct sec_certificate *)sec_get(d_CFArrayGetValueAtIndex(all, k), "v_Ref"))->der,
                                ((const struct sec_certificate *)object)->der);
            if (!had && fits(item, wanted)) d_CFArrayAppendValue(all, item);
            d_CFRelease(item);
        }
        d_CFRelease(more);
    }
    d_CFRelease(wanted);
}
static int32_t d_SecItemCopyMatching(const struct cf_dict *query, const void **out) {
    if (out) *out = NULL;
    if (!query) return SEC_ITEM_NOT_FOUND;
    if (!about_objects(query)) {
        finder *find = store_function("__BNSecItemCopyMatching");
        return find ? find(query, out) : SEC_ITEM_NOT_FOUND;
    }
    const void *limit = sec_get(query, "m_Limit");
    long most = 1;
    if (sec_is(limit, CF_NUMBER)) d_CFNumberGetValue(limit, 4, &most);
    bool list = most > 1 || (limit && d_CFEqual(limit, text("m_LimitAll")));
    if (list && most == 1) most = LONG_MAX;
    struct cf_array *all, *answers = d_CFArrayCreateMutable(NULL, 0, &d_kCFTypeArrayCallBacks);
    int32_t status = sec_found_by(query, &all);
    if (!status) add_trusted(query, all);
    long any = 0;
    for (CFIndex i = 0; !status && i < d_CFArrayGetCount(all) && any < most; i++) {
        const struct cf_dict *item = d_CFArrayGetValueAtIndex(all, i);
        if (sec_yes(query, "m_TrustedOnly") && !trusted(sec_get(item, "v_Ref"), sec_get(query, "m_Policy"))) continue;
        if (sec_yes(query, "r_Data")) {
            int32_t refused = sec_item_allows(item, query, NULL);
            const void *ui = sec_get(query, "u_AuthUI");
            if (refused == INTERACTION_NOT_ALLOWED && ui && d_CFEqual(ui, text("u_AuthUIS"))) continue;
            if ((status = refused)) break;
        }
        any++;
        const void *one = answer(item, query);
        if (one) d_CFArrayAppendValue(answers, one);
        d_CFRelease(one);
    }
    if (out && d_CFArrayGetCount(answers)) *out = d_CFRetain(list ? (const void *)answers : d_CFArrayGetValueAtIndex(answers, 0));
    d_CFRelease(answers);
    d_CFRelease(all);
    return status ? status : any ? 0 : SEC_ITEM_NOT_FOUND;
}
DX_FN(SecItemCopyMatching);

/* ---- changing ---- */

static int32_t add_to_store(const struct cf_dict *item, const void **result) {
    finder *add = cf_foundation_function("__BNSecItemAdd");
    return add(item, result);
}
/* A key brings its list along, unless it is given another. */
static int32_t add_object(const void *object, const struct cf_dict *given) {
    const void *keychain = sec_get(given, "u_Keychain"), *access = sec_get(given, "acls");
    if (access && !sec_is(object, CF_SEC_KEY)) return NO_ACCESS_FOR_ITEM;
    if (keychain && !sec_target(keychain)->login) {
        int32_t put = sec_keychain_put(sec_target(keychain), object);
        if (!put && access) sec_key_set_access(object, access);
        return put;
    }
    struct cf_dict *item = d_CFDictionaryCreateMutableCopy(NULL, 0, given), *attributes = attributes_of(object);
    struct cf_data *data = NULL;
    if (sec_is(object, CF_SEC_KEY)) {
        static const char *const own[] = {"class", "kcls", "type", "bsiz", "esiz", "klbl"};
        for (size_t i = 0; i < sizeof own / sizeof *own; i++) sec_set(item, own[i], sec_get(attributes, own[i]));
        if (!sec_get(item, "labl")) sec_set(item, "labl", sec_get(attributes, "labl"));
        if (!sec_get(item, "atag")) sec_set(item, "atag", sec_get(attributes, "atag"));
        if (!access) sec_set(item, "acls", sec_get(attributes, "acls"));
        sec_set(item, "v_Data", data = sec_key_data(object));
    } else sec_certificate_attributes(object, item);
    d_CFDictionaryRemoveValue(item, text("v_Ref"));
    int32_t status = sec_get(item, "v_Data") ? add_to_store(item, NULL) : SEC_PARAM;
    if (!status && access) sec_key_set_access(object, access);
    d_CFRelease(data);
    d_CFRelease(attributes);
    d_CFRelease(item);
    return status;
}
/* A password for a keychain that the program made. */
static int32_t add_password(struct sec_keychain *keychain, const struct cf_dict *given, const void **result) {
    const void *object = sec_password_from(given);
    int32_t status = object ? sec_keychain_put(keychain, object) : SEC_ALLOCATE;
    if (!status && result) {
        struct cf_dict *item = sec_password_attributes(object);
        sec_set(item, "v_Ref", object);
        *result = answer(item, given);
        d_CFRelease(item);
    }
    d_CFRelease(object);
    return status;
}
static int32_t add_kept(const struct cf_dict *item, const void **result) {
    const void *keychain = sec_get(item, "u_Keychain");
    if (keychain && is_password_class(item) && !sec_target(keychain)->login) return add_password(sec_target(keychain), item, result);
    const void *object = sec_get(item, "v_Ref"), *data = sec_get(item, "v_Data"), *made = NULL;
    if (!object && is_class(item, "cert")) {
        object = made = data ? d_SecCertificateCreateWithData(NULL, data) : NULL;
        if (!object) return SEC_PARAM;
    }
    if (!object || !class_of(object)) return object ? SEC_PARAM : add_to_store(item, result);
    const struct sec_identity *identity = sec_is(object, CF_SEC_IDENTITY) ? object : NULL;
    const struct sec_key *protected = identity ? identity->key : sec_is(object, CF_SEC_KEY) ? object : NULL;
    int32_t status = protected && sec_yes(item, "r_Data") ? sec_key_allows(protected, "ACLAuthorizationExportClear") : 0;
    if (!status && protected && sec_get(item, "acls")) status = sec_key_allows(protected, "ACLAuthorizationChangeACL");
    if (status) return status;
    if (identity) { /* new when either half is; the list is the key's */
        struct cf_dict *open = d_CFDictionaryCreateMutableCopy(NULL, 0, item);
        d_CFDictionaryRemoveValue(open, text("acls"));
        status = add_object(identity->certificate, open);
        d_CFRelease(open);
        int32_t key = status && status != DUPLICATE_ITEM ? status : add_object(identity->key, item);
        if (key != DUPLICATE_ITEM) status = key;
    } else status = add_object(object, item);
    if (!status && result) {
        struct cf_dict *query = d_CFDictionaryCreateMutableCopy(NULL, 0, item);
        sec_set(query, "v_Ref", object);
        struct cf_array *all;
        if (!sec_found_by(query, &all) && d_CFArrayGetCount(all)) *result = answer(d_CFArrayGetValueAtIndex(all, 0), item);
        d_CFRelease(all);
        d_CFRelease(query);
    }
    d_CFRelease(made);
    return status;
}
int32_t d_SecItemAdd(const struct cf_dict *given, const void **result) {
    if (result) *result = NULL;
    struct cf_dict *item = given ? kept(given) : NULL;
    int32_t status = item ? add_kept(item, result) : SEC_PARAM;
    d_CFRelease(item);
    return status;
}
DX_FN(SecItemAdd);

/* Deletes or updates, in the store, one by one what the query finds. */
static int32_t each_found(const struct cf_dict *query, const struct cf_dict *change) {
    deleter *delete = dx_global_lookup("__BNSecItemDelete");
    updater *update = dx_global_lookup("__BNSecItemUpdate");
    struct cf_array *all;
    int32_t status = sec_found_by(query, &all);
    if (!status && !d_CFArrayGetCount(all)) status = SEC_ITEM_NOT_FOUND;
    for (CFIndex i = 0; !status && i < d_CFArrayGetCount(all); i++) {
        const struct cf_dict *item = d_CFArrayGetValueAtIndex(all, i);
        const void *reference = sec_get(item, "v_PersistentRef"), *object = sec_get(item, "v_Ref");
        if (sec_is(object, CF_SEC_IDENTITY)) { /* the certificate was found; its key goes with it */
            struct cf_dict *key = sec_dict();
            sec_set(key, "v_Ref", ((const struct sec_identity *)object)->key);
            sec_set(key, "m_SearchList", sec_get(query, "m_SearchList"));
            status = each_found(key, change);
            d_CFRelease(key);
        }
        if (reference) {
            struct cf_dict *one = sec_dict(), *own = change ? d_CFDictionaryCreateMutableCopy(NULL, 0, change) : NULL;
            sec_set(one, "v_PersistentRef", reference);
            if (own && sec_is(object, CF_SEC_IDENTITY)) d_CFDictionaryRemoveValue(own, text("acls"));
            if (!status) status = own ? update(one, own) : delete(one);
            d_CFRelease(own);
            d_CFRelease(one);
        } else if (!change) {
            if (sec_is(object, CF_SEC_IDENTITY)) object = ((const struct sec_identity *)object)->certificate;
            sec_keychain_take(object);
        } else if (sec_is(object, CF_SEC_KEYCHAIN_ITEM)) sec_password_change(object, change);
        else if (sec_is(object, CF_SEC_KEY) && sec_get(change, "acls")) sec_key_set_access(object, sec_get(change, "acls"));
    }
    d_CFRelease(all);
    return status;
}
int32_t d_SecItemDelete(const struct cf_dict *query) {
    if (!query) return SEC_ITEM_NOT_FOUND;
    if (about_objects(query)) return each_found(query, NULL);
    deleter *delete = store_function("__BNSecItemDelete");
    return delete ? delete(query) : SEC_ITEM_NOT_FOUND;
}
DX_FN(SecItemDelete);
static int32_t update_kept(const struct cf_dict *query, const struct cf_dict *change) {
    if (about_objects(query)) return each_found(query, change);
    updater *update = store_function("__BNSecItemUpdate");
    return update ? update(query, change) : SEC_ITEM_NOT_FOUND;
}
/* An item's list says who may give it another; an identity's is its key's. */
static int32_t may_change_access(const struct cf_dict *item, const struct cf_dict *query) {
    const void *object = sec_get(item, "v_Ref");
    if (sec_is(object, CF_SEC_CERTIFICATE)) return NO_ACCESS_FOR_ITEM;
    if (sec_is(object, CF_SEC_IDENTITY)) return sec_key_allows(((const struct sec_identity *)object)->key, "ACLAuthorizationChangeACL");
    return sec_item_allows(item, query, "ACLAuthorizationChangeACL");
}
int32_t d_SecItemUpdate(const struct cf_dict *query, const struct cf_dict *given) {
    struct cf_dict *change = query && given ? kept(given) : NULL;
    if (!change) return SEC_PARAM;
    int32_t status = 0;
    if (sec_get(change, "acls")) {
        struct cf_array *all;
        status = sec_found_by(query, &all);
        for (CFIndex i = 0; !status && i < d_CFArrayGetCount(all); i++)
            status = may_change_access(d_CFArrayGetValueAtIndex(all, i), query);
        d_CFRelease(all);
    }
    if (!status) status = update_kept(query, change);
    d_CFRelease(change);
    return status;
}
DX_FN(SecItemUpdate);
