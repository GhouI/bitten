/* Mach-O image loader: maps x86-64 Mach-O executables and dylibs into a
 * Linux process, applies their fixups and binds their imports either to
 * other loaded Mach-O images or to the built-in Darwin shim registry. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

#include "loader_internal.h"

struct dx_image *dx_ldr_images[MAX_IMAGES];
int dx_ldr_nimages;
struct dx_image *dx_ldr_main_image;
static char loader_path[PATH_MAX];

int dx_argc;
char **dx_argv;
char **dx_envp;
const char *dx_ldr_apple_strings[4];

void dx_jump_entry(void *pc, void *sp) __attribute__((noreturn));
extern char **d_NXArgv;

const char *dx_loader_path(void) {
    if (!loader_path[0]) {
        ssize_t n = readlink("/proc/self/exe", loader_path, sizeof loader_path - 1);
        if (n < 0) n = 0;
        loader_path[n] = 0;
    }
    return loader_path;
}

const char *dx_main_path(void) { return dx_ldr_main_image ? dx_ldr_main_image->path : ""; }

/* ---- helpers ---------------------------------------------------------- */

uint64_t dx_ldr_read_uleb(const uint8_t **p, const uint8_t *end) {
    uint64_t r = 0;
    int shift = 0;
    while (*p < end) {
        uint8_t b = *(*p)++;
        if (shift < 64) r |= (uint64_t)(b & 0x7f) << shift;
        shift += 7;
        if (!(b & 0x80)) break;
    }
    return r;
}

int64_t dx_ldr_read_sleb(const uint8_t **p, const uint8_t *end) {
    int64_t r = 0;
    int shift = 0;
    uint8_t b = 0;
    while (*p < end) {
        b = *(*p)++;
        r |= (int64_t)(b & 0x7f) << shift;
        shift += 7;
        if (!(b & 0x80)) break;
    }
    if (shift < 64 && (b & 0x40)) r |= -((int64_t)1 << shift);
    return r;
}

/* File offset inside the image -> mapped address. */
void *dx_ldr_img_off(struct dx_image *img, uint64_t off) {
    for (int i = 0; i < img->nsegs; i++) {
        struct seg *s = &img->segs[i];
        if (s->filesize && off >= s->fileoff && off < s->fileoff + s->filesize)
            return (void *)(img->slide + s->vmaddr + (off - s->fileoff));
    }
    return NULL;
}

int dx_is_macho_file(const char *path) {
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    if (fd < 0) return 0;
    uint32_t magic = 0;
    ssize_t n = read(fd, &magic, 4);
    close(fd);
    if (n != 4) return 0;
    return magic == MH_MAGIC_64 || __builtin_bswap32(magic) == FAT_MAGIC ||
           __builtin_bswap32(magic) == FAT_MAGIC_64;
}

/* Locate the x86-64 slice. Returns 0 on success. */
int dx_ldr_find_slice(int fd, uint64_t *off, uint64_t *size) {
    struct stat st;
    if (fstat(fd, &st) < 0) return -1;
    uint8_t buf[4096];
    ssize_t n = pread(fd, buf, sizeof buf, 0);
    if (n < 8) return -1;
    uint32_t magic;
    memcpy(&magic, buf, 4);
    if (magic == MH_MAGIC_64) {
        struct mach_header_64 *mh = (void *)buf;
        if (mh->cputype != CPU_TYPE_X86_64) return -2;
        *off = 0;
        *size = st.st_size;
        return 0;
    }
    uint32_t be = __builtin_bswap32(magic);
    if (be != FAT_MAGIC && be != FAT_MAGIC_64) return -1;
    uint32_t narch = __builtin_bswap32(((struct fat_header *)buf)->nfat_arch);
    const uint8_t *p = buf + sizeof(struct fat_header);
    for (uint32_t i = 0; i < narch; i++) {
        if (be == FAT_MAGIC) {
            if (p + sizeof(struct fat_arch) > buf + n) break;
            const struct fat_arch *a = (const void *)p;
            if (__builtin_bswap32(a->cputype) == CPU_TYPE_X86_64) {
                *off = __builtin_bswap32(a->offset);
                *size = __builtin_bswap32(a->size);
                return 0;
            }
            p += sizeof *a;
        } else {
            if (p + sizeof(struct fat_arch_64) > buf + n) break;
            const struct fat_arch_64 *a = (const void *)p;
            if (__builtin_bswap32(a->cputype) == CPU_TYPE_X86_64) {
                *off = __builtin_bswap64(a->offset);
                *size = __builtin_bswap64(a->size);
                return 0;
            }
            p += sizeof *a;
        }
    }
    return -2; /* no x86-64 slice */
}

/* Objective-C runtime hooks (src/frameworks/objc). */
void dx_objc_image_fixups(const struct dx_image *img) __attribute__((weak));
void dx_objc_images_ready(void) __attribute__((weak));
/* Swift runtime hook (src/frameworks/swift): records the image's
 * __swift5_* sections (types, conformances, protocols, field metadata). */
void dx_swift_image_added(const struct dx_image *img) __attribute__((weak));

extern char **d_NXArgv;

/* ---- mapping ---------------------------------------------------------- */

#define PAGE 4096ULL
#define PAGE_UP(x) (((x) + PAGE - 1) & ~(PAGE - 1))

static struct dx_image *find_loaded(const char *real) {
    for (int i = 0; i < dx_ldr_nimages; i++)
        if (!strcmp(dx_ldr_images[i]->path, real)) return dx_ldr_images[i];
    return NULL;
}

static struct dx_image *map_image(const char *path, int is_main, struct dx_image *parent) {
    char real[PATH_MAX];
    if (!realpath(path, real)) snprintf(real, sizeof real, "%s", path);
    struct dx_image *img = find_loaded(real);
    if (img) return img;

    int fd = open(real, O_RDONLY | O_CLOEXEC);
    if (fd < 0) {
        dx_log(1, "cannot open %s: %s", real, strerror(errno));
        return NULL;
    }
    uint64_t soff = 0, ssize = 0;
    int rc = dx_ldr_find_slice(fd, &soff, &ssize);
    if (rc) {
        dx_log(0, "%s: %s", real,
               rc == -2 ? "no x86-64 slice (arm64-only binaries are not supported)"
                        : "not a Mach-O file");
        close(fd);
        return NULL;
    }
    struct mach_header_64 mh;
    if (pread(fd, &mh, sizeof mh, soff) != sizeof mh || mh.magic != MH_MAGIC_64) {
        close(fd);
        return NULL;
    }
    img = calloc(1, sizeof *img);
    img->parent = parent;
    img->path = strdup(real);
    img->filetype = mh.filetype;
    img->flags = mh.flags;
    img->cmds = malloc(sizeof mh + mh.sizeofcmds);
    if (pread(fd, img->cmds, sizeof mh + mh.sizeofcmds, soff) != (ssize_t)(sizeof mh + mh.sizeofcmds))
        dx_fatal("%s: truncated load commands", real);

    /* pass 1: parse load commands */
    img->lo = UINT64_MAX;
    uint8_t *p = img->cmds + sizeof mh;
    for (uint32_t i = 0; i < mh.ncmds; i++) {
        struct load_command *lc = (void *)p;
        switch (lc->cmd) {
        case LC_SEGMENT_64: {
            struct segment_command_64 *sc = (void *)p;
            if (img->nsegs >= MAX_SEGS) dx_fatal("%s: too many segments", real);
            struct seg *s = &img->segs[img->nsegs++];
            memcpy(s->name, sc->segname, 16);
            s->vmaddr = sc->vmaddr;
            s->vmsize = sc->vmsize;
            s->fileoff = sc->fileoff;
            s->filesize = sc->filesize;
            s->prot = sc->initprot;
            if (!strcmp(s->name, "__PAGEZERO") || !sc->vmsize) break;
            if (sc->vmaddr < img->lo) img->lo = sc->vmaddr;
            if (sc->vmaddr + sc->vmsize > img->hi) img->hi = sc->vmaddr + sc->vmsize;
            break;
        }
        case LC_LOAD_DYLIB:
        case LC_LOAD_WEAK_DYLIB:
        case LC_REEXPORT_DYLIB:
        case LC_LAZY_LOAD_DYLIB:
        case LC_LOAD_UPWARD_DYLIB: {
            struct dylib_command *dc = (void *)p;
            if (img->ndeps >= MAX_DEPS) dx_fatal("%s: too many dylibs", real);
            struct dep *d = &img->deps[img->ndeps++];
            d->name = strdup((char *)p + dc->name_off);
            d->weak = lc->cmd == LC_LOAD_WEAK_DYLIB;
            d->reexport = lc->cmd == LC_REEXPORT_DYLIB;
            break;
        }
        case LC_ID_DYLIB: {
            struct dylib_command *dc = (void *)p;
            img->install_name = strdup((char *)p + dc->name_off);
            break;
        }
        case LC_RPATH: {
            struct rpath_command *rc2 = (void *)p;
            if (img->nrpaths < MAX_RPATHS)
                img->rpaths[img->nrpaths++] = strdup((char *)p + rc2->path_off);
            break;
        }
        case LC_SYMTAB:
            memcpy(&img->symtab, p, sizeof img->symtab);
            break;
        case LC_DYSYMTAB:
            memcpy(&img->dysymtab, p, sizeof img->dysymtab);
            break;
        case LC_DYLD_INFO:
        case LC_DYLD_INFO_ONLY:
            memcpy(&img->dyld_info, p, sizeof img->dyld_info);
            img->has_dyld_info = 1;
            if (img->dyld_info.export_size) {
                img->trie_off = img->dyld_info.export_off;
                img->trie_size = img->dyld_info.export_size;
            }
            break;
        case LC_DYLD_EXPORTS_TRIE: {
            struct linkedit_data_command *ld = (void *)p;
            img->trie_off = ld->dataoff;
            img->trie_size = ld->datasize;
            break;
        }
        case LC_FUNCTION_STARTS: {
            struct linkedit_data_command *ld = (void *)p;
            img->starts_off = ld->dataoff;
            img->starts_size = ld->datasize;
            break;
        }
        case LC_DYLD_CHAINED_FIXUPS: {
            struct linkedit_data_command *ld = (void *)p;
            img->chained_off = ld->dataoff;
            img->chained_size = ld->datasize;
            break;
        }
        case LC_MAIN: {
            struct entry_point_command *ep = (void *)p;
            img->entryoff = ep->entryoff;
            img->has_entry = 1;
            break;
        }
        case LC_UNIXTHREAD: {
            /* flavor, count, then x86_THREAD_STATE64: rip is register 16 */
            uint32_t *w = (uint32_t *)(p + sizeof *lc);
            if (lc->cmdsize >= sizeof *lc + 8 + 21 * 8 && w[0] == 4) {
                memcpy(&img->thread_rip, (uint8_t *)w + 8 + 16 * 8, 8);
                img->has_thread = 1;
            }
            break;
        }
        }
        p += lc->cmdsize;
    }
    if (img->lo == UINT64_MAX) dx_fatal("%s: no mappable segments", real);

    /* pass 2: reserve address space, preferring the linked address for the
     * main executable so addresses match static disassembly */
    size_t span = PAGE_UP(img->hi - img->lo);
    void *base = MAP_FAILED;
    /* Only executables are placed at their linked address (a non-PIE one
     * must be). Libraries always slide, as with dyld: MH_PIE is an
     * executable flag, and a dylib linked at 0 would otherwise land on page
     * zero when the kernel allows it (running as root), making NULL
     * dereferences read the library. */
    if (is_main || (mh.filetype == MH_EXECUTE && !(mh.flags & MH_PIE)))
        base = mmap((void *)img->lo, span, PROT_NONE,
                    MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE | MAP_FIXED_NOREPLACE, -1, 0);
    if (base == MAP_FAILED) {
        if (mh.filetype == MH_EXECUTE && !(mh.flags & MH_PIE))
            dx_fatal("%s: cannot map non-PIE executable at 0x%llx", real,
                     (unsigned long long)img->lo);
        /* Mach-O code stays in the low part of the address space so raw
         * syscall instructions inside it can be told apart from host code
         * (see rawsys.c). */
        static uintptr_t low_cursor = 0x200000000UL;
        for (int tries = 0; tries < 4096 && base == MAP_FAILED; tries++) {
            base = mmap((void *)low_cursor, span, PROT_NONE,
                        MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE | MAP_FIXED_NOREPLACE, -1, 0);
            low_cursor += (span + 0xffffffUL) & ~0xffffffUL;
        }
        if (base == MAP_FAILED)
            base = mmap(NULL, span, PROT_NONE, MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE, -1, 0);
    }
    if (base == MAP_FAILED) dx_fatal("%s: cannot reserve %zu bytes", real, span);
    img->slide = (uintptr_t)base - img->lo;

    for (int i = 0; i < img->nsegs; i++) {
        struct seg *s = &img->segs[i];
        if (!strcmp(s->name, "__PAGEZERO") || !s->vmsize) continue;
        uint8_t *addr = (uint8_t *)(s->vmaddr + img->slide);
        if (mprotect(addr, PAGE_UP(s->vmsize), PROT_READ | PROT_WRITE) < 0)
            dx_fatal("%s: mprotect failed: %s", real, strerror(errno));
        if (!s->filesize) continue;
        uint64_t foff = soff + s->fileoff;
        size_t fsz = s->filesize > s->vmsize ? s->vmsize : s->filesize;
        if ((foff & (PAGE - 1)) == 0 && ((uintptr_t)addr & (PAGE - 1)) == 0) {
            void *m = mmap(addr, PAGE_UP(fsz), PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_FIXED, fd,
                           foff);
            if (m == MAP_FAILED) dx_fatal("%s: mmap failed: %s", real, strerror(errno));
            /* bytes past the segment's file contents must read as zero */
            if (s->vmsize > fsz && (fsz & (PAGE - 1))) memset(addr + fsz, 0, PAGE_UP(fsz) - fsz);
        } else {
            size_t done = 0;
            while (done < fsz) {
                ssize_t n = pread(fd, addr + done, fsz - done, foff + done);
                if (n <= 0) dx_fatal("%s: short read", real);
                done += n;
            }
        }
    }
    close(fd);

    for (int i = 0; i < img->nsegs; i++) {
        struct seg *s = &img->segs[i];
        if (s->fileoff == 0 && s->filesize) {
            img->mh = (void *)(s->vmaddr + img->slide);
            break;
        }
    }
    if (!img->mh) img->mh = base;

    if (dx_ldr_nimages >= MAX_IMAGES) dx_fatal("too many images");
    dx_ldr_images[dx_ldr_nimages] = img;
    __atomic_store_n(&dx_ldr_nimages, dx_ldr_nimages + 1, __ATOMIC_RELEASE); /* dlsym reads the list without the lock */
    { void perf_map_add(struct dx_image *); perf_map_add(img); }
    if (is_main) dx_ldr_main_image = img;
    dx_log(1, "mapped %s at %p (slide 0x%lx)", real, base, (unsigned long)img->slide);

    /* pass 3: dependencies */
    for (int i = 0; i < img->ndeps; i++) {
        char dpath[PATH_MAX];
        if (dx_ldr_resolve_dylib_path(img, img->deps[i].name, dpath)) {
            img->deps[i].img = map_image(dpath, 0, img);
            DX_TRACE("  dep %s -> %s", img->deps[i].name, dpath);
        } else {
            DX_TRACE("  dep %s -> built-in shims", img->deps[i].name);
        }
    }
    return img;
}

static void finalize_image_runtime(struct dx_image *img) {
    if (img->bound >= 2) return;
    img->bound = 2;
    if (dx_objc_image_fixups) dx_objc_image_fixups(img);
    if (dx_swift_image_added) dx_swift_image_added(img);
}

static void protect_image(struct dx_image *img) {
    if (img->bound >= 3) return;
    img->bound = 3;
    for (int i = 0; i < img->nsegs; i++) {
        struct seg *s = &img->segs[i];
        if (!strcmp(s->name, "__PAGEZERO") || !s->vmsize) continue;
        int prot = 0;
        if (s->prot & 1) prot |= PROT_READ;
        if (s->prot & 2) prot |= PROT_WRITE;
        if (s->prot & 4) prot |= PROT_EXEC;
        mprotect((void *)(s->vmaddr + img->slide), PAGE_UP(s->vmsize), prot);
    }
}

/* One of bitten's own libraries, by its macOS path, among images that are
 * being bound: dx_load_image goes on to bind it too. */
struct dx_image *dx_ldr_map_library(const char *path) {
    char buffer[PATH_MAX];
    const char *file = dx_path(path, buffer, sizeof buffer);
    return file == path ? NULL : map_image(file, 0, NULL);
}

struct dx_image *dx_loaded_image(const char *path) {
    char real[PATH_MAX];
    return find_loaded(realpath(path, real) ? real : path);
}

struct dx_image *dx_load_image(const char *path, int flags, const void *caller) {
    int is_main = flags & 1;
    struct dx_image *parent = caller ? (struct dx_image *)dx_image_for_address(caller, NULL, NULL) : NULL;
    struct dx_image *img = map_image(path, is_main, parent);
    if (!img) return NULL;
    /* Rebase and bind every newly mapped image before running ObjC/Swift
     * fixups so cross-image references (e.g. AppKit categories on Foundation
     * classes when AppKit appears before Foundation) see relocated pointers. */
    for (int i = 0; i < dx_ldr_nimages; i++) dx_ldr_bind_image_relocs(dx_ldr_images[i]);
    for (int i = 0; i < dx_ldr_nimages; i++) finalize_image_runtime(dx_ldr_images[i]);
    for (int i = 0; i < dx_ldr_nimages; i++) protect_image(dx_ldr_images[i]);
    /* +load methods run before any C/C++ initialiser of the new images */
    if (dx_objc_images_ready) dx_objc_images_ready();
    return img;
}

/* ---- entry ------------------------------------------------------------ */

int dx_run_main(struct dx_image *img, int argc, char **argv, char **envp) {
    if (!img->has_entry && !img->has_thread) dx_fatal("%s: no entry point", img->path);
    static char exec_path[PATH_MAX + 32];
    snprintf(exec_path, sizeof exec_path, "executable_path=%s", img->path);

    /* Darwin programs (the Go runtime among them) walk past argv and envp
     * to find the "apple" strings, so the three vectors must be contiguous:
     * argv..., NULL, envp..., NULL, apple..., NULL. */
    int envc = 0;
    while (envp && envp[envc]) envc++;
    char **vec = malloc((argc + 1 + envc + 1 + 2) * sizeof(char *));
    int k = 0;
    for (int i = 0; i < argc; i++) vec[k++] = argv[i];
    vec[k++] = NULL;
    char **nenv = &vec[k];
    for (int i = 0; i < envc; i++) vec[k++] = envp[i];
    vec[k++] = NULL;
    char **apple = &vec[k];
    vec[k++] = exec_path;
    vec[k++] = NULL;
    dx_ldr_apple_strings[0] = exec_path;
    dx_ldr_apple_strings[1] = NULL;
    dx_argv = vec;
    d_NXArgv = vec;
    environ = nenv;

    dx_run_initializers();
    if (!img->has_entry) {
        /* LC_UNIXTHREAD: the program expects the kernel's process-start
         * stack (argc, argv..., NULL, envp..., NULL, apple..., NULL) and is
         * jumped to, not called. Build it on the real stack. */
        int words = 1 + k;
        uintptr_t *stk = __builtin_alloca((words + 2) * sizeof(uintptr_t));
        stk = (uintptr_t *)(((uintptr_t)stk + 15) & ~(uintptr_t)15);
        stk[0] = (uintptr_t)argc;
        memcpy(&stk[1], vec, k * sizeof(char *));
        /* keep environ pointing at the copy the program will see */
        environ = (char **)&stk[1 + argc + 1];
        void *entry_pc = (void *)(img->thread_rip + img->slide);
        dx_log(1, "entering %s at %p (LC_UNIXTHREAD)", img->path, entry_pc);
        dx_jump_entry(entry_pc, stk);
    }
    int (*entry)(int, char **, char **, char **) = (void *)((uintptr_t)img->mh + img->entryoff);
    dx_log(1, "entering %s at %p", img->path, (void *)entry);
    return entry(argc, vec, nenv, apple);
}

struct dx_image *dx_main_image(void) { return dx_ldr_main_image; }

/* Report used by `--check`: per-dependency import coverage without running. */
void dx_report_deps(void (*cb)(const char *image, const char *dep, int macho, void *ctx), void *ctx) {
    for (int i = 0; i < dx_ldr_nimages; i++)
        for (int j = 0; j < dx_ldr_images[i]->ndeps; j++)
            cb(dx_ldr_images[i]->path, dx_ldr_images[i]->deps[j].name, dx_ldr_images[i]->deps[j].img != NULL, ctx);
}
