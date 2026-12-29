/* Shared by OpenGL.framework's sources. */
#ifndef BITTEN_OPENGL_H
#define BITTEN_OPENGL_H
#include <stdbool.h>

/* Finds a function of the host's OpenGL, or NULL. */
void *dx_gl_host(const char *name);
/* Fills the table that every exported gl function jumps through. */
void dx_gl_bind_all(void);
/* Loads the host's OpenGL once; false when there is none. */
bool dx_gl_available(void);
/* This thread's context, and what the contexts that share textures with one have in common. */
void *dx_gl_current(void);
const void *dx_gl_group(const void *context);

/* surfaces.c: textures on an IOSurface's memory. What stands in for the
 * host's function of that name, or the host's own. */
void *dx_gl_surfaces_hook(const char *name, void *host);
/* The current context's drawing is about to be seen by others. */
void dx_gl_surfaces_flush(void);
/* A context has gone; group is not NULL when it was the last that shared. */
void dx_gl_surfaces_forget(const void *context, const void *group);
#endif
