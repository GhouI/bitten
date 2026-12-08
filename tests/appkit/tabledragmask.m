#import <AppKit/AppKit.h>
#include <stdio.h>
#define CHECK(x) do { if (!(x)) { printf("FAIL %d\n", __LINE__); return 1; } } while (0)
int main(void) {
    @autoreleasepool {
        NSOutlineView *view = [[NSOutlineView alloc] initWithFrame:NSMakeRect(0,0,50,50)];
        [view setDraggingSourceOperationMask:NSDragOperationCopy forLocal:NO];
        [view setDraggingSourceOperationMask:NSDragOperationMove forLocal:YES];
        CHECK([view draggingSession:nil sourceOperationMaskForDraggingContext:NSDraggingContextOutsideApplication] == NSDragOperationCopy);
        CHECK([view draggingSession:nil sourceOperationMaskForDraggingContext:NSDraggingContextWithinApplication] == NSDragOperationMove);
        [view setDraggingSourceOperationMask:NSDragOperationNone forLocal:YES];
        CHECK([view draggingSession:nil sourceOperationMaskForDraggingContext:NSDraggingContextWithinApplication] == NSDragOperationNone);
    }
    return 0;
}
