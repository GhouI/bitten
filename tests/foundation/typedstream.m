// NSArchiver and NSUnarchiver: archives in Apple's typedstream format, read
// and written byte for byte, and objects that code themselves without keys.
#import <Foundation/Foundation.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)
#define RAISES(name_, ...) do { NSString *got = nil; @try { __VA_ARGS__; } @catch (NSException *e) { got = e.name; } CHECK([got isEqual:name_]); } while (0)

typedef struct { char c; double d; struct { short s; float f; } in; } Mixed;

@interface Node : NSObject <NSCoding> {
  @public
    NSString *name;
    Node *__weak parent;
    NSMutableArray *children;
    Mixed mixed;
    long long numbers[3];
    char *text;
    SEL action;
    Class kind;
}
@end
@implementation Node
+ (void)initialize { if (self == [Node class]) [self setVersion:300]; }
- (void)encodeWithCoder:(NSCoder *)c {
    [c encodeObject:name];
    [c encodeConditionalObject:parent];
    [c encodeObject:children];
    [c encodeValueOfObjCType:@encode(Mixed) at:&mixed];
    [c encodeArrayOfObjCType:@encode(long long) count:3 at:numbers];
    [c encodeValuesOfObjCTypes:"*:#", &text, &action, &kind];
    [c encodeRect:NSMakeRect(1, 2.5, -3, 400)];
    [c encodeBytes:"raw" length:3];
}
- (id)initWithCoder:(NSCoder *)c {
    if ((self = [super init])) {
        CHECK([c versionForClassName:@"Node"] == 300);
        name = [c decodeObject];
        parent = [c decodeObject];
        children = [c decodeObject];
        [c decodeValueOfObjCType:@encode(Mixed) at:&mixed];
        [c decodeArrayOfObjCType:@encode(long long) count:3 at:numbers];
        [c decodeValuesOfObjCTypes:"*:#", &text, &action, &kind];
        CHECK(NSEqualRects([c decodeRect], NSMakeRect(1, 2.5, -3, 400)));
        NSUInteger length = 0;
        CHECK(!memcmp([c decodeBytesWithReturnedLength:&length], "raw", 3) && length == 3);
    }
    return self;
}
@end
/* Writes more than it reads. */
@interface Older : NSObject <NSCoding>
@end
@implementation Older
- (void)encodeWithCoder:(NSCoder *)c {
    int i = 7;
    [c encodeValueOfObjCType:"i" at:&i];
    [c encodeObject:@[ @"left", @"over" ]];
}
- (id)initWithCoder:(NSCoder *)c { return [super init]; }
@end

static id round_trip(id o) { return [NSUnarchiver unarchiveObjectWithData:[NSArchiver archivedDataWithRootObject:o]]; }

int main(void) {
    @autoreleasepool {
        /* what a Mac writes for these */
        static const char hello[] = "\x04\x0bstreamtyped\x81\xe8\x03\x84\x01@\x84\x84\x84\x08NSString\x01\x84\x84\x08NSObject\x00\x85\x84\x01+\x05hello\x86";
        NSData *golden = [NSData dataWithBytes:hello length:sizeof hello - 1];
        CHECK([[NSUnarchiver unarchiveObjectWithData:golden] isEqual:@"hello"]);
        NSString *plain = [NSString stringWithUTF8String:"hello"];
        CHECK([[NSArchiver archivedDataWithRootObject:plain] isEqual:golden]);
        static const char message[] =
            "\x04\x0bstreamtyped\x81\xe8\x03\x84\x01@\x84\x84\x84\x12NSAttributedString\x00\x84\x84\x08NSObject\x00\x85\x92"
            "\x84\x84\x84\x08NSString\x01\x94\x84\x01+\x02hi\x86\x84\x02iI\x01\x02\x92\x84\x84\x84\x0cNSDictionary\x00\x94\x84\x01i\x01"
            "\x92\x84\x96\x96\x04Part\x86\x92\x84\x84\x84\x08NSNumber\x00\x84\x84\x07NSValue\x00\x94\x84\x01*\x84\x99\x99\x00\x86\x86\x86";
        NSData *styled = [NSData dataWithBytes:message length:sizeof message - 1];
        NSAttributedString *a = [NSUnarchiver unarchiveObjectWithData:styled];
        CHECK([a.string isEqual:@"hi"] && [[a attribute:@"Part" atIndex:1 effectiveRange:NULL] isEqual:@0]);
        CHECK([[NSArchiver archivedDataWithRootObject:a] isEqual:styled]);
        /* the same from a big-endian machine */
        static const char big[] = "\x04\x0btypedstream\x81\x03\xe8\x84\x01i\x82\x00\x01\x00\x02";
        NSUnarchiver *u = [[NSUnarchiver alloc] initForReadingWithData:[NSData dataWithBytes:big length:sizeof big - 1]];
        int i = 0;
        CHECK(u.systemVersion == 1000 && !u.isAtEnd);
        [u decodeValueOfObjCType:"i" at:&i];
        CHECK(i == 0x10002 && u.isAtEnd);

        int seven = 0;
        [@7 getValue:&seven];
        CHECK(seven == 7);
        id all = @{ @"numbers" : @[ @0, @-110, @-111, @127, @128, @-40000, @3000000000LL, @(LLONG_MIN), @(ULLONG_MAX), @1.5, @(-2.0f), @0.1 ],
                    @"date" : [NSDate dateWithTimeIntervalSinceReferenceDate:12345.25],
                    @"data" : [@"\u00e9\u4e2d" dataUsingEncoding:NSUTF8StringEncoding],
                    @"text" : @"\u00e9\u4e2d", @"null" : [NSNull null], @"set" : [NSSet setWithObjects:@1, @"two", nil],
                    @"url" : [NSURL URLWithString:@"b/c" relativeToURL:[NSURL URLWithString:@"https://a.example/x/"]],
                    @"rect" : [NSValue valueWithRect:NSMakeRect(1, 2, 3.5, 4)], @"empty" : @"" };
        CHECK([round_trip(@YES) boolValue] && ![round_trip(@NO) boolValue]);
        NSDictionary *back = round_trip(all);
        for (id key in all) CHECK([key isEqual:@"url"] || [back[key] isEqual:all[key]]);
        CHECK([[back[@"url"] absoluteString] isEqual:@"https://a.example/x/b/c"] && back.count == 9);
        /* a copy of what cannot change is the thing itself, and so it is archived as such */
        NSArray *array = @[ @1 ];
        NSDictionary *dictionary = @{ @1 : @2 };
        NSSet *set = [NSSet setWithObject:@1];
        NSData *bytes = [NSData dataWithBytes:"b" length:1];
        CHECK([array copy] == array && [dictionary copy] == dictionary && [set copy] == set && [bytes copy] == bytes);
        for (id o in @[ array, dictionary, set, bytes, @"s" ]) {
            id changing = [o mutableCopy], copy = [changing copy];
            CHECK(copy != changing && [copy isEqual:o] && [round_trip(o) copy] != nil);
            NSString *name = [[NSString alloc] initWithData:[NSArchiver archivedDataWithRootObject:o] encoding:NSISOLatin1StringEncoding];
            NSString *other = [[NSString alloc] initWithData:[NSArchiver archivedDataWithRootObject:changing] encoding:NSISOLatin1StringEncoding];
            CHECK(![name containsString:@"NSMutable"] && [other containsString:@"NSMutable"]);
        }
        NSMutableArray *m = round_trip([NSMutableArray arrayWithObject:[NSMutableString stringWithString:@"m"]]);
        [m addObject:@"n"];
        [m[0] appendString:@"!"];
        CHECK([m isEqual:(@[ @"m!", @"n" ])]);

        Node *root = [Node new], *child = [Node new];
        root->name = child->name = @"same";
        root->children = [NSMutableArray arrayWithObjects:child, child, nil];
        child->parent = root;
        root->mixed = (Mixed){'x', 0.1, {-300, 2.25f}};
        root->numbers[0] = 1LL << 40;
        root->numbers[2] = -5;
        root->text = "c string";
        root->action = @selector(description);
        root->kind = [NSString class];
        Node *r = round_trip(root);
        CHECK(r->name == ((Node *)r->children[0])->name && r->children[0] == r->children[1] && ((Node *)r->children[0])->parent == r);
        CHECK(r->mixed.c == 'x' && r->mixed.d == 0.1 && r->mixed.in.s == -300 && r->mixed.in.f == 2.25f);
        CHECK(r->numbers[0] == 1LL << 40 && r->numbers[1] == 0 && r->numbers[2] == -5);
        CHECK(!strcmp(r->text, "c string") && r->action == @selector(description) && r->kind == [NSString class]);
        /* nothing else in the archive holds the parent */
        CHECK(((Node *)round_trip(child))->parent == nil);

        NSArray *after = round_trip(@[ [Older new], @"next" ]);
        CHECK([after[0] isKindOfClass:[Older class]] && [after[1] isEqual:@"next"]);

        NSMutableData *out = [NSMutableData data];
        NSArchiver *w = [[NSArchiver alloc] initForWritingWithMutableData:out];
        [w encodeClassName:@"Older" intoClassName:@"Ancient"];
        [w encodeRootObject:[Older new]];
        RAISES(NSInconsistentArchiveException, [NSUnarchiver unarchiveObjectWithData:out]);
        u = [[NSUnarchiver alloc] initForReadingWithData:out];
        [u decodeClassName:@"Ancient" asClassName:@"Older"];
        CHECK([[u decodeObject] isKindOfClass:[Older class]]);

        RAISES(NSInconsistentArchiveException, [NSUnarchiver unarchiveObjectWithData:[NSData data]]);
        RAISES(NSInvalidArgumentException, [NSArchiver archivedDataWithRootObject:[NSObject new]]);
        /* no archive that was cut short or damaged is read as if it were whole, or crashes */
        for (NSUInteger n = 0; n < styled.length; n++) {
            RAISES(NSInconsistentArchiveException, [NSUnarchiver unarchiveObjectWithData:[styled subdataWithRange:NSMakeRange(0, n)]]);
            for (int b = 0; b < 256; b += 5) {
                NSMutableData *bad = [styled mutableCopy];
                ((uint8_t *)bad.mutableBytes)[n] = (uint8_t)b;
                @try { [NSUnarchiver unarchiveObjectWithData:bad]; } @catch (NSException *e) { }
            }
        }
        puts("foundation typedstream ok");
    }
    return 0;
}
