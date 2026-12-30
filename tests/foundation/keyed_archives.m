// Keyed archives: classes under other names, stand-ins, references that are
// kept only if something else keeps the object, a delegate's say, and what
// is read back with the wrong classes.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); failures++; } } while (0)
#define SAME(a, ...) do { id a_ = (a), b_ = (__VA_ARGS__); if (a_ != b_ && ![a_ isEqual:b_]) { \
    printf("FAIL %s:%d: %s is %s\n", __FILE__, __LINE__, #a, [a_ description].UTF8String); failures++; } } while (0)

@interface Node : NSObject <NSSecureCoding>
@property (strong) NSString *name;
@property (strong) id child, friend;
@end
@implementation Node
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)c {
    [c encodeObject:_name forKey:@"name"];
    [c encodeObject:_child forKey:@"child"];
    [c encodeConditionalObject:_friend forKey:@"friend"];
}
- (instancetype)initWithCoder:(NSCoder *)c {
    if ((self = [super init])) _name = [c decodeObjectForKey:@"name"], _child = [c decodeObjectForKey:@"child"], _friend = [c decodeObjectForKey:@"friend"];
    return self;
}
@end
@interface OtherNode : Node
@end
@implementation OtherNode
@end
@interface Ticket : NSObject <NSCoding>
@end
@implementation Ticket
- (id)replacementObjectForKeyedArchiver:(NSKeyedArchiver *)archiver { return @"a ticket"; }
- (void)encodeWithCoder:(NSCoder *)c {}
- (instancetype)initWithCoder:(NSCoder *)c { return [super init]; }
@end
@interface Modern : NSObject <NSCoding>
@end
@implementation Modern
+ (NSArray<NSString *> *)classFallbacksForKeyedArchiver { return @[ @"NoSuchClassEither", @"Node" ]; }
- (void)encodeWithCoder:(NSCoder *)c { [c encodeObject:@"modern" forKey:@"name"]; }
- (instancetype)initWithCoder:(NSCoder *)c { return [super init]; }
@end

static Node *node(NSString *name) {
    Node *n = [Node new];
    n.name = name;
    return n;
}
static NSData *archived(id object) { return [NSKeyedArchiver archivedDataWithRootObject:object requiringSecureCoding:NO error:NULL]; }
static id back(NSData *data) { return [NSKeyedUnarchiver unarchiveObjectWithData:data]; }

@interface Watcher : NSObject <NSKeyedArchiverDelegate>
@property int encoded, finishing, replaced;
@end
@implementation Watcher
- (id)archiver:(NSKeyedArchiver *)a willEncodeObject:(id)o { return [o isEqual:@"secret"] ? @"hidden" : o; }
- (void)archiver:(NSKeyedArchiver *)a didEncodeObject:(id)o { _encoded++; }
- (void)archiver:(NSKeyedArchiver *)a willReplaceObject:(id)o withObject:(id)n { _replaced++; }
- (void)archiverWillFinish:(NSKeyedArchiver *)a { _finishing++; }
@end

int main(void) {
    @autoreleasepool {
        CHECK(!memcmp(archived(@"x").bytes, "bplist00", 8));

        NSMutableData *out = [NSMutableData data];
        NSKeyedArchiver *a = [[NSKeyedArchiver alloc] initForWritingWithMutableData:out];
        [a setClassName:@"OtherNode" forClass:[Node class]];
        SAME([a classNameForClass:[Node class]], @"OtherNode");
        CHECK(![NSKeyedArchiver classNameForClass:[Node class]]);
        [a encodeObject:node(@"n") forKey:NSKeyedArchiveRootObjectKey];
        CHECK(out.length == 0);
        [a finishEncoding];
        CHECK([back(out) class] == [OtherNode class]);
        SAME([back(out) name], @"n");
        [NSKeyedArchiver setClassName:@"OtherNode" forClass:[Node class]];
        CHECK([back(archived(node(@"n"))) class] == [OtherNode class]);
        [NSKeyedArchiver setClassName:nil forClass:[Node class]];
        CHECK([back(archived(node(@"n"))) class] == [Node class]);

        /* conditional: the friend comes only if somebody owns it */
        Node *owner = node(@"owner"), *friend = node(@"friend");
        owner.friend = friend;
        CHECK(![back(archived(owner)) friend]);
        NSArray *both = back(archived(@[ owner, friend ]));
        CHECK([both[0] friend] == both[1] && both[1]);

        SAME(back(archived(@[ [Ticket new] ])), @[ @"a ticket" ]);
        Ticket *t = [Ticket new];
        NSArray *twice = back(archived(@[ t, t ]));
        CHECK(twice.count == 2 && twice[0] == twice[1]);

        /* a class that is not here is read as one it names instead */
        [NSKeyedArchiver setClassName:@"NoSuchClass" forClass:[Modern class]];
        Node *old = back(archived([Modern new]));
        CHECK([old isKindOfClass:[Node class]]);
        SAME(old.name, @"modern");

        Watcher *w = [Watcher new];
        a = [[NSKeyedArchiver alloc] initRequiringSecureCoding:NO];
        a.delegate = w;
        [a encodeObject:@[ @"secret", @"open" ] forKey:NSKeyedArchiveRootObjectKey];
        SAME(back(a.encodedData), @[ @"hidden", @"open" ]);
        CHECK(w.encoded == 3 && w.finishing == 1 && w.replaced == 1);

        NSError *error = nil;
        NSSet *strings = [NSSet setWithObject:[NSString class]];
        NSData *mixed = archived(@[ @"a", @1 ]), *pure = archived(@[ @"a", @"b" ]);
        CHECK(![NSKeyedUnarchiver unarchivedArrayOfObjectsOfClasses:strings fromData:mixed error:&error] && error.code == NSCoderReadCorruptError);
        SAME([NSKeyedUnarchiver unarchivedArrayOfObjectsOfClasses:strings fromData:pure error:NULL], @[ @"a", @"b" ]);
        NSData *map = archived(@{@"k" : @1});
        SAME([NSKeyedUnarchiver unarchivedDictionaryWithKeysOfClass:[NSString class] objectsOfClass:[NSNumber class] fromData:map error:NULL], @{@"k" : @1});
        CHECK(![NSKeyedUnarchiver unarchivedDictionaryWithKeysOfClass:[NSString class] objectsOfClass:[NSString class] fromData:map error:NULL]);

        a = [[NSKeyedArchiver alloc] initRequiringSecureCoding:NO];
        [a encodeBytes:(const uint8_t *)"abcd" length:4 forKey:@"b"];
        [a encodeObject:@{@"x" : @[ @1 ]} forKey:@"list"];
        [a encodeObject:@[ @"s", @2 ] forKey:@"mixed"];
        NSKeyedUnarchiver *u = [[NSKeyedUnarchiver alloc] initForReadingFromData:a.encodedData error:NULL];
        const uint8_t *four = [u decodeBytesForKey:@"b" minimumLength:4];
        CHECK(four && !memcmp(four, "abcd", 4) && !u.error);
        SAME([u decodePropertyListForKey:@"list"], @{@"x" : @[ @1 ]});
        SAME(([u decodeArrayOfObjectsOfClasses:[NSSet setWithObjects:[NSString class], [NSNumber class], nil] forKey:@"mixed"]), @[ @"s", @2 ]);
        CHECK(![u decodeArrayOfObjectsOfClasses:strings forKey:@"mixed"] && u.error.code == NSCoderReadCorruptError);
        u = [[NSKeyedUnarchiver alloc] initForReadingFromData:a.encodedData error:NULL]; /* one that failed reads no more */
        CHECK(![u decodeBytesForKey:@"b" minimumLength:5] && u.error.code == NSCoderReadCorruptError);
    }
    if (!failures) puts("keyed archives ok");
    return failures != 0;
}
