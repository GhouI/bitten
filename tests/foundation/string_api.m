/* NSString range replacement and getCString:maxLength:encoding:. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

int main(void) {
    @autoreleasepool {
        /* 1. stringByReplacingCharactersInRange:withString: and NSMutableString replacement. */
        NSMutableString *original = [NSMutableString stringWithString:@"A😀Z"];
        CHECK(original.length == 4); /* 'A' + surrogate pair (2 UTF-16 units) + 'Z' */
        NSString *replaced = [original stringByReplacingCharactersInRange:NSMakeRange(1, 2) withString:@"猫"];
        CHECK([replaced isEqualToString:@"A猫Z"]);
        CHECK([original isEqualToString:@"A😀Z"]);

        /* Insertion at end (location == length, length == 0) and start (0, 0). */
        CHECK([[replaced stringByReplacingCharactersInRange:NSMakeRange(3, 0) withString:@"!"]
               isEqualToString:@"A猫Z!"]);
        CHECK([[replaced stringByReplacingCharactersInRange:NSMakeRange(0, 0) withString:@">"]
               isEqualToString:@">A猫Z"]);

        /* Empty replacement deletes range; empty string insertion works. */
        CHECK([[replaced stringByReplacingCharactersInRange:NSMakeRange(0, 3) withString:@""]
               isEqualToString:@""]);
        CHECK([[@"" stringByReplacingCharactersInRange:NSMakeRange(0, 0) withString:@"hi"]
               isEqualToString:@"hi"]);

        /* Returned string is immutable and unaffected by later mutations to original. */
        [original appendString:@"!"];
        CHECK([replaced isEqualToString:@"A猫Z"]);
        [original replaceCharactersInRange:NSMakeRange(1, 2) withString:@"B"];
        CHECK([original isEqualToString:@"ABZ!"]);

        /* 2. getCString:maxLength:encoding: across encodings and boundary lengths. */
        NSString *cafe = @"café";

        /* UTF-8: 5 bytes + 1 NUL = 6 bytes. */
        char u8Exact[7];
        u8Exact[6] = 0x5A;
        CHECK([cafe getCString:u8Exact maxLength:6 encoding:NSUTF8StringEncoding]);
        CHECK(!strcmp(u8Exact, "caf\xc3\xa9") && u8Exact[6] == 0x5A);

        char u8Short[6];
        memset(u8Short, 0x5A, sizeof u8Short);
        CHECK(![cafe getCString:u8Short maxLength:5 encoding:NSUTF8StringEncoding]);
        unichar whole[4] = {0};
        [cafe getCharacters:whole];
        CHECK(whole[0] == [cafe characterAtIndex:0] && whole[cafe.length - 1] == 0xe9);
        CHECK(u8Short[5] == 0x5A); /* no buffer overflow past maxLength */

        /* ASCII: succeeds for ASCII, fails for non-ASCII. */
        char ascBuf[6];
        CHECK([@"hello" getCString:ascBuf maxLength:6 encoding:NSASCIIStringEncoding]);
        CHECK(!strcmp(ascBuf, "hello"));
        CHECK(![@"hello" getCString:ascBuf maxLength:5 encoding:NSASCIIStringEncoding]);
        CHECK(![cafe getCString:ascBuf maxLength:6 encoding:NSASCIIStringEncoding]);

        /* ISO-8859-1 (Latin-1): "café" -> 63 61 66 e9 00 (5 bytes). */
        unsigned char latinBuf[6];
        latinBuf[5] = 0x5A;
        CHECK([cafe getCString:(char *)latinBuf maxLength:5 encoding:NSISOLatin1StringEncoding]);
        CHECK(latinBuf[0] == 'c' && latinBuf[1] == 'a' && latinBuf[2] == 'f' &&
              latinBuf[3] == 0xE9 && latinBuf[4] == 0 && latinBuf[5] == 0x5A);
        CHECK(![cafe getCString:(char *)latinBuf maxLength:4 encoding:NSISOLatin1StringEncoding]);
        CHECK(![@"€" getCString:(char *)latinBuf maxLength:5 encoding:NSISOLatin1StringEncoding]);

        /* MacRoman: "café" -> 63 61 66 8e 00 (5 bytes). */
        unsigned char macBuf[6];
        macBuf[5] = 0x5A;
        CHECK([cafe getCString:(char *)macBuf maxLength:5 encoding:NSMacOSRomanStringEncoding]);
        CHECK(macBuf[0] == 'c' && macBuf[1] == 'a' && macBuf[2] == 'f' &&
              macBuf[3] == 0x8E && macBuf[4] == 0 && macBuf[5] == 0x5A);
        CHECK(![cafe getCString:(char *)macBuf maxLength:4 encoding:NSMacOSRomanStringEncoding]);
        CHECK(![@"猫" getCString:(char *)macBuf maxLength:5 encoding:NSMacOSRomanStringEncoding]);

        /* UTF-16LE & UTF-16: 4 code units = 8 bytes + 2-byte NUL = 10 bytes. */
        unsigned char u16Buf[11];
        u16Buf[10] = 0x5A;
        CHECK([cafe getCString:(char *)u16Buf maxLength:10 encoding:NSUTF16StringEncoding]);
        static const unsigned char wantLE[10] = {'c', 0, 'a', 0, 'f', 0, 0xE9, 0, 0, 0};
        CHECK(!memcmp(u16Buf, wantLE, 10) && u16Buf[10] == 0x5A);
        u16Buf[9] = 0x5A;
        CHECK(![cafe getCString:(char *)u16Buf maxLength:9 encoding:NSUTF16LittleEndianStringEncoding]);
        CHECK(u16Buf[9] == 0x5A);

        /* UTF-16BE: 8 bytes + 2-byte NUL = 10 bytes. */
        unsigned char u16BE[11];
        u16BE[10] = 0x5A;
        CHECK([cafe getCString:(char *)u16BE maxLength:10 encoding:NSUTF16BigEndianStringEncoding]);
        static const unsigned char wantBE[10] = {0, 'c', 0, 'a', 0, 'f', 0, 0xE9, 0, 0};
        CHECK(!memcmp(u16BE, wantBE, 10) && u16BE[10] == 0x5A);
        u16BE[9] = 0x5A;
        CHECK(![cafe getCString:(char *)u16BE maxLength:9 encoding:NSUTF16BigEndianStringEncoding]);
        CHECK(u16BE[9] == 0x5A);

        /* Empty string & NULL / zero-length guards. */
        char tiny[3] = {0x5A, 0x5A, 0x5A};
        CHECK([@"" getCString:tiny maxLength:1 encoding:NSUTF8StringEncoding] && tiny[0] == 0 && tiny[1] == 0x5A);
        CHECK(![@"" getCString:tiny maxLength:0 encoding:NSUTF8StringEncoding]);
        CHECK(![@"" getCString:tiny maxLength:1 encoding:NSUTF16StringEncoding]);
        CHECK([@"" getCString:tiny maxLength:2 encoding:NSUTF16StringEncoding] && tiny[0] == 0 && tiny[1] == 0 && tiny[2] == 0x5A);
        char *nullBuf = NULL;
        CHECK(![cafe getCString:nullBuf maxLength:16 encoding:NSUTF8StringEncoding]);
    }
    puts("string_api ok");
    return 0;
}
