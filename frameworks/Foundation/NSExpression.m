/* NSExpression: values, key paths, functions and collections, and what they
 * come to for an object (sdk/include/Foundation/NSPredicate.h). */
#import "NSPredicateInternal.h"
#include <math.h>

#define INVALID(...) [NSException raise:NSInvalidArgumentException format:__VA_ARGS__]

@implementation BNPredicateIndex {
    NSString *_name;
}
+ (BNPredicateIndex *)indexNamed:(NSString *)name {
    BNPredicateIndex *index = [self new];
    index->_name = [name copy];
    return index;
}
- (NSString *)name { return _name; }
- (BOOL)isEqual:(id)object {
    return [object isKindOfClass:BNPredicateIndex.class] && [((BNPredicateIndex *)object)->_name isEqualToString:_name];
}
- (NSUInteger)hash { return _name.hash; }
@end

NSArray *BNPredicateElements(id collection) {
    if ([collection isKindOfClass:NSArray.class]) return collection;
    if ([collection isKindOfClass:NSSet.class]) return [collection allObjects];
    if ([collection isKindOfClass:NSDictionary.class]) return [collection allValues];
    return nil;
}

/* ---- functions ------------------------------------------------------------------ */

static BOOL is_real(NSNumber *n) { return *n.objCType == 'd' || *n.objCType == 'f'; }
static double real_of(id value) {
    if (![value respondsToSelector:@selector(doubleValue)]) INVALID(@"Can't do arithmetic on %@", value);
    return [value doubleValue];
}
static double real_pow(double a, double b) { return pow(a, b); }

/* Whole numbers stay whole, as in C, and so does their quotient. */
static id arithmetic(char operation, id a, id b) {
    if (!a || !b) return nil;
    if ([a isKindOfClass:NSNumber.class] && [b isKindOfClass:NSNumber.class] && !is_real(a) && !is_real(b) && operation != '^') {
        long long x = [a longLongValue], y = [b longLongValue], r;
        switch (operation) {
        case '+': if (!__builtin_add_overflow(x, y, &r)) return @(r); break;
        case '-': if (!__builtin_sub_overflow(x, y, &r)) return @(r); break;
        case '*': if (!__builtin_mul_overflow(x, y, &r)) return @(r); break;
        case '/': if (y && y != -1) return @(x / y); break;
        case '%': if (y) return @(y == -1 ? 0 : x % y); break;
        }
    }
    double x = real_of(a), y = real_of(b);
    switch (operation) {
    case '+': return @(x + y);
    case '-': return @(x - y);
    case '*': return @(x * y);
    case '/': return @(x / y);
    case '%': return @(fmod(x, y));
    default: return @(real_pow(x, y));
    }
}

static NSArray *sorted(NSArray *numbers) { return [numbers sortedArrayUsingSelector:@selector(compare:)]; }

static id statistic(NSString *name, NSArray *values) {
    if ([name isEqualToString:@"count:"]) return @(values.count);
    if ([name isEqualToString:@"sum:"]) {
        id total = @0;
        for (id value in values) total = arithmetic('+', total, value);
        return total;
    }
    if (!values.count) return nil;
    if ([name isEqualToString:@"min:"]) return sorted(values).firstObject;
    if ([name isEqualToString:@"max:"]) return sorted(values).lastObject;
    double total = 0, squares = 0;
    for (id value in values) total += real_of(value);
    double mean = total / values.count;
    if ([name isEqualToString:@"average:"]) return @(mean);
    if ([name isEqualToString:@"stddev:"]) {
        for (id value in values) squares += (real_of(value) - mean) * (real_of(value) - mean);
        return @(sqrt(squares / values.count));
    }
    NSArray *inOrder = sorted(values);
    if ([name isEqualToString:@"median:"]) {
        NSUInteger middle = inOrder.count / 2;
        if (inOrder.count % 2) return inOrder[middle];
        return @((real_of(inOrder[middle - 1]) + real_of(inOrder[middle])) / 2);
    }
    NSMutableArray *modes = [NSMutableArray array]; /* mode: */
    NSUInteger most = 0;
    for (NSUInteger i = 0, next; i < inOrder.count; i = next) {
        for (next = i + 1; next < inOrder.count && [inOrder[next] isEqual:inOrder[i]]; next++) {}
        if (next - i < most) continue;
        if (next - i > most) [modes removeAllObjects];
        most = next - i;
        [modes addObject:inOrder[i]];
    }
    return modes;
}

static id element_at(id collection, id index) {
    if (!collection) return nil;
    if ([collection isKindOfClass:NSDictionary.class]) return index ? [collection objectForKey:index] : nil;
    NSArray *elements = BNPredicateElements(collection);
    if (!elements) INVALID(@"Can't get an element of %@", collection);
    if ([index isKindOfClass:BNPredicateIndex.class]) {
        NSString *name = [index name];
        if ([name isEqualToString:@"SIZE"]) return @(elements.count);
        return [name isEqualToString:@"FIRST"] ? elements.firstObject : elements.lastObject;
    }
    return elements[[index unsignedIntegerValue]];
}

static id cast(id value, NSString *type) {
    if (!value) return nil;
    if ([type isEqualToString:@"NSDate"]) {
        if ([value isKindOfClass:NSDate.class]) return value;
        return [NSDate dateWithTimeIntervalSinceReferenceDate:real_of(value)];
    }
    if ([type isEqualToString:@"NSNumber"] || [type isEqualToString:@"NSDecimalNumber"]) {
        if ([value isKindOfClass:NSNumber.class]) return value;
        if ([value isKindOfClass:NSDate.class]) return @([value timeIntervalSinceReferenceDate]);
        return @(real_of(value));
    }
    if ([type isEqualToString:@"NSString"]) return [value description];
    if ([type isEqualToString:@"Class"]) return NSClassFromString(value);
    INVALID(@"Don't know how to cast to %@", type);
    return nil;
}

/* The functions there are, by the number of arguments they take (0: any). */
static NSDictionary<NSString *, NSNumber *> *functions(void) {
    static NSDictionary *table;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        table = @{@"sum:" : @0, @"count:" : @0, @"min:" : @0, @"max:" : @0, @"average:" : @0, @"median:" : @0,
                  @"mode:" : @0, @"stddev:" : @0, @"add:to:" : @2, @"from:subtract:" : @2, @"multiply:by:" : @2,
                  @"divide:by:" : @2, @"modulus:by:" : @2, @"raise:toPower:" : @2, @"sqrt:" : @1, @"log:" : @1,
                  @"ln:" : @1, @"exp:" : @1, @"floor:" : @1, @"ceiling:" : @1, @"abs:" : @1, @"trunc:" : @1,
                  @"uppercase:" : @1, @"lowercase:" : @1, @"length:" : @1, @"bitwiseAnd:with:" : @2,
                  @"bitwiseOr:with:" : @2, @"bitwiseXor:with:" : @2, @"leftshift:by:" : @2, @"rightshift:by:" : @2,
                  @"onesComplement:" : @1, @"noindex:" : @1, @"castObject:toType:" : @2, @"objectFrom:withIndex:" : @2};
    });
    return table;
}

static id call(NSString *name, NSArray *boxed) {
    NSUInteger wanted = functions()[name].unsignedIntegerValue;
    if (!wanted) { /* a collection, or the values themselves */
        id only = boxed.count == 1 && boxed[0] != NSNull.null ? boxed[0] : nil;
        return statistic(name, BNPredicateElements(only) ?: boxed.count == 1 && !only ? @[] : boxed);
    }
    id a = boxed[0] == NSNull.null ? nil : boxed[0], b = wanted > 1 && boxed[1] != NSNull.null ? boxed[1] : nil;
    if ([name isEqualToString:@"add:to:"]) return arithmetic('+', a, b);
    if ([name isEqualToString:@"from:subtract:"]) return arithmetic('-', a, b);
    if ([name isEqualToString:@"multiply:by:"]) return arithmetic('*', a, b);
    if ([name isEqualToString:@"divide:by:"]) return arithmetic('/', a, b);
    if ([name isEqualToString:@"modulus:by:"]) return arithmetic('%', a, b);
    if ([name isEqualToString:@"raise:toPower:"]) return arithmetic('^', a, b);
    if ([name isEqualToString:@"objectFrom:withIndex:"]) return element_at(a, b);
    if ([name isEqualToString:@"castObject:toType:"]) return cast(a, b);
    if (!a) return nil;
    if ([name isEqualToString:@"noindex:"]) return a;
    if ([name isEqualToString:@"uppercase:"]) return [a uppercaseString];
    if ([name isEqualToString:@"lowercase:"]) return [a lowercaseString];
    if ([name isEqualToString:@"length:"]) return @([a length]);
    if ([name isEqualToString:@"onesComplement:"]) return @(~[a longLongValue]);
    if (wanted == 2) {
        long long x = [a longLongValue], y = [b longLongValue];
        if ([name isEqualToString:@"bitwiseAnd:with:"]) return @(x & y);
        if ([name isEqualToString:@"bitwiseOr:with:"]) return @(x | y);
        if ([name isEqualToString:@"bitwiseXor:with:"]) return @(x ^ y);
        if (y < 0 || y > 63) return @0;
        return [name isEqualToString:@"leftshift:by:"] ? @((long long)((unsigned long long)x << y)) : @(x >> y);
    }
    if ([name isEqualToString:@"abs:"] && !is_real(a)) return @(llabs([a longLongValue]));
    double x = real_of(a);
    if ([name isEqualToString:@"sqrt:"]) return @(sqrt(x));
    if ([name isEqualToString:@"log:"]) return @(log10(x));
    if ([name isEqualToString:@"ln:"]) return @(log(x));
    if ([name isEqualToString:@"exp:"]) return @(exp(x));
    if ([name isEqualToString:@"floor:"]) return @(floor(x));
    if ([name isEqualToString:@"ceiling:"]) return @(ceil(x));
    if ([name isEqualToString:@"abs:"]) return @(fabs(x));
    return @(trunc(x));
}

/* A method of the target's own, whose arguments are objects. */
static id perform(id target, NSString *name, NSArray *boxed) {
    if (!target) return nil;
    if ([name isEqualToString:@"valueForKeyPath:"]) return [target valueForKeyPath:boxed[0]];
    SEL selector = NSSelectorFromString(name);
    NSMethodSignature *signature = [target methodSignatureForSelector:selector];
    if (!signature) [target doesNotRecognizeSelector:selector];
    if (signature.numberOfArguments != boxed.count + 2) INVALID(@"%@ takes %d arguments", name, (int)signature.numberOfArguments - 2);
    NSInvocation *invocation = [NSInvocation invocationWithMethodSignature:signature];
    invocation.target = target;
    invocation.selector = selector;
    for (NSUInteger i = 0; i < boxed.count; i++) {
        __unsafe_unretained id argument = boxed[i] == NSNull.null ? nil : boxed[i];
        [invocation setArgument:&argument atIndex:(NSInteger)i + 2];
    }
    [invocation invoke];
    const char *type = signature.methodReturnType;
    if (*type == 'v') return nil;
    if (*type == '@' || *type == '#') {
        __unsafe_unretained id result = nil;
        [invocation getReturnValue:&result];
        return result;
    }
    char bytes[64] = {0};
    if (signature.methodReturnLength > sizeof bytes) INVALID(@"Can't use what %@ returns", name);
    [invocation getReturnValue:bytes];
    switch (*type) {
    case 'c': return @(*(char *)bytes);
    case 'C': return @(*(unsigned char *)bytes);
    case 'B': return @(*(bool *)bytes);
    case 's': return @(*(short *)bytes);
    case 'S': return @(*(unsigned short *)bytes);
    case 'i': return @(*(int *)bytes);
    case 'I': return @(*(unsigned *)bytes);
    case 'l': case 'q': return @(*(long long *)bytes);
    case 'L': case 'Q': return @(*(unsigned long long *)bytes);
    case 'f': return @(*(float *)bytes);
    case 'd': return @(*(double *)bytes);
    default: return [NSValue valueWithBytes:bytes objCType:type];
    }
}

typedef id _Nonnull (^BNExpressionBlock)(id _Nullable, NSArray<NSExpression *> *_Nonnull, NSMutableDictionary *_Nullable);

/* ---- the class --------------------------------------------------------------------- */

@implementation NSExpression {
    NSExpressionType _type;
    id _value;                /* constant; keyPath, function or variable name; aggregate's array */
    NSExpression *_operand;   /* a function's target; a subquery's collection */
    NSArray *_arguments;      /* also left and right, true and false */
    NSPredicate *_predicate;
    BNExpressionBlock _block;
    BOOL _disabled;
}

- (instancetype)initWithExpressionType:(NSExpressionType)type {
    if ((self = [super init])) _type = type;
    return self;
}
static NSExpression *make(NSExpressionType type, id value, NSArray *arguments) {
    NSExpression *e = [[NSExpression alloc] initWithExpressionType:type];
    e->_value = value;
    e->_arguments = [arguments copy];
    return e;
}
+ (NSExpression *)expressionWithFormat:(NSString *)format argumentArray:(NSArray *)arguments {
    return [[[BNPredicateParser alloc] initWithFormat:format array:arguments] expression];
}
+ (NSExpression *)expressionWithFormat:(NSString *)format, ... {
    va_list arguments;
    va_start(arguments, format);
    BNPredicateParser *parser = [[BNPredicateParser alloc] initWithFormat:format arguments:arguments];
    va_end(arguments);
    return [parser expression];
}
+ (NSExpression *)expressionWithFormat:(NSString *)format arguments:(va_list)arguments {
    return [[[BNPredicateParser alloc] initWithFormat:format arguments:arguments] expression];
}
+ (NSExpression *)expressionForConstantValue:(id)value { return make(NSConstantValueExpressionType, value, nil); }
+ (NSExpression *)expressionForEvaluatedObject { return make(NSEvaluatedObjectExpressionType, nil, nil); }
+ (NSExpression *)expressionForVariable:(NSString *)name { return make(NSVariableExpressionType, [name copy], nil); }
+ (NSExpression *)expressionForKeyPath:(NSString *)path {
    if (![path isKindOfClass:NSString.class]) INVALID(@"%@ is not a key path", path);
    return make(NSKeyPathExpressionType, [path copy], nil);
}
+ (NSExpression *)expressionForAnyKey { return make(NSAnyKeyExpressionType, nil, nil); }
+ (NSExpression *)expressionForFunction:(NSString *)name arguments:(NSArray *)parameters {
    NSNumber *wanted = functions()[name];
    if (!wanted) INVALID(@"Unable to parse function name '%@' into supported selector (%@)", name, name);
    if (wanted.unsignedIntegerValue ? parameters.count != wanted.unsignedIntegerValue : !parameters.count)
        INVALID(@"%@ got %d arguments", name, (int)parameters.count);
    return make(NSFunctionExpressionType, [name copy], parameters);
}
+ (NSExpression *)expressionForFunction:(NSExpression *)target selectorName:(NSString *)name arguments:(NSArray *)parameters {
    NSExpression *e = make(NSFunctionExpressionType, [name copy], parameters ?: @[]);
    e->_operand = target;
    return e;
}
+ (NSExpression *)expressionForAggregate:(NSArray *)subexpressions {
    return make(NSAggregateExpressionType, [subexpressions copy], nil);
}
+ (NSExpression *)expressionForUnionSet:(NSExpression *)left with:(NSExpression *)right {
    return make(NSUnionSetExpressionType, nil, @[ left, right ]);
}
+ (NSExpression *)expressionForIntersectSet:(NSExpression *)left with:(NSExpression *)right {
    return make(NSIntersectSetExpressionType, nil, @[ left, right ]);
}
+ (NSExpression *)expressionForMinusSet:(NSExpression *)left with:(NSExpression *)right {
    return make(NSMinusSetExpressionType, nil, @[ left, right ]);
}
+ (NSExpression *)expressionForSubquery:(NSExpression *)expression usingIteratorVariable:(NSString *)variable
                              predicate:(NSPredicate *)predicate {
    NSExpression *e = make(NSSubqueryExpressionType, [variable copy], nil);
    e->_operand = expression;
    e->_predicate = predicate;
    return e;
}
+ (NSExpression *)expressionForBlock:(BNExpressionBlock)block arguments:(NSArray *)arguments {
    NSExpression *e = make(NSBlockExpressionType, nil, arguments);
    e->_block = [block copy];
    return e;
}
+ (NSExpression *)expressionForConditional:(NSPredicate *)predicate trueExpression:(NSExpression *)yes
                           falseExpression:(NSExpression *)no {
    NSExpression *e = make(NSConditionalExpressionType, nil, @[ yes, no ]);
    e->_predicate = predicate;
    return e;
}

/* Asking an expression for a part it does not have is an error. */
- (void)_bn_need:(BOOL)has selector:(SEL)selector {
    if (!has) INVALID(@"*** -%@ is not defined for expression type %d", NSStringFromSelector(selector), (int)_type);
}
#define PART(kind, name, has, value) - (kind)name { [self _bn_need:(has) selector:_cmd]; return value; }
#define IS(which) (_type == NS##which##ExpressionType)
#define IS_SET (_type >= NSUnionSetExpressionType && _type <= NSMinusSetExpressionType)
- (NSExpressionType)expressionType { return _type; }
PART(id, constantValue, IS(ConstantValue), _value)
PART(NSString *, keyPath, IS(KeyPath), _value)
PART(NSString *, function, IS(Function), _value)
PART(NSString *, variable, IS(Variable) || IS(Subquery), _value)
PART(NSExpression *, operand, IS(Function), _operand)
PART(NSArray *, arguments, IS(Function) || IS(Block), _arguments)
PART(id, collection, IS(Aggregate) || IS(Subquery), IS(Aggregate) ? _value : _operand)
PART(NSPredicate *, predicate, IS(Subquery) || IS(Conditional), _predicate)
PART(NSExpression *, leftExpression, IS_SET, _arguments[0])
PART(NSExpression *, rightExpression, IS_SET, _arguments[1])
PART(NSExpression *, trueExpression, IS(Conditional), _arguments[0])
PART(NSExpression *, falseExpression, IS(Conditional), _arguments[1])
- (BNExpressionBlock)expressionBlock { [self _bn_need:IS(Block) selector:_cmd]; return _block; }

- (id)expressionValueWithObject:(id)object context:(NSMutableDictionary *)context {
    if (_disabled) INVALID(@"This expression has evaluation disabled; it was decoded, and needs -allowEvaluation");
    switch (_type) {
    case NSConstantValueExpressionType: return _value;
    case NSEvaluatedObjectExpressionType: return object;
    case NSVariableExpressionType: {
        id value = context[_value];
        if (!value) INVALID(@"Can't get value for '%@' in bindings %@.", _value, context);
        return value == NSNull.null ? nil : value;
    }
    case NSKeyPathExpressionType: return [object valueForKeyPath:_value];
    case NSAnyKeyExpressionType: INVALID(@"ANYKEY can only be evaluated by a search service"); return nil;
    case NSAggregateExpressionType: {
        NSMutableArray *values = [NSMutableArray array];
        for (NSExpression *e in _value) [values addObject:[e expressionValueWithObject:object context:context] ?: NSNull.null];
        return values;
    }
    case NSUnionSetExpressionType: case NSIntersectSetExpressionType: case NSMinusSetExpressionType: {
        NSArray *sides[2];
        for (int i = 0; i < 2; i++) {
            id value = [_arguments[i] expressionValueWithObject:object context:context];
            sides[i] = BNPredicateElements(value);
            if (!sides[i]) INVALID(@"Can't do set arithmetic on %@", value);
        }
        NSMutableSet *set = [NSMutableSet setWithArray:sides[0]];
        NSSet *other = [NSSet setWithArray:sides[1]];
        if (IS(UnionSet)) [set unionSet:other];
        else if (IS(IntersectSet)) [set intersectSet:other];
        else [set minusSet:other];
        return set;
    }
    case NSSubqueryExpressionType: {
        id collection = [_operand expressionValueWithObject:object context:context];
        NSArray *elements = BNPredicateElements(collection);
        if (collection && !elements) INVALID(@"Can't do a subquery on %@", collection);
        NSMutableDictionary *bindings = context ? [context mutableCopy] : [NSMutableDictionary dictionary];
        NSMutableArray *found = [NSMutableArray array];
        for (id element in elements) {
            bindings[_value] = element;
            if ([_predicate evaluateWithObject:object substitutionVariables:bindings]) [found addObject:element];
        }
        return found;
    }
    case NSConditionalExpressionType:
        return [_arguments[[_predicate evaluateWithObject:object substitutionVariables:context] ? 0 : 1]
            expressionValueWithObject:object context:context];
    case NSBlockExpressionType: return _block(object, _arguments, context);
    case NSFunctionExpressionType: {
        NSMutableArray *values = [NSMutableArray array];
        for (NSExpression *e in _arguments) [values addObject:[e expressionValueWithObject:object context:context] ?: NSNull.null];
        if (_operand) return perform([_operand expressionValueWithObject:object context:context], _value, values);
        return call(_value, values);
    }
    }
    INVALID(@"Can't evaluate expression type %d", (int)_type);
    return nil;
}

- (void)allowEvaluation {
    _disabled = NO;
    [_operand allowEvaluation];
    [_predicate allowEvaluation];
    for (NSExpression *e in _arguments) [e allowEvaluation];
    if (IS(Aggregate)) for (NSExpression *e in _value) [e allowEvaluation];
}

static NSArray *substituted(NSArray *expressions, NSDictionary *variables) {
    if (!expressions) return nil;
    NSMutableArray *out = [NSMutableArray array];
    for (NSExpression *e in expressions) [out addObject:[e _bn_expressionWithVariables:variables]];
    return out;
}
- (NSExpression *)_bn_expressionWithVariables:(NSDictionary *)variables {
    if (IS(Variable)) {
        id value = variables[_value];
        if (!value) return self;
        return [value isKindOfClass:NSExpression.class] ? value
                                                        : [NSExpression expressionForConstantValue:value == NSNull.null ? nil : value];
    }
    NSExpression *e = make(_type, IS(Aggregate) ? substituted(_value, variables) : _value, substituted(_arguments, variables));
    e->_operand = [_operand _bn_expressionWithVariables:variables];
    e->_block = _block;
    e->_disabled = _disabled;
    if (IS(Subquery)) { /* its own variable is not one of these */
        NSMutableDictionary *others = [variables mutableCopy];
        [others removeObjectForKey:_value];
        variables = others;
    }
    e->_predicate = [_predicate predicateWithSubstitutionVariables:variables];
    return e;
}

/* ---- in words ---------------------------------------------------------------------- */

static NSString *quoted(NSString *s) {
    NSMutableString *out = [NSMutableString stringWithString:@"\""];
    for (NSUInteger i = 0; i < s.length; i++) {
        unichar c = [s characterAtIndex:i];
        if (c == '"' || c == '\\') [out appendFormat:@"\\%c", c];
        else if (c == '\n') [out appendString:@"\\n"];
        else if (c == '\t') [out appendString:@"\\t"];
        else if (c == '\r') [out appendString:@"\\r"];
        else [out appendString:[NSString stringWithCharacters:&c length:1]];
    }
    [out appendString:@"\""];
    return out;
}
static NSString *joined(NSArray *parts, NSString *(^each)(id)) {
    NSMutableArray *out = [NSMutableArray array];
    for (id part in parts) [out addObject:each(part)];
    return [out componentsJoinedByString:@", "];
}
static NSString *constant(id value) {
    if (!value) return @"nil";
    if ([value isKindOfClass:NSString.class]) return quoted(value);
    if ([value isKindOfClass:NSDate.class])
        return [NSString stringWithFormat:@"CAST(%f, \"NSDate\")", [value timeIntervalSinceReferenceDate]];
    if ([value isKindOfClass:BNPredicateIndex.class]) return [value name];
    if ([value isKindOfClass:NSArray.class] || [value isKindOfClass:NSSet.class])
        return [NSString stringWithFormat:@"{%@}", joined(BNPredicateElements(value), ^(id v) { return constant(v); })];
    return [value description];
}
static NSString *path_in_words(NSString *path) {
    NSMutableArray *parts = [[path componentsSeparatedByString:@"."] mutableCopy];
    for (NSUInteger i = 0; i < parts.count; i++)
        if (BNPredicateIsReserved(parts[i])) parts[i] = [@"#" stringByAppendingString:parts[i]];
    return [parts componentsJoinedByString:@"."];
}
static BOOL is_sum(NSExpression *e) {
    return e->_type == NSFunctionExpressionType && !e->_operand &&
           [@[ @"add:to:", @"from:subtract:", @"multiply:by:", @"divide:by:", @"raise:toPower:" ] containsObject:e->_value];
}
- (NSString *)description {
    NSString *(^words)(id) = ^(id e) { return [e description]; };
    NSString *(^side)(NSExpression *) = ^(NSExpression *e) {
        return is_sum(e) || (e->_type >= NSUnionSetExpressionType && e->_type <= NSMinusSetExpressionType) ? [NSString stringWithFormat:@"(%@)", e] : e.description;
    };
    switch (_type) {
    case NSConstantValueExpressionType: return constant(_value);
    case NSEvaluatedObjectExpressionType: return @"SELF";
    case NSVariableExpressionType: return [@"$" stringByAppendingString:_value];
    case NSKeyPathExpressionType: return path_in_words(_value);
    case NSAnyKeyExpressionType: return @"ANYKEY";
    case NSAggregateExpressionType: return [NSString stringWithFormat:@"{%@}", joined(_value, words)];
    case NSUnionSetExpressionType: return [NSString stringWithFormat:@"%@ UNION %@", side(_arguments[0]), side(_arguments[1])];
    case NSIntersectSetExpressionType: return [NSString stringWithFormat:@"%@ INTERSECT %@", side(_arguments[0]), side(_arguments[1])];
    case NSMinusSetExpressionType: return [NSString stringWithFormat:@"%@ MINUS %@", side(_arguments[0]), side(_arguments[1])];
    case NSSubqueryExpressionType:
        return [NSString stringWithFormat:@"SUBQUERY(%@, $%@, %@)", _operand, _value, _predicate.predicateFormat];
    case NSConditionalExpressionType:
        return [NSString stringWithFormat:@"TERNARY(%@, %@, %@)", _predicate.predicateFormat, _arguments[0], _arguments[1]];
    case NSBlockExpressionType: return [NSString stringWithFormat:@"BLOCK(%p, %@)", (void *)_block, joined(_arguments, words)];
    case NSFunctionExpressionType: break;
    }
    if (_operand) {
        if ([_value isEqualToString:@"valueForKeyPath:"] && ((NSExpression *)_arguments[0])->_type == NSConstantValueExpressionType)
            return [NSString stringWithFormat:@"%@.%@", _operand, path_in_words([_arguments[0] constantValue])];
        NSString *more = _arguments.count ? [@", " stringByAppendingString:joined(_arguments, words)] : @"";
        return [NSString stringWithFormat:@"FUNCTION(%@, %@%@)", _operand, quoted(_value), more];
    }
    if (is_sum(self)) {
        NSString *sign = @{@"add:to:" : @"+", @"from:subtract:" : @"-", @"multiply:by:" : @"*", @"divide:by:" : @"/",
                           @"raise:toPower:" : @"**"}[_value];
        return [NSString stringWithFormat:@"%@ %@ %@", side(_arguments[0]), sign, side(_arguments[1])];
    }
    if ([_value isEqualToString:@"objectFrom:withIndex:"]) return [NSString stringWithFormat:@"%@[%@]", side(_arguments[0]), _arguments[1]];
    if ([_value isEqualToString:@"castObject:toType:"]) return [NSString stringWithFormat:@"CAST(%@)", joined(_arguments, words)];
    NSString *name = _arguments.count == 1 ? [_value substringToIndex:[_value length] - 1] : _value;
    return [NSString stringWithFormat:@"%@(%@)", name, joined(_arguments, words)];
}

static BOOL same(id a, id b) { return a == b || [a isEqual:b]; }
- (BOOL)isEqual:(id)object {
    if (object == self) return YES;
    if (![object isKindOfClass:NSExpression.class]) return NO;
    NSExpression *e = object;
    return e->_type == _type && same(e->_value, _value) && same(e->_operand, _operand) && same(e->_arguments, _arguments) &&
           same(e->_predicate, _predicate) && same(e->_block, _block);
}
- (NSUInteger)hash { return _type * 31 + [_value hash] + _operand.hash + _arguments.count; }
- (id)copyWithZone:(NSZone *)zone { return self; } /* immutable, but for -allowEvaluation */

+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    if (IS(Block)) INVALID(@"NSBlockExpressionType can't be encoded");
    [coder encodeInteger:(NSInteger)_type forKey:@"NSExpressionType"];
    if ([_value isKindOfClass:BNPredicateIndex.class]) [coder encodeObject:[_value name] forKey:@"BNIndex"];
    else [coder encodeObject:_value forKey:@"NSValue"];
    [coder encodeObject:_operand forKey:@"NSOperand"];
    [coder encodeObject:_arguments forKey:@"NSArguments"];
    [coder encodeObject:_predicate forKey:@"NSPredicate"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if (!(self = [super init])) return nil;
    NSSet *values = [NSSet setWithArray:@[ NSString.class, NSNumber.class, NSDate.class, NSData.class, NSNull.class,
                                           NSArray.class, NSSet.class, NSDictionary.class, NSURL.class, NSExpression.class ]];
    NSSet *list = [NSSet setWithArray:@[ NSArray.class, NSExpression.class ]];
    _type = (NSExpressionType)[coder decodeIntegerForKey:@"NSExpressionType"];
    _value = [coder decodeObjectOfClasses:values forKey:@"NSValue"];
    _operand = [coder decodeObjectOfClasses:list forKey:@"NSOperand"];
    _arguments = [coder decodeObjectOfClasses:list forKey:@"NSArguments"];
    _predicate = [coder decodeObjectOfClasses:[NSSet setWithObject:NSPredicate.class] forKey:@"NSPredicate"];
    NSString *index = [coder decodeObjectOfClasses:[NSSet setWithObject:NSString.class] forKey:@"BNIndex"];
    if (index) _value = [BNPredicateIndex indexNamed:index];
    BOOL whole = YES;
    NSUInteger parts = _arguments.count;
    switch (_type) {
    case NSConstantValueExpressionType: case NSEvaluatedObjectExpressionType: case NSAnyKeyExpressionType: break;
    case NSVariableExpressionType: case NSKeyPathExpressionType: whole = [_value isKindOfClass:NSString.class]; break;
    case NSAggregateExpressionType: whole = [_value isKindOfClass:NSArray.class]; break;
    case NSFunctionExpressionType: {
        NSNumber *wanted = [_value isKindOfClass:NSString.class] ? functions()[_value] : nil;
        whole = _operand ? [_value isKindOfClass:NSString.class] : wanted && (wanted.intValue ? parts == wanted.unsignedIntegerValue : parts);
        break;
    }
    case NSSubqueryExpressionType: whole = [_value isKindOfClass:NSString.class] && _operand && _predicate; break;
    case NSConditionalExpressionType: whole = parts == 2 && _predicate; break;
    case NSUnionSetExpressionType: case NSIntersectSetExpressionType: case NSMinusSetExpressionType: whole = parts == 2; break;
    default: whole = NO;
    }
    if (!whole) return nil;
    _disabled = coder.requiresSecureCoding; /* until the program has looked at it */
    return self;
}
@end
