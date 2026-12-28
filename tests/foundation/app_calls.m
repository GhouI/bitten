/* Calls apps make while starting: symbolic links, the Finder's order,
 * replacing a file, and the call stack an exception remembers. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); return 1; } } while (0)

static NSInteger backwards(id a, id b, void *context) {
    ++*(int *)context;
    return [b compare:a];
}

int main(void) {
    @autoreleasepool {
        NSFileManager *files = NSFileManager.defaultManager;
        NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:NSUUID.UUID.UUIDString].stringByResolvingSymlinksInPath;
        CHECK([files createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL]);
        NSString *real = [dir stringByAppendingPathComponent:@"real"], *link = [dir stringByAppendingPathComponent:@"link"];
        CHECK([@"old" writeToFile:real atomically:YES encoding:NSUTF8StringEncoding error:NULL]);
        CHECK(!symlink("real", link.fileSystemRepresentation));
        CHECK([link.stringByResolvingSymlinksInPath isEqual:real] && [@"a/../b".stringByResolvingSymlinksInPath isEqual:@"b"]);

        NSString *fresh = [dir stringByAppendingPathComponent:@"fresh"];
        CHECK([@"new" writeToFile:fresh atomically:YES encoding:NSUTF8StringEncoding error:NULL]);
        NSURL *result = nil;
        CHECK([files replaceItemAtURL:[NSURL fileURLWithPath:real] withItemAtURL:[NSURL fileURLWithPath:fresh] backupItemName:@"kept"
                              options:1 << 1 resultingItemURL:&result error:NULL]);
        CHECK([[NSString stringWithContentsOfFile:real encoding:NSUTF8StringEncoding error:NULL] isEqual:@"new"] && [result.path isEqual:real]);
        CHECK([[NSString stringWithContentsOfFile:[dir stringByAppendingPathComponent:@"kept"] encoding:NSUTF8StringEncoding error:NULL] isEqual:@"old"]);
        CHECK(![files fileExistsAtPath:fresh]);
        [files removeItemAtPath:dir error:NULL];

        NSArray *sorted = [@[ @"file10", @"File2", @"file1" ] sortedArrayUsingComparator:^NSComparisonResult(id a, id b) { return [a localizedStandardCompare:b]; }];
        CHECK([sorted isEqual:@[ @"file1", @"File2", @"file10" ]]);

        NSMutableArray *m = [@[ @1, @3, @2 ] mutableCopy];
        int calls = 0;
        [m sortUsingFunction:backwards context:&calls];
        CHECK([m isEqual:@[ @3, @2, @1 ]] && calls);
        [m exchangeObjectAtIndex:0 withObjectAtIndex:2];
        CHECK([m isEqual:@[ @1, @2, @3 ]]);

        NSException *caught = nil;
        @try { [NSException raise:@"Test" format:@"%d", 1]; } @catch (NSException *e) { caught = e; }
        CHECK(caught.callStackReturnAddresses.count > 1 && caught.callStackSymbols.count == caught.callStackReturnAddresses.count);

        NSTask *task = [NSTask new];
        NSPipe *pipe = [NSPipe pipe];
        task.launchPath = @"/usr/bin/hdiutil";
        task.arguments = @[ @"info", @"-plist" ];
        task.standardOutput = pipe;
        [task launch];
        NSData *data = [pipe.fileHandleForReading readDataToEndOfFile];
        [task waitUntilExit];
        NSDictionary *info = [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:NULL];
        CHECK(!task.terminationStatus && [info[@"images"] isEqual:@[]]);
        puts("app calls: ok");
    }
    return 0;
}
