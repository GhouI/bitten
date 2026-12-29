/* libxar: an archive another program wrote, and one written here and read
 * back with every kind of compression. */
#include "darwin.h"
typedef struct xar *xar_t;
typedef struct xar_file *xar_file_t;
typedef struct xar_iter *xar_iter_t;
typedef struct xar_subdoc *xar_subdoc_t;
xar_t xar_open(const char *, int32_t);
int xar_close(xar_t);
xar_iter_t xar_iter_new(void);
void xar_iter_free(xar_iter_t);
xar_file_t xar_file_first(xar_t, xar_iter_t), xar_file_next(xar_iter_t);
char *xar_get_path(xar_file_t), *xar_get_safe_path(xar_file_t);
int32_t xar_prop_get(xar_file_t, const char *, const char **), xar_prop_set(xar_file_t, const char *, const char *);
int32_t xar_opt_set(xar_t, const char *, const char *);
xar_file_t xar_add_frombuffer(xar_t, xar_file_t, const char *, char *, size_t), xar_add_frompath(xar_t, xar_file_t, const char *, const char *);
int32_t xar_extract_tofile(xar_t, xar_file_t, const char *), xar_extract_tobuffersz(xar_t, xar_file_t, char **, size_t *);
int32_t xar_verify(xar_t, xar_file_t);
xar_subdoc_t xar_subdoc_new(xar_t, const char *), xar_subdoc_first(xar_t), xar_subdoc_next(xar_subdoc_t);
const char *xar_subdoc_name(xar_subdoc_t);
int32_t xar_subdoc_prop_set(xar_subdoc_t, const char *, const char *), xar_subdoc_prop_get(xar_subdoc_t, const char *, const char **);
int open(const char *, int, ...), close(int), mkdir(const char *, unsigned short), symlink(const char *, const char *), rmdir(const char *);
int unlink(const char *), chmod(const char *, unsigned short), access(const char *, int);
ssize_t read(int, void *, size_t), write(int, const void *, size_t), readlink(const char *, char *, size_t);
int setxattr(const char *, const char *, const void *, size_t, uint32_t, int);
ssize_t getxattr(const char *, const char *, void *, size_t, uint32_t, int);
char *mkdtemp(char *);
enum { READ, WRITE, SIZE = 300000 };

/* A folder "d" with "a & b.txt" in it, the text "hello xar\n", packed by
 * libarchive. */
static const unsigned char foreign[] = {
    0x78, 0x61, 0x72, 0x21, 0x00, 0x1c, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0xa9, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x03, 0x95, 0x00, 0x00, 0x00, 0x01, 0x78, 0x9c, 0x8d, 0x93, 0xc9, 0x6e, 0xc3, 0x20, 0x10, 0x86, 0xef, 0x7d,
    0x0a, 0xe4, 0x43, 0x6f, 0x2e, 0x8b, 0xf7, 0x94, 0xb8, 0xb7, 0x3e, 0x41, 0x7a, 0xe9, 0x0d, 0x03, 0x76, 0x50, 0xbd, 0xc9,
    0x26, 0x95, 0xd3, 0xa7, 0x2f, 0x60, 0x1c, 0xb9, 0x4a, 0x2b, 0x55, 0xb2, 0xc4, 0xcc, 0xc0, 0x0c, 0x9f, 0xe7, 0x1f, 0xe8,
    0xcb, 0xd2, 0xb5, 0xe0, 0x53, 0x4e, 0xb3, 0x1a, 0xfa, 0x63, 0x80, 0x9f, 0x50, 0x00, 0x64, 0xcf, 0x07, 0xa1, 0xfa, 0xe6,
    0x18, 0xbc, 0x9d, 0x5e, 0xc3, 0x3c, 0x78, 0x29, 0x1f, 0xe8, 0xc2, 0xa6, 0xf2, 0x01, 0x50, 0x3d, 0x70, 0xb3, 0x00, 0xca,
    0x27, 0xc9, 0xb4, 0xc9, 0x08, 0xb5, 0xea, 0x64, 0x49, 0x10, 0x49, 0x43, 0x4c, 0x42, 0x52, 0x9c, 0x10, 0x3a, 0xe0, 0xec,
    0x10, 0x25, 0x14, 0xfe, 0x3c, 0xe2, 0x92, 0xce, 0x92, 0x7f, 0xcc, 0x97, 0x0e, 0xcc, 0xfa, 0xda, 0xca, 0x63, 0x30, 0x9f,
    0x19, 0x0e, 0xec, 0x0e, 0xa0, 0x43, 0x5d, 0xcf, 0x52, 0x97, 0x88, 0x42, 0x6f, 0xb9, 0xe8, 0xac, 0xbe, 0x6c, 0x71, 0x0a,
    0x9d, 0x61, 0x4b, 0xc0, 0xad, 0x86, 0xf3, 0x6a, 0xd5, 0x4a, 0xa0, 0x84, 0xc1, 0xf6, 0x65, 0x7a, 0x66, 0xae, 0x12, 0x14,
    0xba, 0xd5, 0x45, 0xf4, 0x75, 0x34, 0x11, 0x35, 0x49, 0xae, 0x87, 0xe9, 0x4a, 0xa1, 0xf3, 0xdd, 0x8e, 0xea, 0x07, 0x21,
    0xed, 0x8d, 0xab, 0xe1, 0x62, 0x9d, 0x0b, 0x65, 0x89, 0xc1, 0xef, 0x6e, 0xc1, 0x8b, 0x12, 0xf6, 0x98, 0x5d, 0x9c, 0xdf,
    0xac, 0x7e, 0xb3, 0xf9, 0x9d, 0xef, 0x01, 0xc2, 0x21, 0x2a, 0xcc, 0x77, 0x42, 0xf8, 0x10, 0xa7, 0x87, 0x18, 0xbd, 0x9b,
    0x2a, 0xdb, 0xcf, 0xef, 0x60, 0xc9, 0x0a, 0xeb, 0x69, 0x19, 0x78, 0x64, 0xdd, 0xf8, 0x0c, 0xaa, 0x27, 0xbd, 0xe8, 0x1d,
    0xb9, 0x47, 0xb7, 0x59, 0x3b, 0xea, 0x5f, 0xb1, 0x37, 0xee, 0x34, 0x8e, 0x77, 0xdc, 0x77, 0xe0, 0x77, 0xe4, 0xff, 0x45,
    0x07, 0x54, 0x30, 0xcd, 0x56, 0x13, 0xd0, 0x56, 0xf6, 0x8d, 0x3e, 0x97, 0x38, 0xa7, 0xd0, 0x9b, 0x7e, 0xc3, 0x2b, 0x47,
    0x7e, 0x8a, 0xb8, 0xc9, 0x88, 0x77, 0x32, 0xda, 0xe0, 0x36, 0x64, 0xdb, 0x30, 0xb0, 0x71, 0x6c, 0x15, 0x77, 0x13, 0x03,
    0x97, 0xb0, 0xf9, 0x52, 0x63, 0x00, 0xb7, 0xb3, 0x6c, 0xe2, 0x67, 0xf5, 0x29, 0x45, 0xf8, 0xfb, 0x04, 0x25, 0x79, 0x4e,
    0xaa, 0x22, 0x49, 0x32, 0x21, 0x91, 0x2c, 0xe2, 0x02, 0x55, 0x05, 0x12, 0xb8, 0x8a, 0xea, 0xb4, 0x62, 0x02, 0x55, 0x32,
    0x46, 0x29, 0x2b, 0x32, 0x66, 0x44, 0xbd, 0x2b, 0x74, 0xa3, 0x59, 0xf4, 0xc4, 0xb8, 0xfe, 0xf3, 0x8a, 0x54, 0x44, 0x19,
    0x16, 0x55, 0x9e, 0x26, 0x98, 0x8b, 0x24, 0x47, 0x98, 0x47, 0xb5, 0x20, 0x58, 0x20, 0x91, 0x55, 0x49, 0xc1, 0x72, 0x1e,
    0x45, 0x11, 0x49, 0x23, 0xd3, 0xff, 0xfb, 0x4a, 0xbe, 0x87, 0xf0, 0xd6, 0x44, 0x0a, 0xad, 0xaa, 0xeb, 0x3c, 0x7b, 0xcb,
    0x48, 0x6c, 0x5f, 0x16, 0x85, 0xee, 0x9d, 0x7d, 0x03, 0x9d, 0x3d, 0x09, 0xda, 0xa5, 0x60, 0xc7, 0xd4, 0x3f, 0x61, 0x95,
    0x59, 0x0b, 0x6b, 0x8a, 0xe5, 0x33, 0x92, 0x01, 0xe5, 0xec, 0xfd, 0xe9, 0x57, 0x78, 0x9c, 0xcb, 0x48, 0xcd, 0xc9, 0xc9,
    0x57, 0xa8, 0x48, 0x2c, 0xe2, 0x02, 0x00, 0x15, 0x26, 0x03, 0x8a, 0x78, 0x9c, 0x8d, 0x93, 0xc9, 0x6e, 0xc3, 0x20, 0x10,
    0x86, 0xef, 0x7d, 0x0a, 0xe4, 0x43, 0x6f, 0x2e, 0x8b, 0xf7, 0x94,
};

static char folder[64], names[8][96];
static const char *in(int slot, const char *name) {
    snprintf(names[slot], sizeof names[slot], "%s/%s", folder, name);
    return names[slot];
}
static void put(const char *path, const void *p, size_t n) {
    int fd = open(path, 0x601, 0644); /* O_WRONLY | O_CREAT | O_TRUNC */
    CHECK(fd >= 0 && write(fd, p, n) == (ssize_t)n && !close(fd));
}
static char large[SIZE], again[SIZE + 1];

static void round_trip(const char *compression, const char *sum) {
    const char *archive = in(0, "made.xar"), *value, *expected[] = {"dir", "dir/large", "dir/link", "a<&>\"'\r", "\x01\xff", "gone", "empty"};
    xar_t x = xar_open(archive, WRITE);
    CHECK(x && !xar_opt_set(x, "compression", compression) && !xar_opt_set(x, "toc-cksum", sum) && !xar_opt_set(x, "file-cksum", sum));
    CHECK(xar_opt_set(x, "compression", "squeeze") == -1);
    xar_subdoc_t s = xar_subdoc_new(x, "attributes");
    CHECK(s && !xar_subdoc_prop_set(s, "major-version", "2") && !xar_subdoc_prop_set(s, "deep/er", "<1>"));
    xar_file_t dir = xar_add_frompath(x, NULL, "dir", folder);
    CHECK(dir && xar_add_frompath(x, dir, "large", in(1, "large")) && xar_add_frompath(x, dir, "link", in(1, "link")));
    CHECK(xar_add_frombuffer(x, NULL, expected[3], large, 1000) && xar_add_frombuffer(x, NULL, expected[4], large, 10));
    xar_file_t gone = xar_add_frombuffer(x, NULL, "gone", "", 1);
    CHECK(gone && !xar_prop_set(gone, "delete", "true") && xar_add_frombuffer(x, NULL, "empty", "", 0));
    CHECK(!xar_add_frompath(x, NULL, "missing", in(1, "missing")) && *__error() == 2);
    CHECK(!xar_close(x));

    CHECK((x = xar_open(archive, READ)));
    s = xar_subdoc_first(x);
    CHECK(s && !strcmp(xar_subdoc_name(s), "attributes") && !xar_subdoc_next(s));
    CHECK(!xar_subdoc_prop_get(s, "major-version", &value) && !strcmp(value, "2"));
    CHECK(!xar_subdoc_prop_get(s, "deep/er", &value) && !strcmp(value, "<1>") && xar_subdoc_prop_get(s, "minor-version", &value) == -1);
    xar_iter_t it = xar_iter_new();
    int at = 0;
    for (xar_file_t f = xar_file_first(x, it); f; f = xar_file_next(it), at++) {
        char *path = xar_get_path(f), *data;
        size_t size;
        CHECK(at < 7 && !strcmp(path, expected[at]) && !xar_verify(x, f));
        free(path);
        CHECK(xar_prop_get(f, "delete", &value) == (at == 5 ? 0 : -1));
        if (at == 1) {
            CHECK(!xar_prop_get(f, "data/size", &value) && !strcmp(value, "300000") && !xar_prop_get(f, "mode", &value) && !strcmp(value, "0640"));
            CHECK(!xar_extract_tobuffersz(x, f, &data, &size) && size == SIZE && !memcmp(data, large, SIZE));
            free(data);
            CHECK(!xar_extract_tofile(x, f, in(2, "out")));
            int fd = open(names[2], 0);
            CHECK(read(fd, again, sizeof again) == SIZE && !memcmp(again, large, SIZE) && !close(fd));
            CHECK(getxattr(names[2], "org.example.note", again, 16, 0, 0) == 4 && !memcmp(again, "note", 4));
        } else if (at == 2) {
            CHECK(!xar_extract_tofile(x, f, in(2, "out")) && readlink(names[2], again, 16) == 5 && !memcmp(again, "large", 5));
        } else if (at == 3 || at == 4) {
            CHECK(!xar_extract_tobuffersz(x, f, &data, &size) && size == (at == 3 ? 1000 : 10) && !memcmp(data, large, size));
            free(data);
        } else if (at == 6) {
            CHECK(xar_extract_tobuffersz(x, f, &data, &size) == -1 && !xar_extract_tofile(x, f, in(2, "out")));
            int fd = open(names[2], 0);
            CHECK(fd >= 0 && read(fd, again, 1) == 0 && !close(fd));
        }
    }
    CHECK(at == 7);
    xar_iter_free(it);
    CHECK(!xar_close(x));
}

static void outside(void) {
    const char *archive = in(0, "made.xar");
    xar_t x = xar_open(archive, WRITE);
    CHECK(xar_add_frombuffer(x, NULL, "../up", "x", 1) && xar_add_frombuffer(x, NULL, "/top", "x", 1) && xar_add_frombuffer(x, NULL, "a..b/..c", "x", 1));
    CHECK(!xar_close(x) && (x = xar_open(archive, READ)));
    xar_iter_t it = xar_iter_new();
    CHECK(!xar_get_safe_path(xar_file_first(x, it)) && !xar_get_safe_path(xar_file_next(it)));
    char *path = xar_get_safe_path(xar_file_next(it));
    CHECK(path && !strcmp(path, "a..b/..c") && !xar_file_next(it));
    free(path);
    xar_iter_free(it);
    xar_close(x);
}

int main(void) {
    snprintf(folder, sizeof folder, "/tmp/xar.XXXXXX");
    CHECK(mkdtemp(folder));
    for (unsigned i = 0, v = 1; i < SIZE; i++) {
        if (i % 7 == 0) v = v * 1103515245 + 12345;
        large[i] = (char)(v >> 16);
    }
    put(in(1, "large"), large, SIZE);
    CHECK(!chmod(names[1], 0640) && !symlink("large", in(2, "link")));
    CHECK(!setxattr(names[1], "org.example.note", "note", 4, 0, 0));

    put(in(0, "made.xar"), foreign, sizeof foreign);
    xar_t x = xar_open(names[0], READ);
    CHECK(x);
    xar_iter_t it = xar_iter_new();
    xar_file_t f = xar_file_first(x, it);
    char *path = xar_get_path(f), *data;
    size_t size;
    CHECK(!strcmp(path, "d") && !xar_extract_tofile(x, f, in(3, "d")) && !access(names[3], 0) && !rmdir(names[3]));
    free(path);
    f = xar_file_next(it);
    path = xar_get_path(f);
    CHECK(!strcmp(path, "d/a & b.txt") && !xar_extract_tobuffersz(x, f, &data, &size) && size == 10 && !memcmp(data, "hello xar\n", 10));
    free(path);
    free(data);
    CHECK(!xar_file_next(it) && !xar_close(x));
    xar_iter_free(it);

    /* Damaged: the last byte of the file's data (20 unused ones follow), then
     * one of the table. */
    unsigned char bad[sizeof foreign];
    memcpy(bad, foreign, sizeof bad);
    bad[sizeof bad - 21] ^= 1;
    put(names[0], bad, sizeof bad);
    CHECK((x = xar_open(names[0], READ)));
    it = xar_iter_new();
    xar_file_first(x, it);
    f = xar_file_next(it);
    CHECK(xar_verify(x, f) == -1 && xar_extract_tobuffersz(x, f, &data, &size) == -1 && xar_extract_tofile(x, f, in(3, "never")) == -1 && access(names[3], 0));
    xar_iter_free(it);
    xar_close(x);
    bad[60] ^= 1;
    put(names[0], bad, sizeof bad);
    CHECK(!xar_open(names[0], READ));
    put(names[0], bad, 20);
    CHECK(!xar_open(names[0], READ) && !xar_open(in(3, "never"), READ) && *__error() == 2);

    round_trip("gzip", "sha1");
    round_trip("bzip2", "sha256");
    round_trip("none", "md5");
    round_trip("lzma", "sha512");
    outside();
    for (int i = 0; i < 4; i++) unlink(in(0, (const char *[]){"made.xar", "large", "link", "out"}[i]));
    CHECK(!rmdir(folder));
    puts("xar ok");
    return 0;
}
