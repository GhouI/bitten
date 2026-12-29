/* bitten SDK: IOBluetooth on a Mac without Bluetooth. */
#ifndef BITTEN_IOBLUETOOTH_H
#define BITTEN_IOBLUETOOTH_H
#import <Foundation/Foundation.h>

#pragma clang assume_nonnull begin

typedef int IOReturn;
typedef struct BluetoothDeviceAddress { uint8_t data[6]; } BluetoothDeviceAddress;
typedef uint16_t BluetoothSDPUUID16;
typedef uint32_t BluetoothSDPUUID32;

@interface IOBluetoothHostController : NSObject
+ (nullable instancetype)defaultController;
@end
@interface IOBluetoothSDPUUID : NSData
+ (nullable instancetype)uuidWithBytes:(const void *)bytes length:(unsigned)length;
+ (nullable instancetype)uuidWithData:(NSData *)data;
+ (instancetype)uuid16:(BluetoothSDPUUID16)uuid16;
+ (instancetype)uuid32:(BluetoothSDPUUID32)uuid32;
- (nullable instancetype)getUUIDWithLength:(unsigned)length;
- (BOOL)isEqualToUUID:(IOBluetoothSDPUUID *)other;
@end
@interface IOBluetoothSDPServiceRecord : NSObject
+ (nullable instancetype)publishedServiceRecordWithDictionary:(NSDictionary *)serviceDict;
@end
@interface IOBluetoothDevice : NSObject <NSCopying>
+ (nullable instancetype)deviceWithAddress:(const BluetoothDeviceAddress *)address;
+ (nullable instancetype)deviceWithAddressString:(NSString *)address;
+ (nullable NSArray *)pairedDevices;
+ (nullable NSArray *)favoriteDevices;
+ (nullable NSArray *)recentDevices:(unsigned long)count;
+ (nullable id)registerForConnectNotifications:(id)observer selector:(SEL)selector;
- (const BluetoothDeviceAddress *)getAddress;
@property (nullable, readonly) NSString *addressString, *name, *nameOrAddress;
@property (nullable, readonly) NSArray *services;
- (BOOL)isConnected;
- (BOOL)isPaired;
- (IOReturn)openConnection;
- (IOReturn)closeConnection;
- (IOReturn)performSDPQuery:(nullable id)target;
- (nullable IOBluetoothSDPServiceRecord *)getServiceRecordForUUID:(IOBluetoothSDPUUID *)uuid;
@end
@interface IOBluetoothDeviceInquiry : NSObject
+ (nullable instancetype)inquiryWithDelegate:(nullable id)delegate;
- (nullable instancetype)initWithDelegate:(nullable id)delegate;
@property (nullable, assign) id delegate;
@property uint8_t inquiryLength;
@property BOOL updateNewDeviceNames;
- (IOReturn)start;
- (IOReturn)stop;
- (nullable NSArray *)foundDevices;
- (void)clearFoundDevices;
@end
@interface IOBluetoothL2CAPChannel : NSObject
+ (nullable id)registerForChannelOpenNotifications:(id)object selector:(SEL)selector;
@end
@interface IOBluetoothRFCOMMChannel : NSObject
+ (nullable id)registerForChannelOpenNotifications:(id)object selector:(SEL)selector;
@end

#pragma clang assume_nonnull end
#endif
