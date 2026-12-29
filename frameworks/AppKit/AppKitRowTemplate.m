/* NSPredicateEditorRowTemplate: the views that stand for one kind of
 * predicate. The menus' items carry what they stand for: an expression, an
 * operator or a compound type. */
#import <AppKit/AppKit.h>
#include <math.h>

@interface NSDatePicker : NSControl
@property (copy) NSDate *dateValue;
@property NSUInteger datePickerElements;
@end

/* The attribute types of Core Data that a template has a view for. */
enum { kInteger16 = 100, kInteger32 = 200, kInteger64 = 300, kDecimal = 400, kDouble = 500, kFloat = 600, kString = 700,
       kBoolean = 800, kDate = 900 };

@implementation NSPredicateEditorRowTemplate {
    NSArray<NSView *> *_views;
    NSUInteger _right;               /* the attribute type, or 0 for a menu of expressions */
    NSComparisonPredicateModifier _modifier;
    NSUInteger _options;
    BOOL _compound;
}
@synthesize modifier = _modifier, options = _options;

static NSPopUpButton *menu_view(void) {
    NSPopUpButton *p = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 0, 100, 19) pullsDown:NO];
    p.controlSize = NSControlSizeSmall;
    p.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
    return p;
}
static NSPopUpButton *menu_of(NSArray *objects, NSString *(^title)(id)) {
    NSPopUpButton *p = menu_view();
    for (id o in objects) {
        NSMenuItem *i = [[NSMenuItem alloc] initWithTitle:title(o) ?: @"" action:NULL keyEquivalent:@""];
        i.representedObject = o;
        [p.menu addItem:i];
    }
    [p selectItemAtIndex:0];
    [p sizeToFit];
    return p;
}
static NSString *expression_title(NSExpression *e) {
    if (e.expressionType == NSKeyPathExpressionType) return e.keyPath;
    if (e.expressionType == NSConstantValueExpressionType) return [e.constantValue description];
    return e.description;
}
static NSString *operator_title(NSNumber *n) {
    switch ((NSPredicateOperatorType)n.unsignedIntegerValue) {
    case NSLessThanPredicateOperatorType: return @"is less than";
    case NSLessThanOrEqualToPredicateOperatorType: return @"is less than or equal to";
    case NSGreaterThanPredicateOperatorType: return @"is greater than";
    case NSGreaterThanOrEqualToPredicateOperatorType: return @"is greater than or equal to";
    case NSEqualToPredicateOperatorType: return @"is";
    case NSNotEqualToPredicateOperatorType: return @"is not";
    case NSMatchesPredicateOperatorType: return @"matches";
    case NSLikePredicateOperatorType: return @"is like";
    case NSBeginsWithPredicateOperatorType: return @"begins with";
    case NSEndsWithPredicateOperatorType: return @"ends with";
    case NSInPredicateOperatorType: return @"in";
    case NSContainsPredicateOperatorType: return @"contains";
    case NSBetweenPredicateOperatorType: return @"between";
    default: return @"";
    }
}
static NSView *value_view(NSUInteger type) {
    if (type == kBoolean) return menu_of(@[ @YES, @NO ], ^(id o) { return [o boolValue] ? @"true" : @"false"; });
    if (type == kDate) {
        NSDatePicker *d = [[NSDatePicker alloc] initWithFrame:NSMakeRect(0, 0, 100, 18)];
        d.dateValue = [NSDate date];
        return d;
    }
    NSTextField *t = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 150, 18)];
    t.controlSize = NSControlSizeSmall;
    t.font = [NSFont systemFontOfSize:NSFont.smallSystemFontSize];
    t.stringValue = @"";
    if (type >= kInteger16 && type <= kFloat) {
        NSNumberFormatter *f = [NSNumberFormatter new];
        f.numberStyle = type <= kInteger64 ? NSNumberFormatterNoStyle : NSNumberFormatterDecimalStyle;
        t.formatter = f;
        t.objectValue = @0;
    }
    return t;
}

- (instancetype)initWithLeftExpressions:(NSArray<NSExpression *> *)left rightExpressions:(NSArray<NSExpression *> *)right
                               modifier:(NSComparisonPredicateModifier)modifier operators:(NSArray<NSNumber *> *)operators
                                options:(NSUInteger)options {
    if (!(self = [super init])) return nil;
    _modifier = modifier;
    _options = options;
    NSString *(^title)(id) = ^(id e) { return expression_title(e); };
    _views = @[ menu_of(left, title), menu_of(operators, ^(id n) { return operator_title(n); }), menu_of(right, title) ];
    return self;
}
- (instancetype)initWithLeftExpressions:(NSArray<NSExpression *> *)left rightExpressionAttributeType:(NSUInteger)type
                               modifier:(NSComparisonPredicateModifier)modifier operators:(NSArray<NSNumber *> *)operators
                                options:(NSUInteger)options {
    if (!(self = [super init])) return nil;
    _modifier = modifier;
    _options = options;
    _right = type;
    _views = @[ menu_of(left, ^(id e) { return expression_title(e); }), menu_of(operators, ^(id n) { return operator_title(n); }),
                value_view(type) ];
    return self;
}
- (instancetype)initWithCompoundTypes:(NSArray<NSNumber *> *)types {
    if (!(self = [super init])) return nil;
    _compound = YES;
    _views = @[
        menu_of(types, ^NSString *(id n) {
            return [n unsignedIntegerValue] == NSAndPredicateType ? @"All" : [n unsignedIntegerValue] == NSOrPredicateType ? @"Any" : @"None";
        }),
        menu_of(@[ @"" ], ^(id o) { return @"of the following are true"; })
    ];
    ((NSPopUpButton *)_views[1]).itemArray[0].representedObject = nil;
    return self;
}

/* ---- in a nib ---- */

- (instancetype)initWithCoder:(NSCoder *)c {
    if (!(self = [super init])) return nil;
    _compound = [c decodeIntegerForKey:@"NSPredicateTemplateType"] == 2;
    _options = (NSUInteger)[c decodeIntegerForKey:@"NSPredicateTemplateOptions"];
    _modifier = (NSComparisonPredicateModifier)[c decodeIntegerForKey:@"NSPredicateTemplateModifier"];
    _right = (NSUInteger)[c decodeIntegerForKey:@"NSPredicateTemplateRightAttributeType"];
    NSArray *views = [c decodeObjectForKey:@"NSPredicateTemplateViews"];
    _views = [views isKindOfClass:[NSArray class]] ? [views copy] : @[];
    return self;
}
- (void)encodeWithCoder:(NSCoder *)c {
    [c encodeInteger:_compound ? 2 : 1 forKey:@"NSPredicateTemplateType"];
    [c encodeInteger:(NSInteger)_options forKey:@"NSPredicateTemplateOptions"];
    [c encodeInteger:(NSInteger)_modifier forKey:@"NSPredicateTemplateModifier"];
    [c encodeInteger:(NSInteger)_right forKey:@"NSPredicateTemplateRightAttributeType"];
    [c encodeObject:_views forKey:@"NSPredicateTemplateViews"];
}

/* A row shows a copy, with views of its own. */
static NSView *view_copy(NSView *v) {
    if ([v isKindOfClass:[NSPopUpButton class]]) {
        NSPopUpButton *from = (NSPopUpButton *)v, *to = menu_view();
        for (NSMenuItem *i in from.itemArray) [to.menu addItem:[i copy]];
        [to selectItemAtIndex:from.indexOfSelectedItem];
        [to sizeToFit];
        return to;
    }
    if ([v isKindOfClass:[NSDatePicker class]]) {
        NSDatePicker *to = [[NSDatePicker alloc] initWithFrame:v.frame];
        to.dateValue = ((NSDatePicker *)v).dateValue;
        to.datePickerElements = ((NSDatePicker *)v).datePickerElements;
        return to;
    }
    if ([v isMemberOfClass:[NSTextField class]]) {
        NSTextField *from = (NSTextField *)v, *to = [[NSTextField alloc] initWithFrame:from.frame];
        to.controlSize = from.controlSize;
        to.font = from.font;
        to.editable = from.isEditable;
        to.bezeled = from.isBezeled;
        to.drawsBackground = from.drawsBackground;
        to.formatter = from.formatter;
        to.placeholderString = from.placeholderString;
        to.objectValue = from.objectValue;
        return to;
    }
    NSData *data = [NSKeyedArchiver archivedDataWithRootObject:v requiringSecureCoding:NO error:NULL];
    NSKeyedUnarchiver *reader = data ? [[NSKeyedUnarchiver alloc] initForReadingFromData:data error:NULL] : nil;
    reader.requiresSecureCoding = NO;
    return [reader decodeObjectForKey:NSKeyedArchiveRootObjectKey] ?: v;
}
- (id)copyWithZone:(NSZone *)zone {
    NSPredicateEditorRowTemplate *t = [[[self class] allocWithZone:zone] init];
    t->_compound = _compound;
    t->_options = _options;
    t->_modifier = _modifier;
    t->_right = _right;
    NSMutableArray *views = [NSMutableArray array];
    for (NSView *v in _views) [views addObject:view_copy(v)];
    t->_views = views;
    return t;
}

/* ---- what it stands for ---- */

- (NSArray<NSView *> *)templateViews { return _views ?: @[]; }
static NSArray *represented(NSView *v) {
    if (![v isKindOfClass:[NSPopUpButton class]]) return nil;
    NSMutableArray *all = [NSMutableArray array];
    for (NSMenuItem *i in ((NSPopUpButton *)v).itemArray)
        if (i.representedObject) [all addObject:i.representedObject];
    return all;
}
- (NSView *)_bn_view:(NSUInteger)i { return i < _views.count ? _views[i] : nil; }
- (NSArray<NSExpression *> *)leftExpressions { return _compound ? nil : represented([self _bn_view:0]); }
- (NSArray<NSNumber *> *)operators { return _compound ? nil : represented([self _bn_view:1]); }
- (NSArray<NSExpression *> *)rightExpressions { return _compound || _right ? nil : represented([self _bn_view:2]); }
- (NSUInteger)rightExpressionAttributeType { return _right; }
- (NSArray<NSNumber *> *)compoundTypes { return _compound ? represented([self _bn_view:0]) : nil; }

static BOOL fits(NSUInteger type, NSExpression *e) {
    if (e.expressionType != NSConstantValueExpressionType) return NO;
    id v = e.constantValue;
    if (type == kDate) return [v isKindOfClass:[NSDate class]];
    if (type >= kInteger16 && type <= kFloat) return [v isKindOfClass:[NSNumber class]];
    if (type == kBoolean) return [v isKindOfClass:[NSNumber class]];
    return type == kString && [v isKindOfClass:[NSString class]];
}
/* How well this shows a predicate: 0 for not at all, 1 for exactly. */
- (double)matchForPredicate:(NSPredicate *)p {
    if (_compound)
        return [p isKindOfClass:[NSCompoundPredicate class]] &&
               [self.compoundTypes containsObject:@(((NSCompoundPredicate *)p).compoundPredicateType)] ? 1 : 0;
    if (![p isKindOfClass:[NSComparisonPredicate class]]) return 0;
    NSComparisonPredicate *c = (NSComparisonPredicate *)p;
    if (c.comparisonPredicateModifier != _modifier || ![self.operators containsObject:@(c.predicateOperatorType)] ||
        ![self.leftExpressions containsObject:c.leftExpression])
        return 0;
    if (_right ? !fits(_right, c.rightExpression) : ![self.rightExpressions containsObject:c.rightExpression]) return 0;
    return c.options == _options ? 1 : 0.5;
}
static void choose(NSView *v, id object) {
    if (![v isKindOfClass:[NSPopUpButton class]]) return;
    NSInteger i = [((NSPopUpButton *)v).itemArray indexOfObjectPassingTest:^BOOL(NSMenuItem *item, NSUInteger k, BOOL *stop) {
        return [item.representedObject isEqual:object];
    }];
    if (i != NSNotFound) [(NSPopUpButton *)v selectItemAtIndex:i];
}
- (void)setPredicate:(NSPredicate *)p {
    if (_compound) {
        if ([p isKindOfClass:[NSCompoundPredicate class]]) choose([self _bn_view:0], @(((NSCompoundPredicate *)p).compoundPredicateType));
        return;
    }
    if (![p isKindOfClass:[NSComparisonPredicate class]]) return;
    NSComparisonPredicate *c = (NSComparisonPredicate *)p;
    NSView *right = [self _bn_view:2];
    choose([self _bn_view:0], c.leftExpression);
    choose([self _bn_view:1], @(c.predicateOperatorType));
    if (!_right) return choose(right, c.rightExpression);
    if (c.rightExpression.expressionType != NSConstantValueExpressionType) return;
    id value = c.rightExpression.constantValue;
    if ([right isKindOfClass:[NSPopUpButton class]]) choose(right, value);
    else if ([right isKindOfClass:[NSDatePicker class]]) ((NSDatePicker *)right).dateValue = value;
    else if ([right isKindOfClass:[NSControl class]]) ((NSControl *)right).objectValue = value;
}
static id chosen(NSView *v) { return [v isKindOfClass:[NSPopUpButton class]] ? ((NSPopUpButton *)v).selectedItem.representedObject : nil; }
- (NSExpression *)_bn_rightExpression {
    NSView *v = [self _bn_view:2];
    if (!_right) return chosen(v);
    if ([v isKindOfClass:[NSPopUpButton class]]) return [NSExpression expressionForConstantValue:chosen(v)];
    if ([v isKindOfClass:[NSDatePicker class]]) return [NSExpression expressionForConstantValue:((NSDatePicker *)v).dateValue];
    if (![v isKindOfClass:[NSControl class]]) return nil;
    NSControl *c = (NSControl *)v;
    if (_right >= kInteger16 && _right <= kInteger64) return [NSExpression expressionForConstantValue:@(c.integerValue)];
    if (_right > kInteger64 && _right <= kFloat) return [NSExpression expressionForConstantValue:@(c.doubleValue)];
    return [NSExpression expressionForConstantValue:c.stringValue];
}
- (NSPredicate *)predicateWithSubpredicates:(NSArray<NSPredicate *> *)subpredicates {
    id first = chosen([self _bn_view:0]), operator= chosen([self _bn_view:1]);
    if (_compound) return first ? [[NSCompoundPredicate alloc] initWithType:[first unsignedIntegerValue] subpredicates:subpredicates ?: @[]] : nil;
    NSExpression *right = [self _bn_rightExpression];
    if (!first || !operator|| !right) return nil;
    return [NSComparisonPredicate predicateWithLeftExpression:first rightExpression:right modifier:_modifier
                                                         type:[operator unsignedIntegerValue] options:_options];
}
/* A "not" over one "or" is shown as None of what is in it. */
- (NSArray<NSPredicate *> *)displayableSubpredicatesOfPredicate:(NSPredicate *)p {
    if (![p isKindOfClass:[NSCompoundPredicate class]]) return nil;
    NSCompoundPredicate *c = (NSCompoundPredicate *)p, *only = c.subpredicates.count == 1 ? c.subpredicates[0] : nil;
    if (c.compoundPredicateType == NSNotPredicateType && [only isKindOfClass:[NSCompoundPredicate class]] &&
        only.compoundPredicateType == NSOrPredicateType)
        return only.subpredicates;
    return c.subpredicates;
}
@end

/* The expressions a nib's menus carry, which Interface Builder writes as
 * private subclasses; nil for another class. */
NSExpression *bn_nib_expression(NSString *name, NSCoder *c) {
    if ([name isEqualToString:@"NSSelfExpression"]) return [NSExpression expressionForEvaluatedObject];
    if ([name isEqualToString:@"NSConstantValueExpression"])
        return [NSExpression expressionForConstantValue:[c decodeObjectForKey:@"NSConstantValue"]];
    if ([name isEqualToString:@"NSKeyPathSpecifierExpression"]) {
        NSString *path = [c decodeObjectForKey:@"NSKeyPath"];
        return [path isKindOfClass:[NSString class]] ? [NSExpression expressionForKeyPath:path] : nil;
    }
    if (![name isEqualToString:@"NSKeyPathExpression"]) return nil;
    NSArray *arguments = [c decodeObjectForKey:@"NSArguments"];
    return [arguments isKindOfClass:[NSArray class]] ? arguments.firstObject : nil;
}
