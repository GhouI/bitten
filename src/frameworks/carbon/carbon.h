/* What Carbon and CoreServices' files share. */
#ifndef DX_CARBON_H
#define DX_CARBON_H
#include <stdbool.h>
#include <stdint.h>

#include "../corefoundation/cf.h"

typedef int32_t OSStatus;
typedef int16_t OSErr;
enum { noErr = 0, nsvErr = -35, fnfErr = -43, dupFNErr = -48, paramErr = -50, memFullErr = -108, dirNFErr = -120 };
#define CODE(a, b, c, d) ((uint32_t)(a) << 24 | (uint32_t)(b) << 16 | (uint32_t)(c) << 8 | (uint32_t)(d))

/* The file a reference is to, or NULL once it is gone (files.c). */
struct fs_ref { uint32_t magic, number; uint8_t rest[72]; };
const char *carbon_path_of(const struct fs_ref *ref);

/* A Memory Manager handle (coreservices.c). */
struct handle { char *block; long size; };
struct handle *d_NewHandleClear(long size);

#endif
