/* The images of a PDF page, brought to premultiplied RGBA with their masks:
 * stencils, soft masks, explicit masks and colour keys. */
#include <string.h>

#include "pdf.h"

enum { MOST_PIXELS = 1 << 28 };

static struct pdf_object either(const struct pdf_dictionary *d, const char *key, const char *brief) {
    struct pdf_object o = pdf_get(d, key);
    return o.type == PDF_NULL ? pdf_get(d, brief) : o;
}
static bool yes(struct pdf_object o) { return o.type == PDF_BOOLEAN && o.boolean; }

static unsigned sample(const uint8_t *row, size_t i, int bits) {
    size_t bit = i * (size_t)bits;
    if (bits == 8) return row[i];
    if (bits == 16) return row[2 * i];                           /* the high byte is enough here */
    return row[bit / 8] >> (8 - bits - (int)(bit & 7)) & ((1u << bits) - 1);
}

/* One value from 0 to 255 for each pixel: a mask, or a soft mask's grey. */
static uint8_t *read_plane(const struct pdf_stream *s, size_t *width, size_t *height, bool stencil) {
    const struct pdf_dictionary *d = s->dictionary;
    double w = 0, h = 0, bits = 8, decode[2] = {0, 1};
    pdf_number(either(d, "Width", "W"), &w), pdf_number(either(d, "Height", "H"), &h);
    pdf_number(either(d, "BitsPerComponent", "BPC"), &bits);
    if (stencil) bits = 1;
    if (w < 1 || h < 1 || w * h > MOST_PIXELS || (bits != 1 && bits != 2 && bits != 4 && bits != 8 && bits != 16)) return NULL;
    struct pdf_object range = either(d, "Decode", "D");
    if (range.type == PDF_ARRAY) pdf_numbers(range.array, decode, 2);
    size_t n, pw = (size_t)w, ph = (size_t)h;
    enum pdf_format format;
    uint8_t *bytes = pdf_stream_bytes(s, &n, &format), *out = NULL;
    if (bytes && format != PDF_RAW) {                            /* a grey JPEG */
        uint8_t *rgba = format == PDF_JPEG ? cg_jpeg_decode(bytes, n, &pw, &ph) : cg_jpeg2000_decode(bytes, n, &pw, &ph);
        out = rgba ? malloc(pw * ph) : NULL;
        for (size_t i = 0; out && i < pw * ph; i++) out[i] = decode[0] > decode[1] ? 255 - rgba[4 * i] : rgba[4 * i];
        free(rgba);
    } else if (bytes && (out = calloc(pw, ph))) {
        size_t row = (pw * (size_t)bits + 7) / 8;
        double most = bits == 16 ? 255 : (1 << (int)bits) - 1;
        uint8_t table[256];
        for (int i = 0; i < 256; i++) table[i] = (uint8_t)(fmin(fmax(decode[0] + i / most * (decode[1] - decode[0]), 0), 1) * 255 + 0.5);
        for (size_t y = 0; y < ph; y++) {
            if ((y + 1) * row > n) { memset(out + y * pw, stencil ? 255 : 0, (ph - y) * pw); break; }
            for (size_t x = 0; x < pw; x++) out[y * pw + x] = table[sample(bytes + y * row, x, (int)bits)];
        }
    }
    free(bytes);
    *width = pw, *height = ph;
    return out;
}

/* A stencil: where the samples are 0 the current colour goes. */
static struct cg_image *open_stencil(const struct pdf_stream *s) {
    size_t w, h;
    uint8_t *plane = read_plane(s, &w, &h, true), *rgba = plane ? calloc(w * h, 4) : NULL;
    for (size_t i = 0; rgba && i < w * h; i++) rgba[4 * i + 3] = 255 - plane[i];
    struct cg_image *image = rgba ? cg_image_from_rgba(rgba, w, h) : NULL;
    if (image) image->is_mask = true;
    free(plane);
    free(rgba);
    return image;
}

static uint8_t *decode_raw(const struct pdf_stream *s, const struct pdf_dictionary *resources, uint8_t *bytes, size_t n, size_t w, size_t h,
                           int bits, const struct pdf_array *key) {
    struct pdf_space *space = pdf_space_open(either(s->dictionary, "ColorSpace", "CS"), resources);
    if (!space || pdf_space_is_pattern(space) || !pdf_space_components(space)) { pdf_space_free(space); return NULL; }
    int parts = pdf_space_components(space);
    double range[PDF_COMPONENTS * 2], limits[PDF_COMPONENTS * 2];
    for (int k = 0; k < parts; k++) pdf_space_range(space, k, bits, range + 2 * k);
    struct pdf_object decode = either(s->dictionary, "Decode", "D");
    if (decode.type == PDF_ARRAY && decode.array->count >= (size_t)parts * 2) pdf_numbers(decode.array, range, (size_t)parts * 2);
    bool keyed = key && pdf_numbers(key, limits, (size_t)parts * 2) == (size_t)parts * 2;
    for (int k = 0; keyed && bits == 16 && k < parts * 2; k++) limits[k] = floor(limits[k] / 256);
    size_t row = (w * (size_t)parts * (size_t)bits + 7) / 8;
    double most = bits == 16 ? 255 : (1 << bits) - 1;
    uint8_t *rgba = calloc(w * h, 4), (*table)[3] = NULL;
    /* One component has few colours, each worked out once. */
    if (rgba && parts == 1 && (table = calloc(256, sizeof *table)))
        for (int i = 0; i <= (int)most; i++) {
            double v = range[0] + i / most * (range[1] - range[0]), rgb[3];
            pdf_space_rgb(space, &v, rgb);
            for (int k = 0; k < 3; k++) table[i][k] = (uint8_t)(rgb[k] * 255 + 0.5);
        }
    uint32_t last = 0;
    uint8_t last_rgb[3] = {0};
    bool have_last = false;
    for (size_t y = 0; rgba && y < h && y * row < n; y++) {
        size_t have = n - y * row < row ? (n - y * row) * 8 / ((size_t)parts * (size_t)bits) : w;
        for (size_t x = 0; x < w && x < have; x++) {
            uint8_t *to = rgba + (y * w + x) * 4;
            unsigned raw[PDF_COMPONENTS];
            bool cut = keyed;
            uint32_t packed = 0;
            for (int k = 0; k < parts; k++) {
                raw[k] = sample(bytes + y * row, x * (size_t)parts + (size_t)k, bits);
                cut = cut && raw[k] >= limits[2 * k] && raw[k] <= limits[2 * k + 1];
                packed = packed << 8 | raw[k];
            }
            if (cut) continue;
            to[3] = 255;
            if (table) { memcpy(to, table[raw[0]], 3); continue; }
            if (!(have_last && parts <= 4 && packed == last)) {
                double c[PDF_COMPONENTS], rgb[3];
                for (int k = 0; k < parts; k++) c[k] = range[2 * k] + raw[k] / most * (range[2 * k + 1] - range[2 * k]);
                pdf_space_rgb(space, c, rgb);
                for (int k = 0; k < 3; k++) last_rgb[k] = (uint8_t)(rgb[k] * 255 + 0.5);
                last = packed, have_last = true;
            }
            memcpy(to, last_rgb, 3);
        }
    }
    free(table);
    pdf_space_free(space);
    return rgba;
}

/* Colours stay as fine as they are and the mask is brought to their size, or
 * the other way round when the mask is the finer. */
static uint8_t *masked(uint8_t *rgba, size_t *w, size_t *h, const uint8_t *mask, size_t mw, size_t mh) {
    if (mw * mh > *w * *h) {
        uint8_t *large = malloc(mw * mh * 4);
        for (size_t y = 0; large && y < mh; y++)
            for (size_t x = 0; x < mw; x++) memcpy(large + (y * mw + x) * 4, rgba + (y * *h / mh * *w + x * *w / mw) * 4, 4);
        if (large) free(rgba), rgba = large, *w = mw, *h = mh;
    }
    for (size_t y = 0; y < *h; y++)
        for (size_t x = 0; x < *w; x++) {
            uint8_t *p = rgba + (y * *w + x) * 4;
            unsigned a = mask[y * mh / *h * mw + x * mw / *w];
            for (int k = 0; k < 4; k++) p[k] = (uint8_t)((p[k] * a + 127) / 255);
        }
    return rgba;
}

/* A mask far finer than any page is drawn costs seconds: averaged down to a
 * size that is still finer. */
enum { ENOUGH = 1 << 24 };
static void lessen(uint8_t *mask, size_t *w, size_t *h) {
    size_t by = 1;
    while ((*w / by) * (*h / by) > ENOUGH) by++;
    if (by == 1 || *w < by || *h < by) return;
    size_t nw = *w / by, nh = *h / by;
    for (size_t y = 0; y < nh; y++)
        for (size_t x = 0; x < nw; x++) {
            size_t sum = 0;
            for (size_t j = 0; j < by; j++)
                for (size_t i = 0; i < by; i++) sum += mask[(y * by + j) * *w + x * by + i];
            mask[y * nw + x] = (uint8_t)(sum / (by * by));
        }
    *w = nw, *h = nh;
}

struct cg_image *pdf_image_open(const struct pdf_stream *s, const struct pdf_dictionary *resources) {
    const struct pdf_dictionary *d = s->dictionary;
    if (yes(either(d, "ImageMask", "IM"))) return open_stencil(s);
    double w = 0, h = 0, bits = 8;
    pdf_number(either(d, "Width", "W"), &w), pdf_number(either(d, "Height", "H"), &h);
    pdf_number(either(d, "BitsPerComponent", "BPC"), &bits);
    if (w < 1 || h < 1 || w * h > MOST_PIXELS) return NULL;
    size_t n, pw = (size_t)w, ph = (size_t)h;
    enum pdf_format format;
    uint8_t *bytes = pdf_stream_bytes(s, &n, &format), *rgba = NULL;
    if (!bytes) return NULL;
    struct pdf_object mask = pdf_get(d, "Mask"), soft = pdf_get(d, "SMask");
    const struct pdf_array *key = mask.type == PDF_ARRAY ? mask.array : NULL;
    if (format == PDF_RAW) {
        if (bits == 1 || bits == 2 || bits == 4 || bits == 8 || bits == 16) rgba = decode_raw(s, resources, bytes, n, pw, ph, (int)bits, key);
    } else if (format == PDF_JPEG) {
        /* Its samples as they are, when the space is more than a plain one. */
        int parts;
        uint8_t *samples = cg_jpeg_samples(bytes, n, &pw, &ph, &parts);
        struct pdf_space *space = samples ? pdf_space_open(either(d, "ColorSpace", "CS"), resources) : NULL;
        if (space && pdf_space_components(space) == parts) rgba = decode_raw(s, resources, samples, pw * ph * (size_t)parts, pw, ph, 8, key);
        else if (samples) rgba = cg_jpeg_decode(bytes, n, &pw, &ph);
        pdf_space_free(space);
        free(samples);
    } else rgba = cg_jpeg2000_decode(bytes, n, &pw, &ph);
    free(bytes);
    if (!rgba) return NULL;
    const struct pdf_stream *over = soft.type == PDF_STREAM ? soft.stream : mask.type == PDF_STREAM ? mask.stream : NULL;
    if (over) {
        size_t mw, mh;
        bool stencil = soft.type != PDF_STREAM && yes(pdf_get(over->dictionary, "ImageMask"));
        uint8_t *plane = read_plane(over, &mw, &mh, stencil);
        for (size_t i = 0; plane && stencil && i < mw * mh; i++) plane[i] = (uint8_t)~plane[i];     /* 1 hides */
        if (plane) lessen(plane, &mw, &mh);
        if (plane) rgba = masked(rgba, &pw, &ph, plane, mw, mh);
        free(plane);
    }
    struct cg_image *image = cg_image_from_rgba(rgba, pw, ph);
    if (image) image->interpolate = true;
    free(rgba);
    return image;
}
