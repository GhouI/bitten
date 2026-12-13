/* Carbon Pasteboard Manager <-> AppKit NSPasteboard bidirectional bridge. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %d: %s\n", __LINE__, #c); exit(1); } } while (0)

typedef unsigned long ItemCount;
typedef void *PasteboardItemID;

unsigned long PasteboardGetTypeID(void);
int PasteboardCreate(CFStringRef, CFTypeRef *);
int PasteboardCopyName(CFTypeRef, CFStringRef *);
int PasteboardClear(CFTypeRef);
unsigned int PasteboardSynchronize(CFTypeRef);
int PasteboardGetItemCount(CFTypeRef, ItemCount *);
int PasteboardGetItemIdentifier(CFTypeRef, CFIndex, PasteboardItemID *);
int PasteboardCopyItemFlavors(CFTypeRef, PasteboardItemID, CFArrayRef *);
int PasteboardGetItemFlavorFlags(CFTypeRef, PasteboardItemID, CFStringRef, unsigned int *);
int PasteboardCopyItemFlavorData(CFTypeRef, PasteboardItemID, CFStringRef, CFDataRef *);
int PasteboardPutItemFlavor(CFTypeRef, PasteboardItemID, CFStringRef, CFDataRef, unsigned int);
int PasteboardSetPromiseKeeper(CFTypeRef, int (*)(CFTypeRef, PasteboardItemID, CFStringRef, void *), void *);
int PasteboardResolvePromises(CFTypeRef);

static int keep_promise(CFTypeRef board, PasteboardItemID item, CFStringRef flavor, void *context) {
    (void)board; (void)item; (void)flavor; (void)context;
    return 0;
}

int main(void) {
    @autoreleasepool {
        NSString *name = @"org.bitten.test-pasteboard";
        CFTypeRef board = NULL;
        CHECK(PasteboardCreate(NULL, NULL) == -50);
        CHECK(PasteboardCreate((__bridge CFStringRef)name, &board) == 0 && board);
        CHECK(CFGetTypeID(board) == PasteboardGetTypeID());

        CFStringRef copied = NULL;
        CHECK(PasteboardCopyName(board, &copied) == 0 && CFEqual(copied, (__bridge CFStringRef)name));
        CFRelease(copied);

        /* Clear grants ownership and empties the pasteboard */
        CHECK(PasteboardClear(board) == 0 && PasteboardSynchronize(board) == 2);
        CHECK(PasteboardSetPromiseKeeper(board, keep_promise, NULL) == -4);
        CHECK(PasteboardResolvePromises(board) == 0);
        ItemCount count = 42;
        CHECK(PasteboardGetItemCount(board, &count) == 0 && count == 0);

        /* Put flavors from Carbon and verify AppKit reads them */
        const char *hello = "hello carbon";
        const char *html = "<b>hello</b>";
        CFDataRef textData = CFDataCreate(NULL, (const uint8_t *)hello, (CFIndex)strlen(hello));
        CFDataRef htmlData = CFDataCreate(NULL, (const uint8_t *)html, (CFIndex)strlen(html));
        PasteboardItemID item1 = (PasteboardItemID)0x101;
        CHECK(PasteboardPutItemFlavor(board, item1, (__bridge CFStringRef)NSPasteboardTypeString, textData, 0) == 0);
        CHECK(PasteboardPutItemFlavor(board, item1, (__bridge CFStringRef)NSPasteboardTypeString, textData, 0) == -25134);
        CHECK(PasteboardPutItemFlavor(board, item1, (__bridge CFStringRef)NSPasteboardTypeHTML, htmlData, 4) == 0);
        CHECK(PasteboardPutItemFlavor(board, item1, (__bridge CFStringRef)@"public.data", NULL, 0) == -25136);
        CFRelease(textData);
        CFRelease(htmlData);

        CHECK(PasteboardGetItemCount(board, &count) == 0 && count == 1);
        PasteboardItemID gotID = NULL;
        CHECK(PasteboardGetItemIdentifier(board, 0, &gotID) == -25131 && gotID == NULL);
        CHECK(PasteboardGetItemIdentifier(board, 2, &gotID) == -25131 && gotID == NULL);
        CHECK(PasteboardGetItemIdentifier(board, 1, &gotID) == 0 && gotID == item1);

        CFArrayRef flavors = NULL;
        CHECK(PasteboardCopyItemFlavors(board, (PasteboardItemID)0x999, &flavors) == -25132 && flavors == NULL);
        CHECK(PasteboardCopyItemFlavors(board, gotID, &flavors) == 0 && flavors && CFArrayGetCount(flavors) == 2);
        CFRelease(flavors);

        unsigned int flg = 99;
        CHECK(PasteboardGetItemFlavorFlags(board, gotID, (__bridge CFStringRef)NSPasteboardTypeHTML, &flg) == 0 && flg == 4);
        CHECK(PasteboardGetItemFlavorFlags(board, gotID, (__bridge CFStringRef)@"no.such.flavor", &flg) == -25133);

        CFDataRef outData = (CFDataRef)1;
        CHECK(PasteboardCopyItemFlavorData(board, gotID, (__bridge CFStringRef)@"no.such.flavor", &outData) == -25133 && outData == NULL);
        CHECK(PasteboardCopyItemFlavorData(board, gotID, (__bridge CFStringRef)NSPasteboardTypeString, &outData) == 0 && outData);
        CHECK(CFDataGetLength(outData) == (CFIndex)strlen(hello) &&
              memcmp(CFDataGetBytePtr(outData), hello, strlen(hello)) == 0);
        CFRelease(outData);

        NSPasteboard *cocoa = [NSPasteboard pasteboardWithName:name];
        CHECK([[cocoa stringForType:NSPasteboardTypeString] isEqualToString:@"hello carbon"]);

        /* External Cocoa write makes Carbon out of sync until PasteboardSynchronize */
        [cocoa clearContents];
        CHECK([cocoa writeObjects:@[@"updated from appkit"]]);
        CFDataRef dummy = CFDataCreate(NULL, (const uint8_t *)"x", 1);
        CHECK(PasteboardPutItemFlavor(board, (PasteboardItemID)0x202, (__bridge CFStringRef)NSPasteboardTypeString, dummy, 0) == -25130);
        CHECK(PasteboardSynchronize(board) == 1);
        /* Synced, but no longer owner -> notPasteboardOwnerErr */
        CHECK(PasteboardPutItemFlavor(board, (PasteboardItemID)0x202, (__bridge CFStringRef)NSPasteboardTypeString, dummy, 0) == -25135);
        CFRelease(dummy);

        CHECK(PasteboardGetItemCount(board, &count) == 0 && count == 1);
        CHECK(PasteboardGetItemIdentifier(board, 1, &gotID) == 0 && gotID != NULL);
        CHECK(PasteboardCopyItemFlavorData(board, gotID, (__bridge CFStringRef)NSPasteboardTypeString, &outData) == 0 && outData);
        CHECK(CFDataGetLength(outData) == 19 && memcmp(CFDataGetBytePtr(outData), "updated from appkit", 19) == 0);
        CFRelease(outData);

        CHECK(PasteboardClear(board) == 0 && cocoa.pasteboardItems.count == 0);
        CFRelease(board);
        [cocoa releaseGlobally];

        /* Unique pasteboard creation */
        CFTypeRef uniq = NULL;
        CHECK(PasteboardCreate(NULL, &uniq) == 0 && uniq);
        CFStringRef uniqName = NULL;
        CHECK(PasteboardCopyName(uniq, &uniqName) == 0 && uniqName);
        CFRelease(uniqName);
        CFRelease(uniq);
    }
    puts("Carbon pasteboard bridge ok");
    return 0;
}
