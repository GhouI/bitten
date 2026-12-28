/* Format descriptions made from H.264 and H.265 parameter sets: the picture's
 * size, shape and colours are read out of the sequence parameter set (ITU-T
 * H.264 7.3.2.1 and E.1, H.265 7.3.2.2 and E.2), and the sets are kept as the
 * avcC or hvcC record that goes into files (ISO/IEC 14496-15). */
#include "cm.h"

enum { kInvalidParameter = -12710, kAllocationFailed = -12711 };
extern const void *d_kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms, *d_kCMFormatDescriptionExtension_FullRangeVideo;
extern const void *d_kCVImageBufferFieldCountKey, *d_kCVImageBufferPixelAspectRatioKey, *d_kCVImageBufferPixelAspectRatioHorizontalSpacingKey,
    *d_kCVImageBufferPixelAspectRatioVerticalSpacingKey, *d_kCVImageBufferChromaLocationTopFieldKey,
    *d_kCVImageBufferChromaLocationBottomFieldKey, *d_kCVImageBufferChromaLocation_Left, *d_kCVImageBufferChromaLocation_Center,
    *d_kCVImageBufferChromaLocation_TopLeft, *d_kCVImageBufferChromaLocation_Top, *d_kCVImageBufferChromaLocation_BottomLeft,
    *d_kCVImageBufferChromaLocation_Bottom, *d_kCVImageBufferColorPrimariesKey, *d_kCVImageBufferTransferFunctionKey;

/* ---- bits ------------------------------------------------------------------------ */

struct bits { const uint8_t *p; size_t size, at; bool over; }; /* at: in bits */
static uint32_t u(struct bits *b, int n) {
    uint32_t value = 0;
    for (; n; n--, b->at++) {
        if (b->at / 8 >= b->size) { b->over = true; return 0; }
        value = value << 1 | (b->p[b->at / 8] >> (7 - b->at % 8) & 1);
    }
    return value;
}
static uint32_t ue(struct bits *b) { /* Exp-Golomb */
    int zeros = 0;
    while (!b->over && !u(b, 1)) if (++zeros > 31) { b->over = true; return 0; }
    return b->over ? 0 : (1u << zeros) - 1 + u(b, zeros);
}
static int32_t se(struct bits *b) {
    uint32_t n = ue(b);
    return n & 1 ? (int32_t)(n / 2 + 1) : -(int32_t)(n / 2);
}
/* A set without the 3 bytes that keep start codes out of it. */
static uint8_t *unescape(const uint8_t *set, size_t size, size_t *length) {
    uint8_t *out = malloc(size + 1);
    size_t n = 0;
    int zeros = 0;
    for (size_t i = 0; out && i < size; i++) {
        if (zeros >= 2 && set[i] == 3) { zeros = 0; continue; }
        zeros = set[i] ? 0 : zeros + 1;
        out[n++] = set[i];
    }
    *length = n;
    return out;
}

/* ---- sequence parameter sets --------------------------------------------------------- */

struct sequence {
    uint32_t chroma, luma_depth, chroma_depth; /* depths less 8 */
    uint64_t width, height;
    uint32_t across, down; /* the shape of a pixel, or 0 */
    uint32_t primaries, transfer, matrix, chroma_top, chroma_bottom;
    bool full, progressive, has_colours;
    uint8_t profile[12]; /* H.265: profile space to level */
    uint32_t layers, nested;
};
/* The start of the video usability information, which the two codecs share. */
static void usability(struct bits *b, struct sequence *s) {
    static const uint8_t shapes[17][2] = {{0, 0}, {1, 1}, {12, 11}, {10, 11}, {16, 11}, {40, 33}, {24, 11}, {20, 11}, {32, 11},
                                          {80, 33}, {18, 11}, {15, 11}, {64, 33}, {160, 99}, {4, 3}, {3, 2}, {2, 1}};
    if (u(b, 1)) {
        uint32_t shape = u(b, 8);
        if (shape == 255) {
            s->across = u(b, 16);
            s->down = u(b, 16);
        } else if (shape < 17) {
            s->across = shapes[shape][0];
            s->down = shapes[shape][1];
        }
    }
    if (u(b, 1)) u(b, 1); /* overscan */
    if (u(b, 1)) {
        u(b, 3);
        s->full = u(b, 1);
        if ((s->has_colours = u(b, 1))) {
            s->primaries = u(b, 8);
            s->transfer = u(b, 8);
            s->matrix = u(b, 8);
        }
    }
    if (u(b, 1)) {
        s->chroma_top = ue(b);
        s->chroma_bottom = ue(b);
    }
}
static bool crop(struct bits *b, struct sequence *s, uint32_t xunit, uint32_t yunit) {
    uint64_t left = ue(b), right = ue(b), top = ue(b), bottom = ue(b);
    if ((left + right) * xunit >= s->width || (top + bottom) * yunit >= s->height) return false;
    s->width -= (left + right) * xunit;
    s->height -= (top + bottom) * yunit;
    return true;
}

static bool h264_has_chroma(uint32_t profile) {
    static const uint8_t with[] = {100, 110, 122, 244, 44, 83, 86, 118, 128, 138, 139, 134, 135};
    return memchr(with, (int)profile, sizeof with) != NULL;
}
static void h264_scaling(struct bits *b, int size) {
    int32_t last = 8, next = 8;
    for (int i = 0; i < size; i++) {
        if (next) next = (last + se(b) + 256) & 255;
        if (next) last = next;
    }
}
static bool h264_sequence(struct bits *b, struct sequence *s) {
    u(b, 8);
    uint32_t profile = u(b, 8);
    u(b, 16);
    ue(b);
    s->chroma = 1;
    bool separate = false;
    if (h264_has_chroma(profile)) {
        if ((s->chroma = ue(b)) == 3) separate = u(b, 1);
        s->luma_depth = ue(b);
        s->chroma_depth = ue(b);
        u(b, 1);
        if (u(b, 1))
            for (int i = 0; i < (s->chroma == 3 ? 12 : 8); i++) if (u(b, 1)) h264_scaling(b, i < 6 ? 16 : 64);
    }
    ue(b);
    uint32_t order = ue(b);
    if (order == 0) ue(b);
    else if (order == 1) {
        u(b, 1);
        se(b);
        se(b);
        uint32_t n = ue(b);
        if (n > 255) return false;
        while (n--) se(b);
    }
    ue(b);
    u(b, 1);
    s->width = ((uint64_t)ue(b) + 1) * 16;
    uint64_t rows = (uint64_t)ue(b) + 1;
    s->progressive = u(b, 1);
    s->height = rows * 16 * (s->progressive ? 1 : 2);
    if (!s->progressive) u(b, 1);
    u(b, 1);
    bool planes = s->chroma && !separate;
    if (u(b, 1) && !crop(b, s, planes && s->chroma < 3 ? 2 : 1, (planes && s->chroma == 1 ? 2 : 1) * (s->progressive ? 1 : 2))) return false;
    if (b->over || s->chroma > 3 || s->luma_depth > 6 || s->chroma_depth > 6) return false;
    if (u(b, 1)) usability(b, s);
    return !b->over;
}

static void h265_scaling(struct bits *b) {
    for (int size = 0; size < 4; size++)
        for (int m = 0; m < 6; m += size == 3 ? 3 : 1) {
            if (!u(b, 1)) { ue(b); continue; }
            int n = size ? 64 : 16;
            if (size > 1) se(b);
            while (n--) se(b);
        }
}
/* A short-term reference picture set; how many pictures it has is all that the next one needs. */
static bool h265_references(struct bits *b, uint32_t i, uint32_t counts[65]) {
    if (i && u(b, 1)) {
        u(b, 1);
        ue(b);
        uint32_t n = 0;
        for (uint32_t j = 0; j <= counts[i - 1]; j++) {
            bool used = u(b, 1);
            n += used || u(b, 1);
        }
        counts[i] = n;
        return n <= 16;
    }
    uint32_t before = ue(b), after = ue(b);
    if (before > 16 || after > 16) return false;
    for (uint32_t j = 0; j < before + after; j++) {
        ue(b);
        u(b, 1);
    }
    counts[i] = before + after;
    return true;
}
static bool h265_sequence(struct bits *b, struct sequence *s) {
    u(b, 20);
    uint32_t more = u(b, 3);
    s->layers = more + 1;
    s->nested = u(b, 1);
    for (int i = 0; i < 12; i++) s->profile[i] = (uint8_t)u(b, 8);
    uint32_t present = 0;
    for (uint32_t i = 0; i < 8 && more; i++) present |= u(b, 2) << (2 * i);
    for (uint32_t i = 0; i < more; i++) {
        if (present >> (2 * i) & 2) for (int k = 0; k < 11; k++) u(b, 8);
        if (present >> (2 * i) & 1) u(b, 8);
    }
    ue(b);
    bool separate = (s->chroma = ue(b)) == 3 && u(b, 1);
    s->width = ue(b);
    s->height = ue(b);
    bool planes = s->chroma && !separate;
    if (u(b, 1) && !crop(b, s, planes && s->chroma < 3 ? 2 : 1, planes && s->chroma == 1 ? 2 : 1)) return false;
    s->luma_depth = ue(b);
    s->chroma_depth = ue(b);
    if (b->over || !s->width || !s->height || s->chroma > 3 || s->luma_depth > 8 || s->chroma_depth > 8) return false;
    uint32_t order_bits = ue(b) + 4;
    for (uint32_t i = u(b, 1) ? 0 : more; i <= more; i++) {
        ue(b);
        ue(b);
        ue(b);
    }
    for (int i = 0; i < 6; i++) ue(b);
    if (u(b, 1) && u(b, 1)) h265_scaling(b);
    u(b, 2);
    if (u(b, 1)) { /* PCM */
        u(b, 8);
        ue(b);
        ue(b);
        u(b, 1);
    }
    uint32_t sets = ue(b), counts[65];
    if (sets > 64 || order_bits > 16) return false;
    for (uint32_t i = 0; i < sets; i++) if (!h265_references(b, i, counts)) return false;
    if (u(b, 1)) {
        uint32_t n = ue(b);
        if (n > 32) return false;
        while (n--) u(b, (int)order_bits + 1);
    }
    u(b, 2);
    s->progressive = true;
    if (u(b, 1)) usability(b, s);
    return !b->over;
}

/* ---- records --------------------------------------------------------------------------- */

struct set { const uint8_t *bytes; size_t size; int type; };
struct record { uint8_t *bytes; size_t size; };
static void put(struct record *r, uint32_t value) { r->bytes[r->size++] = (uint8_t)value; }
static uint32_t put_sets(struct record *r, const struct set *sets, size_t n, int type, bool write) {
    uint32_t count = 0;
    for (size_t i = 0; i < n; i++) {
        if (sets[i].type != type) continue;
        count++;
        if (!write) continue;
        put(r, (uint32_t)(sets[i].size >> 8));
        put(r, (uint32_t)sets[i].size);
        memcpy(r->bytes + r->size, sets[i].bytes, sets[i].size);
        r->size += sets[i].size;
    }
    return count;
}
enum { H264_SEQUENCE = 7, H264_PICTURE = 8, H264_EXTENSION = 13, H265_VIDEO = 32, H265_SEQUENCE = 33, H265_PICTURE = 34,
       H265_PREFIX_SEI = 39, H265_SUFFIX_SEI = 40 };
static void h264_record(struct record *r, const struct set *sets, size_t n, const uint8_t *sps, const struct sequence *s, int header) {
    put(r, 1);
    for (int i = 1; i < 4; i++) put(r, sps[i]); /* profile, compatibility, level */
    put(r, 0xfc | (uint32_t)(header - 1));
    put(r, 0xe0 | put_sets(r, sets, n, H264_SEQUENCE, false));
    put_sets(r, sets, n, H264_SEQUENCE, true);
    put(r, put_sets(r, sets, n, H264_PICTURE, false));
    put_sets(r, sets, n, H264_PICTURE, true);
    if (!h264_has_chroma(sps[1])) return;
    put(r, 0xfc | s->chroma);
    put(r, 0xf8 | s->luma_depth);
    put(r, 0xf8 | s->chroma_depth);
    put(r, put_sets(r, sets, n, H264_EXTENSION, false));
    put_sets(r, sets, n, H264_EXTENSION, true);
}
static void h265_record(struct record *r, const struct set *sets, size_t n, const struct sequence *s, int header) {
    static const int order[] = {H265_VIDEO, H265_SEQUENCE, H265_PICTURE, H265_PREFIX_SEI, H265_SUFFIX_SEI};
    put(r, 1);
    for (int i = 0; i < 12; i++) put(r, s->profile[i]);
    put(r, 0xf0); /* no least segmentation */
    put(r, 0);
    put(r, 0xfc); /* nor a known way to decode in parallel */
    put(r, 0xfc | s->chroma);
    put(r, 0xf8 | s->luma_depth);
    put(r, 0xf8 | s->chroma_depth);
    put(r, 0); /* average frame rate: not given */
    put(r, 0);
    put(r, s->layers << 3 | s->nested << 2 | (uint32_t)(header - 1));
    size_t arrays = r->size;
    put(r, 0);
    for (size_t i = 0; i < sizeof order / sizeof *order; i++) {
        uint32_t count = put_sets(r, sets, n, order[i], false);
        if (!count) continue;
        r->bytes[arrays]++;
        put(r, 0x80 | (uint32_t)order[i]); /* and none are in the samples */
        put(r, count >> 8);
        put(r, count);
        put_sets(r, sets, n, order[i], true);
    }
}

/* ---- descriptions -------------------------------------------------------------------------- */

static void put_number(struct cf_dict *dict, const void *key, int64_t value) {
    const void *n = d_CFNumberCreate(NULL, 4, &value); /* kCFNumberSInt64Type */
    cv_put(dict, key, n);
    d_CFRelease(n);
}
static void describe(struct cf_dict *e, const struct sequence *s) {
    if (s->chroma == 1) {
        const void *places[] = {d_kCVImageBufferChromaLocation_Left, d_kCVImageBufferChromaLocation_Center, d_kCVImageBufferChromaLocation_TopLeft,
                                d_kCVImageBufferChromaLocation_Top, d_kCVImageBufferChromaLocation_BottomLeft, d_kCVImageBufferChromaLocation_Bottom};
        if (s->chroma_top < 6) cv_put(e, d_kCVImageBufferChromaLocationTopFieldKey, places[s->chroma_top]);
        if (s->chroma_bottom < 6) cv_put(e, d_kCVImageBufferChromaLocationBottomFieldKey, places[s->chroma_bottom]);
    }
    if (s->progressive) put_number(e, d_kCVImageBufferFieldCountKey, 1);
    cv_put(e, d_kCMFormatDescriptionExtension_FullRangeVideo, s->full ? d_kCFBooleanTrue : d_kCFBooleanFalse);
    if (s->across && s->down) {
        struct cf_dict *shape = cv_mutable_dict();
        put_number(shape, d_kCVImageBufferPixelAspectRatioHorizontalSpacingKey, s->across);
        put_number(shape, d_kCVImageBufferPixelAspectRatioVerticalSpacingKey, s->down);
        cv_put(e, d_kCVImageBufferPixelAspectRatioKey, shape);
        d_CFRelease(shape);
    }
    if (!s->has_colours) return;
    const struct { const char *name; const void *key; uint32_t code; } colours[] = {
        {"_CVColorPrimariesGetStringForIntegerCodePoint", d_kCVImageBufferColorPrimariesKey, s->primaries},
        {"_CVTransferFunctionGetStringForIntegerCodePoint", d_kCVImageBufferTransferFunctionKey, s->transfer},
        {"_CVYCbCrMatrixGetStringForIntegerCodePoint", d_kCVImageBufferYCbCrMatrixKey, s->matrix},
    };
    for (int i = 0; i < 3; i++) {
        const void *(*name)(int) = dx_registry_lookup(colours[i].name);
        if (name && colours[i].code != 2 /* unspecified */) cv_put(e, colours[i].key, name((int)colours[i].code));
    }
}

static int32_t from_sets(const void *allocator, bool hevc, size_t count, const uint8_t *const *bytes, const size_t *sizes,
                         int header, const struct cf_dict *extensions, struct cm_format **out) {
    if (!out) return kInvalidParameter;
    *out = NULL;
    if (count < (hevc ? 3 : 2) || count > 255 || !bytes || !sizes || (header != 1 && header != 2 && header != 4)) return kInvalidParameter;
    struct set *sets = calloc(count, sizeof *sets);
    if (!sets) return kAllocationFailed;
    const struct set *sequence = NULL;
    size_t total = 64;
    bool video = !hevc, picture = false, valid = true;
    for (size_t i = 0; i < count; i++) {
        if (!bytes[i] || sizes[i] < (hevc ? 3 : 2) || sizes[i] > 0xffff) { valid = false; break; }
        sets[i] = (struct set){bytes[i], sizes[i], hevc ? bytes[i][0] >> 1 & 63 : bytes[i][0] & 31};
        total += sizes[i] + 2;
        int type = sets[i].type;
        if (type == (hevc ? H265_SEQUENCE : H264_SEQUENCE)) { if (!sequence) sequence = &sets[i]; }
        else if (type == (hevc ? H265_PICTURE : H264_PICTURE)) picture = true;
        else if (hevc && type == H265_VIDEO) video = true;
        else if (hevc ? type != H265_PREFIX_SEI && type != H265_SUFFIX_SEI : type != H264_EXTENSION) valid = false;
    }
    int32_t status = valid && sequence && video && picture ? 0 : kInvalidParameter;
    struct sequence s = {0};
    if (!status) {
        size_t length;
        uint8_t *plain = unescape(sequence->bytes, sequence->size, &length);
        struct bits b = {plain, length, 0, false};
        if (!plain) status = kAllocationFailed;
        else if (!(hevc ? h265_sequence(&b, &s) : h264_sequence(&b, &s)) || s.width > INT32_MAX || s.height > INT32_MAX) status = kInvalidParameter;
        free(plain);
    }
    struct record r = {status ? NULL : malloc(total), 0};
    if (!status && !r.bytes) status = kAllocationFailed;
    if (!status) {
        if (hevc) h265_record(&r, sets, count, &s, header);
        else h264_record(&r, sets, count, sequence->bytes, &s, header);
        struct cf_dict *e = cv_mutable_dict(), *atoms = cv_mutable_dict();
        describe(e, &s);
        struct cv_attachments given = {.lock = PTHREAD_MUTEX_INITIALIZER, .of = {e}};
        cv_attach_all(&given, extensions, ATTACH_LOCAL); /* the caller's win */
        e = given.of[0];
        struct cf_data *data = d_CFDataCreate(NULL, r.bytes, (CFIndex)r.size);
        cv_put(atoms, hevc ? d___CFStringMakeConstantString("hvcC") : d___CFStringMakeConstantString("avcC"), data);
        cv_put(e, d_kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms, atoms);
        status = d_CMVideoFormatDescriptionCreate(allocator, hevc ? 'hvc1' : 'avc1', (int32_t)s.width, (int32_t)s.height, e, out);
        d_CFRelease(data);
        d_CFRelease(atoms);
        d_CFRelease(e);
    }
    free(r.bytes);
    free(sets);
    return status;
}
static int32_t d_CMVideoFormatDescriptionCreateFromH264ParameterSets(
    const void *allocator, size_t count, const uint8_t *const *sets, const size_t *sizes, int header, struct cm_format **out) {
    return from_sets(allocator, false, count, sets, sizes, header, NULL, out);
}
DX_FN(CMVideoFormatDescriptionCreateFromH264ParameterSets);
static int32_t d_CMVideoFormatDescriptionCreateFromHEVCParameterSets(
    const void *allocator, size_t count, const uint8_t *const *sets, const size_t *sizes, int header,
    const struct cf_dict *extensions, struct cm_format **out) {
    return from_sets(allocator, true, count, sets, sizes, header, extensions, out);
}
DX_FN(CMVideoFormatDescriptionCreateFromHEVCParameterSets);
