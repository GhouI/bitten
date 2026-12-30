/* NSStringFromProtocol and NSProtocolFromString round-trip and edge cases. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

@protocol BNTestProtocolFixture
- (void)performWork;
@end

int main(void) {
    @autoreleasepool {
        Protocol *p = @protocol(BNTestProtocolFixture);
        CHECK([NSStringFromProtocol(p) isEqualToString:@"BNTestProtocolFixture"]);
        CHECK(NSProtocolFromString(@"BNTestProtocolFixture") == p);

        Protocol *copying = @protocol(NSCopying);
        CHECK([NSStringFromProtocol(copying) isEqualToString:@"NSCopying"]);
        CHECK(NSProtocolFromString(@"NSCopying") == copying);

        CHECK(NSStringFromProtocol(NULL) == nil);
        CHECK(NSProtocolFromString(nil) == NULL);
        CHECK(NSProtocolFromString(@"") == NULL);
        CHECK(NSProtocolFromString(@"BNNonexistentProtocolName") == NULL);
        /* documented protocols are there once their framework is */
        CHECK(NSProtocolFromString(@"NSURLSessionDownloadDelegate") != NULL);
        CHECK(NSProtocolFromString(@"NSToolbarItemValidation") == NULL);
    }
    puts("protocol_names ok");
    return 0;
}
