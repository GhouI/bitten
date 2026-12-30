// Data changed in the middle, compressed, discarded and given back; what an
// error knows of itself; and memory by the page.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); failures++; } } while (0)
#define SAME(a, ...) do { id a_ = (a), b_ = (__VA_ARGS__); if (a_ != b_ && ![a_ isEqual:b_]) { \
    printf("FAIL %s:%d: %s is %s\n", __FILE__, __LINE__, #a, [a_ description].UTF8String); failures++; } } while (0)
#define RAISES(expected, ...) do { NSString *got = nil; @try { (void)(__VA_ARGS__); } @catch (NSException *e) { got = e.name; } SAME(got, expected); } while (0)

static NSData *D(const char *s) { return [NSData dataWithBytes:s length:strlen(s)]; }
static NSMutableData *M(const char *s) { return [NSMutableData dataWithBytes:s length:strlen(s)]; }

static void replaced(void) {
    NSMutableData *d = M("abcdef");
    [d replaceBytesInRange:NSMakeRange(1, 2) withBytes:"XYZW" length:4];
    SAME(d, D("aXYZWdef"));
    [d replaceBytesInRange:NSMakeRange(1, 4) withBytes:"-" length:1];
    SAME(d, D("a-def"));
    [d replaceBytesInRange:NSMakeRange(5, 0) withBytes:"!" length:1];
    SAME(d, D("a-def!"));
    [d replaceBytesInRange:NSMakeRange(0, 2) withBytes:NULL length:0];
    SAME(d, D("def!"));
    [d replaceBytesInRange:NSMakeRange(0, 0) withBytes:(const char *)d.bytes + 1 length:3];
    SAME(d, D("ef!def!"));
    RAISES(NSRangeException, [d replaceBytesInRange:NSMakeRange(6, 2) withBytes:"x" length:1]);
}

static void compressed(void) {
    NSMutableData *text = [NSMutableData data], *noise = [NSMutableData dataWithLength:70000];
    for (int i = 0; i < 5000; i++) [text appendData:D("the same words again, ")];
    uint32_t x = 1;
    for (NSUInteger i = 0; i < noise.length; i++) ((uint8_t *)noise.mutableBytes)[i] = (uint8_t)((x = x * 1103515245 + 12345) >> 16);
    for (NSDataCompressionAlgorithm a = NSDataCompressionAlgorithmLZFSE; a <= NSDataCompressionAlgorithmZlib; a++) {
        NSError *error = nil;
        for (NSData *d in @[ text, noise, D("x"), [NSData data] ]) {
            NSData *small = [d compressedDataUsingAlgorithm:a error:&error];
            NSData *again = [small decompressedDataUsingAlgorithm:a error:&error];
            if (!small || ![again isEqual:d]) printf("FAIL algorithm %ld, %lu bytes\n", (long)a, d.length), failures++;
            if (d == text) CHECK(small.length < d.length / 10);
        }
        CHECK(![D("this is not compressed at all") decompressedDataUsingAlgorithm:a error:&error]);
        CHECK(error.code == NSDecompressionFailedError && [error.domain isEqual:NSCocoaErrorDomain]);
        NSMutableData *m = [text mutableCopy];
        CHECK([m compressUsingAlgorithm:a error:NULL] && m.length < text.length && [m decompressUsingAlgorithm:a error:NULL]);
        SAME(m, text);
    }
    /* the .xz form, whole */
    NSData *xz = [D("hello") compressedDataUsingAlgorithm:NSDataCompressionAlgorithmLZMA error:NULL];
    CHECK(!memcmp(xz.bytes, "\xfd" "7zXZ", 6));
}

static void discarded(void) {
    NSPurgeableData *p = [[NSPurgeableData alloc] initWithBytes:"abc" length:3];
    [p discardContentIfPossible];
    CHECK(!p.isContentDiscarded && p.length == 3 && !memcmp(p.bytes, "abc", 3));
    [p appendBytes:"d" length:1];
    SAME(p, D("abcd"));
    [p endContentAccess];
    RAISES(NSInternalInconsistencyException, p.bytes);
    CHECK([p beginContentAccess]);
    [p discardContentIfPossible];
    CHECK(!p.isContentDiscarded);
    [p endContentAccess];
    @autoreleasepool {
        id proxy = p.autoContentAccessingProxy;
        [p discardContentIfPossible];
        CHECK(!p.isContentDiscarded && [proxy length] == 4);
    }
    NSCache *cache = [NSCache new];
    [cache setObject:p forKey:@"p"];
    CHECK([cache objectForKey:@"p"] == p);
    [p discardContentIfPossible];
    CHECK(p.isContentDiscarded && ![p beginContentAccess] && !p.autoContentAccessingProxy);
    CHECK(![cache objectForKey:@"p"]);

    __block int freed = 0;
    @autoreleasepool {
        NSData *d = [[NSData alloc] initWithBytesNoCopy:strdup("own") length:3 deallocator:NSDataDeallocatorFree];
        CHECK(d.length == 3);
        d = [[NSData alloc] initWithBytesNoCopy:(void *)"k" length:1 deallocator:^(void *b, NSUInteger n) { freed++; }];
        CHECK(d.length == 1);
    }
    CHECK(freed == 1);

    NSUInteger page = NSPageSize();
    CHECK(page == 1ul << NSLogPageSize() && NSRoundUpToMultipleOfPageSize(1) == page && NSRoundUpToMultipleOfPageSize(page) == page);
    CHECK(NSRoundDownToMultipleOfPageSize(page * 2 - 1) == page && NSRealMemoryAvailable() > page);
    char *from = NSAllocateMemoryPages(page), *to = NSAllocateMemoryPages(page);
    CHECK(!((uintptr_t)from % page) && !from[page - 1]);
    strcpy(from, "paged");
    NSCopyMemoryPages(from, to, page);
    CHECK(!strcmp(to, "paged"));
    NSDeallocateMemoryPages(from, page);
    NSDeallocateMemoryPages(to, page);
}

static void errors(void) {
    NSError *a = [NSError errorWithDomain:NSPOSIXErrorDomain code:2 userInfo:nil], *b = [NSError errorWithDomain:NSPOSIXErrorDomain code:13 userInfo:nil];
    SAME(([NSError errorWithDomain:@"x" code:1 userInfo:@{NSUnderlyingErrorKey : a, NSMultipleUnderlyingErrorsKey : @[ b ]}].underlyingErrors), @[ a, b ]);
    SAME(a.underlyingErrors, @[]);

    NSError *mine = [NSError errorWithDomain:@"Mine" code:7 userInfo:nil];
    SAME(mine.localizedDescription, @"The operation couldn\u2019t be completed. (Mine error 7.)");
    [NSError setUserInfoValueProviderForDomain:@"Mine" provider:^id(NSError *e, NSString *key) {
        if ([key isEqual:NSLocalizedFailureReasonErrorKey]) return @"It rained.";
        return [key isEqual:NSLocalizedRecoverySuggestionErrorKey] ? [NSString stringWithFormat:@"Try %ld", (long)e.code] : nil;
    }];
    CHECK([NSError userInfoValueProviderForDomain:@"Mine"] && ![NSError userInfoValueProviderForDomain:@"Yours"]);
    SAME(mine.localizedDescription, @"The operation couldn\u2019t be completed. It rained.");
    SAME(mine.localizedRecoverySuggestion, @"Try 7");
    SAME(mine.userInfo, @{});
    NSError *told = [NSError errorWithDomain:@"Mine" code:7 userInfo:@{NSLocalizedFailureReasonErrorKey : @"It snowed.", NSLocalizedFailureErrorKey : @"No picnic."}];
    SAME(told.localizedDescription, @"No picnic. It snowed.");
    [NSError setUserInfoValueProviderForDomain:@"Mine" provider:nil];
    CHECK(!mine.localizedFailureReason);
}

int main(void) {
    @autoreleasepool {
        replaced();
        compressed();
        discarded();
        errors();
    }
    if (!failures) puts("data and errors ok");
    return failures != 0;
}
