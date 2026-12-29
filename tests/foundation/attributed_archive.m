// Attributed strings through keyed archives and streams, and the bytes a
// keyed one holds for its runs.
#import <Foundation/Foundation.h>
#import <Foundation/NSArchiver.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

int main(void) {
    @autoreleasepool {
        NSMutableAttributedString *runs = [[NSMutableAttributedString alloc] initWithString:[@"" stringByPaddingToLength:400 withString:@"text " startingAtIndex:0]];
        [runs addAttribute:@"mark" value:@1 range:NSMakeRange(0, 200)];
        [runs addAttribute:@"mark" value:@"two" range:NSMakeRange(200, 10)];
        [runs addAttribute:@"mark" value:@1 range:NSMakeRange(210, 90)];
        NSAttributedString *one = [[NSAttributedString alloc] initWithString:@"one" attributes:@{@"mark" : @1}];
        for (NSAttributedString *s in @[runs, one, [[NSAttributedString alloc] initWithString:@"plain"], [NSAttributedString new]]) {
            BOOL fixed = s != runs;
            NSData *keyed = [NSKeyedArchiver archivedDataWithRootObject:s requiringSecureCoding:YES error:NULL];
            NSAttributedString *back = [NSKeyedUnarchiver unarchivedObjectOfClass:[NSAttributedString class] fromData:keyed error:NULL];
            CHECK([back isEqualToAttributedString:s] && ([back copy] == back) == fixed);
            back = [NSUnarchiver unarchiveObjectWithData:[NSArchiver archivedDataWithRootObject:s]];
            CHECK([back isEqualToAttributedString:s] && ([back copy] == back) == fixed);
        }
        NSDictionary *archive = [NSPropertyListSerialization propertyListWithData:[NSKeyedArchiver archivedDataWithRootObject:runs] options:0 format:NULL error:NULL];
        BOOL found = NO;
        const uint8_t bytes[] = {0xc8, 1, 0, 10, 1, 90, 0, 100, 2};
        for (id object in archive[@"$objects"]) {
            id data = [object isKindOfClass:[NSDictionary class]] ? object[@"NS.data"] : object;
            if ([data isKindOfClass:[NSData class]]) found |= [data isEqualToData:[NSData dataWithBytes:bytes length:sizeof bytes]];
        }
        CHECK(found);
        puts("attributed archive ok");
    }
    return 0;
}
