#import <Foundation/Foundation.h>
#include <string.h>

int main(void) {
    @autoreleasepool {
        NSString *str = @"café";
        char exact[6], shortBuf[5];
        if (![str getCString:exact maxLength:sizeof(exact) encoding:NSUTF8StringEncoding] ||
            strcmp(exact, "caf\xc3\xa9")) return 1;
        if ([str getCString:shortBuf maxLength:sizeof(shortBuf) encoding:NSUTF8StringEncoding] ||
            [str getCString:exact maxLength:sizeof(exact) encoding:NSASCIIStringEncoding]) return 2;
        if (![@"" getCString:exact maxLength:1 encoding:NSUTF8StringEncoding] || exact[0])
            return 3;
    }
    return 0;
}
