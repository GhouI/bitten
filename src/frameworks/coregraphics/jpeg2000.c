/* JPEG 2000 files (.jp2) and bare codestreams, by the host's OpenJPEG 2,
 * loaded at run time; without it they decode to nothing. An image decodes
 * to premultiplied RGBA, rows top to bottom. */
#include <dlfcn.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

#include "cg.h"

/* OpenJPEG 2's ABI. */
struct opj_comp {
    uint32_t dx, dy, w, h, x0, y0, prec, bpp, is_signed, resno_decoded, factor;
    int32_t *data;
    uint16_t alpha; /* 1: straight, 2: premultiplied */
};
struct opj_image {
    uint32_t x0, y0, x1, y1, numcomps;
    int color_space;
    struct opj_comp *comps;
    uint8_t *icc;
    uint32_t icc_length;
};
enum { CODEC_J2K = 0, CODEC_JP2 = 2, SPACE_YCC = 3 };

static struct {
    void *(*create_decompress)(int format);
    void (*set_default_decoder_parameters)(void *parameters);
    int (*setup_decoder)(void *codec, void *parameters);
    void *(*stream_create)(size_t buffer, int input);
    void (*stream_set_read_function)(void *stream, size_t (*read)(void *to, size_t n, void *user));
    void (*stream_set_skip_function)(void *stream, int64_t (*skip)(int64_t n, void *user));
    void (*stream_set_seek_function)(void *stream, int (*seek)(int64_t at, void *user));
    void (*stream_set_user_data)(void *stream, void *user, void (*done)(void *user));
    void (*stream_set_user_data_length)(void *stream, uint64_t n);
    int (*read_header)(void *stream, void *codec, struct opj_image **image);
    int (*decode)(void *codec, void *stream, struct opj_image *image);
    void (*stream_destroy)(void *stream);
    void (*destroy_codec)(void *codec);
    void (*image_destroy)(struct opj_image *image);
} opj;
static bool opj_loaded;

static void load_opj(void) {
    void *lib = dlopen("libopenjp2.so.7", RTLD_LAZY | RTLD_LOCAL);
    if (!lib) lib = dlopen("libopenjp2.so", RTLD_LAZY | RTLD_LOCAL);
    opj_loaded = lib != NULL;
#define LOAD(name) opj_loaded = opj_loaded && (*(void **)&opj.name = dlsym(lib, "opj_" #name))
    LOAD(create_decompress);
    LOAD(set_default_decoder_parameters);
    LOAD(setup_decoder);
    LOAD(stream_create);
    LOAD(stream_set_read_function);
    LOAD(stream_set_skip_function);
    LOAD(stream_set_seek_function);
    LOAD(stream_set_user_data);
    LOAD(stream_set_user_data_length);
    LOAD(read_header);
    LOAD(decode);
    LOAD(stream_destroy);
    LOAD(destroy_codec);
    LOAD(image_destroy);
#undef LOAD
}

struct input {
    const uint8_t *data;
    size_t n, at;
};
static size_t input_read(void *to, size_t n, void *user) {
    struct input *in = user;
    if (in->at >= in->n) return (size_t)-1;
    if (n > in->n - in->at) n = in->n - in->at;
    memcpy(to, in->data + in->at, n);
    in->at += n;
    return n;
}
static int input_seek(int64_t at, void *user) {
    struct input *in = user;
    if (at < 0 || (uint64_t)at > in->n) return 0;
    in->at = (size_t)at;
    return 1;
}
static int64_t input_skip(int64_t n, void *user) {
    struct input *in = user;
    if (n < 0 || (uint64_t)n > in->n - in->at) return -1;
    in->at += (size_t)n;
    return n;
}

/* A sample as 0 to 255; a component may have fewer samples than the image. */
static int sample(const struct opj_comp *c, size_t x, size_t y) {
    x /= c->dx;
    y /= c->dy;
    if (x >= c->w) x = c->w - 1;
    if (y >= c->h) y = c->h - 1;
    int64_t v = c->data[y * c->w + x], most = ((int64_t)1 << c->prec) - 1;
    if (c->is_signed) v += (int64_t)1 << (c->prec - 1);
    v = v < 0 ? 0 : v > most ? most : v;
    return (int)((v * 255 + most / 2) / most);
}
static uint8_t clamped(double v) { return (uint8_t)(v < 0 ? 0 : v > 255 ? 255 : v + 0.5); }

static uint8_t *pixels(const struct opj_image *img, size_t *w, size_t *h) {
    if (!img->numcomps || !img->comps || img->x1 <= img->x0 || img->y1 <= img->y0) return NULL;
    const size_t width = img->x1 - img->x0, height = img->y1 - img->y0;
    const uint32_t n = img->numcomps, colours = n >= 3 ? 3 : 1;
    if (width > 32768 || height > 32768) return NULL;
    for (uint32_t i = 0; i < n; i++) {
        const struct opj_comp *c = &img->comps[i];
        if (!c->data || !c->w || !c->h || !c->dx || !c->dy || c->prec < 1 || c->prec > 31) return NULL;
    }
    const struct opj_comp *alpha = n > colours ? &img->comps[colours] : NULL;
    uint8_t *out = malloc(width * height * 4);
    if (!out) return NULL;
    for (size_t y = 0; y < height; y++)
        for (size_t x = 0; x < width; x++) {
            uint8_t *p = out + (y * width + x) * 4;
            for (uint32_t i = 0; i < 3; i++) p[i] = (uint8_t)sample(&img->comps[colours == 3 ? i : 0], x, y);
            if (img->color_space == SPACE_YCC && colours == 3) {
                const double l = p[0], cb = p[1] - 128.0, cr = p[2] - 128.0;
                p[0] = clamped(l + 1.402 * cr);
                p[1] = clamped(l - 0.344136 * cb - 0.714136 * cr);
                p[2] = clamped(l + 1.772 * cb);
            }
            p[3] = alpha ? (uint8_t)sample(alpha, x, y) : 255;
            for (int i = 0; i < 3; i++) {
                if (alpha && alpha->alpha != 2) p[i] = (uint8_t)((p[i] * p[3] + 127) / 255);
                else if (p[i] > p[3]) p[i] = p[3];
            }
        }
    *w = width;
    *h = height;
    return out;
}

bool cg_is_jpeg2000(const uint8_t *data, size_t n) {
    return n >= 12 && (!memcmp(data, "\0\0\0\x0cjP  \r\n\x87\n", 12) || !memcmp(data, "\xff\x4f\xff\x51", 4));
}

uint8_t *cg_jpeg2000_decode(const uint8_t *data, size_t n, size_t *w, size_t *h) {
    static pthread_once_t once = PTHREAD_ONCE_INIT;
    if (!cg_is_jpeg2000(data, n)) return NULL;
    pthread_once(&once, load_opj);
    if (!opj_loaded) return NULL;
    struct input in = {data, n, 0};
    _Alignas(16) uint8_t parameters[16384] = {0}; /* opj_dparameters_t: two paths of 4096 and some numbers */
    struct opj_image *img = NULL;
    uint8_t *out = NULL;
    void *codec = opj.create_decompress(data[0] ? CODEC_J2K : CODEC_JP2), *stream = opj.stream_create(1 << 16, 1);
    if (codec && stream) {
        opj.stream_set_read_function(stream, input_read);
        opj.stream_set_skip_function(stream, input_skip);
        opj.stream_set_seek_function(stream, input_seek);
        opj.stream_set_user_data(stream, &in, NULL);
        opj.stream_set_user_data_length(stream, n);
        opj.set_default_decoder_parameters(parameters);
        if (opj.setup_decoder(codec, parameters) && opj.read_header(stream, codec, &img) && opj.decode(codec, stream, img))
            out = pixels(img, w, h);
    }
    if (img) opj.image_destroy(img);
    if (stream) opj.stream_destroy(stream);
    if (codec) opj.destroy_codec(codec);
    return out;
}
