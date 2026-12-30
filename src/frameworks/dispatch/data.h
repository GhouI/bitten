#ifndef DX_DISPATCH_DATA_H
#define DX_DISPATCH_DATA_H

#include "internal.h"

/* What I/O channels (io.c) use of data objects (data.c). */
struct dispatch_data;
struct dispatch_data *dispatch_data_none(void);
/* Takes over `data` and the malloc'd `buffer`. */
struct dispatch_data *dispatch_data_append(struct dispatch_data *data, void *buffer, size_t size);
struct dispatch_data *dispatch_data_part(struct dispatch_data *data, size_t offset, size_t length);
struct dispatch_data *dispatch_data_flat(struct dispatch_data *data);
const void *dispatch_data_bytes(struct dispatch_data *data);     /* of a flat one */
size_t dispatch_data_size(struct dispatch_data *data);

#endif
