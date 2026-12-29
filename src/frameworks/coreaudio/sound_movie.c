/* An MPEG-4 file of AAC-LC: its start, and the tables that say where each
 * packet is, which go after the packets when their number is known. */
#include <stdlib.h>
#include <string.h>

#include "aac.h"
#include "sound_file.h"

bool sound_is_movie(uint32_t type) { return type == SoundM4A || type == SoundM4B || type == SoundMPEG4; }

/* What is written, or without a place to write it only how long that is. */
struct out { uint8_t *to; size_t size; };
static void add(struct out *o, const void *bytes, size_t count) {
    if (o->to) memcpy(o->to + o->size, bytes, count);
    o->size += count;
}
static void add_zeros(struct out *o, size_t count) {
    if (o->to) memset(o->to + o->size, 0, count);
    o->size += count;
}
static void add_big(struct out *o, uint64_t n, int bytes) {
    for (; bytes--; o->size++) if (o->to) o->to[o->size] = (uint8_t)(n >> 8 * bytes);
}
/* A box, which is as long as what is added until it is closed. */
static size_t open_box(struct out *o, const char *name) {
    const size_t at = o->size;
    add_zeros(o, 4);
    add(o, name, 4);
    return at;
}
static size_t open_full(struct out *o, const char *name, uint32_t version, uint32_t flags) {
    const size_t at = open_box(o, name);
    add_big(o, version << 24 | flags, 4);
    return at;
}
static void close_box(struct out *o, size_t at) {
    struct out size = {o->to, at};
    add_big(&size, o->size - at, 4);
}

/* ---- the start ------------------------------------------------------------ */

void sound_movie_header(struct sound_header *h, uint32_t type, bool page) {
    struct out o = {h->bytes, 0};
    size_t at = open_box(&o, "ftyp");
    add(&o, type == SoundM4A ? "M4A " : type == SoundM4B ? "M4B " : "mp42", 4);
    add_big(&o, 0, 4);
    add(&o, type == SoundM4B ? "M4B mp42isom" : "M4A mp42isom", 12);
    close_box(&o, at);
    if (page) {
        at = open_box(&o, "free");
        add_zeros(&o, SOUND_PAGE - 16 - o.size);
        close_box(&o, at);
    }
    close_box(&o, open_box(&o, "wide")); /* where the size goes if it needs more room */
    add(&o, "\0\0\0\0mdat", 8);          /* to the end of the file, until it is known */
    h->size = (uint32_t)o.size;
}
int32_t sound_movie_write_size(const struct sound_source *to, const struct sound_file *f) {
    uint8_t head[16];
    uint32_t done;
    struct out o = {head, 0};
    if (f->bytes + 8 <= UINT32_MAX) {
        add_big(&o, (uint64_t)f->bytes + 8, 4);
        return sound_write(to, f->start - 8, 4, head, &done);
    }
    add_big(&o, 1, 4);
    add(&o, "mdat", 4);
    add_big(&o, (uint64_t)f->bytes + 16, 8);
    return sound_write(to, f->start - 16, 16, head, &done);
}

/* ---- the tables ------------------------------------------------------------- */

enum { IN_CHUNK = 32 }; /* packets */
static void add_matrix(struct out *o) { /* which leaves pictures as they are */
    static const uint32_t same[9] = {0x10000, 0, 0, 0, 0x10000, 0, 0, 0, 0x40000000};
    for (int i = 0; i < 9; i++) add_big(o, same[i], 4);
}
/* How long each packet lasts: until the next one starts. */
static void add_times(struct out *o, const struct sound_file *f) {
    const size_t at = open_full(o, "stts", 0, 0);
    struct out size = {o->to, o->size};
    uint32_t runs = 0;
    int64_t count = 0, each = 0, packet = 0, time = 0;
    add_zeros(o, 4);
    for (int64_t i = 0; packet < f->packets; i++) {
        const bool more = i < f->broken && f->breaks[i].packet < f->packets;
        const int64_t end = more ? f->breaks[i].packet : f->packets, all = end - packet;
        const int64_t last = more ? f->breaks[i].at - time - (all - 1) * AAC_FRAMES : AAC_FRAMES;
        const struct { int64_t count, each; } two[2] = {{all - 1, AAC_FRAMES}, {1, last}};
        for (int k = 0; k < 2; k++) {
            if (!two[k].count) continue;
            if (count && two[k].each != each) {
                add_big(o, (uint64_t)count, 4);
                add_big(o, (uint64_t)each, 4);
                runs++;
                count = 0;
            }
            count += two[k].count;
            each = two[k].each;
        }
        packet = end;
        if (more) time = f->breaks[i].at;
    }
    if (count) {
        add_big(o, (uint64_t)count, 4);
        add_big(o, (uint64_t)each, 4);
        runs++;
    }
    add_big(&size, runs, 4);
    close_box(o, at);
}
static void add_samples(struct out *o, const struct sound_file *f) {
    const uint64_t packets = (uint64_t)f->packets, whole = packets / IN_CHUNK, left = packets % IN_CHUNK;
    const uint32_t rate = (uint32_t)f->format.mSampleRate;
    const bool far = f->start + f->bytes > UINT32_MAX;
    size_t table = open_box(o, "stbl"), at = open_full(o, "stsd", 0, 0);
    add_big(o, 1, 4);
    const size_t entry = open_box(o, "mp4a");
    add_zeros(o, 6);
    add_big(o, 1, 2); /* the file that has the packets: this one */
    add_zeros(o, 8);
    add_big(o, f->format.mChannelsPerFrame, 2);
    add_big(o, 16, 2);
    add_zeros(o, 4);
    add_big(o, rate <= UINT16_MAX ? rate << 16 : 0, 4); /* the cookie has those that do not fit */
    const size_t stream = open_full(o, "esds", 0, 0);
    add(o, f->cookie, f->cookie_size);
    close_box(o, stream);
    close_box(o, entry);
    close_box(o, at);

    add_times(o, f);
    at = open_full(o, "stsc", 0, 0);
    add_big(o, (whole > 0) + (left > 0), 4);
    for (int i = 0; i < 2; i++) {
        if (i ? !left : !whole) continue;
        add_big(o, i ? whole + 1 : 1, 4);
        add_big(o, i ? left : IN_CHUNK, 4);
        add_big(o, 1, 4);
    }
    close_box(o, at);
    at = open_full(o, "stsz", 0, 0);
    add_big(o, 0, 4);
    add_big(o, packets, 4);
    if (o->to) for (uint64_t i = 0; i < packets; i++) add_big(o, f->places[i].bytes, 4);
    else o->size += 4 * packets;
    close_box(o, at);
    at = open_full(o, far ? "co64" : "stco", 0, 0);
    add_big(o, whole + (left > 0), 4);
    for (uint64_t i = 0; i < packets; i += IN_CHUNK) add_big(o, (uint64_t)f->places[i].offset, far ? 8 : 4);
    close_box(o, at);
    close_box(o, table);
}
/* Times are in frames, of which 32 bits hold a day. */
static void add_movie(struct out *o, const struct sound_file *f) {
    const uint32_t rate = (uint32_t)f->format.mSampleRate;
    const int64_t first = sound_time(f, f->lead); /* what is heard, by the packets' times */
    const uint64_t all = f->packets ? (uint64_t)sound_time(f, f->packets * AAC_FRAMES - 1) + 1 : 0, lead = (uint64_t)first;
    const uint64_t frames = f->frames ? (uint64_t)(sound_time(f, f->lead + f->frames - 1) + 1 - first) : 0;
    const uint64_t delay = frames ? (uint64_t)f->delay : 0, lasts = delay + frames;
    const bool long_one = all > UINT32_MAX || lasts > UINT32_MAX;
    const int width = long_one ? 8 : 4;
    const size_t movie = open_box(o, "moov");
    size_t at = open_full(o, "mvhd", long_one, 0);
    add_zeros(o, 2 * (size_t)width);
    add_big(o, rate, 4);
    add_big(o, lasts, width);
    add_big(o, 0x10000, 4); /* the speed, and how loud */
    add_big(o, 0x100, 2);
    add_zeros(o, 10);
    add_matrix(o);
    add_zeros(o, 24);
    add_big(o, 2, 4); /* the next track's number */
    close_box(o, at);

    const size_t track = open_box(o, "trak");
    at = open_full(o, "tkhd", long_one, 7 /* it is played */);
    add_zeros(o, 2 * (size_t)width);
    add_big(o, 1, 4);
    add_zeros(o, 4);
    add_big(o, lasts, width);
    add_zeros(o, 12);
    add_big(o, 0x100, 2);
    add_zeros(o, 2);
    add_matrix(o);
    add_zeros(o, 8);
    close_box(o, at);
    if (delay || (frames && frames < all)) { /* what is heard of it, and when */
        const size_t edits = open_box(o, "edts");
        at = open_full(o, "elst", long_one, 0);
        add_big(o, delay ? 2 : 1, 4);
        if (delay) {
            add_big(o, delay, width);
            add_big(o, UINT64_MAX, width); /* nothing */
            add_big(o, 0x10000, 4);
        }
        add_big(o, frames, width);
        add_big(o, lead, width);
        add_big(o, 0x10000, 4);
        close_box(o, at);
        close_box(o, edits);
    }

    const size_t media = open_box(o, "mdia");
    at = open_full(o, "mdhd", long_one, 0);
    add_zeros(o, 2 * (size_t)width);
    add_big(o, rate, 4);
    add_big(o, all, width);
    add_big(o, 0x55c4, 2); /* in no language */
    add_zeros(o, 2);
    close_box(o, at);
    at = open_full(o, "hdlr", 0, 0);
    add_zeros(o, 4);
    add(o, "soun", 4);
    add_zeros(o, 13);
    close_box(o, at);
    const size_t inside = open_box(o, "minf");
    at = open_full(o, "smhd", 0, 0);
    add_zeros(o, 4);
    close_box(o, at);
    const size_t data = open_box(o, "dinf");
    at = open_full(o, "dref", 0, 0);
    add_big(o, 1, 4);
    close_box(o, open_full(o, "url ", 0, 1 /* in this file */));
    close_box(o, at);
    close_box(o, data);
    add_samples(o, f);
    close_box(o, inside);
    close_box(o, media);
    close_box(o, track);
    close_box(o, movie);
}
uint8_t *sound_movie_tables(const struct sound_file *f, uint32_t *size) {
    struct out o = {NULL, 0};
    add_movie(&o, f);
    if (o.size > INT32_MAX || !(o.to = malloc(o.size))) return NULL;
    *size = (uint32_t)o.size;
    o.size = 0;
    add_movie(&o, f);
    return o.to;
}
