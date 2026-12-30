// With secure coding on, an unarchiver looks at an object's class before it
// makes one: whatever way the archive or the program leads to an unlisted
// class, that class's -initWithCoder: never runs.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <unistd.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); failures++; } } while (0)
#define SAME(a, ...) do { id a_ = (a), b_ = (__VA_ARGS__); if (a_ != b_ && ![a_ isEqual:b_]) { \
    printf("FAIL %s:%d: %s is %s\n", __FILE__, __LINE__, #a, [a_ description].UTF8String); failures++; } } while (0)
#define RAISES(which, ...) do { NSString *n_ = nil; @try { (void)(__VA_ARGS__); } @catch (NSException *e) { n_ = e.name; } \
    if (![n_ isEqual:which]) { printf("FAIL %s:%d: %s raised %s\n", __FILE__, __LINE__, #__VA_ARGS__, n_.UTF8String); failures++; } } while (0)

static int ran; /* how often an unlisted class decoded something */

@interface Evil : NSObject <NSSecureCoding>
@end
@implementation Evil
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)c {}
- (instancetype)initWithCoder:(NSCoder *)c { ran++; return [super init]; }
@end

/* A box that gives a list for `typed` and none for `loose`. */
@interface Box : NSObject <NSSecureCoding>
@property (strong) id typed, loose;
@property (strong) NSSet *seen;
@end
@implementation Box
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)c {
    [c encodeObject:_typed forKey:@"typed"];
    [c encodeObject:_loose forKey:@"loose"];
}
- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super init])) return nil;
    _typed = [c decodeObjectOfClasses:[NSSet setWithObjects:[NSArray class], [NSURL class], nil] forKey:@"typed"];
    _seen = c.allowedClasses;
    _loose = [c decodeObjectForKey:@"loose"];
    return self;
}
@end
@interface SmallBox : Box /* nothing of its own to say */
@end
@implementation SmallBox
@end
@interface SilentBox : Box /* decodes itself, but does not say how safely */
@end
@implementation SilentBox
- (instancetype)initWithCoder:(NSCoder *)c { ran++; return [super initWithCoder:c]; }
@end
@interface Plain : NSObject <NSCoding>
@end
@implementation Plain
- (void)encodeWithCoder:(NSCoder *)c {}
- (instancetype)initWithCoder:(NSCoder *)c { ran++; return [super init]; }
@end
@interface Turncoat : NSObject <NSSecureCoding> /* stands for another class when read */
@end
@implementation Turncoat
+ (BOOL)supportsSecureCoding { return YES; }
+ (Class)classForKeyedUnarchiver { return [Evil class]; }
- (void)encodeWithCoder:(NSCoder *)c {}
- (instancetype)initWithCoder:(NSCoder *)c { return [super init]; }
@end
@interface Hinting : NSObject <NSSecureCoding>
@end
@implementation Hinting
+ (BOOL)supportsSecureCoding { return YES; }
+ (NSArray<NSString *> *)classFallbacksForKeyedArchiver { return @[ @"Evil" ]; }
- (void)encodeWithCoder:(NSCoder *)c {}
- (instancetype)initWithCoder:(NSCoder *)c { return [super init]; }
@end
@interface Opener : NSObject <NSSecureCoding> /* tries to turn the checks off */
@end
@implementation Opener
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)c { [c encodeObject:[Evil new] forKey:@"evil"]; }
- (instancetype)initWithCoder:(NSCoder *)c {
    if ((self = [super init])) {
        ((NSKeyedUnarchiver *)c).requiresSecureCoding = NO;
        [c decodeObjectForKey:@"evil"];
    }
    return self;
}
@end
@interface Substitute : NSObject <NSKeyedUnarchiverDelegate>
@end
@implementation Substitute
- (Class)unarchiver:(NSKeyedUnarchiver *)u cannotDecodeObjectOfClassName:(NSString *)name originalClasses:(NSArray *)classes { return [Evil class]; }
@end

static NSData *archived(id object) { return [NSKeyedArchiver archivedDataWithRootObject:object requiringSecureCoding:NO error:NULL]; }
static NSData *archived_as(id object, NSString *name) {
    NSKeyedArchiver *a = [[NSKeyedArchiver alloc] initRequiringSecureCoding:NO];
    [a setClassName:name forClass:[object class]];
    [a encodeObject:object forKey:NSKeyedArchiveRootObjectKey];
    return a.encodedData;
}
static id read_as(NSSet *classes, NSData *data) {
    NSError *error = nil;
    id found = [NSKeyedUnarchiver unarchivedObjectOfClasses:classes fromData:data error:&error];
    CHECK((found != nil) == (error == nil));
    CHECK(found || ([error.domain isEqual:NSCocoaErrorDomain] && error.code == NSCoderReadCorruptError));
    return found;
}
/* Nothing comes out, and nothing of an unlisted class ran. */
#define REFUSED(...) do { ran = 0; SAME((__VA_ARGS__), nil); CHECK(ran == 0); } while (0)

int main(void) {
    @autoreleasepool {
        Evil *evil = [Evil new];
        NSSet *lists = [NSSet setWithObjects:[NSArray class], [NSDictionary class], [NSSet class], [NSString class], [NSNumber class], nil];
        NSSet *boxes = [lists setByAddingObject:[Box class]], *strings = [NSSet setWithObject:[NSString class]];

        // at any depth
        REFUSED(read_as(lists, archived(evil)));
        REFUSED(read_as(lists, archived(@[ @"a", evil ])));
        REFUSED(read_as(lists, archived(@[ @[ @{@"k" : @[ evil ]} ] ])));
        REFUSED(read_as(lists, archived(@{@"k" : evil})));
        REFUSED(read_as(lists, archived([NSSet setWithObject:evil])));
        REFUSED(read_as(lists, archived([NSOrderedSet orderedSetWithObject:evil])));
        REFUSED([NSKeyedUnarchiver unarchivedArrayOfObjectsOfClasses:strings fromData:archived(@[ @"a", evil ]) error:NULL]);
        REFUSED([NSKeyedUnarchiver unarchivedArrayOfObjectsOfClasses:strings fromData:archived(@[ @[ @"a" ] ]) error:NULL]);
        REFUSED([NSKeyedUnarchiver unarchivedDictionaryWithKeysOfClasses:strings objectsOfClasses:strings fromData:archived(@{@"k" : evil}) error:NULL]);
        ran = 0;
        SAME([read_as([lists setByAddingObject:[Evil class]], archived(@[ evil ])) valueForKey:@"class"], @[ [Evil class] ]);
        CHECK(ran == 1);

        // inside an object that is allowed, with a list of its own and without
        Box *box = [Box new];
        box.typed = @[ evil ];
        REFUSED(read_as(boxes, archived(box)));
        box.typed = nil, box.loose = evil;
        REFUSED(read_as(boxes, archived(box)));
        box.loose = @[ @{@"k" : evil} ];
        REFUSED(read_as(boxes, archived(box)));
        box.typed = @[ [NSURL URLWithString:@"https://example.org/"] ], box.loose = @[ @"a", @{@"k" : @1} ];
        Box *back = read_as([NSSet setWithObject:[Box class]], archived(box));
        SAME(back.typed, box.typed);
        SAME(back.loose, box.loose);
        SAME(back.seen, [NSSet setWithObject:[Box class]]); /* its own list was for that value only */
        box.typed = [NSUUID UUID];
        REFUSED(read_as(boxes, archived(box)));

        // under any name
        NSData *disguised = archived_as([Hinting new], @"Box");
        [NSKeyedUnarchiver setClass:[Evil class] forClassName:@"Box"];
        REFUSED(read_as(boxes, disguised));
        [NSKeyedUnarchiver setClass:nil forClassName:@"Box"];
        for (NSString *name in @[ @"Box", @"NSArray", @"NSString", @"NSDate" ]) {
            NSKeyedUnarchiver *u = [[NSKeyedUnarchiver alloc] initForReadingFromData:archived_as([Hinting new], name) error:NULL];
            [u setClass:[Evil class] forClassName:name];
            REFUSED([u decodeObjectOfClasses:[boxes setByAddingObject:[NSDate class]] forKey:NSKeyedArchiveRootObjectKey]);
            CHECK(u.error.code == NSCoderReadCorruptError);
        }
        REFUSED(read_as(boxes, archived_as([Hinting new], @"NoSuchClass")));
        REFUSED(read_as([NSSet setWithObject:[Turncoat class]], archived([Turncoat new])));
        NSKeyedUnarchiver *u = [[NSKeyedUnarchiver alloc] initForReadingFromData:archived_as([Turncoat new], @"NoSuchClass") error:NULL];
        Substitute *substitute = [Substitute new];
        u.delegate = substitute;
        REFUSED([u decodeObjectOfClasses:boxes forKey:NSKeyedArchiveRootObjectKey]);
        CHECK(u.error != nil);
        REFUSED(read_as(boxes, archived_as([Turncoat new], @"NoSuchClass")));

        // a listed class must also say that it decodes itself safely
        SAME([read_as([NSSet setWithObject:[Box class]], archived([SmallBox new])) class], [SmallBox class]);
        REFUSED(read_as([NSSet setWithObject:[Box class]], archived([SilentBox new])));
        REFUSED(read_as([NSSet setWithObject:[Plain class]], archived([Plain new])));
        REFUSED(read_as([NSSet setWithObject:[NSObject class]], archived([Plain new])));

        // a value's own list is exact; no list allows only what property lists hold
        REFUSED(read_as(strings, archived(@[ @"a" ])));
        REFUSED(read_as(strings, archived(@1)));
        REFUSED(read_as(nil, archived(evil)));
        SAME(read_as([NSSet setWithObject:[NSArray class]], archived(@[ @"a", @1 ])), @[ @"a", @1 ]);
        u = [[NSKeyedUnarchiver alloc] initForReadingFromData:archived(evil) error:NULL];
        CHECK(u.requiresSecureCoding && u.decodingFailurePolicy == NSDecodingFailurePolicySetErrorAndReturn);
        REFUSED([u decodeObjectForKey:NSKeyedArchiveRootObjectKey]);

        // after a failure nothing more is decoded, or it raises
        NSKeyedArchiver *a = [[NSKeyedArchiver alloc] initRequiringSecureCoding:YES];
        [a encodeObject:evil forKey:@"evil"];
        [a encodeObject:@"text" forKey:@"text"];
        [a encodeInt:3 forKey:@"three"];
        u = [[NSKeyedUnarchiver alloc] initForReadingFromData:a.encodedData error:NULL];
        SAME([u decodeObjectOfClass:[NSString class] forKey:@"text"], @"text");
        CHECK([u decodeIntForKey:@"three"] == 3 && !u.error);
        REFUSED([u decodeObjectOfClass:[NSString class] forKey:@"evil"]);
        NSError *first = u.error;
        CHECK(first && ![u decodeObjectOfClass:[NSString class] forKey:@"text"] && [u decodeIntForKey:@"three"] == 0);
        [u failWithError:[NSError errorWithDomain:@"later" code:1 userInfo:nil]];
        CHECK(u.error == first);
        u = [[NSKeyedUnarchiver alloc] initForReadingFromData:a.encodedData error:NULL];
        u.decodingFailurePolicy = NSDecodingFailurePolicyRaiseException;
        ran = 0;
        RAISES(NSInvalidUnarchiveOperationException, [u decodeObjectOfClass:[NSString class] forKey:@"evil"]);
        SAME([u decodeObjectOfClass:[NSString class] forKey:@"text"], @"text");
        RAISES(NSInvalidUnarchiveOperationException, [u decodeIntForKey:@"text"]);
        CHECK(ran == 0);

        // it can be left off, but not turned off again, least of all from inside
        u = [[NSKeyedUnarchiver alloc] initForReadingFromData:a.encodedData error:NULL];
        u.requiresSecureCoding = NO;
        CHECK([[u decodeObjectOfClass:[NSString class] forKey:@"evil"] isKindOfClass:[Evil class]]); /* the class is ignored */
        u.requiresSecureCoding = YES;
        RAISES(NSInvalidArgumentException, u.requiresSecureCoding = NO);
        REFUSED(read_as([NSSet setWithObject:[Opener class]], archived([Opener new])));

        // the older calls take any class
        CHECK([[NSKeyedUnarchiver unarchiveObjectWithData:archived(@[ evil ])][0] isKindOfClass:[Evil class]]);
        CHECK([[NSKeyedUnarchiver unarchiveTopLevelObjectWithData:archived([Plain new]) error:NULL] isKindOfClass:[Plain class]]);
        CHECK(![[NSKeyedUnarchiver alloc] initForReadingWithData:archived(evil)].requiresSecureCoding);

        // what Foundation's classes hold is theirs to list
        NSError *inner = [NSError errorWithDomain:@"inner" code:1 userInfo:@{NSURLErrorKey : [NSURL fileURLWithPath:@"/tmp"]}];
        NSError *outer = [NSError errorWithDomain:@"outer" code:2 userInfo:@{NSUnderlyingErrorKey : inner}];
        SAME([read_as([NSSet setWithObject:[NSError class]], archived(outer)) userInfo][NSUnderlyingErrorKey], inner);
        REFUSED(read_as([NSSet setWithObject:[NSError class]], archived([NSError errorWithDomain:@"d" code:1 userInfo:@{@"k" : evil}])));
        NSAttributedString *linked = [[NSAttributedString alloc] initWithString:@"x" attributes:@{@"NSLink" : [NSURL URLWithString:@"https://example.org/"]}];
        SAME(read_as([NSSet setWithObject:[NSAttributedString class]], archived(linked)), linked);
        REFUSED(read_as([NSSet setWithObject:[NSAttributedString class]], archived([[NSAttributedString alloc] initWithString:@"x" attributes:@{@"k" : evil}])));

        // a mutable string or data is asked for as one, and is one
        for (id text in @[ [@"text" mutableCopy], [[@"text" dataUsingEncoding:NSUTF8StringEncoding] mutableCopy] ]) {
            Class mutable = [text isKindOfClass:[NSString class]] ? [NSMutableString class] : [NSMutableData class];
            id again = read_as([NSSet setWithObject:mutable], archived(text));
            SAME(again, text);
            CHECK([again classForCoder] == mutable);
            SAME(read_as([NSSet setWithObject:class_getSuperclass(mutable)], archived(text)), text);
        }

        // a list named by two keys is held to what each key allows
        a = [[NSKeyedArchiver alloc] initRequiringSecureCoding:NO];
        NSURL *held = [NSURL URLWithString:@"https://example.org/"];
        NSArray *shared = @[ @[ held ] ];
        [a encodeObject:shared forKey:@"wide"];
        [a encodeObject:shared forKey:@"narrow"];
        [a encodeObject:shared forKey:@"again"];
        NSSet *wide = [NSSet setWithObjects:[NSArray class], [NSURL class], nil], *narrow = [NSSet setWithObject:[NSArray class]];
        u = [[NSKeyedUnarchiver alloc] initForReadingFromData:a.encodedData error:NULL];
        SAME([u decodeObjectOfClasses:wide forKey:@"wide"], shared);
        SAME([u decodeObjectOfClasses:wide forKey:@"again"], shared);
        CHECK(!u.error && ![u decodeObjectOfClasses:narrow forKey:@"narrow"] && u.error);

        // one nested deeper than the stack goes is refused, on any thread
        NSMutableArray *nested = [NSMutableArray arrayWithObjects:@"$null", @{@"$classname" : @"NSArray"}, nil];
        for (NSUInteger i = 0; i < 200000; i++)
            [nested addObject:@{@"$class" : @{@"CF$UID" : @1}, @"NS.objects" : @[ @{@"CF$UID" : @(i + 3)} ]}];
        [nested addObject:@"end"];
        NSData *deep = [NSPropertyListSerialization dataWithPropertyList:@{@"$archiver" : @"NSKeyedArchiver", @"$top" : @{@"root" : @{@"CF$UID" : @2}},
                                                                           @"$objects" : nested} format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
        REFUSED(read_as(narrow, deep));
        NSThread *thread = [[NSThread alloc] initWithBlock:^{ @autoreleasepool { REFUSED(read_as(narrow, deep)); } }];
        [thread start];
        while (!thread.finished) usleep(1000);

        // archives that are not what they should be
        for (id top in @[ @"top", @[], @{@"root" : @{@"CF$UID" : @1}} ])
            for (id object in @[ @{}, @{@"$class" : @{@"CF$UID" : @2}}, @{@"$class" : @{@"CF$UID" : @2}, @"NS.objects" : @5, @"NS.keys" : @"k"},
                                 @{@"$class" : @{@"CF$UID" : @2}, @"NS.objects" : @[ @{@"CF$UID" : @1} ]} ])
                for (id cls in @[ @"NSArray", @{}, @{@"$classname" : @5}, @{@"$classname" : @"NSArray"}, @{@"$classname" : @"NSDictionary"},
                                  @{@"$classname" : @"NSURL"}, @{@"$classname" : @"NSDate"}, @{@"$classname" : @"Nothing", @"$classhints" : @5} ]) {
                    NSData *data = [NSPropertyListSerialization dataWithPropertyList:@{@"$archiver" : @"NSKeyedArchiver", @"$top" : top,
                                                                                       @"$objects" : @[ @"$null", object, cls ]}
                                                                              format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
                    CHECK(data != nil);
                    [NSKeyedUnarchiver unarchivedObjectOfClasses:[lists setByAddingObject:[NSURL class]] fromData:data error:NULL];
                    [NSKeyedUnarchiver unarchiveObjectWithData:data];
                }
    }
    if (!failures) puts("secure unarchive ok");
    return failures != 0;
}
