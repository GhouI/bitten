// Property lists in OpenStep's text format and .strings files, and lists
// asked for as mutable, all the way down.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); failures++; } } while (0)
#define SAME(a, b) do { id a_ = (a), b_ = (b); if (a_ != b_ && ![a_ isEqual:b_]) { \
    printf("FAIL %s:%d: %s is %s\n", __FILE__, __LINE__, #a, [a_ description].UTF8String); failures++; } } while (0)

static NSPropertyListFormat format;
static NSError *error;
static id read_as(NSString *s, NSPropertyListReadOptions options) {
    NSError *e = nil;
    id v = [NSPropertyListSerialization propertyListWithData:[s dataUsingEncoding:NSUTF8StringEncoding] options:options format:&format error:&e];
    error = e;
    return v;
}
static id list(NSString *s) { return read_as(s, 0); }

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    @autoreleasepool {
        SAME(list(@"// one\n{ a = 1; \"b c\" = (x, 'y z', ); /* two */ d = <0fbd 77>; e = { f = /usr/bin; }; }"),
             (@{@"a" : @"1", @"b c" : @[ @"x", @"y z" ], @"d" : [NSData dataWithBytes:"\x0f\xbd\x77" length:3], @"e" : @{@"f" : @"/usr/bin"}}));
        CHECK(format == NSPropertyListOpenStepFormat);
        SAME(list(@"\"k\" = \"v\\n\\\"q\\\" \\U00e9 \\341\";\nsame;"), (@{@"k" : @"v\n\"q\" é Æ", @"same" : @"same"}));
        SAME(list(@"(a, (b), {})"), (@[ @"a", @[ @"b" ], @{} ]));
        SAME(list(@"word"), @"word");
        SAME(list(@" /* nothing */ "), @{});
        for (NSString *bad in @[ @"{ a = 1; ", @"{ a = ; }", @"(a b)", @"<0f0>", @"{ a = 1 }", @"\"open", @"/* open", @"two words",
                                 @"<?xml version=\"1.0\"?><plist><dict>", @"<plist><array>" ]) {
            CHECK(list(bad) == nil);
            CHECK(error.code == NSPropertyListReadCorruptError && [error.domain isEqualToString:NSCocoaErrorDomain]);
        }
        NSString *deep = [@"" stringByPaddingToLength:100000 withString:@"(" startingAtIndex:0];
        CHECK(list(deep) == nil);

        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"old.strings"];
        [[@"\"Öffnen\" = \"Open\";" dataUsingEncoding:NSUTF16StringEncoding] writeToFile:path atomically:NO];
        SAME([NSDictionary dictionaryWithContentsOfFile:path], @{@"Öffnen" : @"Open"});
        [NSFileManager.defaultManager removeItemAtPath:path error:NULL];

        // XML in UTF-16, as Xcode writes strings files, whatever it says it is
        NSString *xml = @"<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<plist version=\"1.0\"><dict><key>Öffnen</key><string>Open…</string></dict></plist>";
        for (NSNumber *encoding in @[ @(NSUTF16StringEncoding), @(NSUTF16LittleEndianStringEncoding), @(NSUTF16BigEndianStringEncoding) ]) {
            SAME([NSPropertyListSerialization propertyListWithData:[xml dataUsingEncoding:encoding.unsignedIntegerValue] options:0 format:&format error:NULL],
                 @{@"Öffnen" : @"Open…"});
            CHECK(format == NSPropertyListXMLFormat_v1_0);
        }

        // the old format is not written
        NSError *e = nil;
        CHECK([NSPropertyListSerialization dataWithPropertyList:@{} format:NSPropertyListOpenStepFormat options:0 error:&e] == nil && e);

        NSMutableDictionary *d = read_as(@"{ a = ({ b = c; }); }", NSPropertyListMutableContainers);
        d[@"a"][0][@"b"] = @"changed";
        [d[@"a"] addObject:@"more"];
        SAME(d, (@{@"a" : @[ @{@"b" : @"changed"}, @"more" ]}));
        d = read_as(@"{ a = (b); }", NSPropertyListMutableContainersAndLeaves);
        [d[@"a"][0] appendString:@"!"];
        SAME(d, @{@"a" : @[ @"b!" ]});
    }
    if (failures) return 1;
    printf("plist openstep: ok\n");
    return 0;
}
