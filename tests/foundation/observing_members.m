// Observing the members of a list or set, keys that depend on others, and what
// key-value coding does with nil, checks and an object's own list methods.
#import <Foundation/Foundation.h>
#include <stdio.h>

static int failures;
#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); failures++; } } while (0)
#define SAME(a, ...) do { id a_ = (a), b_ = (__VA_ARGS__); if (a_ != b_ && ![a_ isEqual:b_]) { \
    printf("FAIL %s:%d: %s is %s\n", __FILE__, __LINE__, #a, [a_ description].UTF8String); failures++; } } while (0)
#define RAISES(expected, ...) do { NSString *got = nil; @try { (void)(__VA_ARGS__); } @catch (NSException *e) { got = e.name; } SAME(got, expected); } while (0)

@interface Person : NSObject
@property (copy) NSString *first, *last;
@property int age;
@property (strong) NSArray *pets;
@property (strong) NSSet *tags;
@property (strong) NSOrderedSet *order;
@property (strong) Person *boss;
@property (readonly) NSString *fullName, *bossName, *badge;
@end
@implementation Person
- (NSString *)fullName { return [NSString stringWithFormat:@"%@ %@", _first, _last]; }
+ (NSSet *)keyPathsForValuesAffectingFullName { return [NSSet setWithObjects:@"first", @"last", nil]; }
- (NSString *)bossName { return _boss.first; }
+ (NSSet *)keyPathsForValuesAffectingBossName { return [NSSet setWithObject:@"boss.first"]; }
- (NSString *)badge { return [NSString stringWithFormat:@"%d", _age]; }
- (BOOL)validateAge:(id *)value error:(NSError **)error {
    if ([*value intValue] >= 0) return YES;
    if ([*value intValue] == -1) {
        *value = @0;
        return YES;
    }
    if (error) *error = [NSError errorWithDomain:@"Age" code:1 userInfo:nil];
    return NO;
}
@end
@interface Kind : Person
@end
@implementation Kind
- (void)setNilValueForKey:(NSString *)key { [self setValue:@7 forKey:key]; }
@end

/* A list with methods of its own and no setter. */
@interface Shelf : NSObject {
    NSMutableArray *_store;
}
@property int calls;
@end
@implementation Shelf
- (instancetype)init {
    if ((self = [super init])) _store = [NSMutableArray arrayWithObject:@"a"];
    return self;
}
- (NSUInteger)countOfBooks { return _store.count; }
- (id)objectInBooksAtIndex:(NSUInteger)i { return _store[i]; }
- (void)insertObject:(id)o inBooksAtIndex:(NSUInteger)i { _calls++; [_store insertObject:o atIndex:i]; }
- (void)removeObjectFromBooksAtIndex:(NSUInteger)i { _calls++; [_store removeObjectAtIndex:i]; }
@end

@interface Watcher : NSObject
@property (strong) NSMutableArray *seen;
@end
@implementation Watcher
- (instancetype)init {
    if ((self = [super init])) _seen = [NSMutableArray array];
    return self;
}
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)o change:(NSDictionary *)c context:(void *)context { [_seen addObject:c]; }
@end

int main(void) {
    @autoreleasepool {
        NSKeyValueObservingOptions both = NSKeyValueObservingOptionOld | NSKeyValueObservingOptionNew;
        Person *p = [Person new];
        Watcher *w = [Watcher new];
        p.first = @"Ann", p.last = @"Lee";

        /* a key that depends on two others */
        [p addObserver:w forKeyPath:@"fullName" options:both context:NULL];
        p.first = @"Bea";
        CHECK(w.seen.count == 1);
        SAME(w.seen.lastObject[NSKeyValueChangeOldKey], @"Ann Lee");
        SAME(w.seen.lastObject[NSKeyValueChangeNewKey], @"Bea Lee");
        [p removeObserver:w forKeyPath:@"fullName"];
        p.last = @"Ray";
        CHECK(w.seen.count == 1);

        /* one that depends on another object's, whichever it is now */
        [p addObserver:w forKeyPath:@"bossName" options:both context:NULL];
        Person *boss = [Person new];
        boss.first = @"Cy";
        p.boss = boss;
        SAME(w.seen.lastObject[NSKeyValueChangeNewKey], @"Cy");
        boss.first = @"Di";
        SAME(w.seen.lastObject[NSKeyValueChangeNewKey], @"Di");
        SAME(w.seen.lastObject[NSKeyValueChangeOldKey], @"Cy");
        CHECK(w.seen.count == 3);
        [p removeObserver:w forKeyPath:@"bossName"];
        [Person setKeys:@[ @"age" ] triggerChangeNotificationsForDependentKey:@"badge"];
        [p addObserver:w forKeyPath:@"badge" options:both context:NULL];
        p.age = 4;
        SAME(w.seen.lastObject[NSKeyValueChangeNewKey], @"4");
        [p removeObserver:w forKeyPath:@"badge"];

        /* members of a list kept by a property */
        [w.seen removeAllObjects];
        p.pets = @[ @"cat" ];
        [p addObserver:w forKeyPath:@"pets" options:both context:NULL];
        NSMutableArray *pets = [p mutableArrayValueForKey:@"pets"];
        [pets addObject:@"dog"];
        SAME(p.pets, @[ @"cat", @"dog" ]);
        CHECK(w.seen.count == 1);
        SAME(w.seen[0], @{NSKeyValueChangeKindKey : @(NSKeyValueChangeInsertion), NSKeyValueChangeIndexesKey : [NSIndexSet indexSetWithIndex:1],
                          NSKeyValueChangeNewKey : @[ @"dog" ]});
        [pets replaceObjectAtIndex:0 withObject:@"cow"];
        SAME(w.seen[1], @{NSKeyValueChangeKindKey : @(NSKeyValueChangeReplacement), NSKeyValueChangeIndexesKey : [NSIndexSet indexSetWithIndex:0],
                          NSKeyValueChangeNewKey : @[ @"cow" ], NSKeyValueChangeOldKey : @[ @"cat" ]});
        [pets removeObject:@"cow"];
        SAME(w.seen[2], @{NSKeyValueChangeKindKey : @(NSKeyValueChangeRemoval), NSKeyValueChangeIndexesKey : [NSIndexSet indexSetWithIndex:0],
                          NSKeyValueChangeOldKey : @[ @"cow" ]});
        SAME(pets, @[ @"dog" ]);
        CHECK([pets containsObject:@"dog"] && CFArrayGetCount((__bridge CFArrayRef)pets) == 1);
        CFArrayAppendValue((__bridge CFMutableArrayRef)pets, CFSTR("eel"));
        SAME(p.pets, @[ @"dog", @"eel" ]);
        p.pets = @[];
        SAME(w.seen.lastObject[NSKeyValueChangeKindKey], @(NSKeyValueChangeSetting));
        RAISES(NSRangeException, [pets removeObjectAtIndex:0]);
        [p removeObserver:w forKeyPath:@"pets"];

        /* a set */
        [w.seen removeAllObjects];
        p.tags = [NSSet setWithObject:@"x"];
        [p addObserver:w forKeyPath:@"tags" options:both context:NULL];
        NSMutableSet *tags = [p mutableSetValueForKey:@"tags"];
        [tags unionSet:[NSSet setWithObjects:@"x", @"y", nil]];
        SAME(w.seen.lastObject, @{NSKeyValueChangeKindKey : @(NSKeyValueChangeInsertion), NSKeyValueChangeNewKey : [NSSet setWithObject:@"y"]});
        [tags setSet:[NSSet setWithObjects:@"y", @"z", nil]];
        SAME(w.seen.lastObject, @{NSKeyValueChangeKindKey : @(NSKeyValueChangeReplacement), NSKeyValueChangeNewKey : [NSSet setWithObject:@"z"],
                                  NSKeyValueChangeOldKey : [NSSet setWithObject:@"x"]});
        [tags removeObject:@"y"];
        SAME(w.seen.lastObject, @{NSKeyValueChangeKindKey : @(NSKeyValueChangeRemoval), NSKeyValueChangeOldKey : [NSSet setWithObject:@"y"]});
        SAME(p.tags, [NSSet setWithObject:@"z"]);
        CHECK(w.seen.count == 3 && CFSetGetCount((__bridge CFSetRef)tags) == 1);
        [p removeObserver:w forKeyPath:@"tags"];
        [[p mutableOrderedSetValueForKey:@"order"] addObject:@"o"];
        SAME(p.order, [NSOrderedSet orderedSetWithObject:@"o"]);

        /* an object's own methods for its list */
        Shelf *s = [Shelf new];
        SAME([s valueForKey:@"books"], @[ @"a" ]);
        NSMutableArray *books = [s mutableArrayValueForKey:@"books"];
        [w.seen removeAllObjects];
        [s addObserver:w forKeyPath:@"books" options:both context:NULL];
        [books insertObject:@"b" atIndex:0];
        CHECK(s.calls == 1 && w.seen.count == 1);
        SAME([s valueForKey:@"books"], @[ @"b", @"a" ]);
        [s removeObserver:w forKeyPath:@"books"];

        /* told by hand */
        [w.seen removeAllObjects];
        p.pets = @[ @"one", @"two" ];
        [p addObserver:w forKeyPath:@"pets" options:NSKeyValueObservingOptionPrior | NSKeyValueObservingOptionOld context:NULL];
        NSIndexSet *second = [NSIndexSet indexSetWithIndex:1];
        [p willChange:NSKeyValueChangeRemoval valuesAtIndexes:second forKey:@"pets"];
        [p didChange:NSKeyValueChangeRemoval valuesAtIndexes:second forKey:@"pets"];
        CHECK(w.seen.count == 2 && [w.seen[0][NSKeyValueChangeNotificationIsPriorKey] boolValue] && !w.seen[1][NSKeyValueChangeNotificationIsPriorKey]);
        SAME(w.seen[1][NSKeyValueChangeOldKey], @[ @"two" ]);
        CHECK(p.observationInfo != NULL && ![Person new].observationInfo);
        [p removeObserver:w forKeyPath:@"pets"];

        RAISES(NSInvalidArgumentException, [p setValue:nil forKey:@"age"]);
        CHECK(p.age == 4);
        Kind *k = [Kind new];
        [k setValue:nil forKey:@"age"];
        CHECK(k.age == 7);
        [p setValue:nil forKey:@"first"];
        CHECK(!p.first);

        NSError *error = nil;
        id value = @-1;
        CHECK([p validateValue:&value forKey:@"age" error:&error] && [value isEqual:@0]);
        value = @-5;
        CHECK(![p validateValue:&value forKey:@"age" error:&error] && error.code == 1);
        CHECK([p validateValue:&value forKey:@"first" error:&error]);
        p.boss = boss;
        CHECK(![p validateValue:&value forKeyPath:@"boss.age" error:NULL]);
    }
    if (!failures) puts("observing members ok");
    return failures != 0;
}
