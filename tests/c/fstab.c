/* getfsent(3) and its kin walk the table of file systems, which may be empty. */
#include "darwin.h"

struct fstab { char *fs_spec, *fs_file, *fs_vfstype, *fs_mntops, *fs_type; int fs_freq, fs_passno; };
extern struct fstab *getfsent(void), *getfsspec(const char *), *getfsfile(const char *);
extern int setfsent(void);
extern void endfsent(void);

int main(void) {
    struct fstab *e;
    int n = 0, again = 0;
    while ((e = getfsent())) CHECK(e->fs_spec && e->fs_file && e->fs_vfstype && e->fs_mntops && e->fs_type && ++n);
    if (setfsent()) while (getfsent()) again++;
    CHECK(n == again);
    CHECK(!getfsfile("/no such place") && !getfsspec("no such disk"));
    endfsent();
    puts("fstab ok");
    return 0;
}
