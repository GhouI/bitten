/* dbm_open and the rest of ndbm, over the file macOS keeps such a database
 * in: Berkeley DB 1.85's hash, NAME.db. It is read whole when it is opened
 * and written whole when it is closed, which is also when macOS's copy is
 * sure to have reached the file.
 *
 * The file is a header, big-endian, then pages in this machine's order. A
 * bucket is a page and the overflow pages it leads to. A page is a count n,
 * n numbers, the free space, and where the used end of the page begins; keys
 * and values are packed down from the page's end, and the numbers say where
 * each begins. In place of a value's a small number marks what else is there:
 * the next page's address, or a part of a pair too big for one page. */
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

#include "darwin_abi.h"
#include "dx.h"

enum { MAGIC = 0x061561, VERSION = 2, PAGE = 4096, PAGE_SHIFT = 12, FILL = 40, POINTS = 32, SPLIT_SHIFT = 11, SPLIT_MASK = 0x7ff,
       SMALLEST_HEADER = 512, SEGMENT = 256, SEGMENT_SHIFT = 8, LARGEST_PAGE = 32768 };
/* what is on a page where a value's place would be */
enum { OVERFLOW = 0, PART_OF_KEY = 1, END_OF_KEY = 2, END_OF_KEY_AND_VALUE = 3, REAL = 4 };
enum { D_EPERM = 1, D_ENOMEM = 12, D_EFBIG = 27, D_EFTYPE = 79 };
enum { DBM_INSERT = 0 };

struct header {
    uint32_t magic, version, order, page, page_shift, directory, segment, segment_shift, overflow_point, last_freed, max_bucket,
             high_mask, low_mask, fill, keys, header_pages, hash_check, spares[POINTS];
    uint16_t bitmaps[POINTS];
};
typedef struct { void *at; size_t size; } Datum;
struct record { Datum key, value; uint32_t hash, next; }; /* deleted when the key is NULL */
struct dbm {
    int fd, error, access;
    bool changed;
    struct record *records; /* from 1; 0 ends a chain */
    uint32_t count, room, live, cursor;
    uint32_t *chains, chain_mask;
};

static uint32_t hash_of(const void *key, size_t size) {
    uint32_t h = 0;
    for (const uint8_t *k = key; size--; k++) h = h * 33 + *k;
    return h;
}
static uint32_t log2_up(uint32_t n) {
    uint32_t i = 0;
    while (i < 31 && 1u << i < n) i++;
    return i;
}
static bool copy(Datum *to, const void *at, size_t size) {
    if (!(to->at = malloc(size + 1))) return false;
    if (size) memcpy(to->at, at, size);
    to->size = size;
    return true;
}

static uint32_t find(const struct dbm *d, const void *key, size_t size) {
    uint32_t h = hash_of(key, size), i = d->chains ? d->chains[h & d->chain_mask] : 0;
    while (i && !(d->records[i].hash == h && d->records[i].key.size == size && !memcmp(d->records[i].key.at, key, size))) i = d->records[i].next;
    return i;
}
static bool grow(struct dbm *d) {
    uint32_t room = d->room ? d->room * 2 : 64;
    struct record *records = realloc(d->records, room * sizeof *records);
    if (!records) return false;
    d->records = records;
    uint32_t *chains = calloc(room, sizeof *chains);
    if (!chains) return false;
    free(d->chains);
    d->chains = chains;
    d->chain_mask = room - 1;
    d->room = room;
    for (uint32_t i = 1; i <= d->count; i++) {
        if (!records[i].key.at) continue;
        uint32_t *chain = &chains[records[i].hash & d->chain_mask];
        records[i].next = *chain;
        *chain = i;
    }
    return true;
}
/* Takes the key and value it is given. */
static bool add(struct dbm *d, Datum key, Datum value) {
    if (d->count + 1 >= d->room && !grow(d)) return false;
    uint32_t h = hash_of(key.at, key.size), *chain = &d->chains[h & d->chain_mask];
    d->records[++d->count] = (struct record){key, value, h, *chain};
    *chain = d->count;
    d->live++;
    return true;
}

/* ---- reading ---------------------------------------------------------- */
struct file {
    const uint8_t *data;
    size_t size;
    struct header h;
    size_t pages_left; /* fewer than are followed is a loop */
};
static uint32_t bucket_page(const struct header *h, uint32_t bucket) {
    return bucket + h->header_pages + (bucket ? h->spares[log2_up(bucket + 1) - 1] : 0);
}
static uint32_t overflow_page(const struct header *h, uint16_t address) {
    return bucket_page(h, (1u << (address >> SPLIT_SHIFT)) - 1) + (address & SPLIT_MASK);
}
/* A page whose numbers are all inside it, or NULL. Past the end are empty ones. */
static const uint16_t *page_at(struct file *f, uint32_t number) {
    static const uint16_t empty[3];
    size_t at = (size_t)number * f->h.page;
    if (at >= f->size) return empty;
    if (f->size - at < f->h.page || !f->pages_left--) return NULL;
    const uint16_t *p = (const void *)(f->data + at);
    if (p[0] % 2 || (p[0] + 3u) * 2 > f->h.page) return NULL;
    return p;
}
static bool append(Datum *to, const struct file *f, const uint16_t *page, uint32_t from, uint32_t end) {
    if (from > end || end > f->h.page) return false;
    void *grown = realloc(to->at, to->size + (end - from) + 1);
    if (!grown) return false;
    memcpy((char *)grown + to->size, (const char *)page + from, end - from);
    *to = (Datum){grown, to->size + (end - from)};
    return true;
}
/* The pair too big for a page that begins on this one; the page after it. */
static const uint16_t *read_big(struct file *f, const uint16_t *p, Datum *key, Datum *value, bool *more) {
    for (; p && p[0] >= 2 && p[2] == PART_OF_KEY; p = page_at(f, overflow_page(&f->h, p[p[0] - 1])))
        if (p[0] < 4 || !append(key, f, p, p[1], f->h.page)) return NULL;
    if (!p || p[0] < 2 || p[2] < END_OF_KEY || p[2] >= REAL || !append(key, f, p, p[1], f->h.page)) return NULL;
    bool here = p[2] == END_OF_KEY_AND_VALUE, whole = here && p[p[0] + 1]; /* free space says that the value ends here */
    if (p[0] < 4 || (here && !append(value, f, p, p[4], p[1]))) return NULL;
    p = page_at(f, overflow_page(&f->h, p[3]));
    for (; !whole; p = page_at(f, overflow_page(&f->h, p[3]))) {
        if (!p || p[0] < 2 || (p[2] != END_OF_KEY && p[2] != END_OF_KEY_AND_VALUE) || !append(value, f, p, p[1], f->h.page)) return NULL;
        whole = p[2] == END_OF_KEY_AND_VALUE;
        if (p[0] < 4) { *more = false; return whole ? p : NULL; }
    }
    return p;
}
static bool read_bucket(struct dbm *d, struct file *f, uint32_t bucket) {
    bool more = true;
    const uint16_t *p = page_at(f, bucket_page(&f->h, bucket));
    while (more) {
        if (!p) return false;
        if (p[0] && p[2] < REAL && p[2] != OVERFLOW) {
            Datum key = {0}, value = {0};
            if (!(p = read_big(f, p, &key, &value, &more)) || !add(d, key, value)) { free(key.at); free(value.at); return false; }
            continue;
        }
        more = false;
        uint32_t end = f->h.page;
        for (int i = 1; i < p[0] && !more; i += 2) {
            if (p[i + 1] == OVERFLOW) {
                p = page_at(f, overflow_page(&f->h, p[i]));
                more = true;
                break;
            }
            Datum key = {0}, value = {0};
            if (!append(&key, f, p, p[i], end) || !append(&value, f, p, p[i + 1], p[i]) || !add(d, key, value)) { free(key.at); free(value.at); return false; }
            end = p[i + 1];
        }
    }
    return true;
}
static const char check[] = "%$sniglet^&"; /* hashed, tells a file made with another hash */

static bool read_file(struct dbm *d, const uint8_t *data, size_t size) {
    struct file f = {data, size, {0}, 0};
    if (size < sizeof f.h) return false;
    memcpy(&f.h, data, sizeof f.h);
    for (uint32_t *n = (uint32_t *)&f.h; n < (uint32_t *)f.h.bitmaps; n++) *n = ntohl(*n);
    if (f.h.magic != MAGIC || f.h.version < 1 || f.h.version > VERSION || f.h.order != 1234 || f.h.hash_check != hash_of(check, sizeof check) ||
        f.h.page < 64 || f.h.page > LARGEST_PAGE || f.h.page & (f.h.page - 1) || f.h.max_bucket >> 26) return false;
    f.pages_left = size / f.h.page;
    for (uint32_t b = 0; b <= f.h.max_bucket; b++)
        if (!read_bucket(d, &f, b)) return false;
    return true;
}

/* ---- writing ---------------------------------------------------------- */
struct writer {
    int fd;
    struct header h;      /* its spares are counted as pages are taken */
    uint32_t point, used; /* where overflow pages are taken from, and how many there */
    uint16_t page[PAGE / 2];
    uint32_t number;      /* the file's page that is */
    int error;
};
#define FREE(p) (p)[(p)[0] + 1]
#define USED_FROM(p) (p)[(p)[0] + 2]

static void put_page(struct writer *w, uint32_t number, const void *page) {
    if (!w->error && pwrite(w->fd, page, PAGE, (off_t)number << PAGE_SHIFT) != PAGE) w->error = errno ? dx_errno_to_darwin(errno) : D_EFBIG;
}
static void clear(struct writer *w, uint32_t number) {
    memset(w->page, 0, PAGE);
    w->page[1] = PAGE - 6;
    w->page[2] = PAGE;
    w->number = number;
}
/* The address of a new page. Each point has so many, numbered from 1. */
static uint16_t take(struct writer *w) {
    if (w->used == SPLIT_MASK - 1) {
        if (w->point == POINTS - 1) { w->error = D_EFBIG; return 0; }
        w->h.spares[w->point + 1] = w->h.spares[w->point];
        w->point++;
        w->used = 0;
    }
    w->h.spares[w->point]++;
    return (uint16_t)(w->point << SPLIT_SHIFT | ++w->used);
}
/* Leads from this page to a new one, which becomes this one. */
static uint16_t *lead_on(struct writer *w) {
    uint16_t *p = w->page, n = p[0], address = take(w);
    p[n + 4] = USED_FROM(p);
    p[n + 3] = (uint16_t)(FREE(p) - 4);
    p[n + 1] = address;
    p[n + 2] = OVERFLOW;
    p[0] = (uint16_t)(n + 2);
    return p;
}
static void next_page(struct writer *w, uint16_t address) {
    put_page(w, w->number, w->page);
    clear(w, overflow_page(&w->h, address));
}
/* Bytes on the page below the others, and the number of their place. */
static void place(uint16_t *p, const void *bytes, size_t size, int mark) {
    uint16_t from = (uint16_t)(USED_FROM(p) - size), n = p[0];
    if (size) memcpy((char *)p + from, bytes, size);
    p[++n] = from;
    if (mark != REAL) p[++n] = (uint16_t)mark;
    p[0] = n;
    p[n + 1] = (uint16_t)(from - (n + 3) * 2);
    p[n + 2] = from;
}
static void put_big(struct writer *w, const Datum *key, const Datum *value) {
    uint16_t *p = w->page;
    size_t done = 0, sent = 0;
    bool more = false;
    while (done < key->size || !key->size) {
        size_t part = (size_t)FREE(p) - 8 < key->size - done ? (size_t)FREE(p) - 8 : key->size - done;
        place(p, (char *)key->at + done, part, PART_OF_KEY);
        done += part;
        uint16_t next = (lead_on(w), p[3]);
        if (done == key->size) {
            size_t space = FREE(p), now = space < value->size ? space : value->size;
            if (space && space != value->size) { /* one that just fits could not be told from one that goes on */
                uint16_t from = (uint16_t)(USED_FROM(p) - now);
                if (now) memcpy((char *)p + from, value->at, now);
                p[2] = END_OF_KEY_AND_VALUE;
                p[4] = from;
                FREE(p) = (uint16_t)(space - now);
                USED_FROM(p) = from;
                sent = now;
            } else {
                p[2] = END_OF_KEY;
                more = true;
            }
        }
        next_page(w, next);
        if (done == key->size) break;
    }
    while (more || sent < value->size) {
        size_t space = (size_t)FREE(p) - 8, left = value->size - sent, part = space < left ? space : left;
        if (part && part == space && !sent && part == left) part--; /* so that some space is free where a value ends with its key */
        bool last = part == left;
        place(p, (char *)value->at + sent, part, last ? END_OF_KEY_AND_VALUE : END_OF_KEY);
        sent += part;
        if (last) break;
        next_page(w, (lead_on(w), p[3]));
    }
}
static void put_pair(struct writer *w, const Datum *key, const Datum *value) {
    uint16_t *p = w->page;
    size_t needs = key->size + value->size + 8; /* their numbers, and a next page's */
    if (p[2] < REAL || needs > FREE(p)) next_page(w, (lead_on(w), p[p[0] - 1]));
    if (needs > FREE(p)) { put_big(w, key, value); return; }
    place(p, key->at, key->size, REAL);
    place(p, value->at, value->size, REAL);
}
/* What the overflow pages a table needs are at most, to know how many bitmaps they fill. */
static uint64_t most_pages(const struct dbm *d, uint32_t buckets) {
    uint64_t pages = buckets;
    for (uint32_t i = 1; i <= d->count; i++)
        if (d->records[i].key.at) pages += (d->records[i].key.size + d->records[i].value.size) / (PAGE - 32) + 2;
    return pages;
}
static int write_file(struct dbm *d) {
    uint64_t bytes = 0;
    for (uint32_t i = 1; i <= d->count; i++)
        if (d->records[i].key.at) bytes += d->records[i].key.size + d->records[i].value.size + 4;
    uint64_t wanted = d->live / FILL + 1;
    if (bytes / (PAGE / 2) > wanted) wanted = bytes / (PAGE / 2);
    uint32_t shift = log2_up(wanted < 2 ? 2 : wanted > 1u << 24 ? 1u << 24 : (uint32_t)wanted), buckets = 1u << shift;

    struct writer *w = calloc(1, sizeof *w);
    uint32_t *first = calloc(buckets, sizeof *first), *next = calloc((size_t)d->count + 1, sizeof *next);
    if (!w || !first || !next) { free(w); free(first); free(next); return D_ENOMEM; }
    w->fd = d->fd;
    w->point = shift;
    w->h = (struct header){MAGIC, VERSION, 1234, PAGE, PAGE_SHIFT, SEGMENT, SEGMENT, SEGMENT_SHIFT, 0, 0, buckets - 1,
                           buckets * 2 - 1, buckets - 1, FILL, d->live, (SMALLEST_HEADER - 1) / PAGE + 1, hash_of(check, sizeof check), {0}, {0}};
    while (w->h.directory < buckets / SEGMENT) w->h.directory *= 2;

    enum { BITS = PAGE * 8 };
    uint64_t maps = most_pages(d, buckets) / BITS + 1;
    if (maps >= POINTS) w->error = D_EFBIG;
    for (uint64_t i = 0; i < maps && !w->error; i++) w->h.bitmaps[i] = take(w);
    if (!w->error && ftruncate(d->fd, 0)) w->error = dx_errno_to_darwin(errno); /* a page nothing is written to has to be empty */

    for (uint32_t i = d->count; i; i--) { /* backwards, so that a bucket's chain is in order */
        if (!d->records[i].key.at) continue;
        uint32_t *chain = &first[d->records[i].hash & (buckets - 1)];
        next[i] = *chain;
        *chain = i;
    }
    for (uint32_t b = 0; b < buckets && !w->error; b++) {
        clear(w, w->h.header_pages + b);
        for (uint32_t i = first[b]; i && !w->error; i = next[i]) put_pair(w, &d->records[i].key, &d->records[i].value);
        put_page(w, w->number, w->page);
    }
    uint32_t taken = w->h.spares[w->point];
    memset(w->page, 0xff, PAGE); /* every page there is is in use */
    for (uint64_t i = 0; i < maps && !w->error; i++) put_page(w, overflow_page(&w->h, w->h.bitmaps[i]), w->page);
    w->h.overflow_point = w->point;
    w->h.last_freed = taken - 1;

    memset(w->page, 0, PAGE);
    memcpy(w->page, &w->h, sizeof w->h);
    for (uint32_t *n = (uint32_t *)w->page; n < (uint32_t *)((struct header *)w->page)->bitmaps; n++) *n = htonl(*n);
    for (int i = 0; i < POINTS; i++) ((struct header *)w->page)->bitmaps[i] = htons(((struct header *)w->page)->bitmaps[i]);
    put_page(w, 0, w->page);
    uint32_t end = overflow_page(&w->h, (uint16_t)(w->point << SPLIT_SHIFT | w->used)) + 1;
    if (!w->error && (ftruncate(d->fd, (off_t)end << PAGE_SHIFT) || fsync(d->fd))) w->error = dx_errno_to_darwin(errno);
    int error = w->error;
    free(w);
    free(first);
    free(next);
    return error;
}

/* ---- the calls -------------------------------------------------------- */
static void release(struct dbm *d) {
    for (uint32_t i = 1; i <= d->count; i++) {
        free(d->records[i].key.at);
        free(d->records[i].value.at);
    }
    free(d->records);
    free(d->chains);
    if (d->fd >= 0) close(d->fd);
    free(d);
}
static struct dbm *d_dbm_open(const char *name, int flags, int mode) {
    char path[PATH_MAX], buf[PATH_MAX];
    if (snprintf(path, sizeof path, "%s.db", name) >= (int)sizeof path) { dx_set_errno(63); return NULL; } /* ENAMETOOLONG */
    struct dbm *d = calloc(1, sizeof *d);
    if (!d) { dx_set_errno(D_ENOMEM); return NULL; }
    int host = dx_open_flags_to_host(flags) | O_CLOEXEC;
    d->access = host & O_ACCMODE;
    if (d->access == O_WRONLY) host = (host & ~O_ACCMODE) | O_RDWR; /* what is there has to be read too */
    d->fd = open(dx_path(path, buf, sizeof buf), host, mode);
    struct stat st;
    int error = 0;
    if (d->fd < 0 || fstat(d->fd, &st)) {
        error = dx_errno_to_darwin(errno);
    } else if (!st.st_size && (d->access != O_RDONLY || host & O_CREAT)) {
        d->changed = d->access != O_RDONLY;
    } else {
        uint8_t *data = malloc((size_t)st.st_size + 1);
        ssize_t got = 0;
        for (off_t at = 0; data && at < st.st_size && (got = pread(d->fd, data + at, (size_t)(st.st_size - at), at)) > 0;) at += got;
        if (!data) error = D_ENOMEM;
        else if (got < 0) error = dx_errno_to_darwin(errno);
        else if (!read_file(d, data, (size_t)st.st_size)) error = D_EFTYPE;
        free(data);
    }
    if (!error) return d;
    release(d);
    dx_set_errno(error);
    return NULL;
}
DX_FN(dbm_open);
static void d_dbm_close(struct dbm *d) {
    int error = d->changed ? write_file(d) : 0;
    release(d);
    if (error) dx_set_errno(error);
}
DX_FN(dbm_close);

static bool allowed(struct dbm *d, int refused) {
    if (d->access != refused) return true;
    d->error = D_EPERM;
    dx_set_errno(D_EPERM);
    return false;
}
static Datum d_dbm_fetch(struct dbm *d, Datum key) {
    uint32_t i = allowed(d, O_WRONLY) ? find(d, key.at, key.size) : 0;
    return i ? d->records[i].value : (Datum){NULL, 0};
}
DX_FN(dbm_fetch);
static Datum d_dbm_nextkey(struct dbm *d) {
    if (!allowed(d, O_WRONLY)) return (Datum){NULL, 0};
    while (d->cursor < d->count)
        if (d->records[++d->cursor].key.at) return d->records[d->cursor].key;
    return (Datum){NULL, 0};
}
DX_FN(dbm_nextkey);
static Datum d_dbm_firstkey(struct dbm *d) {
    d->cursor = 0;
    return d_dbm_nextkey(d);
}
DX_FN(dbm_firstkey);
static int d_dbm_delete(struct dbm *d, Datum key) {
    uint32_t i = allowed(d, O_RDONLY) ? find(d, key.at, key.size) : 0;
    if (!i) return -1;
    struct record *r = &d->records[i];
    uint32_t *link = &d->chains[r->hash & d->chain_mask];
    while (*link != i) link = &d->records[*link].next;
    *link = r->next;
    free(r->key.at);
    free(r->value.at);
    *r = (struct record){0};
    d->live--;
    d->changed = true;
    return 0;
}
DX_FN(dbm_delete);
/* 1 when the key is there and only a new one is to be stored. */
static int d_dbm_store(struct dbm *d, Datum key, Datum value, int how) {
    if (!allowed(d, O_RDONLY)) return -1;
    uint32_t i = find(d, key.at, key.size);
    if (i && how == DBM_INSERT) return 1;
    Datum mine = {0}, name = {0};
    if (!copy(&mine, value.at, value.size) || (!i && (!copy(&name, key.at, key.size) || !add(d, name, mine)))) {
        free(mine.at);
        free(name.at);
        d->error = D_ENOMEM;
        dx_set_errno(D_ENOMEM);
        return -1;
    }
    if (i) {
        free(d->records[i].value.at);
        d->records[i].value = mine;
    }
    d->changed = true;
    return 0;
}
DX_FN(dbm_store);
static int d_dbm_error(struct dbm *d) { return d->error; }
DX_FN(dbm_error);
static int d_dbm_clearerr(struct dbm *d) { return d->error = 0; }
DX_FN(dbm_clearerr);
static int d_dbm_dirfno(struct dbm *d) { return d->fd; }
DX_FN(dbm_dirfno);
