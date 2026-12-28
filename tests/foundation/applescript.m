// NSAppleScript keeps its source and reports that it cannot be run.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

int main(void) {
    @autoreleasepool {
        NSAppleScript *script = [[NSAppleScript alloc] initWithSource:@"beep"];
        CHECK([script.source isEqualToString:@"beep"] && !script.compiled);
        NSDictionary *error = nil;
        CHECK(![script executeAndReturnError:&error] && [error[NSAppleScriptErrorNumber] intValue] == -1762);
        CHECK([error[NSAppleScriptErrorMessage] length] && ![script executeAndReturnError:NULL]);
        error = nil;
        CHECK(![script compileAndReturnError:&error] && error && !script.compiled);

        NSURL *file = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"bitten-applescript.scpt"]];
        error = nil;
        CHECK(![[NSAppleScript alloc] initWithContentsOfURL:file error:&error] && [error[NSAppleScriptErrorNumber] intValue] == -43);
        [@"say \"hi\"" writeToURL:file atomically:YES encoding:NSUTF8StringEncoding error:NULL];
        CHECK([[[NSAppleScript alloc] initWithContentsOfURL:file error:NULL].source isEqualToString:@"say \"hi\""]);
        [[@"FasdUAS 1.101.10" dataUsingEncoding:NSUTF8StringEncoding] writeToURL:file atomically:YES];
        CHECK(![[NSAppleScript alloc] initWithContentsOfURL:file error:&error] && [error[NSAppleScriptErrorNumber] intValue] == -1762);
        [NSFileManager.defaultManager removeItemAtURL:file error:NULL];
    }
    puts("applescript ok");
    return 0;
}
