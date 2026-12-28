/* bitten SDK: distributed objects (NSPort, NSPortNameServer, NSConnection,
 * NSDistantObject, NSProtocolChecker, NSPortCoder). Not available from
 * Swift, as on macOS. */
#ifndef BITTEN_FOUNDATION_NSCONNECTION_H
#define BITTEN_FOUNDATION_NSCONNECTION_H
#import <Foundation/Foundation.h>

#pragma clang assume_nonnull begin

@class NSConnection, NSPort, NSPortNameServer, NSDistantObject, NSDistantObjectRequest, NSRunLoop;

extern NSNotificationName const NSPortDidBecomeInvalidNotification;
extern NSExceptionName const NSPortTimeoutException, NSInvalidSendPortException, NSInvalidReceivePortException,
    NSPortSendException, NSPortReceiveException, NSObjectInaccessibleException, NSObjectNotAvailableException,
    NSDestinationInvalidException, NSFailedAuthenticationException;

@protocol NSPortDelegate <NSObject>
@end

@interface NSPort : NSObject <NSCopying>
+ (NSPort *)port;
- (void)invalidate;
@property (readonly, getter=isValid) BOOL valid;
- (void)setDelegate:(nullable id<NSPortDelegate>)delegate;
- (nullable id<NSPortDelegate>)delegate;
- (void)scheduleInRunLoop:(NSRunLoop *)runLoop forMode:(NSRunLoopMode)mode;
- (void)removeFromRunLoop:(NSRunLoop *)runLoop forMode:(NSRunLoopMode)mode;
@property (readonly) NSUInteger reservedSpaceLength;
- (void)addConnection:(NSConnection *)conn toRunLoop:(NSRunLoop *)runLoop forMode:(NSRunLoopMode)mode;
- (void)removeConnection:(NSConnection *)conn fromRunLoop:(NSRunLoop *)runLoop forMode:(NSRunLoopMode)mode;
@end

@interface NSRunLoop (NSRunLoopPorts)
- (void)addPort:(NSPort *)port forMode:(NSRunLoopMode)mode;
- (void)removePort:(NSPort *)port forMode:(NSRunLoopMode)mode;
@end

@interface NSPortNameServer : NSObject
+ (NSPortNameServer *)systemDefaultPortNameServer;
- (nullable NSPort *)portForName:(NSString *)name;
- (nullable NSPort *)portForName:(NSString *)name host:(nullable NSString *)host;
- (BOOL)registerPort:(NSPort *)port name:(NSString *)name;
- (BOOL)removePortForName:(NSString *)name;
@end

extern NSString *const NSConnectionReplyMode;
extern NSNotificationName const NSConnectionDidDieNotification, NSConnectionDidInitializeNotification;

@protocol NSConnectionDelegate <NSObject>
@optional
- (BOOL)makeNewConnection:(NSConnection *)conn sender:(NSConnection *)ancestor;
- (BOOL)connection:(NSConnection *)ancestor shouldMakeNewConnection:(NSConnection *)conn;
- (NSData *)authenticationDataForComponents:(NSArray *)components;
- (BOOL)authenticateComponents:(NSArray *)components withData:(NSData *)signature;
- (id)createConversationForConnection:(NSConnection *)conn;
- (BOOL)connection:(NSConnection *)connection handleRequest:(NSDistantObjectRequest *)doreq;
@end

@interface NSConnection : NSObject
@property (readonly, copy) NSDictionary<NSString *, NSNumber *> *statistics;
+ (NSArray<NSConnection *> *)allConnections;
+ (NSConnection *)defaultConnection;
+ (nullable instancetype)connectionWithRegisteredName:(NSString *)name host:(nullable NSString *)hostName;
+ (nullable instancetype)connectionWithRegisteredName:(NSString *)name host:(nullable NSString *)hostName
                                      usingNameServer:(NSPortNameServer *)server;
+ (nullable NSDistantObject *)rootProxyForConnectionWithRegisteredName:(NSString *)name host:(nullable NSString *)hostName;
+ (nullable NSDistantObject *)rootProxyForConnectionWithRegisteredName:(NSString *)name host:(nullable NSString *)hostName
                                                       usingNameServer:(NSPortNameServer *)server;
+ (nullable instancetype)serviceConnectionWithName:(NSString *)name rootObject:(id)root;
+ (nullable instancetype)serviceConnectionWithName:(NSString *)name rootObject:(id)root usingNameServer:(NSPortNameServer *)server;
@property NSTimeInterval requestTimeout;
@property NSTimeInterval replyTimeout;
@property (nullable, retain) id rootObject;
@property (nullable, assign) id<NSConnectionDelegate> delegate;
@property BOOL independentConversationQueueing;
@property (readonly, getter=isValid) BOOL valid;
@property (readonly, retain) NSDistantObject *rootProxy;
- (void)invalidate;
- (void)addRequestMode:(NSString *)rmode;
- (void)removeRequestMode:(NSString *)rmode;
@property (readonly, copy) NSArray<NSString *> *requestModes;
- (BOOL)registerName:(nullable NSString *)name;
- (BOOL)registerName:(nullable NSString *)name withNameServer:(NSPortNameServer *)server;
+ (nullable instancetype)connectionWithReceivePort:(nullable NSPort *)receivePort sendPort:(nullable NSPort *)sendPort;
+ (nullable id)currentConversation;
- (nullable instancetype)initWithReceivePort:(nullable NSPort *)receivePort sendPort:(nullable NSPort *)sendPort;
@property (readonly, retain) NSPort *sendPort;
@property (readonly, retain) NSPort *receivePort;
- (void)enableMultipleThreads;
@property (readonly) BOOL multipleThreadsEnabled;
- (void)addRunLoop:(NSRunLoop *)runloop;
- (void)removeRunLoop:(NSRunLoop *)runloop;
- (void)runInNewThread;
@property (readonly, copy) NSArray *remoteObjects;
@property (readonly, copy) NSArray *localObjects;
@end

@interface NSDistantObjectRequest : NSObject
@property (readonly, retain) NSInvocation *invocation;
@property (readonly, retain) NSConnection *connection;
@property (readonly, retain) id conversation;
- (void)replyWithException:(nullable NSException *)exception;
@end

@interface NSDistantObject : NSProxy
+ (nullable id)proxyWithTarget:(id)target connection:(NSConnection *)connection;
+ (id)proxyWithLocal:(id)target connection:(NSConnection *)connection;
- (void)setProtocolForProxy:(nullable Protocol *)proto;
@property (readonly, retain) NSConnection *connectionForProxy;
@end

@interface NSProtocolChecker : NSProxy
+ (instancetype)protocolCheckerWithTarget:(NSObject *)anObject protocol:(Protocol *)aProtocol;
- (instancetype)initWithTarget:(NSObject *)anObject protocol:(Protocol *)aProtocol;
@property (readonly) Protocol *protocol;
@property (nullable, readonly, retain) NSObject *target;
@end

/* What distributed objects encode arguments with. Classes with only
 * unkeyed coding find their values here in the order they were written. */
@interface NSPortCoder : NSCoder
- (BOOL)isBycopy;
- (BOOL)isByref;
- (nullable NSConnection *)connection;
- (void)encodePortObject:(NSPort *)port;
- (nullable NSPort *)decodePortObject;
- (void)encodeBycopyObject:(nullable id)object;
- (void)encodeByrefObject:(nullable id)object;
- (void)encodeRootObject:(id)object;
- (void)encodeConditionalObject:(nullable id)object;
- (void)encodeDataObject:(NSData *)data;
- (nullable NSData *)decodeDataObject;
- (void)encodeValueOfObjCType:(const char *)type at:(const void *)address;
- (void)decodeValueOfObjCType:(const char *)type at:(void *)data;
- (void)decodeValueOfObjCType:(const char *)type at:(void *)data size:(NSUInteger)size;
- (void)encodeBytes:(nullable const void *)bytes length:(NSUInteger)length;
- (nullable void *)decodeBytesWithReturnedLength:(NSUInteger *)length;
- (NSInteger)versionForClassName:(NSString *)className;
@end

@interface NSObject (NSDistributedObjects)
@property (readonly) Class classForPortCoder;
- (nullable id)replacementObjectForPortCoder:(NSPortCoder *)coder;
@end

#pragma clang assume_nonnull end
#endif
