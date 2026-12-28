#ifndef BITTEN_HOSTLIB_H
#define BITTEN_HOSTLIB_H

/* The host's version of a symbol of one of the libraries the two systems
 * share, or NULL. `library` is the path the program links. */
void *dx_host_library_symbol(const char *library, const char *symbol);

#endif
