/* Layers between processes. macOS has them meet in the window server; here the
 * two processes talk to each other. A context's id is a bootstrap name. A
 * host looks it up and sends its own port; the context answers with its layer
 * tree, a message that carries rights to the surfaces the layers show, and
 * again for each change. A host says when it has put a tree in place, and only
 * then gets the next one, always the newest: one that is slow misses frames
 * and nobody waits for it.
 *
 * Until a host has said so, the surfaces of the tree on its way count as in
 * use, so the program does not draw into them; from then on the host's own
 * layers see to that. */
#import "CALayerLink.h"
#import "CALayerTree.h"
#include <dispatch/dispatch.h>
#include <stdio.h>
#include <stdlib.h>

extern uint32_t mach_task_self_, bootstrap_port;
extern int bootstrap_check_in(uint32_t, const char *, uint32_t *), bootstrap_look_up(uint32_t, const char *, uint32_t *);
extern int mach_port_allocate(uint32_t, uint32_t, uint32_t *), mach_port_mod_refs(uint32_t, uint32_t, uint32_t, int);
extern int mach_port_deallocate(uint32_t, uint32_t), mach_msg(void *, int, uint32_t, uint32_t, uint32_t, uint32_t, uint32_t);
extern int mach_vm_deallocate(uint32_t, uint64_t, uint64_t);
extern uint32_t IOSurfaceCreateMachPort(void *);
extern void *IOSurfaceLookupFromMachPort(uint32_t);
extern const struct dispatch_source_type_s _dispatch_source_type_mach_recv, _dispatch_source_type_mach_send;
@interface NSObject (BNSurfaceUse)
- (void)incrementUseCount;
- (void)decrementUseCount;
@end

enum { SEND = 1, RECEIVE = 2, SEND_TIMEOUT = 0x10, RECEIVE_TIMEOUT = 0x100, COPY_SEND = 19, MAKE_SEND = 20, COMPLEX = (int)0x80000000,
       RIGHT_RECEIVE = 1, OUT_OF_LINE = 1, OUT_OF_LINE_PORTS = 2, SEND_DEAD = 1 };
enum { TREE = 0x6c617972, SHOWN = 0x6c617973 };
#pragma pack(push, 4)
struct header { uint32_t bits, size, remote, local, voucher; int32_t id; };
struct memory { uint64_t address; uint8_t deallocate, copy, extra, type; uint32_t size; };
struct tree_message { /* context to host */
    struct header h;
    uint32_t parts;
    struct memory layers, surfaces;
    uint64_t version;
};
struct shown_message { /* host to context: its port, and the version it shows, 0 for none yet */
    struct header h;
    uint64_t version;
};
#pragma pack(pop)
union received { struct header h; struct tree_message tree; struct shown_message shown; uint8_t room[256]; };

/* Everything but the trees themselves happens on this queue. */
static dispatch_queue_t queue(void) {
    static dispatch_queue_t q;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ q = dispatch_queue_create("QuartzCore.layers", DISPATCH_QUEUE_SERIAL); });
    return q;
}
static void name_of(uint32_t contextId, char out[40]) { snprintf(out, 40, "bitten.CAContext.%08x", contextId); }
static BOOL take(uint32_t port, union received *m) {
    return mach_msg(m, RECEIVE | RECEIVE_TIMEOUT, 0, sizeof *m, port, 0, 0) == 0;
}
/* Rights and memory in a message nobody wants, and what is left of one that was used. */
static void discard(union received *m) {
    if (m->h.remote) mach_port_deallocate(mach_task_self_, m->h.remote);
    if (!(m->h.bits & (uint32_t)COMPLEX) || m->h.id != TREE || m->h.size < sizeof m->tree || m->tree.parts != 2) return;
    const uint32_t *ports = (const uint32_t *)m->tree.surfaces.address;
    if (m->tree.surfaces.type == OUT_OF_LINE_PORTS && ports) {
        for (uint32_t i = 0; i < m->tree.surfaces.size; i++)
            if (ports[i]) mach_port_deallocate(mach_task_self_, ports[i]);
        mach_vm_deallocate(mach_task_self_, m->tree.surfaces.address, m->tree.surfaces.size * sizeof *ports);
    }
    if (m->tree.layers.type == OUT_OF_LINE && m->tree.layers.address)
        mach_vm_deallocate(mach_task_self_, m->tree.layers.address, m->tree.layers.size);
}
/* Calls back on the queue for messages, or with a send right for the death of its port. */
static dispatch_source_t watch(uint32_t port, BOOL messages, dispatch_block_t handler, dispatch_block_t cancelled) {
    dispatch_source_t s = messages ? dispatch_source_create(&_dispatch_source_type_mach_recv, port, 0, queue())
                                   : dispatch_source_create(&_dispatch_source_type_mach_send, port, SEND_DEAD, queue());
    dispatch_source_set_event_handler(s, handler);
    dispatch_source_set_cancel_handler(s, cancelled);
    dispatch_resume(s);
    return s;
}

/* ---- the context's end ---- */

@interface BNLayerViewer : NSObject { /* a process that shows the context */
  @public
    uint32_t port;
    uint64_t sent;     /* the version it was sent last */
    NSArray *carried;  /* the surfaces of a tree it has not put in place yet, or nil */
    dispatch_source_t death;
}
@end
@implementation BNLayerViewer
- (void)carry:(NSArray *)surfaces {
    for (id s in surfaces) [s incrementUseCount];
    for (id s in carried) [s decrementUseCount];
    carried = surfaces;
}
- (void)dealloc { [self carry:nil]; }
@end

@implementation BNLayerSource {
    dispatch_source_t _messages;
    NSMutableDictionary<NSNumber *, BNLayerViewer *> *_viewers; /* by port */
    NSData *_tree;
    NSArray *_surfaces;
    uint64_t _version;
}
- (instancetype)init {
    if (!(self = [super init])) return nil;
    _viewers = [NSMutableDictionary dictionary];
    _tree = [NSData data];
    _version = 1;
    uint32_t port = 0;
    for (int tries = 0; tries < 16 && !port; tries++) { /* a name in use is another context's id */
        while (!(_contextId = arc4random())) {}
        char name[40];
        name_of(_contextId, name);
        if (bootstrap_check_in(bootstrap_port, name, &port)) port = 0;
    }
    if (!port) return self; /* only this process can host it */
    __weak BNLayerSource *weak = self;
    _messages = watch(port, YES, ^{
        union received m;
        while (take(port, &m)) {
            if (m.h.id == SHOWN && m.h.size == sizeof m.shown && m.h.remote) [weak _viewer:m.h.remote shows:m.shown.version];
            discard(&m);
        }
    }, ^{ mach_port_mod_refs(mach_task_self_, port, RIGHT_RECEIVE, -1); });
    return self;
}
- (void)dealloc {
    if (_messages) dispatch_source_cancel(_messages); /* and with the port gone, hosts are empty */
    for (BNLayerViewer *v in _viewers.allValues) dispatch_source_cancel(v->death);
}
- (void)_viewer:(uint32_t)port shows:(uint64_t)version {
    BNLayerViewer *v = _viewers[@(port)];
    if (!v) {
        if (mach_port_mod_refs(mach_task_self_, port, 0, 1)) return; /* it has died since */
        v = [BNLayerViewer new];
        v->port = port;
        __weak BNLayerSource *weak = self;
        v->death = watch(port, NO, ^{ [weak _forget:port]; }, ^{ mach_port_deallocate(mach_task_self_, port); });
        _viewers[@(port)] = v;
    } else if (version != v->sent) return;
    [v carry:nil];
    [self _send:v];
}
- (void)_forget:(uint32_t)port {
    BNLayerViewer *v = _viewers[@(port)];
    if (!v) return;
    dispatch_source_cancel(v->death);
    [_viewers removeObjectForKey:@(port)];
}
- (void)_send:(BNLayerViewer *)v {
    if (v->carried || v->sent == _version) return;
    uint32_t ports[BN_MAX_SURFACES], n = 0;
    for (id s in _surfaces) ports[n++] = IOSurfaceCreateMachPort((__bridge void *)s);
    struct tree_message m = {
        .h = {(uint32_t)COMPLEX | COPY_SEND, sizeof m, v->port, 0, 0, TREE}, .parts = 2,
        .layers = {(uint64_t)_tree.bytes, 0, 0, 0, OUT_OF_LINE, (uint32_t)_tree.length},
        .surfaces = {(uint64_t)ports, 0, 0, COPY_SEND, OUT_OF_LINE_PORTS, n}, .version = _version,
    };
    if (mach_msg(&m, SEND | SEND_TIMEOUT, sizeof m, 0, 0, 0, 0) == 0) {
        v->sent = _version;
        [v carry:_surfaces ?: @[]];
    }
    while (n) mach_port_deallocate(mach_task_self_, ports[--n]);
}
- (void)publish:(CALayer *)root {
    if (!_messages) return;
    NSMutableArray *surfaces = [NSMutableArray array];
    NSData *tree = bn_layers_out(root, surfaces);
    dispatch_async(queue(), ^{
        self->_tree = tree;
        self->_surfaces = surfaces;
        self->_version++;
        for (BNLayerViewer *v in self->_viewers.allValues) [self _send:v];
    });
}
@end

/* ---- the host's end ---- */

@implementation BNRemoteLayers {
    uint32_t _context, _port; /* where the context listens, and this end */
    dispatch_source_t _messages, _death;
    NSHashTable<CALayer *> *_hosts;
    CALayer *_layer;
    /* what has arrived and is not in place yet */
    CALayer *_newLayer;
    uint64_t _newVersion;
    BOOL _arrived, _dead, _waited;
    dispatch_semaphore_t _first;
}
+ (instancetype)layersOfContext:(uint32_t)contextId {
    static NSMapTable<NSNumber *, BNRemoteLayers *> *known;
    @synchronized(self) {
        if (!known) known = [NSMapTable strongToWeakObjectsMapTable];
        BNRemoteLayers *r = [known objectForKey:@(contextId)];
        if (r && !r->_dead) return r;
        r = [[self alloc] _initWithContext:contextId];
        if (r) [known setObject:r forKey:@(contextId)];
        return r;
    }
}
- (instancetype)_initWithContext:(uint32_t)contextId {
    if (!(self = [super init])) return nil;
    char name[40];
    name_of(contextId, name);
    uint32_t context = 0, port = 0;
    if (bootstrap_look_up(bootstrap_port, name, &context)) return nil;
    if (mach_port_allocate(mach_task_self_, RIGHT_RECEIVE, &port)) {
        mach_port_deallocate(mach_task_self_, context);
        return nil;
    }
    _context = context;
    _port = port;
    _hosts = [NSHashTable weakObjectsHashTable];
    _first = dispatch_semaphore_create(0);
    __weak BNRemoteLayers *weak = self;
    _messages = watch(port, YES, ^{ [weak _receive]; }, ^{ mach_port_mod_refs(mach_task_self_, port, RIGHT_RECEIVE, -1); });
    _death = watch(context, NO, ^{
        [weak _receive]; /* what it still sent */
        [weak _arrived:nil version:0];
    }, ^{ mach_port_deallocate(mach_task_self_, context); });
    [self _tellShown:0];
    return self;
}
- (void)dealloc {
    if (!_messages) return;
    dispatch_source_cancel(_messages);
    dispatch_source_cancel(_death);
}
- (void)_tellShown:(uint64_t)version {
    struct shown_message m = {.h = {COPY_SEND | MAKE_SEND << 8, sizeof m, _context, _port, 0, SHOWN}, .version = version};
    mach_msg(&m, SEND | SEND_TIMEOUT, sizeof m, 0, 0, 1000, 0);
}
- (void)_receive {
    union received m;
    while (take(_port, &m)) {
        if (m.h.id == TREE && m.h.size == sizeof m.tree && m.tree.parts == 2 && m.tree.layers.type == OUT_OF_LINE &&
            m.tree.surfaces.type == OUT_OF_LINE_PORTS) {
            NSData *data = [NSData dataWithBytes:(const void *)m.tree.layers.address length:m.tree.layers.size];
            NSMutableArray *surfaces = [NSMutableArray array];
            const uint32_t *ports = (const uint32_t *)m.tree.surfaces.address;
            for (uint32_t i = 0; ports && i < m.tree.surfaces.size; i++)
                [surfaces addObject:(__bridge_transfer id)IOSurfaceLookupFromMachPort(ports[i]) ?: [NSNull null]];
            [self _arrived:bn_layers_in(data, surfaces) version:m.tree.version];
        }
        discard(&m);
    }
}
- (void)_arrived:(CALayer *)layer version:(uint64_t)version { /* version 0: the context has gone */
    @synchronized(self) {
        if (_dead) return;
        _newLayer = layer;
        _newVersion = version;
        _arrived = YES;
        _dead = !version;
    }
    dispatch_semaphore_signal(_first);
    dispatch_async(dispatch_get_main_queue(), ^{
        if (![self _putInPlace]) return;
        for (CALayer *host in self->_hosts.allObjects) [host _bn_changed];
    });
}
- (BOOL)_putInPlace {
    CALayer *before = _layer;
    uint64_t version;
    @synchronized(self) {
        if (!_arrived) return NO;
        _arrived = NO;
        _layer = _newLayer; /* its surfaces are in use before the last ones are not */
        _newLayer = nil;
        version = _newVersion;
    }
    before = nil;
    if (version) [self _tellShown:version];
    return YES;
}
- (void)addHost:(CALayer *)host { [_hosts addObject:host]; }
/* The window server has a context's layers before anyone can host them. Here
 * the first take a moment, and a new host is not drawn empty for it. */
- (CALayer *)layer {
    if (!_waited) {
        _waited = YES;
        dispatch_semaphore_wait(_first, dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC));
        [self _putInPlace];
    }
    return _layer;
}
@end
