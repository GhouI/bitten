/* A menu item's represented object goes with it into copies and archives. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

int main(void) {
    @autoreleasepool {
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:@"One" action:NULL keyEquivalent:@""];
        CHECK(!item.representedObject);
        NSArray *object = @[ @1, @"two" ];
        item.representedObject = object;
        CHECK(item.representedObject == object);

        NSMenuItem *copy = [item copy];
        CHECK(copy.representedObject == object);
        copy.representedObject = nil;
        CHECK(!copy.representedObject && item.representedObject == object);

        NSMenu *menu = [[NSMenu alloc] initWithTitle:@"m"];
        [menu addItem:item];
        CHECK([[menu copy] indexOfItemWithRepresentedObject:object] == 0);

        NSData *data = [NSKeyedArchiver archivedDataWithRootObject:item requiringSecureCoding:NO error:NULL];
        NSKeyedUnarchiver *reader = [[NSKeyedUnarchiver alloc] initForReadingFromData:data error:NULL];
        reader.requiresSecureCoding = NO;
        NSMenuItem *read = [reader decodeObjectForKey:NSKeyedArchiveRootObjectKey];
        CHECK([read.title isEqualToString:@"One"] && [read.representedObject isEqual:object]);
    }
    puts("menu item object ok");
    return 0;
}
