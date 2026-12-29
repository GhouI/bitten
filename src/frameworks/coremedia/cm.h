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

enum {
    /* of sample buffers */
    kSampleAllocationFailed = -12730, kParameterMissing = -12731, kAlreadyHasData = -12732, kNotReady = -12733,
    kIndexOutOfRange = -12734, kNoSizes = -12735, kNoTimes = -12736, kArrayTooSmall = -12737,
    kInvalidEntryCount = -12738, kCannotSubdivide = -12739, kInvalidMediaFormat = -12743, kInvalidated = -12744,
    kDataFailed = -16750,
};
struct cm_format;
struct cm_sample {
    struct cf_object base;
    struct cv_attachments attachments;
    const void *data;
    struct cv_pixel_buffer *image;
    struct cm_format *format;
    CFIndex samples, times, sizes;
    cm_timing *timing;
    size_t *size;
    struct cf_array *sample_attachments;
    int32_t (*make_ready)(struct cm_sample *, void *);
    void *make_ready_context;
    bool ready, invalid;
    int32_t failure;
    cm_time output_time;
};
int32_t d_CMSampleBufferCreate(const void *allocator, const void *data, Boolean ready,
                               int32_t (*make_ready)(struct cm_sample *, void *), void *context,
                               struct cm_format *format, CFIndex samples, CFIndex times, const cm_timing *timing,
                               CFIndex sizes, const size_t *size, struct cm_sample **out);
cm_time cm_output_presentation_time(struct cm_sample *);
int32_t d_CMSampleBufferSetDataBuffer(struct cm_sample *, const void *data);
size_t d_CMSampleBufferGetSampleSize(struct cm_sample *, CFIndex i);
struct cm_asbd { /* AudioStreamBasicDescription */
    double rate;
    uint32_t format, flags, packet_bytes, packet_frames, frame_bytes, channels, bits, reserved;
};
const struct cm_asbd *d_CMAudioFormatDescriptionGetStreamBasicDescription(const struct cm_format *);
int32_t d_CMVideoFormatDescriptionCreate(const void *allocator, uint32_t codec, int32_t width, int32_t height,
                                         const struct cf_dict *extensions, struct cm_format **out);
int32_t cm_format_for_image(const void *allocator, struct cv_pixel_buffer *image, struct cm_format **out);
bool cm_format_matches_image(const struct cm_format *format, struct cv_pixel_buffer *image);

#endif
