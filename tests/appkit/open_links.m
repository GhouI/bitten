// A link goes to the program $BITTEN_OPEN names, which is also what the
// workspace says opens it; without one, only a desktop's web links do.
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

int main(void) {
    @autoreleasepool {
        NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
        NSURL *link = [NSURL URLWithString:@"https://example.com/a?b=c"];
        unsetenv("BITTEN_OPEN");
        unsetenv("DISPLAY");
        unsetenv("WAYLAND_DISPLAY");
        CHECK(![workspace URLForApplicationToOpenURL:link] && ![workspace URLsForApplicationsToOpenURL:link].count);
        CHECK([workspace openURL:link] && ![workspace openURL:nil]);

        NSString *script = [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"bn-open-%d", getpid()]];
        NSString *seen = [script stringByAppendingString:@".seen"];
        NSString *text = [NSString stringWithFormat:@"#!/bin/sh\nprintf %%s \"$1\" > '%@.part' && mv '%@.part' '%@'\n", seen, seen, seen];
        CHECK([text writeToFile:script atomically:YES encoding:NSUTF8StringEncoding error:NULL]);
        setenv("BITTEN_OPEN", script.fileSystemRepresentation, 1);
        CHECK(![workspace URLForApplicationToOpenURL:link] && ![workspace openURL:link]); // not executable
        CHECK([[NSFileManager defaultManager] setAttributes:@{NSFilePosixPermissions : @0755} ofItemAtPath:script error:NULL]);
        CHECK([[workspace URLForApplicationToOpenURL:link].path isEqual:script]);
        CHECK([workspace openURL:link]);
        for (int i = 0; i < 500 && access(seen.fileSystemRepresentation, F_OK); i++) usleep(10000);
        CHECK([[NSString stringWithContentsOfFile:seen encoding:NSUTF8StringEncoding error:NULL] isEqual:link.absoluteString]);
        unlink(seen.fileSystemRepresentation);

        // The way Chromium opens a link, in the background.
        NSWorkspaceOpenConfiguration *how = [NSWorkspaceOpenConfiguration configuration];
        CHECK(how.activates && how.addsToRecentItems && !how.hides && !how.arguments.count);
        how.activates = NO;
        how.arguments = @[ @"x" ];
        NSWorkspaceOpenConfiguration *same = [how copy];
        CHECK(same != how && !same.activates && same.promptsUserIfNeeded && [same.arguments isEqual:how.arguments]);
        __block BOOL told = NO;
        [workspace openURL:link configuration:same completionHandler:^(NSRunningApplication *app, NSError *error) { told = app && !error; }];
        for (int i = 0; i < 500 && (!told || access(seen.fileSystemRepresentation, F_OK)); i++)
            [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        CHECK(told && !access(seen.fileSystemRepresentation, F_OK));
        unlink(script.fileSystemRepresentation);
        unlink(seen.fileSystemRepresentation);

        setenv("BITTEN_OPEN", "sh", 1);
        CHECK([[workspace URLForApplicationToOpenURL:link].lastPathComponent isEqual:@"sh"]);
        puts("open links ok");
    }
    return 0;
}
