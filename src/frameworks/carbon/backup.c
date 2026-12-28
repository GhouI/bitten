/* CoreServices' Backup Core: which files Time Machine should skip.
 *
 * A file excluded by item carries an extended attribute holding a binary
 * property list with the string "com.apple.backupd"; that attribute is all
 * CSBackupSetItemExcluded reads and writes. Excluding by path edits a
 * system-wide list that only an administrator may change. There is no
 * backup service here to own such a list, so that form is refused. */
#include <errno.h>
#include <stdbool.h>
#include <string.h>
#include <sys/stat.h>

#include "../corefoundation/cf.h"

#define EXCLUDE_NAME "com.apple.metadata:com_apple_backup_excludeItem"
enum { paramErr = -50, afpAccessDenied = -5000, POSIX_ERROR_BASE = 100000 };

static const uint8_t exclude_value[] =
    "bplist00"
    "\x5f\x10\x11" "com.apple.backupd"                     /* an ASCII string of 17 characters */
    "\x08"                                                  /* offset table */
    "\0\0\0\0\0\0" "\x01\x01" "\0\0\0\0\0\0\0\x01"          /* offset and reference sizes, count */
    "\0\0\0\0\0\0\0\0" "\0\0\0\0\0\0\0\x1c";                /* root object, offset table's place */

static bool item_path(const void *url, char *path) {
    typedef Boolean (*path_fn)(const void *, Boolean, uint8_t *, CFIndex);
    path_fn fn = (path_fn)dx_registry_lookup("_CFURLGetFileSystemRepresentation");
    return url && fn && fn(url, 1, (uint8_t *)path, PATH_MAX);
}
static int32_t last_error(void) {
    int *(*error)(void) = (int *(*)(void))dx_registry_lookup("___error");
    return POSIX_ERROR_BASE + (error ? *error() : 0);
}

static int32_t d_CSBackupSetItemExcluded(const void *item, Boolean exclude, Boolean by_path) {
    char path[PATH_MAX];
    if (!item_path(item, path)) return paramErr;
    if (by_path) return afpAccessDenied;
    int (*set)(const char *, const char *, const void *, size_t, uint32_t, int) = dx_registry_lookup("_setxattr");
    int (*removex)(const char *, const char *, int) = dx_registry_lookup("_removexattr");
    if (exclude)
        return set(path, EXCLUDE_NAME, exclude_value, sizeof exclude_value - 1, 0, 0) < 0 ? last_error() : 0;
    if (removex(path, EXCLUDE_NAME, 0) == 0) return 0;
    int32_t error = last_error();
    return error == POSIX_ERROR_BASE + 93 ? 0 : error; /* ENOATTR: it was not excluded */
}
DX_FN(CSBackupSetItemExcluded);

static Boolean d_CSBackupIsItemExcluded(const void *item, Boolean *by_path) {
    char path[PATH_MAX];
    if (by_path) *by_path = 0;
    if (!item_path(item, path)) return 0;
    ssize_t (*get)(const char *, const char *, void *, size_t, uint32_t, int) = dx_registry_lookup("_getxattr");
    /* An excluded folder excludes what is in it. */
    for (;;) {
        if (get(path, EXCLUDE_NAME, NULL, 0, 0, 0) >= 0) return 1;
        char *slash = strrchr(path, '/');
        if (!slash || slash == path) return 0;
        *slash = 0;
    }
}
DX_FN(CSBackupIsItemExcluded);
