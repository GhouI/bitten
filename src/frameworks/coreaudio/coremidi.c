/* CoreMIDI. There is no MIDI hardware here, so there are no devices; the
 * endpoints are the ones this process creates, and messages between them are
 * delivered directly. Clients, ports and packet lists work as on macOS. */
#include <pthread.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>

#include "../corefoundation/cf.h"
#include "dx_objc.h"
#include "midi.h"

typedef int32_t OSStatus;
typedef uint32_t MIDIRef;
enum {
    noErr = 0, paramErr = -50, memFullErr = -108,
    InvalidClient = -10830, InvalidPort = -10831, WrongEndpointType = -10832, NoConnection = -10833, UnknownEndpoint = -10834,
    UnknownProperty = -10835, ObjectNotFound = -10842,
};
typedef void (*read_proc)(const struct packet_list *, void *context, void *connection);
/* Told to clients: 1 the setup changed, 2 an object was added, 3 removed. */
struct notice { int32_t id; uint32_t size; MIDIRef parent; int32_t parent_type; MIDIRef child; int32_t child_type; };
typedef void (*notify_proc)(const struct notice *, void *context);

enum kind { FREE, CLIENT, INPUT, OUTPUT, SOURCE, DESTINATION };
struct object {
    enum kind kind;
    MIDIRef client;
    read_proc read;
    void *context;
    struct dx_block *receive; /* instead of read, with lists of this protocol */
    int protocol;
    int32_t unique;
    struct cf_dict *properties;
    notify_proc notify; /* a client's, called on this run loop */
    void *loop;
};
struct connection { MIDIRef port, source; void *context; };

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static struct object *objects; /* object n is at n - 1 */
static uint32_t object_count;
static struct connection *connections;
static size_t connection_count;

#define CONSTANTS(X) \
    X(kMIDIPropertyName, "name") X(kMIDIPropertyManufacturer, "manufacturer") X(kMIDIPropertyModel, "model") \
    X(kMIDIPropertyUniqueID, "uniqueID") X(kMIDIPropertyDeviceID, "deviceID") X(kMIDIPropertyDisplayName, "displayName") \
    X(kMIDIPropertyConnectionUniqueID, "connUniqueID") X(kMIDIPropertyOffline, "offline") X(kMIDIPropertyPrivate, "private") \
    X(kMIDIPropertyDriverOwner, "driver") X(kMIDIPropertyDriverVersion, "driverVersion") X(kMIDIPropertyIsEmbeddedEntity, "embedded") \
    X(kMIDIPropertyIsBroadcast, "broadcast") X(kMIDIPropertyMaxSysExSpeed, "maxSysExSpeed") \
    X(kMIDIPropertyAdvanceScheduleTimeMuSec, "advanceScheduleTimeMuSec") X(kMIDIPropertySingleRealtimeEntity, "single realtime entity")
#define X(name, value) static const void *d_##name; DX_EXPORT("_" #name, &d_##name);
CONSTANTS(X)
#undef X
__attribute__((constructor)) static void constants(void) {
#define X(name, value) d_##name = d___CFStringMakeConstantString(value);
    CONSTANTS(X)
#undef X
}

/* With the lock held. */
static struct object *object(MIDIRef ref, enum kind kind) {
    struct object *o = ref && ref <= object_count ? &objects[ref - 1] : NULL;
    return o && o->kind != FREE && (kind == FREE || o->kind == kind) ? o : NULL;
}
/* Tells every client that an endpoint came or went, and that the setup did
 * change. With the lock held; the calls come later, on the clients' loops. */
struct telling { MIDIRef client; struct notice notice; };
static void tell(void *arg) {
    struct telling t = *(struct telling *)arg;
    free(arg);
    pthread_mutex_lock(&lock);
    struct object *o = object(t.client, CLIENT);
    notify_proc notify = o ? o->notify : NULL;
    void *context = o ? o->context : NULL;
    pthread_mutex_unlock(&lock);
    if (notify) notify(&t.notice, context);
}
static void changed(MIDIRef endpoint, enum kind kind, bool added) {
    for (uint32_t i = 0; i < object_count; i++) {
        if (objects[i].kind != CLIENT || !objects[i].notify) continue;
        void (*on_loop)(void *, const void *, void (*)(void *), void *) = cf_foundation_function("_bitten_call_on_loop");
        const struct notice notices[] = {{added ? 2 : 3, sizeof(struct notice), 0, -1, endpoint, kind == SOURCE ? 2 : 3}, {1, 8, 0, 0, 0, 0}};
        for (int k = 0; k < 2; k++) {
            struct telling *t = malloc(sizeof *t);
            if (!t) return;
            *t = (struct telling){i + 1, notices[k]};
            on_loop(objects[i].loop, NULL, tell, t);
        }
    }
}
static OSStatus create(enum kind kind, MIDIRef client, const struct cf_string *name, read_proc read, void *context, MIDIRef *out) {
    if (!out) return paramErr;
    *out = 0;
    pthread_mutex_lock(&lock);
    OSStatus status = kind == CLIENT || object(client, CLIENT) ? noErr : InvalidClient;
    struct object *more = status ? NULL : realloc(objects, (object_count + 1) * sizeof *objects);
    if (more) {
        objects = more;
        struct cf_dict *p = d_CFDictionaryCreateMutable(NULL, 0, &d_kCFTypeDictionaryKeyCallBacks, &d_kCFTypeDictionaryValueCallBacks);
        if (name) d_CFDictionarySetValue(p, d_kMIDIPropertyName, name);
        objects[object_count] = (struct object){.kind = kind, .client = client, .read = read, .context = context, .unique = (int32_t)object_count + 1000, .properties = p};
        *out = ++object_count;
        if (kind >= SOURCE) changed(*out, kind, true);
    } else if (!status) {
        status = memFullErr;
    }
    pthread_mutex_unlock(&lock);
    return status;
}
static OSStatus dispose(MIDIRef ref, enum kind a, enum kind b, OSStatus missing) {
    pthread_mutex_lock(&lock);
    struct object *o = object(ref, a);
    if (!o) o = object(ref, b);
    if (o) {
        for (uint32_t i = 0; i < object_count; i++) {
            struct object *each = &objects[i];
            if (each != o && !(o->kind == CLIENT && each->client == ref && each->kind != FREE)) continue;
            for (size_t c = 0; c < connection_count;)
                if (connections[c].port == i + 1 || connections[c].source == i + 1) connections[c] = connections[--connection_count];
                else c++;
            if (each == o) continue;
            enum kind was = each->kind;
            d_CFRelease(each->properties);
            if (each->receive) dx_block_release(each->receive);
            *each = (struct object){0};
            if (was >= SOURCE) changed(i + 1, was, false);
        }
        enum kind was = o->kind;
        d_CFRelease(o->properties);
        if (o->receive) dx_block_release(o->receive);
        if (o->loop) d_CFRelease(o->loop);
        *o = (struct object){0};
        if (was >= SOURCE) changed(ref, was, false);
    }
    pthread_mutex_unlock(&lock);
    return o ? noErr : missing;
}

/* ---- clients, ports and endpoints ---- */

static OSStatus d_MIDIClientCreate(const struct cf_string *name, notify_proc notify, void *context, MIDIRef *out) {
    OSStatus status = create(CLIENT, 0, name, NULL, context, out);
    if (status || !notify) return status;
    void *(*current)(void) = cf_foundation_function("_CFRunLoopGetCurrent");
    void *loop = d_CFRetain(current());
    pthread_mutex_lock(&lock);
    objects[*out - 1].loop = loop;
    objects[*out - 1].notify = notify;
    pthread_mutex_unlock(&lock);
    return status;
}
DX_FN(MIDIClientCreate);
static OSStatus d_MIDIClientDispose(MIDIRef c) { return dispose(c, CLIENT, CLIENT, InvalidClient); }
DX_FN(MIDIClientDispose);
static OSStatus d_MIDIInputPortCreate(MIDIRef c, const struct cf_string *name, read_proc read, void *context, MIDIRef *out) {
    return create(INPUT, c, name, read, context, out);
}
DX_FN(MIDIInputPortCreate);
static OSStatus d_MIDIOutputPortCreate(MIDIRef c, const struct cf_string *name, MIDIRef *out) { return create(OUTPUT, c, name, NULL, NULL, out); }
DX_FN(MIDIOutputPortCreate);
static OSStatus d_MIDIPortDispose(MIDIRef p) { return dispose(p, INPUT, OUTPUT, InvalidPort); }
DX_FN(MIDIPortDispose);
static OSStatus d_MIDISourceCreate(MIDIRef c, const struct cf_string *name, MIDIRef *out) { return create(SOURCE, c, name, NULL, NULL, out); }
DX_FN(MIDISourceCreate);
static OSStatus d_MIDIDestinationCreate(MIDIRef c, const struct cf_string *name, read_proc read, void *context, MIDIRef *out) {
    return create(DESTINATION, c, name, read, context, out);
}
DX_FN(MIDIDestinationCreate);
/* The ones that speak a protocol take event lists, in a block. */
static OSStatus create_with(enum kind kind, MIDIRef c, const struct cf_string *name, int32_t protocol, MIDIRef *out, const void *block) {
    if ((protocol != MIDI_1_UP && protocol != MIDI_2_0) || (kind != SOURCE && !block)) return paramErr;
    void *copy = block ? dx_block_copy(block) : NULL;
    OSStatus status = create(kind, c, name, NULL, NULL, out);
    if (status) {
        if (copy) dx_block_release(copy);
        return status;
    }
    pthread_mutex_lock(&lock);
    objects[*out - 1].receive = copy;
    objects[*out - 1].protocol = protocol;
    pthread_mutex_unlock(&lock);
    return status;
}
static OSStatus d_MIDIInputPortCreateWithProtocol(MIDIRef c, const struct cf_string *name, int32_t protocol, MIDIRef *out, const void *block) {
    return create_with(INPUT, c, name, protocol, out, block);
}
DX_FN(MIDIInputPortCreateWithProtocol);
static OSStatus d_MIDIDestinationCreateWithProtocol(MIDIRef c, const struct cf_string *name, int32_t protocol, MIDIRef *out, const void *block) {
    return create_with(DESTINATION, c, name, protocol, out, block);
}
DX_FN(MIDIDestinationCreateWithProtocol);
static OSStatus d_MIDISourceCreateWithProtocol(MIDIRef c, const struct cf_string *name, int32_t protocol, MIDIRef *out) {
    return create_with(SOURCE, c, name, protocol, out, NULL);
}
DX_FN(MIDISourceCreateWithProtocol);
static OSStatus d_MIDIEndpointDispose(MIDIRef e) { return dispose(e, SOURCE, DESTINATION, UnknownEndpoint); }
DX_FN(MIDIEndpointDispose);

static OSStatus d_MIDIPortConnectSource(MIDIRef port, MIDIRef source, void *context) {
    pthread_mutex_lock(&lock);
    OSStatus status = !object(port, INPUT) ? InvalidPort : !object(source, SOURCE) ? UnknownEndpoint : noErr;
    struct connection *more = status ? NULL : realloc(connections, (connection_count + 1) * sizeof *connections);
    if (more) {
        connections = more;
        connections[connection_count++] = (struct connection){port, source, context};
    } else if (!status) {
        status = memFullErr;
    }
    pthread_mutex_unlock(&lock);
    return status;
}
DX_FN(MIDIPortConnectSource);
static OSStatus d_MIDIPortDisconnectSource(MIDIRef port, MIDIRef source) {
    OSStatus status = NoConnection;
    pthread_mutex_lock(&lock);
    for (size_t c = 0; c < connection_count;)
        if (connections[c].port == port && connections[c].source == source) {
            connections[c] = connections[--connection_count];
            status = noErr;
        } else c++;
    pthread_mutex_unlock(&lock);
    return status;
}
DX_FN(MIDIPortDisconnectSource);

/* ---- what there is ---- */

static unsigned long count_of(enum kind kind) {
    unsigned long n = 0;
    pthread_mutex_lock(&lock);
    for (uint32_t i = 0; i < object_count; i++) n += objects[i].kind == kind;
    pthread_mutex_unlock(&lock);
    return n;
}
static MIDIRef nth(enum kind kind, unsigned long at) {
    MIDIRef found = 0;
    pthread_mutex_lock(&lock);
    for (uint32_t i = 0; !found && i < object_count; i++)
        if (objects[i].kind == kind && !at--) found = i + 1;
    pthread_mutex_unlock(&lock);
    return found;
}
static unsigned long d_MIDIGetNumberOfSources(void) { return count_of(SOURCE); }
DX_FN(MIDIGetNumberOfSources);
static MIDIRef d_MIDIGetSource(unsigned long i) { return nth(SOURCE, i); }
DX_FN(MIDIGetSource);
static unsigned long d_MIDIGetNumberOfDestinations(void) { return count_of(DESTINATION); }
DX_FN(MIDIGetNumberOfDestinations);
static MIDIRef d_MIDIGetDestination(unsigned long i) { return nth(DESTINATION, i); }
DX_FN(MIDIGetDestination);
static unsigned long none(void) { return 0; }
DX_EXPORT("_MIDIGetNumberOfDevices", none);
DX_EXPORT("_MIDIGetNumberOfExternalDevices", none);
DX_EXPORT("_MIDIDeviceGetNumberOfEntities", none);
DX_EXPORT("_MIDIEntityGetNumberOfSources", none);
DX_EXPORT("_MIDIEntityGetNumberOfDestinations", none);
static MIDIRef no_object(void) { return 0; }
DX_EXPORT("_MIDIGetDevice", no_object);
DX_EXPORT("_MIDIGetExternalDevice", no_object);
DX_EXPORT("_MIDIDeviceGetEntity", no_object);
DX_EXPORT("_MIDIEntityGetSource", no_object);
DX_EXPORT("_MIDIEntityGetDestination", no_object);
/* An endpoint a program made belongs to no entity, nor an entity to a device. */
static OSStatus no_owner(MIDIRef ref, MIDIRef *out) {
    (void)ref;
    if (out) *out = 0;
    return ObjectNotFound;
}
DX_EXPORT("_MIDIEndpointGetEntity", no_owner);
DX_EXPORT("_MIDIEntityGetDevice", no_owner);

static OSStatus d_MIDIObjectFindByUniqueID(int32_t unique, MIDIRef *out, int32_t *type) {
    if (out) *out = 0;
    if (type) *type = -1;
    OSStatus status = ObjectNotFound;
    pthread_mutex_lock(&lock);
    for (uint32_t i = 0; status && i < object_count; i++) {
        if (objects[i].kind < SOURCE || objects[i].unique != unique) continue;
        if (out) *out = i + 1;
        if (type) *type = objects[i].kind == SOURCE ? 2 : 3;
        status = noErr;
    }
    pthread_mutex_unlock(&lock);
    return status;
}
DX_FN(MIDIObjectFindByUniqueID);

/* A retained property value of the CF type asked for. */
static OSStatus copy_property(MIDIRef ref, const struct cf_string *key, CFTypeID type, const void **out) {
    if (!key || !out) return paramErr;
    *out = NULL;
    pthread_mutex_lock(&lock);
    struct object *o = object(ref, FREE);
    const void *v = o ? d_CFDictionaryGetValue(o->properties, key) : NULL;
    if (o && !v && d_CFEqual(key, d_kMIDIPropertyDisplayName)) v = d_CFDictionaryGetValue(o->properties, d_kMIDIPropertyName);
    if (v && d_CFGetTypeID(v) == type) *out = d_CFRetain(v);
    pthread_mutex_unlock(&lock);
    return !o ? ObjectNotFound : *out ? noErr : UnknownProperty;
}
static OSStatus d_MIDIObjectGetStringProperty(MIDIRef o, const struct cf_string *key, const void **out) { return copy_property(o, key, CF_STRING, out); }
DX_FN(MIDIObjectGetStringProperty);
static OSStatus d_MIDIObjectGetDataProperty(MIDIRef o, const struct cf_string *key, const void **out) { return copy_property(o, key, CF_DATA, out); }
DX_FN(MIDIObjectGetDataProperty);
static OSStatus d_MIDIObjectGetIntegerProperty(MIDIRef ref, const struct cf_string *key, int32_t *out) {
    if (!key || !out) return paramErr;
    if (d_CFEqual(key, d_kMIDIPropertyUniqueID)) {
        pthread_mutex_lock(&lock);
        struct object *o = object(ref, FREE);
        if (o) *out = o->unique;
        pthread_mutex_unlock(&lock);
        return o ? noErr : ObjectNotFound;
    }
    const void *number;
    OSStatus status = copy_property(ref, key, CF_NUMBER, &number);
    if (!status) d_CFNumberGetValue(number, 3 /* SInt32 */, out);
    d_CFRelease(number);
    return status;
}
DX_FN(MIDIObjectGetIntegerProperty);
static OSStatus set_property(MIDIRef ref, const struct cf_string *key, const void *value) {
    if (!key || !value) return paramErr;
    pthread_mutex_lock(&lock);
    struct object *o = object(ref, FREE);
    if (o) d_CFDictionarySetValue(o->properties, key, value);
    pthread_mutex_unlock(&lock);
    return o ? noErr : ObjectNotFound;
}
DX_EXPORT("_MIDIObjectSetStringProperty", set_property);
DX_EXPORT("_MIDIObjectSetDataProperty", set_property);
static OSStatus d_MIDIObjectSetIntegerProperty(MIDIRef ref, const struct cf_string *key, int32_t v) {
    if (key && d_CFEqual(key, d_kMIDIPropertyUniqueID)) {
        pthread_mutex_lock(&lock);
        struct object *o = object(ref, FREE);
        if (o) o->unique = v;
        pthread_mutex_unlock(&lock);
        return o ? noErr : ObjectNotFound;
    }
    const void *number = d_CFNumberCreate(NULL, 3, &v);
    OSStatus status = set_property(ref, key, number);
    d_CFRelease(number);
    return status;
}
DX_FN(MIDIObjectSetIntegerProperty);

/* ---- packets ---- */

static struct packet *d_MIDIPacketListInit(struct packet_list *list) {
    list->count = 0;
    return list->packet;
}
DX_FN(MIDIPacketListInit);
/* Add bytes at `at` (what the last call returned), joining the packet before
 * when the time is the same and neither is system exclusive. */
static struct packet *d_MIDIPacketListAdd(struct packet_list *list, unsigned long size, struct packet *at, uint64_t time, unsigned long n,
                                          const uint8_t *bytes) {
    enum { HEAD = offsetof(struct packet, data) };
    if (!list || !at || n > 65535) return NULL;
    uint8_t *end = (uint8_t *)list + size;
    if (list->count && at->time == time && at->length + n <= 65535 && n && bytes[0] != 0xf0 && at->length && at->data[0] != 0xf0) {
        if (at->data + at->length + n > end) return NULL;
        memcpy(at->data + at->length, bytes, n);
        at->length = (uint16_t)(at->length + n);
        return at;
    }
    if (list->count) at = (struct packet *)(at->data + at->length);
    if ((uint8_t *)at + HEAD + n > end) return NULL;
    at->time = time;
    at->length = (uint16_t)n;
    if (n) memcpy(at->data, bytes, n);
    list->count++;
    return at;
}
DX_FN(MIDIPacketListAdd);

/* Who a message goes to, as it was while the lock was held. */
struct reader { read_proc read; struct dx_block *receive; int protocol; void *context, *connection; };
static struct reader reader_of(const struct object *o, void *connection) {
    return (struct reader){o->read, o->receive ? dx_block_copy(o->receive) : NULL, o->protocol, o->context, connection};
}
/* A list of bytes or of events, each reader's as it takes them. */
static OSStatus deliver(struct reader *to, size_t n, const struct packet_list *bytes, const struct event_list *events) {
    OSStatus status = noErr;
    for (size_t i = 0; i < n; i++) {
        struct packet_list *b = NULL;
        struct event_list *e = NULL;
        if (to[i].receive) {
            const struct event_list *list = events;
            if (!events || events->protocol != to[i].protocol) {
                if (events) b = midi_bytes_of(events);
                list = e = events && !b ? NULL : midi_events_of(events ? b : bytes, to[i].protocol);
            }
            if (!list) status = memFullErr;
            else if (list->count) to[i].receive->invoke(to[i].receive, list, to[i].connection);
            dx_block_release(to[i].receive);
        } else if (to[i].read) {
            const struct packet_list *list = bytes ? bytes : (b = midi_bytes_of(events));
            if (!list) status = memFullErr;
            else if (list->count || bytes) to[i].read(list, to[i].context, to[i].connection);
        }
        free(b);
        free(e);
    }
    return status;
}
static OSStatus transmit(MIDIRef port, MIDIRef destination, const struct packet_list *bytes, const struct event_list *events) {
    if (!bytes && !events) return paramErr;
    struct reader to = {0};
    pthread_mutex_lock(&lock);
    struct object *o = object(destination, DESTINATION);
    OSStatus status = !object(port, OUTPUT) ? InvalidPort : o ? noErr : object(destination, SOURCE) ? WrongEndpointType : UnknownEndpoint;
    if (!status) to = reader_of(o, NULL);
    pthread_mutex_unlock(&lock);
    return status ? status : deliver(&to, 1, bytes, events);
}
static OSStatus received(MIDIRef source, const struct packet_list *bytes, const struct event_list *events) {
    if (!bytes && !events) return paramErr;
    struct reader *to;
    size_t n = 0;
    pthread_mutex_lock(&lock);
    bool known = object(source, SOURCE);
    to = known && connection_count ? malloc(connection_count * sizeof *to) : NULL;
    if (known && connection_count && !to) {
        pthread_mutex_unlock(&lock);
        return memFullErr;
    }
    for (size_t c = 0; known && c < connection_count; c++)
        if (connections[c].source == source) to[n++] = reader_of(&objects[connections[c].port - 1], connections[c].context);
    pthread_mutex_unlock(&lock);
    OSStatus status = deliver(to, n, bytes, events);
    free(to);
    return known ? status : UnknownEndpoint;
}
static OSStatus d_MIDISend(MIDIRef port, MIDIRef destination, const struct packet_list *list) { return transmit(port, destination, list, NULL); }
DX_FN(MIDISend);
static OSStatus d_MIDISendEventList(MIDIRef port, MIDIRef destination, const struct event_list *list) { return transmit(port, destination, NULL, list); }
DX_FN(MIDISendEventList);
static OSStatus d_MIDIReceived(MIDIRef source, const struct packet_list *list) { return received(source, list, NULL); }
DX_FN(MIDIReceived);
static OSStatus d_MIDIReceivedEventList(MIDIRef source, const struct event_list *list) { return received(source, NULL, list); }
DX_FN(MIDIReceivedEventList);
static OSStatus d_MIDIFlushOutput(MIDIRef destination) { (void)destination; return noErr; } /* nothing waits to be sent */
DX_FN(MIDIFlushOutput);
static OSStatus d_MIDIRestart(void) { return noErr; }
DX_FN(MIDIRestart);
