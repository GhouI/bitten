/* Keychains and what is in them. The login keychain's certificates, keys
 * and passwords are Foundation's store (Keychain.m); what is put in a
 * keychain that the program made lasts as long as the program. */
#ifndef DX_SEC_KEYCHAIN_H
#define DX_SEC_KEYCHAIN_H

#include "store.h"

enum {
    NO_ACCESS_FOR_ITEM = -25243, DUPLICATE_ITEM = -25299, INVALID_ITEM = -25304, NO_SUCH_KEYCHAIN = -25294, INVALID_KEYCHAIN = -25295, DUPLICATE_KEYCHAIN = -25296,
    CLASS_CERTIFICATE = (int)0x80001000, CLASS_PUBLIC_KEY = 0x0f, CLASS_PRIVATE_KEY = 0x10, CLASS_GENERIC = 0x67656e70 /* genp */,
    CLASS_INTERNET = 0x696e6574 /* inet */,
};

struct sec_keychain {
    struct cf_object base;
    char *path;
    bool login, exists;
    struct cf_array *objects; /* certificates, keys and passwords; not the login keychain's */
    struct { uint32_t version; Boolean lock_on_sleep, use_interval; uint32_t interval; } settings;
    struct sec_keychain *next;
};
struct attribute { uint32_t tag, length; void *data; };
struct attributes { uint32_t count; struct attribute *list; };

/* keychain.c */
struct sec_keychain *sec_login_keychain(void);
/* The keychain meant by a SecKeychainRef or NULL; the login one unless it was made here. */
struct sec_keychain *sec_target(const void *keychain);
int32_t sec_keychain_put(struct sec_keychain *keychain, const void *object);
bool sec_keychain_take(const void *object); /* out of whichever has it */
bool sec_keychain_holds(const void *object);
/* What is in the keychains in `where`: a keychain, an array of them or
 * NULL for all; what the login keychain has is not here. */
struct cf_array *sec_keychain_objects(const void *where);
bool sec_searches_login(const void *where);

/* keychain_classic.c */
const void *sec_password_from(const struct cf_dict *item);       /* one of the store when it has a reference, else a new one */
const void *sec_password_reference(const void *object);          /* its name in the store, or NULL */
struct cf_dict *sec_password_attributes(const void *object);     /* with its data; of one outside the store */
void sec_password_change(const void *object, const struct cf_dict *change);
bool sec_same_password(const void *a, const void *b);            /* they cannot both be in a keychain */
struct cf_dict *sec_attribute_query(uint32_t class, const struct attributes *wanted);

int32_t sec_item_now(const void *object, struct cf_dict **out);  /* as it is in its keychain */
int32_t sec_item_change(const void *object, const struct cf_dict *change);

/* secitem.c: the items a query finds, by the object it names too */
int32_t sec_found_by(const struct cf_dict *query, struct cf_array **out);
/* The items that fit, whole, with the object each is under
 * "v_Ref" when `objects`. `all` is an array also when there is an error. */
int32_t sec_items(const struct cf_dict *query, bool objects, struct cf_array **all);
int32_t d_SecItemAdd(const struct cf_dict *item, const void **result);
int32_t d_SecItemDelete(const struct cf_dict *query);
int32_t d_SecItemUpdate(const struct cf_dict *query, const struct cf_dict *change);

void sec_certificate_attributes(const struct sec_certificate *certificate, struct cf_dict *item); /* certificate.c */
struct cf_dict *d_SecKeyCopyAttributes(const struct sec_key *key);

#endif
