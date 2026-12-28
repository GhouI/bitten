/* The sockets of NSConnection: the frames, and the one thread that accepts
 * and reads all connections. */
#import "NSConnectionInternal.h"
#include <pthread.h>
#include <fcntl.h>
#include <sys/socket.h>
#include <poll.h>
#include <signal.h>

static int wake_pipe[2] = {-1, -1};
static uint64_t next_order = 1;

static void drop_front(NSMutableData *data, size_t n) {
    size_t left = data.length - n;
    memmove(data.mutableBytes, (const char *)data.bytes + n, left);
    data.length = left;
}

void BNWakeConnectionIO(void) {
    char c = 0;
    if (wake_pipe[1] >= 0) (void)!write(wake_pipe[1], &c, 1);
}

/* ---- frames ----------------------------------------------------------------------- */

NSPortCoder *BNBeginFrame(NSConnection *connection, uint8_t kind) {
    NSPortCoder *coder = [[NSPortCoder alloc] _bn_initWriting:connection];
    [coder _bn_putBytes:"\0\0\0\0" length:4];
    [coder _bn_putByte:kind];
    return coder;
}
NSData *BNEndFrame(NSPortCoder *coder) {
    NSMutableData *data = [coder _bn_data];
    if (data.length - 4 > MAX_FRAME)
        [NSException raise:NSPortSendException format:@"message of %lu bytes is too long", (unsigned long)data.length];
    uint32_t length = (uint32_t)(data.length - 4);
    memcpy(data.mutableBytes, &length, 4);
    return data;
}

/* ---- the reading thread ------------------------------------------------------------ */

/* Lets go of what the peer released. An object the peer just returned to us
 * may be released right behind the message that brings it, so this waits
 * until every message before it has been read. */
static void let_go(NSConnection *c) {
    NSMutableArray *objects = [NSMutableArray array];
    NSRunLoop *loop = nil;
    BNLockConnections();
    if (!c->_unread) {
        for (NSArray<NSNumber *> *r in c->_released) {
            uint64_t held = c->_exported[r[0]].unsignedLongLongValue, count = r[1].unsignedLongLongValue;
            if (!held) continue;
            if (count < held) {
                c->_exported[r[0]] = @(held - count);
                continue;
            }
            [c->_exported removeObjectForKey:r[0]];
            BNExport *e = BNExports[r[0]];
            if (!e || --e->holds) continue;
            [objects addObject:e->object];
            [BNExportNumbers removeObjectForKey:e->object];
            [BNExports removeObjectForKey:r[0]];
        }
        [c->_released removeAllObjects];
        loop = c->_loops.firstObject;
    }
    BNUnlockConnections();
    /* The program's objects die on the program's thread. */
    if (objects.count) [loop ?: [NSRunLoop mainRunLoop] performBlock:^{ [objects removeAllObjects]; }];
}

@implementation BNIncoming
- (void)done {
    NSConnection *c = unread;
    if (!c) return;
    unread = nil;
    BNLockConnections();
    BOOL last = --c->_unread == 0 && c->_released.count;
    BNUnlockConnections();
    if (last) let_go(c);
}
- (void)dealloc { [self done]; }
@end

/* A frame with objects in it. The connections are locked. */
static BNIncoming *unread_frame(NSConnection *c, NSData *data) {
    BNIncoming *m = [BNIncoming new];
    m->data = data;
    m->unread = c;
    c->_unread++;
    return m;
}

/* Queues for the connection's run loops. The connections are locked. */
static void enqueue(NSConnection *c, NSData *data) {
    BNIncoming *m = data ? unread_frame(c, data) : [BNIncoming new];
    m->order = next_order++;
    [c->_incoming addObject:m];
    pthread_cond_broadcast(&BNConnectionsChanged);
}
void BNWakeConnectionLoops(NSConnection *c) {
    NSArray *loops;
    BNLockConnections();
    loops = [c->_loops copy];
    BNUnlockConnections();
    for (NSRunLoop *loop in loops) [loop _bn_wake];
}

static void take_frame(NSConnection *c, const uint8_t *bytes, size_t length) {
    if (!length) return;
    NSData *data = [NSData dataWithBytes:bytes length:length];
    uint64_t a, b;
    switch (bytes[0]) {
    case FRAME_REQUEST:
        BNLockConnections();
        c->_requestsReceived++;
        enqueue(c, data);
        BNUnlockConnections();
        BNWakeConnectionLoops(c);
        break;
    case FRAME_REPLY:
        if (length < 9) return;
        memcpy(&a, bytes + 1, 8);
        BNLockConnections();
        if ([c->_awaited containsObject:@(a)]) { /* else the caller gave up */
            c->_repliesReceived++;
            c->_replies[@(a)] = unread_frame(c, data);
            pthread_cond_broadcast(&BNConnectionsChanged);
        }
        BNUnlockConnections();
        break;
    case FRAME_RELEASE:
        if (length < 17) return;
        memcpy(&a, bytes + 1, 8);
        memcpy(&b, bytes + 9, 8);
        BNLockConnections();
        [c->_released addObject:@[@(a), @(b)]];
        BNUnlockConnections();
        let_go(c);
        break;
    case FRAME_RETAIN:
        if (length < 9) return;
        memcpy(&a, bytes + 1, 8);
        BNLockConnections();
        if (BNExports[@(a)]) {
            uint64_t held = c->_exported[@(a)].unsignedLongLongValue;
            if (!held) BNExports[@(a)]->holds++;
            c->_exported[@(a)] = @(held + 1);
        }
        BNUnlockConnections();
        break;
    }
}

static void socket_closed(NSConnection *c) {
    pthread_mutex_lock(&c->_outLock);
    if (c->_fd >= 0) close(c->_fd);
    c->_fd = -1;
    c->_backlog = nil;
    pthread_mutex_unlock(&c->_outLock);
    BNLockConnections();
    BOOL news = !atomic_exchange(&c->_dead, YES) && c->_valid;
    if (news) enqueue(c, nil);
    if (!c->_valid) [BNConnections removeObjectIdenticalTo:c];
    pthread_cond_broadcast(&BNConnectionsChanged);
    BNUnlockConnections();
    if (news) BNWakeConnectionLoops(c);
}

/* Reads what the socket has and takes the whole frames. */
static void read_socket(NSConnection *c) {
    uint8_t buffer[65536];
    for (;;) {
        ssize_t n = recv(c->_fd, buffer, sizeof buffer, 0);
        if (n < 0 && errno == EINTR) continue;
        if (n < 0 && errno == EAGAIN) return;
        if (n <= 0) {
            socket_closed(c);
            return;
        }
        [c->_input appendBytes:buffer length:(size_t)n];
        const uint8_t *p = c->_input.bytes;
        size_t have = c->_input.length, at = 0;
        while (have - at >= 4) {
            uint32_t length;
            memcpy(&length, p + at, 4);
            if (length > MAX_FRAME) {
                socket_closed(c);
                return;
            }
            if (have - at - 4 < length) break;
            take_frame(c, p + at + 4, length);
            at += 4 + (size_t)length;
        }
        if (at) drop_front(c->_input, at);
        if ((size_t)n < sizeof buffer) return;
    }
}

static void flush_backlog(NSConnection *c) {
    pthread_mutex_lock(&c->_outLock);
    while (c->_fd >= 0 && c->_backlog.length) {
        ssize_t n = send(c->_fd, c->_backlog.bytes, c->_backlog.length, 0);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) break; /* full, or gone: reading finds out */
        drop_front(c->_backlog, (size_t)n);
    }
    pthread_mutex_unlock(&c->_outLock);
    BNLockConnections();
    pthread_cond_broadcast(&BNConnectionsChanged);
    BNUnlockConnections();
}

void BNPrepareSocket(int fd) {
    int one = 1;
    fcntl(fd, F_SETFD, FD_CLOEXEC);
    fcntl(fd, F_SETFL, O_NONBLOCK);
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof one);
}

/* A client's first frame names the port it wants. The connection made for
 * it starts out like the one serving that port. */
static NSConnection *accept_client(int fd, const uint8_t *bytes, size_t length) {
    if (length < 1 + 8 + 8 || bytes[0] != FRAME_HELLO) return nil;
    uint64_t wanted, number;
    memcpy(&wanted, bytes + 1, 8);
    memcpy(&number, bytes + 9, 8);
    NSString *address = [[NSString alloc] initWithBytes:bytes + 17 length:length - 17 encoding:NSUTF8StringEncoding];
    NSPort *peer = address.length ? [NSPort _bn_portWithNumber:number address:address] : nil;
    NSConnection *server = nil;
    BNLockConnections();
    for (NSConnection *c in BNConnections)
        if (c->_listening && c->_valid && [c->_receivePort _bn_number] == wanted) server = c;
    BNUnlockConnections();
    if (!server || !peer) return nil;
    NSConnection *c = [[NSConnection alloc] _bn_initReceive:server->_receivePort send:peer];
    BNLockConnections();
    c->_ancestor = server;
    c->_fd = fd;
    c->_delegate = server->_delegate;
    c->_requestTimeout = server->_requestTimeout;
    c->_replyTimeout = server->_replyTimeout;
    c->_independent = server->_independent;
    c->_multipleThreads = server->_multipleThreads;
    c->_modes = [server->_modes mutableCopy];
    c->_loops = [server->_loops mutableCopy];
    [BNConnections addObject:c];
    BNUnlockConnections();
    return c;
}

/* A client between connecting and its first frame. */
@interface BNNewcomer : NSObject {
  @public
    int fd;
    NSMutableData *input;
}
@end
@implementation BNNewcomer
@end

/* NO when the newcomer is done with, as a connection or not at all. */
static BOOL greet(BNNewcomer *who) {
    uint32_t length;
    for (;;) {
        size_t want = 4;
        if (who->input.length >= 4) {
            memcpy(&length, who->input.bytes, 4);
            if (length > 4096) break;
            want = 4 + length;
            if (who->input.length == want) {
                NSConnection *c = accept_client(who->fd, (const uint8_t *)who->input.bytes + 4, length);
                if (c) return NO;
                break;
            }
        }
        uint8_t buffer[4096];
        size_t missing = want - who->input.length;
        ssize_t n = recv(who->fd, buffer, missing < sizeof buffer ? missing : sizeof buffer, 0);
        if (n < 0 && errno == EINTR) continue;
        if (n < 0 && errno == EAGAIN) return YES;
        if (n <= 0) break;
        [who->input appendBytes:buffer length:(size_t)n];
    }
    close(who->fd);
    return NO;
}

static void *io_main(void *arg) {
    int listener = (int)(intptr_t)arg;
    NSMutableArray<BNNewcomer *> *newcomers = [NSMutableArray array];
    struct pollfd *fds = NULL;
    for (;;) {
        @autoreleasepool {
            NSMutableArray<NSConnection *> *polled = [NSMutableArray array];
            BNLockConnections();
            for (NSConnection *c in BNConnections)
                if (c->_fd >= 0) [polled addObject:c];
            BNUnlockConnections();
            NSArray<BNNewcomer *> *waiting = [newcomers copy];
            size_t n = 2 + waiting.count + polled.count, i = 2;
            fds = realloc(fds, n * sizeof *fds);
            fds[0] = (struct pollfd){.fd = wake_pipe[0], .events = POLLIN};
            fds[1] = (struct pollfd){.fd = listener, .events = POLLIN};
            for (BNNewcomer *who in waiting) fds[i++] = (struct pollfd){.fd = who->fd, .events = POLLIN};
            for (NSConnection *c in polled) {
                pthread_mutex_lock(&c->_outLock);
                fds[i++] = (struct pollfd){.fd = c->_fd, .events = POLLIN | (c->_backlog.length ? POLLOUT : 0)};
                pthread_mutex_unlock(&c->_outLock);
            }
            if (poll(fds, (nfds_t)n, -1) < 0) continue;
            if (fds[0].revents) {
                char drain[256];
                (void)!read(wake_pipe[0], drain, sizeof drain);
            }
            if (fds[1].revents) {
                int fd;
                while ((fd = accept(listener, NULL, NULL)) >= 0) {
                    BNPrepareSocket(fd);
                    BNNewcomer *who = [BNNewcomer new];
                    who->fd = fd;
                    who->input = [NSMutableData data];
                    [newcomers addObject:who];
                }
            }
            i = 2;
            for (BNNewcomer *who in waiting)
                if (fds[i++].revents && !greet(who)) [newcomers removeObjectIdenticalTo:who];
            for (NSConnection *c in polled) {
                short got = fds[i++].revents;
                if (got & POLLOUT) flush_backlog(c);
                if (got & (POLLIN | POLLHUP | POLLERR)) read_socket(c);
            }
        }
    }
    return NULL;
}

/* Starts the reading thread. It takes no signals: handlers of the program
 * run on the program's threads. */
BOOL BNStartConnectionIO(void) {
    static dispatch_once_t once;
    static BOOL running;
    dispatch_once(&once, ^{
        int listener;
        if (!BNPortListen(&listener) || pipe(wake_pipe) != 0) return;
        for (int i = 0; i < 2; i++) {
            fcntl(wake_pipe[i], F_SETFD, FD_CLOEXEC);
            fcntl(wake_pipe[i], F_SETFL, O_NONBLOCK);
        }
        sigset_t all, saved;
        sigfillset(&all);
        pthread_t thread;
        pthread_sigmask(SIG_SETMASK, &all, &saved);
        running = pthread_create(&thread, NULL, io_main, (void *)(intptr_t)listener) == 0;
        pthread_sigmask(SIG_SETMASK, &saved, NULL);
        if (running) pthread_detach(thread);
    });
    return running;
}
