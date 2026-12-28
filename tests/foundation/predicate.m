// NSPredicate and NSExpression: the format language, evaluation, printing,
// coding, and filtering; and collection operators in key paths.
#import <Foundation/Foundation.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)
#define RAISES(c) do { BOOL raised = NO; @try { (void)(c); } @catch (NSException *e) { \
    raised = [e.name isEqualToString:NSInvalidArgumentException]; } \
    if (!raised) { printf("FAIL %s:%d: no exception from %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

static id person;
static BOOL holds(NSString *format) { return [[NSPredicate predicateWithFormat:format] evaluateWithObject:person]; }
static id value(NSString *format) {
    return [[NSExpression expressionWithFormat:format argumentArray:@[]] expressionValueWithObject:person context:nil];
}
static NSString *printed(NSString *format) { return [NSPredicate predicateWithFormat:format].predicateFormat; }

static void comparisons(void) {
    CHECK(holds(@"name == 'Zoë'") && !holds(@"name == 'zoë'") && holds(@"name ==[c] 'zoë'") && holds(@"name =[cd] 'ZOE'"));
    CHECK(!holds(@"name ==[c] 'zoe'") && holds(@"name != nil") && holds(@"missing = NULL") && !holds(@"missing > 3"));
    CHECK(holds(@"age >= 30 and age < 31.5") && holds(@"age => 30 && !(age <> 30)") && holds(@"age between {30, 40}"));
    CHECK(holds(@"name beginswith[cd] 'zo'") && holds(@"name ENDSWITH 'ë'") && holds(@"name contains 'o'"));
    CHECK(holds(@"name like 'Z*'") && holds(@"name like '?o?'") && !holds(@"name like 'o*'") && holds(@"'a*b' like 'a\\\\*b'"));
    CHECK(holds(@"name matches 'Z.+'") && !holds(@"name matches 'o'") && holds(@"name matches[c] 'z..'"));
    CHECK(holds(@"'b' in {'a', 'b'}") && holds(@"'o' IN name") && holds(@"30 IN {10, 30}") && holds(@"tags contains[c] 'RED'"));
    CHECK(holds(@"any tags beginswith 'r'") && holds(@"all tags.length > 2") && holds(@"none tags = 'blue'"));
    CHECK(!holds(@"all tags = 'red'") && holds(@"TRUEPREDICATE") && !holds(@"NOT TRUEPREDICATE") && holds(@"SELF.age = 30"));
    CHECK(holds(@"home.city = 'Rome' AND (age = 1 OR (age + 2) * 2 = 64)") && holds(@"((age)) > (1)"));
    CHECK(holds(@"#in = 'a key'") && holds(@"active = YES") && holds(@"active == true"));
    RAISES(holds(@"age beginswith 'x'"));
    RAISES(holds(@"any name = 'x'"));
    RAISES(holds(@"name =="));
    RAISES(holds(@"name = 'open"));
    RAISES(holds(@"name = 'a' 'b'"));
}

static void arguments(void) {
    NSPredicate *p = [NSPredicate predicateWithFormat:@"%K beginswith[cd] %@ and age > %d and age < %f and '%@' = %@", @"name", @"ZO",
                                                      29, 30.5, @"%@"];
    CHECK([p evaluateWithObject:person]);
    CHECK([p.predicateFormat isEqualToString:@"name BEGINSWITH[cd] \"ZO\" AND age > 29 AND age < 30.5 AND \"%@\" == \"%@\""]);
    CHECK([[NSPredicate predicateWithFormat:@"age IN %@ AND home.%K = %@" argumentArray:@[ @[ @30 ], @"city", @"Rome" ]]
        evaluateWithObject:person]);
    RAISES([NSPredicate predicateWithFormat:@"a = %@" argumentArray:@[]]);
    NSPredicate *template = [NSPredicate predicateWithFormat:@"age > $least"];
    CHECK([template evaluateWithObject:person substitutionVariables:@{@"least" : @20}]);
    CHECK(![[template predicateWithSubstitutionVariables:@{@"least" : @50}] evaluateWithObject:person]);
    RAISES([template evaluateWithObject:person]);
    CHECK([[NSPredicate predicateWithBlock:^BOOL(id object, NSDictionary *bindings) { return object == person; }] evaluateWithObject:person]);
}

static void expressions(void) {
    CHECK([value(@"1 + 2 * 3") isEqual:@7] && [value(@"(1 + 2) * 3") isEqual:@9] && [value(@"2 ** 3 ** 2") isEqual:@512]);
    CHECK([value(@"7 / 2") isEqual:@3] && [value(@"7.0 / 2") isEqual:@3.5] && [value(@"-3 - -5") isEqual:@2] && [value(@"7 % 4") isEqual:@3]);
    CHECK([value(@"0x1F") isEqual:@31] && [value(@"1.5e2") isEqual:@150] && [value(@"-age") isEqual:@-30]);
    CHECK([value(@"sum({1, 2, 3})") isEqual:@6] && [value(@"average(scores)") isEqual:@4] && [value(@"max(scores)") isEqual:@9]);
    CHECK([value(@"median({5, 1, 3, 2})") isEqual:@2.5] && [value(@"count(tags)") isEqual:@2] && [value(@"sqrt(16)") isEqual:@4]);
    CHECK(fabs([value(@"stddev({2, 4, 4, 4, 5, 5, 7, 9})") doubleValue] - 2) < 1e-9 && [value(@"abs(-4)") isEqual:@4]);
    CHECK([value(@"mode({3, 1, 3})") isEqual:@[ @3 ]] && [value(@"modulus:by:(9, 4)") isEqual:@1] && [value(@"uppercase('ab')") isEqual:@"AB"]);
    CHECK([value(@"scores[0]") isEqual:@1] && [value(@"scores[LAST]") isEqual:@9] && [value(@"scores[SIZE]") isEqual:@3]);
    CHECK([value(@"home['city']") isEqual:@"Rome"] && [value(@"TERNARY(age > 18, 'adult', 'child')") isEqual:@"adult"]);
    CHECK([value(@"SUBQUERY(scores, $s, $s > 1 AND $s < age).@count") isEqual:@2]);
    CHECK([value(@"{1, 2} UNION {2, 3}") isEqual:([NSSet setWithArray:@[ @1, @2, @3 ]])] && [value(@"{1, 2} MINUS {2}") isEqual:[NSSet setWithObject:@1]]);
    CHECK([value(@"CAST('4.5', 'NSNumber')") isEqual:@4.5] && [value(@"FUNCTION(name, 'length')") isEqual:@3]);
    CHECK([value(@"CAST(60, 'NSDate')") isEqual:[NSDate dateWithTimeIntervalSinceReferenceDate:60]]);
    RAISES(value(@"nosuch(1)"));
    NSExpression *path = [NSExpression expressionForKeyPath:@"a.b"];
    CHECK(path.expressionType == NSKeyPathExpressionType && [path.keyPath isEqualToString:@"a.b"]);
    RAISES(path.constantValue);
}

static void printing(void) {
    NSArray *same = @[
        @"a == 1 AND b != \"x\\\"y\"", @"a == 1 OR (b == 2 AND c == 3)", @"NOT (a == 1 OR b == 2)", @"ANY tags LIKE[c] \"r*\"",
        @"a IN {1, 2}", @"(a + 1) * 2 > c.d", @"#in == nil", @"x[FIRST] == $y.z", @"TRUEPREDICATE",
        @"SUBQUERY(a, $v, $v > 2).@count > 1", @"a BETWEEN {1, 5}", @"2 IN {1, 2} MINUS ({2} MINUS {2})", @"sum(a) == 3",
    ];
    for (NSString *s in same) {
        if (![printed(s) isEqualToString:s]) printf("%s\n", printed(s).UTF8String);
        CHECK([printed(s) isEqualToString:s] && [[NSPredicate predicateWithFormat:s] isEqual:[NSPredicate predicateWithFormat:s]]);
    }
    CHECK([printed(@"none a = 1") isEqualToString:@"NOT ANY a == 1"] && [printed(@"a = yes") isEqualToString:@"a == 1"]);
    NSCompoundPredicate *both = (id)[NSPredicate predicateWithFormat:@"a = 1 and b = 2 and c = 3"];
    CHECK(both.compoundPredicateType == NSAndPredicateType && both.subpredicates.count == 3);
    NSComparisonPredicate *first = both.subpredicates[0];
    CHECK(first.predicateOperatorType == NSEqualToPredicateOperatorType && [first.rightExpression.constantValue isEqual:@1]);
}

static void coding(void) {
    NSPredicate *p = [NSPredicate predicateWithFormat:@"name =[c] 'zoë' and scores[FIRST] < 2 and any tags = $tag"];
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject:p requiringSecureCoding:YES error:NULL];
    NSPredicate *read = [NSKeyedUnarchiver unarchivedObjectOfClass:NSPredicate.class fromData:data error:NULL];
    CHECK([read isEqual:p] && [read.predicateFormat isEqualToString:p.predicateFormat]);
    RAISES([read evaluateWithObject:person substitutionVariables:@{@"tag" : @"red"}]);
    [read allowEvaluation];
    CHECK([read evaluateWithObject:person substitutionVariables:@{@"tag" : @"red"}]);
}

static void collections(void) {
    NSArray *people = @[ person, @{@"name" : @"Al", @"age" : @12, @"tags" : @[ @"red" ]}, @{@"name" : @"Bo", @"age" : @50, @"tags" : @[]} ];
    NSPredicate *adult = [NSPredicate predicateWithFormat:@"age > 18"];
    CHECK([[[people filteredArrayUsingPredicate:adult] valueForKey:@"name"] isEqual:(@[ @"Zoë", @"Bo" ])]);
    NSMutableArray *some = [people mutableCopy];
    [some filterUsingPredicate:[NSPredicate predicateWithFormat:@"name beginswith[cd] %@", @"b"]];
    CHECK(some.count == 1);
    NSMutableSet *numbers = [NSMutableSet setWithArray:@[ @1, @2, @3 ]];
    CHECK([numbers filteredSetUsingPredicate:[NSPredicate predicateWithFormat:@"SELF > 1"]].count == 2);
    [numbers filterUsingPredicate:[NSPredicate predicateWithFormat:@"SELF = 2"]];
    CHECK([numbers isEqual:[NSSet setWithObject:@2]]);

    CHECK([[people valueForKeyPath:@"@sum.age"] isEqual:@92] && [[people valueForKeyPath:@"@max.age"] isEqual:@50]);
    CHECK([[people valueForKeyPath:@"@min.age"] isEqual:@12] && [[people valueForKeyPath:@"@count"] isEqual:@3]);
    CHECK([[(@[ @1, @2 ]) valueForKeyPath:@"@avg.self"] isEqual:@1.5] && [[people valueForKey:@"@count"] isEqual:@3]);
    CHECK([[people valueForKeyPath:@"@distinctUnionOfArrays.tags"] count] == 2);
    CHECK([[(@[ people, people ]) valueForKeyPath:@"@distinctUnionOfArrays.name"] count] == 3);
    CHECK([[people valueForKeyPath:@"@unionOfObjects.age"] isEqual:(@[ @30, @12, @50 ])]);
    CHECK([[(@[ @"a", @"bcd" ]) valueForKeyPath:@"length"] isEqual:(@[ @1, @3 ])]);
    CHECK([[person valueForKeyPath:@"scores.@max.self"] isEqual:@9]);
    CHECK([[@{@"all" : @{@"people" : people}} valueForKeyPath:@"all.people.@sum.age"] isEqual:@92]);
    CHECK([[(@[ [NSSet setWithObject:@1], [NSSet setWithArray:@[ @1, @2 ]] ]) valueForKeyPath:@"@distinctUnionOfSets.self"]
        isEqual:([NSSet setWithArray:@[ @1, @2 ]])]);
    CHECK([[people valueForKey:@"home"] lastObject] == NSNull.null);
}

int main(void) {
    @autoreleasepool {
        person = @{@"name" : @"Zoë", @"age" : @30, @"tags" : @[ @"red", @"green" ], @"scores" : @[ @1, @2, @9 ],
                   @"home" : @{@"city" : @"Rome"}, @"in" : @"a key", @"active" : @YES};
        comparisons();
        arguments();
        expressions();
        printing();
        coding();
        collections();
    }
    puts("predicate ok");
    return 0;
}
