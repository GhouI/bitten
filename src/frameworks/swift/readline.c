/* readLine(), over the program's own standard input, which C code in it may
 * read as well. */
#define _GNU_SOURCE
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>

#include "dx.h"
#include "dx_stdio.h"

/* A line with its end, to be freed; NULL at the end of the input. */
static char *read_line(long *length) {
    char *line = NULL;
    size_t room = 0;
    ssize_t n;
    FILE *in = dx_file_host(dx_stdin);
    while ((n = getline(&line, &room, in)) < 0 && ferror(in) && errno == EINTR) clearerr(in);
    if (n < 0) {
        free(line);
        return NULL;
    }
    *length = n;
    return line;
}
DX_EXPORT("_bitten_read_line", read_line);
