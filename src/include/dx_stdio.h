/* Darwin's FILE around a host one (src/libsystem/stdio.c). */
#ifndef BITTEN_DX_STDIO_H
#define BITTEN_DX_STDIO_H
#include <stdio.h>

typedef struct d_FILE d_FILE;
d_FILE *dx_file_wrap(FILE *host);  /* NULL for NULL */
FILE *dx_file_host(d_FILE *f);     /* the stream behind it */
int dx_file_close(d_FILE *f);      /* fclose, with a host errno */
size_t dx_file_read(void *p, size_t size, size_t n, d_FILE *f);
size_t dx_file_write(const void *p, size_t size, size_t n, d_FILE *f);
extern d_FILE *dx_stdin, *dx_stdout, *dx_stderr; /* the program may reassign them */
#endif
