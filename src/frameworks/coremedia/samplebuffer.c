/* CMSampleBuffer: media samples (compressed bytes in a block buffer, or a
 * picture in an image buffer) with their format, sizes and times, and the
 * attachments that CoreMedia's buffers and CoreVideo's carry alike. */
#include "cm.h"

enum {
    kAllocationFailed = -12730, kParameterMissing = -12731, kAlreadyHasData = -12732, kNotReady = -12733,
    kIndexOutOfRange = -12734, kNoSizes = -12735, kNoTimes = -12736, kArrayTooSmall = -12737,
    kInvalidEntryCount = -12738, kCannotSubdivide = -12739, kInvalidMediaFormat = -12743, kInvalidated = -12744,
    kDataFailed = -16750,
};
#define SAMPLE_TAGS(X) \
    X(kCMSampleAttachmentKey_NotSync, "NotSync") \
    X(kCMSampleAttachmentKey_PartialSync, "PartialSync") \
    X(kCMSampleAttachmentKey_HasRedundantCoding, "HasRedundantCoding") \
    X(kCMSampleAttachmentKey_IsDependedOnByOthers, "IsDependedOnByOthers") \
    X(kCMSampleAttachmentKey_DependsOnOthers, "DependsOnOthers") \
    X(kCMSampleAttachmentKey_EarlierDisplayTimesAllowed, "EarlierDisplayTimesAllowed") \
    X(kCMSampleAttachmentKey_DisplayImmediately, "DisplayImmediately") \
    X(kCMSampleAttachmentKey_DoNotDisplay, "DoNotDisplay") \
    X(kCMSampleBufferAttachmentKey_ResetDecoderBeforeDecoding, "ResetDecoderBeforeDecoding") \
    X(kCMSampleBufferAttachmentKey_DrainAfterDecoding, "DrainAfterDecoding") \
    X(kCMSampleBufferAttachmentKey_PostNotificationWhenConsumed, "PostNotificationWhenConsumed") \
    X(kCMSampleBufferAttachmentKey_ResumeOutput, "ResumeOutput") \
    X(kCMSampleBufferAttachmentKey_TransitionID, "TransitionID") \
    X(kCMSampleBufferAttachmentKey_TrimDurationAtStart, "TrimDurationAtStart") \
    X(kCMSampleBufferAttachmentKey_TrimDurationAtEnd, "TrimDurationAtEnd") \
    X(kCMSampleBufferAttachmentKey_SpeedMultiplier, "SpeedMultiplier") \
    X(kCMSampleBufferAttachmentKey_Reverse, "Reverse") \
    X(kCMSampleBufferAttachmentKey_FillDiscontinuitiesWithSilence, "FillDiscontinuitiesWithSilence") \
    X(kCMSampleBufferAttachmentKey_EmptyMedia, "EmptyMedia") \
    X(kCMSampleBufferAttachmentKey_PermanentEmptyMedia, "PermanentEmptyMedia") \
    X(kCMSampleBufferAttachmentKey_DisplayEmptyMediaImmediately, "DisplayEmptyMediaImmediately") \
    X(kCMSampleBufferAttachmentKey_EndsPreviousSampleDuration, "EndsPreviousSampleDuration") \
    X(kCMSampleBufferAttachmentKey_DroppedFrameReason, "DroppedFrameReason") \
    X(kCMSampleBufferAttachmentKey_ForceKeyFrame, "ForceKeyFrame")
#define DECLARE(tag, value) static const void *d_##tag; DX_EXPORT("_" #tag, &d_##tag);
SAMPLE_TAGS(DECLARE)
__attribute__((constructor)) static void sample_tags(void) {
#define INITIALIZE(tag, value) d_##tag = d___CFStringMakeConstantString(value);
    SAMPLE_TAGS(INITIALIZE)
}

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
static void sample_destroy(void *object) {
    struct cm_sample *s = object;
    if (s->data) d_CFRelease(s->data);
    if (s->image) d_CFRelease(s->image);
    if (s->format) d_CFRelease(s->format);
    if (s->sample_attachments) d_CFRelease(s->sample_attachments);
    free(s->timing);
    free(s->size);
    cv_attachments_destroy(&s->attachments);
}
static const struct cf_ops sample_ops = {.destroy = sample_destroy};
CF_TYPE_ID(CMSampleBuffer, CF_CM_SAMPLE_BUFFER);

static int32_t make(const void *allocator, const void *data, struct cv_pixel_buffer *image, bool ready,
                    int32_t (*make_ready)(struct cm_sample *, void *), void *context, struct cm_format *format,
                    CFIndex samples, CFIndex times, const cm_timing *timing, CFIndex sizes, const size_t *size,
                    struct cm_sample **out) {
    if (!out) return kParameterMissing;
    *out = NULL;
    if (samples < 0 || (times != 0 && times != 1 && times != samples) || (sizes != 0 && sizes != 1 && sizes != samples))
        return kInvalidEntryCount;
    if ((times && !timing) || (sizes && !size)) return kParameterMissing;
    struct cm_sample *s = cf_alloc(allocator, sizeof *s, CF_CM_SAMPLE_BUFFER, &sample_ops);
    if (!s) return kAllocationFailed;
    cv_attachments_init(&s->attachments);
    s->data = data ? d_CFRetain(data) : NULL;
    s->image = image ? (void *)d_CFRetain(image) : NULL;
    s->format = format ? (void *)d_CFRetain(format) : NULL;
    s->samples = samples;
    s->ready = ready;
    s->make_ready = make_ready;
    s->make_ready_context = context;
    if (times && !(s->timing = malloc((size_t)times * sizeof *timing))) goto failed;
    if (sizes && !(s->size = malloc((size_t)sizes * sizeof *size))) goto failed;
    if (times) memcpy(s->timing, timing, (size_t)times * sizeof *timing);
    if (sizes) memcpy(s->size, size, (size_t)sizes * sizeof *size);
    s->times = times;
    s->sizes = sizes;
    *out = s;
    return 0;
failed:
    d_CFRelease(s);
    return kAllocationFailed;
}

static int32_t d_CMSampleBufferCreate(const void *allocator, const void *data, Boolean ready,
                                      int32_t (*make_ready)(struct cm_sample *, void *), void *context,
                                      struct cm_format *format, CFIndex samples, CFIndex times,
                                      const cm_timing *timing, CFIndex sizes, const size_t *size,
                                      struct cm_sample **out) {
    return make(allocator, data, NULL, ready, make_ready, context, format, samples, times, timing, sizes, size, out);
}
DX_FN(CMSampleBufferCreate);
static int32_t d_CMSampleBufferCreateReady(const void *allocator, const void *data, struct cm_format *format,
                                           CFIndex samples, CFIndex times, const cm_timing *timing, CFIndex sizes,
                                           const size_t *size, struct cm_sample **out) {
    return make(allocator, data, NULL, true, NULL, NULL, format, samples, times, timing, sizes, size, out);
}
DX_FN(CMSampleBufferCreateReady);
static int32_t d_CMSampleBufferCreateForImageBuffer(const void *allocator, struct cv_pixel_buffer *image, Boolean ready,
                                                    int32_t (*make_ready)(struct cm_sample *, void *), void *context,
                                                    struct cm_format *format, const cm_timing *timing,
                                                    struct cm_sample **out) {
    if (!image || !format || !timing || !out) return kParameterMissing;
    *out = NULL;
    if (!cm_format_matches_image(format, image)) return kInvalidMediaFormat;
    return make(allocator, NULL, image, ready, make_ready, context, format, 1, 1, timing, 0, NULL, out);
}
DX_FN(CMSampleBufferCreateForImageBuffer);
static int32_t d_CMSampleBufferCreateReadyWithImageBuffer(const void *allocator, struct cv_pixel_buffer *image,
                                                          struct cm_format *format, const cm_timing *timing,
                                                          struct cm_sample **out) {
    return d_CMSampleBufferCreateForImageBuffer(allocator, image, 1, NULL, NULL, format, timing, out);
}
DX_FN(CMSampleBufferCreateReadyWithImageBuffer);

static struct cf_dict *copy_mutable(const struct cf_dict *dict) {
    struct cf_dict *(*copy)(const void *, CFIndex, const struct cf_dict *) =
        dx_registry_lookup("_CFDictionaryCreateMutableCopy");
    return dict ? copy(NULL, 0, dict) : cv_mutable_dict();
}
/* One dictionary per sample, which the caller fills in. */
static struct cf_array *sample_dictionaries(const struct cf_array *from, CFIndex first, CFIndex count) {
    const void **dicts = calloc((size_t)count, sizeof *dicts);
    if (!dicts) return NULL;
    for (CFIndex i = 0; i < count; i++) dicts[i] = copy_mutable(from ? d_CFArrayGetValueAtIndex(from, first + i) : NULL);
    struct cf_array *array = d_CFArrayCreate(NULL, dicts, count, &d_kCFTypeArrayCallBacks);
    for (CFIndex i = 0; i < count; i++) d_CFRelease(dicts[i]);
    free(dicts);
    return array;
}
static struct cf_array *d_CMSampleBufferGetSampleAttachmentsArray(struct cm_sample *s, Boolean create) {
    if (!s) return NULL;
    pthread_mutex_lock(&s->attachments.lock);
    if (!s->sample_attachments && create && s->samples) s->sample_attachments = sample_dictionaries(NULL, 0, s->samples);
    pthread_mutex_unlock(&s->attachments.lock);
    return s->sample_attachments;
}
DX_FN(CMSampleBufferGetSampleAttachmentsArray);

static int32_t copy_sample(const void *allocator, struct cm_sample *from, CFIndex times, const cm_timing *timing,
                           struct cm_sample **out) {
    if (!from || !out) return kParameterMissing;
    int32_t status = make(allocator, from->data, from->image, from->ready, from->make_ready, from->make_ready_context,
                          from->format, from->samples, times, timing, from->sizes, from->size, out);
    if (status) return status;
    for (uint32_t mode = 0; mode < 2; mode++) {
        struct cf_dict *dict = cv_copy_attachments(&from->attachments, mode);
        cv_attach_all(&(*out)->attachments, dict, mode);
        if (dict) d_CFRelease(dict);
    }
    if (from->sample_attachments)
        (*out)->sample_attachments = sample_dictionaries(from->sample_attachments, 0, from->samples);
    return 0;
}
static int32_t d_CMSampleBufferCreateCopy(const void *allocator, struct cm_sample *from, struct cm_sample **out) {
    return copy_sample(allocator, from, from ? from->times : 0, from ? from->timing : NULL, out);
}
DX_FN(CMSampleBufferCreateCopy);
static int32_t d_CMSampleBufferCreateCopyWithNewTiming(const void *allocator, struct cm_sample *from, CFIndex times,
                                                       const cm_timing *timing, struct cm_sample **out) {
    return copy_sample(allocator, from, times, timing, out);
}
DX_FN(CMSampleBufferCreateCopyWithNewTiming);

/* ---- contents --------------------------------------------------------------------- */

static int32_t d_CMSampleBufferSetDataBuffer(struct cm_sample *s, const void *data) {
    if (!s || !data) return kParameterMissing;
    if (s->data || s->image) return kAlreadyHasData;
    s->data = d_CFRetain(data);
    return 0;
}
DX_FN(CMSampleBufferSetDataBuffer);
#define GET(type, name, value, none) \
    static type d_CMSampleBuffer##name(struct cm_sample *s) { return s ? (value) : (none); } \
    DX_FN(CMSampleBuffer##name)
GET(const void *, GetDataBuffer, s->data, NULL);
GET(struct cv_pixel_buffer *, GetImageBuffer, s->image, NULL);
GET(struct cm_format *, GetFormatDescription, s->format, NULL);
GET(CFIndex, GetNumSamples, s->samples, 0);
GET(Boolean, DataIsReady, s->ready && !s->failure, 0);
GET(Boolean, IsValid, !s->invalid, 0);
static int32_t d_CMSampleBufferSetDataReady(struct cm_sample *s) {
    if (!s) return kParameterMissing;
    if (s->invalid) return kInvalidated;
    s->ready = true;
    return 0;
}
DX_FN(CMSampleBufferSetDataReady);
static int32_t d_CMSampleBufferSetDataFailed(struct cm_sample *s, int32_t status) {
    if (!s) return kParameterMissing;
    s->failure = status ? status : kDataFailed;
    return 0;
}
DX_FN(CMSampleBufferSetDataFailed);
static int32_t d_CMSampleBufferMakeDataReady(struct cm_sample *s) {
    if (!s) return kParameterMissing;
    if (s->invalid) return kInvalidated;
    if (s->failure) return kDataFailed;
    if (s->ready) return 0;
    if (!s->make_ready) return kNotReady;
    int32_t status = s->make_ready(s, s->make_ready_context);
    if (!status) s->ready = true;
    return status;
}
DX_FN(CMSampleBufferMakeDataReady);
static int32_t d_CMSampleBufferInvalidate(struct cm_sample *s) {
    if (!s) return kParameterMissing;
    s->invalid = true;
    return 0;
}
DX_FN(CMSampleBufferInvalidate);

/* ---- sizes and times ------------------------------------------------------------------ */

static size_t d_CMSampleBufferGetSampleSize(struct cm_sample *s, CFIndex i) {
    return s && i >= 0 && i < s->samples && s->sizes ? s->size[s->sizes == 1 ? 0 : i] : 0;
}
DX_FN(CMSampleBufferGetSampleSize);
static size_t d_CMSampleBufferGetTotalSampleSize(struct cm_sample *s) {
    size_t total = 0;
    for (CFIndex i = 0; s && i < s->samples; i++) total += d_CMSampleBufferGetSampleSize(s, i);
    return total;
}
DX_FN(CMSampleBufferGetTotalSampleSize);
static int32_t d_CMSampleBufferGetSampleSizeArray(struct cm_sample *s, CFIndex capacity, size_t *out, CFIndex *needed) {
    if (!s) return kParameterMissing;
    if (needed) *needed = s->sizes;
    if (!s->sizes) return kNoSizes;
    if (!out) return 0;
    if (capacity < s->sizes) return kArrayTooSmall;
    memcpy(out, s->size, (size_t)s->sizes * sizeof *out);
    return 0;
}
DX_FN(CMSampleBufferGetSampleSizeArray);

static cm_timing timing_of(struct cm_sample *s, CFIndex i) {
    if (s->times != 1) return s->timing[i];
    cm_timing t = s->timing[0];
    if (i) {
        cm_time later = d_CMTimeMultiply(t.duration, (int32_t)i);
        t.presentation = d_CMTimeAdd(t.presentation, later);
        t.decode = d_CMTimeAdd(t.decode, later);
    }
    return t;
}
static int32_t d_CMSampleBufferGetSampleTimingInfo(struct cm_sample *s, CFIndex i, cm_timing *out) {
    if (!s || !out) return kParameterMissing;
    if (!s->times) return kNoTimes;
    if (i < 0 || i >= s->samples) return kIndexOutOfRange;
    *out = timing_of(s, i);
    return 0;
}
DX_FN(CMSampleBufferGetSampleTimingInfo);
static int32_t d_CMSampleBufferGetSampleTimingInfoArray(struct cm_sample *s, CFIndex capacity, cm_timing *out,
                                                        CFIndex *needed) {
    if (!s) return kParameterMissing;
    if (needed) *needed = s->times;
    if (!s->times) return kNoTimes;
    if (!out) return 0;
    if (capacity < s->times) return kArrayTooSmall;
    memcpy(out, s->timing, (size_t)s->times * sizeof *out);
    return 0;
}
DX_FN(CMSampleBufferGetSampleTimingInfoArray);

static cm_time d_CMSampleBufferGetDuration(struct cm_sample *s) {
    if (!s || !s->times || !s->samples) return d_kCMTimeInvalid;
    if (s->times == 1) return d_CMTimeMultiply(s->timing[0].duration, (int32_t)s->samples);
    cm_time total = d_kCMTimeZero;
    for (CFIndex i = 0; i < s->times; i++) total = d_CMTimeAdd(total, s->timing[i].duration);
    return total;
}
DX_FN(CMSampleBufferGetDuration);
static cm_time earliest(struct cm_sample *s, bool decode) {
    cm_time first = d_kCMTimeInvalid; /* which compares above every other time */
    for (CFIndex i = 0; s && i < s->times; i++) {
        cm_time t = decode ? s->timing[i].decode : s->timing[i].presentation;
        if (d_CMTimeCompare(t, first) < 0) first = t;
    }
    return first;
}
static cm_time d_CMSampleBufferGetPresentationTimeStamp(struct cm_sample *s) { return earliest(s, false); }
DX_FN(CMSampleBufferGetPresentationTimeStamp);
static cm_time d_CMSampleBufferGetDecodeTimeStamp(struct cm_sample *s) { return earliest(s, true); }
DX_FN(CMSampleBufferGetDecodeTimeStamp);
static cm_time d_CMSampleBufferGetOutputPresentationTimeStamp(struct cm_sample *s) {
    return s && (s->output_time.flags & 1) ? s->output_time : earliest(s, false);
}
DX_FN(CMSampleBufferGetOutputPresentationTimeStamp);
static int32_t d_CMSampleBufferSetOutputPresentationTimeStamp(struct cm_sample *s, cm_time t) {
    if (!s) return kParameterMissing;
    s->output_time = t;
    return 0;
}
DX_FN(CMSampleBufferSetOutputPresentationTimeStamp);

/* Some of the samples, sharing the data. */
static int32_t d_CMSampleBufferCopySampleBufferForRange(const void *allocator, struct cm_sample *s, CFRange range,
                                                        struct cm_sample **out) {
    if (!s || !out) return kParameterMissing;
    *out = NULL;
    if (!cf_range_valid(range, s->samples) || !range.length) return kIndexOutOfRange;
    if (range.length == s->samples) return d_CMSampleBufferCreateCopy(allocator, s, out);
    if (s->image || (s->data && !s->sizes)) return kCannotSubdivide;
    size_t offset = 0, length = 0;
    for (CFIndex i = 0; i < range.location; i++) offset += d_CMSampleBufferGetSampleSize(s, i);
    for (CFIndex i = 0; i < range.length; i++) length += d_CMSampleBufferGetSampleSize(s, range.location + i);
    const void *data = NULL;
    int32_t status = 0;
    if (s->data) {
        int32_t (*part)(const void *, const void *, size_t, size_t, uint32_t, const void **) =
            dx_registry_lookup("_CMBlockBufferCreateWithBufferReference");
        status = part(allocator, s->data, offset, length, 0, &data);
    }
    cm_timing first = s->times ? timing_of(s, range.location) : (cm_timing){0};
    if (!status)
        status = make(allocator, data, NULL, s->ready, s->make_ready, s->make_ready_context, s->format, range.length,
                      s->times > 1 ? range.length : s->times, s->times > 1 ? s->timing + range.location : &first,
                      s->sizes > 1 ? range.length : s->sizes, s->sizes > 1 ? s->size + range.location : s->size, out);
    if (data) d_CFRelease(data);
    if (!status && s->sample_attachments)
        (*out)->sample_attachments = sample_dictionaries(s->sample_attachments, range.location, range.length);
    return status;
}
DX_FN(CMSampleBufferCopySampleBufferForRange);
static int32_t d_CMSampleBufferCallForEachSample(struct cm_sample *s,
                                                 int32_t (*call)(struct cm_sample *, CFIndex, void *), void *context) {
    if (!s || !call) return kParameterMissing;
    for (CFIndex i = 0; i < s->samples; i++) {
        struct cm_sample *one;
        int32_t status = d_CMSampleBufferCopySampleBufferForRange(NULL, s, (CFRange){i, 1}, &one);
        if (status) return status;
        status = call(one, i, context);
        d_CFRelease(one);
        if (status) return status;
    }
    return 0;
}
DX_FN(CMSampleBufferCallForEachSample);

/* ---- attachments ------------------------------------------------------------------------ */

/* Every kind of buffer keeps its attachments right after the CF header. */
static struct cv_attachments *bearer(const void *object) {
    if (!object || !cf_is_cf(object)) return NULL;
    switch (d_CFGetTypeID(object)) {
    case CF_CV_PIXEL_BUFFER: case CF_CM_BLOCK_BUFFER: case CF_CM_SAMPLE_BUFFER: case CF_CM_FORMAT:
        return &((struct cm_sample *)object)->attachments;
    default: return NULL;
    }
}
static void d_CMSetAttachment(const void *target, const void *key, const void *value, uint32_t mode) {
    struct cv_attachments *a = bearer(target);
    if (a) cv_attach(a, key, value, mode);
}
DX_FN(CMSetAttachment);
static const void *d_CMGetAttachment(const void *target, const void *key, uint32_t *mode) {
    struct cv_attachments *a = bearer(target);
    return a ? cv_attachment(a, key, mode, false) : NULL;
}
DX_FN(CMGetAttachment);
static void d_CMRemoveAttachment(const void *target, const void *key) {
    struct cv_attachments *a = bearer(target);
    if (a) cv_detach(a, key);
}
DX_FN(CMRemoveAttachment);
static void d_CMRemoveAllAttachments(const void *target) {
    struct cv_attachments *a = bearer(target);
    if (a) cv_detach_all(a);
}
DX_FN(CMRemoveAllAttachments);
static struct cf_dict *d_CMCopyDictionaryOfAttachments(const void *allocator, const void *target, uint32_t mode) {
    struct cv_attachments *a = bearer(target);
    return a ? cv_copy_attachments(a, mode) : NULL;
}
DX_FN(CMCopyDictionaryOfAttachments);
static void d_CMSetAttachments(const void *target, const struct cf_dict *dict, uint32_t mode) {
    struct cv_attachments *a = bearer(target);
    if (a) cv_attach_all(a, dict, mode);
}
DX_FN(CMSetAttachments);
static void d_CMPropagateAttachments(const void *from, const void *to) {
    struct cv_attachments *a = bearer(from), *b = bearer(to);
    if (a && b) cv_propagate(a, b);
}
DX_FN(CMPropagateAttachments);
