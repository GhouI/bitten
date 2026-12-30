/* Who may have the display's page, and see and use the windows on it. */
#pragma once
#include <stdbool.h>

/* The bytes of display_token, and its 0. */
enum { DISPLAY_TOKEN_SIZE = 33 };
/* The status a request is answered with: 200, or why it is refused. `near`
 * is whether the connection comes from this machine, as far as is known. */
int display_access(const char *request, const char *token, bool near);
/* A header's value, up to the end of its line, into out; how many such headers there are. */
int display_header(const char *request, const char *name, char *out, unsigned long size);
