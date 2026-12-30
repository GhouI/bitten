/* NSPredicate, NSComparisonPredicate and NSCompoundPredicate, and filtering
 * collections with them. The format language is in NSPredicateFormat.m. */
#import "NSPredicateInternal.h"
#include <objc/message.h>

@interface NSString (BittenNormalization)
- (NSString *)decomposedStringWithCanonicalMapping;
@end

#define INVALID(...) [NSException raise:NSInvalidArgumentException format:__VA_ARGS__]

/* What the class methods other than +predicateWithFormat: make. */
@interface BNValuePredicate : NSPredicate {
  @public
    BOOL _value;
}
@end
@interface BNBlockPredicate : NSPredicate {
  @public
    BOOL (^_block)(id, NSDictionary *);
}
@end

@implementation NSPredicate {
  @package
    BOOL _disabled;
}
+ (NSPredicate *)predicateWithFormat:(NSString *)format argumentArray:(NSArray *)arguments {
    return [[[BNPredicateParser alloc] initWithFormat:format array:arguments] predicate];
}
+ (NSPredicate *)predicateWithFormat:(NSString *)format, ... {
    va_list arguments;
    va_start(arguments, format);
    BNPredicateParser *parser = [[BNPredicateParser alloc] initWithFormat:format arguments:arguments];
    va_end(arguments);
    return [parser predicate];
}
+ (NSPredicate *)predicateWithFormat:(NSString *)format arguments:(va_list)arguments {
    return [[[BNPredicateParser alloc] initWithFormat:format arguments:arguments] predicate];
}
+ (NSPredicate *)predicateWithValue:(BOOL)value {
    BNValuePredicate *p = [BNValuePredicate new];
    p->_value = value;
    return p;
}
+ (NSPredicate *)predicateWithBlock:(BOOL (^)(id _Nullable, NSDictionary<NSString *, id> *_Nullable))block {
    BNBlockPredicate *p = [BNBlockPredicate new];
    p->_block = [block copy];
    return p;
}
- (NSString *)predicateFormat {
    INVALID(@"*** -predicateFormat only defined for abstract class.  Define -[%@ predicateFormat]!", self.class);
    return nil;
}
- (NSString *)description { return self.predicateFormat; }
- (instancetype)predicateWithSubstitutionVariables:(NSDictionary *)variables { return self; }
- (BOOL)evaluateWithObject:(id)object { return [self evaluateWithObject:object substitutionVariables:nil]; }
- (BOOL)evaluateWithObject:(id)object substitutionVariables:(NSDictionary *)bindings {
    INVALID(@"*** -evaluateWithObject: only defined for abstract class.  Define -[%@ evaluateWithObject:]!", self.class);
    return NO;
}
- (void)_bn_checkAllowed {
    if (_disabled) INVALID(@"This predicate has evaluation disabled; it was decoded, and needs -allowEvaluation");
}
- (void)allowEvaluation { _disabled = NO; }
- (id)copyWithZone:(NSZone *)zone { return self; } /* immutable, but for -allowEvaluation */
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super init])) _disabled = coder.requiresSecureCoding;
    return self;
}
@end

@implementation BNValuePredicate
- (NSString *)predicateFormat { return _value ? @"TRUEPREDICATE" : @"FALSEPREDICATE"; }
- (BOOL)evaluateWithObject:(id)object substitutionVariables:(NSDictionary *)bindings {
    [self _bn_checkAllowed];
    return _value;
}
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder { [coder encodeBool:_value forKey:@"BNValue"]; }
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super initWithCoder:coder])) _value = [coder decodeBoolForKey:@"BNValue"];
    return self;
}
- (BOOL)isEqual:(id)object {
    return [object isKindOfClass:BNValuePredicate.class] && ((BNValuePredicate *)object)->_value == _value;
}
- (NSUInteger)hash { return _value; }
@end

@implementation BNBlockPredicate
- (NSString *)predicateFormat { return [NSString stringWithFormat:@"BLOCKPREDICATE(%p)", (void *)_block]; }
- (BOOL)evaluateWithObject:(id)object substitutionVariables:(NSDictionary *)bindings { return _block(object, bindings); }
- (void)encodeWithCoder:(NSCoder *)coder { INVALID(@"NSBlockPredicate cannot be encoded or decoded because it contains a block"); }
@end

/* ---- comparisons ---------------------------------------------------------------- */

@implementation NSComparisonPredicate {
    NSExpression *_left, *_right;
    NSComparisonPredicateModifier _modifier;
    NSPredicateOperatorType _type;
    NSComparisonPredicateOptions _options;
    SEL _selector;
    NSRegularExpression *_pattern; /* for the last right hand side of MATCHES or LIKE */
    NSString *_patternSource;
}
+ (NSComparisonPredicate *)predicateWithLeftExpression:(NSExpression *)lhs rightExpression:(NSExpression *)rhs
                                              modifier:(NSComparisonPredicateModifier)modifier
                                                  type:(NSPredicateOperatorType)type
                                               options:(NSComparisonPredicateOptions)options {
    return [[self alloc] initWithLeftExpression:lhs rightExpression:rhs modifier:modifier type:type options:options];
}
+ (NSComparisonPredicate *)predicateWithLeftExpression:(NSExpression *)lhs rightExpression:(NSExpression *)rhs
                                        customSelector:(SEL)selector {
    return [[self alloc] initWithLeftExpression:lhs rightExpression:rhs customSelector:selector];
}
- (instancetype)initWithLeftExpression:(NSExpression *)lhs rightExpression:(NSExpression *)rhs
                              modifier:(NSComparisonPredicateModifier)modifier
                                  type:(NSPredicateOperatorType)type
                               options:(NSComparisonPredicateOptions)options {
    if ((self = [super init])) {
        _left = lhs;
        _right = rhs;
        _modifier = modifier;
        _type = type;
        _options = options;
    }
    return self;
}
- (instancetype)initWithLeftExpression:(NSExpression *)lhs rightExpression:(NSExpression *)rhs customSelector:(SEL)selector {
    self = [self initWithLeftExpression:lhs rightExpression:rhs modifier:NSDirectPredicateModifier
                                   type:NSCustomSelectorPredicateOperatorType options:0];
    if (self) _selector = selector;
    return self;
}
- (NSPredicateOperatorType)predicateOperatorType { return _type; }
- (NSComparisonPredicateModifier)comparisonPredicateModifier { return _modifier; }
- (NSExpression *)leftExpression { return _left; }
- (NSExpression *)rightExpression { return _right; }
- (SEL)customSelector { return _selector; }
- (NSComparisonPredicateOptions)options { return _options; }

/* A string as the options see it: in lower case, without its combining marks. */
static NSString *folded(NSString *s, NSComparisonPredicateOptions options) {
    if (options & NSNormalizedPredicateOption) return s;
    if (options & NSDiacriticInsensitivePredicateOption) {
        NSString *apart = s.decomposedStringWithCanonicalMapping;
        NSMutableString *bare = [NSMutableString string];
        for (NSUInteger i = 0; i < apart.length; i++) {
            unichar c = [apart characterAtIndex:i];
            if (c < 0x300 || c > 0x36f) [bare appendString:[NSString stringWithCharacters:&c length:1]];
        }
        s = bare;
    }
    return options & NSCaseInsensitivePredicateOption ? s.lowercaseString : s;
}
static BOOL is_string(id value) { return [value isKindOfClass:NSString.class]; }

- (BOOL)_bn_same:(id)a as:(id)b {
    if (a == b) return YES;
    if (!a || !b) return NO;
    if (is_string(a) && is_string(b)) return [folded(a, _options) isEqualToString:folded(b, _options)];
    return [a isEqual:b];
}

/* LIKE's ? and * as a regular expression. */
static NSString *like_pattern(NSString *like) {
    NSMutableString *out = [NSMutableString string];
    for (NSUInteger i = 0; i < like.length; i++) {
        unichar c = [like characterAtIndex:i];
        if (c == '*') [out appendString:@".*"];
        else if (c == '?') [out appendString:@"."];
        else {
            if (c == '\\' && i + 1 < like.length) c = [like characterAtIndex:++i];
            [out appendString:[NSRegularExpression escapedPatternForString:[NSString stringWithCharacters:&c length:1]]];
        }
    }
    return out;
}
- (BOOL)_bn_matches:(id)a pattern:(id)b {
    if (!a || !b) return NO;
    if (!is_string(a) || !is_string(b)) INVALID(@"Can't do regex matching on object %@.", is_string(a) ? b : a);
    NSRegularExpression *pattern;
    @synchronized(self) {
        if (![_patternSource isEqualToString:b]) {
            NSError *error = nil;
            NSString *source = _options & NSDiacriticInsensitivePredicateOption ? folded(b, NSDiacriticInsensitivePredicateOption) : b;
            if (_type == NSLikePredicateOperatorType) source = like_pattern(source);
            _pattern = [NSRegularExpression
                regularExpressionWithPattern:[NSString stringWithFormat:@"^(?:%@)$", source]
                                     options:(_options & NSCaseInsensitivePredicateOption ? NSRegularExpressionCaseInsensitive : 0) |
                                             (_type == NSLikePredicateOperatorType ? NSRegularExpressionDotMatchesLineSeparators : 0)
                                       error:&error];
            if (!_pattern) INVALID(@"Can't do regex matching, reason: %@ (string %@, pattern %@)", error.localizedDescription, a, b);
            _patternSource = [b copy];
        }
        pattern = _pattern;
    }
    NSString *s = _options & NSDiacriticInsensitivePredicateOption ? folded(a, NSDiacriticInsensitivePredicateOption) : a;
    NSRange all = NSMakeRange(0, s.length);
    return NSEqualRanges([pattern rangeOfFirstMatchInString:s options:0 range:all], all);
}
- (BOOL)_bn_contains:(id)container value:(id)value {
    if (!container) return NO;
    if (is_string(container)) {
        if (!value) return NO;
        if (!is_string(value)) INVALID(@"Can't look for value (%@) in string (%@); value is not a string", value, container);
        return [folded(container, _options) rangeOfString:folded(value, _options)].location != NSNotFound;
    }
    NSArray *elements = BNPredicateElements(container);
    if (!elements) INVALID(@"Can't use in/contains operator with collection %@ (not a collection)", container);
    for (id element in elements)
        if ([self _bn_same:element as:value]) return YES;
    return NO;
}
- (NSComparisonResult)_bn_order:(id)a to:(id)b {
    if (is_string(a) && is_string(b)) return [folded(a, _options) compare:folded(b, _options)];
    return [a compare:b];
}
- (BOOL)_bn_compare:(id)a to:(id)b {
    switch (_type) {
    case NSEqualToPredicateOperatorType: return [self _bn_same:a as:b];
    case NSNotEqualToPredicateOperatorType: return ![self _bn_same:a as:b];
    case NSLessThanPredicateOperatorType: return a && b && [self _bn_order:a to:b] < 0;
    case NSLessThanOrEqualToPredicateOperatorType: return a && b && [self _bn_order:a to:b] <= 0;
    case NSGreaterThanPredicateOperatorType: return a && b && [self _bn_order:a to:b] > 0;
    case NSGreaterThanOrEqualToPredicateOperatorType: return a && b && [self _bn_order:a to:b] >= 0;
    case NSMatchesPredicateOperatorType: case NSLikePredicateOperatorType: return [self _bn_matches:a pattern:b];
    case NSBeginsWithPredicateOperatorType: case NSEndsWithPredicateOperatorType:
        if (!a || !b) return NO;
        if (!is_string(a) || !is_string(b))
            INVALID(@"Can't do a substring operation with something that isn't a string (lhs = %@ rhs = %@)", a, b);
        a = folded(a, _options);
        b = folded(b, _options);
        if (![b length]) return YES;
        return _type == NSBeginsWithPredicateOperatorType ? [a hasPrefix:b] : [a hasSuffix:b];
    case NSInPredicateOperatorType: return [self _bn_contains:b value:a];
    case NSContainsPredicateOperatorType: return [self _bn_contains:a value:b];
    case NSBetweenPredicateOperatorType: {
        NSArray *ends = [b isKindOfClass:NSArray.class] ? b : nil;
        if (ends.count != 2) INVALID(@"BETWEEN needs an array of two values, not %@", b);
        return a && [self _bn_order:a to:ends[0]] >= 0 && [self _bn_order:a to:ends[1]] <= 0;
    }
    case NSCustomSelectorPredicateOperatorType:
        return a && ((BOOL (*)(id, SEL, id))objc_msgSend)(a, _selector, b);
    }
    INVALID(@"Unknown predicate operator %d", (int)_type);
    return NO;
}
- (BOOL)evaluateWithObject:(id)object substitutionVariables:(NSDictionary *)bindings {
    [self _bn_checkAllowed];
    NSMutableDictionary *context = bindings ? [bindings mutableCopy] : nil;
    id a = [_left expressionValueWithObject:object context:context];
    id b = [_right expressionValueWithObject:object context:context];
    if (_modifier == NSDirectPredicateModifier) return [self _bn_compare:a to:b];
    BOOL all = _modifier == NSAllPredicateModifier;
    if (!a) return all;
    NSArray *elements = BNPredicateElements(a);
    if (!elements) INVALID(@"The left hand side for an ALL or ANY operator must be either an NSArray or an NSSet.");
    for (id element in elements)
        if ([self _bn_compare:element to:b] != all) return !all;
    return all;
}
- (instancetype)predicateWithSubstitutionVariables:(NSDictionary *)variables {
    NSComparisonPredicate *p = [[NSComparisonPredicate alloc] initWithLeftExpression:[_left _bn_expressionWithVariables:variables]
                                                                     rightExpression:[_right _bn_expressionWithVariables:variables]
                                                                            modifier:_modifier type:_type options:_options];
    p->_selector = _selector;
    p->_disabled = _disabled;
    return p;
}
- (void)allowEvaluation {
    [super allowEvaluation];
    [_left allowEvaluation];
    [_right allowEvaluation];
}
- (NSString *)predicateFormat {
    static NSString *const names[] = {@"<", @"<=", @">", @">=", @"==", @"!=", @"MATCHES", @"LIKE", @"BEGINSWITH", @"ENDSWITH", @"IN"};
    NSString *name = _type <= NSInPredicateOperatorType              ? names[_type]
                     : _type == NSContainsPredicateOperatorType ? @"CONTAINS"
                     : _type == NSBetweenPredicateOperatorType  ? @"BETWEEN"
                                                                : NSStringFromSelector(_selector);
    NSString *options = _options & 7 ? [NSString stringWithFormat:@"[%s%s%s]", _options & 1 ? "c" : "", _options & 2 ? "d" : "",
                                                                  _options & 4 ? "n" : ""] : @"";
    NSString *modifier = _modifier == NSAllPredicateModifier ? @"ALL " : _modifier == NSAnyPredicateModifier ? @"ANY " : @"";
    return [NSString stringWithFormat:@"%@%@ %@%@ %@", modifier, _left, name, options, _right];
}
- (BOOL)isEqual:(id)object {
    if (![object isKindOfClass:NSComparisonPredicate.class]) return NO;
    NSComparisonPredicate *p = object;
    return p->_type == _type && p->_modifier == _modifier && p->_options == _options && p->_selector == _selector &&
           [p->_left isEqual:_left] && [p->_right isEqual:_right];
}
- (NSUInteger)hash { return _type * 31 + _left.hash * 7 + _right.hash; }
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeObject:_left forKey:@"NSLeftExpression"];
    [coder encodeObject:_right forKey:@"NSRightExpression"];
    [coder encodeInteger:(NSInteger)_type forKey:@"BNOperator"];
    [coder encodeInteger:(NSInteger)_modifier forKey:@"BNModifier"];
    [coder encodeInteger:(NSInteger)_options forKey:@"BNOptions"];
    if (_selector) [coder encodeObject:NSStringFromSelector(_selector) forKey:@"BNSelector"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if (!(self = [super initWithCoder:coder])) return nil;
    NSSet *expression = [NSSet setWithObject:NSExpression.class];
    _left = [coder decodeObjectOfClasses:expression forKey:@"NSLeftExpression"];
    _right = [coder decodeObjectOfClasses:expression forKey:@"NSRightExpression"];
    _type = (NSPredicateOperatorType)[coder decodeIntegerForKey:@"BNOperator"];
    _modifier = (NSComparisonPredicateModifier)[coder decodeIntegerForKey:@"BNModifier"];
    _options = (NSComparisonPredicateOptions)[coder decodeIntegerForKey:@"BNOptions"];
    NSString *selector = [coder decodeObjectOfClasses:[NSSet setWithObject:NSString.class] forKey:@"BNSelector"];
    if (selector) _selector = NSSelectorFromString(selector);
    return _left && _right ? self : nil;
}
@end

/* ---- combinations ------------------------------------------------------------------ */

@implementation NSCompoundPredicate {
    NSCompoundPredicateType _type;
    NSArray *_subpredicates;
}
- (instancetype)initWithType:(NSCompoundPredicateType)type subpredicates:(NSArray *)subpredicates {
    if (type == NSNotPredicateType && subpredicates.count != 1) INVALID(@"NOT takes one predicate, not %d", (int)subpredicates.count);
    if ((self = [super init])) {
        _type = type;
        _subpredicates = [subpredicates copy] ?: @[];
    }
    return self;
}
+ (NSCompoundPredicate *)andPredicateWithSubpredicates:(NSArray *)subpredicates {
    return [[self alloc] initWithType:NSAndPredicateType subpredicates:subpredicates];
}
+ (NSCompoundPredicate *)orPredicateWithSubpredicates:(NSArray *)subpredicates {
    return [[self alloc] initWithType:NSOrPredicateType subpredicates:subpredicates];
}
+ (NSCompoundPredicate *)notPredicateWithSubpredicate:(NSPredicate *)predicate {
    return [[self alloc] initWithType:NSNotPredicateType subpredicates:@[ predicate ]];
}
- (NSCompoundPredicateType)compoundPredicateType { return _type; }
- (NSArray *)subpredicates { return _subpredicates; }
/* AND of nothing is true, and OR of nothing false. */
- (BOOL)evaluateWithObject:(id)object substitutionVariables:(NSDictionary *)bindings {
    [self _bn_checkAllowed];
    if (_type == NSNotPredicateType) return ![_subpredicates[0] evaluateWithObject:object substitutionVariables:bindings];
    BOOL and = _type == NSAndPredicateType;
    for (NSPredicate *p in _subpredicates)
        if ([p evaluateWithObject:object substitutionVariables:bindings] != and) return !and;
    return and;
}
- (instancetype)predicateWithSubstitutionVariables:(NSDictionary *)variables {
    NSMutableArray *made = [NSMutableArray array];
    for (NSPredicate *p in _subpredicates) [made addObject:[p predicateWithSubstitutionVariables:variables]];
    NSCompoundPredicate *p = [[NSCompoundPredicate alloc] initWithType:_type subpredicates:made];
    p->_disabled = _disabled;
    return p;
}
- (void)allowEvaluation {
    [super allowEvaluation];
    for (NSPredicate *p in _subpredicates) [p allowEvaluation];
}
- (NSString *)predicateFormat {
    NSMutableArray *parts = [NSMutableArray array];
    for (NSPredicate *p in _subpredicates) {
        BOOL several = [p isKindOfClass:NSCompoundPredicate.class] && ((NSCompoundPredicate *)p)->_type != NSNotPredicateType;
        [parts addObject:several ? [NSString stringWithFormat:@"(%@)", p.predicateFormat] : p.predicateFormat];
    }
    if (_type == NSNotPredicateType) return [@"NOT " stringByAppendingString:parts[0]];
    if (!parts.count) return _type == NSAndPredicateType ? @"TRUEPREDICATE" : @"FALSEPREDICATE";
    return [parts componentsJoinedByString:_type == NSAndPredicateType ? @" AND " : @" OR "];
}
- (BOOL)isEqual:(id)object {
    return [object isKindOfClass:NSCompoundPredicate.class] && ((NSCompoundPredicate *)object)->_type == _type &&
           [((NSCompoundPredicate *)object)->_subpredicates isEqual:_subpredicates];
}
- (NSUInteger)hash { return _type * 31 + _subpredicates.count; }
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    [coder encodeInteger:(NSInteger)_type forKey:@"NSCompoundPredicateType"];
    [coder encodeObject:_subpredicates forKey:@"NSSubpredicates"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if (!(self = [super initWithCoder:coder])) return nil;
    _type = (NSCompoundPredicateType)[coder decodeIntegerForKey:@"NSCompoundPredicateType"];
    _subpredicates = [coder decodeObjectOfClasses:[NSSet setWithArray:@[ NSArray.class, NSPredicate.class ]] forKey:@"NSSubpredicates"];
    return _subpredicates && (_type != NSNotPredicateType || _subpredicates.count == 1) ? self : nil;
}
@end

/* ---- filtering ----------------------------------------------------------------------- */

@implementation NSArray (NSPredicateSupport)
- (NSArray *)filteredArrayUsingPredicate:(NSPredicate *)predicate {
    NSMutableArray *kept = [NSMutableArray array];
    for (id object in self)
        if ([predicate evaluateWithObject:object]) [kept addObject:object];
    return [kept copy];
}
@end
@implementation NSMutableArray (NSPredicateSupport)
- (void)filterUsingPredicate:(NSPredicate *)predicate {
    NSArray *kept = [self filteredArrayUsingPredicate:predicate];
    [self removeAllObjects];
    [self addObjectsFromArray:kept];
}
@end
@implementation NSSet (NSPredicateSupport)
- (NSSet *)filteredSetUsingPredicate:(NSPredicate *)predicate {
    return [NSSet setWithArray:[self.allObjects filteredArrayUsingPredicate:predicate]];
}
@end
@implementation NSMutableSet (NSPredicateSupport)
- (void)filterUsingPredicate:(NSPredicate *)predicate { [self intersectSet:[self filteredSetUsingPredicate:predicate]]; }
@end
