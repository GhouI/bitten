/* MIDI event lists: building them, and translating between the bytes of
 * MIDI 1.0 and the words of the Universal MIDI Packet, as the MIDI
 * Association's UMP specification (M2-104) and its translation rules
 * (M2-115) define them. */
#include <stdbool.h>
#include <stdlib.h>
#include <string.h>

#include "dx.h"
#include "midi.h"

enum { EVENT_HEAD = offsetof(struct event_packet, words), PACKET_HEAD = offsetof(struct packet, data) };

static struct event_packet *d_MIDIEventListInit(struct event_list *list, int32_t protocol) {
    list->protocol = protocol;
    list->count = 0;
    return list->packet;
}
DX_FN(MIDIEventListInit);
/* The words in a message, by its type (the first word's top four bits). */
static unsigned words_of(uint32_t word) {
    static const uint8_t count[16] = {1, 1, 1, 2, 2, 4, 1, 1, 2, 2, 2, 3, 3, 4, 4, 4};
    return count[word >> 28];
}
static bool is_sysex(uint32_t word) { return word >> 28 == 3 || word >> 28 == 5; }
/* Adds words at "at" (what the last call returned), joining the packet
 * before when the time is the same and neither is system exclusive. */
static struct event_packet *d_MIDIEventListAdd(struct event_list *list, unsigned long size, struct event_packet *at, uint64_t time,
                                               unsigned long n, const uint32_t *words) {
    if (!list || !at || n > 65536 / 4) return NULL;
    uint8_t *end = (uint8_t *)list + size;
    if (list->count && at->time == time && n && at->count && !is_sysex(words[0]) && !is_sysex(at->words[0])) {
        if ((uint8_t *)(at->words + at->count + n) > end) return NULL;
        memcpy(at->words + at->count, words, n * 4);
        at->count += (uint32_t)n;
        return at;
    }
    if (list->count) at = (struct event_packet *)(at->words + at->count);
    if ((uint8_t *)at + EVENT_HEAD + n * 4 > end) return NULL;
    at->time = time;
    at->count = (uint32_t)n;
    if (n) memcpy(at->words, words, n * 4);
    list->count++;
    return at;
}
DX_FN(MIDIEventListAdd);

/* ---- words to bytes ---- */

static unsigned data_bytes(uint8_t status) { /* that follow a status, but for system exclusive */
    if (status < 0xf0) return (status & 0xe0) == 0xc0 ? 1 : 2;
    return status == 0xf2 ? 2 : status == 0xf1 || status == 0xf3 ? 1 : 0;
}
static uint8_t *controller(uint8_t *out, uint8_t channel, uint8_t number, uint8_t value) {
    *out++ = 0xb0 | channel;
    *out++ = number;
    *out++ = value;
    return out;
}
/* A MIDI 2.0 channel voice message in MIDI 1.0's lower resolution; nothing
 * for one MIDI 1.0 has not. At most 12 bytes. */
static uint8_t *voice2(uint8_t *out, uint32_t head, uint32_t value) {
    uint8_t kind = head >> 20 & 15, channel = head >> 16 & 15, first = head >> 8 & 127, second = head & 127;
    switch (kind) {
    case 0x8:
    case 0x9:;
        uint8_t velocity = (uint8_t)(value >> 25);
        *out++ = (uint8_t)(kind << 4 | channel);
        *out++ = first;
        *out++ = kind == 9 && !velocity ? 1 : velocity; /* 0 would be a note off */
        break;
    case 0xa:
    case 0xb:
        *out++ = (uint8_t)(kind << 4 | channel);
        *out++ = first;
        *out++ = (uint8_t)(value >> 25);
        break;
    case 0xc:
        if (head & 1) { /* with its bank */
            out = controller(out, channel, 0, value >> 8 & 127);
            out = controller(out, channel, 32, value & 127);
        }
        *out++ = 0xc0 | channel;
        *out++ = value >> 24 & 127;
        break;
    case 0xd:
        *out++ = 0xd0 | channel;
        *out++ = (uint8_t)(value >> 25);
        break;
    case 0xe:
        *out++ = 0xe0 | channel;
        *out++ = value >> 18 & 127;
        *out++ = (uint8_t)(value >> 25);
        break;
    case 0x2: /* a registered controller, or an assignable one */
    case 0x3:
        out = controller(out, channel, kind == 2 ? 101 : 99, first);
        out = controller(out, channel, kind == 2 ? 100 : 98, second);
        out = controller(out, channel, 6, (uint8_t)(value >> 25));
        out = controller(out, channel, 38, value >> 18 & 127);
        break;
    }
    return out;
}
static uint8_t *message_bytes(uint8_t *out, const uint32_t *w) {
    uint8_t status = w[0] >> 16 & 255;
    switch (w[0] >> 28) {
    case 1:
    case 2: {
        unsigned n = data_bytes(status);
        *out++ = status;
        if (n) *out++ = w[0] >> 8 & 127;
        if (n > 1) *out++ = w[0] & 127;
        break;
    }
    case 3: { /* up to six bytes of system exclusive: whole, its start, its middle or its end */
        uint8_t part = status >> 4, n = status & 15;
        uint8_t data[6] = {w[0] >> 8 & 127, w[0] & 127, w[1] >> 24 & 127, w[1] >> 16 & 127, w[1] >> 8 & 127, w[1] & 127};
        if (part < 2) *out++ = 0xf0;
        for (unsigned i = 0; i < n && i < 6; i++) *out++ = data[i];
        if (part == 0 || part == 3) *out++ = 0xf7;
        break;
    }
    case 4: out = voice2(out, w[0], w[1]); break;
    }
    return out;
}
struct packet_list *midi_bytes_of(const struct event_list *events) {
    size_t words = 0;
    const struct event_packet *e = events->packet;
    for (uint32_t i = 0; i < events->count; i++, e = (const void *)(e->words + e->count)) words += e->count;
    /* a packet has at most 64 KB, so a long one may become several */
    struct packet_list *list = malloc(sizeof *list + words * 12 + (events->count + words / 5000 + 1) * PACKET_HEAD);
    if (!list) return NULL;
    list->count = 0;
    struct packet *at = list->packet;
    e = events->packet;
    for (uint32_t i = 0; i < events->count; i++, e = (const void *)(e->words + e->count)) {
        uint8_t *out = at->data;
        at->time = e->time;
        for (uint32_t w = 0; w < e->count && w + words_of(e->words[w]) <= e->count; w += words_of(e->words[w])) {
            out = message_bytes(out, e->words + w);
            if (out - at->data < 65536 - 32) continue;
            at->length = (uint16_t)(out - at->data);
            list->count++;
            at = (struct packet *)out;
            at->time = e->time;
            out = at->data;
        }
        if (out == at->data) continue; /* nothing that MIDI 1.0 can say */
        at->length = (uint16_t)(out - at->data);
        list->count++;
        at = (struct packet *)out;
    }
    return list;
}

/* ---- bytes to words ---- */

/* To a higher resolution, with the least, the middle and the greatest value
 * staying so (M2-115, 3.1). */
static uint32_t wider(uint32_t v, unsigned from, unsigned to) {
    unsigned shift = to - from, repeat = from - 1;
    uint32_t out = v << shift, rest = v & ((1u << repeat) - 1);
    if (v <= 1u << repeat) return out;
    rest = shift > repeat ? rest << (shift - repeat) : rest >> (repeat - shift);
    for (; rest; rest >>= repeat) out |= rest;
    return out;
}
static uint32_t *voice(uint32_t *out, int protocol, uint8_t status, uint8_t a, uint8_t b) {
    if (protocol != MIDI_2_0) {
        *out++ = 0x20000000u | (uint32_t)status << 16 | (uint32_t)a << 8 | b;
        return out;
    }
    uint8_t kind = status >> 4;
    if (kind == 9 && !b) { /* a note on without velocity is a note off */
        status = 0x80 | (status & 15);
        b = 64;
        kind = 8;
    }
    uint32_t head = 0x40000000u | (uint32_t)status << 16;
    switch (kind) {
    case 0x8:
    case 0x9: *out++ = head | (uint32_t)a << 8; *out++ = wider(b, 7, 16) << 16; break;
    case 0xc: *out++ = head; *out++ = (uint32_t)a << 24; break;
    case 0xd: *out++ = head; *out++ = wider(a, 7, 32); break;
    case 0xe: *out++ = head; *out++ = wider((uint32_t)b << 7 | a, 14, 32); break;
    default: *out++ = head | (uint32_t)a << 8; *out++ = wider(b, 7, 32); break;
    }
    return out;
}
static uint32_t *exclusive(uint32_t *out, const uint8_t *data, unsigned n, bool first, bool last) {
    uint32_t part = first ? (last ? 0 : 1) : (last ? 3 : 2);
    uint8_t d[6] = {0};
    memcpy(d, data, n);
    *out++ = 0x30000000u | part << 20 | n << 16 | (uint32_t)d[0] << 8 | d[1];
    *out++ = (uint32_t)d[2] << 24 | (uint32_t)d[3] << 16 | (uint32_t)d[4] << 8 | d[5];
    return out;
}
/* A packet's bytes; a system exclusive message may go on from the packet
 * before, and into the next. */
static uint32_t *bytes_words(uint32_t *out, int protocol, const uint8_t *in, size_t n, bool *open) {
    uint8_t held[6];
    unsigned count = 0;
    bool first = false;
    for (size_t i = 0; i < n;) {
        uint8_t b = in[i];
        if (b >= 0xf8) { /* real time, even within a message */
            *out++ = 0x10000000u | (uint32_t)b << 16;
            i++;
        } else if (*open && (b < 0x80 || b == 0xf7)) {
            if (b == 0xf7) {
                out = exclusive(out, held, count, first, true);
                *open = false;
                count = 0;
            } else {
                if (count == 6) {
                    out = exclusive(out, held, 6, first, false);
                    first = false;
                    count = 0;
                }
                held[count++] = b;
            }
            i++;
        } else if (b == 0xf0) {
            *open = first = true;
            count = 0;
            i++;
        } else if (b < 0x80 || b == 0xf7) {
            i++; /* belongs to nothing */
        } else {
            unsigned more = data_bytes(b);
            *open = false;
            if (i + more >= n) break;
            uint8_t x = more ? in[i + 1] & 127 : 0, y = more > 1 ? in[i + 2] & 127 : 0;
            if (b < 0xf0) out = voice(out, protocol, b, x, y);
            else *out++ = 0x10000000u | (uint32_t)b << 16 | (uint32_t)x << 8 | y;
            i += 1 + more;
        }
    }
    if (*open && (count || first)) out = exclusive(out, held, count, first, false);
    return out;
}
struct event_list *midi_events_of(const struct packet_list *packets, int protocol) {
    size_t bytes = 0;
    const struct packet *p = packets->packet;
    for (uint32_t i = 0; i < packets->count; i++, p = (const void *)(p->data + p->length)) bytes += p->length;
    struct event_list *list = malloc(sizeof *list + bytes * 8 + packets->count * (size_t)(EVENT_HEAD + 8));
    if (!list) return NULL;
    struct event_packet *at = d_MIDIEventListInit(list, protocol);
    bool open = false;
    p = packets->packet;
    for (uint32_t i = 0; i < packets->count; i++, p = (const void *)(p->data + p->length)) {
        if (p->length && p->data[0] < 0x80) open = true; /* the rest of a message from a list before */
        uint32_t *end = bytes_words(at->words, protocol, p->data, p->length, &open);
        if (end == at->words) continue;
        at->time = p->time;
        at->count = (uint32_t)(end - at->words);
        list->count++;
        at = (struct event_packet *)end;
    }
    return list;
}
