// NSNetService: TXT records, and failure reported to delegates.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface Listener : NSObject <NSNetServiceDelegate, NSNetServiceBrowserDelegate>
@property NSMutableArray *heard;
@end
@implementation Listener
- (void)netService:(NSNetService *)s didNotPublish:(NSDictionary *)e { [self.heard addObject:e[NSNetServicesErrorCode]]; }
- (void)netService:(NSNetService *)s didNotResolve:(NSDictionary *)e { [self.heard addObject:e[NSNetServicesErrorCode]]; }
- (void)netServiceBrowser:(NSNetServiceBrowser *)b didNotSearch:(NSDictionary *)e { [self.heard addObject:e[NSNetServicesErrorCode]]; }
@end

int main(void) {
    @autoreleasepool {
        NSData *text = [@"/a=b" dataUsingEncoding:NSUTF8StringEncoding];
        NSData *record = [NSNetService dataFromTXTRecordDictionary:@{@"path" : text, @"on" : (id)NSNull.null, @"empty" : NSData.data}];
        CHECK([record isEqual:[NSData dataWithBytes:"\6empty=\2on\11path=/a=b" length:20]]);
        NSDictionary *read = [NSNetService dictionaryFromTXTRecordData:record];
        CHECK(read.count == 3 && [read[@"path"] isEqual:text] && read[@"on"] == NSNull.null && [read[@"empty"] length] == 0);
        CHECK([NSNetService dictionaryFromTXTRecordData:[NSData dataWithBytes:"\11ab" length:3]].count == 0);

        Listener *listener = [Listener new];
        listener.heard = [NSMutableArray array];
        NSNetService *service = [[NSNetService alloc] initWithDomain:@"" type:@"_http._tcp." name:@"Test" port:8080];
        NSNetServiceBrowser *browser = [NSNetServiceBrowser new];
        service.delegate = listener;
        browser.delegate = listener;
        CHECK(service.port == 8080 && [service.name isEqualToString:@"Test"] && !service.addresses);
        [service publish];
        [service resolveWithTimeout:1];
        [browser searchForServicesOfType:@"_http._tcp." inDomain:@""];
        CHECK(!listener.heard.count);
        for (int i = 0; i < 100 && listener.heard.count < 3; i++)
            [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        CHECK([listener.heard isEqual:(@[ @-72000, @-72000, @-72000 ])]);
    }
    puts("netservice ok");
    return 0;
}
