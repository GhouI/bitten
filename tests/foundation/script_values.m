// A property's members by index, name and identifier, as scripts reach them:
// through the object's own methods for the key, else key-value coding.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface Word : NSObject
@property NSString *name;
@property NSNumber *uniqueID;
@end
@implementation Word
+ (Word *)named:(NSString *)name id:(int)n {
    Word *w = [Word new];
    w.name = name;
    w.uniqueID = @(n);
    return w;
}
@end
@interface Page : NSObject
@property NSArray *words;
@property NSString *title;
@end
@implementation Page
@end
@interface OwnPage : Page
@property NSMutableArray *calls;
@end
@implementation OwnPage
- (id)valueInWordsAtIndex:(NSUInteger)i { return [NSString stringWithFormat:@"own %lu", (unsigned long)i]; }
- (id)valueInWordsWithName:(NSString *)n { return [@"own " stringByAppendingString:n]; }
- (void)insertInWords:(id)w { [self.calls addObject:@"insert"]; }
- (void)insertInWords:(id)w atIndex:(NSUInteger)i { [self.calls addObject:[NSString stringWithFormat:@"insert %lu", (unsigned long)i]]; }
- (void)replaceInWords:(id)w atIndex:(NSUInteger)i { [self.calls addObject:[NSString stringWithFormat:@"replace %lu", (unsigned long)i]]; }
- (void)removeFromWordsAtIndex:(NSUInteger)i { [self.calls addObject:[NSString stringWithFormat:@"remove %lu", (unsigned long)i]]; }
- (id)coerceValueForTitle:(id)v { return [v description]; }
@end

int main(void) {
    @autoreleasepool {
        Word *a = [Word named:@"a" id:1], *b = [Word named:@"b" id:2], *c = [Word named:@"c" id:3];
        Page *p = [Page new];
        p.words = @[a, b];
        p.title = @"T";
        CHECK([p valueAtIndex:1 inPropertyWithKey:@"words"] == b);
        CHECK([[p valueAtIndex:0 inPropertyWithKey:@"title"] isEqual:@"T"]);
        CHECK([p valueWithName:@"b" inPropertyWithKey:@"words"] == b);
        CHECK(![p valueWithName:@"z" inPropertyWithKey:@"words"]);
        CHECK([p valueWithUniqueID:@1 inPropertyWithKey:@"words"] == a);
        [p insertValue:c inPropertyWithKey:@"words"];
        CHECK(([p.words isEqual:@[a, b, c]]));
        [p removeValueAtIndex:0 fromPropertyWithKey:@"words"];
        [p insertValue:a atIndex:1 inPropertyWithKey:@"words"];
        CHECK(([p.words isEqual:@[b, a, c]]));
        [p replaceValueAtIndex:2 inPropertyWithKey:@"words" withValue:b];
        CHECK(([p.words isEqual:@[b, a, b]]));
        CHECK([[p coerceValue:@5 forKey:@"title"] isEqual:@5]);

        OwnPage *o = [OwnPage new];
        o.calls = [NSMutableArray array];
        CHECK([[o valueAtIndex:4 inPropertyWithKey:@"words"] isEqual:@"own 4"]);
        CHECK([[o valueWithName:@"n" inPropertyWithKey:@"words"] isEqual:@"own n"]);
        [o insertValue:a inPropertyWithKey:@"words"];
        [o insertValue:a atIndex:3 inPropertyWithKey:@"words"];
        [o replaceValueAtIndex:2 inPropertyWithKey:@"words" withValue:a];
        [o removeValueAtIndex:1 fromPropertyWithKey:@"words"];
        CHECK(([o.calls isEqual:@[@"insert", @"insert 3", @"replace 2", @"remove 1"]]));
        CHECK([[o coerceValue:@5 forKey:@"title"] isEqual:@"5"]);
        puts("script values ok");
    }
    return 0;
}
