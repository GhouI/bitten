#import <AppKit/AppKit.h>
#include <stdlib.h>
#include <stdio.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %d: %s\n", __LINE__, #c); exit(1); } } while (0)

int PasteboardCreate(CFStringRef, CFTypeRef *);
int PasteboardCopyName(CFTypeRef, CFStringRef *);
int PasteboardClear(CFTypeRef);
unsigned int PasteboardSynchronize(CFTypeRef);
int PasteboardGetItemCount(CFTypeRef, unsigned int *);
int PasteboardSetPromiseKeeper(CFTypeRef, int (*)(CFTypeRef, const void *, CFStringRef, void *), void *);

static int keep_promise(CFTypeRef board, const void *item, CFStringRef flavor, void *context) {
    (void)board; (void)item; (void)flavor; (void)context;
    return 0;
}

int main(void) {
    @autoreleasepool {
        NSString *name = @"org.bitten.test-pasteboard";
        CFTypeRef board = NULL;
        CHECK(PasteboardCreate((__bridge CFStringRef)name, &board) == 0 && board);
        CFStringRef copied = NULL;
        CHECK(PasteboardCopyName(board, &copied) == 0 && CFEqual(copied, (__bridge CFStringRef)name));
        CFRelease(copied);
        CHECK(PasteboardClear(board) == 0 && PasteboardSynchronize(board) == 2);
        CHECK(PasteboardSetPromiseKeeper(board, keep_promise, NULL) == -4);
        unsigned int count = 42;
        CHECK(PasteboardGetItemCount(board, &count) == 0 && count == 0);
        NSPasteboard *cocoa = [NSPasteboard pasteboardWithName:name];
        CHECK([cocoa writeObjects:@[@"test-only audio metadata"]]);
        CHECK(PasteboardSynchronize(board) == 1);
        CHECK(PasteboardGetItemCount(board, &count) == 0 && count == 1);
        CHECK(PasteboardClear(board) == 0 && cocoa.pasteboardItems.count == 0);
        CFRelease(board);
        [cocoa releaseGlobally];
    }
    puts("Carbon pasteboard bridge ok");
    return 0;
}
