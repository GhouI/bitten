/* Shared by NSExpression.m, NSPredicate.m and NSPredicateFormat.m. */
#import "FoundationInternal.h"

/* FIRST, LAST and SIZE between the brackets of an index expression. */
@interface BNPredicateIndex : NSObject
+ (BNPredicateIndex *)indexNamed:(NSString *)name;
- (NSString *)name;
@end

/* A collection's objects (a dictionary's values), or nil for anything else. */
NSArray *BNPredicateElements(id collection);
/* Whether a word means something in a format string, so that a key of that name is written #name. */
BOOL BNPredicateIsReserved(NSString *word);

@interface NSExpression ()
- (NSExpression *)_bn_expressionWithVariables:(NSDictionary *)variables;
@end

/* What the arguments of a format string come from. */
@interface BNPredicateParser : NSObject
- (instancetype)initWithFormat:(NSString *)format array:(NSArray *)array;
- (instancetype)initWithFormat:(NSString *)format arguments:(va_list)arguments;
- (NSPredicate *)predicate;
- (NSExpression *)expression;
@end
