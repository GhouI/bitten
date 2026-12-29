/* CoreMIDI: packet lists, and messages between a program's own endpoints. */
#include "darwin.h"

typedef const void *Ref;
#pragma pack(push, 4)
struct packet { uint64_t time; uint16_t length; uint8_t data[256]; };
struct list { uint32_t count; struct packet packet[1]; };
#pragma pack(pop)
Ref CFStringCreateWithCString(Ref, const char *, unsigned);
unsigned char CFStringGetCString(Ref, char *, long, unsigned);
typedef void (*reader)(const struct list *, void *, void *);
int MIDIClientCreate(Ref, void *, void *, uint32_t *), MIDIClientDispose(uint32_t);
int MIDIInputPortCreate(uint32_t, Ref, reader, void *, uint32_t *), MIDIOutputPortCreate(uint32_t, Ref, uint32_t *);
int MIDISourceCreate(uint32_t, Ref, uint32_t *), MIDIDestinationCreate(uint32_t, Ref, reader, void *, uint32_t *);
int MIDIPortConnectSource(uint32_t, uint32_t, void *), MIDIPortDisconnectSource(uint32_t, uint32_t);
int MIDIReceived(uint32_t, const struct list *), MIDISend(uint32_t, uint32_t, const struct list *);
unsigned long MIDIGetNumberOfSources(void), MIDIGetNumberOfDestinations(void), MIDIGetNumberOfDevices(void);
uint32_t MIDIGetSource(unsigned long);
int MIDIObjectGetStringProperty(uint32_t, Ref, Ref *), MIDIObjectGetIntegerProperty(uint32_t, Ref, int *);
int MIDIObjectFindByUniqueID(int, uint32_t *, int *);
struct packet *MIDIPacketListInit(struct list *);
struct packet *MIDIPacketListAdd(struct list *, unsigned long, struct packet *, uint64_t, unsigned long, const uint8_t *);
#pragma pack(push, 4)
struct events { int protocol; uint32_t count; uint64_t time; uint32_t n, words[64]; };
#pragma pack(pop)
void *MIDIEventListInit(struct events *, int);
void *MIDIEventListAdd(struct events *, unsigned long, void *, uint64_t, unsigned long, const uint32_t *);
typedef void (^receiver)(const struct events *, void *);
int MIDIInputPortCreateWithProtocol(uint32_t, Ref, int, uint32_t *, receiver), MIDISendEventList(uint32_t, uint32_t, const struct events *);
int MIDIDestinationCreateWithProtocol(uint32_t, Ref, int, uint32_t *, receiver);
extern Ref kMIDIPropertyName, kMIDIPropertyUniqueID;

static struct { int calls, bytes; void *context, *connection; } heard;
static void hear(const struct list *l, void *context, void *connection) {
    heard.calls++;
    heard.context = context;
    heard.connection = connection;
    const struct packet *p = l->packet;
    for (uint32_t i = 0; i < l->count; i++) {
        heard.bytes += p->length;
        p = (const struct packet *)(p->data + p->length);
    }
}
static Ref str(const char *s) { return CFStringCreateWithCString(0, s, 0x08000100); }

struct notice { int id; unsigned size, parent; int parent_type; unsigned child; int child_type; };
static struct { int added, removed, setup; unsigned child; } told;
static void notified(const struct notice *n, void *context) {
    CHECK(context == &told);
    if (n->id == 1) { told.setup++; return; }
    if (n->id == 2) told.added++;
    if (n->id == 3) told.removed++;
    told.child = n->child;
}
int MIDIEndpointDispose(uint32_t);
void *dlopen(const char *, int), *dlsym(void *, const char *);
/* Foundation has the run loops. */
static void run_loop(void) {
    void *lib = dlopen("/System/Library/Frameworks/Foundation.framework/Versions/C/Foundation", 2);
    int (*run)(Ref, double, unsigned char) = dlsym(lib, "CFRunLoopRunInMode");
    run(*(Ref *)dlsym(lib, "kCFRunLoopDefaultMode"), 0.05, 0);
}

/* Events in the Universal MIDI Packet, and each side given what it speaks. */
static uint8_t got_bytes[64];
static unsigned got_length;
static struct events got;
static void keep(const struct list *l, void *context, void *connection) {
    got_length = l->packet[0].length;
    memcpy(got_bytes, l->packet[0].data, got_length);
}
static void protocols(uint32_t client, uint32_t out, uint32_t source, uint32_t old) {
    struct events e;
    void *at = MIDIEventListInit(&e, 2);
    uint32_t note[2] = {0x40903c00, 0xffff0000}, bend[2] = {0x40e10000, 0x80000000};
    CHECK(at && (at = MIDIEventListAdd(&e, sizeof e, at, 7, 2, note)) && (at = MIDIEventListAdd(&e, sizeof e, at, 7, 2, bend)));
    CHECK(e.protocol == 2 && e.count == 1 && e.n == 4 && e.time == 7 && !MIDIEventListAdd(&e, 32, at, 7, 2, note));
    uint32_t bytes, two;
    receiver take = ^(const struct events *l, void *connection) { got = *l; };
    CHECK(!MIDIDestinationCreate(client, str("bytes"), keep, 0, &bytes) && !MIDIDestinationCreateWithProtocol(client, str("two"), 2, &two, take));
    CHECK(!MIDISendEventList(out, bytes, &e) && got_length == 6 && !memcmp(got_bytes, "\x90\x3c\x7f\xe1\x00\x40", 6));
    CHECK(!MIDISendEventList(out, two, &e) && got.n == 4 && got.words[1] == 0xffff0000);
    CHECK(MIDISendEventList(out, 999, &e) == -10834 && MIDISendEventList(out, two, 0) == -50);
    /* a source of bytes, to a port that wants words: full and middle values stay so */
    uint32_t port;
    CHECK(MIDIInputPortCreateWithProtocol(client, str("words"), 3, &port, take) == -50);
    CHECK(!MIDIInputPortCreateWithProtocol(client, str("words"), 2, &port, take) && !MIDIPortConnectSource(port, source, 0));
    struct list l;
    CHECK(MIDIPacketListAdd(&l, sizeof l, MIDIPacketListInit(&l), 0, 6, (const uint8_t *)"\x90\x3c\x7f\xe1\x00\x40"));
    CHECK(!MIDIReceived(source, &l) && got.protocol == 2 && got.n == 4 && !memcmp(got.words, e.words, 16));
    /* system exclusive, in parts of six */
    CHECK(MIDIPacketListAdd(&l, sizeof l, MIDIPacketListInit(&l), 0, 9, (const uint8_t *)"\xf0\1\2\3\4\5\6\7\xf7"));
    CHECK(!MIDIReceived(source, &l) && got.n == 4 && got.words[0] == 0x30160102 && got.words[1] == 0x03040506 && got.words[2] == 0x30310700);
    got.protocol = 1;
    CHECK(!MIDISendEventList(out, bytes, &got) && got_length == 9 && !memcmp(got_bytes, "\xf0\1\2\3\4\5\6\7\xf7", 9));
}

int main(void) {
    struct { struct list l; uint8_t more[64]; } room;
    struct packet *p = MIDIPacketListInit(&room.l);
    p = MIDIPacketListAdd(&room.l, 40, p, 5, 3, (const uint8_t *)"\x90\x40\x7f");
    CHECK(p && room.l.count == 1 && p->length == 3);
    p = MIDIPacketListAdd(&room.l, 40, p, 5, 3, (const uint8_t *)"\x80\x40\x00"); /* same time: same packet */
    CHECK(p && room.l.count == 1 && p->length == 6);
    p = MIDIPacketListAdd(&room.l, 40, p, 9, 2, (const uint8_t *)"\xc0\x01");
    CHECK(p && room.l.count == 2 && p->time == 9);
    CHECK(!MIDIPacketListAdd(&room.l, 40, p, 10, 3, (const uint8_t *)"\x90\x41\x7f")); /* full */

    uint32_t client, in, out, source, destination, found;
    CHECK(!MIDIGetNumberOfDevices() && !MIDIGetNumberOfSources());
    CHECK(!MIDIClientCreate(str("test"), 0, 0, &client));
    CHECK(!MIDIInputPortCreate(client, str("in"), hear, &in, &in) && !MIDIOutputPortCreate(client, str("out"), &out));
    CHECK(MIDIInputPortCreate(999, str("in"), hear, 0, &found) == -10830);
    CHECK(!MIDISourceCreate(client, str("keys"), &source) && !MIDIDestinationCreate(client, str("synth"), hear, &out, &destination));
    CHECK(MIDIGetNumberOfSources() == 1 && MIDIGetSource(0) == source && MIDIGetNumberOfDestinations() == 1);

    CHECK(!MIDIReceived(source, &room.l) && !heard.calls);
    CHECK(!MIDIPortConnectSource(in, source, &source) && !MIDIReceived(source, &room.l));
    CHECK(heard.calls == 1 && heard.bytes == 8 && heard.context == &in && heard.connection == &source);
    CHECK(!MIDIPortDisconnectSource(in, source) && !MIDIReceived(source, &room.l) && heard.calls == 1);
    CHECK(!MIDISend(out, destination, &room.l) && heard.calls == 2 && heard.context == &out);
    CHECK(MIDISend(out, 999, &room.l) == -10834);

    Ref name = 0;
    char text[32] = "";
    int unique = 0, type = 0;
    CHECK(!MIDIObjectGetStringProperty(source, kMIDIPropertyName, &name) && CFStringGetCString(name, text, 32, 0x08000100) && !strcmp(text, "keys"));
    CHECK(!MIDIObjectGetIntegerProperty(source, kMIDIPropertyUniqueID, &unique));
    CHECK(!MIDIObjectFindByUniqueID(unique, &found, &type) && found == source && type == 2);
    CHECK(MIDIObjectFindByUniqueID(-5, &found, &type) == -10842);
    enum { MANY = 40 };
    uint32_t ports[MANY], other, made;
    for (int i = 0; i < MANY; i++) CHECK(!MIDIInputPortCreate(client, str("p"), hear, 0, &ports[i]) && !MIDIPortConnectSource(ports[i], source, 0));
    heard.calls = 0;
    CHECK(!MIDIReceived(source, &room.l) && heard.calls == MANY);

    CHECK(!MIDIClientCreate(str("watcher"), notified, &told, &other) && !MIDISourceCreate(client, str("late"), &made));
    CHECK(!told.added);
    run_loop();
    CHECK(told.added == 1 && told.setup == 1 && told.child == made && !told.removed);
    CHECK(!MIDIEndpointDispose(made));
    run_loop();
    CHECK(told.removed == 1 && told.setup == 2);
    CHECK(!MIDIClientDispose(other));

    protocols(client, out, source, destination);
    CHECK(!MIDIClientDispose(client) && !MIDIGetNumberOfSources() && MIDIReceived(source, &room.l) == -10834);
    puts("coremidi: ok");
    return 0;
}
