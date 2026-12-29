/* bitten SDK: CoreWLAN, a Mac's Wi-Fi interfaces. */
#ifndef BITTEN_COREWLAN_H
#define BITTEN_COREWLAN_H
#import <Foundation/Foundation.h>

#pragma clang assume_nonnull begin

typedef NS_ENUM(NSInteger, CWEventType) {
    CWEventTypeNone = 0,
    CWEventTypePowerDidChange = 1,
    CWEventTypeSSIDDidChange = 2,
    CWEventTypeBSSIDDidChange = 3,
    CWEventTypeCountryCodeDidChange = 4,
    CWEventTypeLinkDidChange = 5,
    CWEventTypeLinkQualityDidChange = 6,
    CWEventTypeModeDidChange = 7,
    CWEventTypeScanCacheUpdated = 8,
};
typedef NS_ENUM(NSInteger, CWKeychainDomain) {
    kCWKeychainDomainNone = 0,
    kCWKeychainDomainUser = 1,
    kCWKeychainDomainSystem = 2,
};

@interface CWInterface : NSObject
+ (nullable NSSet<NSString *> *)interfaceNames;
+ (nullable instancetype)interface;
+ (nullable instancetype)interfaceWithName:(nullable NSString *)name;
- (nullable instancetype)initWithInterfaceName:(nullable NSString *)name;
@end

@interface CWWiFiClient : NSObject
+ (CWWiFiClient *)sharedWiFiClient;
+ (nullable NSArray<NSString *> *)interfaceNames;
@property (nullable, weak) id delegate;
- (nullable CWInterface *)interface;
- (nullable CWInterface *)interfaceWithName:(nullable NSString *)name;
- (nullable NSArray<CWInterface *> *)interfaces;
- (BOOL)startMonitoringEventWithType:(CWEventType)type error:(NSError **)error;
- (BOOL)stopMonitoringEventWithType:(CWEventType)type error:(NSError **)error;
- (BOOL)stopMonitoringAllEventsAndReturnError:(NSError **)error;
@end

int CWKeychainFindWiFiPassword(CWKeychainDomain domain, NSData *ssid, NSString *_Nullable *_Nullable password);
int CWKeychainSetWiFiPassword(CWKeychainDomain domain, NSData *ssid, NSString *password);
int CWKeychainDeleteWiFiPassword(CWKeychainDomain domain, NSData *ssid);

#pragma clang assume_nonnull end
#endif
