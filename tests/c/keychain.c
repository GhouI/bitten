/* The older keychain calls: generic passwords kept for the run. */
#include "darwin.h"
struct attribute { uint32_t tag, length; char *data; };
struct attributes { uint32_t count; struct attribute *list; };
struct wanted { uint32_t count, *tags, *formats; };
int SecKeychainFindGenericPassword(const void *, uint32_t, const char *, uint32_t, const char *, uint32_t *, void **, void **);
int SecKeychainAddGenericPassword(const void *, uint32_t, const char *, uint32_t, const char *, uint32_t, const void *, void **);
int SecKeychainItemModifyContent(void *, const struct attributes *, uint32_t, const void *);
int SecKeychainItemCopyAttributesAndData(void *, struct wanted *, uint32_t *, struct attributes **, uint32_t *, void **);
int SecKeychainItemFreeAttributesAndData(struct attributes *, void *);
int SecKeychainItemFreeContent(struct attributes *, void *);
int SecKeychainItemDelete(void *);
void CFRelease(const void *);

int main(void) {
    uint32_t n = 9;
    void *secret = (void *)1, *item = 0, *same = 0;
    CHECK(SecKeychainFindGenericPassword(0, 3, "app", 0, 0, &n, &secret, &item) == -25300 && !n && !secret && !item);
    CHECK(!SecKeychainAddGenericPassword(0, 3, "app", 4, "user", 6, "hunter", &item) && item);
    CHECK(SecKeychainAddGenericPassword(0, 3, "app", 4, "user", 1, "x", 0) == -25299);
    CHECK(!SecKeychainFindGenericPassword(0, 3, "app", 0, 0, &n, &secret, &same) && same == item && n == 6 && !memcmp(secret, "hunter", 6));
    CHECK(!SecKeychainItemFreeContent(0, secret));
    CHECK(!SecKeychainItemModifyContent(item, 0, 7, "hunter2"));

    uint32_t tags[] = {'acct', 'desc'}, formats[] = {0, 0}, class = 0;
    struct wanted wanted = {2, tags, formats};
    struct attributes *got = 0;
    CHECK(!SecKeychainItemCopyAttributesAndData(item, &wanted, &class, &got, &n, &secret) && class == 'genp' && n == 7);
    CHECK(got->count == 2 && got->list[0].length == 4 && !memcmp(got->list[0].data, "user", 4) && !got->list[1].length);
    SecKeychainItemFreeAttributesAndData(got, secret);

    CHECK(!SecKeychainItemDelete(item) && SecKeychainItemDelete(item) == -25300);
    CHECK(SecKeychainFindGenericPassword(0, 3, "app", 4, "user", 0, 0, 0) == -25300);
    CFRelease(item);
    CFRelease(same);
    puts("keychain: ok");
    return 0;
}
