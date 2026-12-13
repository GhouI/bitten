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
