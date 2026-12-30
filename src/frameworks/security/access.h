/* Access lists: what each application may do with a password. */
#ifndef DX_SEC_ACCESS_H
#define DX_SEC_ACCESS_H

#include "sec.h"

struct sec_access;
/* An access list as an item keeps it, and back; NULL for bytes that are not one. */
struct cf_data *sec_access_data(const struct sec_access *access);
struct sec_access *sec_access_from(const struct cf_data *data);
/* Whether this program may do `operation`, one of kSecACLAuthorization's,
 * under a kept list. The user is asked when it is not trusted to, if
 * `interact`; *changed is the list to keep when they said "always". */
int32_t sec_access_allows(const struct cf_data *list, const char *operation, bool interact, struct cf_data **changed);

/* secitem.c: the same for an item that sec_items or the store gave, for a
 * query, which can forbid asking; NULL asks. Without an operation it is
 * the one that hands out what is in the item. */
int32_t sec_item_allows(const struct cf_dict *item, const struct cf_dict *query, const char *operation);
int32_t sec_key_allows(const struct sec_key *key, const char *operation);
/* key.c: a key's list, to release, and another in its place. */
struct cf_data *sec_key_access(const struct sec_key *key);
void sec_key_set_access(const struct sec_key *key, const struct cf_data *access);

#endif
