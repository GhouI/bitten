/* Sample buffers of audio: made from packets, filled from AudioBufferLists,
 * and read back as them. The samples of non-interleaved audio lie in the
 * block buffer one channel after another. Also the times samples have once
 * the trims and the speed that a buffer's attachments ask for are applied. */
#include <math.h>
#include <stddef.h>

#include "cm.h"

enum { IS_NON_INTERLEAVED = 1 << 5, LINEAR_PCM = 'lpcm', ASSURE_16_BYTE_ALIGNMENT = 1 };
enum { ASSURE_MEMORY_NOW = 1 }; /* of block buffers */
struct audio_buffer { uint32_t channels, size; void *data; };
struct audio_buffer_list { uint32_t count; struct audio_buffer buffers[1]; };
struct packet { int64_t start; uint32_t frames, size; }; /* AudioStreamPacketDescription */

static int32_t new_block(const void *allocator, size_t size, const void **out, uint8_t **bytes) {
    int32_t (*make)(const void *, void *, size_t, const void *, const void *, size_t, size_t, uint32_t, const void **) =
        dx_registry_lookup("_CMBlockBufferCreateWithMemoryBlock");
    int32_t (*pointer)(const void *, size_t, size_t *, size_t *, uint8_t **) = dx_registry_lookup("_CMBlockBufferGetDataPointer");
    int32_t status = make(NULL, NULL, size, allocator, NULL, 0, size, ASSURE_MEMORY_NOW, out);
    return status ? status : pointer(*out, 0, NULL, NULL, bytes);
}
static int32_t copy_bytes(const void *block, size_t offset, size_t size, void *to) {
    int32_t (*copy)(const void *, size_t, size_t, void *) = dx_registry_lookup("_CMBlockBufferCopyDataBytes");
    return size ? copy(block, offset, size, to) : 0;
}
static size_t block_length(const void *block) {
    size_t (*length)(const void *) = dx_registry_lookup("_CMBlockBufferGetDataLength");
    return length(block);
}
/* How many buffers audio of this format is in, and the bytes of each. */
static uint32_t buffers_of(const struct cm_sample *s, const struct cm_asbd *f, size_t total, size_t *each) {
    uint32_t n = f->format == LINEAR_PCM && f->flags & IS_NON_INTERLEAVED && f->channels ? f->channels : 1;
    *each = f->format == LINEAR_PCM ? (size_t)s->samples * f->frame_bytes : total;
    return n;
}

static int32_t d_CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
    struct cm_sample *s, size_t *needed, struct audio_buffer_list *list, size_t size, const void *structure_allocator,
    const void *memory_allocator, uint32_t flags, const void **block_out) {
    if (block_out) *block_out = NULL;
    if (!s) return kParameterMissing;
    const struct cm_asbd *f = d_CMAudioFormatDescriptionGetStreamBasicDescription(s->format);
    if (!f) return kInvalidMediaFormat;
    if (!s->data) return kParameterMissing;
    size_t total = block_length(s->data), each;
    uint32_t n = buffers_of(s, f, total, &each);
    if (each > UINT32_MAX || each * n > total) return kInvalidMediaFormat;
    size_t need = offsetof(struct audio_buffer_list, buffers) + n * sizeof(struct audio_buffer);
    if (needed) *needed = need;
    if (!list && !block_out) return 0; /* only the size was asked for */
    if (!list || !block_out) return kParameterMissing;
    if (size < need) return kArrayTooSmall;

    int32_t (*pointer)(const void *, size_t, size_t *, size_t *, uint8_t **) = dx_registry_lookup("_CMBlockBufferGetDataPointer");
    const void *block = s->data;
    uint8_t *bytes = NULL;
    size_t run = 0, stride = each;
    int32_t status = each ? pointer(block, 0, &run, NULL, &bytes) : 0;
    if (status) return status;
    bool align = flags & ASSURE_16_BYTE_ALIGNMENT && ((uintptr_t)bytes % 16 || (n > 1 && each % 16));
    if (run < each * n || align) {
        if (align) stride = (each + 15) & ~(size_t)15;
        status = new_block(memory_allocator, stride * n, &block, &bytes);
        for (uint32_t i = 0; !status && i < n; i++) status = copy_bytes(s->data, i * each, each, bytes + i * stride);
        if (status) {
            if (block && block != s->data) d_CFRelease(block);
            return status;
        }
    } else d_CFRetain(block);
    list->count = n;
    for (uint32_t i = 0; i < n; i++)
        list->buffers[i] = (struct audio_buffer){n > 1 ? 1 : f->channels, (uint32_t)each, bytes + i * stride};
    *block_out = block;
    return 0;
}
DX_FN(CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer);

static int32_t d_CMSampleBufferSetDataBufferFromAudioBufferList(struct cm_sample *s, const void *structure_allocator,
                                                                const void *memory_allocator, uint32_t flags,
                                                                const struct audio_buffer_list *list) {
    if (!s || !list) return kParameterMissing;
    if (s->data || s->image) return kAlreadyHasData;
    const struct cm_asbd *f = d_CMAudioFormatDescriptionGetStreamBasicDescription(s->format);
    if (!f) return kInvalidMediaFormat;
    size_t each;
    uint32_t n = buffers_of(s, f, list->count ? list->buffers[0].size : 0, &each);
    if (list->count != n || !each) return kInvalidMediaFormat;
    for (uint32_t i = 0; i < n; i++) if (!list->buffers[i].data || list->buffers[i].size < each) return kInvalidMediaFormat;
    const void *block = NULL;
    uint8_t *bytes;
    int32_t status = new_block(memory_allocator, each * n, &block, &bytes);
    for (uint32_t i = 0; !status && i < n; i++) memcpy(bytes + i * each, list->buffers[i].data, each);
    if (!status) status = d_CMSampleBufferSetDataBuffer(s, block);
    if (block) d_CFRelease(block);
    return status;
}
DX_FN(CMSampleBufferSetDataBufferFromAudioBufferList);

static int32_t d_CMSampleBufferCopyPCMDataIntoAudioBufferList(struct cm_sample *s, int32_t first, int32_t frames,
                                                              struct audio_buffer_list *list) {
    if (!s || !list) return kParameterMissing;
    const struct cm_asbd *f = d_CMAudioFormatDescriptionGetStreamBasicDescription(s->format);
    if (!f || f->format != LINEAR_PCM) return kInvalidMediaFormat;
    if (!s->data) return kParameterMissing;
    if (first < 0 || frames < 0 || (CFIndex)first + frames > s->samples) return kIndexOutOfRange;
    size_t each, size = (size_t)frames * f->frame_bytes;
    uint32_t n = buffers_of(s, f, 0, &each);
    if (list->count != n) return kInvalidMediaFormat;
    for (uint32_t i = 0; i < n; i++) if (!list->buffers[i].data || list->buffers[i].size < size) return kArrayTooSmall;
    for (uint32_t i = 0; i < n; i++) {
        int32_t status = copy_bytes(s->data, i * each + (size_t)first * f->frame_bytes, size, list->buffers[i].data);
        if (status) return status;
        list->buffers[i].size = (uint32_t)size;
    }
    return 0;
}
DX_FN(CMSampleBufferCopyPCMDataIntoAudioBufferList);

/* One time for the first sample; the others follow from how long one lasts. */
static int32_t d_CMAudioSampleBufferCreateWithPacketDescriptions(
    const void *allocator, const void *data, Boolean ready, int32_t (*make_ready)(struct cm_sample *, void *), void *context,
    struct cm_format *format, CFIndex samples, cm_time start, const struct packet *packets, struct cm_sample **out) {
    if (!out) return kParameterMissing;
    *out = NULL;
    const struct cm_asbd *f = d_CMAudioFormatDescriptionGetStreamBasicDescription(format);
    if (!f || f->rate < 1) return kInvalidMediaFormat;
    if (samples < 1) return kInvalidEntryCount;
    int32_t rate = (int32_t)(f->rate == rint(f->rate) ? f->rate : 1e9);
    int64_t lasts = f->packet_frames ? f->packet_frames : 1;
    cm_timing timing = {d_CMTimeMake(f->rate == rint(f->rate) ? lasts : (int64_t)rint((double)lasts * 1e9 / f->rate), rate),
                        start, d_kCMTimeInvalid};
    size_t one = f->packet_bytes, *sizes = NULL;
    CFIndex count = one ? 1 : 0;
    if (f->format == LINEAR_PCM && f->flags & IS_NON_INTERLEAVED) count = 0; /* a sample is not in one piece */
    else if (packets) {
        if (!(sizes = malloc((size_t)samples * sizeof *sizes))) return kSampleAllocationFailed;
        for (CFIndex i = 0; i < samples; i++) sizes[i] = packets[i].size;
        count = samples;
    } else if (!one) return kParameterMissing;
    int32_t status = d_CMSampleBufferCreate(allocator, data, ready, make_ready, context, format, samples, 1, &timing, count,
                                            sizes ? sizes : &one, out);
    free(sizes);
    return status;
}
DX_FN(CMAudioSampleBufferCreateWithPacketDescriptions);
static int32_t d_CMAudioSampleBufferCreateReadyWithPacketDescriptions(
    const void *allocator, const void *data, struct cm_format *format, CFIndex samples, cm_time start,
    const struct packet *packets, struct cm_sample **out) {
    if (!data) return kParameterMissing;
    return d_CMAudioSampleBufferCreateWithPacketDescriptions(allocator, data, 1, NULL, NULL, format, samples, start, packets, out);
}
DX_FN(CMAudioSampleBufferCreateReadyWithPacketDescriptions);

/* Packets that are all of one size need no describing. */
static int32_t d_CMSampleBufferGetAudioStreamPacketDescriptions(struct cm_sample *s, size_t size, struct packet *out, size_t *needed) {
    if (needed) *needed = 0;
    if (!s) return kParameterMissing;
    if (!d_CMAudioFormatDescriptionGetStreamBasicDescription(s->format)) return kInvalidMediaFormat;
    if (s->sizes < 2 && !(s->sizes == 1 && !d_CMAudioFormatDescriptionGetStreamBasicDescription(s->format)->packet_bytes)) return 0;
    size_t need = (size_t)s->samples * sizeof *out;
    if (needed) *needed = need;
    if (!out) return 0;
    if (size < need) return kArrayTooSmall;
    int64_t at = 0;
    for (CFIndex i = 0; i < s->samples; i++) {
        size_t bytes = d_CMSampleBufferGetSampleSize(s, i);
        out[i] = (struct packet){at, 0, (uint32_t)bytes};
        at += (int64_t)bytes;
    }
    return 0;
}
DX_FN(CMSampleBufferGetAudioStreamPacketDescriptions);

/* ---- times when output ------------------------------------------------------------- */

struct output { cm_time start, end, at; double speed; bool reverse; }; /* what is output of the samples, from when */
static cm_time trim(struct cm_sample *s, const char *name) {
    cm_time (*from)(const void *) = dx_registry_lookup("_CMTimeMakeFromDictionary");
    const void *dict = cv_attachment(&s->attachments, d___CFStringMakeConstantString(name), NULL, false);
    cm_time t = dict && d_CFGetTypeID(dict) == CF_DICTIONARY ? from(dict) : d_kCMTimeZero;
    return cm_numeric(t) ? t : d_kCMTimeZero;
}
static struct output output_of(struct cm_sample *s) {
    cm_time (*start)(struct cm_sample *) = dx_registry_lookup("_CMSampleBufferGetPresentationTimeStamp");
    cm_time (*duration)(struct cm_sample *) = dx_registry_lookup("_CMSampleBufferGetDuration");
    cm_time (*minus)(cm_time, cm_time) = dx_registry_lookup("_CMTimeSubtract");
    struct output o = {.speed = 1};
    o.start = start(s);
    o.end = minus(d_CMTimeAdd(o.start, duration(s)), trim(s, "TrimDurationAtEnd"));
    o.start = d_CMTimeAdd(o.start, trim(s, "TrimDurationAtStart"));
    o.at = s->output_time.flags & TIME_VALID ? s->output_time : o.start;
    double speed = fabs(cv_number(cv_attachment(&s->attachments, d___CFStringMakeConstantString("SpeedMultiplier"), NULL, false), 1));
    if (speed > 0) o.speed = speed;
    const void *reverse = cv_attachment(&s->attachments, d___CFStringMakeConstantString("Reverse"), NULL, false);
    o.reverse = reverse && d_CFEqual(reverse, d_kCFBooleanTrue);
    return o;
}
static cm_time scaled(cm_time t, double speed) {
    cm_time (*by)(cm_time, double) = dx_registry_lookup("_CMTimeMultiplyByFloat64");
    return speed == 1 || !cm_numeric(t) ? t : by(t, 1 / speed);
}
cm_time cm_output_presentation_time(struct cm_sample *s) { return output_of(s).at; }
static cm_time d_CMSampleBufferGetOutputDuration(struct cm_sample *s) {
    cm_time (*minus)(cm_time, cm_time) = dx_registry_lookup("_CMTimeSubtract");
    if (!s) return d_kCMTimeInvalid;
    struct output o = output_of(s);
    return scaled(minus(o.end, o.start), o.speed);
}
DX_FN(CMSampleBufferGetOutputDuration);
static cm_time moved(struct output *o, cm_time t, cm_time duration) {
    cm_time (*minus)(cm_time, cm_time) = dx_registry_lookup("_CMTimeSubtract");
    if (!cm_numeric(t)) return t;
    return d_CMTimeAdd(o->at, scaled(o->reverse ? minus(o->end, d_CMTimeAdd(t, duration)) : minus(t, o->start), o->speed));
}
static cm_time d_CMSampleBufferGetOutputDecodeTimeStamp(struct cm_sample *s) {
    cm_time (*decode)(struct cm_sample *) = dx_registry_lookup("_CMSampleBufferGetDecodeTimeStamp");
    if (!s) return d_kCMTimeInvalid;
    struct output o = output_of(s);
    o.reverse = false;
    return moved(&o, decode(s), d_kCMTimeZero);
}
DX_FN(CMSampleBufferGetOutputDecodeTimeStamp);
static int32_t d_CMSampleBufferGetOutputSampleTimingInfoArray(struct cm_sample *s, CFIndex capacity, cm_timing *out, CFIndex *needed) {
    if (!s) return kParameterMissing;
    /* One entry stands for all samples, unless they come out backwards. */
    struct output o = output_of(s);
    CFIndex n = o.reverse && s->times == 1 ? s->samples : s->times;
    if (needed) *needed = n;
    if (!n) return kNoTimes;
    if (!out) return 0;
    if (capacity < n) return kArrayTooSmall;
    int32_t (*info)(struct cm_sample *, CFIndex, cm_timing *) = dx_registry_lookup("_CMSampleBufferGetSampleTimingInfo");
    for (CFIndex i = 0; i < n; i++) {
        cm_timing t;
        int32_t status = info(s, i, &t);
        if (status) return status;
        struct output forward = o;
        forward.reverse = false;
        out[i] = (cm_timing){scaled(t.duration, o.speed), moved(&o, t.presentation, t.duration), moved(&forward, t.decode, d_kCMTimeZero)};
    }
    return 0;
}
DX_FN(CMSampleBufferGetOutputSampleTimingInfoArray);
