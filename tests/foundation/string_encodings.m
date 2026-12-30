// NSString's encodings: what converts and what refuses, lossy and partial
// conversion, recognizing an encoding, transforms, comparison options,
// completing paths and formats checked before use.
#import <Foundation/Foundation.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/xattr.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); failures++; } } while (0)
#define SAME(a, b) do { id a_ = (a), b_ = (b); if (a_ != b_ && ![a_ isEqual:b_]) { \
    printf("FAIL %s:%d: %s is %s\n", __FILE__, __LINE__, #a, [a_ description].UTF8String); failures++; } } while (0)

static NSData *D(const char *s) { return [NSData dataWithBytes:s length:strlen(s)]; }
static NSString *text(const char *s, NSStringEncoding e) { return [[NSString alloc] initWithData:D(s) encoding:e]; }

static void conversions(void) {
    // the same word in several encodings, both ways
    static const struct { const char *bytes; NSStringEncoding e; const char *utf8; } words[] = {
        {"\x93\xfa\x96\x7b", NSShiftJISStringEncoding, "日本"}, {"\xc6\xfc\xcb\xdc", NSJapaneseEUCStringEncoding, "日本"},
        {"\x1b$BF|K\\\x1b(B", NSISO2022JPStringEncoding, "日本"}, {"\xcf\xf0\xe8", NSWindowsCP1251StringEncoding, "При"},
        {"\x80 caf\xe9", NSWindowsCP1252StringEncoding, "€ café"}, {"\xb3\xf3" "d\x9f", NSWindowsCP1250StringEncoding, "łódź"},
        {"caf\x8e", NSMacOSRomanStringEncoding, "café"}, {"caf\xdd", NSNEXTSTEPStringEncoding, "café"},
        {"\xb1\xb1", NSISOLatin2StringEncoding, "ąą"}, {"\xc4\xe3", 0x80000632, "你"}, {"\xa7\x41", 0x80000a03, "你"},
        {"\\351\\u4e2d\\\\", NSNonLossyASCIIStringEncoding, "é中\\"},
    };
    for (size_t i = 0; i < sizeof words / sizeof *words; i++) {
        SAME(text(words[i].bytes, words[i].e), @(words[i].utf8));
        SAME([@(words[i].utf8) dataUsingEncoding:words[i].e], D(words[i].bytes));
        CHECK([@(words[i].utf8) lengthOfBytesUsingEncoding:words[i].e] == strlen(words[i].bytes));
    }
    // a number that names no encoding converts nothing
    CHECK(text("abc", 0x7777) == nil);
    CHECK([@"abc" dataUsingEncoding:0x7777] == nil);
    CHECK(![@"abc" canBeConvertedToEncoding:0x7777]);
    // nor do characters the encoding lacks
    CHECK([@"日" dataUsingEncoding:NSISOLatin1StringEncoding] == nil);
    CHECK([@"日" lengthOfBytesUsingEncoding:NSASCIIStringEncoding] == 0);
    CHECK([@"日" maximumLengthOfBytesUsingEncoding:NSUTF8StringEncoding] >= 3);
    // unless losing them is allowed
    SAME([@"é日" dataUsingEncoding:NSASCIIStringEncoding allowLossyConversion:YES], D("e?"));

    const NSStringEncoding *all = NSString.availableStringEncodings;
    BOOL utf8 = NO, sjis = NO;
    for (; *all; all++) {
        utf8 |= *all == NSUTF8StringEncoding;
        sjis |= *all == NSShiftJISStringEncoding;
        CHECK([NSString localizedNameOfStringEncoding:*all].length > 0);
        CHECK([[@"abc" dataUsingEncoding:*all] length] >= 3);
    }
    CHECK(utf8 && sjis);

    char buffer[8];
    NSUInteger used = 0;
    NSRange left;
    CHECK([@"aé日b" getBytes:buffer maxLength:5 usedLength:&used encoding:NSUTF8StringEncoding options:0 range:NSMakeRange(0, 4)
              remainingRange:&left]);
    CHECK(used == 3 && !memcmp(buffer, "aé", 3) && NSEqualRanges(left, NSMakeRange(2, 2)));
    CHECK([@"a日b" getBytes:buffer maxLength:8 usedLength:&used encoding:NSASCIIStringEncoding
                   options:NSStringEncodingConversionAllowLossy range:NSMakeRange(0, 3) remainingRange:&left]);
    CHECK(used == 3 && !memcmp(buffer, "a?b", 3) && left.length == 0);
}

static void files(void) {
    NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"encoded.txt"];
    NSStringEncoding e = 0;
    NSError *error = nil;
    [[NSData dataWithBytes:"\xff\xfeh\0i\0" length:6] writeToFile:path atomically:NO];
    SAME([NSString stringWithContentsOfFile:path usedEncoding:&e error:NULL], @"hi");
    CHECK(e == NSUTF16StringEncoding);
    [D("plain é") writeToFile:path atomically:NO];
    SAME([NSString stringWithContentsOfFile:path usedEncoding:&e error:NULL], @"plain é");
    CHECK(e == NSUTF8StringEncoding);
    [D("\x93\xfa") writeToFile:path atomically:NO];
    CHECK([NSString stringWithContentsOfFile:path usedEncoding:&e error:&error] == nil);
    CHECK(error.code == NSFileReadUnknownStringEncodingError && [error.domain isEqualToString:NSCocoaErrorDomain]);
    if (!setxattr(path.fileSystemRepresentation, "com.apple.TextEncoding", "SHIFT_JIS;2561", 14, 0, 0)) {
        SAME([NSString stringWithContentsOfURL:[NSURL fileURLWithPath:path] usedEncoding:&e error:NULL], @"日");
        CHECK(e == NSShiftJISStringEncoding);
    }
    error = nil;
    CHECK([NSString stringWithContentsOfFile:@"/no/such/file" usedEncoding:&e error:&error] == nil && error.code == NSFileReadNoSuchFileError);
    [NSFileManager.defaultManager removeItemAtPath:path error:NULL];
}

static NSStringEncoding guess(NSString *s, NSStringEncoding e, NSDictionary *options) {
    NSString *out = nil;
    NSStringEncoding found = [NSString stringEncodingForData:[s dataUsingEncoding:e] encodingOptions:options convertedString:&out usedLossyConversion:NULL];
    if (found == e) SAME(out, s);
    return found;
}
static void detection(void) {
    CHECK(guess(@"naïve café", NSUTF8StringEncoding, nil) == NSUTF8StringEncoding);
    CHECK(guess(@"Bonjour", NSUTF16StringEncoding, nil) == NSUTF16StringEncoding);
    CHECK(guess(@"これは日本語の文章です。", NSShiftJISStringEncoding, nil) == NSShiftJISStringEncoding);
    CHECK(guess(@"これは日本語の文章です。", NSJapaneseEUCStringEncoding, nil) == NSJapaneseEUCStringEncoding);
    CHECK(guess(@"Привет, как дела сегодня", NSWindowsCP1251StringEncoding, nil) == NSWindowsCP1251StringEncoding);
    CHECK(guess(@"Où est la bibliothèque, élève?", NSWindowsCP1252StringEncoding, nil) == NSWindowsCP1252StringEncoding);
    NSDictionary *only = @{NSStringEncodingDetectionSuggestedEncodingsKey : @[ @(NSMacOSRomanStringEncoding) ],
                           NSStringEncodingDetectionUseOnlySuggestedEncodingsKey : @YES};
    CHECK(guess(@"Où est-il?", NSMacOSRomanStringEncoding, only) == NSMacOSRomanStringEncoding);
    BOOL lossy = NO;
    NSString *out = nil;
    NSDictionary *utf8 = @{NSStringEncodingDetectionSuggestedEncodingsKey : @[ @(NSUTF8StringEncoding) ],
                           NSStringEncodingDetectionUseOnlySuggestedEncodingsKey : @YES, NSStringEncodingDetectionLossySubstitutionKey : @"#"};
    CHECK([NSString stringEncodingForData:D("a\xff" "b") encodingOptions:utf8 convertedString:&out usedLossyConversion:&lossy] == NSUTF8StringEncoding);
    CHECK(lossy);
    SAME(out, @"a#b");
    NSMutableDictionary *exact = [utf8 mutableCopy];
    exact[NSStringEncodingDetectionAllowLossyKey] = @NO;
    CHECK([NSString stringEncodingForData:D("a\xff" "b") encodingOptions:exact convertedString:&out usedLossyConversion:&lossy] == 0);
    CHECK(out == nil && !lossy);
}

static void transforms(void) {
    SAME([@"Crème Brûlée" stringByApplyingTransform:NSStringTransformStripDiacritics reverse:NO], @"Creme Brulee");
    SAME([@"é" stringByApplyingTransform:NSStringTransformStripCombiningMarks reverse:NO], @"e");
    CHECK([@"e" stringByApplyingTransform:NSStringTransformStripCombiningMarks reverse:YES] == nil);
    CHECK([@"e" stringByApplyingTransform:@"No-Such" reverse:NO] == nil);
    if (![@"カ" stringByApplyingTransform:NSStringTransformLatinToKatakana reverse:YES]) { // no ICU on this machine
        printf("no ICU: script transforms not checked\n");
        return;
    }
    SAME([@"カ" stringByApplyingTransform:NSStringTransformLatinToKatakana reverse:YES], @"ka");
    SAME([@"ka" stringByApplyingTransform:NSStringTransformLatinToHiragana reverse:NO], @"か");
    SAME([@"かな" stringByApplyingTransform:NSStringTransformHiraganaToKatakana reverse:NO], @"カナ");
    SAME([@"中国" stringByApplyingTransform:NSStringTransformMandarinToLatin reverse:NO], @"zhōng guó");
    SAME([@"Привет" stringByApplyingTransform:NSStringTransformToLatin reverse:NO], @"Privet");
    SAME([@"ＡＢ" stringByApplyingTransform:NSStringTransformFullwidthToHalfwidth reverse:NO], @"AB");
    SAME([@"é" stringByApplyingTransform:NSStringTransformToXMLHex reverse:NO], @"&#xE9;");
    SAME([@"&#xE9;" stringByApplyingTransform:NSStringTransformToXMLHex reverse:YES], @"é");
    NSMutableString *m = [@"ka ka" mutableCopy];
    NSRange now;
    CHECK([m applyTransform:NSStringTransformLatinToKatakana reverse:NO range:NSMakeRange(3, 2) updatedRange:&now]);
    SAME(m, @"ka カ");
    CHECK(NSEqualRanges(now, NSMakeRange(3, 1)));
}

static void comparing(void) {
    CHECK([@"file10" compare:@"file9" options:NSNumericSearch] == NSOrderedDescending);
    CHECK([@"file10" compare:@"file9"] == NSOrderedAscending);
    CHECK([@"résumé" compare:@"resume" options:NSDiacriticInsensitiveSearch] == NSOrderedSame);
    CHECK([@"ÉTÉ" compare:@"été" options:NSCaseInsensitiveSearch] == NSOrderedSame);
    CHECK([@"ＡＢ" compare:@"AB" options:NSWidthInsensitiveSearch] == NSOrderedSame);
    CHECK([@"abc" compare:@"ABC" options:NSCaseInsensitiveSearch | NSForcedOrderingSearch] != NSOrderedSame);
    CHECK([@"e\u0301" compare:@"\u00e9"] == NSOrderedSame);
    CHECK([@"e\u0301" compare:@"\u00e9" options:NSLiteralSearch] != NSOrderedSame);
    CHECK([@"xxabc" compare:@"abc" options:0 range:NSMakeRange(2, 3)] == NSOrderedSame);
    CHECK(NSEqualRanges([@"Le CAFÉ" rangeOfString:@"café" options:NSCaseInsensitiveSearch], NSMakeRange(3, 4)));
    CHECK(NSEqualRanges([@"un résumé" localizedStandardRangeOfString:@"RESUME"], NSMakeRange(3, 6)));
    CHECK([@"un résumé" localizedStandardContainsString:@"resume"] && ![@"un" localizedStandardContainsString:@"x"]);
    CHECK(NSEqualRanges([@"a12b345" rangeOfString:@"[0-9]{3}" options:NSRegularExpressionSearch], NSMakeRange(4, 3)));
    SAME([@"Straßen" commonPrefixWithString:@"strand" options:NSCaseInsensitiveSearch], @"Stra");
    SAME([@"ÉCOLE" stringByFoldingWithOptions:NSCaseInsensitiveSearch | NSDiacriticInsensitiveSearch locale:nil], @"ecole");
    NSLocale *turkish = [NSLocale localeWithLocaleIdentifier:@"tr_TR"];
    SAME([@"title" uppercaseStringWithLocale:turkish], @"TİTLE");
    SAME([@"DIŞ" lowercaseStringWithLocale:turkish], @"dış");
    CHECK([@"0x10" doubleValue] == 0 && [@"  -2.5e1x" doubleValue] == -25 && [@"inf" doubleValue] == 0);
}

static void paths(void) {
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"completing"];
    NSFileManager *fm = NSFileManager.defaultManager;
    [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
    for (NSString *n in @[ @"alpha.txt", @"alphabet.txt", @"alpine.png" ]) [D("") writeToFile:[dir stringByAppendingPathComponent:n] atomically:NO];
    NSString *out = nil;
    NSArray *all = nil;
    CHECK([[dir stringByAppendingPathComponent:@"al"] completePathIntoString:&out caseSensitive:YES matchesIntoArray:&all filterTypes:nil] == 3);
    SAME(out, [dir stringByAppendingPathComponent:@"alp"]);
    CHECK([[dir stringByAppendingPathComponent:@"al"] completePathIntoString:&out caseSensitive:YES matchesIntoArray:&all filterTypes:@[ @"txt" ]] == 2);
    SAME(out, [dir stringByAppendingPathComponent:@"alpha"]);
    CHECK([[dir stringByAppendingPathComponent:@"AL"] completePathIntoString:NULL caseSensitive:YES matchesIntoArray:NULL filterTypes:nil] == 0);
    CHECK([[dir stringByAppendingPathComponent:@"AL"] completePathIntoString:NULL caseSensitive:NO matchesIntoArray:NULL filterTypes:nil] == 3);
    [fm removeItemAtPath:dir error:NULL];
    SAME(([@"/a" stringsByAppendingPaths:@[ @"b", @"c" ]]), (@[ @"/a/b", @"/a/c" ]));
    UTType *png = [UTType typeWithIdentifier:@"public.png"];
    SAME([@"/a" stringByAppendingPathComponent:@"b" conformingToType:png], @"/a/b.png");
    SAME([@"b.png" stringByAppendingPathExtensionForType:png], @"b.png");
}

static void the_rest(void) {
    SAME([@"{ a = 1; b = (x, y); }" propertyList], (@{@"a" : @"1", @"b" : @[ @"x", @"y" ]}));
    SAME([@"\"k\" = \"v\";" propertyListFromStringsFileFormat], @{@"k" : @"v"});
    BOOL raised = NO;
    @try { [@"{ a = " propertyList]; } @catch (NSException *e) { raised = [e.name isEqualToString:NSParseErrorException]; }
    CHECK(raised);
    NSError *error = nil;
    SAME(([NSString stringWithValidatedFormat:@"%2$@ has %1$d" validFormatSpecifiers:@"%d %@" error:&error, 3, @"Ann"]), @"Ann has 3");
    CHECK(([NSString stringWithValidatedFormat:@"%s" validFormatSpecifiers:@"%d" error:&error, 3]) == nil);
    CHECK(error.code == NSFormattingError);
    CHECK(([NSString stringWithValidatedFormat:@"%d %d" validFormatSpecifiers:@"%d" error:&error, 3]) == nil);
    SAME([@"a b/é" stringByAddingPercentEscapesUsingEncoding:NSISOLatin1StringEncoding], @"a%20b/%E9");
    SAME([@"a%20b%E9" stringByReplacingPercentEscapesUsingEncoding:NSISOLatin1StringEncoding], @"a bé");
    __block int freed = 0;
    unichar *c = malloc(4);
    c[0] = 'h'; c[1] = 'i';
    SAME([[NSString alloc] initWithCharactersNoCopy:c length:2 deallocator:^(unichar *p, NSUInteger n) { freed += n == 2; free(p); }], @"hi");
    CHECK(freed == 1);
}

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    @autoreleasepool {
        conversions();
        files();
        detection();
        transforms();
        comparing();
        paths();
        the_rest();
    }
    if (failures) return 1;
    printf("string encodings: ok\n");
    return 0;
}
