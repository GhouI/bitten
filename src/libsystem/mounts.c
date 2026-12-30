/* Mount metadata from the current Linux mount namespace, for consumers of
 * Darwin volume APIs. Parses /proc/self/mounts (falling back to /proc/mounts)
 * with dynamic line buffering and octal unescaping (\040, \011, \012, \134). */
#define _GNU_SOURCE
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>

#include "dx.h"

static bool path_under(const char *path, const char *parent) {
    size_t n = strlen(parent);
    return !strncmp(path, parent, n) && (path[n] == '/' || !path[n]);
}

static bool is_pseudo_fstype(const char *type) {
    static const char *const pseudo[] = {
        "autofs", "binfmt_misc", "bpf", "cgroup", "cgroup2", "configfs",
        "debugfs", "devpts", "devtmpfs", "efivarfs", "fusectl", "hugetlbfs",
        "mqueue", "nsfs", "proc", "pstore", "rpc_pipefs", "securityfs",
        "sysfs", "tracefs",
    };
    for (size_t i = 0; i < sizeof pseudo / sizeof *pseudo; i++)
        if (!strcmp(type, pseudo[i])) return true;
    return false;
}

static bool is_network_fstype(const char *type) {
    if (!strncmp(type, "nfs", 3)) return true;
    static const char *const net[] = {
        "9p", "afs", "ceph", "cifs", "davfs", "fuse.sshfs",
        "glusterfs", "lustre", "smb3", "smbfs",
    };
    for (size_t i = 0; i < sizeof net / sizeof *net; i++)
        if (!strcmp(type, net[i])) return true;
    return false;
}

/* Decode Linux procfs mount-table octal escapes (\040, \011, \012, \134, ...). */
static void unescape_mount_field(char *s) {
    char *dst = s;
    for (const char *src = s; *src; ) {
        if (src[0] == '\\' &&
            src[1] >= '0' && src[1] <= '3' &&
            src[2] >= '0' && src[2] <= '7' &&
            src[3] >= '0' && src[3] <= '7') {
            unsigned val = (unsigned)(src[1] - '0') * 64u +
                           (unsigned)(src[2] - '0') * 8u +
                           (unsigned)(src[3] - '0');
            if (val != 0) {
                *dst++ = (char)val;
                src += 4;
                continue;
            }
        }
        *dst++ = *src++;
    }
    *dst = '\0';
}

static char *next_field(char **cursor) {
    char *p = *cursor;
    while (*p == ' ' || *p == '\t') p++;
    if (!*p || *p == '\n' || *p == '\r') {
        *cursor = p;
        return NULL;
    }
    char *start = p;
    while (*p && *p != ' ' && *p != '\t' && *p != '\n' && *p != '\r') p++;
    if (*p) *p++ = '\0';
    *cursor = p;
    return start;
}

int dx_visit_directory_mounts(dx_mount_visitor visit, void *context) {
    if (!visit) return -1;
    FILE *table = fopen("/proc/self/mounts", "r");
    if (!table) table = fopen("/proc/mounts", "r");
    if (!table) return -1;

    char *line = NULL;
    size_t cap = 0;
    while (getline(&line, &cap, table) != -1) {
        char *cursor = line;
        char *device = next_field(&cursor);
        if (!device || device[0] == '#') continue;
        char *mnt_dir = next_field(&cursor);
        char *mnt_type = next_field(&cursor);
        if (!mnt_dir || !mnt_type) continue;

        unescape_mount_field(mnt_dir);
        unescape_mount_field(mnt_type);

        struct stat st;
        if (stat(mnt_dir, &st) != 0 || !S_ISDIR(st.st_mode)) continue;

        const char *name = strrchr(mnt_dir, '/');
        bool hidden = strcmp(mnt_dir, "/") != 0 && (
            path_under(mnt_dir, "/proc") || path_under(mnt_dir, "/sys") ||
            path_under(mnt_dir, "/dev") || path_under(mnt_dir, "/run") ||
            (name && name[1] == '.') || is_pseudo_fstype(mnt_type));
        bool local = !is_network_fstype(mnt_type);
        if (!visit(mnt_dir, hidden ? 1 : 0, local ? 1 : 0, context)) break;
    }

    free(line);
    fclose(table);
    return 0;
}

/* ---- getfsent(3): the file systems a machine is told of in /etc/fstab ---- */

struct darwin_fstab {
    char *fs_spec, *fs_file, *fs_vfstype, *fs_mntops, *fs_type;
    int fs_freq, fs_passno;
};
static struct { FILE *file; char *line; size_t size; struct darwin_fstab entry; } fstab;

static int d_setfsent(void) {
    if (fstab.file) {
        rewind(fstab.file);
        return 1;
    }
    char mapped[4096];
    fstab.file = fopen(dx_path("/etc/fstab", mapped, sizeof mapped), "re");
    return fstab.file != NULL;
}
DX_FN(setfsent);
static void d_endfsent(void) {
    if (fstab.file) fclose(fstab.file);
    fstab.file = NULL;
}
DX_FN(endfsent);
static struct darwin_fstab *d_getfsent(void) {
    if (!fstab.file && !d_setfsent()) return NULL;
    while (getline(&fstab.line, &fstab.size, fstab.file) >= 0) {
        char *at = fstab.line, *field[6] = {0};
        int n = 0;
        while (n < 6 && (field[n] = next_field(&at))) n++;
        if (n < 4 || field[0][0] == '#') continue;
        for (int i = 0; i < 2; i++) unescape_mount_field(field[i]);
        struct darwin_fstab *e = &fstab.entry;
        *e = (struct darwin_fstab){field[0], field[1], field[2], field[3], NULL, n > 4 ? atoi(field[4]) : 0, n > 5 ? atoi(field[5]) : 0};
        /* rw, rq, ro, sw or xx, from the options */
        static char kinds[][3] = {"rw", "rq", "ro", "sw", "xx"};
        char *options = strdup(field[3]), *save = NULL;
        for (char *o = options ? strtok_r(options, ",", &save) : NULL; o && !e->fs_type; o = strtok_r(NULL, ",", &save))
            for (size_t k = 0; k < sizeof kinds / sizeof *kinds; k++) if (!strcmp(o, kinds[k])) e->fs_type = kinds[k];
        free(options);
        if (!e->fs_type) e->fs_type = !strcmp(field[2], "swap") ? kinds[3] : kinds[0];
        if (strcmp(e->fs_type, "xx")) return e;
    }
    return NULL;
}
DX_FN(getfsent);
static struct darwin_fstab *find_fs(const char *name, bool by_file) {
    if (!name || !d_setfsent()) return NULL;
    struct darwin_fstab *e;
    while ((e = d_getfsent())) if (!strcmp(by_file ? e->fs_file : e->fs_spec, name)) return e;
    return NULL;
}
static struct darwin_fstab *d_getfsspec(const char *spec) { return find_fs(spec, false); }
DX_FN(getfsspec);
static struct darwin_fstab *d_getfsfile(const char *file) { return find_fs(file, true); }
DX_FN(getfsfile);
