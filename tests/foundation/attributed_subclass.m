// A program's own NSMutableAttributedString subclass: the four methods it
// provides are enough for all the others.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

@interface Text : NSMutableAttributedString {
    NSMutableAttributedString *_inner;
@public
    int edits, begun, ended;
}
@end
@implementation Text
- (instancetype)init {
    self = [super init];
    _inner = [NSMutableAttributedString new];
    return self;
}
- (NSString *)string { return _inner.string; }
- (NSDictionary *)attributesAtIndex:(NSUInteger)i effectiveRange:(NSRangePointer)r {
    return [_inner attributesAtIndex:i effectiveRange:r];
}
- (void)replaceCharactersInRange:(NSRange)r withString:(NSString *)s {
    edits++;
    [_inner replaceCharactersInRange:r withString:s];
}
- (void)setAttributes:(NSDictionary *)a range:(NSRange)r {
    edits++;
    [_inner setAttributes:a range:r];
}
- (void)beginEditing { begun++; }
- (void)endEditing { ended++; }
@end
@interface Bare : NSAttributedString
@end
@implementation Bare
@end

int main(void) {
    @autoreleasepool {
        Text *t = [Text new];
        CHECK([t isKindOfClass:[Text class]] && t.length == 0);
        NSMutableAttributedString *src = [[NSMutableAttributedString alloc] initWithString:@"hello" attributes:@{@"k" : @1}];
        [src appendAttributedString:[[NSAttributedString alloc] initWithString:@" world" attributes:@{@"k" : @2}]];
        [t setAttributedString:src];
        CHECK([t.string isEqualToString:@"hello world"] && t.length == 11 && t->begun == 1 && t->ended == 1);
        NSRange r;
        CHECK([[t attribute:@"k" atIndex:7 effectiveRange:&r] isEqual:@2] && r.location == 5 && r.length == 6);
        CHECK([t isEqualToAttributedString:src] && [src isEqual:t]);

        [t addAttribute:@"b" value:@YES range:NSMakeRange(3, 4)];
        CHECK([[t attribute:@"k" atIndex:4 effectiveRange:NULL] isEqual:@1] && [[t attribute:@"k" atIndex:5 effectiveRange:NULL] isEqual:@2]);
        CHECK([[t attribute:@"b" atIndex:6 effectiveRange:NULL] isEqual:@YES] && ![t attribute:@"b" atIndex:7 effectiveRange:NULL]);
        [t addAttributes:@{@"k" : @3} range:NSMakeRange(0, 11)];
        [t removeAttribute:@"b" range:NSMakeRange(0, 11)];
        [t attributesAtIndex:5 longestEffectiveRange:&r inRange:NSMakeRange(0, 11)];
        CHECK(r.location == 0 && r.length == 11);

        // Copies are ordinary strings, and other strings take text from it.
        NSAttributedString *copy = [t copy];
        CHECK(![copy isKindOfClass:[Text class]] && [copy isEqual:t] && CFGetTypeID((__bridge CFTypeRef)copy) == CFAttributedStringGetTypeID());
        NSMutableAttributedString *m = [t mutableCopy];
        [m appendAttributedString:t];
        CHECK(m.length == 22 && [[m attribute:@"k" atIndex:20 effectiveRange:NULL] isEqual:@3]);
        CHECK([[[NSAttributedString alloc] initWithAttributedString:t] isEqual:t]);
        CHECK([[t attributedSubstringFromRange:NSMakeRange(6, 5)].string isEqualToString:@"world"]);
        [t appendAttributedString:t];
        CHECK(t.length == 22);
        [t deleteCharactersInRange:NSMakeRange(0, 21)];
        CHECK([t.string isEqualToString:@"d"]);

        BOOL raised = NO;
        @try { (void)[Bare new].string; } @catch (NSException *e) { raised = [e.name isEqual:NSInvalidArgumentException]; }
        CHECK(raised);
        CHECK([[NSMutableAttributedString new] isKindOfClass:[NSMutableAttributedString class]]);
    }
    puts("ok");
    return 0;
}
