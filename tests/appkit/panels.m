// Open and save panels over a real directory: listing (folders first,
// hidden files, packages, types), choosing with the mouse and keyboard,
// going into and out of folders, multiple selection, directories, the
// delegate, the extension added when saving, New Folder, and running as a
// modal panel, a sheet, or on its own.
#import <AppKit/AppKit.h>
#include <math.h>
#include <objc/message.h>
#include <stdio.h>
#include <string.h>

@interface DemoSceneVC : NSViewController
@property (strong) NSButton *okButton;
@property int taps;
- (void)onTap:(id)sender;
@end
@implementation DemoSceneVC
- (void)onTap:(id)sender { (void)sender; _taps++; }
@end
#include <stdlib.h>
#include <unistd.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

static NSString *tmp;
static NSString *P(NSString *name) { return [tmp stringByAppendingPathComponent:name]; }

@interface Watcher : NSObject <NSOpenSavePanelDelegate>
@property int moves, changes;
@property NSString *reject;
@end
@implementation Watcher
- (void)panel:(id)sender didChangeToDirectoryURL:(NSURL *)url { self.moves++; }
- (void)panelSelectionDidChange:(id)sender { self.changes++; }
- (BOOL)panel:(id)sender validateURL:(NSURL *)url error:(NSError **)e {
    return !self.reject || ![url.lastPathComponent isEqual:self.reject];
}
@end

static NSScrollView *scroll_of(NSView *v) {
    if ([v isKindOfClass:[NSScrollView class]]) return (NSScrollView *)v;
    for (NSView *s in v.subviews) {
        NSScrollView *r = scroll_of(s);
        if (r) return r;
    }
    return nil;
}
static NSButton *button(NSView *v, NSString *title) {
    if ([v isKindOfClass:[NSButton class]] && [((NSButton *)v).title isEqual:title]) return (NSButton *)v;
    for (NSView *s in v.subviews) {
        NSButton *r = button(s, title);
        if (r) return r;
    }
    return nil;
}

static NSEvent *mouse(NSEventType t, NSWindow *w, NSPoint p, NSInteger clicks, NSEventModifierFlags m) {
    return [NSEvent mouseEventWithType:t location:p modifierFlags:m timestamp:0 windowNumber:w.windowNumber context:nil
                           eventNumber:0 clickCount:clicks pressure:1];
}
/* Clicks row r of the panel's list. */
static void click(NSSavePanel *p, int r, NSInteger clicks, NSEventModifierFlags m) {
    NSScrollView *sv = scroll_of(p.contentView);
    NSClipView *clip = sv.contentView;
    NSRect cf = clip.frame;
    CGFloat listY = r * 20 + 10 - clip.bounds.origin.y;
    NSPoint at = NSMakePoint(sv.frame.origin.x + cf.origin.x + 30, sv.frame.origin.y + cf.origin.y + cf.size.height - listY);
    [p sendEvent:mouse(NSEventTypeLeftMouseDown, p, at, clicks, m)];
    [p sendEvent:mouse(NSEventTypeLeftMouseUp, p, at, clicks, m)];
}
static void key(NSWindow *w, unsigned short code, NSString *chars) {
    [w sendEvent:[NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
                              windowNumber:w.windowNumber context:nil characters:chars charactersIgnoringModifiers:chars
                                 isARepeat:NO keyCode:code]];
}

int main(void) {
    [NSApplication sharedApplication];
    NSFileManager *fm = [NSFileManager defaultManager];
    tmp = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"bitten-panels-%d", getpid()]];
    [fm createDirectoryAtPath:P(@"Folder") withIntermediateDirectories:YES attributes:nil error:NULL];
    [fm createDirectoryAtPath:P(@"Pkg.app") withIntermediateDirectories:YES attributes:nil error:NULL];
    for (NSString *f in @[@"b.txt", @"a.png", @".hidden", @"Folder/inner.txt"])
        [@"x" writeToFile:P(f) atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    NSURL *dir = [NSURL fileURLWithPath:tmp isDirectory:YES];

    /* Rows: Folder, a.png (not text: dimmed), b.txt, Pkg.app (a package: dimmed). */
    NSOpenPanel *open = [NSOpenPanel openPanel];
    CHECK([open isKindOfClass:[NSOpenPanel class]] && open.canChooseFiles && !open.canChooseDirectories);
    CHECK([open.prompt isEqual:@"Open"]);
    Watcher *watch = [Watcher new];
    open.delegate = watch;
    open.directoryURL = dir;
    open.allowedContentTypes = @[@"public.text"];
    __block NSModalResponse got = -1;
    [open beginWithCompletionHandler:^(NSModalResponse r) { got = r; }];
    CHECK(open.isVisible);
    click(open, 2, 1, 0);
    CHECK(watch.changes == 1);
    [open ok:nil];
    CHECK(got == NSModalResponseOK && !open.isVisible);
    CHECK(open.URLs.count == 1 && [open.URL.path isEqual:P(@"b.txt")]);

    /* A dimmed row does not select; double-clicking a folder goes in; left goes up. */
    got = -1;
    [open beginWithCompletionHandler:^(NSModalResponse r) { got = r; }];
    click(open, 1, 1, 0);
    [open ok:nil];
    CHECK(got == -1);
    int moves = watch.moves;
    click(open, 0, 2, 0);
    CHECK(watch.moves == moves + 1 && [open.directoryURL.path isEqual:P(@"Folder")]);
    click(open, 0, 2, 0);                         /* inner.txt: chosen */
    CHECK(got == NSModalResponseOK && [open.URL.path isEqual:P(@"Folder/inner.txt")]);

    /* The keyboard: down to b.txt, Return. Left goes up a level. */
    got = -1;
    open.directoryURL = [NSURL fileURLWithPath:P(@"Folder") isDirectory:YES];
    [open beginWithCompletionHandler:^(NSModalResponse r) { got = r; }];
    key(open, 123, @"");
    open.directoryURL = [NSURL fileURLWithPath:P(@"Nowhere") isDirectory:YES]; /* not there: it stays */
    CHECK([open.directoryURL.path isEqual:tmp]);
    key(open, 125, @"");
    key(open, 125, @"");
    key(open, 125, @"");
    key(open, 36, @"\r");
    CHECK(got == NSModalResponseOK && [open.URL.path isEqual:P(@"b.txt")]);

    /* Validation can refuse; Escape cancels. */
    got = -1;
    watch.reject = @"b.txt";
    [open beginWithCompletionHandler:^(NSModalResponse r) { got = r; }];
    click(open, 2, 1, 0);
    [open ok:nil];
    CHECK(got == -1 && open.isVisible);
    key(open, 53, @"\033");
    CHECK(got == NSModalResponseCancel && !open.isVisible);
    watch.reject = nil;

    /* Several at once, with command-click. */
    open.allowedContentTypes = @[];
    open.allowsMultipleSelection = YES;
    [open beginWithCompletionHandler:^(NSModalResponse r) { got = r; }];
    click(open, 1, 1, 0);
    click(open, 2, 1, NSEventModifierFlagCommand);
    [open ok:nil];
    CHECK(open.URLs.count == 2 && [open.URLs[0].path isEqual:P(@"a.png")] && [open.URLs[1].path isEqual:P(@"b.txt")]);

    /* The list's scroller takes the mouse, not the row under it. */
    [fm createDirectoryAtPath:P(@"Many") withIntermediateDirectories:YES attributes:nil error:NULL];
    for (int i = 0; i < 60; i++)
        [@"x" writeToFile:P(([NSString stringWithFormat:@"Many/%d.txt", i])) atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    open.directoryURL = [NSURL fileURLWithPath:P(@"Many") isDirectory:YES];
    got = -1;
    [open beginWithCompletionHandler:^(NSModalResponse r) { got = r; }];
    NSScrollView *list = scroll_of(open.contentView);
    [list flashScrollers];
    NSScroller *bar = list.verticalScroller;
    NSRect knob = [bar rectForPart:NSScrollerKnob];
    NSPoint from = [bar convertPoint:NSMakePoint(NSMidX(knob), NSMidY(knob)) toView:nil], to = NSMakePoint(from.x, from.y - 60);
    int changes = watch.changes;
    [NSApp postEvent:mouse(NSEventTypeLeftMouseDragged, open, to, 1, 0) atStart:NO];
    [NSApp postEvent:mouse(NSEventTypeLeftMouseUp, open, to, 1, 0) atStart:NO];
    [open sendEvent:mouse(NSEventTypeLeftMouseDown, open, from, 1, 0)];
    CHECK(list.contentView.bounds.origin.y > 100 && watch.changes == changes);
    [open cancel:nil];
    CHECK(got == NSModalResponseCancel);
    open.directoryURL = dir;
    [fm removeItemAtPath:P(@"Many") error:NULL];

    /* Directories: nothing selected chooses the one shown. Packages are files. */
    NSOpenPanel *dirs = [NSOpenPanel openPanel];
    dirs.canChooseDirectories = YES;
    dirs.canChooseFiles = NO;
    dirs.directoryURL = dir;
    [dirs beginWithCompletionHandler:^(NSModalResponse r) { got = r; }];
    [dirs ok:nil];
    CHECK([dirs.URL.path isEqual:tmp]);
    [dirs beginWithCompletionHandler:^(NSModalResponse r) { got = r; }];
    click(dirs, 0, 1, 0);
    [dirs ok:nil];
    CHECK([dirs.URL.path isEqual:P(@"Folder")]);
    dirs.canChooseFiles = YES;
    [dirs beginWithCompletionHandler:^(NSModalResponse r) { got = r; }];
    click(dirs, 3, 1, 0);
    [dirs ok:nil];
    CHECK([dirs.URL.path isEqual:P(@"Pkg.app")]);
    dirs.treatsFilePackagesAsDirectories = YES;   /* now Pkg.app is a folder, second row */
    [dirs beginWithCompletionHandler:^(NSModalResponse r) { got = r; }];
    click(dirs, 1, 1, 0);
    [dirs ok:nil];
    CHECK([dirs.URL.path isEqual:P(@"Pkg.app")]);

    /* Hidden files. */
    dirs.treatsFilePackagesAsDirectories = NO;
    dirs.showsHiddenFiles = YES;
    [dirs beginWithCompletionHandler:^(NSModalResponse r) { got = r; }];
    click(dirs, 1, 1, 0);
    [dirs ok:nil];
    CHECK([dirs.URL.path isEqual:P(@".hidden")]);

    /* Saving, as a modal panel: the type's extension is added. */
    NSSavePanel *save = [NSSavePanel savePanel];
    CHECK(![save isKindOfClass:[NSOpenPanel class]] && [save.prompt isEqual:@"Save"] && save.canCreateDirectories);
    save.directoryURL = dir;
    save.allowedContentTypes = @[@"public.plain-text"];
    save.nameFieldStringValue = @"report";
    save.message = @"Where to?";
    dispatch_async(dispatch_get_main_queue(), ^{
        CHECK([NSApp modalWindow] == save);
        [save ok:nil];
    });
    CHECK([save runModal] == NSModalResponseOK);
    CHECK([save.URL.path isEqual:P(@"report.txt")]);
    save.nameFieldStringValue = @"notes.txt";
    dispatch_async(dispatch_get_main_queue(), ^{ [save ok:nil]; });
    [save runModal];
    CHECK([save.URL.path isEqual:P(@"notes.txt")]);

    /* Clicking an existing file takes its name; New Folder makes one. */
    dispatch_async(dispatch_get_main_queue(), ^{
        click(save, 2, 1, 0);
        CHECK([save.nameFieldStringValue isEqual:@"b.txt"]);
        [button(save.contentView, @"New Folder") performClick:nil];
        [save cancel:nil];
    });
    CHECK([save runModal] == NSModalResponseCancel);
    BOOL isDir = NO;
    CHECK([fm fileExistsAtPath:P(@"untitled folder") isDirectory:&isDir] && isDir);

    /* The name is ready to be typed over, all but its extension, and a file
     * that is there already goes only when its user says so. */
    save.nameFieldStringValue = @"b.txt";
    dispatch_async(dispatch_get_main_queue(), ^{
        NSTextView *editor = (NSTextView *)save.firstResponder;
        CHECK([editor isKindOfClass:[NSTextView class]] && NSEqualRanges(editor.selectedRange, NSMakeRange(0, 1)));
        [editor insertText:@"c"];
        CHECK([save.nameFieldStringValue isEqual:@"c.txt"]);
        save.nameFieldStringValue = @"b.txt";
        for (NSString *answer in @[@"Cancel", @"Replace"]) {
            NSTimer *t = [NSTimer timerWithTimeInterval:0.05 repeats:NO block:^(NSTimer *timer) {
                CHECK([NSApp modalWindow] != save);
                [button([NSApp modalWindow].contentView, answer) performClick:nil];
            }];
            [[NSRunLoop currentRunLoop] addTimer:t forMode:NSModalPanelRunLoopMode];
            [save ok:nil];
            CHECK([answer isEqual:@"Cancel"] ? save.isVisible && !save.URL : !save.isVisible);
        }
    });
    CHECK([save runModal] == NSModalResponseOK && [save.URL.path isEqual:P(@"b.txt")]);

    /* As a sheet on a window. */
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 700, 500) styleMask:NSWindowStyleMaskTitled
                                                backing:NSBackingStoreBuffered defer:NO];
    [w makeKeyAndOrderFront:nil];
    __block NSModalResponse sheet = -1;
    [save beginSheetModalForWindow:w completionHandler:^(NSModalResponse r) { sheet = r; }];
    CHECK(save.sheetParent == w);
    save.nameFieldStringValue = @"sheet";
    [save ok:nil];
    CHECK(sheet == NSModalResponseOK && [save.URL.path isEqual:P(@"sheet.txt")]);

    /* NSStoryboard loading scene controllers from .storyboardc/Info.plist + .nib. */
    NSString *bRoot = P(@"TestSB.bundle");
    NSString *sbDir = [bRoot stringByAppendingPathComponent:@"Contents/Resources/Demo.storyboardc"];
    NSString *nibDir = [sbDir stringByAppendingPathComponent:@"DemoScene.nib"];
    [fm createDirectoryAtPath:nibDir withIntermediateDirectories:YES attributes:nil error:NULL];
    NSDictionary *sbInfo = @{
        @"NSStoryboardDesignatedEntryPointIdentifier" : @"SceneID",
        @"NSViewControllerIdentifiersToNibNames" : @{ @"SceneID" : @"DemoScene" },
    };
    NSData *infoData = [NSPropertyListSerialization dataWithPropertyList:sbInfo
                                                                  format:NSPropertyListBinaryFormat_v1_0
                                                                 options:0 error:NULL];
    [infoData writeToFile:[sbDir stringByAppendingPathComponent:@"Info.plist"] atomically:YES];
    NSDictionary *nibArch = @{
        @"$objects" : @[
            @"$null",
            @{ @"$classname" : @"NSClassSwapper" },
            @"DemoSceneVC",
            @"NSViewController",
            @"DemoView",
            @{
                @"$class" : @{ @"CF$UID" : @1 },
                @"NSClassName" : @{ @"CF$UID" : @2 },
                @"NSOriginalClassName" : @{ @"CF$UID" : @3 },
                @"NSNibName" : @{ @"CF$UID" : @4 },
            },
        ],
    };
    NSData *nibData = [NSPropertyListSerialization dataWithPropertyList:nibArch
                                                                 format:NSPropertyListBinaryFormat_v1_0
                                                                options:0 error:NULL];
    [nibData writeToFile:[nibDir stringByAppendingPathComponent:@"keyedobjects.nib"] atomically:YES];
    NSBundle *sbBundle = [NSBundle bundleWithPath:bRoot];
    id sb = ((id (*)(id, SEL, id, id))objc_msgSend)([NSStoryboard class], @selector(storyboardWithName:bundle:), @"Demo", sbBundle);
    id vc = ((id (*)(id, SEL))objc_msgSend)(sb, @selector(instantiateInitialController));
    CHECK([vc isKindOfClass:[DemoSceneVC class]]);
    CHECK([((NSViewController *)vc).nibName isEqualToString:@"DemoView"]);
    CHECK(((id (*)(id, SEL))objc_msgSend)(vc, @selector(storyboard)) == sb);

    /* Minimal NIBArchive DemoView.nib: hydrates root NSView + NSButton, wires view/okButton outlets & onTap: action. */
    {
        NSMutableData *buf = [NSMutableData data];
        const char hdr[50] = "NIBArchive";
        [buf appendBytes:hdr length:50];
        void (^putU32)(uint32_t) = ^(uint32_t v) { [buf appendBytes:&v length:4]; };
        void (^putVar)(uint32_t) = ^(uint32_t v) {
            uint8_t b = (uint8_t)(v | 0x80u);
            [buf appendBytes:&b length:1];
        };
        /* Objects (11):
         * 0: NSIBObjectData (NSRoot -> 1)
         * 1: NSCustomObject (owner)
         * 2: NSView (NSFrameSize -> 3, NSSubviews -> 4)
         * 3: NSString "{300, 120}"
         * 4: NSMutableArray (UINibEncoderEmptyKey -> 5)
         * 5: NSButton (NSFrame -> 6)
         * 6: NSString "{{10, 10}, {80, 24}}"
         * 7: NSNibOutletConnector (NSLabel->8 "view", NSSource->1, NSDestination->2)
         * 8: NSString "view"
         * 9: NSNibOutletConnector (NSLabel->10 "okButton", NSSource->1, NSDestination->5)
         * 10: NSString "okButton"
         * 11: NSNibControlConnector (NSLabel->12 "onTap:", NSSource->5, NSDestination->1)
         * 12: NSString "onTap:" */
        NSArray<NSString *> *clsNames = @[@"NSIBObjectData", @"NSCustomObject", @"NSView", @"NSString",
                                          @"NSMutableArray", @"NSButton", @"NSNibOutletConnector", @"NSNibControlConnector"];
        NSArray<NSString *> *keyNames = @[@"NSRoot", @"NSFrameSize", @"NSSubviews", @"NS.bytes",
                                          @"UINibEncoderEmptyKey", @"NSFrame", @"NSLabel", @"NSSource", @"NSDestination"];
        uint32_t obj_off = (uint32_t)buf.length;
        /* (cls, val_idx, val_cnt) */
        uint32_t odata[13][3] = {
            {0, 0, 1}, {1, 1, 0}, {2, 1, 2}, {3, 3, 1}, {4, 4, 1}, {5, 5, 1}, {3, 6, 1},
            {6, 7, 3}, {3, 10, 1}, {6, 11, 3}, {3, 14, 1}, {7, 15, 3}, {3, 18, 1},
        };
        for (int i = 0; i < 13; i++) { putVar(odata[i][0]); putVar(odata[i][1]); putVar(odata[i][2]); }
        uint32_t key_off = (uint32_t)buf.length;
        for (NSString *k in keyNames) {
            const char *s = k.UTF8String;
            putVar((uint32_t)strlen(s));
            [buf appendBytes:s length:strlen(s)];
        }
        uint32_t val_off = (uint32_t)buf.length;
        void (^putRef)(uint32_t, uint32_t) = ^(uint32_t ki, uint32_t r) {
            putVar(ki); uint8_t t = 10; [buf appendBytes:&t length:1]; putU32(r);
        };
        void (^putBytes)(uint32_t, const char *) = ^(uint32_t ki, const char *s) {
            putVar(ki); uint8_t t = 8; [buf appendBytes:&t length:1];
            putVar((uint32_t)strlen(s)); [buf appendBytes:s length:strlen(s)];
        };
        putRef(0, 1);                      /* 0: NSRoot -> 1 */
        putRef(1, 3); putRef(2, 4);        /* 1,2: NSFrameSize -> 3, NSSubviews -> 4 */
        putBytes(3, "{300, 120}");         /* 3 */
        putRef(4, 5);                      /* 4: subview 5 */
        putRef(5, 6);                      /* 5: NSFrame -> 6 */
        putBytes(3, "{{10, 10}, {80, 24}}"); /* 6 */
        putRef(6, 8); putRef(7, 1); putRef(8, 2);   /* 7,8,9: outlet view */
        putBytes(3, "view");               /* 10 */
        putRef(6, 10); putRef(7, 1); putRef(8, 5);  /* 11,12,13: outlet okButton */
        putBytes(3, "okButton");           /* 14 */
        putRef(6, 12); putRef(7, 5); putRef(8, 1);  /* 15,16,17: action onTap: */
        putBytes(3, "onTap:");             /* 18 */
        uint32_t cls_off = (uint32_t)buf.length;
        for (NSString *c in clsNames) {
            const char *s = c.UTF8String;
            putVar((uint32_t)strlen(s) + 1);
            putVar(0);
            [buf appendBytes:s length:strlen(s) + 1];
        }
        uint32_t *h32 = (uint32_t *)((uint8_t *)buf.mutableBytes + 10);
        h32[0] = 1; h32[1] = 10;
        h32[2] = 13; h32[3] = obj_off;
        h32[4] = (uint32_t)keyNames.count; h32[5] = key_off;
        h32[6] = 19; h32[7] = val_off;
        h32[8] = (uint32_t)clsNames.count; h32[9] = cls_off;
        [buf writeToFile:[sbDir stringByAppendingPathComponent:@"DemoView.nib"] atomically:YES];
    }
    DemoSceneVC *dvc = (DemoSceneVC *)vc;
    NSView *loadedView = dvc.view;
    CHECK(loadedView && fabs(loadedView.frame.size.width - 300) < 0.5 && fabs(loadedView.frame.size.height - 120) < 0.5);
    CHECK(dvc.okButton != nil && dvc.okButton.superview == loadedView);
    [dvc.okButton performClick:nil];
    CHECK(dvc.taps == 1);

    /* NSPopUpButton.selectedTag & NSViewController.setChildViewControllers: */
    NSPopUpButton *pu = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 120, 24)];
    ((void (*)(id, SEL, id))objc_msgSend)(pu, @selector(addItemsWithTitles:), @[@"A", @"B"]);
    NSArray<NSMenuItem *> *pitems = ((id (*)(id, SEL))objc_msgSend)(pu, @selector(itemArray));
    pitems[0].tag = 10; pitems[1].tag = 42;
    ((void (*)(id, SEL, NSInteger))objc_msgSend)(pu, @selector(selectItemAtIndex:), 1);
    CHECK(((NSInteger (*)(id, SEL))objc_msgSend)(pu, @selector(selectedTag)) == 42);
    NSViewController *c1 = [NSViewController new], *c2 = [NSViewController new];
    ((void (*)(id, SEL, id))objc_msgSend)(dvc, @selector(setChildViewControllers:), @[c1, c2]);
    CHECK(dvc.childViewControllers.count == 2 && c1.parentViewController == dvc);

    [fm removeItemAtPath:tmp error:NULL];
    printf("panels ok\n");
    return 0;
}
