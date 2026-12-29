/* CoreBluetooth on a Mac without Bluetooth: a manager tells its delegate that
 * it is unsupported, after which its commands are misuse, logged and
 * ignored as they are there. */
#import <CoreBluetooth/CoreBluetooth.h>
#include <string.h>

NSString *const CBAdvertisementDataLocalNameKey = @"kCBAdvDataLocalName", *const CBAdvertisementDataManufacturerDataKey = @"kCBAdvDataManufacturerData",
               *const CBAdvertisementDataServiceDataKey = @"kCBAdvDataServiceData", *const CBAdvertisementDataServiceUUIDsKey = @"kCBAdvDataServiceUUIDs",
               *const CBAdvertisementDataOverflowServiceUUIDsKey = @"kCBAdvDataHashedServiceUUIDs",
               *const CBAdvertisementDataTxPowerLevelKey = @"kCBAdvDataTxPowerLevel", *const CBAdvertisementDataIsConnectable = @"kCBAdvDataIsConnectable",
               *const CBAdvertisementDataSolicitedServiceUUIDsKey = @"kCBAdvDataSolicitedServiceUUIDs";
NSString *const CBCentralManagerScanOptionAllowDuplicatesKey = @"kCBScanOptionAllowDuplicates";

/* An identifier of 16, 32 or 128 bits; the short ones stand for the long
 * ones made from Bluetooth's base, and equal them. */
@implementation CBUUID {
    NSData *_data;
}
+ (CBUUID *)UUIDWithData:(NSData *)data {
    if (data.length != 2 && data.length != 4 && data.length != 16)
        [NSException raise:NSInternalInconsistencyException format:@"Data %@ does not represent a valid UUID", data];
    CBUUID *u = [self new];
    u->_data = [data copy];
    return u;
}
+ (CBUUID *)UUIDWithNSUUID:(NSUUID *)uuid {
    unsigned char bytes[16];
    [uuid getUUIDBytes:bytes];
    return [self UUIDWithData:[NSData dataWithBytes:bytes length:16]];
}
+ (CBUUID *)UUIDWithString:(NSString *)string {
    if (string.length == 36) {
        NSUUID *u = [[NSUUID alloc] initWithUUIDString:string];
        if (u) return [self UUIDWithNSUUID:u];
    }
    unsigned value = 0;
    NSScanner *scanner = [NSScanner scannerWithString:string];
    if ((string.length != 4 && string.length != 8) || ![scanner scanHexInt:&value] || !scanner.isAtEnd)
        [NSException raise:NSInternalInconsistencyException format:@"String %@ does not represent a valid UUID", string];
    unsigned char bytes[4] = {value >> 24, value >> 16 & 255, value >> 8 & 255, value & 255};
    NSUInteger n = string.length / 2;
    return [self UUIDWithData:[NSData dataWithBytes:bytes + 4 - n length:n]];
}
- (id)copyWithZone:(NSZone *)zone { return self; }
- (NSData *)data { return _data; }
- (NSData *)full {
    static const unsigned char base[16] = {0, 0, 0, 0, 0, 0, 0x10, 0, 0x80, 0, 0, 0x80, 0x5f, 0x9b, 0x34, 0xfb};
    if (_data.length == 16) return _data;
    unsigned char bytes[16];
    memcpy(bytes, base, 16);
    memcpy(bytes + 4 - _data.length, _data.bytes, _data.length);
    return [NSData dataWithBytes:bytes length:16];
}
- (NSString *)UUIDString {
    if (_data.length == 16) return [[NSUUID alloc] initWithUUIDBytes:_data.bytes].UUIDString;
    NSMutableString *s = [NSMutableString string];
    for (NSUInteger i = 0; i < _data.length; i++) [s appendFormat:@"%02X", ((const unsigned char *)_data.bytes)[i]];
    return s;
}
- (BOOL)isEqual:(id)o { return [o isKindOfClass:[CBUUID class]] && [[o full] isEqual:self.full]; }
- (NSUInteger)hash { return self.full.hash; }
- (NSString *)description { return self.UUIDString; }
@end

@implementation CBManager {
@protected
    CBManagerState _state;
}
+ (CBManagerAuthorization)authorization { return CBManagerAuthorizationAllowedAlways; }
- (CBManagerState)state { return _state; }
- (void)tell:(dispatch_queue_t)queue by:(void (^)(void))call {
    dispatch_async(queue ?: dispatch_get_main_queue(), ^{
        self->_state = CBManagerStateUnsupported;
        call();
    });
}
- (void)misused:(SEL)call {
    NSLog(@"API MISUSE: %@ can only accept this command while in the powered on state: %@", self, NSStringFromSelector(call));
}
@end

@implementation CBCentralManager
- (instancetype)init { return [self initWithDelegate:nil queue:nil options:nil]; }
- (instancetype)initWithDelegate:(id<CBCentralManagerDelegate>)delegate queue:(dispatch_queue_t)queue {
    return [self initWithDelegate:delegate queue:queue options:nil];
}
- (instancetype)initWithDelegate:(id<CBCentralManagerDelegate>)delegate queue:(dispatch_queue_t)queue options:(NSDictionary *)options {
    if ((self = [super init])) {
        _delegate = delegate;
        [self tell:queue by:^{ [self.delegate centralManagerDidUpdateState:self]; }];
    }
    return self;
}
- (BOOL)isScanning { return NO; }
- (NSArray *)retrievePeripheralsWithIdentifiers:(NSArray<NSUUID *> *)identifiers { return @[]; }
- (NSArray *)retrieveConnectedPeripheralsWithServices:(NSArray<CBUUID *> *)services { return @[]; }
- (void)scanForPeripheralsWithServices:(NSArray<CBUUID *> *)services options:(NSDictionary *)options { [self misused:_cmd]; }
- (void)stopScan { [self misused:_cmd]; }
- (void)connectPeripheral:(id)peripheral options:(NSDictionary *)options { [self misused:_cmd]; }
- (void)cancelPeripheralConnection:(id)peripheral { [self misused:_cmd]; }
@end

@implementation CBPeripheralManager
- (instancetype)init { return [self initWithDelegate:nil queue:nil options:nil]; }
- (instancetype)initWithDelegate:(id<CBPeripheralManagerDelegate>)delegate queue:(dispatch_queue_t)queue {
    return [self initWithDelegate:delegate queue:queue options:nil];
}
- (instancetype)initWithDelegate:(id<CBPeripheralManagerDelegate>)delegate queue:(dispatch_queue_t)queue options:(NSDictionary *)options {
    if ((self = [super init])) {
        _delegate = delegate;
        [self tell:queue by:^{ [self.delegate peripheralManagerDidUpdateState:self]; }];
    }
    return self;
}
- (BOOL)isAdvertising { return NO; }
- (void)startAdvertising:(NSDictionary *)data { [self misused:_cmd]; }
- (void)stopAdvertising { [self misused:_cmd]; }
- (void)addService:(id)service { [self misused:_cmd]; }
- (void)removeService:(id)service { [self misused:_cmd]; }
- (void)removeAllServices { [self misused:_cmd]; }
@end
