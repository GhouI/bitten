// Base64 in NSData: the methods from before 10.9 (initWithBase64Encoding:,
// base64Encoding) and what the decoders take and refuse.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

static NSData *D(const char *s) { return [NSData dataWithBytes:s length:strlen(s)]; }
static NSData *old(NSString *s) { return [[NSData alloc] initWithBase64Encoding:s]; }
static NSData *strict(NSString *s) { return [[NSData alloc] initWithBase64EncodedString:s options:0]; }
static NSData *lenient(NSString *s) {
    return [[NSData alloc] initWithBase64EncodedString:s options:NSDataBase64DecodingIgnoreUnknownCharacters];
}
static id plist(NSString *data) {
    NSString *xml = [NSString stringWithFormat:@"<plist version=\"1.0\"><data>%@</data></plist>", data];
    return [NSPropertyListSerialization propertyListWithData:[xml dataUsingEncoding:NSUTF8StringEncoding]
                                                     options:0 format:NULL error:NULL];
}

int main(void) {
    @autoreleasepool {
        CHECK([NSData instancesRespondToSelector:@selector(initWithBase64Encoding:)]);
        CHECK([NSData instancesRespondToSelector:@selector(base64Encoding)]);

        // RFC 4648's examples, there and back
        const char *plain[] = { "", "f", "fo", "foo", "foob", "fooba", "foobar" };
        NSArray *coded = @[ @"", @"Zg==", @"Zm8=", @"Zm9v", @"Zm9vYg==", @"Zm9vYmE=", @"Zm9vYmFy" ];
        for (int i = 0; i < 7; i++) {
            CHECK([old(coded[i]) isEqualToData:D(plain[i])]);
            CHECK([strict(coded[i]) isEqualToData:D(plain[i])]);
            CHECK([[D(plain[i]) base64Encoding] isEqualToString:coded[i]]);
        }

        // every byte, and no line breaks however long
        uint8_t all[256];
        for (int i = 0; i < 256; i++) all[i] = (uint8_t)i;
        NSData *bytes = [NSData dataWithBytes:all length:256];
        NSString *text = [bytes base64Encoding];
        CHECK(text.length == 344 && [text isEqualToString:[bytes base64EncodedStringWithOptions:0]]);
        CHECK([old(text) isEqualToData:bytes]);

        // what is not Base64 is skipped by the old method and by the option,
        // and refused without it, line breaks too
        for (NSString *s in @[ @"Zm9v\nYmFy", @"Zm9v\r\nYmFy\r\n", @" Zm 9v\tYmFy", @"Zm9v-_YmFy", @"Zm9v\u00e9\u20acYmFy", @"Zm9v\0YmFy" ]) {
            CHECK([old(s) isEqualToData:D("foobar")]);
            CHECK([lenient(s) isEqualToData:D("foobar")]);
            CHECK(strict(s) == nil);
        }
        CHECK([old(@"Zg=\n=\n") isEqualToData:D("f")]);
        CHECK(old(@"@@@").length == 0 && old(@"@@@") != nil);

        // text that was cut off, has no padding, or goes on after it
        for (NSString *s in @[ @"Zg", @"Zg=", @"Zm8", @"Zm9vY", @"Zm9vYg=", @"Zg==Zg==", @"Zm8=Zm8=", @"=Zg=", @"Z===", @"Zm9v=" ]) {
            CHECK(old(s) == nil);
            CHECK(lenient(s) == nil);
            CHECK(strict(s) == nil);
        }

        // a mutable one can grow
        NSMutableData *m = [[NSMutableData alloc] initWithBase64Encoding:@"Zm9v"];
        CHECK([m isKindOfClass:[NSMutableData class]]);
        [m appendBytes:"bar" length:3];
        CHECK([m isEqualToData:D("foobar")]);
        CHECK([[NSMutableData alloc] initWithBase64Encoding:@"Zg"] == nil);

        // property lists still read data without its padding
        CHECK([plist(@"\n\tZm9v\n\tYmE=\n") isEqual:D("fooba")]);
        CHECK([plist(@"Zm9vYmE") isKindOfClass:[NSData class]]);
    }
    printf("base64 ok\n");
    return 0;
}
