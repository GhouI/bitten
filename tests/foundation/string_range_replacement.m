#import <Foundation/Foundation.h>
#include <stdio.h>

int main(void) {
    @autoreleasepool {
        NSMutableString *original = [NSMutableString stringWithString:@"A😀Z"];
        NSString *s = [original stringByReplacingCharactersInRange:NSMakeRange(1, 2) withString:@"猫"];
        if (![s isEqualToString:@"A猫Z"] || ![original isEqualToString:@"A😀Z"] ||
            ![[s stringByReplacingCharactersInRange:NSMakeRange(3, 0) withString:@"!"] isEqualToString:@"A猫Z!"] ||
            ![[s stringByReplacingCharactersInRange:NSMakeRange(0, 3) withString:@""] isEqualToString:@""])
            return 1;
        [original appendString:@"!"];
        if (![s isEqualToString:@"A猫Z"]) return 2;
        puts("PASS UTF-16 range replacement and immutable result");
        return 0;
    }
}
