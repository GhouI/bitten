/* Shared by OpenGL.framework's sources. */
#ifndef BITTEN_OPENGL_H
#define BITTEN_OPENGL_H
#include <stdbool.h>

/* Finds a function of the host's OpenGL, or NULL. */
void *dx_gl_host(const char *name);
/* Fills the table that every exported gl function jumps through. */
void dx_gl_bind_all(void);
/* The function a program gets for one of the host's, where a texture may show a surface. */
void *dx_gl_surface_call(const char *name, void *host);
/* Loads the host's OpenGL once; false when there is none. */
bool dx_gl_available(void);
#endif
