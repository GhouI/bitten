// Foundation's value classes say they can be archived, and come back equal
// from a keyed archive, also as members of collections; NSNull is a value.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)

@interface NSSortDescriptor : NSObject <NSCopying, NSSecureCoding>
- (instancetype)initWithKey:(NSString *)key ascending:(BOOL)ascending selector:(SEL)selector;
@property (readonly) NSString *key;
@property (readonly) BOOL ascending;
@property (readonly) SEL selector;
@end

/* A coder that is not an archiver: what an object writes, by key. */
@interface Keys : NSCoder
@property NSMutableDictionary *values;
@end
@implementation Keys
- (BOOL)allowsKeyedCoding { return YES; }
- (BOOL)containsValueForKey:(NSString *)key { return self.values[key] != nil; }
- (void)encodeObject:(id)object forKey:(NSString *)key { self.values[key] = object; }
- (id)decodeObjectForKey:(NSString *)key { return self.values[key]; }
@end
static id by_keys(id object) {
    Keys *coder = [Keys new];
    coder.values = [NSMutableDictionary dictionary];
    [object encodeWithCoder:coder];
    return [[[object classForCoder] alloc] initWithCoder:coder];
}

static id again(id object) {
    NSError *error = nil;
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject:@[ object, @{@"key" : object}, object ] requiringSecureCoding:YES error:&error];
    CHECK(data && !error);
    NSArray *back = [NSKeyedUnarchiver unarchivedObjectOfClasses:[NSSet setWithObjects:[NSArray class], [object classForCoder], nil] fromData:data error:&error];
    CHECK(back.count == 3 && [back[0] isEqual:back[2]] && [back[0] isEqual:back[1][@"key"]]);
    return back[0];
}

int main(void) {
    @autoreleasepool {
        NSArray *names = @[ @"NSString", @"NSData", @"NSDate", @"NSURL", @"NSValue", @"NSNumber", @"NSDecimalNumber", @"NSArray", @"NSSet", @"NSDictionary",
                            @"NSOrderedSet", @"NSNull", @"NSUUID", @"NSLocale", @"NSTimeZone", @"NSCalendar", @"NSDateComponents", @"NSCharacterSet",
                            @"NSRegularExpression", @"NSException", @"NSURLQueryItem", @"NSURLResponse", @"NSSortDescriptor", @"NSError" ];
        for (NSString *name in names) {
            Class class = NSClassFromString(name);
            CHECK([class conformsToProtocol:@protocol(NSSecureCoding)] && [class conformsToProtocol:@protocol(NSCoding)] && [class supportsSecureCoding]);
        }
        CHECK([@"text" conformsToProtocol:@protocol(NSSecureCoding)] && [@[ @1 ] conformsToProtocol:@protocol(NSSecureCoding)]);
        for (NSString *name in @[ @"NSString", @"NSArray", @"NSDictionary", @"NSSet", @"NSData" ])
            CHECK([NSClassFromString(name) conformsToProtocol:@protocol(NSCopying)] && [NSClassFromString(name) conformsToProtocol:@protocol(NSMutableCopying)]);
        CHECK([NSNumber conformsToProtocol:@protocol(NSCopying)] && [@1 conformsToProtocol:@protocol(NSCopying)] && [NSURL conformsToProtocol:@protocol(NSCopying)]);
        CHECK([NSNotification conformsToProtocol:@protocol(NSCoding)] && ![NSNotification conformsToProtocol:@protocol(NSSecureCoding)]);

        NSCalendar *calendar = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierISO8601];
        calendar.timeZone = [NSTimeZone timeZoneWithName:@"Europe/Paris"];
        calendar.firstWeekday = 3;
        NSDateComponents *parts = [NSDateComponents new];
        parts.year = 2024;
        parts.month = 2;
        parts.hour = 0;
        NSArray *same = @[ [NSUUID UUID], [NSNull null], [NSLocale localeWithLocaleIdentifier:@"fr_CA"], [NSTimeZone timeZoneWithName:@"Asia/Tokyo"], calendar, parts,
                           [NSDecimalNumber decimalNumberWithString:@"12345678901234567890.123456789"], [NSValue valueWithRect:NSMakeRect(1, 2.5, 3, 4)],
                           [NSValue valueWithRange:NSMakeRange(7, 9)], [NSValue valueWithPoint:NSMakePoint(-1, 2)], [NSValue valueWithSize:NSMakeSize(5, 6)],
                           [NSURLQueryItem queryItemWithName:@"q" value:nil], [NSRegularExpression regularExpressionWithPattern:@"a+b" options:NSRegularExpressionCaseInsensitive error:NULL],
                           @"text", @42, @YES, @1.5, [NSDate dateWithTimeIntervalSince1970:1e9], [NSURL URLWithString:@"https://example.org/a?b#c"],
                           [NSOrderedSet orderedSetWithObjects:@2, @1, nil] ];
        for (id object in same) CHECK([again(object) isEqual:object]);
        CHECK([again(same[6]) isKindOfClass:[NSDecimalNumber class]] && [again(calendar) firstWeekday] == 3);
        CHECK([again(parts) day] == NSDateComponentUndefined && [again(parts) hour] == 0);
        CHECK(again([NSNull null]) == [NSNull null]);
        for (id object in @[ @"text", @42, @YES, @1.5, same[0], same[6], [@"data" dataUsingEncoding:NSUTF8StringEncoding], [NSDate dateWithTimeIntervalSince1970:1e9],
                             @[ @1, @"two" ], @{@"a" : @1, @"b" : @[ @2 ]}, [NSSet setWithObjects:@1, @2, nil], [NSURL URLWithString:@"file:///tmp/"] ])
            CHECK([by_keys(object) isEqual:object]);

        CHECK([@[ @1 ] classForCoder] == [NSArray class] && [[NSMutableArray array] classForCoder] == [NSMutableArray class]);
        CHECK([[@"a" mutableCopy] classForCoder] == [NSMutableString class] && [@{} classForCoder] == [NSDictionary class]);
        NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:[NSURL URLWithString:@"https://example.org/"] statusCode:404
                                                                 HTTPVersion:@"HTTP/1.1" headerFields:@{@"X-One" : @"1"}];
        NSHTTPURLResponse *response2 = [NSKeyedUnarchiver unarchivedObjectOfClass:[NSHTTPURLResponse class]
                                                                         fromData:[NSKeyedArchiver archivedDataWithRootObject:response requiringSecureCoding:YES error:NULL] error:NULL];
        CHECK(response2.statusCode == 404 && [response2.allHeaderFields[@"X-One"] isEqual:@"1"] && [response2.URL isEqual:response.URL]);
        NSSortDescriptor *order = [[NSSortDescriptor alloc] initWithKey:@"name" ascending:NO selector:@selector(localizedCompare:)];
        order = [NSKeyedUnarchiver unarchivedObjectOfClass:[NSSortDescriptor class]
                                                  fromData:[NSKeyedArchiver archivedDataWithRootObject:order requiringSecureCoding:YES error:NULL] error:NULL];
        CHECK([order.key isEqual:@"name"] && !order.ascending && order.selector == @selector(localizedCompare:));

        /* a C value of a program's own has no form in a keyed archive */
        struct { int a; char b; } own = {1, 2};
        BOOL refused = NO;
        @try { [NSKeyedArchiver archivedDataWithRootObject:[NSValue valueWithBytes:&own objCType:"{own=ic}"] requiringSecureCoding:NO error:NULL]; }
        @catch (NSException *e) { refused = [e.name isEqual:NSInvalidArgumentException]; }
        CHECK(refused);
        printf("value_coding ok\n");
    }
    return 0;
}
