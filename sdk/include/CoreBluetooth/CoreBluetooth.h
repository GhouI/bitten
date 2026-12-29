/* bitten SDK: CoreBluetooth on a Mac without Bluetooth. */
#ifndef BITTEN_COREBLUETOOTH_H
#define BITTEN_COREBLUETOOTH_H
#import <Foundation/Foundation.h>

#pragma clang assume_nonnull begin

typedef NS_ENUM(NSInteger, CBManagerState) {
    CBManagerStateUnknown = 0, CBManagerStateResetting, CBManagerStateUnsupported, CBManagerStateUnauthorized, CBManagerStatePoweredOff,
    CBManagerStatePoweredOn,
};
typedef NS_ENUM(NSInteger, CBManagerAuthorization) {
    CBManagerAuthorizationNotDetermined = 0, CBManagerAuthorizationRestricted, CBManagerAuthorizationDenied, CBManagerAuthorizationAllowedAlways
};
extern NSString *const CBAdvertisementDataLocalNameKey, *const CBAdvertisementDataManufacturerDataKey, *const CBAdvertisementDataServiceDataKey,
    *const CBAdvertisementDataServiceUUIDsKey, *const CBAdvertisementDataOverflowServiceUUIDsKey, *const CBAdvertisementDataTxPowerLevelKey,
    *const CBAdvertisementDataIsConnectable, *const CBAdvertisementDataSolicitedServiceUUIDsKey;
extern NSString *const CBCentralManagerScanOptionAllowDuplicatesKey;

@interface CBUUID : NSObject <NSCopying>
@property (readonly) NSData *data;
@property (readonly) NSString *UUIDString;
+ (CBUUID *)UUIDWithString:(NSString *)string;
+ (CBUUID *)UUIDWithData:(NSData *)data;
+ (CBUUID *)UUIDWithNSUUID:(NSUUID *)uuid;
@end

@class CBCentralManager, CBPeripheralManager;
@protocol CBCentralManagerDelegate <NSObject>
- (void)centralManagerDidUpdateState:(CBCentralManager *)central;
@end
@protocol CBPeripheralManagerDelegate <NSObject>
- (void)peripheralManagerDidUpdateState:(CBPeripheralManager *)peripheral;
@end

@interface CBManager : NSObject
@property (readonly) CBManagerState state;
@property (class, readonly) CBManagerAuthorization authorization;
@end

@interface CBCentralManager : CBManager
- (instancetype)initWithDelegate:(nullable id<CBCentralManagerDelegate>)delegate queue:(nullable dispatch_queue_t)queue;
- (instancetype)initWithDelegate:(nullable id<CBCentralManagerDelegate>)delegate queue:(nullable dispatch_queue_t)queue
                         options:(nullable NSDictionary<NSString *, id> *)options;
@property (nullable, weak) id<CBCentralManagerDelegate> delegate;
@property (readonly) BOOL isScanning;
- (NSArray *)retrievePeripheralsWithIdentifiers:(NSArray<NSUUID *> *)identifiers;
- (NSArray *)retrieveConnectedPeripheralsWithServices:(NSArray<CBUUID *> *)serviceUUIDs;
- (void)scanForPeripheralsWithServices:(nullable NSArray<CBUUID *> *)serviceUUIDs options:(nullable NSDictionary<NSString *, id> *)options;
- (void)stopScan;
- (void)connectPeripheral:(id)peripheral options:(nullable NSDictionary<NSString *, id> *)options;
- (void)cancelPeripheralConnection:(id)peripheral;
@end

@interface CBPeripheralManager : CBManager
- (instancetype)initWithDelegate:(nullable id<CBPeripheralManagerDelegate>)delegate queue:(nullable dispatch_queue_t)queue;
- (instancetype)initWithDelegate:(nullable id<CBPeripheralManagerDelegate>)delegate queue:(nullable dispatch_queue_t)queue
                         options:(nullable NSDictionary<NSString *, id> *)options;
@property (nullable, weak) id<CBPeripheralManagerDelegate> delegate;
@property (readonly) BOOL isAdvertising;
- (void)startAdvertising:(nullable NSDictionary<NSString *, id> *)advertisementData;
- (void)stopAdvertising;
- (void)addService:(id)service;
- (void)removeService:(id)service;
- (void)removeAllServices;
@end

#pragma clang assume_nonnull end
#endif
