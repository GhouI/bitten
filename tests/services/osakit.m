/* OSAKit with no scripting component: scripts keep their source, and say why
 * they do not run. */
#import <OSAKit/OSAKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

int main(void) {
    @autoreleasepool {
        CHECK(!OSALanguage.availableLanguages.count && ![OSALanguage languageForName:@"AppleScript"] && !OSALanguage.defaultLanguage);
        OSAScript *s = [[OSAScript alloc] initWithSource:@"beep" language:[OSALanguage languageForName:@"JavaScript"]];
        NSDictionary *error = nil;
        CHECK([s.source isEqual:@"beep"] && !s.isCompiled && ![s compileAndReturnError:&error]);
        CHECK([error[OSAScriptErrorNumberKey] intValue] == -1762 && [error[OSAScriptErrorMessageKey] length]);
        error = nil;
        NSAttributedString *shown = nil;
        CHECK(![s executeAndReturnDisplayValue:&shown error:&error] && !shown && error);
        CHECK(![s executeHandlerWithName:@"go" arguments:@[] error:NULL]);
        NSURL *file = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"bitten-osa.applescript"]];
        CHECK([s writeToURL:file ofType:OSAStorageTextType error:&error]);
        CHECK(![s writeToURL:file ofType:OSAStorageScriptType error:&error]);
        OSAScript *back = [[OSAScript alloc] initWithContentsOfURL:file error:NULL];
        CHECK([back.source isEqual:@"beep"] && [back.url isEqual:file] && [[back copy] source]);
        CHECK(![[OSAScript alloc] initWithContentsOfURL:[NSURL fileURLWithPath:@"/tmp/bitten-no-such-file"] error:&error]);
        CHECK([error[OSAScriptErrorNumberKey] intValue] == -43);
    }
    puts("osakit ok");
    return 0;
}
