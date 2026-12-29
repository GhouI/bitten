/* File Manager calls by file reference: folders, details, listings, forks,
 * aliases and copies.
 *
 * A file reference is 80 opaque bytes. Here they hold a number for a path in
 * a table that lives as long as the program, so a reference is good for as
 * long as macOS's is: until the process ends. */
#define _GNU_SOURCE
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <ftw.h>
#include <limits.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#include "carbon.h"

enum {
    ioErr = -36, eofErr = -39, posErr = -40, fBsyErr = -47, permErr = -54, errFSBadForkRef = -1404, errFSNotAFolder = -1407,
    errFSForkNotFound = -1409, errFSNameTooLong = -1410, errFSBadPosMode = -1412, errFSNoMoreItems = -1417, errFSRefsDifferent = -1420,
    errFSBadIteratorFlags = -1422, notAFileErr = -1302, tmfoErr = -42,
};
#define COUNT(a) (sizeof(a) / sizeof *(a))
static OSErr error_of(int e) {
    return e == ENOENT ? fnfErr : e == EACCES || e == EPERM || e == EROFS ? permErr : e == EEXIST || e == ENOTEMPTY ? dupFNErr : e == ENOMEM ? memFullErr : e == EMFILE ? tmfoErr
           : e == EBUSY ? fBsyErr : e == ENAMETOOLONG ? errFSNameTooLong : ioErr;
}

_Static_assert(sizeof(struct fs_ref) == 80, "FSRef is 80 bytes");
#define REF_MAGIC 0x42465352u

static pthread_mutex_t paths_lock = PTHREAD_MUTEX_INITIALIZER;
/* A reference is to a file, not to its name: once another file has the
 * name, or none does, the reference no longer resolves. */
static struct place { char *path; dev_t device; ino_t inode; } *places;
static uint32_t place_count;

static OSStatus make_ref(const char *path, struct fs_ref *out) {
    char full[PATH_MAX];
    if (!path || !out) return paramErr;
    /* The file itself must exist, but a link stays a link. */
    char *copy = strdup(path), *slash = copy ? strrchr(copy, '/') : NULL;
    struct stat st;
    OSStatus status = !copy ? memFullErr : lstat(path, &st) ? fnfErr : noErr;
    if (!status && slash && slash[1] && strcmp(slash + 1, ".") && strcmp(slash + 1, "..")) {
        *slash = 0;
        if (!realpath(slash == copy ? "/" : copy, full)) status = dirNFErr;
        else if (snprintf(full + strlen(full), sizeof full - strlen(full), "%s%s", strcmp(full, "/") ? "/" : "", slash + 1) >= PATH_MAX) status = paramErr;
    } else if (!status && (!realpath(path, full) || stat(full, &st))) {
        status = fnfErr;
    }
    free(copy);
    if (status) return status;
    pthread_mutex_lock(&paths_lock);
    uint32_t i = 0;
    while (i < place_count && (places[i].device != st.st_dev || places[i].inode != st.st_ino || strcmp(places[i].path, full))) i++;
    if (i == place_count) {
        struct place *more = place_count % 64 ? places : realloc(places, (place_count + 64) * sizeof *places);
        char *kept = strdup(full);
        if (more) places = more;
        if (more && kept) places[place_count++] = (struct place){kept, st.st_dev, st.st_ino};
        else { free(kept); status = memFullErr; }
    }
    pthread_mutex_unlock(&paths_lock);
    if (!status) *out = (struct fs_ref){REF_MAGIC, i, {0}};
    return status;
}
const char *carbon_path_of(const struct fs_ref *ref) {
    if (!ref || ref->magic != REF_MAGIC) return NULL;
    pthread_mutex_lock(&paths_lock);
    struct place p = ref->number < place_count ? places[ref->number] : (struct place){0};
    pthread_mutex_unlock(&paths_lock);
    struct stat st;
    return p.path && !lstat(p.path, &st) && st.st_dev == p.device && st.st_ino == p.inode ? p.path : NULL;
}
static OSStatus d_FSPathMakeRef(const char *path, struct fs_ref *ref, Boolean *dir) {
    struct stat st;
    OSStatus status = make_ref(path, ref);
    if (!status && dir) *dir = !stat(path, &st) && S_ISDIR(st.st_mode);
    return status;
}
DX_FN(FSPathMakeRef);
static OSStatus d_FSPathMakeRefWithOptions(const char *path, uint32_t options, struct fs_ref *ref, Boolean *dir) {
    char full[PATH_MAX];
    /* Links are followed unless option 1 says not to. */
    return d_FSPathMakeRef(options & 1 || !path || !realpath(path, full) ? path : full, ref, dir);
}
DX_FN(FSPathMakeRefWithOptions);
static OSStatus d_FSRefMakePath(const struct fs_ref *ref, char *out, uint32_t size) {
    const char *p = carbon_path_of(ref);
    if (!p || !out) return p ? paramErr : fnfErr;
    if (strlen(p) >= size) return -2110; /* pathTooLongErr */
    strcpy(out, p);
    return noErr;
}
DX_FN(FSRefMakePath);
static OSErr d_FSCompareFSRefs(const struct fs_ref *a, const struct fs_ref *b) {
    const char *x = carbon_path_of(a), *y = carbon_path_of(b);
    return !x || !y ? paramErr : strcmp(x, y) ? errFSRefsDifferent : noErr;
}
DX_FN(FSCompareFSRefs);
typedef Boolean (*url_to_path)(const void *, Boolean, uint8_t *, CFIndex);
typedef const void *(*path_to_url)(const void *, const uint8_t *, CFIndex, Boolean);
static Boolean d_CFURLGetFSRef(const void *url, struct fs_ref *ref) {
    char path[PATH_MAX];
    static url_to_path get;
    if (!get) get = (url_to_path)dx_registry_lookup("_CFURLGetFileSystemRepresentation");
    return url && ref && get(url, 1, (uint8_t *)path, sizeof path) && !make_ref(path, ref);
}
DX_FN(CFURLGetFSRef);
static const void *url_for(const char *path) {
    struct stat st;
    static path_to_url make;
    if (!make) make = (path_to_url)dx_registry_lookup("_CFURLCreateFromFileSystemRepresentation");
    return make(NULL, (const uint8_t *)path, (CFIndex)strlen(path), !stat(path, &st) && S_ISDIR(st.st_mode));
}
static const void *d_CFURLCreateFromFSRef(const void *allocator, const struct fs_ref *ref) {
    (void)allocator;
    const char *p = carbon_path_of(ref);
    return p ? url_for(p) : NULL;
}
DX_FN(CFURLCreateFromFSRef);

static OSErr d_FSFindFolder(int16_t volume, uint32_t type, Boolean create, struct fs_ref *ref) {
    static const struct { uint32_t code; const char *home, *shared; } folders[] = {
        {CODE('p', 'r', 'e', 'f'), "Library/Preferences", "/Library/Preferences"},
        {CODE('a', 's', 'u', 'p'), "Library/Application Support", "/Library/Application Support"},
        {CODE('c', 'a', 'c', 'h'), "Library/Caches", "/Library/Caches"},
        {CODE('d', 'e', 's', 'k'), "Desktop", NULL}, {CODE('s', 'd', 's', 'k'), "Desktop", NULL},
        {CODE('d', 'o', 'c', 's'), "Documents", NULL}, {CODE('d', 'o', 'w', 'n'), "Downloads", NULL},
        {CODE(0xb5, 'd', 'o', 'c'), "Music", NULL}, {CODE('p', 'd', 'o', 'c'), "Pictures", NULL}, {CODE('m', 'd', 'o', 'c'), "Movies", NULL},
        {CODE('c', 'u', 's', 'r'), "", NULL}, {CODE('d', 'l', 'i', 'b'), "Library", "/Library"}, {CODE('l', 'o', 'g', 's'), "Library/Logs", "/Library/Logs"},
        {CODE('f', 'o', 'n', 't'), "Library/Fonts", "/Library/Fonts"}, {CODE('t', 'r', 's', 'h'), ".Trash", NULL},
        {CODE('c', 'm', 'p', 'd'), "Library/Audio/Plug-Ins/Components", "/Library/Audio/Plug-Ins/Components"},
        {CODE('a', 'p', 'p', 's'), "Applications", "/Applications"}, {CODE('t', 'e', 'm', 'p'), NULL, "/tmp"}, {CODE('r', 'o', 'o', 't'), NULL, "/"},
        {CODE('u', 's', 'r', 's'), NULL, "/Users"}, {CODE('s', 'd', 'a', 't'), NULL, "/Users/Shared"}};
    for (size_t i = 0; i < COUNT(folders); i++) {
        if (folders[i].code != type) continue;
        char path[PATH_MAX];
        const char *home = getenv("HOME");
        bool shared = !folders[i].home || (volume != -32763 && volume != -32768 && folders[i].shared); /* user domain, boot disk */
        if (shared) snprintf(path, sizeof path, "%s", folders[i].shared);
        else snprintf(path, sizeof path, "%s%s%s", home ? home : "", *folders[i].home ? "/" : "", folders[i].home);
        if (create)
            for (char *p = path + 1; *p; p++) {
                char c = p[1];
                if (c && c != '/') continue;
                p[1] = 0;
                mkdir(path, 0755);
                p[1] = c;
                if (!c) break;
            }
        return (OSErr)make_ref(path, ref);
    }
    return dirNFErr;
}
DX_FN(FSFindFolder);
static OSErr d_FSResolveAliasFile(struct fs_ref *ref, Boolean chains, Boolean *dir, Boolean *aliased) {
    (void)chains;
    char full[PATH_MAX];
    struct stat st;
    const char *p = carbon_path_of(ref);
    if (dir) *dir = 0;
    if (aliased) *aliased = 0;
    if (!p || stat(p, &st) || !realpath(p, full)) return fnfErr;
    if (dir) *dir = S_ISDIR(st.st_mode);
    if (aliased) *aliased = strcmp(p, full) != 0;
    return (OSErr)make_ref(full, ref);
}
DX_FN(FSResolveAliasFile);
static OSErr d_FSResolveAliasFileWithMountFlags(struct fs_ref *ref, Boolean chains, Boolean *dir, Boolean *aliased, unsigned long flags) {
    (void)flags;
    return d_FSResolveAliasFile(ref, chains, dir, aliased);
}
DX_FN(FSResolveAliasFileWithMountFlags);
/* The volumes are the host's root alone: its details are not kept, only its name and place. */
static OSErr d_FSGetVolumeInfo(int16_t volume, unsigned long index, int16_t *actual, uint32_t which, void *info, uint16_t *name, struct fs_ref *root) {
    static const char title[] = "Macintosh HD";
    if (index > 1 || (!index && volume && volume != -100)) return nsvErr;
    if (which && info) return paramErr;
    if (actual) *actual = -100;
    if (name) {
        name[0] = sizeof title - 1;
        for (size_t i = 0; i + 1 < sizeof title; i++) name[i + 1] = (uint16_t)title[i];
    }
    return root ? (OSErr)make_ref("/", root) : noErr;
}
DX_FN(FSGetVolumeInfo);
/* No volume's device or abilities are known. */
static OSStatus d_FSGetVolumeParms(int16_t volume, void *info, size_t size) {
    if (info) memset(info, 0, size);
    return volume && volume != -100 ? nsvErr : paramErr;
}
DX_FN(FSGetVolumeParms);
#pragma pack(push, 2)
struct utc_time { uint16_t high; uint32_t low; uint16_t fraction; }; /* seconds since 1904 */
struct catalog_info {
    uint16_t flags;
    int16_t volume;
    uint32_t parent, node;
    uint8_t sharing, privileges, reserved[2];
    struct utc_time created, modified, changed, accessed, backed_up;
    uint32_t user, group;
    uint8_t reserved_access, access;
    uint16_t mode;
    void *security;
    uint8_t finder[32];
    uint64_t data_size, data_on_disk, resource_size, resource_on_disk;
    uint32_t valence, encoding;
};
#pragma pack(pop)
_Static_assert(sizeof(struct catalog_info) == 148, "FSCatalogInfo is 148 bytes");
static struct utc_time utc_time(struct timespec t) {
    uint64_t s = (uint64_t)t.tv_sec + 2082844800u;
    return (struct utc_time){(uint16_t)(s >> 32), (uint32_t)s, (uint16_t)((uint64_t)t.tv_nsec * 65536 / 1000000000)};
}
/* A name of up to 255 UTF-16 units after their count. What is a slash to the
 * Finder is a colon on disk, and the other way round. */
static void give_name(const char *path, uint16_t *name) {
    const char *last = strrchr(path, '/');
    struct cf_string *text = d_CFStringCreateWithCString(NULL, !path[1] ? "Macintosh HD" : last ? last + 1 : path, CF_UTF8);
    CFIndex n = text ? d_CFStringGetLength(text) : 0;
    if (n > 255) n = 255;
    name[0] = (uint16_t)n;
    if (n) d_CFStringGetCharacters(text, (CFRange){0, n}, name + 1);
    for (CFIndex i = 1; i <= n; i++) if (name[i] == ':') name[i] = '/';
    if (text) d_CFRelease(text);
}
/* All that is known, whichever parts are asked for. FSSpecs are not made. */
static OSErr d_FSGetCatalogInfo(const struct fs_ref *ref, uint32_t which, struct catalog_info *info, uint16_t *name, void *spec, struct fs_ref *parent) {
    const char *p = carbon_path_of(ref);
    struct stat st;
    if (!p || lstat(p, &st)) return fnfErr;
    if (spec) return paramErr;
    const char *last = strrchr(p, '/');
    if (name) give_name(p, name);
    if (which && info) {
        *info = (struct catalog_info){
            .flags = S_ISDIR(st.st_mode) ? 0x10 : 0, .volume = -100, .node = (uint32_t)st.st_ino,
            .created = utc_time(st.st_mtim), .modified = utc_time(st.st_mtim), .changed = utc_time(st.st_ctim), .accessed = utc_time(st.st_atim),
            .user = st.st_uid, .group = st.st_gid, .mode = (uint16_t)st.st_mode,
            .data_size = S_ISDIR(st.st_mode) ? 0 : (uint64_t)st.st_size, .data_on_disk = S_ISDIR(st.st_mode) ? 0 : (uint64_t)st.st_blocks * 512};
        info->access = (uint8_t)(!access(p, R_OK) << 2 | !access(p, W_OK) << 1 | !access(p, X_OK));
    }
    if (!parent) return noErr;
    char up[PATH_MAX];
    snprintf(up, sizeof up, "%.*s", last == p ? 1 : (int)(last - p), p);
    return p[1] ? (OSErr)make_ref(up, parent) : noErr;
}
DX_FN(FSGetCatalogInfo);


static OSErr child_path(const struct fs_ref *folder, const uint16_t *name, unsigned long n, char out[PATH_MAX]) {
    const char *p = carbon_path_of(folder);
    struct stat st;
    if (!p) return fnfErr;
    if (stat(p, &st) || !S_ISDIR(st.st_mode)) return errFSNotAFolder;
    if (!n || !name) return paramErr;
    if (n > 255) return errFSNameTooLong;
    struct cf_string *s = d_CFStringCreateWithCharacters(NULL, name, (CFIndex)n);
    char text[1024];
    Boolean fits = s && d_CFStringGetCString(s, text, sizeof text, CF_UTF8);
    d_CFRelease(s);
    if (!fits) return errFSNameTooLong;
    for (char *c = text; *c; c++) *c = *c == '/' ? ':' : *c == ':' ? '/' : *c;
    if (strchr(text, '/')) return paramErr;
    return snprintf(out, PATH_MAX, "%s/%s", p[1] ? p : "", text) < PATH_MAX ? noErr : errFSNameTooLong;
}
static OSErr d_FSMakeFSRefUnicode(const struct fs_ref *folder, unsigned long n, const uint16_t *name, uint32_t encoding, struct fs_ref *out) {
    char path[PATH_MAX];
    OSErr error = child_path(folder, name, n, path);
    return error ? error : (OSErr)make_ref(path, out);
}
DX_FN(FSMakeFSRefUnicode);
/* FSRefParam, as far as this call uses it. */
#pragma pack(push, 2)
struct ref_param {
    uint8_t head[28];
    int16_t result;
    uint8_t more[14];
    const struct fs_ref *ref;
    uint8_t which[12];
    unsigned long name_length;
    const uint16_t *name;
    uint8_t infos[20];
    struct fs_ref *made;
    uint32_t encoding;
    uint8_t rest[8];
};
#pragma pack(pop)
_Static_assert(offsetof(struct ref_param, ref) == 44 && offsetof(struct ref_param, name_length) == 64 && offsetof(struct ref_param, made) == 100 &&
                   sizeof(struct ref_param) == 120, "FSRefParam");
static OSErr d_PBMakeFSRefUnicodeSync(struct ref_param *p) {
    return p ? p->result = d_FSMakeFSRefUnicode(p->ref, p->name_length, p->name, p->encoding, p->made) : paramErr;
}
DX_FN(PBMakeFSRefUnicodeSync);

/* ---- forks ---- */

static OSErr d_FSGetDataForkName(uint16_t *name) {
    if (!name) return paramErr;
    name[0] = 0;
    return noErr;
}
DX_FN(FSGetDataForkName);
static const char resource_fork[] = "RESOURCE_FORK";
static OSErr d_FSGetResourceForkName(uint16_t *name) {
    if (!name) return paramErr;
    name[0] = sizeof resource_fork - 1;
    for (size_t i = 0; i < name[0]; i++) name[i + 1] = (uint16_t)resource_fork[i];
    return noErr;
}
DX_FN(FSGetResourceForkName);

/* A fork's number is one past its place here. */
static struct { int fd; bool open; } forks[256];
static pthread_mutex_t forks_lock = PTHREAD_MUTEX_INITIALIZER;
static int fork_fd(int32_t number) {
    pthread_mutex_lock(&forks_lock);
    int fd = number > 0 && number <= (int32_t)COUNT(forks) && forks[number - 1].open ? forks[number - 1].fd : -1;
    pthread_mutex_unlock(&forks_lock);
    return fd;
}
/* Files here have a data fork alone. */
static OSErr d_FSOpenFork(const struct fs_ref *ref, unsigned long n, const uint16_t *name, int8_t permission, int32_t *number) {
    const char *p = carbon_path_of(ref);
    struct stat st;
    if (!number || (n && !name)) return paramErr;
    *number = 0;
    if (!p || stat(p, &st)) return fnfErr;
    if (n) return errFSForkNotFound;
    if (S_ISDIR(st.st_mode)) return notAFileErr;
    int want = permission & 3;                        /* fsCurPerm, fsRdPerm, fsWrPerm, fsRdWrPerm */
    int fd = open(p, (want == 1 ? O_RDONLY : want == 2 ? O_WRONLY : O_RDWR) | O_CLOEXEC);
    if (fd < 0 && !want) fd = open(p, O_RDONLY | O_CLOEXEC);
    if (fd < 0) return error_of(errno);
    pthread_mutex_lock(&forks_lock);
    size_t i = 0;
    while (i < COUNT(forks) && forks[i].open) i++;
    if (i < COUNT(forks)) forks[i].fd = fd, forks[i].open = true, *number = (int32_t)i + 1;
    pthread_mutex_unlock(&forks_lock);
    if (*number) return noErr;
    close(fd);
    return tmfoErr;
}
DX_FN(FSOpenFork);
static OSErr d_FSCloseFork(int32_t number) {
    int fd = -1;
    pthread_mutex_lock(&forks_lock);
    if (number > 0 && number <= (int32_t)COUNT(forks) && forks[number - 1].open) fd = forks[number - 1].fd, forks[number - 1].open = false;
    pthread_mutex_unlock(&forks_lock);
    if (fd < 0) return errFSBadForkRef;
    return close(fd) ? error_of(errno) : noErr;
}
DX_FN(FSCloseFork);
static OSErr d_FSGetForkSize(int32_t number, int64_t *size) {
    struct stat st;
    int fd = fork_fd(number);
    if (fd < 0) return errFSBadForkRef;
    if (!size) return paramErr;
    if (fstat(fd, &st)) return error_of(errno);
    *size = st.st_size;
    return noErr;
}
DX_FN(FSGetForkSize);
static OSErr d_FSGetForkPosition(int32_t number, int64_t *position) {
    int fd = fork_fd(number);
    if (fd < 0) return errFSBadForkRef;
    if (!position) return paramErr;
    off_t at = lseek(fd, 0, SEEK_CUR);
    if (at < 0) return error_of(errno);
    *position = at;
    return noErr;
}
DX_FN(FSGetForkPosition);
/* fsAtMark, fsFromStart, fsFromLEOF, fsFromMark; the bits above are about caches. */
static OSErr place_fork(int fd, uint16_t mode, int64_t offset) {
    static const int from[] = {SEEK_CUR, SEEK_SET, SEEK_END, SEEK_CUR};
    if (mode & 0xff00 || mode & 0x0c) return errFSBadPosMode;
    if (!(mode & 3)) return noErr;
    return lseek(fd, offset, from[mode & 3]) < 0 ? posErr : noErr;
}
static OSErr d_FSSetForkPosition(int32_t number, uint16_t mode, int64_t offset) {
    int fd = fork_fd(number);
    return fd < 0 ? errFSBadForkRef : place_fork(fd, mode, offset);
}
DX_FN(FSSetForkPosition);
static OSErr transfer(int32_t number, uint16_t mode, int64_t offset, unsigned long n, void *into, const void *out_of, unsigned long *actual) {
    int fd = fork_fd(number);
    if (actual) *actual = 0;
    if (fd < 0) return errFSBadForkRef;
    if (n && !into && !out_of) return paramErr;
    OSErr error = place_fork(fd, mode, offset);
    unsigned long done = 0;
    while (!error && done < n) {
        ssize_t r = into ? read(fd, (char *)into + done, n - done) : write(fd, (const char *)out_of + done, n - done);
        if (r > 0) done += (unsigned long)r;
        else if (!r) error = eofErr;
        else if (errno != EINTR) error = error_of(errno);
    }
    if (actual) *actual = done;
    return error;
}
static OSErr d_FSReadFork(int32_t number, uint16_t mode, int64_t offset, unsigned long n, void *out, unsigned long *actual) {
    return transfer(number, mode, offset, n, out, NULL, actual);
}
DX_FN(FSReadFork);
static OSErr d_FSWriteFork(int32_t number, uint16_t mode, int64_t offset, unsigned long n, const void *bytes, unsigned long *actual) {
    return transfer(number, mode, offset, n, NULL, bytes, actual);
}
DX_FN(FSWriteFork);

/* ---- what a folder holds ---- */

struct listing { char **paths; size_t count, room, at; };
static OSErr list_folder(struct listing *l, const char *path, bool below) {
    DIR *d = opendir(path);
    if (!d) return error_of(errno);
    OSErr error = noErr;
    for (struct dirent *e; !error && (e = readdir(d));) {
        char *full;
        if (!strcmp(e->d_name, ".") || !strcmp(e->d_name, "..")) continue;
        if (asprintf(&full, "%s/%s", path[1] ? path : "", e->d_name) < 0) { error = memFullErr; break; }
        if (l->count == l->room) {
            char **more = realloc(l->paths, (l->room = l->room * 2 + 32) * sizeof *more);
            if (!more) { free(full); error = memFullErr; break; }
            l->paths = more;
        }
        l->paths[l->count++] = full;
        struct stat st;
        /* a folder below that may not be read is listed and left */
        if (below && !lstat(full, &st) && S_ISDIR(st.st_mode)) { OSErr inner = list_folder(l, full, true); if (inner == memFullErr) error = inner; }
    }
    closedir(d);
    return error;
}
static OSErr d_FSCloseIterator(struct listing *l) {
    if (!l) return paramErr;
    while (l->count) free(l->paths[--l->count]);
    free(l->paths);
    free(l);
    return noErr;
}
DX_FN(FSCloseIterator);
static OSErr d_FSOpenIterator(const struct fs_ref *folder, uint32_t flags, struct listing **out) {
    const char *p = carbon_path_of(folder);
    struct stat st;
    if (!out) return paramErr;
    *out = NULL;
    if (!p || stat(p, &st)) return fnfErr;
    if (!S_ISDIR(st.st_mode)) return errFSNotAFolder;
    if (flags > 1) return errFSBadIteratorFlags;      /* kFSIterateFlat, kFSIterateSubtree */
    struct listing *l = calloc(1, sizeof *l);
    if (!l) return memFullErr;
    OSErr error = list_folder(l, p, flags);
    if (error) d_FSCloseIterator(l);
    else *out = l;
    return error;
}
DX_FN(FSOpenIterator);
static OSErr d_FSGetCatalogInfoBulk(struct listing *l, unsigned long max, unsigned long *actual, Boolean *changed, uint32_t which,
                                    struct catalog_info *infos, struct fs_ref *refs, void *specs, uint16_t (*names)[256]) {
    if (!l || !max || !actual || specs) return paramErr;
    unsigned long n = 0;
    if (changed) *changed = 0;
    while (n < max && l->at < l->count) {
        struct fs_ref ref;
        const char *p = l->paths[l->at++];
        /* one that has gone since is passed over */
        if (make_ref(p, &ref) || d_FSGetCatalogInfo(&ref, which, infos ? infos + n : NULL, names ? names[n] : NULL, NULL, NULL)) continue;
        if (refs) refs[n] = ref;
        n++;
    }
    *actual = n;
    return n < max ? errFSNoMoreItems : noErr;
}
DX_FN(FSGetCatalogInfoBulk);

/* ---- aliases ---- */

/* AliasRecord: whose it is, its size, then what only the Alias Manager reads.
 * Ours holds the target's path and, when made from a file, the way to it from
 * there. One written by a Mac is not read. */
struct alias { uint32_t user; uint16_t size; char mark[4]; uint16_t folder, from_length; char text[]; } __attribute__((packed));
static const char alias_mark[4] = {'B', 'n', 'a', '1'};

static OSErr d_FSNewAlias(const struct fs_ref *from, const struct fs_ref *target, struct handle **out) {
    const char *p = carbon_path_of(target), *f = from ? carbon_path_of(from) : "";
    struct stat st;
    if (!out) return paramErr;
    *out = NULL;
    if (!p || !f || lstat(p, &st)) return fnfErr;
    size_t size = sizeof(struct alias) + strlen(f) + 1 + strlen(p) + 1;
    struct handle *h = d_NewHandleClear((long)size);
    if (!h) return memFullErr;
    struct alias *a = (struct alias *)h->block;
    a->size = (uint16_t)size;
    memcpy(a->mark, alias_mark, sizeof a->mark);
    a->folder = S_ISDIR(st.st_mode), a->from_length = (uint16_t)strlen(f);
    strcpy(a->text, f);
    strcpy(a->text + strlen(f) + 1, p);
    *out = h;
    return noErr;
}
DX_FN(FSNewAlias);
static const struct alias *read_alias(const struct handle *h, const char **target) {
    const struct alias *a = h && h->block && h->size > (long)sizeof *a ? (const struct alias *)h->block : NULL;
    if (!a || memcmp(a->mark, alias_mark, sizeof a->mark) || a->size > h->size || sizeof *a + a->from_length + 2 > a->size || h->block[a->size - 1]) return NULL;
    *target = a->text + a->from_length + 1;
    return a;
}
/* Where it was made to point to; when nothing is there, the same way from
 * where the file it was made from is now. */
static OSErr d_FSResolveAlias(const struct fs_ref *from, const struct handle *h, struct fs_ref *target, Boolean *changed) {
    const char *path, *f = from ? carbon_path_of(from) : NULL;
    const struct alias *a = read_alias(h, &path);
    if (changed) *changed = 0;
    if (!a || !target) return paramErr;
    if (!make_ref(path, target)) return noErr;
    size_t same = 0;
    for (size_t i = 0; a->text[i] && a->text[i] == path[i]; i++) if (path[i] == '/') same = i + 1;
    if (!f || !same) return fnfErr;
    char moved[PATH_MAX];
    int up = 1;
    for (const char *c = a->text + same; *c; c++) up += *c == '/';
    size_t n = strlen(f);
    while (up && n) if (f[--n] == '/') up--;
    if (up || snprintf(moved, sizeof moved, "%.*s/%s", (int)n, f, path + same) >= PATH_MAX || make_ref(moved, target)) return fnfErr;
    if (changed) *changed = 1;
    return noErr;
}
DX_FN(FSResolveAlias);
#pragma pack(push, 2)
struct alias_info { struct utc_time volume_created, target_created; uint32_t type, creator, folder_id, node; uint16_t system, signature; uint8_t volume_flags[4]; Boolean is_folder; };
#pragma pack(pop)
/* Only that it is a folder, or not, is kept beside the names. */
static OSStatus d_FSCopyAliasInfo(const struct handle *h, uint16_t *name, uint16_t *volume, struct cf_string **path, uint32_t *which, struct alias_info *info) {
    const char *target;
    const struct alias *a = read_alias(h, &target);
    if (path) *path = NULL;
    if (which) *which = 0;
    if (!a) return paramErr;
    if (name) give_name(target, name);
    if (volume) give_name("/", volume);
    if (path) *path = d_CFStringCreateWithCString(NULL, target, CF_UTF8);
    if (info) {
        memset(info, 0, sizeof *info);
        info->is_folder = a->folder != 0;
        if (which) *which = 8;                        /* kFSAliasInfoIsDirectory */
    }
    return noErr;
}
DX_FN(FSCopyAliasInfo);

/* ---- copying, and volumes ---- */

enum { kFSFileOperationOverwrite = 1 };
static int remove_one(const char *path, const struct stat *st, int kind, struct FTW *at) { return remove(path); }
/* A file or everything in a folder, with its attributes and dates; a link
 * stays a link. */
static OSStatus copy_object(const char *source, const char *folder, const struct cf_string *name, char out[PATH_MAX], uint32_t options) {
    static int (*copyfile)(const char *, const char *, void *, uint32_t);
    char text[1024], real[PATH_MAX];
    struct stat st, there;
    if (lstat(source, &st)) return fnfErr;
    if (stat(folder, &there)) return dirNFErr;
    if (!S_ISDIR(there.st_mode)) return errFSNotAFolder;
    const char *last = strrchr(source, '/');
    if (!name) snprintf(text, sizeof text, "%s", last ? last + 1 : source);
    else {
        if (!d_CFStringGetCString(CF_STR(name), text, sizeof text, CF_UTF8)) return errFSNameTooLong;
        for (char *c = text; *c; c++) if (*c == '/') *c = ':';
    }
    if (!*text) return paramErr;
    if (snprintf(out, PATH_MAX, "%s/%s", folder, text) >= PATH_MAX) return errFSNameTooLong;
    /* not into itself, nor over itself */
    if (!realpath(folder, real)) return dirNFErr;
    size_t n = strlen(source);
    if (S_ISDIR(st.st_mode) && !strncmp(real, source, n) && (!real[n] || real[n] == '/')) return paramErr;
    if (!copyfile) copyfile = dx_registry_lookup("_copyfile");
    if (!copyfile) return ioErr;
    if (!lstat(out, &there)) {
        if (!(options & kFSFileOperationOverwrite) || (there.st_dev == st.st_dev && there.st_ino == st.st_ino)) return dupFNErr;
        if (nftw(out, remove_one, 32, FTW_DEPTH | FTW_PHYS)) return error_of(errno);
    }
    /* COPYFILE_ALL, RECURSIVE, and NOFOLLOW */
    return copyfile(source, out, NULL, 0xf | 1 << 15 | 1 << 18 | 1 << 19) ? error_of(errno) : noErr;
}
static OSStatus d_FSCopyObjectSync(const struct fs_ref *source, const struct fs_ref *folder, const struct cf_string *name, struct fs_ref *target, uint32_t options) {
    const char *from = carbon_path_of(source), *to = carbon_path_of(folder);
    char made[PATH_MAX];
    if (!from || !to) return from ? dirNFErr : fnfErr;
    OSStatus status = copy_object(from, to, name, made, options);
    return status || !target ? status : make_ref(made, target);
}
DX_FN(FSCopyObjectSync);
static OSStatus d_FSPathCopyObjectSync(const char *source, const char *folder, const struct cf_string *name, char **target, uint32_t options) {
    char made[PATH_MAX], real[PATH_MAX];
    if (target) *target = NULL;
    if (!source || !folder) return paramErr;
    struct stat st;
    /* the whole path, of which only the last part may be a link */
    if (lstat(source, &st)) return fnfErr;
    OSStatus status = copy_object(S_ISLNK(st.st_mode) || !realpath(source, real) ? source : real, folder, name, made, options);
    if (!status && target) *target = strdup(made);
    return status;
}
DX_FN(FSPathCopyObjectSync);

/* The one volume is the one the system runs from. */
static OSStatus d_FSEjectVolumeSync(int16_t volume, uint32_t options, int32_t *dissenter) {
    if (dissenter) *dissenter = 0;
    return volume == -100 ? fBsyErr : nsvErr;
}
DX_FN(FSEjectVolumeSync);
