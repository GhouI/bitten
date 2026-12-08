/* VLC's Cocoa interface uses the variadic instance array initializer. */
#import <Foundation/Foundation.h>

int main(void) {
    @autoreleasepool {
        NSArray *values = [[NSArray alloc] initWithObjects:@"one", @"two", @3, @"four", @"five",
                          @"six", @"seven", @"eight", nil];
        if (values.count != 8 || ![values[0] isEqual:@"one"] ||
            ![values[2] isEqual:@3] || ![values.lastObject isEqual:@"eight"]) return 1;
        if ([[[NSArray alloc] initWithObjects:nil, nil] count] != 0) return 2;
        NSMutableArray *mutable = [[NSMutableArray alloc] initWithObjects:@"x", nil];
        [mutable addObject:@"y"];
        if (mutable.count != 2 || ![mutable.lastObject isEqual:@"y"]) return 3;
    }
    return 0;
}
