/* Finds the sound in WAVE, AIFF and CAF files, in MPEG-4 (.m4a, .mp4) and
 * QuickTime files, and in streams of ADTS (.aac) and Layer III (.mp3). What would come out wrong is
 * not opened at all: HE-AAC that says it is, other codecs, encrypted sound,
 * files in fragments, packets that overlap, and edits other than one stretch of
 * the track, which may start late. */
#define _GNU_SOURCE
#include "sound_file.h"

#include <math.h>
#include <stdlib.h>
#include <string.h>

#include "aac.h"
#include "mp3.h"

enum { MemFull = -108 };

int32_t sound_read(const struct sound_source *in, int64_t at, uint32_t bytes, void *to, uint32_t *got) {
    *got = 0;
    while (*got < bytes) {
        uint32_t n = 0;
        int32_t status = in->read(in->context, at + *got, bytes - *got, (uint8_t *)to + *got, &n);
        if (status && !n) return status;
        if (!n) break;
        *got += n < bytes - *got ? n : bytes - *got;
    }
    return 0;
}
static bool read_all(const struct sound_source *in, int64_t at, uint32_t bytes, void *to) {
    uint32_t got;
    return at >= 0 && at <= in->size && bytes <= in->size - at && !sound_read(in, at, bytes, to, &got) && got == bytes;
}

/* ---- WAVE files ------------------------------------------------------------------ */

static uint32_t little(const uint8_t *p, int bytes) {
    uint32_t n = 0;
    while (bytes--) n = n << 8 | p[bytes];
    return n;
}
static int32_t read_wave(const struct sound_source *in, struct sound_file *f) {
    enum { INTEGER = 1, FLOAT = 3, EXTENSIBLE = 0xfffe, FORMAT = 40 };
    uint8_t head[12];
    int64_t at = 12;
    bool described = false;
    if (!read_all(in, 0, sizeof head, head) || memcmp(head, "RIFF", 4) || memcmp(head + 8, "WAVE", 4)) return SoundTypeUnknown;
    while (read_all(in, at, 8, head)) {
        int64_t n = little(head + 4, 4), room = in->size - at - 8;
        if (!memcmp(head, "data", 4)) {
            if (!described) return SoundDamaged;
            f->start = at + 8;
            f->packets = f->frames = (n < room ? n : room) / f->format.mBytesPerFrame; /* one that was never finished says more than there is */
            f->bytes = f->packets * f->format.mBytesPerFrame;
            f->largest = f->format.mBytesPerFrame;
            f->type = SoundWAVE;
            f->tracks = 1;
            f->size_at = at + 4;
            f->last = n + (n & 1) >= room;
            return 0;
        }
        if (n > room) return SoundDamaged;
        if (!memcmp(head, "fact", 4) && n >= 4) f->count_at = at + 8;
        if (!memcmp(head, "fmt ", 4) && n >= 16) {
            uint8_t is[FORMAT] = {0};
            if (!read_all(in, at + 8, n < FORMAT ? (uint32_t)n : FORMAT, is)) return SoundDamaged;
            uint32_t kind = little(is, 2), channels = little(is + 2, 2), rate = little(is + 4, 4), frame = little(is + 12, 2), bits = little(is + 14, 2);
            if (kind == EXTENSIBLE && n >= 26) {
                uint32_t where = little(is + 20, 4);
                kind = little(is + 24, 2);
                if ((uint32_t)__builtin_popcount(where) == channels) {
                    f->layout[0] = 1 << 16; /* as a bitmap, which has the same bits */
                    f->layout[1] = where;
                }
            }
            if ((kind != INTEGER && kind != FLOAT) || !bits || bits % 8 || (kind == FLOAT ? bits != 32 && bits != 64 : bits > 32)) return SoundFormatUnknown;
            if (!rate || !channels || frame != channels * bits / 8) return SoundDamaged;
            uint32_t flags = kAudioFormatFlagIsPacked | (kind == FLOAT ? kAudioFormatFlagIsFloat : bits > 8 ? kAudioFormatFlagIsSignedInt : 0);
            f->format = (AudioStreamBasicDescription){rate, kAudioFormatLinearPCM, flags, frame, 1, frame, channels, bits, 0};
            described = true;
        }
        at += 8 + n + (n & 1);
    }
    return SoundDamaged;
}

/* ---- AIFF and CAF files ------------------------------------------------------- */

static uint64_t big(const uint8_t *p, int bytes) {
    uint64_t n = 0;
    while (bytes--) n = n << 8 | *p++;
    return n;
}
/* What the chunks of either say, which may come in any order. */
struct found {
    bool described;
    double rate;
    uint32_t channels, bits, sample, flags; /* `sample` is the bytes one is stored in, its bits at the top */
    int64_t start, bytes;                   /* of the samples; a start of 0 is none */
    int64_t layout, layout_bytes;
};
/* An AudioChannelLayout as these files have it, by a tag or a bitmap; one that
 * describes each channel becomes the one that says the same. */
static void read_layout(const struct sound_source *in, const struct found *is, struct sound_file *f) {
    enum { UseDescriptions = 0, UseBitmap = 1 << 16, MOST = 18, Head = 12, Each = 20 };
    uint8_t layout[Head + MOST * Each];
    uint32_t labels[MOST];
    if (is->layout_bytes < Head || !read_all(in, is->layout, Head, layout)) return;
    const uint32_t tag = (uint32_t)big(layout, 4), bitmap = (uint32_t)big(layout + 4, 4), count = (uint32_t)big(layout + 8, 4);
    if (tag == UseDescriptions) {
        if (count != is->channels || count > MOST || is->layout_bytes < Head + count * Each || !read_all(in, is->layout, Head + count * Each, layout)) return;
        for (uint32_t i = 0; i < count; i++) labels[i] = (uint32_t)big(layout + Head + i * Each, 4);
        ca_name_layout(labels, (int)count, f->layout);
    } else if ((tag == UseBitmap ? (uint32_t)__builtin_popcount(bitmap) : tag & 0xffff) == is->channels) {
        f->layout[0] = tag;
        f->layout[1] = tag == UseBitmap ? bitmap : 0;
    }
}
static int32_t take_pcm(const struct sound_source *in, const struct found *is, int64_t most, struct sound_file *f) {
    const bool real = is->flags & kAudioFormatFlagIsFloat;
    if (!is->described || (!is->start && most)) return SoundDamaged;
    if (!(is->rate >= 1 && is->rate <= INT32_MAX) || !is->channels) return SoundDamaged;
    if (is->channels > UINT16_MAX || (real ? (is->bits != 32 && is->bits != 64) || is->sample != is->bits / 8
                                           : is->bits < 8 || is->bits > 8 * is->sample || is->sample > 4)) return SoundFormatUnknown;
    const uint32_t frame = is->channels * is->sample, whole = is->bits == 8 * is->sample ? kAudioFormatFlagIsPacked : kAudioFormatFlagIsAlignedHigh;
    f->format = (AudioStreamBasicDescription){is->rate, kAudioFormatLinearPCM, is->flags | whole, frame, 1, frame, is->channels, is->bits, 0};
    f->start = is->start;
    f->packets = f->frames = is->bytes / frame < most ? is->bytes / frame : most;
    f->bytes = f->packets * frame;
    f->largest = frame;
    f->tracks = 1;
    read_layout(in, is, f);
    return 0;
}
/* A number of 80 bits: a sign, 15 bits of exponent, and all 64 of the fraction. */
static double extended(const uint8_t *p) {
    const uint32_t head = (uint32_t)big(p, 2);
    const double size = ldexp((double)big(p + 2, 8), (int)(head & 0x7fff) - 16383 - 63);
    return head >> 15 ? -size : size;
}
static int32_t read_aiff(const struct sound_source *in, struct sound_file *f) {
    enum { FLOAT = kAudioFormatFlagIsFloat, SIGNED = kAudioFormatFlagIsSignedInt, BIG = kAudioFormatFlagIsBigEndian };
    static const struct { char name[5]; uint8_t bits; uint32_t flags; } kinds[] = { /* 0 bits are as many as the file says */
        {"NONE", 0, SIGNED | BIG}, {"twos", 0, SIGNED | BIG}, {"sowt", 0, SIGNED}, {"raw ", 0, 0},
        {"in24", 24, SIGNED | BIG}, {"in32", 32, SIGNED | BIG}, {"42ni", 24, SIGNED}, {"23ni", 32, SIGNED},
        {"fl32", 32, FLOAT | BIG}, {"FL32", 32, FLOAT | BIG}, {"fl64", 64, FLOAT | BIG}, {"FL64", 64, FLOAT | BIG},
    };
    struct found is = {0};
    uint8_t head[12], common[22];
    int64_t frames = 0;
    if (!read_all(in, 0, sizeof head, head) || memcmp(head, "FORM", 4) || memcmp(head + 8, "AIF", 3) || (head[11] != 'F' && head[11] != 'C')) return SoundTypeUnknown;
    const bool named = head[11] == 'C';
    f->type = named ? SoundAIFC : SoundAIFF;
    for (int64_t at = 12; read_all(in, at, 8, head);) {
        const int64_t n = (int64_t)big(head + 4, 4), room = in->size - at - 8;
        if (!memcmp(head, "SSND", 4)) {
            if (n < 8 || !read_all(in, at + 8, 8, head)) return SoundDamaged;
            const int64_t skip = (int64_t)big(head, 4);
            f->size_at = at + 4;
            f->last = n + (n & 1) >= room;
            is.start = at + 16 + skip;
            is.bytes = (n < room ? n : room) - 8 - skip; /* one that was cut off has what is there */
            if (is.bytes < 0) return SoundDamaged;
        }
        if (n > room) break;
        if (!memcmp(head, "COMM", 4)) {
            const uint32_t size = named ? 22 : 18;
            size_t kind = 0;
            if (n < size || !read_all(in, at + 8, size, common)) return SoundDamaged;
            while (named && kind < sizeof kinds / sizeof *kinds && memcmp(common + 18, kinds[kind].name, 4)) kind++;
            if (kind == sizeof kinds / sizeof *kinds) return SoundFormatUnknown;
            is.described = true;
            is.channels = (uint32_t)big(common, 2);
            f->count_at = at + 10;
            frames = (int64_t)big(common + 2, 4);
            is.bits = kinds[kind].bits ? kinds[kind].bits : (uint32_t)big(common + 6, 2);
            is.sample = (is.bits + 7) / 8;
            is.flags = kinds[kind].flags;
            is.rate = extended(common + 8);
            if (!is.flags && is.bits != 8) return SoundFormatUnknown;
        } else if (!memcmp(head, "CHAN", 4)) {
            is.layout = at + 8;
            is.layout_bytes = n;
        }
        at += 8 + n + (n & 1);
    }
    return take_pcm(in, &is, frames, f);
}
static int32_t read_caf(const struct sound_source *in, struct sound_file *f) {
    enum { FLOAT = 1, LITTLE = 2 }; /* its own flags */
    struct found is = {0};
    uint8_t head[12], format[32];
    if (!read_all(in, 0, 8, head) || memcmp(head, "caff\0\1", 6)) return SoundTypeUnknown;
    f->type = SoundCAF;
    for (int64_t at = 8; read_all(in, at, sizeof head, head);) {
        const int64_t room = in->size - at - 12;
        const bool samples = !memcmp(head, "data", 4);
        int64_t n = (int64_t)big(head + 4, 8);
        if (samples && (n == -1 || n > room)) n = room; /* one that was never finished, or was cut off */
        if (n < 0) return SoundDamaged;
        if (n > room) break;
        if (samples) { /* after the count of its edits */
            if (n < 4) return SoundDamaged;
            f->size_at = at + 4;
            f->last = n == room;
            is.start = at + 16;
            is.bytes = n - 4;
        } else if (!memcmp(head, "desc", 4)) {
            if (n < (int64_t)sizeof format || !read_all(in, at + 12, sizeof format, format)) return SoundDamaged;
            const uint64_t rate = big(format, 8);
            const uint32_t flags = (uint32_t)big(format + 12, 4), packet = (uint32_t)big(format + 16, 4);
            if (big(format + 8, 4) != kAudioFormatLinearPCM) return SoundFormatUnknown;
            memcpy(&is.rate, &rate, sizeof rate);
            is.channels = (uint32_t)big(format + 24, 4);
            is.bits = (uint32_t)big(format + 28, 4);
            if (big(format + 20, 4) != 1 || !is.channels || !packet || packet % is.channels) return SoundDamaged;
            is.described = true;
            is.sample = packet / is.channels;
            is.flags = (flags & FLOAT ? kAudioFormatFlagIsFloat : kAudioFormatFlagIsSignedInt) | (flags & LITTLE ? 0 : kAudioFormatFlagIsBigEndian);
        } else if (!memcmp(head, "chan", 4)) {
            is.layout = at + 12;
            is.layout_bytes = n;
        }
        at += 12 + n;
    }
    return is.start ? take_pcm(in, &is, INT64_MAX, f) : SoundDamaged;
}

/* ---- when packets are ----------------------------------------------------------- */

/* How many of the breaks come at a packet or before it, or at a time. */
static int64_t breaks_until(const struct sound_file *f, bool timed, int64_t is) {
    int64_t low = 0, high = f->broken;
    while (low < high) {
        const int64_t middle = low + (high - low) / 2;
        if ((timed ? f->breaks[middle].at : f->breaks[middle].packet) <= is) low = middle + 1;
        else high = middle;
    }
    return low;
}
int64_t sound_time(const struct sound_file *f, int64_t frame) {
    const int64_t n = breaks_until(f, false, frame / AAC_FRAMES);
    return n ? f->breaks[n - 1].at + frame - f->breaks[n - 1].packet * AAC_FRAMES : frame;
}
int64_t sound_frame(const struct sound_file *f, int64_t time) {
    const int64_t n = breaks_until(f, true, time), frame = n ? f->breaks[n - 1].packet * AAC_FRAMES + time - f->breaks[n - 1].at : time;
    return n < f->broken && frame > f->breaks[n].packet * AAC_FRAMES ? f->breaks[n].packet * AAC_FRAMES : frame;
}
bool sound_break_at(struct sound_file *f, int64_t packet, int64_t at) {
    if (!(f->broken & (f->broken - 1))) { /* the room doubles */
        struct sound_break *more = realloc(f->breaks, (size_t)(f->broken ? 2 * f->broken : 1) * sizeof *more);
        if (!more) return false;
        f->breaks = more;
    }
    f->breaks[f->broken++] = (struct sound_break){packet, at};
    return true;
}

/* ---- MPEG-4 files ------------------------------------------------------------- */

struct span { const uint8_t *at; size_t bytes; };
/* Takes the next box out of a span; false at its end, or if the box is damaged. */
static bool next_box(struct span *in, uint32_t *type, struct span *body) {
    if (in->bytes < 8) return false;
    uint64_t size = big(in->at, 4), head = 8;
    *type = (uint32_t)big(in->at + 4, 4);
    if (size == 1) {
        if (in->bytes < 16) return false;
        size = big(in->at + 8, 8);
        head = 16;
    } else if (!size) size = in->bytes;
    if (size < head || size > in->bytes) return false;
    *body = (struct span){in->at + head, size - head};
    in->at += size;
    in->bytes -= size;
    return true;
}
#define BOX(in, name) box(in, FOURCC((name)[0], (name)[1], (name)[2], (name)[3]))
static struct span box(struct span in, uint32_t wanted) {
    uint32_t type;
    struct span body;
    while (next_box(&in, &type, &body)) if (type == wanted) return body;
    return (struct span){0};
}
/* A table's entries after its version, flags and count, if they are all there. */
static struct span entries(struct span table, size_t each, uint64_t *count) {
    *count = 0;
    if (table.bytes < 8 || big(table.at + 4, 4) > (table.bytes - 8) / each) return (struct span){0};
    *count = big(table.at + 4, 4);
    return (struct span){table.at + 8, *count * each};
}
/* The elementary stream descriptor of a track's only kind of sample. */
static struct span descriptor(struct span stbl) {
    struct span kinds = BOX(stbl, "stsd"), entry;
    uint32_t type;
    if (kinds.bytes < 8 || big(kinds.at + 4, 4) != 1) return (struct span){0};
    kinds = (struct span){kinds.at + 8, kinds.bytes - 8};
    if (!next_box(&kinds, &type, &entry) || type != FOURCC('m', 'p', '4', 'a') || entry.bytes < 28) return (struct span){0};
    static const uint8_t heads[3] = {28, 44, 64}; /* by QuickTime's version of the entry */
    uint64_t version = big(entry.at + 8, 2);
    if (version > 2 || entry.bytes < heads[version]) return (struct span){0};
    struct span parts = {entry.at + heads[version], entry.bytes - heads[version]}, found = BOX(parts, "esds");
    if (!found.at) found = BOX(BOX(parts, "wave"), "esds");
    return found.bytes > 4 ? (struct span){found.at + 4, found.bytes - 4} : (struct span){0};
}
/* Where each packet is. */
static int32_t find_places(struct span stbl, uint64_t size, struct sound_file *f) {
    uint64_t runs, chunks;
    struct span wide = BOX(stbl, "co64"), sizes = BOX(stbl, "stsz");
    int width = wide.at ? 8 : 4;
    struct span run = entries(BOX(stbl, "stsc"), 12, &runs), chunk = entries(wide.at ? wide : BOX(stbl, "stco"), (size_t)width, &chunks);
    if (sizes.bytes < 12) return SoundDamaged;
    uint64_t same = big(sizes.at + 4, 4), all = big(sizes.at + 8, 4), n = 0, at = 0;
    if (!all && !same) return (f->places = malloc(sizeof *f->places)) ? 0 : MemFull; /* a file that nothing was written to */
    if (!runs || !chunks || !all || all > (same ? size / same : (sizes.bytes - 12) / 4)) return SoundDamaged;
    if (!(f->places = malloc(all * sizeof *f->places))) return MemFull;
    for (uint64_t c = 0; c < chunks && n < all; c++) {
        while (at + 1 < runs && big(run.at + 12 * (at + 1), 4) <= c + 1) at++;
        uint64_t offset = big(chunk.at + c * (uint64_t)width, width);
        for (uint64_t left = big(run.at + 12 * at + 4, 4); left && n < all; left--) {
            uint32_t bytes = (uint32_t)(same ? same : big(sizes.at + 12 + 4 * n, 4));
            if (offset > size || bytes > size - offset) return SoundDamaged;
            f->places[n++] = (struct sound_place){(int64_t)offset, bytes};
            offset += bytes;
        }
    }
    f->packets = (int64_t)n;
    return n == all ? 0 : SoundDamaged;
}
/* A header's time scale. */
static uint32_t scale_of(struct span header) {
    size_t at = header.bytes && *header.at ? 20 : 12;
    return header.bytes >= at + 4 ? (uint32_t)big(header.at + at, 4) : 0;
}
/* iTunes' own note of the frames before the sound and in it, in hexadecimal,
 * which files without an edit have instead. */
static bool gapless(struct span movie, int64_t *lead, int64_t *frames) {
    struct span meta = BOX(BOX(movie, "udta"), "meta"), items, item;
    if (meta.bytes < 4) return false;
    items = BOX(((struct span){meta.at + 4, meta.bytes - 4}), "ilst");
    for (uint32_t type; next_box(&items, &type, &item);) {
        struct span name = BOX(item, "name"), data = BOX(item, "data");
        if (type != FOURCC('-', '-', '-', '-') || name.bytes != 12 || memcmp(name.at + 4, "iTunSMPB", 8) || data.bytes < 8) continue;
        char text[128] = "", *at = text, *end;
        memcpy(text, data.at + 8, data.bytes - 8 < sizeof text ? data.bytes - 8 : sizeof text - 1);
        int64_t numbers[4]; /* a zero, the frames before, those after, those between */
        for (int i = 0; i < 4; i++, at = end) {
            numbers[i] = strtoll(at, &end, 16);
            if (end == at) return false;
        }
        *lead = numbers[1];
        *frames = numbers[3];
        return *lead >= 0 && *frames > 0;
    }
    return false;
}
#define MOST_LATE ((double)(1ll << 48)) /* frames */
/* When each packet is, and how many frames there are of them all: the last may
 * be cut short. A clock that does not have the rate's frames rounds them, which
 * is no reason to move a packet. Clocks that drift make packets a little
 * shorter, but those that overlap more than that are refused. */
static int32_t find_times(struct span stbl, uint32_t media, struct sound_file *f, int64_t *all) {
    enum { MISSING = 2 }; /* packets that may have no time, or too little of it */
    const double rate = f->format.mSampleRate;
    const int64_t rounding = fmod(media, rate) ? (int64_t)ceil(fmax(rate / media, 1)) : 0;
    uint64_t runs, ticks = 0, over = 0;
    int64_t packet = 0, next = 0, overlap = 0;
    struct span run = entries(BOX(stbl, "stts"), 8, &runs);
    for (uint64_t i = 0; i < runs; i++) {
        uint64_t count = big(run.at + 8 * i, 4), each = big(run.at + 8 * i + 4, 4);
        for (; count && packet < f->packets; count--, packet++, ticks += each) {
            const double at = (double)ticks * rate / media;
            if (at > MOST_LATE) return SoundFormatUnknown;
            const int64_t is = llround(at), last = next - AAC_FRAMES;
            int64_t place = next < is - rounding ? is - rounding : next > is + rounding ? is + rounding : next;
            if (place < last) place = last;
            overlap += next - place - AAC_FRAMES / 100;
            if (overlap < 0) overlap = 0;
            if (overlap > MISSING * AAC_FRAMES) return SoundFormatUnknown;
            if (place != next && !sound_break_at(f, packet, place)) return MemFull;
            next = place + AAC_FRAMES;
        }
        over += count;
    }
    if (!runs || packet < f->packets - MISSING || over > 1) return SoundFormatUnknown;
    const int64_t end = llround((double)ticks * rate / media);
    *all = packet * AAC_FRAMES;
    if (end < next - rounding) *all -= next - end < AAC_FRAMES ? next - end : AAC_FRAMES;
    return *all > 0 ? 0 : SoundFormatUnknown;
}
/* The frames of a track that are heard: from f->lead on, f->frames of them,
 * after f->delay of silence. There are `all` that can be. */
static bool heard(struct span movie, struct span track, uint32_t media, int64_t all, struct sound_file *f) {
    uint64_t edits;
    struct span list = BOX(BOX(track, "edts"), "elst");
    uint32_t clock = scale_of(BOX(movie, "mvhd"));
    const double rate = f->format.mSampleRate;
    f->lead = 0;
    f->frames = all;
    if (!list.at || (list.bytes >= 8 && !big(list.at + 4, 4))) {
        int64_t before, sound;
        if (gapless(movie, &before, &sound) && before < all && sound <= all - before) {
            f->lead = before;
            f->frames = sound;
        }
        return f->frames > 0;
    }
    int width = list.bytes && *list.at ? 8 : 4;
    struct span edit = entries(list, (size_t)(2 * width + 4), &edits);
    if (edits == 2 && clock && big(edit.at + width, width) == UINT64_MAX >> (64 - 8 * width)) { /* of nothing, until the sound starts */
        const double late = (double)big(edit.at, width) * rate / clock;
        if (late > MOST_LATE) return false;
        f->delay = llrint(late);
        edit.at += 2 * width + 4;
        edits = 1;
    }
    if (edits != 1 || !clock || big(edit.at + 2 * width, 4) != 0x10000) return false;
    uint64_t length = big(edit.at, width), start = big(edit.at + width, width);
    if (start >> (8 * width - 1)) return false; /* silence, not a place in the track */
    const double from = (double)start * rate / media;
    if (from > MOST_LATE || (f->lead = sound_frame(f, llrint(from))) >= all) return false;
    f->frames = all - f->lead;
    const int64_t first = sound_time(f, f->lead), wait = first > llrint(from) ? first - llrint(from) : 0; /* it starts between two packets */
    f->delay += wait;
    /* The movie's clock may be too coarse to say where the last frame is. */
    double tells = (double)length * rate / clock - (double)wait, slack = clock < rate ? rate / clock : 0;
    if (length && tells < (double)(sound_time(f, all - 1) + 1 - first) - slack) {
        const int64_t end = sound_frame(f, first + llrint(tells));
        f->frames = (end < all ? end : all) - f->lead;
    }
    return f->frames > 0;
}
/* What the stream says of itself; false if there is more to it than AAC-LC. */
static bool describe(struct sound_file *f, const uint8_t *cookie, size_t bytes) {
    struct aac_stream stream;
    if (bytes > UINT16_MAX || !aac_read_cookie(cookie, bytes, &stream) || stream.full_rate || !(f->cookie = malloc(bytes))) return false;
    memcpy(f->cookie, cookie, f->cookie_size = (uint32_t)bytes);
    f->format = (AudioStreamBasicDescription){stream.rate, FOURCC('a', 'a', 'c', ' '), 0, 0, AAC_FRAMES, 0, stream.channels, 0, 0};
    f->layout[0] = ca_aac_layout(stream.channels);
    return true;
}
static int32_t read_tracks(struct span movie, int64_t size, struct sound_file *f) {
    struct span rest = movie, track, stbl = {0}, sound = {0};
    uint32_t type, media = 0;
    while (next_box(&rest, &type, &track)) {
        struct span inside = type == FOURCC('t', 'r', 'a', 'k') ? BOX(track, "mdia") : (struct span){0}, handler = BOX(inside, "hdlr");
        uint32_t kind = handler.bytes >= 12 ? (uint32_t)big(handler.at + 8, 4) : 0;
        if (kind == FOURCC('v', 'i', 'd', 'e')) f->pictures = true;
        if (kind != FOURCC('s', 'o', 'u', 'n') || f->tracks++) continue;
        sound = track;
        media = scale_of(BOX(inside, "mdhd"));
        stbl = BOX(BOX(inside, "minf"), "stbl");
    }
    if (!sound.at || !media) return SoundDamaged;
    struct span cookie = descriptor(stbl);
    if (BOX(movie, "mvex").at || !cookie.at || !describe(f, cookie.at, cookie.bytes)) return SoundFormatUnknown;
    int64_t all;
    int32_t status = find_places(stbl, (uint64_t)size, f);
    if (status || !f->packets) return status;
    if ((status = find_times(stbl, media, f, &all))) return status;
    return heard(movie, sound, media, all, f) ? 0 : SoundFormatUnknown;
}
/* The boxes of the file itself, of which only the one named moov is read. */
static int32_t read_movie(const struct sound_source *in, struct sound_file *f) {
    uint8_t head[16];
    f->type = SoundMPEG4;
    for (int64_t at = 0; read_all(in, at, 8, head);) {
        uint32_t type = (uint32_t)big(head + 4, 4);
        uint64_t size = big(head, 4), room = (uint64_t)(in->size - at), start = 8;
        if (size == 1) {
            if (!read_all(in, at, start = 16, head)) break;
            size = big(head + 8, 8);
        } else if (!size) size = room;
        if (type == FOURCC('f', 't', 'y', 'p') && !at && read_all(in, 8, 4, head)) {
            uint32_t brand = (uint32_t)big(head, 4);
            f->type = brand == FOURCC('M', '4', 'A', ' ') ? SoundM4A : brand == FOURCC('M', '4', 'B', ' ') ? SoundM4B : SoundMPEG4;
        } else if (!at && type != FOURCC('m', 'o', 'o', 'v') && type != FOURCC('m', 'd', 'a', 't') && type != FOURCC('w', 'i', 'd', 'e') &&
                   type != FOURCC('f', 'r', 'e', 'e') && type != FOURCC('s', 'k', 'i', 'p')) return SoundTypeUnknown;
        if (size < start || size > room) return SoundDamaged;
        if (type == FOURCC('m', 'o', 'o', 'v')) {
            if (size > UINT32_MAX) return SoundDamaged;
            uint8_t *movie = malloc(size);
            if (!movie) return MemFull;
            int32_t status = read_all(in, at, (uint32_t)size, movie) ? read_tracks((struct span){movie + start, size - start}, in->size, f) : SoundDamaged;
            free(movie);
            return status;
        }
        at += (int64_t)size;
    }
    return in->size >= 8 ? SoundDamaged : SoundTypeUnknown;
}

/* ---- streams ------------------------------------------------------------------------ */

/* How long the tag is that starts with these bytes, or 0 if it is none. */
static int64_t tag_size(const uint8_t tag[10]) {
    if (memcmp(tag, "ID3", 3)) return 0;
    return 10 + ((tag[6] & 127) << 21 | (tag[7] & 127) << 14 | (tag[8] & 127) << 7 | (tag[9] & 127)) + (tag[5] & 16 ? 10 : 0);
}
/* One more packet, after the others; false without the memory. */
static bool add_place(struct sound_file *f, size_t *room, int64_t at, uint32_t bytes) {
    if ((size_t)f->packets == *room) {
        struct sound_place *more = realloc(f->places, (*room = *room * 2 + 256) * sizeof *more);
        if (!more) return false;
        f->places = more;
    }
    f->places[f->packets++] = (struct sound_place){at, bytes};
    return true;
}
/* ADTS: each packet has a header, which says the same in all of them. */
static int32_t read_stream(const struct sound_source *in, struct sound_file *f) {
    enum { Buffer = 1 << 16, Header = 9 };
    int64_t at = 0, have = 0;       /* what is in the buffer: `bytes` from `have` on */
    uint32_t bytes = 0, kind = 0;
    size_t room = 0;
    int32_t status = 0;
    uint8_t *buffer = malloc(Buffer), tag[10];
    if (!buffer) return MemFull;
    if (read_all(in, 0, sizeof tag, tag)) at = tag_size(tag);
    while (in->size - at >= 7) {
        if (at < have || at + Header > have + bytes) {
            have = at;
            if ((status = sound_read(in, at, Buffer, buffer, &bytes)) || bytes < 7) break;
        }
        const uint8_t *h = buffer + (at - have);
        uint32_t size = (h[3] & 3u) << 11 | (uint32_t)h[4] << 3 | h[5] >> 5, head = h[1] & 1 ? 7 : 9;
        uint32_t is = (uint32_t)(h[2] >> 6 << 7 | (h[2] >> 2 & 15) << 3 | (h[2] & 1) << 2 | h[3] >> 6);
        if (h[0] != 0xff || (h[1] & 0xf6) != 0xf0) {
            if (f->packets && in->size - at == 128 && !memcmp(h, "TAG", 3)) break;
            status = f->packets ? SoundDamaged : SoundTypeUnknown;
            break;
        }
        if (size <= head || h[6] & 3 || (f->packets && is != kind)) {
            status = SoundFormatUnknown;
            break;
        }
        if (size > in->size - at) break; /* cut off */
        if (!add_place(f, &room, at + head, size - head)) {
            status = MemFull;
            break;
        }
        kind = is;
        at += size;
    }
    free(buffer);
    if (status) return status;
    if (f->packets < 2) return SoundTypeUnknown;
    const uint8_t rate = kind >> 3 & 15, config[2] = {(uint8_t)(2 << 3 | rate >> 1), (uint8_t)(rate << 7 | (kind & 7) << 3)};
    const uint8_t cookie[] = {3, 25, 0, 0, 0, 4, 17, 0x40, 0x15, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 5, 2, config[0], config[1], 6, 1, 2};
    f->type = SoundADTS;
    f->tracks = 1;
    f->frames = f->packets * AAC_FRAMES;
    return kind >> 7 == 1 && describe(f, cookie, sizeof cookie) ? 0 : SoundFormatUnknown; /* 1 is Low Complexity */
}

/* ---- Layer III --------------------------------------------------------------------- */

/* A file whose bytes are looked at in order, more or less. */
struct view { const struct sound_source *in; int64_t from; uint32_t bytes; int32_t status; uint8_t *data; };
enum { VIEW = 1 << 16 };
static const uint8_t *look(struct view *v, int64_t at, uint32_t bytes) {
    if (at < 0 || bytes > v->in->size - at) return NULL;
    if (at < v->from || at + bytes > v->from + v->bytes) {
        const int32_t status = sound_read(v->in, v->from = at, VIEW, v->data, &v->bytes);
        if (status) v->status = status;
        if (status) v->bytes = 0;
    }
    return at + bytes <= v->from + v->bytes ? v->data + (at - v->from) : NULL;
}
/* What the packets of a stream have in common. Those that do not say their
 * size are all of one, but for the padding. */
struct stream { struct mp3_header is; uint32_t unsaid; };
static uint32_t packet_at(struct view *v, const struct stream *s, int64_t at, struct mp3_header *h) {
    const uint8_t *bytes = look(v, at, MP3_HEADER);
    if (!bytes || !mp3_read_header(bytes, h) || (s->is.rate && (h->rate != s->is.rate || h->old != s->is.old))) return 0;
    return h->size ? h->size : s->unsaid ? s->unsaid + h->padded : 0;
}
/* Whether so many packets of one kind follow each other here, or as many as
 * there are to the end. Other bytes may look like the start of one. */
static bool is_stream(struct view *v, struct stream s, int64_t at, int count) {
    struct mp3_header h;
    for (int i = 0; i < count; i++) {
        const uint8_t *next;
        const uint32_t size = packet_at(v, &s, at, &h);
        if (!size) return i && (at == v->in->size || ((next = look(v, at, 3)) && (!memcmp(next, "TAG", 3) || !memcmp(next, "APE", 3) || !memcmp(next, "ID3", 3))));
        if (s.is.rate && h.channels != s.is.channels) return false;
        s.is = h;
        at += size;
    }
    return true;
}
/* The same, for a stream whose packets may not say their size. */
static bool starts(struct view *v, struct stream *s, int64_t at, int count) {
    enum { SURE = 4, LARGEST = 4096 };
    const uint8_t *bytes = look(v, at, MP3_HEADER);
    struct stream is = *s;
    if (!bytes || *bytes != 0xff || !mp3_read_header(bytes, &is.is) || (s->is.rate && (is.is.rate != s->is.rate || is.is.old != s->is.old))) return false;
    if (!is.is.size && !s->is.rate)
        for (uint32_t size = is.is.start; size < LARGEST; size++) {
            struct mp3_header next;
            if (!(bytes = look(v, at + size, MP3_HEADER))) break;
            if (*bytes != 0xff || !mp3_read_header(bytes, &next) || next.size) continue;
            is.unsaid = size - is.is.padded;
            if (is_stream(v, is, at, SURE)) break;
            is.unsaid = 0;
        }
    if (!is_stream(v, is, at, count)) return false;
    if (!s->is.rate) *s = is;
    return true;
}
/* The first packet may be there only to say what the others are, and how much
 * silence the encoder put around the sound. False if it is one of sound. */
static bool read_note(const uint8_t *packet, uint32_t size, const struct mp3_header *h, struct sound_file *f, int64_t *count, int64_t *after) {
    enum { DECODER = 529 }; /* frames that a decoder is late by, which are not in the encoder's number */
    const uint32_t at = h->start - (h->checked ? 2 : 0);
    if (size >= 40 && !memcmp(packet + 36, "VBRI", 4)) return true;
    if (size < at + 8 || (memcmp(packet + at, "Xing", 4) && memcmp(packet + at, "Info", 4))) return false;
    const uint32_t has = (uint32_t)big(packet + at + 4, 4), encoder = at + 8 + (has & 1 ? 4 : 0) + (has & 2 ? 4 : 0) + (has & 4 ? 100 : 0) + (has & 8 ? 4 : 0);
    if (has & 1 && size >= at + 12) *count = (int64_t)big(packet + at + 8, 4);
    if (size < encoder + 24 || (memcmp(packet + encoder, "LAME", 4) && memcmp(packet + encoder, "Lav", 3))) return true;
    const uint32_t silence = (uint32_t)big(packet + encoder + 21, 3);
    f->lead = (silence >> 12) + DECODER;
    *after = (int64_t)(silence & 0xfff) - DECODER;
    return true;
}
/* Packets one after another, with tags before them, after them or between them
 * and, in a file that was damaged, anything else. */
static int32_t read_layer3(const struct sound_source *in, struct sound_file *f) {
    enum { FIRST = 2, AGAIN = 4, CUT = 2 * MP3_LARGEST };
    struct view v = {.in = in, .data = malloc(VIEW)};
    struct stream s = {0};
    struct mp3_header h;
    size_t room = 0;
    int64_t at = 0, tagged = 0, count = 0, after = 0;
    bool goes_on = false, noted = false, full = false;
    if (!v.data) return MemFull;
    while (at < in->size && !v.status && !full) {
        const uint8_t *bytes = look(&v, at, 10);
        const int64_t tag = bytes && (goes_on || !s.is.rate) ? tag_size(bytes) : 0;
        if (tag) {
            at += tag;
            if (!s.is.rate) tagged = at;
            goes_on = s.is.rate;
            continue;
        }
        if (!goes_on && !starts(&v, &s, at, !s.is.rate && at == tagged ? FIRST : AGAIN)) {
            if (!s.is.rate && at - tagged >= (tagged ? VIEW : CUT)) break;
            at++;
            continue;
        }
        const uint32_t size = packet_at(&v, &s, at, &h);
        goes_on = size;
        if (!size) continue;
        if (size > in->size - at) break; /* cut off */
        if (!f->packets && !noted && (bytes = look(&v, at, size)) && read_note(bytes, size, &h, f, &count, &after)) noted = true;
        else full = !add_place(f, &room, at, size);
        at += size;
    }
    free(v.data);
    if (full || v.status) return full ? MemFull : v.status;
    if (!f->packets) return SoundTypeUnknown;
    const int64_t each = s.is.frames, all = f->packets * each;
    /* What was cut off had the silence at the end in it. */
    const int64_t heard = (count > f->packets ? count : f->packets) * each - f->lead - after;
    if (f->lead >= all) f->lead = 0;
    f->type = SoundMP3;
    f->tracks = 1;
    f->format = (AudioStreamBasicDescription){s.is.rate, FOURCC('.', 'm', 'p', '3'), 0, 0, s.is.frames, 0, s.is.channels, 0, 0};
    f->layout[0] = ca_aac_layout(s.is.channels);
    f->frames = heard > 0 && heard < all - f->lead ? heard : all - f->lead;
    f->reach = s.is.reach;
    f->described = MP3_HEADER + 2 + (s.is.old ? 32 : 17);
    return 0;
}

int64_t sound_roll(const struct sound_file *f, int64_t packet) {
    if (f->format.mFramesPerPacket < 2) return 0;
    if (!f->reach) return packet > 0; /* a packet of AAC needs the one before it to come out right */
    /* Layer III's filters remember more than half a packet of MPEG-1; and the
     * sound of the first that they need may start in others before it. */
    int64_t first = packet - (f->format.mFramesPerPacket == MP3_FRAMES ? 1 : 2);
    for (int64_t missing = f->reach; first > 0 && missing > 0; missing -= f->places[first].bytes > f->described ? f->places[first].bytes - f->described : 0) first--;
    return packet - (first > 0 ? first : 0);
}

void sound_file_free(struct sound_file *f) {
    free(f->places);
    free(f->breaks);
    free(f->cookie);
    *f = (struct sound_file){0};
}
int32_t sound_file_open(const struct sound_source *in, struct sound_file *out) {
    static int32_t (*const kinds[])(const struct sound_source *, struct sound_file *) = {read_wave, read_aiff, read_caf, read_movie, read_stream, read_layer3};
    int32_t status = SoundTypeUnknown;
    for (size_t i = 0; status == SoundTypeUnknown && i < sizeof kinds / sizeof *kinds; i++) {
        *out = (struct sound_file){0};
        if ((status = kinds[i](in, out))) sound_file_free(out);
    }
    if (status || !out->packets || !out->places) return status;
    out->start = out->places[0].offset;
    for (int64_t i = 0; i < out->packets; i++) {
        out->bytes += out->places[i].bytes;
        if (out->places[i].bytes > out->largest) out->largest = out->places[i].bytes;
    }
    return 0;
}
