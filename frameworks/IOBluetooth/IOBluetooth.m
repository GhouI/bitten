/* IOBluetooth on a Mac without a Bluetooth controller: there is no default
 * controller, nothing is paired or found, and connections cannot be made. */
#import <IOBluetooth/IOBluetooth.h>
#include <string.h>
#include <ctype.h>

enum : IOReturn { SUCCESS = 0, NO_DEVICE = (IOReturn)0xe00002c0 }; /* kIOReturnNoDevice */

@implementation IOBluetoothHostController
+ (instancetype)defaultController { return nil; }
@end

/* An identifier of 2, 4 or 16 bytes; the short ones stand for long ones
 * made from Bluetooth's base. */
@implementation IOBluetoothSDPUUID {
    NSData *_bytes;
}
+ (instancetype)uuidWithBytes:(const void *)bytes length:(unsigned)length {
    if (length != 2 && length != 4 && length != 16) return nil;
    IOBluetoothSDPUUID *u = [self alloc];
    u->_bytes = [NSData dataWithBytes:bytes length:length];
    return u;
}
+ (instancetype)uuidWithData:(NSData *)data { return [self uuidWithBytes:data.bytes length:(unsigned)data.length]; }
+ (instancetype)uuid16:(BluetoothSDPUUID16)n { return [self uuidWithBytes:(uint8_t[]){n >> 8, n & 255} length:2]; }
+ (instancetype)uuid32:(BluetoothSDPUUID32)n { return [self uuidWithBytes:(uint8_t[]){n >> 24, n >> 16 & 255, n >> 8 & 255, n & 255} length:4]; }
- (NSUInteger)length { return _bytes.length; }
- (const void *)bytes { return _bytes.bytes; }
- (instancetype)getUUIDWithLength:(unsigned)length {
    uint8_t full[16] = {0, 0, 0, 0, 0, 0, 0x10, 0, 0x80, 0, 0, 0x80, 0x5f, 0x9b, 0x34, 0xfb}, own[16];
    memcpy(own, full, 16);
    NSUInteger n = _bytes.length;
    memcpy(n == 16 ? own : own + 4 - n, _bytes.bytes, n);
    if (length == 16) return [IOBluetoothSDPUUID uuidWithBytes:own length:16];
    if ((length != 2 && length != 4) || memcmp(own + 4, full + 4, 12)) return nil;
    if (length == 2 && (own[0] || own[1])) return nil; /* it does not fit */
    return [IOBluetoothSDPUUID uuidWithBytes:own + 4 - length length:length];
}
- (BOOL)isEqualToUUID:(IOBluetoothSDPUUID *)other { return [[self getUUIDWithLength:16]->_bytes isEqualToData:[other getUUIDWithLength:16]->_bytes]; }
@end

@implementation IOBluetoothSDPServiceRecord
+ (instancetype)publishedServiceRecordWithDictionary:(NSDictionary *)d { return nil; }
@end

@implementation IOBluetoothDevice {
    BluetoothDeviceAddress _address;
}
+ (instancetype)deviceWithAddress:(const BluetoothDeviceAddress *)address {
    if (!address) return nil;
    IOBluetoothDevice *d = [self new];
    d->_address = *address;
    return d;
}
/* "00-11-22-aa-bb-cc", or with colons, or with nothing between. */
+ (instancetype)deviceWithAddressString:(NSString *)string {
    BluetoothDeviceAddress a = {{0}};
    unsigned digits = 0;
    for (const char *c = string.UTF8String ?: ""; *c; c++) {
        if ((*c == '-' || *c == ':') && digits && digits % 2 == 0) continue;
        if (!isxdigit((unsigned char)*c) || digits == 12) return nil;
        a.data[digits / 2] = (uint8_t)(a.data[digits / 2] << 4 | (isdigit((unsigned char)*c) ? *c - '0' : tolower(*c) - 'a' + 10));
        digits++;
    }
    return digits == 12 ? [self deviceWithAddress:&a] : nil;
}
+ (NSArray *)pairedDevices { return @[]; }
+ (NSArray *)favoriteDevices { return @[]; }
+ (NSArray *)recentDevices:(unsigned long)count { return @[]; }
+ (id)registerForConnectNotifications:(id)observer selector:(SEL)selector { return nil; }
- (id)copyWithZone:(NSZone *)zone { return self; }
- (BOOL)isEqual:(id)o { return [o isKindOfClass:[IOBluetoothDevice class]] && !memcmp(&((IOBluetoothDevice *)o)->_address, &_address, sizeof _address); }
- (NSUInteger)hash { return (NSUInteger)_address.data[3] << 16 | (NSUInteger)_address.data[4] << 8 | _address.data[5]; }
- (const BluetoothDeviceAddress *)getAddress { return &_address; }
- (NSString *)addressString {
    const uint8_t *a = _address.data;
    return [NSString stringWithFormat:@"%02x-%02x-%02x-%02x-%02x-%02x", a[0], a[1], a[2], a[3], a[4], a[5]];
}
- (NSString *)name { return nil; }
- (NSString *)nameOrAddress { return self.addressString; }
- (NSArray *)services { return nil; }
- (BOOL)isConnected { return NO; }
- (BOOL)isPaired { return NO; }
- (IOReturn)openConnection { return NO_DEVICE; }
- (IOReturn)closeConnection { return SUCCESS; }
- (IOReturn)performSDPQuery:(id)target { return NO_DEVICE; }
- (IOBluetoothSDPServiceRecord *)getServiceRecordForUUID:(IOBluetoothSDPUUID *)uuid { return nil; }
@end

@implementation IOBluetoothDeviceInquiry
+ (instancetype)inquiryWithDelegate:(id)delegate { return [[self alloc] initWithDelegate:delegate]; }
- (instancetype)initWithDelegate:(id)delegate {
    if ((self = [super init])) {
        _delegate = delegate;
        _inquiryLength = 10;
        _updateNewDeviceNames = YES;
    }
    return self;
}
- (IOReturn)start { return NO_DEVICE; }
- (IOReturn)stop { return SUCCESS; }
- (NSArray *)foundDevices { return @[]; }
- (void)clearFoundDevices {}
@end
/* No channel is ever opened to tell of. */
@implementation IOBluetoothL2CAPChannel
+ (id)registerForChannelOpenNotifications:(id)object selector:(SEL)selector { return nil; }
@end
@implementation IOBluetoothRFCOMMChannel
+ (id)registerForChannelOpenNotifications:(id)object selector:(SEL)selector { return nil; }
@end
