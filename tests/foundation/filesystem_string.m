/* NSFileManager file-system representation conversions. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

int main(void) {
    @autoreleasepool {
        NSFileManager *fm = [NSFileManager defaultManager];

        /* Length-bounded UTF-8 decoding without requiring a trailing NUL. */
        const char path[] = {'/', 't', 'm', 'p', '/', 'c', 'a', 'f', '\xc3', '\xa9', 'x'};
        NSString *s = [fm stringWithFileSystemRepresentation:path length:sizeof path - 1];
        CHECK([s isEqualToString:@"/tmp/café"]);
        CHECK([[fm stringWithFileSystemRepresentation:path length:sizeof path]
               isEqualToString:@"/tmp/caféx"]);
        CHECK([[fm stringWithFileSystemRepresentation:"" length:0] isEqualToString:@""]);
        const char *null_path = NULL;
        NSString *nil_str = nil;
        CHECK([[fm stringWithFileSystemRepresentation:null_path length:0] isEqualToString:@""]);
        CHECK([fm stringWithFileSystemRepresentation:null_path length:4] == nil);

        /* Round-trip through fileSystemRepresentationWithPath:. */
        const char *fs = [fm fileSystemRepresentationWithPath:s];
        CHECK(fs && !strcmp(fs, "/tmp/caf\xc3\xa9"));
        CHECK([fm fileSystemRepresentationWithPath:nil_str] == NULL);
    }
    puts("filesystem_string ok");
    return 0;
}
