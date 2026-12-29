/* Symbols answered by the host's own copy of a library that macOS ships too. */
#ifndef BITTEN_HOSTLIB_H
#define BITTEN_HOSTLIB_H
/* The address of a symbol (a Mach-O name) of the system library a program
 * asks it of, or NULL when that library is not one of these. */
void *dx_host_library_symbol(const char *library, const char *symbol);
/* The same by C name, for the files here that stand in front of a library
 * where its interface differs: also what programs may not have as it is. */
void *dx_host_library_call(const char *library, const char *name);
#endif
