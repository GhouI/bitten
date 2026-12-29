/* The disks of /sys/class/block, with what udev's links in /dev/disk say of
 * them, and the mounts of /proc/self/mountinfo. */
#include "disks.h"

#include <ctype.h>
#include <dirent.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/sysmacros.h>

static bool attribute(const char *device, const char *name, char *out, size_t size) {
    char path[256];
    snprintf(path, sizeof path, "/sys/class/block/%s/%s", device, name);
    FILE *f = fopen(path, "re");
    out[0] = 0;
    if (!f) return false;
    if (!fgets(out, (int)size, f)) out[0] = 0;
    fclose(f);
    size_t n = strlen(out);
    while (n && isspace((unsigned char)out[n - 1])) out[--n] = 0;
    return n > 0;
}
static unsigned long long number(const char *device, const char *name) {
    char text[32];
    return attribute(device, name, text, sizeof text) ? strtoull(text, NULL, 10) : 0;
}
/* The name of the link in a directory of /dev/disk that leads to a device;
 * udev writes odd characters as \x20. */
static void link_to(const char *directory, const char *device, char *out, size_t size) {
    char base[64], path[PATH_MAX], real[PATH_MAX];
    snprintf(base, sizeof base, "/dev/disk/%s", directory);
    out[0] = 0;
    DIR *d = opendir(base);
    for (struct dirent *e; d && (e = readdir(d));) {
        if (e->d_name[0] == '.') continue;
        snprintf(path, sizeof path, "%s/%s", base, e->d_name);
        const char *name = realpath(path, real) ? strrchr(real, '/') : NULL;
        if (!name || strcmp(name + 1, device)) continue;
        size_t n = 0;
        for (const char *s = e->d_name; *s && n < size - 1; s++) {
            unsigned c;
            if (sscanf(s, "\\x%2x", &c) == 1) s += 3;
            else c = (unsigned char)*s;
            out[n++] = (char)c;
        }
        out[n] = 0;
        break;
    }
    if (d) closedir(d);
}

static void describe(struct disk *d) {
    char path[256], real[PATH_MAX], text[64];
    snprintf(path, sizeof path, "/sys/class/block/%s", d->device);
    if (!realpath(path, real)) real[0] = 0;
    strcpy(d->whole, d->device);
    if (number(d->device, "partition")) {
        char *slash = strrchr(real, '/');
        if (slash) *slash = 0;
        const char *parent = strrchr(real, '/');
        if (parent) snprintf(d->whole, sizeof d->whole, "%s", parent + 1);
    }
    if (attribute(d->device, "dev", text, sizeof text)) sscanf(text, "%u:%u", &d->major, &d->minor);
    d->size = number(d->device, "size") * 512; /* always in these units */
    d->block_size = (unsigned)number(d->whole, "queue/logical_block_size");
    d->writable = !number(d->device, "ro");
    d->removable = number(d->whole, "removable");
    d->ejectable = d->removable;
    attribute(d->whole, "device/vendor", d->vendor, sizeof d->vendor);
    attribute(d->whole, "device/model", d->model, sizeof d->model);
    if (!attribute(d->whole, "device/rev", d->revision, sizeof d->revision))
        attribute(d->whole, "device/firmware_rev", d->revision, sizeof d->revision);
    bool usb = strstr(real, "/usb"), virtual = strstr(real, "/virtual/");
    strcpy(d->protocol, usb ? "USB" : strstr(real, "/nvme") ? "PCI-Express" : strstr(real, "/ata") ? "SATA" :
                        strstr(real, "/mmc") ? "Secure Digital" : virtual || strstr(real, "/virtio") ? "Virtual Interface" : "");
    d->internal = !usb && !virtual && !d->removable;
    link_to("by-uuid", d->device, d->volume_uuid, sizeof d->volume_uuid);
    link_to("by-partuuid", d->device, d->media_uuid, sizeof d->media_uuid);
    link_to("by-label", d->device, d->label, sizeof d->label);
}

/* mountinfo writes spaces and the like as \040. */
static void unescape(char *s) {
    char *out = s;
    for (; *s; s++) {
        unsigned c;
        if (sscanf(s, "\\%3o", &c) == 1) {
            *out++ = (char)c;
            s += 3;
        } else *out++ = *s;
    }
    *out = 0;
}
struct mount { unsigned major, minor; char where[512], kind[32], source[256]; bool writable; };
static int mounts(struct mount **out) {
    FILE *f = fopen("/proc/self/mountinfo", "re");
    char *line = NULL;
    size_t capacity = 0;
    int count = 0;
    *out = NULL;
    while (f && getline(&line, &capacity, f) > 0) {
        struct mount m = {0};
        char root[512], options[256];
        const char *rest = strstr(line, " - ");
        if (!rest || sscanf(line, "%*d %*d %u:%u %511s %511s %255s", &m.major, &m.minor, root, m.where, options) != 5 ||
            sscanf(rest + 3, "%31s %255s", m.kind, m.source) != 2) continue;
        unescape(m.where);
        m.writable = !strncmp(options, "rw", 2);
        struct mount *more = realloc(*out, (size_t)(count + 1) * sizeof m);
        if (!more) break;
        *out = more;
        more[count++] = m;
    }
    free(line);
    if (f) fclose(f);
    return count;
}
static bool from_network(const char *kind) {
    static const char *const kinds[] = {"nfs", "nfs4", "cifs", "smb3", "afs", "9p", "ceph", "fuse.sshfs"};
    for (size_t i = 0; i < sizeof kinds / sizeof *kinds; i++)
        if (!strcmp(kinds[i], kind)) return true;
    return false;
}
static struct disk of_mount(const struct mount *m) {
    struct disk d = {.major = m->major, .minor = m->minor, .writable = m->writable, .network = from_network(m->kind)};
    snprintf(d.mount, sizeof d.mount, "%s", m->where);
    snprintf(d.kind, sizeof d.kind, "%s", m->kind);
    const char *name = strrchr(m->source, '/');
    if (d.network && name) snprintf(d.label, sizeof d.label, "%s", name + 1);
    return d;
}

int disks_list(struct disk **out) {
    struct mount *mounted;
    int mount_count = mounts(&mounted), count = 0;
    *out = NULL;
    DIR *dir = opendir("/sys/class/block");
    for (struct dirent *e; dir && (e = readdir(dir));) {
        if (e->d_name[0] == '.' || !number(e->d_name, "size")) continue; /* an empty drive or loop device */
        struct disk d = {0};
        snprintf(d.device, sizeof d.device, "%s", e->d_name);
        describe(&d);
        for (int i = 0; i < mount_count; i++) {
            if (mounted[i].major != d.major || mounted[i].minor != d.minor) continue;
            strcpy(d.mount, mounted[i].where); /* the first, which others are bound from */
            strcpy(d.kind, mounted[i].kind);
            d.writable = d.writable && mounted[i].writable;
            break;
        }
        struct disk *more = realloc(*out, (size_t)(count + 1) * sizeof d);
        if (!more) break;
        *out = more;
        more[count++] = d;
    }
    if (dir) closedir(dir);
    for (int i = 0; i < mount_count; i++) {
        if (!from_network(mounted[i].kind)) continue;
        struct disk *more = realloc(*out, (size_t)(count + 1) * sizeof **out);
        if (!more) break;
        *out = more;
        more[count++] = of_mount(&mounted[i]);
    }
    free(mounted);
    return count;
}
bool disks_find_device(const char *name, struct disk *out) {
    struct disk *all;
    int n = disks_list(&all), i = 0;
    if (!strncmp(name, "/dev/", 5)) name += 5;
    while (i < n && strcmp(all[i].device, name)) i++;
    if (i < n) *out = all[i];
    free(all);
    return i < n;
}
bool disks_find_path(const char *path, struct disk *out) {
    char real[PATH_MAX];
    struct mount *mounted;
    if (!realpath(path, real)) return false;
    int n = mounts(&mounted), best = -1;
    size_t longest = 0;
    for (int i = 0; i < n; i++) {
        size_t length = strlen(mounted[i].where);
        bool root = length == 1;
        if (strncmp(real, mounted[i].where, length) || (!root && real[length] && real[length] != '/') || length < longest) continue;
        longest = length;
        best = i;
    }
    bool found = best >= 0;
    if (found) {
        struct disk *all;
        int count = disks_list(&all), k = 0;
        while (k < count && !(all[k].device[0] && all[k].major == mounted[best].major && all[k].minor == mounted[best].minor)) k++;
        *out = k < count ? all[k] : of_mount(&mounted[best]);
        strcpy(out->mount, mounted[best].where);
        free(all);
    }
    free(mounted);
    return found;
}
