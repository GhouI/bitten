/* Cocoa VLC initializes arrays with per-item copying. */
#import <Foundation/Foundation.h>

int main(void) {
    @autoreleasepool {
        NSMutableString *name = [NSMutableString stringWithString:@"original"];
        NSArray *source = @[ name ];
        NSArray *shared = [[NSArray alloc] initWithArray:source copyItems:NO];
        NSArray *copied = [[NSArray alloc] initWithArray:source copyItems:YES];
        if (shared.firstObject != name || copied.firstObject == name) return 1;
        [name appendString:@" updated"];
        if (![shared.firstObject isEqualToString:@"original updated"] ||
            ![copied.firstObject isEqualToString:@"original"]) return 2;
        NSMutableArray *mutable = [[NSMutableArray alloc] initWithArray:source copyItems:YES];
        [mutable addObject:@"another"];
        if (mutable.count != 2) return 3;
    }
    return 0;
}
