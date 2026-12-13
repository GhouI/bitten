/* bitten SDK: <libgen.h>. */
#ifndef BITTEN_LIBGEN_H
#define BITTEN_LIBGEN_H
#include <sys/cdefs.h>
__BEGIN_DECLS
char *basename(char *);
char *basename_r(const char *, char *);
char *dirname_r(const char *, char *);
char *dirname(char *);
__END_DECLS
#endif
