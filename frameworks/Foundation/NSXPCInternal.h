/* What NSXPCConnection.m and NSXPCService.m share. */
#import <Foundation/Foundation.h>

NSError *_bn_xpc_error(NSInteger code);

/* One connection's socket to another process: it writes calls, and a thread
 * reads what comes back and runs it, in order, on the connection's queue. */
@interface BNXPCChannel : NSObject
@property (readonly) dispatch_queue_t queue;
@property (readonly) pid_t pid;
- (void)startFor:(NSXPCConnection *)connection;
- (void)send:(NSInvocation *)inv handler:(void (^)(NSError *))handler synchronous:(BOOL)sync;
- (void)close;
@end

@interface NSXPCConnection (BittenService)
- (void)_bn_setChannel:(BNXPCChannel *)channel;
- (void)_bn_channelClosed:(BNXPCChannel *)channel;
- (void)_bn_perform:(void (^)(void))work;
@end

/* The .xpc bundle with this identifier in the app or a loaded framework. */
NSBundle *_bn_xpc_service_bundle(NSString *name);
/* A new connection to the service, started if it is not running. */
BNXPCChannel *_bn_xpc_connect(NSBundle *service);
/* In a service: hand over each connection the app makes. */
void _bn_xpc_serve(void (^accept)(BNXPCChannel *channel));
