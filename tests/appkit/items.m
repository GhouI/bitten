/* Menu badges, the toolbar's search item, attachment cells, classic alert
 * panels, JPEG files, and placeholders for bindings without one value. */
#import <AppKit/AppKit.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

@interface NSObject (Speech)
- (BOOL)setObject:(id)value forProperty:(NSString *)property error:(NSError **)error;
@end

@interface NSWorkspace (Classic)
- (id)launchApplicationAtURL:(NSURL *)url options:(NSUInteger)options configuration:(NSDictionary *)c error:(NSError **)e;
@end

/* A cell as programs write them: as wide as the text it is in. */
@interface Wide : NSTextAttachmentCell
@end
@implementation Wide
- (NSRect)cellFrameForTextContainer:(NSTextContainer *)c proposedLineFragment:(NSRect)line glyphPosition:(NSPoint)p characterIndex:(NSUInteger)i {
    CHECK(i == 2);
    return NSMakeRect(0, -4, c.size.width - 100, 30);
}
@end

static void test_badges(void) {
    CHECK([[NSMenuItemBadge updatesWithCount:3].stringValue isEqual:@"3 updates"] && [NSMenuItemBadge alertsWithCount:1].type == NSMenuItemBadgeTypeAlerts);
    NSMenuItemBadge *b = [[NSMenuItemBadge alloc] initWithCount:12];
    CHECK(b.itemCount == 12 && b.type == NSMenuItemBadgeTypeNone && [b.stringValue isEqual:@"12"]);
    CHECK([[[NSMenuItemBadge alloc] initWithString:@"beta"].stringValue isEqual:@"beta"]);
    NSMenuItem *i = [[NSMenuItem alloc] initWithTitle:@"Mail" action:NULL keyEquivalent:@""];
    CHECK(!i.badge);
    i.badge = b;
    CHECK(((NSMenuItem *)[i copy]).badge.itemCount == 12);
}

static void test_search(void) {
    NSSearchToolbarItem *item = [[NSSearchToolbarItem alloc] initWithItemIdentifier:@"search"];
    CHECK(item.resignsFirstResponderWithCancel && item.view == item.searchField && [item.searchField isKindOfClass:[NSSearchField class]]);
    item.preferredWidthForSearchField = 170;
    CHECK(item.searchField.frame.size.width == 170);
    NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 100) styleMask:1 backing:NSBackingStoreBuffered defer:NO];
    [w.contentView addSubview:item.searchField];
    [w makeKeyAndOrderFront:nil];
    [item beginSearchInteraction];
    NSTextView *editor = (NSTextView *)item.searchField.currentEditor;
    CHECK(editor && w.firstResponder == editor);
    [editor insertText:@"abc" replacementRange:NSMakeRange(NSNotFound, 0)];
    [editor doCommandBySelector:@selector(cancelOperation:)];
    CHECK(!item.searchField.currentEditor && !item.searchField.stringValue.length);
    [item beginSearchInteraction];
    CHECK(item.searchField.currentEditor);
    [item endSearchInteraction];
    CHECK(!item.searchField.currentEditor);
}

static NSImage *red(void) {
    return [NSImage imageWithSize:NSMakeSize(20, 10) flipped:NO drawingHandler:^BOOL(NSRect r) {
        [[NSColor colorWithSRGBRed:1 green:0 blue:0 alpha:1] setFill];
        NSRectFill(r);
        return YES;
    }];
}
static void test_attachments(void) {
    NSTextAttachment *a = [NSTextAttachment new];
    NSTextAttachmentCell *cell = [[NSTextAttachmentCell alloc] initImageCell:red()];
    a.attachmentCell = cell;
    CHECK(cell.attachment == a && NSEqualSizes(cell.cellSize, NSMakeSize(20, 10)) && NSEqualPoints(cell.cellBaselineOffset, NSZeroPoint));
    CHECK(cell.wantsToTrackMouse);
    NSTextView *v = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 300, 100)];
    v.string = @"ab";
    a = [NSTextAttachment new];
    a.attachmentCell = [Wide new];
    [v.textStorage appendAttributedString:[NSAttributedString attributedStringWithAttachment:a]];
    NSRect r = [v.layoutManager boundingRectForGlyphRange:NSMakeRange(2, 1) inTextContainer:v.textContainer];
    CHECK(fabs(r.size.width - (v.textContainer.size.width - 100)) < 0.5 && r.size.height >= 30);
}

static void test_alert(void) {
    NSPanel *p = NSGetAlertPanel(@"Send?", @"%d files", @"Send", @"Cancel", @"Later", 3);
    CHECK([p isKindOfClass:[NSWindow class]]);
    NSArray *titles = @[ @"Send", @"Cancel", @"Later" ];
    NSInteger answers[] = {1, 0, -1};
    for (int i = 0; i < 3; i++) {
        dispatch_async(dispatch_get_main_queue(), ^{
            for (NSButton *b in p.contentView.subviews)
                if ([b isKindOfClass:[NSButton class]] && [b.title isEqual:titles[(NSUInteger)i]]) [b performClick:nil];
        });
        CHECK([NSApp runModalForWindow:p] == answers[i] && p.isVisible);
    }
    NSReleaseAlertPanel(p);
    CHECK(!p.isVisible);
    @try {
        NSAccessibilityRaiseBadArgumentException(p, NSAccessibilityLanguageAttribute, @1);
        CHECK(0);
    } @catch (NSException *e) { CHECK([e.name isEqual:@"NSAccessibilityException"]); }
}

static void test_jpeg(void) {
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:61 pixelsHigh:35 bitsPerSample:8 samplesPerPixel:4
                                                                      hasAlpha:YES isPlanar:NO colorSpaceName:@"NSDeviceRGBColorSpace" bytesPerRow:0 bitsPerPixel:0];
    for (NSInteger y = 0; y < 35; y++)
        for (NSInteger x = 0; x < 61; x++) {
            unsigned char *p = rep.bitmapData + y * rep.bytesPerRow + x * 4;
            p[0] = (unsigned char)(x * 4), p[1] = (unsigned char)(y * 7), p[2] = 90, p[3] = 255;
            if (x < 16 && y < 16) p[0] = p[1] = p[2] = p[3] = 0;
        }
    NSData *fine = [rep representationUsingType:3 properties:@{NSImageCompressionFactor : @1.0}],
           *coarse = [rep representationUsingType:3 properties:@{NSImageCompressionFactor : @0.1}];
    CHECK(fine.length > coarse.length && coarse.length > 300 && !memcmp(fine.bytes, "\xff\xd8\xff", 3));
    NSData *files[] = {fine, coarse};
    for (int k = 0; k < 2; k++) {
        NSBitmapImageRep *back = [NSBitmapImageRep imageRepWithData:files[k]];
        CHECK(back.pixelsWide == 61 && back.pixelsHigh == 35);
        double worst = 0, sum = 0;
        for (NSInteger y = 0; y < 35; y++)
            for (NSInteger x = 24; x < 61; x++) {
                NSColor *c = [back colorAtX:x y:y];
                double off = fabs(c.redComponent * 255 - x * 4) + fabs(c.greenComponent * 255 - y * 7) + fabs(c.blueComponent * 255 - 90);
                worst = MAX(worst, off);
                sum += off;
            }
        CHECK(sum / (35 * 37) < (k ? 40 : 4) && (k || worst < 16));
        NSColor *clear = [back colorAtX:4 y:4]; /* what shows through is white */
        CHECK(clear.redComponent > 0.9 && clear.greenComponent > 0.9 && clear.blueComponent > 0.9);
    }
    NSColor *blue = [NSColor colorWithSRGBRed:0 green:0 blue:1 alpha:1];
    NSBitmapImageRep *on = [NSBitmapImageRep imageRepWithData:[rep representationUsingType:3 properties:@{NSImageFallbackBackgroundColor : blue}]];
    CHECK([on colorAtX:4 y:4].blueComponent > 0.9 && [on colorAtX:4 y:4].redComponent < 0.1);
}

static void test_placeholders(void) {
    NSArrayController *c = [[NSArrayController alloc] initWithContent:@[ @{@"n" : @"x"}, @{@"n" : @"y"}, @{} ]];
    c.avoidsEmptySelection = NO;
    NSTextField *f = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 90, 20)];
    [f bind:@"value" toObject:c withKeyPath:@"selection.n" options:@{NSNullPlaceholderBindingOption : @"none",
        NSMultipleValuesPlaceholderBindingOption : @"several", NSNoSelectionPlaceholderBindingOption : @"nothing chosen"}];
    CHECK([f.stringValue isEqual:@"x"]);
    c.selectionIndexes = [NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0, 2)];
    CHECK(!f.stringValue.length && [f.placeholderString isEqual:@"several"]);
    c.selectionIndexes = [NSIndexSet indexSet];
    CHECK([f.placeholderString isEqual:@"nothing chosen"]);
    c.selectionIndexes = [NSIndexSet indexSetWithIndex:2];
    CHECK([f.placeholderString isEqual:@"none"]);
}

int main(int argc, char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        test_badges();
        test_search();
        test_attachments();
        test_alert();
        test_jpeg();
        test_placeholders();
        CHECK([NSImage imageNamed:NSImageNameNetwork] && [NSImage imageNamed:NSImageNameUserGroup]);

        __block NSDictionary *info = nil;
        [NSWorkspace.sharedWorkspace.notificationCenter addObserverForName:NSWorkspaceDidActivateApplicationNotification object:nil queue:nil
                                                               usingBlock:^(NSNotification *n) { info = n.userInfo; }];
        [NSApp activate];
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        CHECK([info[NSWorkspaceApplicationKey] processIdentifier] == NSProcessInfo.processInfo.processIdentifier);

        /* an application is started with the arguments it is given */
        NSString *app = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"bn%d.app", (int)NSProcessInfo.processInfo.processIdentifier]],
                 *in = [app stringByAppendingPathComponent:@"Contents/MacOS"], *out = [app stringByAppendingPathComponent:@"out"];
        NSFileManager *files = NSFileManager.defaultManager;
        CHECK([files createDirectoryAtPath:in withIntermediateDirectories:YES attributes:nil error:NULL]);
        [@{@"CFBundleExecutable" : @"run"} writeToFile:[app stringByAppendingPathComponent:@"Contents/Info.plist"] atomically:YES];
        NSString *script = [NSString stringWithFormat:@"#!/bin/sh\necho \"$1 $COLOUR\" > '%@.part' && mv '%@.part' '%@'\n", out, out, out];
        NSString *run = [in stringByAppendingPathComponent:@"run"];
        [script writeToFile:run atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        [files setAttributes:@{NSFilePosixPermissions : @0755} ofItemAtPath:run error:NULL];
        NSError *error = nil;
        [NSWorkspace.sharedWorkspace launchApplicationAtURL:[NSURL fileURLWithPath:app] options:0
            configuration:@{NSWorkspaceLaunchConfigurationArguments : @[ @"--dock" ], NSWorkspaceLaunchConfigurationEnvironment : @{@"COLOUR" : @"red"}}
                    error:&error];
        CHECK(!error);
        for (int i = 0; i < 100 && ![files fileExistsAtPath:out]; i++) [NSThread sleepForTimeInterval:0.05];
        CHECK([[NSString stringWithContentsOfFile:out encoding:NSUTF8StringEncoding error:NULL] isEqual:@"--dock red\n"]);
        [files removeItemAtPath:app error:NULL];

        /* with no voices, there is no pitch to change */
        CHECK([NSSpeechPitchBaseProperty isEqual:@"pbas"]);
        CHECK(![[NSClassFromString(@"NSSpeechSynthesizer") new] setObject:@50 forProperty:NSSpeechPitchBaseProperty error:NULL]);
    }
    puts("items ok");
    return 0;
}
