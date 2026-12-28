#ifndef DX_CM_H
#define DX_CM_H
/* CoreMedia times and buffers. Apple's headers pack these to 4 bytes. */
#include "../corevideo/cv.h"

enum { TIME_VALID = 1, TIME_ROUNDED = 2, TIME_POSITIVE_INFINITY = 4, TIME_NEGATIVE_INFINITY = 8,
       TIME_INDEFINITE = 16, TIME_IMPLIED = 28 };
#pragma pack(push, 4)
typedef struct {
    int64_t value;
    int32_t timescale;
    uint32_t flags;
    int64_t epoch;
} cm_time;
typedef struct { cm_time start, duration; } cm_time_range;
typedef struct { cm_time_range source, target; } cm_time_mapping;
typedef struct { cm_time duration, presentation, decode; } cm_timing;
#pragma pack(pop)
_Static_assert(sizeof(cm_time) == 24 && sizeof(cm_timing) == 72, "CMTime");

static inline bool cm_numeric(cm_time t) { return (t.flags & (TIME_VALID | TIME_IMPLIED)) == TIME_VALID; }
extern const cm_time d_kCMTimeInvalid, d_kCMTimeZero;
cm_time d_CMTimeMake(int64_t value, int32_t timescale);
cm_time d_CMTimeAdd(cm_time a, cm_time b);
cm_time d_CMTimeMultiply(cm_time t, int32_t by);
int32_t d_CMTimeCompare(cm_time a, cm_time b);

struct cm_format;
int32_t cm_format_for_image(const void *allocator, struct cv_pixel_buffer *image, struct cm_format **out);
bool cm_format_matches_image(const struct cm_format *format, struct cv_pixel_buffer *image);

#endif
