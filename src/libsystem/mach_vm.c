/* Mach virtual memory: vm_allocate, vm_map, vm_remap, memory entries, regions.
 *
 * A memory entry is a send right to a memfd (see mach_ipc.c), so it can go to
 * another process in a message and be mapped there. An entry can also be made
 * from memory that is already mapped. When that memory came from an entry the
 * new one shares its file; otherwise the pages move into a new memfd, mapped
 * back in their place, and are shared from then on. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <pthread.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <sys/uio.h>
#include <unistd.h>

#include "dx.h"
#include "mach.h"

#define PAGE 4096ull
#define VM_FLAGS_ANYWHERE 0x0001
#define VM_FLAGS_OVERWRITE 0x4000

static uint64_t page_up(uint64_t n) { return (n + PAGE - 1) & ~(PAGE - 1); }

/* ---- what is mapped ---------------------------------------------------------- */

struct region {
    uint64_t lo, hi, offset, inode;
    int prot; /* VM_PROT_READ, WRITE and EXECUTE have the values of PROT_* */
    bool shared;
};
/* The region holding `address`, or the next one above it. */
static bool region_at(uint64_t address, struct region *r) {
    FILE *f = fopen("/proc/self/maps", "re");
    if (!f) return false;
    char line[512], perms[8];
    bool found = false;
    while (!found && fgets(line, sizeof line, f)) {
        unsigned long lo, hi, off, inode;
        if (sscanf(line, "%lx-%lx %7s %lx %*s %lu", &lo, &hi, perms, &off, &inode) != 5 || hi <= address) continue;
        *r = (struct region){lo, hi, off, inode,
                             (perms[0] == 'r' ? 1 : 0) | (perms[1] == 'w' ? 2 : 0) | (perms[2] == 'x' ? 4 : 0),
                             perms[3] == 's'};
        found = true;
    }
    fclose(f);
    return found;
}

/* Mappings of memory entries, so that an entry can be made from one. */
struct mapping {
    struct mapping *next;
    uint64_t address, size, offset;
    int fd;
};
static pthread_mutex_t mappings_lock = PTHREAD_MUTEX_INITIALIZER;
static struct mapping *mappings;

static void remember(uint64_t address, uint64_t size, int fd, uint64_t offset) {
    struct mapping *m = malloc(sizeof *m);
    int copy = m ? fcntl(fd, F_DUPFD_CLOEXEC, 1024) : -1;
    if (m && copy < 0) copy = fcntl(fd, F_DUPFD_CLOEXEC, 0);
    if (copy < 0) {
        free(m);
        return;
    }
    *m = (struct mapping){NULL, address, size, offset, copy};
    pthread_mutex_lock(&mappings_lock);
    m->next = mappings;
    __atomic_store_n(&mappings, m, __ATOMIC_RELEASE);
    pthread_mutex_unlock(&mappings_lock);
}
void dx_vm_forget(uint64_t address, uint64_t size) {
    if (!__atomic_load_n(&mappings, __ATOMIC_ACQUIRE)) return;
    pthread_mutex_lock(&mappings_lock);
    for (struct mapping **pp = &mappings; *pp;) {
        struct mapping *m = *pp;
        uint64_t end = m->address + m->size, cut = address + size;
        if (m->address >= cut || address >= end) {
            pp = &m->next;
            continue;
        }
        if (end > cut) { /* what is left above the hole */
            struct mapping *rest = malloc(sizeof *rest);
            int fd = rest ? fcntl(m->fd, F_DUPFD_CLOEXEC, 1024) : -1;
            if (fd >= 0) {
                *rest = (struct mapping){m->next, cut, end - cut, m->offset + (cut - m->address), fd};
                m->next = rest;
            } else free(rest);
        }
        if (m->address < address) {
            m->size = address - m->address;
            pp = &m->next;
            continue;
        }
        *pp = m->next;
        close(m->fd);
        free(m);
    }
    pthread_mutex_unlock(&mappings_lock);
}
/* The file behind `address`, if it is still what is mapped there. */
static int file_behind(uint64_t address, const struct region *r, uint64_t *offset) {
    int fd = -1;
    struct stat st;
    pthread_mutex_lock(&mappings_lock);
    for (struct mapping *m = mappings; m; m = m->next)
        if (address >= m->address && address < m->address + m->size && fstat(m->fd, &st) == 0 &&
            st.st_ino == r->inode) {
            fd = fcntl(m->fd, F_DUPFD_CLOEXEC, 0);
            *offset = m->offset + (address - m->address);
            break;
        }
    pthread_mutex_unlock(&mappings_lock);
    return fd;
}

/* ---- allocation --------------------------------------------------------------- */

/* Map `size` bytes of `fd` (or fresh memory) under Darwin's placement rules. */
static int place(uint64_t *address, uint64_t size, uint64_t mask, int flags, int prot, int mflags, int fd,
                 uint64_t offset) {
    if (!address || !size) return KERN_INVALID_ARGUMENT;
    void *hint = (void *)(*address & ~(PAGE - 1));
    if (!(flags & VM_FLAGS_ANYWHERE)) {
        int fixed = flags & VM_FLAGS_OVERWRITE ? MAP_FIXED : MAP_FIXED_NOREPLACE;
        if (fixed == MAP_FIXED) dx_vm_forget((uint64_t)hint, size);
        void *got = mmap(hint, size, prot, mflags | fixed, fd, (off_t)offset);
        if (got == MAP_FAILED) return errno == EACCES ? KERN_PROTECTION_FAILURE : KERN_NO_SPACE;
        *address = (uint64_t)got;
        return KERN_SUCCESS;
    }
    void *got = mmap(hint, size, prot, mflags, fd, (off_t)offset);
    if (got == MAP_FAILED) return errno == EACCES ? KERN_PROTECTION_FAILURE : KERN_NO_SPACE;
    if ((uint64_t)got & mask) { /* unaligned: find room, then map inside it */
        munmap(got, size);
        char *room = mmap(NULL, size + mask + 1, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
        if (room == MAP_FAILED) return KERN_NO_SPACE;
        uint64_t base = (uint64_t)room, at = (base + mask) & ~mask, end = base + size + mask + 1;
        got = mmap((void *)at, size, prot, mflags | MAP_FIXED, fd, (off_t)offset);
        if (at > base) munmap(room, at - base);
        if (end > at + size) munmap((void *)(at + size), end - at - size);
        if (got == MAP_FAILED) {
            munmap((void *)at, size);
            return KERN_NO_SPACE;
        }
    }
    *address = (uint64_t)got;
    return KERN_SUCCESS;
}

static int d_mach_vm_allocate(uint32_t task, uint64_t *address, uint64_t size, int flags) {
    if (address && (flags & VM_FLAGS_ANYWHERE)) *address = 0;
    return place(address, page_up(size), 0, flags, PROT_READ | PROT_WRITE,
                 MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
}
DX_FN(mach_vm_allocate);
DX_EXPORT("_vm_allocate", d_mach_vm_allocate);
static int d_mach_vm_deallocate(uint32_t task, uint64_t address, uint64_t size) {
    if (!size) return KERN_SUCCESS;
    dx_vm_forget(address, size);
    return munmap((void *)address, size) ? KERN_INVALID_ADDRESS : KERN_SUCCESS;
}
DX_FN(mach_vm_deallocate);
DX_EXPORT("_vm_deallocate", d_mach_vm_deallocate);
static int d_mach_vm_protect(uint32_t task, uint64_t address, uint64_t size, int setmax, int prot) {
    if (setmax) { /* takes away what is above the limit; Linux cannot hold a later call to it */
        uint64_t end = page_up(address + size);
        struct region r;
        for (uint64_t at = address & ~(PAGE - 1); at < end; at = r.hi) {
            if (!region_at(at, &r) || r.lo > at) return KERN_INVALID_ADDRESS;
            uint64_t to = r.hi < end ? r.hi : end;
            if ((r.prot & ~prot) && mprotect((void *)at, to - at, r.prot & prot)) return KERN_PROTECTION_FAILURE;
        }
        return KERN_SUCCESS;
    }
    return mprotect((void *)address, size, prot & 7) ? KERN_PROTECTION_FAILURE : KERN_SUCCESS;
}
DX_FN(mach_vm_protect);
DX_EXPORT("_vm_protect", d_mach_vm_protect);

static int d_mach_vm_map(uint32_t task, uint64_t *address, uint64_t size, uint64_t mask, int flags, uint32_t object,
                         uint64_t offset, int copy, int cur, int max, int inherit) {
    size = page_up(size);
    if (!object)
        return place(address, size, mask, flags, cur & 7, MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
    struct dx_kobject o;
    if (!dx_mach_get_kobject(object, PORT_MEMORY, &o)) return KERN_INVALID_ARGUMENT;
    int allowed = (int)o.b;
    if (!copy && (cur & ~allowed & 3)) return KERN_INVALID_RIGHT;
    if (offset + size > page_up(o.a)) return KERN_INVALID_ARGUMENT;
    int r = place(address, size, mask, flags, cur & 7, copy ? MAP_PRIVATE : MAP_SHARED, o.fd, o.c + offset);
    if (!r && !copy) remember(*address, size, o.fd, o.c + offset);
    return r;
}
DX_FN(mach_vm_map);
DX_EXPORT("_vm_map", d_mach_vm_map);

/* ---- memory entries --------------------------------------------------------------- */

#define MAP_MEM_ONLY 0x010000
#define MAP_MEM_NAMED_CREATE 0x020000

/* A descriptor that cannot be mapped writable, for read-only entries. */
static int read_only(int fd) {
    char path[64];
    snprintf(path, sizeof path, "/proc/self/fd/%d", fd);
    int ro = open(path, O_RDONLY | O_CLOEXEC);
    close(fd);
    return ro;
}
/* Move the pages at `address` into a file mapped in the same place. */
static int share_in_place(uint64_t address, uint64_t size, int prot) {
    int fd = memfd_create("vm_shared", MFD_CLOEXEC);
    if (fd < 0) return -1;
    bool ok = ftruncate(fd, (off_t)size) == 0;
    for (uint64_t done = 0; ok && done < size;) {
        ssize_t n = pwrite(fd, (char *)address + done, size - done, (off_t)done);
        if (n <= 0) ok = false;
        else done += (uint64_t)n;
    }
    if (ok) ok = mmap((void *)address, size, prot, MAP_SHARED | MAP_FIXED, fd, 0) != MAP_FAILED;
    if (!ok) {
        close(fd);
        return -1;
    }
    remember(address, size, fd, 0);
    return fd;
}
static int d_mach_make_memory_entry_64(uint32_t task, uint64_t *size, uint64_t address, int permission,
                                       uint32_t *entry, uint32_t parent) {
    if (!size || !entry) return KERN_INVALID_ARGUMENT;
    *entry = 0;
    int prot = permission & 7;
    uint64_t length = page_up(*size), offset = 0;
    struct dx_kobject o;
    int fd;
    if (permission & MAP_MEM_ONLY) return KERN_INVALID_ARGUMENT;
    if (permission & MAP_MEM_NAMED_CREATE) {
        if (!length) return KERN_INVALID_ARGUMENT;
        fd = memfd_create("vm_entry", MFD_CLOEXEC);
        if (fd >= 0 && ftruncate(fd, (off_t)length) < 0) {
            close(fd);
            fd = -1;
        }
    } else if (parent && dx_mach_get_kobject(parent, PORT_MEMORY, &o)) {
        if (address + length > page_up(o.a)) return KERN_INVALID_ARGUMENT;
        fd = fcntl(o.fd, F_DUPFD_CLOEXEC, 0);
        offset = o.c + address;
        prot &= (int)o.b;
    } else {
        uint64_t end = page_up(address + *size);
        address &= ~(PAGE - 1);
        struct region r;
        if (!region_at(address, &r) || r.lo > address) return KERN_INVALID_ADDRESS;
        /* As on Darwin, the entry covers what is mapped alike and says so. */
        length = (end < r.hi ? end : r.hi) - address;
        if (prot & ~r.prot & 3) return KERN_PROTECTION_FAILURE;
        fd = file_behind(address, &r, &offset);
        if (fd < 0 && !r.shared) fd = share_in_place(address, length, r.prot);
    }
    if (fd >= 0 && !(prot & 2)) fd = read_only(fd);
    if (fd < 0) return KERN_RESOURCE_SHORTAGE;
    *entry = dx_mach_make_kobject(&(struct dx_kobject){PORT_MEMORY, fd, length, (uint64_t)prot, offset});
    if (!*entry) return KERN_RESOURCE_SHORTAGE;
    *size = length;
    return KERN_SUCCESS;
}
DX_FN(mach_make_memory_entry_64);

/* ---- remapping ----------------------------------------------------------------------- */

/* Read-only pages are copied, which for the code pages callers duplicate
 * (libffi's trampolines, V8's builtins) is the same thing. Writable ones
 * become shared memory mapped twice. */
static int d_mach_vm_remap(uint32_t target, uint64_t *address, uint64_t size, uint64_t mask, int flags,
                           uint32_t source, uint64_t from, int copy, int *cur, int *max, int inherit) {
    if (target != TASK_SELF || source != TASK_SELF || !address || !size) return KERN_INVALID_ARGUMENT;
    size = page_up(size + (from & (PAGE - 1)));
    from &= ~(PAGE - 1);
    struct region r;
    if (!region_at(from, &r) || r.lo > from) return KERN_INVALID_ADDRESS;
    int prot = r.prot;
    uint64_t offset = 0;
    int fd = -1;
    if (!copy && r.hi >= from + size) {
        fd = file_behind(from, &r, &offset);
        if (fd < 0 && !r.shared && (r.prot & PROT_WRITE)) fd = share_in_place(from, size, r.prot);
    }
    int result;
    if (fd >= 0) {
        result = place(address, size, mask, flags, prot, MAP_SHARED, fd, offset);
        if (!result) remember(*address, size, fd, offset);
        close(fd);
    } else {
        result = place(address, size, mask, flags, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
        if (result) return result;
        void *got = (void *)*address;
        if (r.shared && !copy) {
            if (mremap((void *)from, 0, size, MREMAP_MAYMOVE | MREMAP_FIXED, got) == MAP_FAILED) result = KERN_FAILURE;
        } else {
            struct iovec to = {got, size}, src = {(void *)from, size};
            if (process_vm_readv(getpid(), &to, 1, &src, 1, 0) != (ssize_t)size) result = KERN_INVALID_ADDRESS;
            for (uint64_t at = from; !result && at < from + size; at = r.hi) { /* protections, region by region */
                if (!region_at(at, &r) || r.lo > at) break;
                uint64_t end = r.hi < from + size ? r.hi : from + size;
                if (mprotect((char *)got + (at - from), end - at, r.prot) < 0) result = KERN_FAILURE;
            }
        }
        if (result) munmap(got, size);
    }
    if (!result && cur) *cur = prot;
    if (!result && max) *max = 7;
    return result;
}
DX_FN(mach_vm_remap);
DX_EXPORT("_vm_remap", d_mach_vm_remap);

/* ---- reading and describing ------------------------------------------------------------- */

static int d_mach_vm_read(uint32_t task, uint64_t address, uint64_t size, uint64_t *data, uint32_t *count) {
    pid_t pid = dx_mach_task_pid(task);
    if (pid < 0 || !data || !count) return KERN_INVALID_ARGUMENT;
    void *copy = mmap(NULL, size ? size : 1, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (copy == MAP_FAILED) return KERN_NO_SPACE;
    /* process_vm_readv reports an unmapped source instead of faulting. */
    struct iovec to = {copy, size}, from = {(void *)address, size};
    if (size && process_vm_readv(pid, &to, 1, &from, 1, 0) != (ssize_t)size) {
        munmap(copy, size);
        return KERN_INVALID_ADDRESS;
    }
    *data = (uint64_t)copy;
    *count = (uint32_t)size;
    return KERN_SUCCESS;
}
DX_FN(mach_vm_read);

static int d_mach_vm_read_overwrite(uint32_t task, uint64_t address, uint64_t size, uint64_t data, uint64_t *count) {
    struct iovec to = {(void *)data, size}, from = {(void *)address, size};
    pid_t pid = dx_mach_task_pid(task);
    if (pid < 0) return KERN_INVALID_ARGUMENT;
    if (size && process_vm_readv(pid, &to, 1, &from, 1, 0) != (ssize_t)size) return KERN_INVALID_ADDRESS;
    if (count) *count = size;
    return KERN_SUCCESS;
}
DX_FN(mach_vm_read_overwrite);
DX_EXPORT("_vm_read_overwrite", d_mach_vm_read_overwrite);
static int d_mach_vm_write(uint32_t task, uint64_t address, uint64_t data, uint32_t size) {
    struct iovec from = {(void *)data, size}, to = {(void *)address, size};
    pid_t pid = dx_mach_task_pid(task);
    if (pid < 0) return KERN_INVALID_ARGUMENT;
    if (size && process_vm_writev(pid, &from, 1, &to, 1, 0) != (ssize_t)size) return KERN_INVALID_ADDRESS;
    return KERN_SUCCESS;
}
DX_FN(mach_vm_write);
DX_EXPORT("_vm_write", d_mach_vm_write);
static int d_mach_vm_copy(uint32_t task, uint64_t source, uint64_t size, uint64_t dest) {
    pid_t pid = dx_mach_task_pid(task);
    if (pid < 0) return KERN_INVALID_ARGUMENT;
    if (pid != getpid()) {
        uint64_t copy;
        uint32_t count;
        int error = d_mach_vm_read(task, source, size, &copy, &count);
        if (error) return error;
        error = d_mach_vm_write(task, dest, copy, count);
        munmap((void *)copy, size ? size : 1);
        return error;
    }
    return d_mach_vm_read_overwrite(task, source, size, dest, NULL);
}
DX_FN(mach_vm_copy);
DX_EXPORT("_vm_copy", d_mach_vm_copy);
/* Purgeable memory: nothing is ever taken back. */
static int d_mach_vm_purgable_control(uint32_t task, uint64_t address, int control, int *state) {
    if (control == 1 && state) *state = 0; /* VM_PURGABLE_GET_STATE: nonvolatile */
    return KERN_SUCCESS;
}
DX_FN(mach_vm_purgable_control);
DX_EXPORT("_vm_purgable_control", d_mach_vm_purgable_control);

/* VM_REGION_BASIC_INFO_64, whichever flavor is asked for. */
static int d_mach_vm_region(uint32_t task, uint64_t *address, uint64_t *size, int flavor, void *info,
                            uint32_t *count, uint32_t *object_name) {
    struct __attribute__((packed)) {
        int protection, max_protection;
        unsigned inheritance, shared, reserved;
        uint64_t offset;
        int behavior;
        unsigned short user_wired_count;
    } b = {0};
    struct region r;
    if (!region_at(*address, &r)) return KERN_INVALID_ADDRESS;
    *address = r.lo;
    *size = r.hi - r.lo;
    if (info && count && *count >= 9) {
        b.protection = r.prot;
        b.max_protection = 7;
        b.inheritance = 1;
        b.shared = r.shared;
        b.offset = r.offset;
        memcpy(info, &b, 36 < sizeof b ? 36 : sizeof b);
        *count = 9;
    }
    if (object_name) *object_name = 0;
    return KERN_SUCCESS;
}
DX_FN(mach_vm_region);
DX_EXPORT("_vm_region_64", d_mach_vm_region);

static int d_mach_vm_region_recurse(uint32_t task, uint64_t *address, uint64_t *size, uint32_t *depth, void *info,
                                    uint32_t *count) {
    struct __attribute__((packed)) {
        int32_t protection, max_protection; uint32_t inheritance; uint64_t offset;
        uint32_t user_tag, resident, now_private, swapped, dirtied, refs;
        uint16_t shadow_depth; uint8_t external_pager, share_mode;
        int32_t is_submap, behavior; uint32_t object_id; uint16_t wired, pad; uint32_t reusable; uint64_t object_id_full;
    } r = {0};
    if (task != TASK_SELF || !address || !size || !info || !count) return KERN_INVALID_ARGUMENT;
    struct region at;
    if (!region_at(*address, &at)) return KERN_INVALID_ADDRESS;
    uint64_t lo = at.lo, hi = at.hi;
    r.protection = at.prot;
    r.max_protection = 7;
    r.inheritance = 1;
    r.resident = (uint32_t)((hi - lo) / 4096);
    r.refs = 1;
    r.share_mode = at.shared ? 4 : 2; /* SM_SHARED, SM_PRIVATE */
    size_t n = (size_t)*count * 4 < sizeof r ? (size_t)*count * 4 : sizeof r;
    memcpy(info, &r, n);
    *count = (uint32_t)(n / 4);
    *address = lo;
    *size = hi - lo;
    if (depth) *depth = 0;
    return KERN_SUCCESS;
}
DX_FN(mach_vm_region_recurse);

DX_EXPORT("_vm_region_recurse_64", d_mach_vm_region_recurse);
