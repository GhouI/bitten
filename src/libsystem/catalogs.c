/* Message catalogs (catopen, catgets), in the format macOS's gencat writes:
 * a header, the sets, the messages of each, and the texts, all numbers
 * big-endian. */
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <locale.h>
#include <stdlib.h>
#include <string.h>
#include <sys/auxv.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

#include "dx.h"

struct header { uint32_t magic, sets, size, messages_at, texts_at; };
struct set { uint32_t number, count, first; };
struct message { uint32_t number, length, offset; };
enum { MAGIC = 0xff88ff89, NL_CAT_LOCALE = 1, D_EFTYPE = 79 };
struct catalog { const uint8_t *data; size_t size; };
#define NO_CATALOG ((struct catalog *)-1)

static struct catalog *load(const char *path) {
    char buf[PATH_MAX];
    int fd = open(dx_path(path, buf, sizeof buf), O_RDONLY | O_CLOEXEC);
    struct stat st;
    if (fd < 0) { dx_set_errno(dx_errno_to_darwin(errno)); return NO_CATALOG; }
    void *data = fstat(fd, &st) || !S_ISREG(st.st_mode) || (size_t)st.st_size < sizeof(struct header)
                     ? MAP_FAILED : mmap(NULL, (size_t)st.st_size, PROT_READ, MAP_PRIVATE, fd, 0);
    close(fd);
    if (data == MAP_FAILED || ntohl(*(uint32_t *)data) != MAGIC) {
        if (data != MAP_FAILED) munmap(data, (size_t)st.st_size);
        dx_set_errno(D_EFTYPE);
        return NO_CATALOG;
    }
    struct catalog *c = malloc(sizeof *c);
    *c = (struct catalog){data, (size_t)st.st_size};
    return c;
}

/* %N the catalog's name, %L the locale, %l %t %c its language, territory and codeset. */
static void expand(char *out, size_t cap, const char *template, size_t length, const char *name, const char *locale) {
    size_t n = 0;
    size_t language = strcspn(locale, "_.@"), territory = 0, codeset = 0;
    const char *t = strchr(locale, '_'), *c = strchr(locale, '.');
    if (t) territory = strcspn(++t, ".@");
    if (c) codeset = strcspn(++c, "@");
    for (size_t i = 0; i < length && n + 1 < cap; i++) {
        const char *put = &template[i];
        size_t size = 1;
        if (template[i] == '%' && i + 1 < length) {
            switch (template[++i]) {
            case 'N': put = name, size = strlen(name); break;
            case 'L': put = locale, size = strlen(locale); break;
            case 'l': put = locale, size = language; break;
            case 't': put = t, size = territory; break;
            case 'c': put = c, size = codeset; break;
            default: put = &template[i];
            }
        }
        if (size > cap - 1 - n) size = cap - 1 - n;
        if (size) memcpy(out + n, put, size);
        n += size;
    }
    out[n] = 0;
}

static struct catalog *d_catopen(const char *name, int flag) {
    if (!name || !*name) { dx_set_errno(2); return NO_CATALOG; }
    if (strchr(name, '/')) return load(name);
    const char *locale = flag == NL_CAT_LOCALE ? setlocale(LC_MESSAGES, NULL) : getenv("LANG");
    if (!locale || !*locale || strchr(locale, '/')) locale = "C";
    const char *path = getauxval(AT_SECURE) ? NULL : getenv("NLSPATH");
    if (!path) path = "/usr/share/nls/%L/%N.cat:/usr/share/nls/%N/%L:/usr/local/share/nls/%L/%N.cat:/usr/local/share/nls/%N/%L";
    for (const char *p = path;; p++) {
        size_t length = strcspn(p, ":");
        char file[PATH_MAX];
        if (length) expand(file, sizeof file, p, length, name, locale);
        else strlcpy(file, name, sizeof file);
        if (access(file, R_OK) == 0) return load(file);
        p += length;
        if (!*p) break;
    }
    dx_set_errno(2);
    return NO_CATALOG;
}
DX_FN(catopen);

/* The place of number among count records of three words, or NULL. */
static const uint32_t *find(const struct catalog *c, uint64_t at, uint32_t count, uint32_t number) {
    if (at + (uint64_t)count * 12 > c->size) return NULL;
    const uint32_t *records = (const uint32_t *)(c->data + at);
    for (uint32_t low = 0, high = count; low < high;) {
        uint32_t middle = low + (high - low) / 2, here = ntohl(records[middle * 3]);
        if (here == number) return records + middle * 3;
        if (here < number) low = middle + 1;
        else high = middle;
    }
    return NULL;
}
static char *d_catgets(struct catalog *c, int set, int number, const char *otherwise) {
    if (!c || c == NO_CATALOG) { dx_set_errno(9); return (char *)otherwise; }
    const struct header *h = (const void *)c->data;
    const uint32_t *s = find(c, sizeof *h, ntohl(h->sets), (uint32_t)set);
    const uint32_t *m = s ? find(c, sizeof *h + (uint64_t)ntohl(h->messages_at) + (uint64_t)ntohl(s[2]) * 12, ntohl(s[1]), (uint32_t)number) : NULL;
    uint64_t at = m ? sizeof *h + (uint64_t)ntohl(h->texts_at) + ntohl(m[2]) : c->size;
    if (at < c->size && memchr(c->data + at, 0, c->size - at)) return (char *)c->data + at;
    dx_set_errno(91); /* ENOMSG */
    return (char *)otherwise;
}
DX_FN(catgets);
static int d_catclose(struct catalog *c) {
    if (!c || c == NO_CATALOG) { dx_set_errno(9); return -1; }
    munmap((void *)c->data, c->size);
    free(c);
    return 0;
}
DX_FN(catclose);
