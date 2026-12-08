#import <Foundation/Foundation.h>
#include <stdio.h>

@protocol BNFoundationProtocolFixture
- (void)work;
@end

int main(void) {
    @autoreleasepool {
        Protocol *p = @protocol(BNFoundationProtocolFixture);
        if (![NSStringFromProtocol(p) isEqualToString:@"BNFoundationProtocolFixture"] ||
            NSProtocolFromString(@"BNFoundationProtocolFixture") != p ||
            NSStringFromProtocol(nil) || NSProtocolFromString(nil) ||
            NSProtocolFromString(@"") || NSProtocolFromString(@"BNNonexistentProtocol"))
            return 1;
        puts("PASS Foundation protocol name round trip and missing inputs");
        return 0;
    }
}
