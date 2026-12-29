// CoreWLAN without Wi-Fi hardware, and the networks' passwords in the keychain.
#import <CoreWLAN/CoreWLAN.h>
#include <stdio.h>
#include <stdlib.h>
#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

int main(void) {
    @autoreleasepool {
        CWWiFiClient *client = [CWWiFiClient sharedWiFiClient];
        CHECK(client && client == [CWWiFiClient sharedWiFiClient]);
        CHECK(!client.interface && !client.interfaces.count && ![client interfaceWithName:@"en0"]);
        CHECK(![CWInterface interface] && ![[CWInterface alloc] initWithInterfaceName:@"en0"]);

        NSData *ssid = [[NSString stringWithFormat:@"net-%@", [NSUUID UUID].UUIDString] dataUsingEncoding:NSUTF8StringEncoding];
        NSString *password = @"old";
        CHECK(CWKeychainFindWiFiPassword(kCWKeychainDomainUser, ssid, &password) == -25300 && !password);
        CHECK(CWKeychainSetWiFiPassword(kCWKeychainDomainUser, ssid, @"one") == 0);
        CHECK(CWKeychainSetWiFiPassword(kCWKeychainDomainUser, ssid, @"two") == 0);
        CHECK(CWKeychainFindWiFiPassword(kCWKeychainDomainUser, ssid, &password) == 0 && [password isEqual:@"two"]);
        CHECK(CWKeychainDeleteWiFiPassword(kCWKeychainDomainUser, ssid) == 0);
        CHECK(CWKeychainDeleteWiFiPassword(kCWKeychainDomainUser, ssid) == -25300);
        printf("corewlan ok\n");
    }
    return 0;
}
