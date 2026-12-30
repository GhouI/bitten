/* NSPort and its name server for distributed objects.
 *
 * macOS ports are Mach ports; here a port is a random number at a process's
 * address, the one Unix socket on which the process accepts connections
 * (NSConnection.m). Names live in a per-user directory only the user can
 * enter: "name-<hash>" holds the address and number and stays locked by the
 * process that registered it, so a name whose owner is gone can be taken
 * again whatever way the owner ended. */
#import "FoundationInternal.h"
#import "NSPortInternal.h"
#include <dirent.h>
#include <fcntl.h>
#include <pthread.h>
#include <sys/file.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>

NSNotificationName const NSPortDidBecomeInvalidNotification = @"NSPortDidBecomeInvalidNotification";
NSExceptionName const NSPortTimeoutException = @"NSPortTimeoutException";
NSExceptionName const NSInvalidSendPortException = @"NSInvalidSendPortException";
NSExceptionName const NSInvalidReceivePortException = @"NSInvalidReceivePortException";
NSExceptionName const NSPortSendException = @"NSPortSendException";
NSExceptionName const NSPortReceiveException = @"NSPortReceiveException";
NSExceptionName const NSObjectInaccessibleException = @"NSObjectInaccessibleException";
NSExceptionName const NSObjectNotAvailableException = @"NSObjectNotAvailableException";
NSExceptionName const NSDestinationInvalidException = @"NSDestinationInvalidException";

#ifndef LOCK_EX
#define LOCK_EX 2
#define LOCK_NB 4
int flock(int fd, int operation);
#endif

/* ---- the directory and this process's socket ------------------------------------- */

static NSString *port_directory(void) {
    static NSString *directory;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        char path[1024];
        const char *run = getenv("XDG_RUNTIME_DIR");
        /* A socket's path has 104 bytes, the name included. */
        if (run && run[0] == '/' && strlen(run) < 60) snprintf(path, sizeof path, "%s/bitten-ports", run);
        else snprintf(path, sizeof path, "/tmp/bitten-ports-%u", (unsigned)geteuid());
        struct stat st;
        if (mkdir(path, 0700) != 0 && errno != EEXIST) return;
        if (lstat(path, &st) != 0 || !S_ISDIR(st.st_mode) || st.st_uid != geteuid() || (st.st_mode & 077)) {
            fprintf(stderr, "bitten: %s is not a private directory; ports have no names\n", path);
            return;
        }
        directory = @(path);
    });
    return directory;
}

static BOOL fill_address(struct sockaddr_un *sa, const char *path) {
    memset(sa, 0, sizeof *sa);
    if (strlen(path) >= sizeof sa->sun_path) return NO;
    sa->sun_len = sizeof *sa;
    sa->sun_family = AF_UNIX;
    strcpy(sa->sun_path, path);
    return YES;
}

int BNPortConnect(NSString *address) {
    struct sockaddr_un sa;
    if (!fill_address(&sa, address.fileSystemRepresentation)) return -1;
    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    if (fd < 0) return -1;
    fcntl(fd, F_SETFD, FD_CLOEXEC);
    if (connect(fd, (struct sockaddr *)&sa, sizeof sa) == 0) return fd;
    int e = errno;
    close(fd);
    errno = e;
    return -1;
}

/* Sockets of processes that ended without removing theirs. A socket gets
 * its final name only once it listens, so a refusal means its owner left. */
static void sweep_directory(NSString *directory) {
    DIR *d = opendir(directory.fileSystemRepresentation);
    if (!d) return;
    struct dirent *e;
    while ((e = readdir(d))) {
        if (strncmp(e->d_name, "port-", 5)) continue;
        NSString *path = [directory stringByAppendingPathComponent:@(e->d_name)];
        int fd = BNPortConnect(path);
        if (fd >= 0) close(fd);
        else if (errno == ECONNREFUSED) unlink(path.fileSystemRepresentation);
    }
    closedir(d);
}

static NSString *own_address;
static pid_t own_pid;
static void remove_own_socket(void) {
    if (own_address && own_pid == getpid()) unlink(own_address.fileSystemRepresentation);
}

NSString *BNPortListen(int *listener) {
    static dispatch_once_t once;
    static int fd = -1;
    dispatch_once(&once, ^{
        NSString *directory = port_directory();
        if (!directory) return;
        sweep_directory(directory);
        NSString *name = [NSString stringWithFormat:@"%d-%08x", getpid(), arc4random()];
        NSString *temporary = [directory stringByAppendingPathComponent:[@"new-" stringByAppendingString:name]];
        NSString *final = [directory stringByAppendingPathComponent:[@"port-" stringByAppendingString:name]];
        struct sockaddr_un sa;
        if (!fill_address(&sa, temporary.fileSystemRepresentation)) return;
        int s = socket(AF_UNIX, SOCK_STREAM, 0);
        if (s < 0) return;
        fcntl(s, F_SETFD, FD_CLOEXEC);
        fcntl(s, F_SETFL, O_NONBLOCK);
        if (bind(s, (struct sockaddr *)&sa, sizeof sa) != 0 || listen(s, 128) != 0 ||
            rename(temporary.fileSystemRepresentation, final.fileSystemRepresentation) != 0) {
            close(s);
            return;
        }
        fd = s;
        own_address = final;
        own_pid = getpid();
        atexit(remove_own_socket);
    });
    *listener = fd;
    return own_address;
}

/* ---- NSPort ---------------------------------------------------------------------- */

static pthread_mutex_t ports_lock = PTHREAD_MUTEX_INITIALIZER;
static NSMapTable<NSString *, NSPort *> *ports; /* "number@address" -> the one object for it */

@implementation NSPort {
    uint64_t _number;
    NSString *_address; /* nil: this process */
    _Atomic(BOOL) _invalid;
    __weak id<NSPortDelegate> _delegate;
}
static NSString *port_key(uint64_t number, NSString *address) {
    return [NSString stringWithFormat:@"%llx@%@", (unsigned long long)number, address ?: @""];
}
+ (NSPort *)port { return [NSMachPort port]; }
- (void)_bn_watchIn:(NSRunLoop *)loop {}
- (void)_bn_leave:(NSRunLoop *)loop {}
+ (NSPort *)_bn_portWithNumber:(uint64_t)number address:(NSString *)address {
    if (own_address && [address isEqualToString:own_address]) address = nil;
    pthread_mutex_lock(&ports_lock);
    if (!ports) ports = [NSMapTable strongToWeakObjectsMapTable];
    NSString *key = port_key(number, address);
    NSPort *port = [ports objectForKey:key];
    if (!port && address) {
        port = [[NSPort alloc] _bn_init];
        port->_number = number;
        port->_address = [address copy];
        [ports setObject:port forKey:key];
    }
    pthread_mutex_unlock(&ports_lock);
    return port;
}
- (instancetype)_bn_init { return [super init]; }
- (instancetype)init {
    if ((self = [super init])) {
        while (!_number) arc4random_buf(&_number, sizeof _number);
        pthread_mutex_lock(&ports_lock);
        if (!ports) ports = [NSMapTable strongToWeakObjectsMapTable];
        [ports setObject:self forKey:port_key(_number, nil)];
        pthread_mutex_unlock(&ports_lock);
    }
    return self;
}
- (id)copyWithZone:(NSZone *)zone { return self; }
- (uint64_t)_bn_number { return _number; }
- (BOOL)_bn_isLocal { return !_address; }
- (NSString *)_bn_address {
    int listener;
    return _address ?: BNPortListen(&listener);
}
- (BOOL)isValid { return !_invalid; }
- (void)invalidate {
    if (atomic_exchange(&_invalid, YES)) return;
    [[NSNotificationCenter defaultCenter] postNotificationName:NSPortDidBecomeInvalidNotification object:self];
}
- (void)setDelegate:(id<NSPortDelegate>)delegate { _delegate = delegate; }
- (id<NSPortDelegate>)delegate { return _delegate; }
- (NSUInteger)reservedSpaceLength { return 0; }
- (void)scheduleInRunLoop:(NSRunLoop *)loop forMode:(NSRunLoopMode)mode { [loop addPort:self forMode:mode]; }
- (void)removeFromRunLoop:(NSRunLoop *)loop forMode:(NSRunLoopMode)mode { [loop removePort:self forMode:mode]; }
- (void)addConnection:(NSConnection *)c toRunLoop:(NSRunLoop *)loop forMode:(NSRunLoopMode)mode {
    [c addRunLoop:loop];
    [c addRequestMode:mode];
}
- (void)removeConnection:(NSConnection *)c fromRunLoop:(NSRunLoop *)loop forMode:(NSRunLoopMode)mode {
    [c removeRunLoop:loop];
}
- (NSString *)description {
    return [NSString stringWithFormat:@"<%@: %p; %@ port %llx>", [self class], self, _address ? @"remote" : @"local",
                                      (unsigned long long)_number];
}
@end

/* A port's traffic comes from the thread that reads the sockets, so to a
 * loop it is something to keep and to stay alive for. */
static const char loop_ports_key;
@implementation NSRunLoop (NSRunLoopPorts)
- (void)addPort:(NSPort *)port forMode:(NSRunLoopMode)mode {
    if (!port) return;
    @synchronized(self) {
        NSMutableArray *kept = objc_getAssociatedObject(self, &loop_ports_key);
        if (!kept) {
            kept = [NSMutableArray array];
            objc_setAssociatedObject(self, &loop_ports_key, kept, OBJC_ASSOCIATION_RETAIN);
        }
        if ([kept indexOfObjectIdenticalTo:port] == NSNotFound) [kept addObject:port];
    }
    [port _bn_watchIn:self];
}
- (void)removePort:(NSPort *)port forMode:(NSRunLoopMode)mode {
    [port _bn_leave:self];
    @synchronized(self) { [objc_getAssociatedObject(self, &loop_ports_key) removeObjectIdenticalTo:port]; }
}
@end

/* ---- names ----------------------------------------------------------------------- */

static NSString *name_path(NSString *name) {
    NSString *directory = port_directory();
    if (!directory) return nil;
    uint64_t a = 0xcbf29ce484222325ull, b = 0x9ae16a3b2f90404full;
    for (const char *p = name.UTF8String; *p; p++) {
        a = (a ^ (unsigned char)*p) * 0x100000001b3ull;
        b = (b ^ (unsigned char)*p) * 0x100000001b3ull;
        b ^= b >> 29;
    }
    return [directory stringByAppendingPathComponent:
        [NSString stringWithFormat:@"name-%016llx%016llx", (unsigned long long)a, (unsigned long long)b]];
}

@implementation NSPortNameServer {
    NSMutableDictionary<NSString *, NSNumber *> *_held; /* names of this process -> the locked file */
}
+ (NSPortNameServer *)systemDefaultPortNameServer {
    static NSPortNameServer *server;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        server = [NSPortNameServer new];
        server->_held = [NSMutableDictionary dictionary];
    });
    return server;
}
- (NSPort *)portForName:(NSString *)name { return [self portForName:name host:nil]; }
- (NSPort *)portForName:(NSString *)name host:(NSString *)host {
    /* Names are known on this machine only, as with Mach ports. */
    if (host.length && ![host isEqualToString:@"*"] && ![host isEqualToString:@"localhost"] &&
        ![host isEqualToString:[NSProcessInfo processInfo].hostName])
        return nil;
    NSString *path = name.length ? name_path(name) : nil;
    NSData *data = path ? [NSData dataWithContentsOfFile:path] : nil;
    if (!data.length) return nil;
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    /* "<number>\n<address>\n<name>" */
    NSRange first = [text rangeOfString:@"\n"];
    if (first.location == NSNotFound) return nil;
    NSString *rest = [text substringFromIndex:NSMaxRange(first)];
    NSRange second = [rest rangeOfString:@"\n"];
    if (second.location == NSNotFound) return nil;
    if (![[rest substringFromIndex:NSMaxRange(second)] isEqualToString:name]) return nil;
    uint64_t number = strtoull(text.UTF8String, NULL, 16);
    NSString *address = [rest substringToIndex:second.location];
    if (!own_address || ![address isEqualToString:own_address]) {
        int fd = BNPortConnect(address); /* the owner may be gone */
        if (fd < 0) return nil;
        close(fd);
    }
    return number ? [NSPort _bn_portWithNumber:number address:address] : nil;
}
- (BOOL)registerPort:(NSPort *)port name:(NSString *)name {
    NSString *path = name.length ? name_path(name) : nil, *address = [port _bn_address];
    if (!path || !address || ![port _bn_isLocal]) return NO;
    @synchronized(self) {
        for (int attempt = 0; attempt < 5; attempt++) {
            int fd = open(path.fileSystemRepresentation, O_RDWR | O_CREAT | O_CLOEXEC, 0600);
            if (fd < 0) return NO;
            if (flock(fd, LOCK_EX | LOCK_NB) != 0) {
                close(fd);
                return NO; /* its owner lives */
            }
            struct stat here, there;
            if (fstat(fd, &here) != 0 || stat(path.fileSystemRepresentation, &there) != 0 || here.st_ino != there.st_ino) {
                close(fd); /* removed by its last owner after it was opened */
                continue;
            }
            NSString *text = [NSString stringWithFormat:@"%llx\n%@\n%@", (unsigned long long)[port _bn_number], address, name];
            NSData *data = [text dataUsingEncoding:NSUTF8StringEncoding];
            if (ftruncate(fd, 0) != 0 || pwrite(fd, data.bytes, data.length, 0) != (ssize_t)data.length) {
                close(fd);
                return NO;
            }
            _held[name] = @(fd);
            return YES;
        }
    }
    return NO;
}
- (BOOL)removePortForName:(NSString *)name {
    @synchronized(self) {
        NSNumber *held = name ? _held[name] : nil;
        if (!held) return NO;
        unlink(name_path(name).fileSystemRepresentation);
        close(held.intValue);
        [_held removeObjectForKey:name];
        return YES;
    }
}
@end
