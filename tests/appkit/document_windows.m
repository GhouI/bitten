/* A document and its window controllers know each other: the window's title
 * follows the document, actions reach the document, and the document closes
 * with its last window or with one that asks for it. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface NSDocument : NSObject
@property (copy) NSString *displayName;
@property (readonly, copy) NSArray<NSWindowController *> *windowControllers;
- (void)addWindowController:(NSWindowController *)controller;
- (void)close;
@end
@interface NSDocumentController (Documents)
@property (readonly, copy) NSArray<NSDocument *> *documents;
- (void)addDocument:(NSDocument *)document;
@end

static int closed;
@interface Document : NSDocument
@end
@implementation Document
- (void)close {
    closed++;
    [super close];
}
- (void)exportIt:(id)sender {}
@end

static NSWindowController *controller(Document *document) {
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(50, 50, 200, 100) styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
                                                backing:NSBackingStoreBuffered defer:NO];
    w.releasedWhenClosed = NO;
    NSWindowController *c = [[NSWindowController alloc] initWithWindow:w];
    [document addWindowController:c];
    return c;
}
static Document *document(void) {
    Document *d = [Document new];
    d.displayName = @"Plan";
    [[NSDocumentController sharedDocumentController] addDocument:d];
    return d;
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSDocumentController *all = [NSDocumentController sharedDocumentController];
        Document *d = document();
        NSWindowController *one = controller(d), *two = controller(d);
        CHECK(one.document == d && [one.window.title isEqual:@"Plan"] && d.windowControllers.count == 2);
        [one setDocumentEdited:YES];
        CHECK(one.window.documentEdited && !two.window.documentEdited);
        [one.window makeKeyAndOrderFront:nil];
        CHECK([NSApp targetForAction:@selector(exportIt:)] == d);
        [one.window close];
        CHECK(!closed && !one.document && d.windowControllers.count == 1 && all.documents.count == 1);
        [two.window close];
        CHECK(closed == 1 && !two.document && !all.documents.count);

        d = document();
        one = controller(d);
        two = controller(d);
        [two.window orderFront:nil];
        one.shouldCloseDocument = YES;
        [one.window close];
        CHECK(closed == 2 && !two.window.visible && !all.documents.count);
    }
    puts("document_windows ok");
    return 0;
}
