/* ImageIO's image destinations: PNG and JPEG files, of one image, and TIFF
 * files, of several. Other types cannot be written, and creating a destination for one
 * fails. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "cg.h"
#include "../zlib/zlib_internal.h"

typedef Boolean (*url_path_fn)(const void *, Boolean, uint8_t *, CFIndex);
static char *url_path(const void *url) {
    url_path_fn path_of = (url_path_fn)dx_registry_lookup("_CFURLGetFileSystemRepresentation");
    char path[4096];
    return url && path_of && path_of(url, 1, (uint8_t *)path, sizeof path) ? strdup(path) : NULL;
}

/* ---- data consumers ---- */

struct consumer_callbacks {
    size_t (*put)(void *info, const void *bytes, size_t count);
    void (*release)(void *info);
};
struct cg_consumer {
    struct cf_object base;
    struct consumer_callbacks callbacks;
    void *info;
    struct cf_data *data;
    char *path;
    FILE *file;
};
static void consumer_destroy(void *object) {
    struct cg_consumer *c = object;
    if (c->callbacks.release) c->callbacks.release(c->info);
    if (c->data) d_CFRelease(c->data);
    if (c->file) fclose(c->file);
    free(c->path);
}
static const struct cf_ops consumer_ops = {.destroy = consumer_destroy};
CF_TYPE_ID(CGDataConsumer, CF_CG_CONSUMER);
static struct cg_consumer *consumer(void) { return cf_alloc(NULL, sizeof(struct cg_consumer), CF_CG_CONSUMER, &consumer_ops); }

static struct cg_consumer *d_CGDataConsumerCreate(void *info, const struct consumer_callbacks *callbacks) {
    if (!callbacks || !callbacks->put) return NULL;
    struct cg_consumer *c = consumer();
    if (c) c->callbacks = *callbacks, c->info = info;
    return c;
}
DX_FN(CGDataConsumerCreate);
static struct cg_consumer *d_CGDataConsumerCreateWithCFData(struct cf_data *data) {
    struct cg_consumer *c = data ? consumer() : NULL;
    if (c) c->data = (struct cf_data *)d_CFRetain(data);
    return c;
}
DX_FN(CGDataConsumerCreateWithCFData);
static struct cg_consumer *d_CGDataConsumerCreateWithURL(const void *url) {
    char *path = url_path(url);
    FILE *file = path ? fopen(path, "wbe") : NULL;
    struct cg_consumer *c = file ? consumer() : NULL;
    if (c) c->path = path, c->file = file;
    else {
        if (file) fclose(file);
        free(path);
    }
    return c;
}
DX_FN(CGDataConsumerCreateWithURL);
static struct cg_consumer *d_CGDataConsumerRetain(struct cg_consumer *c) { return c ? (struct cg_consumer *)d_CFRetain(c) : NULL; }
DX_FN(CGDataConsumerRetain);
static void d_CGDataConsumerRelease(struct cg_consumer *c) { if (c) d_CFRelease(c); }
DX_FN(CGDataConsumerRelease);

bool cg_consumer_put(struct cg_consumer *c, const uint8_t *bytes, size_t n) {
    if (c->data) return d_CFDataAppendBytes(c->data, bytes, (CFIndex)n), true;
    if (c->file) return fwrite(bytes, 1, n, c->file) == n && !fflush(c->file);
    while (n) {
        size_t took = c->callbacks.put(c->info, bytes, n);
        if (!took || took > n) return false;
        bytes += took;
        n -= took;
    }
    return true;
}

/* ---- PNG ---- */

static uint8_t *chunk(uint8_t *at, const char *type, const uint8_t *body, uint32_t n) {
    uint32_t length = __builtin_bswap32(n);
    memcpy(at, &length, 4);
    memcpy(at + 4, type, 4);
    if (n) memmove(at + 8, body, n);
    uint32_t crc = __builtin_bswap32((uint32_t)dz_crc32(0, at + 4, (size_t)n + 4));
    memcpy(at + 8 + n, &crc, 4);
    return at + 12 + n;
}
static uint8_t *png(const struct cg_image *image, size_t *length) {
    size_t w = image->width, h = image->height, row = w * 4 + 1;
    if (!w || !h || w > 0x7fffffff / 4 || h > SIZE_MAX / 2 / row || row * h > 0x7fffffff) return NULL;
    uint8_t *raw = malloc(row * h);
    unsigned long packed = row * h + row * h / 1000 + 128;
    uint8_t *out = malloc(packed + 8 + 25 + 12 + 12);
    if (!raw || !out) { free(raw); free(out); return NULL; }
    for (size_t y = 0; y < h; y++) {
        uint8_t *to = raw + y * row;
        const uint8_t *from = image->rgba + y * w * 4;
        *to++ = 0; /* no filter */
        for (size_t x = 0; x < w; x++, to += 4, from += 4) {
            unsigned a = from[3];
            for (int k = 0; k < 3; k++) to[k] = a && a < 255 ? (uint8_t)((from[k] * 255u + a / 2) / a > 255 ? 255 : (from[k] * 255u + a / 2) / a) : from[k];
            to[3] = (uint8_t)a;
        }
    }
    memcpy(out, "\x89PNG\r\n\x1a\n", 8);
    uint32_t width = __builtin_bswap32((uint32_t)w), height = __builtin_bswap32((uint32_t)h);
    uint8_t head[13] = {[8] = 8 /* bits */, 6 /* RGBA */, 0, 0, 0};
    memcpy(head, &width, 4);
    memcpy(head + 4, &height, 4);
    uint8_t *at = chunk(out + 8, "IHDR", head, sizeof head);
    dz_stream s = {0};
    int status = dz_deflate_init(&s, 6, Z_DEFLATED, 15, 8, 0, DZ_VERSION, sizeof s);
    if (status == Z_OK) {
        s.next_in = raw;
        s.avail_in = (unsigned)(row * h);
        s.next_out = at + 8;
        s.avail_out = (unsigned)packed;
        status = dz_deflate(&s, Z_FINISH);
        packed = s.total_out;
        dz_deflate_end(&s);
    }
    free(raw);
    if (status != Z_STREAM_END) { free(out); return NULL; }
    at = chunk(at, "IDAT", at + 8, (uint32_t)packed);
    at = chunk(at, "IEND", NULL, 0);
    *length = (size_t)(at - out);
    return out;
}

/* ---- destinations ---- */

struct cg_destination {
    struct cf_object base;
    struct cg_consumer *to;
    struct cg_image **images;
    double (*dpi)[2];
    int *compression; /* of each image of a TIFF file */
    size_t count, room;
    double quality, background[3]; /* of a JPEG file */
    bool tiff, jpeg, finished;
};
static void destination_destroy(void *object) {
    struct cg_destination *d = object;
    if (d->to) d_CFRelease(d->to);
    for (size_t i = 0; i < d->count; i++) cg_release(d->images[i]);
    free(d->images);
    free(d->dpi);
    free(d->compression);
}
static const struct cf_ops destination_ops = {.destroy = destination_destroy};
CF_TYPE_ID(CGImageDestination, CF_CG_IMAGE_DESTINATION);

static const struct cf_array *d_CGImageDestinationCopyTypeIdentifiers(void) {
    const void *types[] = {d___CFStringMakeConstantString("public.png"), d___CFStringMakeConstantString("public.tiff"),
                           d___CFStringMakeConstantString("public.jpeg")};
    return d_CFArrayCreate(NULL, types, 3, &d_kCFTypeArrayCallBacks);
}
DX_FN(CGImageDestinationCopyTypeIdentifiers);
static bool is_tiff(const struct cf_string *type) { return type && d_CFEqual(type, d___CFStringMakeConstantString("public.tiff")); }
static bool is_png(const struct cf_string *type) { return type && d_CFEqual(type, d___CFStringMakeConstantString("public.png")); }
static bool is_jpeg(const struct cf_string *type) { return type && d_CFEqual(type, d___CFStringMakeConstantString("public.jpeg")); }

/* Takes the consumer over. */
static struct cg_destination *destination(struct cg_consumer *to, const struct cf_string *type, size_t count) {
    bool usable = to && (is_tiff(type) ? count > 0 && count < 4096 : (is_png(type) || is_jpeg(type)) && count == 1);
    struct cg_destination *d = usable ? cf_alloc(NULL, sizeof *d, CF_CG_IMAGE_DESTINATION, &destination_ops) : NULL;
    if (!d) {
        if (to) d_CFRelease(to);
        return NULL;
    }
    d->to = to;
    d->tiff = is_tiff(type);
    d->jpeg = is_jpeg(type);
    d->quality = 0.8;
    for (int i = 0; i < 3; i++) d->background[i] = 1;
    d->images = calloc(count, sizeof *d->images);
    d->dpi = calloc(count, sizeof *d->dpi);
    d->compression = calloc(count, sizeof *d->compression);
    d->room = d->images && d->dpi && d->compression ? count : 0;
    return d;
}
static struct cg_destination *d_CGImageDestinationCreateWithDataConsumer(struct cg_consumer *to, const struct cf_string *type,
                                                                         size_t count, const void *options) {
    (void)options;
    return destination(d_CGDataConsumerRetain(to), type, count);
}
DX_FN(CGImageDestinationCreateWithDataConsumer);
static struct cg_destination *d_CGImageDestinationCreateWithData(struct cf_data *data, const struct cf_string *type, size_t count,
                                                                 const void *options) {
    (void)options;
    return destination(d_CGDataConsumerCreateWithCFData(data), type, count);
}
DX_FN(CGImageDestinationCreateWithData);
static struct cg_destination *d_CGImageDestinationCreateWithURL(const void *url, const struct cf_string *type, size_t count,
                                                                const void *options) {
    (void)options;
    if (!is_png(type) && !is_tiff(type) && !is_jpeg(type)) return NULL; /* before the file is made */
    return destination(d_CGDataConsumerCreateWithURL(url), type, count);
}
DX_FN(CGImageDestinationCreateWithURL);
extern const struct cf_string *d_kCGImageDestinationLossyCompressionQuality, *d_kCGImageDestinationBackgroundColor;
static void d_CGImageDestinationSetProperties(struct cg_destination *d, const void *properties) {
    if (!d || !properties) return;
    const void *quality = d_CFDictionaryGetValue(properties, d_kCGImageDestinationLossyCompressionQuality);
    const struct cg_color *behind = d_CFDictionaryGetValue(properties, d_kCGImageDestinationBackgroundColor);
    if (quality) d_CFNumberGetValue(quality, 13 /* double */, &d->quality);
    if (behind) {
        CGFloat c[4];
        cg_color_rgba(behind, c);
        for (int i = 0; i < 3; i++) d->background[i] = c[i];
    }
}
DX_FN(CGImageDestinationSetProperties);
extern const struct cf_string *d_kCGImagePropertyDPIWidth, *d_kCGImagePropertyDPIHeight, *d_kCGImagePropertyTIFFDictionary,
    *d_kCGImagePropertyTIFFCompression;
static void d_CGImageDestinationAddImage(struct cg_destination *d, struct cg_image *image, const void *properties) {
    if (!d || !image || d->count == d->room) return;
    const void *across = properties ? d_CFDictionaryGetValue(properties, d_kCGImagePropertyDPIWidth) : NULL,
               *down = properties ? d_CFDictionaryGetValue(properties, d_kCGImagePropertyDPIHeight) : NULL;
    if (across) d_CFNumberGetValue(across, 13 /* double */, &d->dpi[d->count][0]);
    if (down) d_CFNumberGetValue(down, 13, &d->dpi[d->count][1]);
    const void *tiff = properties ? d_CFDictionaryGetValue(properties, d_kCGImagePropertyTIFFDictionary) : NULL,
               *compression = tiff ? d_CFDictionaryGetValue(tiff, d_kCGImagePropertyTIFFCompression) : NULL;
    if (compression) d_CFNumberGetValue(compression, 3 /* int */, &d->compression[d->count]);
    d_CGImageDestinationSetProperties(d, properties);
    d->images[d->count++] = cg_retain(image);
}
DX_FN(CGImageDestinationAddImage);
struct cg_image *d_CGImageSourceCreateImageAtIndex(struct cg_image_source *, size_t, const void *);
static void d_CGImageDestinationAddImageFromSource(struct cg_destination *d, struct cg_image_source *source, size_t i,
                                                   const void *properties) {
    struct cg_image *image = d_CGImageSourceCreateImageAtIndex(source, i, NULL);
    d_CGImageDestinationAddImage(d, image, properties);
    if (image) cg_release(image);
}
DX_FN(CGImageDestinationAddImageFromSource);
static bool d_CGImageDestinationFinalize(struct cg_destination *d) {
    if (!d || d->finished || !d->count || !d->images[0]->rgba) return false;
    d->finished = true;
    size_t n = 0;
    uint8_t *bytes = d->tiff ? cg_tiff_encode(d->images, (const double(*)[2])d->dpi, d->compression, d->count, &n)
                     : d->jpeg ? cg_jpeg_encode(d->images[0]->rgba, d->images[0]->width, d->images[0]->height, d->quality,
                                                d->background, d->dpi[0], &n)
                               : png(d->images[0], &n);
    bool written = bytes && cg_consumer_put(d->to, bytes, n);
    free(bytes);
    return written;
}
DX_FN(CGImageDestinationFinalize);
