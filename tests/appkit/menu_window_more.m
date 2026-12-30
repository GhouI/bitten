/* Menu items' identifiers and section headers, what windows can do and their
 * limits, and files promised in a drag. */
#import <AppKit/AppKit.h>
#include <float.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

/* (Swift has it under another name, so the shared header leaves it out) */
@interface NSMenuItem (Headers)
+ (instancetype)sectionHeaderWithTitle:(NSString *)title;
@end

@interface Promiser : NSObject <NSFilePromiseProviderDelegate>
@end
@implementation Promiser
- (NSString *)filePromiseProvider:(NSFilePromiseProvider *)p fileNameForType:(NSString *)type { return @"note.txt"; }
- (void)filePromiseProvider:(NSFilePromiseProvider *)p writePromiseToURL:(NSURL *)url completionHandler:(void (^)(NSError *))done {
    NSError *error = nil;
    [@"promised" writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:&error];
    done(error);
}
@end

static void menus(void) {
    NSMenu *menu = [[NSMenu alloc] initWithTitle:@"M"];
    NSMenuItem *a = [menu addItemWithTitle:@"A" action:NULL keyEquivalent:@""], *b = [menu addItemWithTitle:@"B" action:NULL keyEquivalent:@""];
    CHECK(!a.identifier);
    a.identifier = @"item.a";
    CHECK([a.identifier isEqual:@"item.a"] && [[(NSMenuItem *)[a copy] identifier] isEqual:@"item.a"]);
    NSMenuItem *back = [NSKeyedUnarchiver unarchiveObjectWithData:[NSKeyedArchiver archivedDataWithRootObject:a]];
    CHECK([back.identifier isEqual:@"item.a"]);
    NSMenuItem *header = [NSMenuItem sectionHeaderWithTitle:@"H"];
    CHECK(header.isSectionHeader && !header.enabled && !a.isSectionHeader && ((NSMenuItem *)[header copy]).isSectionHeader);
    menu.selectedItems = @[b];
    CHECK(b.state == NSControlStateValueOn && a.state == NSControlStateValueOff && [menu.selectedItems isEqual:@[b]]);
}

static void windows(void) {
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 100)
        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable backing:NSBackingStoreBuffered defer:YES];
    CHECK(w.hasTitleBar && w.hasCloseBox && !w.resizable && !w.miniaturizable && !w.zoomable && !w.modalPanel);
    w.styleMask |= NSWindowStyleMaskResizable | NSWindowStyleMaskMiniaturizable;
    CHECK(w.resizable && w.miniaturizable && w.zoomable);
    CHECK(NSEqualSizes(w.minFullScreenContentSize, NSZeroSize) && w.maxFullScreenContentSize.width == FLT_MAX);
    w.minFullScreenContentSize = NSMakeSize(300, 200);
    CHECK(NSEqualSizes(w.minFullScreenContentSize, NSMakeSize(300, 200)));

    NSTitlebarAccessoryViewController *one = [NSTitlebarAccessoryViewController new], *two = [NSTitlebarAccessoryViewController new];
    [w addTitlebarAccessoryViewController:one];
    [w insertTitlebarAccessoryViewController:two atIndex:0];
    CHECK(w.titlebarAccessoryViewControllers.count == 2 && w.titlebarAccessoryViewControllers[0] == two);

    [w saveFrameUsingName:@"BNMore"];
    CHECK([w setFrameUsingName:@"BNMore"]);
    [NSWindow removeFrameUsingName:@"BNMore"];
    CHECK(![w setFrameUsingName:@"BNMore"]);

    __block int calls = 0;
    [w trackEventsMatchingMask:NSEventMaskKeyDown timeout:0.02 mode:NSEventTrackingRunLoopMode handler:^(NSEvent *e, BOOL *stop) {
        CHECK(!e);
        *stop = ++calls == 2;
    }];
    CHECK(calls == 2);
}

static void promises(void) {
    Promiser *promiser = [Promiser new];
    NSPasteboard *board = [NSPasteboard pasteboardWithUniqueName];
    [board clearContents];
    [board writeObjects:@[[[NSFilePromiseProvider alloc] initWithFileType:@"public.plain-text" delegate:promiser]]];
    CHECK([board availableTypeFromArray:NSFilePromiseReceiver.readableDraggedTypes]);
    NSArray<NSFilePromiseReceiver *> *got = [board readObjectsForClasses:@[NSFilePromiseReceiver.class] options:nil];
    CHECK(got.count == 1 && [got[0].fileTypes isEqual:@[@"public.plain-text"]] && got[0].fileNames.count == 0);

    NSURL *folder = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString]];
    CHECK([NSFileManager.defaultManager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:NULL]);
    for (NSString *expected in @[@"note.txt", @"note 2.txt"]) { /* the second does not take the first's place */
        __block NSURL *made = nil;
        [got[0] receivePromisedFilesAtDestination:folder options:@{} operationQueue:NSOperationQueue.mainQueue reader:^(NSURL *url, NSError *e) {
            CHECK(!e);
            made = url;
        }];
        for (int i = 0; i < 300 && !made; i++) [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        CHECK([made.lastPathComponent isEqual:expected] && [got[0].fileNames isEqual:@[expected]]);
        CHECK([[NSString stringWithContentsOfURL:made encoding:NSUTF8StringEncoding error:NULL] isEqual:@"promised"]);
    }
    [NSFileManager.defaultManager removeItemAtURL:folder error:NULL];
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        menus();
        windows();
        promises();
    }
    puts("menu_window_more ok");
    return 0;
}
