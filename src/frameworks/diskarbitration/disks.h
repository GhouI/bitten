/* The machine's disks and volumes, as the kernel lists them. */
#ifndef DX_DISKS_H
#define DX_DISKS_H

#include <stdbool.h>
#include <stdint.h>

/* A block device, mounted or not, or a mounted file system without one (a
 * network volume or a container's root), whose device is empty. */
struct disk {
    char device[64]; /* "sda1", the BSD name's place */
    char whole[64];  /* "sda", the disk it is a part of or itself */
    char mount[512], kind[32], label[128];
    char volume_uuid[40], media_uuid[40];
    char vendor[64], model[128], revision[32], protocol[32];
    unsigned major, minor, block_size;
    uint64_t size;
    bool writable, removable, ejectable, internal, network;
};
/* Fills *out with a malloc'd list; how many there are. */
int disks_list(struct disk **out);
/* The disk whose volume holds a path. */
bool disks_find_path(const char *path, struct disk *out);
bool disks_find_device(const char *name, struct disk *out);

#endif
