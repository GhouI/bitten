/* Mount metadata from the current Linux mount namespace, for consumers of
 * Darwin volume APIs. getmntent_r decodes the mount table's escaped paths. */
#define _GNU_SOURCE
#include <mntent.h>
#include <stdbool.h>
#include <string.h>
#include <sys/stat.h>

#include "dx.h"

static bool path_under(const char *path, const char *parent) {
    size_t n = strlen(parent);
    return !strncmp(path, parent, n) && (path[n] == '/' || !path[n]);
}

int dx_visit_directory_mounts(dx_mount_visitor visit, void *context) {
    FILE *table = setmntent("/proc/self/mounts", "r");
    if (!table) return -1;
    struct mntent entry;
    char buf[8192];
    while (getmntent_r(table, &entry, buf, sizeof(buf))) {
        struct stat st;
        if (stat(entry.mnt_dir, &st) || !S_ISDIR(st.st_mode)) continue;
        const char *name = strrchr(entry.mnt_dir, '/');
        bool hidden = path_under(entry.mnt_dir, "/proc") || path_under(entry.mnt_dir, "/sys") ||
            path_under(entry.mnt_dir, "/dev") || (name && name[1] == '.');
        const char *type = entry.mnt_type;
        bool network = !strncmp(type, "nfs", 3) || !strcmp(type, "cifs") || !strcmp(type, "smb3") ||
            !strcmp(type, "9p") || !strcmp(type, "fuse.sshfs") || !strcmp(type, "ceph") ||
            !strcmp(type, "afs") || !strcmp(type, "glusterfs");
        if (!visit(entry.mnt_dir, hidden, !network, context)) break;
    }
    endmntent(table);
    return 0;
}
