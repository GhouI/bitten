/* The standard security handler of PDF files: RC4 of 40 to 128 bits
 * (revisions 2 to 4) and AES of 128 and 256 (4 to 6). A file with an empty
 * user password opens without one. */
#include <string.h>

#include "pdf.h"

enum method { NO_METHOD, RC4, AES128, AES256 };
struct pdf_crypt {
    const struct pdf_dictionary *dictionary;
    int revision;
    size_t key_length;
    enum method strings, streams;
    uint8_t owner[48], user[48], owner_key[32], user_key[32];
    size_t owner_length, user_length;
    int32_t permissions;
    bool metadata, unlocked;
    uint8_t id[64], key[32];
    size_t id_length;
};

typedef uint8_t *(*digest_fn)(const void *, uint32_t, uint8_t *);
static void digest(const char *name, const void *bytes, size_t n, uint8_t *out) {
    digest_fn f = (digest_fn)dx_registry_lookup(name);
    if (f) f(bytes, (uint32_t)n, out);
}
#define MD5(p, n, out) digest("_CC_MD5", p, n, out)
#define SHA256(p, n, out) digest("_CC_SHA256", p, n, out)

/* AES-CBC without padding, in place. */
static void aes(bool encrypt, const uint8_t *key, size_t key_length, const uint8_t *iv, uint8_t *bytes, size_t n) {
    typedef int (*crypt_fn)(uint32_t, uint32_t, uint32_t, const void *, size_t, const void *, const void *, size_t, void *, size_t, size_t *);
    crypt_fn f = (crypt_fn)dx_registry_lookup("_CCCrypt");
    uint8_t *out = malloc(n ? n : 1);
    size_t moved = 0;
    if (f && out && !f(encrypt ? 0 : 1, 0 /* AES */, 0, key, key_length, iv, bytes, n, out, n, &moved)) memcpy(bytes, out, moved);
    free(out);
}
static void rc4(const uint8_t *key, size_t key_length, uint8_t *bytes, size_t n) {
    uint8_t s[256], t;
    for (int i = 0; i < 256; i++) s[i] = (uint8_t)i;
    for (int i = 0, j = 0; i < 256; i++) j = (j + s[i] + key[(size_t)i % key_length]) & 255, t = s[i], s[i] = s[j], s[j] = t;
    for (size_t k = 0, i = 0, j = 0; k < n; k++) {
        i = (i + 1) & 255, j = (j + s[i]) & 255, t = s[i], s[i] = s[j], s[j] = t;
        bytes[k] ^= s[(s[i] + s[j]) & 255];
    }
}

static enum method named_method(const struct pdf_dictionary *encrypt, const char *name, size_t *key_length) {
    if (!name || !strcmp(name, "Identity")) return NO_METHOD;
    struct pdf_dictionary *filter = pdf_get_dictionary(pdf_get_dictionary(encrypt, "CF"), name);
    const char *m = pdf_get_name(filter, "CFM");
    if (!m || !strcmp(m, "None")) return NO_METHOD;
    if (!strcmp(m, "AESV2")) return *key_length = 16, AES128;
    if (!strcmp(m, "AESV3")) return *key_length = 32, AES256;
    double length = pdf_get_number(filter, "Length", 16);       /* in bytes, though some write bits */
    if (length >= 40) length /= 8;
    if (length >= 5 && length <= 16) *key_length = (size_t)length;
    return RC4;
}
static size_t copy(const struct pdf_dictionary *d, const char *key, uint8_t *to, size_t room) {
    struct pdf_object o = pdf_get(d, key);
    if (o.type != PDF_STRING) return 0;
    size_t n = o.string->length < room ? o.string->length : room;
    memcpy(to, o.string->bytes, n);
    return n;
}

struct pdf_crypt *pdf_crypt_open(struct pdf_document *doc, const struct pdf_dictionary *encrypt) {
    const char *filter = pdf_get_name(encrypt, "Filter");
    int version = (int)pdf_get_number(encrypt, "V", 0);
    if (!filter || strcmp(filter, "Standard") || version < 1 || version > 5 || version == 3) return NULL;
    struct pdf_crypt *c = calloc(1, sizeof *c);
    if (!c) return NULL;
    double bits = version == 1 ? 40 : pdf_get_number(encrypt, "Length", version == 4 ? 128 : 40);
    c->key_length = bits >= 40 && bits <= 128 ? (size_t)bits / 8 : 5;
    c->strings = c->streams = RC4;
    if (version >= 4) {
        c->streams = named_method(encrypt, pdf_get_name(encrypt, "StmF"), &c->key_length);
        c->strings = named_method(encrypt, pdf_get_name(encrypt, "StrF"), &c->key_length);
    }
    c->dictionary = encrypt;
    c->revision = (int)pdf_get_number(encrypt, "R", 2);
    c->permissions = (int32_t)(int64_t)pdf_get_number(encrypt, "P", 0);
    c->owner_length = copy(encrypt, "O", c->owner, sizeof c->owner);
    c->user_length = copy(encrypt, "U", c->user, sizeof c->user);
    copy(encrypt, "OE", c->owner_key, sizeof c->owner_key);
    copy(encrypt, "UE", c->user_key, sizeof c->user_key);
    struct pdf_object meta = pdf_get(encrypt, "EncryptMetadata"), id = pdf_at(pdf_get_array(doc->trailer, "ID"), 0);
    c->metadata = meta.type != PDF_BOOLEAN || meta.boolean;
    if (id.type == PDF_STRING) {
        c->id_length = id.string->length < sizeof c->id ? id.string->length : sizeof c->id;
        memcpy(c->id, id.string->bytes, c->id_length);
    }
    if (c->user_length < (c->revision >= 5 ? 48 : 32) || c->owner_length < (c->revision >= 5 ? 48 : 32)) { free(c); return NULL; }
    return c;
}

/* ---- passwords, up to revision 4 ---- */

static const uint8_t padding[32] = {0x28, 0xbf, 0x4e, 0x5e, 0x4e, 0x75, 0x8a, 0x41, 0x64, 0x00, 0x4e, 0x56, 0xff, 0xfa, 0x01, 0x08,
                                    0x2e, 0x2e, 0x00, 0xb6, 0xd0, 0x68, 0x3e, 0x80, 0x2f, 0x0c, 0xa9, 0xfe, 0x64, 0x53, 0x69, 0x7a};
static void padded(const uint8_t *password, size_t n, uint8_t out[32]) {
    if (n > 32) n = 32;
    memcpy(out, password, n);
    memcpy(out + n, padding, 32 - n);
}
static bool try_user(struct pdf_crypt *c, const uint8_t *password, size_t n) {
    uint8_t text[32 + 32 + 4 + 64 + 4], hash[16], check[32];
    size_t at = 68;
    padded(password, n, text);
    memcpy(text + 32, c->owner, 32);
    for (int i = 0; i < 4; i++) text[64 + i] = (uint8_t)((uint32_t)c->permissions >> (8 * i));
    memcpy(text + at, c->id, c->id_length);
    at += c->id_length;
    if (c->revision >= 4 && !c->metadata) memset(text + at, 0xff, 4), at += 4;
    MD5(text, at, hash);
    for (int i = 0; c->revision >= 3 && i < 50; i++) MD5(hash, c->key_length, hash);
    if (c->revision == 2) {
        memcpy(check, padding, 32);
        rc4(hash, c->key_length, check, 32);
        if (memcmp(check, c->user, 32)) return false;
    } else {
        memcpy(text, padding, 32);
        memcpy(text + 32, c->id, c->id_length);
        MD5(text, 32 + c->id_length, check);
        for (int i = 0; i < 20; i++) {
            uint8_t key[16];
            for (size_t k = 0; k < c->key_length; k++) key[k] = hash[k] ^ (uint8_t)i;
            rc4(key, c->key_length, check, 16);
        }
        if (memcmp(check, c->user, 16)) return false;
    }
    memcpy(c->key, hash, c->key_length);
    return true;
}
/* The owner's password opens the user's. */
static bool try_owner(struct pdf_crypt *c, const uint8_t *password, size_t n) {
    uint8_t text[32], hash[16], user[32];
    padded(password, n, text);
    MD5(text, 32, hash);
    for (int i = 0; c->revision >= 3 && i < 50; i++) MD5(hash, 16, hash);
    memcpy(user, c->owner, 32);
    for (int i = c->revision >= 3 ? 19 : 0; i >= 0; i--) {
        uint8_t key[16];
        for (size_t k = 0; k < c->key_length; k++) key[k] = hash[k] ^ (uint8_t)i;
        rc4(key, c->key_length, user, 32);
    }
    return try_user(c, user, 32);
}

/* ---- and from revision 5 ---- */

static void hash_256(int revision, const uint8_t *password, size_t n, const uint8_t salt[8], const uint8_t *user, uint8_t out[32]) {
    uint8_t input[127 + 8 + 48], k[64], *round;
    size_t extra = user ? 48 : 0;
    memcpy(input, password, n);
    memcpy(input + n, salt, 8);
    if (user) memcpy(input + n + 8, user, 48);
    SHA256(input, n + 8 + extra, k);
    if (revision >= 6 && (round = malloc(64 * (127 + 64 + 48)))) {
        size_t length = 32;
        for (int i = 0;; i++) {
            size_t one = n + length + extra;
            memcpy(round, password, n);
            memcpy(round + n, k, length);
            if (user) memcpy(round + n + length, user, 48);
            for (int r = 1; r < 64; r++) memcpy(round + (size_t)r * one, round, one);
            aes(true, k, 16, k + 16, round, one * 64);
            int sum = 0;
            for (int b = 0; b < 16; b++) sum += round[b];
            int last = round[one * 64 - 1];
            length = sum % 3 == 0 ? 32 : sum % 3 == 1 ? 48 : 64;
            digest(length == 32 ? "_CC_SHA256" : length == 48 ? "_CC_SHA384" : "_CC_SHA512", round, one * 64, k);
            if (i >= 63 && last <= i + 1 - 32) break;
        }
        free(round);
    }
    memcpy(out, k, 32);
}
static bool try_256(struct pdf_crypt *c, const uint8_t *password, size_t n) {
    static const uint8_t zero[16];
    if (n > 127) n = 127;
    for (int owner = 0; owner < 2; owner++) {
        const uint8_t *entry = owner ? c->owner : c->user, *user = owner ? c->user : NULL;
        uint8_t hash[32];
        hash_256(c->revision, password, n, entry + 32, user, hash);
        if (memcmp(hash, entry, 32)) continue;
        hash_256(c->revision, password, n, entry + 40, user, hash);
        memcpy(c->key, owner ? c->owner_key : c->user_key, 32);
        aes(false, hash, 32, zero, c->key, 32);
        return true;
    }
    return false;
}

bool pdf_crypt_unlock(struct pdf_crypt *c, const char *password) {
    size_t n = strlen(password);
    const uint8_t *p = (const uint8_t *)password;
    if (!c->unlocked) c->unlocked = c->revision >= 5 ? try_256(c, p, n) : try_user(c, p, n) || try_owner(c, p, n);
    if (!c->unlocked && c->revision == 4 && c->key_length < 16) {    /* always 128 bits, whatever the file says */
        size_t said = c->key_length;
        c->key_length = 16;
        c->unlocked = try_user(c, p, n) || try_owner(c, p, n);
        if (!c->unlocked) c->key_length = said;
    }
    return c->unlocked;
}
/* Where only the attached files are encrypted, the pages need no password. */
bool pdf_crypt_unlocked(const struct pdf_crypt *c) { return c->unlocked || (c->streams == NO_METHOD && c->strings == NO_METHOD); }
int32_t pdf_crypt_permissions(const struct pdf_crypt *c) { return c->permissions; }
void pdf_crypt_free(struct pdf_crypt *c) { free(c); }

size_t pdf_decrypt(const struct pdf_crypt *c, int number, int generation, const char *by, uint8_t *bytes, size_t n) {
    size_t ignored;
    enum method m = !strcmp(by, "StmF") ? c->streams : !strcmp(by, "StrF") ? c->strings : named_method(c->dictionary, by, &ignored);
    if (m == NO_METHOD || !c->unlocked) return n;
    uint8_t key[32], text[16 + 5 + 4];
    size_t length = c->key_length;
    memcpy(key, c->key, sizeof key);
    if (m != AES256) {                                          /* a key of the object's own */
        memcpy(text, c->key, length);
        for (int i = 0; i < 3; i++) text[length + (size_t)i] = (uint8_t)(number >> (8 * i));
        for (int i = 0; i < 2; i++) text[length + 3 + (size_t)i] = (uint8_t)(generation >> (8 * i));
        if (m == AES128) memcpy(text + length + 5, "sAlT", 4);
        MD5(text, length + (m == AES128 ? 9 : 5), key);
        length = length + 5 > 16 ? 16 : length + 5;
    }
    if (m == RC4) { rc4(key, length, bytes, n); return n; }
    if (n < 32) return 0;                                       /* the starting vector, and whole blocks */
    uint8_t iv[16];
    memcpy(iv, bytes, 16);
    n = (n - 16) & ~(size_t)15;
    memmove(bytes, bytes + 16, n);
    aes(false, key, length, iv, bytes, n);
    size_t pad = bytes[n - 1];
    return pad && pad <= 16 ? n - pad : n;
}
