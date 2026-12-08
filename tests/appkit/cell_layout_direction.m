#import <AppKit/AppKit.h>
#import <AppKit/AppKitCells.h>
#include <stdio.h>

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSCell *cell = [[NSCell alloc] initTextCell:@"sample"];
        if (cell.userInterfaceLayoutDirection != NSApp.userInterfaceLayoutDirection) return 1;
        cell.userInterfaceLayoutDirection = NSUserInterfaceLayoutDirectionRightToLeft;
        NSCell *copy = [cell copy];
        if (copy.userInterfaceLayoutDirection != NSUserInterfaceLayoutDirectionRightToLeft) return 2;
        cell.userInterfaceLayoutDirection = NSUserInterfaceLayoutDirectionLeftToRight;
        if (cell.userInterfaceLayoutDirection != NSUserInterfaceLayoutDirectionLeftToRight ||
            copy.userInterfaceLayoutDirection != NSUserInterfaceLayoutDirectionRightToLeft) return 3;
        puts("AppKit cell layout direction ok");
    }
    return 0;
}
