/* The predicate format language ("name BEGINSWITH[cd] %@ AND ANY tags.count > 3").
 * The string is cut into tokens first, taking its arguments as it goes, so
 * that the parser can go back where a parenthesis turns out to open an
 * expression and not a predicate. */
#import "NSPredicateInternal.h"
#include <ctype.h>

enum kind { END, WORD, STRING, NUMBER, SYMBOL, VARIABLE, VALUE, PATH };

@interface BNPredicateToken : NSObject {
  @public
    enum kind _kind;
    NSString *_text;
    id _value;
    BOOL _escaped; /* #word: a key, whatever else the word means */
}
@end
@implementation BNPredicateToken
@end

BOOL BNPredicateIsReserved(NSString *word) {
    static NSSet *reserved;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        reserved = [NSSet setWithArray:[@"AND OR IN NOT ALL ANY SOME NONE LIKE CASEINSENSITIVE CI MATCHES CONTAINS BEGINSWITH "
                                         "ENDSWITH BETWEEN NULL NIL SELF TRUE YES FALSE NO FIRST LAST SIZE ANYKEY SUBQUERY CAST "
                                         "TRUEPREDICATE FALSEPREDICATE UNION INTERSECT MINUS TERNARY FUNCTION FETCH"
                                           componentsSeparatedByString:@" "]];
    });
    return [reserved containsObject:word.uppercaseString];
}

@implementation BNPredicateParser {
    NSString *_format;
    NSMutableArray<BNPredicateToken *> *_tokens;
    NSUInteger _at;
}

- (void)_bn_fail __attribute__((noreturn)) {
    [NSException raise:NSInvalidArgumentException format:@"Unable to parse the format string \"%@\"", _format];
    __builtin_unreachable();
}

/* ---- tokens ------------------------------------------------------------------------ */

- (BNPredicateToken *)_bn_add:(enum kind)kind text:(NSString *)text value:(id)value {
    BNPredicateToken *token = [BNPredicateToken new];
    token->_kind = kind;
    token->_text = text;
    token->_value = value;
    [_tokens addObject:token];
    return token;
}

/* One %-conversion. `next` gives the argument for a conversion letter and its
 * size (0 int, 1 long). */
- (NSUInteger)_bn_argument:(NSUInteger)i next:(id (^)(unichar letter, int size))next {
    int size = 0;
    unichar c = 0;
    while (i < _format.length) {
        c = [_format characterAtIndex:i++];
        if (c == 'l' || c == 'q' || c == 'z' || c == 't' || c == 'j') size = 1;
        else if (c != 'h' && c != '.' && !(c >= '0' && c <= '9')) break;
    }
    if (!c || !strchr("@KdiouxXcCfFeEgGaAsSp", c) || c > 127) [self _bn_fail];
    id value = next(c, size);
    if (c != 'K') {
        [self _bn_add:VALUE text:nil value:value];
        return i;
    }
    if (![value isKindOfClass:NSString.class]) [self _bn_fail];
    [self _bn_add:PATH text:value value:nil];
    return i;
}

static BOOL starts_word(unichar c) { return c == '_' || c > 127 || (c < 128 && isalpha(c)); }
static BOOL in_word(unichar c) { return starts_word(c) || (c < 128 && isdigit(c)); }

- (void)_bn_cut:(id (^)(unichar letter, int size))next {
    NSUInteger n = _format.length, i = 0;
    unichar (^at)(NSUInteger) = ^unichar(NSUInteger k) { return k < n ? [self->_format characterAtIndex:k] : 0; };
    while (i < n) {
        unichar c = at(i);
        if (c < 128 && isspace(c)) {
            i++;
        } else if (c == '"' || c == '\'') {
            NSMutableString *s = [NSMutableString string];
            for (i++; at(i) != c; i++) {
                if (i >= n) [self _bn_fail];
                unichar x = at(i);
                if (x == '\\') {
                    x = at(++i);
                    if (x == 'n') x = '\n';
                    else if (x == 't') x = '\t';
                    else if (x == 'r') x = '\r';
                    else if (x == 'u' || x == 'U') {
                        unsigned code = 0;
                        for (int k = 1; k <= 4; k++) {
                            unichar x = at(i + k);
                            if (x > 127 || !isxdigit(x)) [self _bn_fail];
                            code = code * 16 + (unsigned)(isdigit(x) ? x - '0' : tolower(x) - 'a' + 10);
                        }
                        x = (unichar)code;
                        i += 4;
                    }
                }
                [s appendString:[NSString stringWithCharacters:&x length:1]];
            }
            i++;
            [self _bn_add:STRING text:s value:nil];
        } else if ((c < 128 && isdigit(c)) || (c == '.' && at(i + 1) < 128 && isdigit(at(i + 1)))) {
            NSUInteger from = i;
            BOOL real = NO, hex = c == '0' && (at(i + 1) == 'x' || at(i + 1) == 'X');
            if (hex) i += 2;
            for (; i < n; i++) {
                unichar x = at(i);
                if (x < 128 && (hex ? isxdigit(x) : isdigit(x))) continue;
                if (!hex && !real && x == '.' && at(i + 1) < 128 && isdigit(at(i + 1))) { real = YES; continue; }
                unichar sign = at(i + 1), after = sign == '+' || sign == '-' ? at(i + 2) : sign;
                if (!hex && (x == 'e' || x == 'E') && after < 128 && isdigit(after)) {
                    real = YES;
                    if (after != sign) i++;
                    continue;
                }
                break;
            }
            NSString *number __attribute__((objc_precise_lifetime)) = [_format substringWithRange:NSMakeRange(from, i - from)];
            const char *digits = number.UTF8String;
            [self _bn_add:NUMBER text:nil value:real ? (id)@(strtod(digits, NULL)) : @(strtoll(digits, NULL, hex ? 16 : 10))];
        } else if (starts_word(c) || (c == '#' && starts_word(at(i + 1))) || (c == '@' && starts_word(at(i + 1))) ||
                   (c == '$' && starts_word(at(i + 1)))) {
            NSUInteger from = i++;
            while (in_word(at(i))) i++;
            if (starts_word(c)) { /* a function's name, add:to:( */
                NSUInteger end = i;
                while (at(end) == ':' && (starts_word(at(end + 1)) || at(end + 1) == '('))
                    for (end++; in_word(at(end)); end++) {}
                if (at(end) == '(') i = end;
            }
            NSString *word = [_format substringWithRange:NSMakeRange(from, i - from)];
            BOOL marked = c == '#' || c == '$';
            BNPredicateToken *token = [self _bn_add:c == '$' ? VARIABLE : WORD text:marked ? [word substringFromIndex:1] : word value:nil];
            token->_escaped = c == '#' || c == '@';
        } else if (c == '%' && at(i + 1) != '%' && !(at(i + 1) < 128 && isspace(at(i + 1)))) {
            i = [self _bn_argument:i + 1 next:next];
        } else {
            NSString *symbol = nil;
            if (i + 1 < n) {
                NSString *two = [_format substringWithRange:NSMakeRange(i, 2)];
                if ([@[ @"==", @"!=", @"<>", @"<=", @"=<", @">=", @"=>", @"&&", @"||", @"**", @"%%" ] containsObject:two]) symbol = two;
            }
            if (!symbol && c < 128 && strchr("=<>!()[]{},.+-*/%", c)) symbol = [NSString stringWithCharacters:&c length:1];
            if (!symbol) [self _bn_fail];
            [self _bn_add:SYMBOL text:symbol value:nil];
            i += symbol.length;
        }
    }
    [self _bn_add:END text:nil value:nil];
}

- (instancetype)initWithFormat:(NSString *)format array:(NSArray *)array {
    if (!(self = [super init])) return nil;
    _format = [format copy];
    _tokens = [NSMutableArray array];
    __block NSUInteger used = 0;
    [self _bn_cut:^id(unichar letter, int size) {
        if (used >= array.count) [NSException raise:NSInvalidArgumentException format:@"Too few arguments for \"%@\"", format];
        id value = array[used++];
        return value == NSNull.null && letter != '@' ? nil : value;
    }];
    return self;
}
- (instancetype)initWithFormat:(NSString *)format arguments:(va_list)arguments {
    if (!(self = [super init])) return nil;
    _format = [format copy];
    _tokens = [NSMutableArray array];
    struct { va_list list; } copy, *from = &copy;
    va_copy(copy.list, arguments);
    [self _bn_cut:^id(unichar letter, int size) {
        switch (letter) {
        case '@': case 'K': return va_arg(from->list, id);
        case 'd': case 'i': return size ? @(va_arg(from->list, long)) : @(va_arg(from->list, int));
        case 'o': case 'u': case 'x': case 'X':
            return size ? @(va_arg(from->list, unsigned long)) : @(va_arg(from->list, unsigned));
        case 'c': case 'C': return @(va_arg(from->list, int));
        case 's': {
            const char *s = va_arg(from->list, const char *);
            return s ? [NSString stringWithUTF8String:s] : nil;
        }
        case 'S': {
            const unichar *s = va_arg(from->list, const unichar *);
            NSUInteger length = 0;
            while (s && s[length]) length++;
            return s ? [NSString stringWithCharacters:s length:length] : nil;
        }
        case 'p': return @((unsigned long)va_arg(from->list, void *));
        default: return @(va_arg(from->list, double));
        }
    }];
    va_end(copy.list);
    return self;
}

/* ---- reading tokens ------------------------------------------------------------------ */

- (BNPredicateToken *)_bn_now { return _tokens[_at]; }
- (BOOL)_bn_isSymbol:(NSString *)symbol {
    BNPredicateToken *t = _tokens[_at];
    return t->_kind == SYMBOL && [t->_text isEqualToString:symbol];
}
- (BOOL)_bn_isWord:(NSString *)word {
    BNPredicateToken *t = _tokens[_at];
    return t->_kind == WORD && !t->_escaped && [t->_text caseInsensitiveCompare:word] == NSOrderedSame;
}
/* Take one of the symbols or words separated by spaces, if it is next. */
- (BOOL)_bn_take:(NSString *)choices {
    for (NSString *choice in [choices componentsSeparatedByString:@" "])
        if ([self _bn_isSymbol:choice] || [self _bn_isWord:choice]) {
            _at++;
            return YES;
        }
    return NO;
}
- (void)_bn_expect:(NSString *)symbol {
    if (![self _bn_take:symbol]) [self _bn_fail];
}

/* ---- predicates ------------------------------------------------------------------------ */

- (NSPredicate *)predicate {
    NSPredicate *p = [self _bn_or];
    if (self._bn_now->_kind != END) [self _bn_fail];
    return p;
}
- (NSExpression *)expression {
    NSExpression *e = [self _bn_sum];
    if (self._bn_now->_kind != END) [self _bn_fail];
    return e;
}
- (NSPredicate *)_bn_or {
    NSMutableArray *parts = [NSMutableArray arrayWithObject:[self _bn_and]];
    while ([self _bn_take:@"OR ||"]) [parts addObject:[self _bn_and]];
    return parts.count == 1 ? parts[0] : [NSCompoundPredicate orPredicateWithSubpredicates:parts];
}
- (NSPredicate *)_bn_and {
    NSMutableArray *parts = [NSMutableArray arrayWithObject:[self _bn_not]];
    while ([self _bn_take:@"AND &&"]) [parts addObject:[self _bn_not]];
    return parts.count == 1 ? parts[0] : [NSCompoundPredicate andPredicateWithSubpredicates:parts];
}
- (NSPredicate *)_bn_not {
    if ([self _bn_take:@"NOT !"]) return [NSCompoundPredicate notPredicateWithSubpredicate:[self _bn_not]];
    if ([self _bn_take:@"TRUEPREDICATE"]) return [NSPredicate predicateWithValue:YES];
    if ([self _bn_take:@"FALSEPREDICATE"]) return [NSPredicate predicateWithValue:NO];
    if ([self _bn_isSymbol:@"("]) {
        NSUInteger start = _at++;
        @try {
            NSPredicate *p = [self _bn_or];
            [self _bn_expect:@")"];
            return p;
        } @catch (NSException *e) { /* then it is "(a + b) > c" */
            if (![e.name isEqualToString:NSInvalidArgumentException]) @throw;
            _at = start;
        }
    }
    return [self _bn_comparison];
}
- (NSPredicate *)_bn_comparison {
    static const struct { __unsafe_unretained NSString *names; NSPredicateOperatorType type; } operators[] = {
        {@"= ==", NSEqualToPredicateOperatorType}, {@"!= <>", NSNotEqualToPredicateOperatorType},
        {@"<= =<", NSLessThanOrEqualToPredicateOperatorType}, {@">= =>", NSGreaterThanOrEqualToPredicateOperatorType},
        {@"<", NSLessThanPredicateOperatorType}, {@">", NSGreaterThanPredicateOperatorType},
        {@"MATCHES", NSMatchesPredicateOperatorType}, {@"LIKE", NSLikePredicateOperatorType},
        {@"BEGINSWITH", NSBeginsWithPredicateOperatorType}, {@"ENDSWITH", NSEndsWithPredicateOperatorType},
        {@"CONTAINS", NSContainsPredicateOperatorType}, {@"IN", NSInPredicateOperatorType},
        {@"BETWEEN", NSBetweenPredicateOperatorType},
    };
    NSComparisonPredicateModifier modifier = NSDirectPredicateModifier;
    BOOL none = NO;
    if ([self _bn_take:@"ANY SOME"]) modifier = NSAnyPredicateModifier;
    else if ([self _bn_take:@"ALL"]) modifier = NSAllPredicateModifier;
    else if ((none = [self _bn_take:@"NONE"])) modifier = NSAnyPredicateModifier;
    NSExpression *left = [self _bn_sum];
    size_t which = 0, count = sizeof operators / sizeof *operators;
    while (which < count && ![self _bn_take:operators[which].names]) which++;
    if (which == count) [self _bn_fail];
    NSComparisonPredicateOptions options = 0;
    if ([self _bn_isSymbol:@"["]) {
        _at++;
        BNPredicateToken *letters = self._bn_now;
        if (letters->_kind != WORD) [self _bn_fail];
        for (NSUInteger i = 0; i < letters->_text.length; i++) {
            unichar c = [letters->_text characterAtIndex:i];
            if (c == 'c' || c == 'C') options |= NSCaseInsensitivePredicateOption;
            else if (c == 'd' || c == 'D') options |= NSDiacriticInsensitivePredicateOption;
            else if (c == 'n' || c == 'N') options |= NSNormalizedPredicateOption;
            else if (c != 'l' && c != 'L') [self _bn_fail];
        }
        _at++;
        [self _bn_expect:@"]"];
    }
    NSPredicate *p = [NSComparisonPredicate predicateWithLeftExpression:left rightExpression:[self _bn_sum] modifier:modifier
                                                                   type:operators[which].type options:options];
    return none ? [NSCompoundPredicate notPredicateWithSubpredicate:p] : p;
}

/* ---- expressions ------------------------------------------------------------------------- */

static NSExpression *function(NSString *name, NSExpression *a, NSExpression *b) {
    return [NSExpression expressionForFunction:name arguments:@[ a, b ]];
}
- (NSExpression *)_bn_sum {
    NSExpression *e = [self _bn_product];
    for (;;) {
        if ([self _bn_take:@"+"]) e = function(@"add:to:", e, [self _bn_product]);
        else if ([self _bn_take:@"-"]) e = function(@"from:subtract:", e, [self _bn_product]);
        else if ([self _bn_take:@"UNION"]) e = [NSExpression expressionForUnionSet:e with:[self _bn_product]];
        else if ([self _bn_take:@"INTERSECT"]) e = [NSExpression expressionForIntersectSet:e with:[self _bn_product]];
        else if ([self _bn_take:@"MINUS"]) e = [NSExpression expressionForMinusSet:e with:[self _bn_product]];
        else return e;
    }
}
- (NSExpression *)_bn_product {
    NSExpression *e = [self _bn_power];
    for (;;) {
        if ([self _bn_take:@"*"]) e = function(@"multiply:by:", e, [self _bn_power]);
        else if ([self _bn_take:@"/"]) e = function(@"divide:by:", e, [self _bn_power]);
        else if ([self _bn_take:@"%% %"]) e = function(@"modulus:by:", e, [self _bn_power]);
        else return e;
    }
}
- (NSExpression *)_bn_power {
    if ([self _bn_take:@"-"]) {
        NSExpression *e = [self _bn_power];
        id value = e.expressionType == NSConstantValueExpressionType ? e.constantValue : nil;
        if ([value isKindOfClass:NSNumber.class]) {
            char type = *[value objCType];
            return [NSExpression expressionForConstantValue:type == 'd' || type == 'f' ? (id)@(-[value doubleValue])
                                                                                       : @(-[value longLongValue])];
        }
        return function(@"from:subtract:", [NSExpression expressionForConstantValue:@0], e);
    }
    NSExpression *e = [self _bn_postfix];
    return [self _bn_take:@"**"] ? function(@"raise:toPower:", e, [self _bn_power]) : e;
}

/* e.path: a longer key path where there is one, and otherwise a message to what e gives. */
static NSExpression *with_path(NSExpression *e, NSString *path) {
    if (e.expressionType == NSEvaluatedObjectExpressionType) return [NSExpression expressionForKeyPath:path];
    if (e.expressionType == NSKeyPathExpressionType)
        return [NSExpression expressionForKeyPath:[NSString stringWithFormat:@"%@.%@", e.keyPath, path]];
    return [NSExpression expressionForFunction:e selectorName:@"valueForKeyPath:"
                                     arguments:@[ [NSExpression expressionForConstantValue:path] ]];
}
- (NSExpression *)_bn_postfix {
    NSExpression *e = [self _bn_primary];
    for (;;) {
        if ([self _bn_take:@"."]) {
            BNPredicateToken *t = self._bn_now;
            if (t->_kind != WORD && t->_kind != PATH) [self _bn_fail];
            _at++;
            e = with_path(e, t->_text);
        } else if ([self _bn_take:@"["]) {
            NSExpression *index = nil;
            for (NSString *name in @[ @"FIRST", @"LAST", @"SIZE" ])
                if (!index && [self _bn_take:name])
                    index = [NSExpression expressionForConstantValue:[BNPredicateIndex indexNamed:name]];
            if (!index) index = [self _bn_sum];
            [self _bn_expect:@"]"];
            e = function(@"objectFrom:withIndex:", e, index);
        } else {
            return e;
        }
    }
}
- (NSArray *)_bn_listTo:(NSString *)end {
    NSMutableArray *list = [NSMutableArray array];
    if ([self _bn_take:end]) return list;
    do [list addObject:[self _bn_sum]];
    while ([self _bn_take:@","]);
    [self _bn_expect:end];
    return list;
}
- (NSExpression *)_bn_primary {
    BNPredicateToken *t = self._bn_now;
    _at++;
    switch (t->_kind) {
    case STRING: return [NSExpression expressionForConstantValue:t->_text];
    case NUMBER: return [NSExpression expressionForConstantValue:t->_value];
    case VALUE: return [t->_value isKindOfClass:NSExpression.class] ? t->_value : [NSExpression expressionForConstantValue:t->_value];
    case PATH: return [NSExpression expressionForKeyPath:t->_text];
    case VARIABLE: return [NSExpression expressionForVariable:t->_text];
    case SYMBOL:
        if ([t->_text isEqualToString:@"("]) {
            NSExpression *e = [self _bn_sum];
            [self _bn_expect:@")"];
            return e;
        }
        if ([t->_text isEqualToString:@"{"]) return [NSExpression expressionForAggregate:[self _bn_listTo:@"}"]];
        [self _bn_fail];
    case END: [self _bn_fail];
    case WORD: break;
    }
    NSString *word = t->_text.uppercaseString;
    if (!t->_escaped && [self _bn_isSymbol:@"("]) {
        _at++;
        if ([word isEqualToString:@"SUBQUERY"]) {
            NSExpression *collection = [self _bn_sum];
            [self _bn_expect:@","];
            BNPredicateToken *variable = self._bn_now;
            if (variable->_kind != VARIABLE) [self _bn_fail];
            _at++;
            [self _bn_expect:@","];
            NSPredicate *p = [self _bn_or];
            [self _bn_expect:@")"];
            return [NSExpression expressionForSubquery:collection usingIteratorVariable:variable->_text predicate:p];
        }
        if ([word isEqualToString:@"TERNARY"]) {
            NSPredicate *p = [self _bn_or];
            [self _bn_expect:@","];
            NSArray *both = [self _bn_listTo:@")"];
            if (both.count != 2) [self _bn_fail];
            return [NSExpression expressionForConditional:p trueExpression:both[0] falseExpression:both[1]];
        }
        NSArray *arguments = [self _bn_listTo:@")"];
        if ([word isEqualToString:@"CAST"]) return [NSExpression expressionForFunction:@"castObject:toType:" arguments:arguments];
        if ([word isEqualToString:@"FUNCTION"]) {
            NSExpression *name = arguments.count > 1 ? arguments[1] : nil;
            if (name.expressionType != NSConstantValueExpressionType || ![name.constantValue isKindOfClass:NSString.class]) [self _bn_fail];
            return [NSExpression expressionForFunction:arguments[0] selectorName:name.constantValue
                                             arguments:[arguments subarrayWithRange:NSMakeRange(2, arguments.count - 2)]];
        }
        NSString *name = [t->_text hasSuffix:@":"] ? t->_text : [t->_text stringByAppendingString:@":"];
        return [NSExpression expressionForFunction:name arguments:arguments];
    }
    if (t->_escaped || !BNPredicateIsReserved(t->_text)) return [NSExpression expressionForKeyPath:t->_text];
    if ([word isEqualToString:@"SELF"]) return [NSExpression expressionForEvaluatedObject];
    if ([word isEqualToString:@"NULL"] || [word isEqualToString:@"NIL"]) return [NSExpression expressionForConstantValue:nil];
    if ([word isEqualToString:@"TRUE"] || [word isEqualToString:@"YES"]) return [NSExpression expressionForConstantValue:@YES];
    if ([word isEqualToString:@"FALSE"] || [word isEqualToString:@"NO"]) return [NSExpression expressionForConstantValue:@NO];
    if ([word isEqualToString:@"ANYKEY"]) return [NSExpression expressionForAnyKey];
    [self _bn_fail];
    return nil;
}
@end
