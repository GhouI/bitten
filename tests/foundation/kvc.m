// Foundation: -valueForKey: finds a key's getter (key, isKey, getKey) or
// object ivar (_key, key) per class, and keeps answering correctly when the
// same key is asked of different classes and of subclasses, again and again.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

@interface Plain : NSObject {
  @public
    NSString *_label;
    id note;
}
@property BOOL flipped;          // isFlipped is not its getter here: flipped is
@property (getter=isOpen) BOOL open;
@property double width;
- (NSString *)getTitle;
@end
@implementation Plain
- (NSString *)getTitle { return @"title"; }
@end

@interface Other : NSObject
@property (copy) NSString *label; // same key, a getter this time
@end
@implementation Other
@end

@interface Sub : Plain
@end
@implementation Sub
- (NSString *)getTitle { return @"sub title"; }
@end

@interface Strict : NSObject
@end
@implementation Strict
- (id)valueForUndefinedKey:(NSString *)key { return [@"undefined " stringByAppendingString:key]; }
@end

int main(void) {
    @autoreleasepool {
        Plain *p = [Plain new];
        Other *o = [Other new];
        Sub *s = [Sub new];
        p->_label = @"ivar";
        p->note = @"bare ivar";
        p.flipped = YES;
        p.open = YES;
        p.width = 2.5;
        o.label = @"getter";
        s->_label = @"sub ivar";
        for (int round = 0; round < 3; round++) {
            CHECK([[p valueForKey:@"label"] isEqual:@"ivar"]);
            CHECK([[o valueForKey:@"label"] isEqual:@"getter"]);
            CHECK([[s valueForKey:@"label"] isEqual:@"sub ivar"]);
            CHECK([[p valueForKey:@"note"] isEqual:@"bare ivar"]);
            CHECK([[p valueForKey:@"flipped"] boolValue]);
            CHECK([[p valueForKey:@"open"] boolValue]);
            CHECK([[p valueForKey:@"width"] doubleValue] == 2.5);
            CHECK([[p valueForKey:@"title"] isEqual:@"title"]);
            CHECK([[s valueForKey:@"title"] isEqual:@"sub title"]);
            CHECK([[[Strict new] valueForKey:@"nothing"] isEqual:@"undefined nothing"]);
            p.open = NO;
            CHECK(![[p valueForKey:@"open"] boolValue]);
            p.open = YES;
        }
        // a key built at run time (not a literal) finds the same getter
        NSString *k = [NSString stringWithFormat:@"%s", "width"];
        CHECK([[p valueForKey:k] doubleValue] == 2.5);
    }
    puts("foundation kvc ok");
    return 0;
}
