/* Darwin scandir/alphasort (both plain and $INODE64 symbol variants). */
#include "darwin.h"

struct d_dirent {
    uint64_t d_ino;
    uint64_t d_seekoff;
    uint16_t d_reclen;
    uint16_t d_namlen;
    uint8_t d_type;
    char d_name[1024];
};

extern int scandir_inode64(const char *, struct d_dirent ***,
    int (*)(const struct d_dirent *),
    int (*)(const struct d_dirent **, const struct d_dirent **))
    __asm__("_scandir$INODE64");
extern int alphasort_inode64(const struct d_dirent **,
    const struct d_dirent **) __asm__("_alphasort$INODE64");
extern int scandir(const char *, struct d_dirent ***,
    int (*)(const struct d_dirent *),
    int (*)(const struct d_dirent **, const struct d_dirent **));
extern int alphasort(const struct d_dirent **, const struct d_dirent **);

int getpid(void);
int mkdir(const char *, unsigned short);
int rmdir(const char *);

static int filter_az(const struct d_dirent *e) {
    return e->d_namlen == 1 && (e->d_name[0] == 'a' || e->d_name[0] == 'z');
}

static int filter_none(const struct d_dirent *e) {
    (void)e;
    return 0;
}

static int compare_desc(const struct d_dirent **a, const struct d_dirent **b) {
    return (*b)->d_name[0] - (*a)->d_name[0];
}

int main(void) {
    char root[128], da[160], dz[160];
    snprintf(root, sizeof root, "/tmp/bitten-scandir-%d", getpid());
    snprintf(da, sizeof da, "%s/a", root);
    snprintf(dz, sizeof dz, "%s/z", root);

    rmdir(da); rmdir(dz); rmdir(root);
    CHECK(mkdir(root, 0700) == 0 && mkdir(da, 0700) == 0 && mkdir(dz, 0700) == 0);

    /* $INODE64 with custom filter and descending comparator */
    struct d_dirent **entries = NULL;
    int count = scandir_inode64(root, &entries, filter_az, compare_desc);
    CHECK(count == 2);
    CHECK(entries[0]->d_name[0] == 'z' && entries[1]->d_name[0] == 'a');
    CHECK(entries[0]->d_namlen == 1 && entries[0]->d_type == 4 && entries[0]->d_ino != 0);
    CHECK(entries[0]->d_reclen >= 24 && (entries[0]->d_reclen & 7) == 0);
    CHECK(alphasort_inode64((const struct d_dirent **)&entries[0],
                            (const struct d_dirent **)&entries[1]) > 0);
    for (int i = 0; i < count; i++) free(entries[i]);
    free(entries);

    /* Plain scandir + alphasort ascending */
    entries = NULL;
    count = scandir(root, &entries, filter_az, alphasort);
    CHECK(count == 2 && !strcmp(entries[0]->d_name, "a") && !strcmp(entries[1]->d_name, "z"));
    for (int i = 0; i < count; i++) free(entries[i]);
    free(entries);

    /* NULL filter & NULL comparator includes ".", "..", "a", "z" */
    entries = NULL;
    count = scandir(root, &entries, NULL, NULL);
    CHECK(count == 4);
    for (int i = 0; i < count; i++) free(entries[i]);
    free(entries);

    /* Filter rejecting everything returns 0 with a freeable list */
    entries = NULL;
    count = scandir(root, &entries, filter_none, NULL);
    CHECK(count == 0 && entries != NULL);
    free(entries);

    /* Missing path returns -1 with Darwin ENOENT (2) */
    errno = 0;
    CHECK(scandir("/tmp/bitten-no-such-dir-999999", &entries, NULL, NULL) == -1 && errno == 2);

    rmdir(da); rmdir(dz); rmdir(root);
    puts("scandir ok");
    return 0;
}
