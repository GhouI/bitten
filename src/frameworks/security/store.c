/* The login keychain's file. With a Secret Service it is bitten.keychain:
 * AES-256-GCM under a key that only the service keeps. Without one it is
 * bitten.plist, as readable as any file of the user's: a key beside it
 * would hide nothing. Once there is bitten.keychain nothing is written in
 * the clear again. Foundation (Keychain.m) knows what the items are. */
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <pwd.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <unistd.h>

#include "store.h"

#define SEALED "bitten.keychain"
#define PLAIN "bitten.plist"
static const char magic[8] = "bittenK1";
enum { NONCE = 12, TAG = 16, HEADER = sizeof magic + NONCE + TAG };

struct store {
    int folder, lock;
    bool plain, has_key; /* whether bitten.plist is there; how to write */
    uint8_t key[STORE_KEY_SIZE];
};
_Atomic bool sec_interaction = true;

static int32_t failure(void) {
    return errno == EACCES || errno == EPERM || errno == EROFS ? WRITE_PERMISSION : errno == ENOSPC || errno == EDQUOT ? DISK_FULL : IO_FAILED;
}
static bool there(int folder, const char *name) { return !faccessat(folder, name, F_OK, 0); }

/* ---- files ---- */

static int32_t read_file(int folder, const char *name, uint8_t **bytes, size_t *size) {
    struct stat st;
    int fd = openat(folder, name, O_RDONLY | O_CLOEXEC);
    *bytes = NULL;
    *size = 0;
    if (fd < 0) return failure();
    bool ok = !fstat(fd, &st) && (*bytes = malloc((size_t)st.st_size + 1));
    while (ok && *size < (size_t)st.st_size) {
        ssize_t n = read(fd, *bytes + *size, (size_t)st.st_size - *size);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) ok = false;
        else *size += (size_t)n;
    }
    close(fd);
    if (ok) return 0;
    free(*bytes);
    *bytes = NULL;
    return IO_FAILED;
}
/* The old file or the new one, whole, whatever happens meanwhile. */
static int32_t replace_file(int folder, const char *name, const uint8_t *bytes, size_t size) {
    char fresh[64];
    snprintf(fresh, sizeof fresh, "%s.new", name);
    unlinkat(folder, fresh, 0);
    int fd = openat(folder, fresh, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0600);
    if (fd < 0) return failure();
    int32_t status = 0;
    for (size_t at = 0; !status && at < size;) {
        ssize_t n = write(fd, bytes + at, size - at);
        if (n > 0) at += (size_t)n;
        else if (n == 0 || errno != EINTR) status = failure();
    }
    if (!status && fsync(fd)) status = failure();
    close(fd);
    if (!status && renameat(folder, fresh, folder, name)) status = failure();
    if (status) unlinkat(folder, fresh, 0);
    else fsync(folder);
    return status;
}

/* ---- sealing ---- */

typedef int gcm_encrypt(uint32_t, const void *, size_t, const void *, size_t, const void *, size_t, const void *, size_t, void *, void *, size_t);
typedef int gcm_decrypt(uint32_t, const void *, size_t, const void *, size_t, const void *, size_t, const void *, size_t, void *, const void *, size_t);

static bool unseal(const uint8_t *file, size_t size, const uint8_t key[STORE_KEY_SIZE], uint8_t *out) {
    gcm_decrypt *decrypt = dx_registry_lookup("_CCCryptorGCMOneshotDecrypt");
    const uint8_t *nonce = file + sizeof magic, *tag = nonce + NONCE;
    return !decrypt(0, key, STORE_KEY_SIZE, nonce, NONCE, magic, sizeof magic, file + HEADER, size - HEADER, out, tag, TAG);
}
static int32_t write_sealed(int folder, const uint8_t key[STORE_KEY_SIZE], const uint8_t *bytes, size_t size) {
    gcm_encrypt *encrypt = dx_registry_lookup("_CCCryptorGCMOneshotEncrypt");
    uint8_t *file = malloc(HEADER + size);
    if (!file) return SEC_ALLOCATE;
    uint8_t *nonce = file + sizeof magic, *tag = nonce + NONCE;
    memcpy(file, magic, sizeof magic);
    int32_t status = getentropy(nonce, NONCE) || encrypt(0, key, STORE_KEY_SIZE, nonce, NONCE, magic, sizeof magic, bytes, size, file + HEADER, tag, TAG)
                         ? IO_FAILED : replace_file(folder, SEALED, file, HEADER + size);
    free(file);
    return status;
}
static bool reads_back(int folder, const uint8_t key[STORE_KEY_SIZE], const uint8_t *bytes, size_t size) {
    uint8_t *file, *out = malloc(size + 1);
    size_t got;
    bool same = out && !read_file(folder, SEALED, &file, &got);
    if (same) {
        same = got == HEADER + size && unseal(file, got, key, out) && !memcmp(out, bytes, size);
        free(file);
    }
    if (out) explicit_bzero(out, size);
    free(out);
    return same;
}
/* bitten.plist, and what an interrupted write of it left behind. */
static void remove_plain(int folder) {
    int fd = openat(folder, ".", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    DIR *list = fd >= 0 ? fdopendir(fd) : NULL;
    for (struct dirent *e; list && (e = readdir(list));) {
        const char *rest = strncmp(e->d_name, PLAIN ".", sizeof PLAIN) ? NULL : e->d_name + sizeof PLAIN;
        if (rest && *rest && (!strcmp(rest, "new") || !rest[strspn(rest, "0123456789")])) unlinkat(folder, e->d_name, 0);
    }
    if (list) closedir(list);
    else if (fd >= 0) close(fd);
    unlinkat(folder, PLAIN, 0);
    fsync(folder);
}

/* ---- for Foundation ---- */

static void bitten_keychain_close(struct store *s) {
    if (!s) return;
    if (s->lock >= 0) close(s->lock);
    if (s->folder >= 0) close(s->folder);
    explicit_bzero(s, sizeof *s);
    free(s);
}
DX_EXPORT("_bitten_keychain_close", bitten_keychain_close);

static int32_t open_sealed(struct store *s, uint8_t keys[STORE_KEYS][STORE_KEY_SIZE], int count, struct cf_data **items) {
    uint8_t *file;
    size_t size;
    int32_t status = read_file(s->folder, SEALED, &file, &size);
    if (status) return status;
    uint8_t *out = size >= HEADER && !memcmp(file, magic, sizeof magic) ? malloc(size) : NULL;
    status = DECODE_FAILED;
    for (int k = 0; out && status && k < count; k++) {
        if (!unseal(file, size, keys[k], out)) continue;
        *items = d_CFDataCreate(NULL, out, (CFIndex)(size - HEADER));
        memcpy(s->key, keys[k], STORE_KEY_SIZE);
        s->has_key = true;
        status = 0;
    }
    if (out) explicit_bzero(out, size);
    free(out);
    free(file);
    if (status && !count) status = AUTHENTICATION_FAILED;
    if (status) dx_log(0, "security: ~/Library/Keychains/" SEALED " %s", count ? "is damaged or was made with another key"
                                                                              : "is locked with a key that the Secret Service no longer has");
    return status;
}
static int32_t read_plain(struct store *s, struct cf_data **out) {
    uint8_t *file;
    size_t size;
    int32_t status = read_file(s->folder, PLAIN, &file, &size);
    if (status) return status;
    *out = d_CFDataCreate(NULL, file, (CFIndex)size);
    explicit_bzero(file, size);
    free(file);
    return 0;
}
/* Shuts other processes and threads out until the store is closed. `items`
 * is what is stored; `older` is what bitten.plist has beside
 * bitten.keychain. With `move` set, items in the clear can be sealed now.
 * The user is only asked before the lock is taken, and not for the sake of
 * reading what is in the clear. */
enum { WRITES = 1, ADDS = 2, ASKS_NOTHING = 4 };
static int32_t bitten_keychain_open(const char *path, uint32_t flags, struct store **out, struct cf_data **items, struct cf_data **older, Boolean *move) {
    uint8_t keys[STORE_KEYS][STORE_KEY_SIZE] = {{0}};
    int count = 0;
    int32_t status = 0;
    struct store *s = calloc(1, sizeof *s);
    *out = NULL;
    *items = *older = NULL;
    *move = false;
    if (!s) return SEC_ALLOCATE;
    s->lock = -1;
    s->folder = open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    if (s->folder < 0) {
        status = errno == ENOENT && !(flags & ADDS) ? 0 : failure();
        goto done;
    }
    bool interact = sec_interaction && !(flags & ASKS_NOTHING), sealed;
    int32_t service;
    for (;;) {
        sealed = there(s->folder, SEALED);
        s->plain = there(s->folder, PLAIN);
        if (!sealed && !s->plain && !(flags & ADDS)) goto done;
        service = sec_service_keys(interact && (sealed || (flags & WRITES)), !sealed, keys, &count);
        s->lock = openat(s->folder, PLAIN ".lock", O_RDWR | O_CREAT | O_CLOEXEC, 0600);
        if (s->lock < 0) {
            status = failure();
            goto done;
        }
        while (flock(s->lock, LOCK_EX))
            if (errno != EINTR) {
                status = IO_FAILED;
                goto done;
            }
        if (sealed == there(s->folder, SEALED)) break;
        close(s->lock); /* another program was first */
    }
    s->plain = there(s->folder, PLAIN);
    if (sealed) {
        status = service == SERVICE_ABSENT ? NOT_AVAILABLE : service ? service : open_sealed(s, keys, count, items);
        if (!status && s->plain) status = read_plain(s, older);
        *move = *older != NULL;
        goto done;
    }
    if (s->plain) status = read_plain(s, items);
    if (!status && !service && count) {
        memcpy(s->key, keys[0], STORE_KEY_SIZE);
        s->has_key = true;
        *move = s->plain;
    } else if (!status && (flags & WRITES) && service != SERVICE_ABSENT) status = service ? service : NOT_AVAILABLE;
done:
    explicit_bzero(keys, sizeof keys);
    if (status) {
        d_CFRelease(*items);
        d_CFRelease(*older);
        *items = *older = NULL;
        *move = false;
        bitten_keychain_close(s);
    } else *out = s;
    return status;
}
DX_EXPORT("_bitten_keychain_open", bitten_keychain_open);

static int32_t bitten_keychain_write(struct store *s, const struct cf_data *items) {
    const uint8_t *bytes = d_CFDataGetBytePtr(items);
    size_t size = (size_t)d_CFDataGetLength(items);
    if (!s->has_key) {
        static _Atomic bool told;
        if (!atomic_exchange(&told, true))
            dx_log(0, "security: no Secret Service can be reached, so passwords are saved unencrypted, in a file only you can read (~/Library/Keychains/" PLAIN ")");
        return replace_file(s->folder, PLAIN, bytes, size);
    }
    int32_t status = write_sealed(s->folder, s->key, bytes, size);
    if (status || !s->plain) return status;
    if (!reads_back(s->folder, s->key, bytes, size)) return IO_FAILED;
    remove_plain(s->folder);
    s->plain = false;
    return 0;
}
DX_EXPORT("_bitten_keychain_write", bitten_keychain_write);

/* ---- for the older calls ---- */

static bool in_folder(const char *name) {
    char path[PATH_MAX];
    const char *home = getenv("HOME");
    const struct passwd *user = home && *home ? NULL : getpwuid(getuid());
    if (user) home = user->pw_dir;
    snprintf(path, sizeof path, "%s/Library/Keychains/%s", home ? home : "", name);
    return !access(path, F_OK);
}
bool sec_store_exists(void) { return in_folder(SEALED) || in_folder(PLAIN); }
bool sec_store_locked(void) {
    uint8_t keys[STORE_KEYS][STORE_KEY_SIZE] = {{0}};
    int count;
    bool locked = in_folder(SEALED) && sec_service_keys(false, false, keys, &count) == INTERACTION_NOT_ALLOWED;
    explicit_bzero(keys, sizeof keys);
    return locked;
}
