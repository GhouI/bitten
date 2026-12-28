/* bitten SDK: Bonjour services. Included from Foundation.h. */
#ifndef BITTEN_FOUNDATION_NSNETSERVICE_H
#define BITTEN_FOUNDATION_NSNETSERVICE_H

#pragma clang assume_nonnull begin

@class NSNetService, NSNetServiceBrowser;

extern NSString *const NSNetServicesErrorCode;
extern NSErrorDomain const NSNetServicesErrorDomain;
typedef NS_ENUM(NSInteger, NSNetServicesError) {
    NSNetServicesUnknownError = -72000, NSNetServicesCollisionError = -72001, NSNetServicesNotFoundError = -72002,
    NSNetServicesActivityInProgress = -72003, NSNetServicesBadArgumentError = -72004,
    NSNetServicesCancelledError = -72005, NSNetServicesInvalidError = -72006, NSNetServicesTimeoutError = -72007,
    NSNetServicesMissingRequiredConfigurationError = -72008,
};
typedef NS_OPTIONS(NSUInteger, NSNetServiceOptions) {
    NSNetServiceNoAutoRename = 1 << 0, NSNetServiceListenForConnections = 1 << 1,
};

@protocol NSNetServiceDelegate <NSObject>
@optional
- (void)netServiceWillPublish:(NSNetService *)sender;
- (void)netServiceDidPublish:(NSNetService *)sender;
- (void)netService:(NSNetService *)sender didNotPublish:(NSDictionary<NSString *, NSNumber *> *)errorDict;
- (void)netServiceWillResolve:(NSNetService *)sender;
- (void)netServiceDidResolveAddress:(NSNetService *)sender;
- (void)netService:(NSNetService *)sender didNotResolve:(NSDictionary<NSString *, NSNumber *> *)errorDict;
- (void)netServiceDidStop:(NSNetService *)sender;
- (void)netService:(NSNetService *)sender didUpdateTXTRecordData:(NSData *)data;
@end

@interface NSNetService : NSObject
- (instancetype)initWithDomain:(NSString *)domain type:(NSString *)type name:(NSString *)name port:(int)port;
- (instancetype)initWithDomain:(NSString *)domain type:(NSString *)type name:(NSString *)name;
@property (nullable, assign) id<NSNetServiceDelegate> delegate;
@property (readonly, copy) NSString *name, *type, *domain;
@property (nullable, readonly, copy) NSString *hostName;
@property (nullable, readonly, copy) NSArray<NSData *> *addresses;
@property (readonly) NSInteger port;
@property BOOL includesPeerToPeer;
- (void)scheduleInRunLoop:(NSRunLoop *)runLoop forMode:(NSRunLoopMode)mode;
- (void)removeFromRunLoop:(NSRunLoop *)runLoop forMode:(NSRunLoopMode)mode;
- (void)publish;
- (void)publishWithOptions:(NSNetServiceOptions)options;
- (void)resolve;
- (void)resolveWithTimeout:(NSTimeInterval)timeout;
- (void)stop;
+ (NSDictionary<NSString *, NSData *> *)dictionaryFromTXTRecordData:(NSData *)txtData;
+ (NSData *)dataFromTXTRecordDictionary:(NSDictionary<NSString *, NSData *> *)txtDictionary;
- (nullable NSData *)TXTRecordData;
- (BOOL)setTXTRecordData:(nullable NSData *)recordData;
- (void)startMonitoring;
- (void)stopMonitoring;
@end

@protocol NSNetServiceBrowserDelegate <NSObject>
@optional
- (void)netServiceBrowserWillSearch:(NSNetServiceBrowser *)browser;
- (void)netServiceBrowserDidStopSearch:(NSNetServiceBrowser *)browser;
- (void)netServiceBrowser:(NSNetServiceBrowser *)browser didNotSearch:(NSDictionary<NSString *, NSNumber *> *)errorDict;
- (void)netServiceBrowser:(NSNetServiceBrowser *)browser didFindDomain:(NSString *)domain moreComing:(BOOL)more;
- (void)netServiceBrowser:(NSNetServiceBrowser *)browser didFindService:(NSNetService *)service moreComing:(BOOL)more;
- (void)netServiceBrowser:(NSNetServiceBrowser *)browser didRemoveDomain:(NSString *)domain moreComing:(BOOL)more;
- (void)netServiceBrowser:(NSNetServiceBrowser *)browser didRemoveService:(NSNetService *)service moreComing:(BOOL)more;
@end

@interface NSNetServiceBrowser : NSObject
@property (nullable, assign) id<NSNetServiceBrowserDelegate> delegate;
@property BOOL includesPeerToPeer;
- (void)scheduleInRunLoop:(NSRunLoop *)runLoop forMode:(NSRunLoopMode)mode;
- (void)removeFromRunLoop:(NSRunLoop *)runLoop forMode:(NSRunLoopMode)mode;
- (void)searchForBrowsableDomains;
- (void)searchForRegistrationDomains;
- (void)searchForServicesOfType:(NSString *)type inDomain:(NSString *)domain;
- (void)stop;
@end

#pragma clang assume_nonnull end
#endif
