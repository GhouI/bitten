/* CoreWLAN on a Mac without Wi-Fi: no interface, and so no events. The
 * networks' passwords are keychain items as macOS keeps them, of the
 * service "AirPort" and the network's name as account. */
#import <CoreWLAN/CoreWLAN.h>

extern const CFStringRef kSecClass, kSecClassGenericPassword, kSecAttrService, kSecAttrAccount, kSecReturnData, kSecValueData;
int SecItemCopyMatching(CFDictionaryRef, CFTypeRef *);
int SecItemAdd(CFDictionaryRef, CFTypeRef *);
int SecItemUpdate(CFDictionaryRef, CFDictionaryRef);
int SecItemDelete(CFDictionaryRef);
enum { errSecParam = -50, errSecItemNotFound = -25300 };

@implementation CWInterface
+ (NSSet<NSString *> *)interfaceNames { return [NSSet set]; }
+ (instancetype)interface { return nil; }
+ (instancetype)interfaceWithName:(NSString *)name { return nil; }
- (instancetype)init { return nil; }
- (instancetype)initWithInterfaceName:(NSString *)name { return nil; }
@end

@implementation CWWiFiClient
+ (CWWiFiClient *)sharedWiFiClient {
    static CWWiFiClient *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [self new]; });
    return shared;
}
+ (NSArray<NSString *> *)interfaceNames { return @[]; }
- (CWInterface *)interface { return nil; }
- (CWInterface *)interfaceWithName:(NSString *)name { return nil; }
- (NSArray<CWInterface *> *)interfaces { return @[]; }
- (BOOL)startMonitoringEventWithType:(CWEventType)type error:(NSError **)error { return YES; }
- (BOOL)stopMonitoringEventWithType:(CWEventType)type error:(NSError **)error { return YES; }
- (BOOL)stopMonitoringAllEventsAndReturnError:(NSError **)error { return YES; }
@end

static NSMutableDictionary *item(NSData *ssid) {
    NSString *name = [[NSString alloc] initWithData:ssid encoding:NSUTF8StringEncoding];
    if (!name.length) return nil;
    return [NSMutableDictionary dictionaryWithDictionary:@{
        (__bridge id)kSecClass : (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService : @"AirPort",
        (__bridge id)kSecAttrAccount : name,
    }];
}
int CWKeychainFindWiFiPassword(CWKeychainDomain domain, NSData *ssid, NSString **password) {
    if (password) *password = nil;
    NSMutableDictionary *query = item(ssid);
    if (!query) return errSecParam;
    query[(__bridge id)kSecReturnData] = @YES;
    CFTypeRef found = NULL;
    int status = SecItemCopyMatching((__bridge CFDictionaryRef)query, &found);
    NSData *data = (__bridge_transfer NSData *)found;
    if (!status && password) *password = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    return status;
}
int CWKeychainSetWiFiPassword(CWKeychainDomain domain, NSData *ssid, NSString *password) {
    NSMutableDictionary *query = item(ssid);
    NSData *data = [password dataUsingEncoding:NSUTF8StringEncoding];
    if (!query || !data) return errSecParam;
    int status = SecItemUpdate((__bridge CFDictionaryRef)query, (__bridge CFDictionaryRef)@{(__bridge id)kSecValueData : data});
    if (status != errSecItemNotFound) return status;
    query[(__bridge id)kSecValueData] = data;
    return SecItemAdd((__bridge CFDictionaryRef)query, NULL);
}
int CWKeychainDeleteWiFiPassword(CWKeychainDomain domain, NSData *ssid) {
    NSMutableDictionary *query = item(ssid);
    return query ? SecItemDelete((__bridge CFDictionaryRef)query) : errSecParam;
}
