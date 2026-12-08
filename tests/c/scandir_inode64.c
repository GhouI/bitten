#include "darwin.h"
struct directory_entry {
    unsigned long long inode, seekoff;
    unsigned short reclen, namlen;
    unsigned char type;
    char name[1024];
};
extern int d_scandir(const char *, struct directory_entry ***,
    int (*)(const struct directory_entry *),
    int (*)(const struct directory_entry **, const struct directory_entry **))
    __asm__("_scandir$INODE64");
extern int d_alphasort(const struct directory_entry **,
    const struct directory_entry **) __asm__("_alphasort$INODE64");
extern int mkdir(const char *, unsigned short);
extern int rmdir(const char *);
static int filter(const struct directory_entry *e) {
    return e->namlen == 1 && (e->name[0] == 'a' || e->name[0] == 'z');
}
static int compare(const struct directory_entry **a, const struct directory_entry **b) {
    return (*b)->name[0] - (*a)->name[0];
}
int main(void) {
    const char *root = "bitten-scandir-test";
    if (mkdir(root, 0700) || mkdir("bitten-scandir-test/a", 0700)
        || mkdir("bitten-scandir-test/z", 0700)) return 1;
    struct directory_entry **entries;
    int count = d_scandir(root, &entries, filter, compare);
    int bad = count != 2;
    if (!bad)
        bad = entries[0]->name[0] != 'z' || entries[1]->name[0] != 'a'
            || entries[0]->namlen != 1 || entries[0]->type != 4
            || d_alphasort((const struct directory_entry **)&entries[0],
                           (const struct directory_entry **)&entries[1]) <= 0;
    if (count >= 0) {
        for (int i = 0; i < count; i++) free(entries[i]);
        free(entries);
    }
    rmdir("bitten-scandir-test/a"); rmdir("bitten-scandir-test/z"); rmdir(root);
    return !!bad;
}
