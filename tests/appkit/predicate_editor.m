/* Rule editors ask their delegate what a row may be; predicate editors turn
 * rows of templates into a predicate and back. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

/* name | weight, then is | contains for a name and "over" for a weight, then a field */
@interface Rules : NSObject <NSRuleEditorDelegate>
@property int changes, actions;
@end
@implementation Rules
- (NSArray *)under:(NSString *)c row:(NSRuleEditorRowType)type {
    if (type == NSRuleEditorRowTypeCompound) return c ? @[] : @[ @"all", @"any" ];
    if (!c) return @[ @"name", @"weight" ];
    if ([c isEqual:@"name"]) return @[ @"is", @"contains" ];
    if ([c isEqual:@"weight"]) return @[ @"over" ];
    return [c isEqual:@"value"] ? @[] : @[ @"value" ];
}
- (NSInteger)ruleEditor:(NSRuleEditor *)e numberOfChildrenForCriterion:(id)c withRowType:(NSRuleEditorRowType)t {
    return (NSInteger)[self under:c row:t].count;
}
- (id)ruleEditor:(NSRuleEditor *)e child:(NSInteger)i forCriterion:(id)c withRowType:(NSRuleEditorRowType)t { return [self under:c row:t][(NSUInteger)i]; }
- (id)ruleEditor:(NSRuleEditor *)e displayValueForCriterion:(id)c inRow:(NSInteger)row {
    if (![c isEqual:@"value"]) return [c uppercaseString];
    NSTextField *f = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 80, 19)];
    f.stringValue = @"7";
    return f;
}
- (NSDictionary *)ruleEditor:(NSRuleEditor *)e predicatePartsForCriterion:(id)c withDisplayValue:(id)v inRow:(NSInteger)row {
    if ([c isEqual:@"all"]) return @{NSRuleEditorPredicateCompoundType : @(NSAndPredicateType)};
    if ([c isEqual:@"any"]) return @{NSRuleEditorPredicateCompoundType : @(NSOrPredicateType)};
    if ([c isEqual:@"value"]) return @{NSRuleEditorPredicateRightExpression : [NSExpression expressionForConstantValue:[v stringValue]]};
    if ([c isEqual:@"is"]) return @{NSRuleEditorPredicateOperatorType : @(NSEqualToPredicateOperatorType)};
    if ([c isEqual:@"contains"]) return @{NSRuleEditorPredicateOperatorType : @(NSContainsPredicateOperatorType)};
    if ([c isEqual:@"over"]) return @{NSRuleEditorPredicateOperatorType : @(NSGreaterThanPredicateOperatorType)};
    return @{NSRuleEditorPredicateLeftExpression : [NSExpression expressionForKeyPath:c]};
}
- (void)ruleEditorRowsDidChange:(NSNotification *)n { self.changes++; }
- (void)edited:(id)sender { self.actions++; }
@end

static NSPopUpButton *menu(NSView *in, NSString *title) {
    for (NSView *v in in.subviews)
        if ([v isKindOfClass:[NSPopUpButton class]] && [((NSPopUpButton *)v).itemTitles containsObject:title]) return (NSPopUpButton *)v;
    return nil;
}
static void pick(NSPopUpButton *p, NSString *title) {
    CHECK(p);
    [p selectItemWithTitle:title];
    [p sendAction:p.action to:p.target];
}

static void test_rules(void) {
    Rules *d = [Rules new];
    NSRuleEditor *e = [[NSRuleEditor alloc] initWithFrame:NSMakeRect(0, 0, 500, 200)];
    e.delegate = d;
    e.target = d;
    e.action = @selector(edited:);
    CHECK(e.numberOfRows == 0 && !e.predicate && e.rowHeight == 25 && e.isEditable && e.nestingMode == NSRuleEditorNestingModeCompound);
    [e addRow:nil];
    CHECK(e.numberOfRows == 1 && [e rowTypeForRow:0] == NSRuleEditorRowTypeCompound && [e parentRowForRow:0] == -1);
    [e addRow:nil];
    CHECK(e.numberOfRows == 2 && [e parentRowForRow:1] == 0 && d.changes == 2 && [[e subrowIndexesForRow:0] containsIndex:1]);
    CHECK([[e criteriaForRow:1] isEqual:(@[ @"name", @"is", @"value" ])] && [[e displayValuesForRow:1][1] isEqual:@"IS"]);
    CHECK([e.predicate isEqual:[NSPredicate predicateWithFormat:@"name == '7'"]] ||
          [[(NSCompoundPredicate *)e.predicate subpredicates][0] isEqual:[NSPredicate predicateWithFormat:@"name == '7'"]]);

    pick(menu(e, @"WEIGHT"), @"WEIGHT");
    CHECK(d.actions == 1 && [[e criteriaForRow:1] isEqual:(@[ @"weight", @"over", @"value" ])]);
    CHECK([[[e predicateForRow:1] predicateFormat] isEqualToString:@"weight > \"7\""]);
    pick(menu(e, @"ANY"), @"ANY");
    CHECK([(NSCompoundPredicate *)e.predicate compoundPredicateType] == NSOrPredicateType);

    [e insertRowAtIndex:1 withType:NSRuleEditorRowTypeCompound asSubrowOfRow:0 animate:NO];
    [e insertRowAtIndex:2 withType:NSRuleEditorRowTypeSimple asSubrowOfRow:1 animate:NO];
    CHECK(e.numberOfRows == 4 && [e parentRowForRow:2] == 1 && [e parentRowForRow:3] == 0);
    [e removeRowAtIndex:1]; /* its row moves up */
    CHECK(e.numberOfRows == 3 && [e parentRowForRow:1] == 0 && [[e criteriaForRow:1][0] isEqual:@"name"] && [[e criteriaForRow:2][0] isEqual:@"weight"]);
    [e selectRowIndexes:[NSIndexSet indexSetWithIndex:1] byExtendingSelection:NO];
    CHECK([e.selectedRowIndexes isEqual:[NSIndexSet indexSetWithIndex:1]]);
    [e removeRowsAtIndexes:[NSIndexSet indexSetWithIndex:0] includeSubrows:YES];
    CHECK(e.numberOfRows == 0 && !e.predicate && e.subviews.count == 0);
    BOOL threw = NO;
    @try { [e removeRowAtIndex:3]; } @catch (NSException *x) { threw = [x.name isEqual:NSRangeException]; }
    CHECK(threw);
}

static void test_predicates(void) {
    NSArray *keys = @[ [NSExpression expressionForKeyPath:@"title"], [NSExpression expressionForKeyPath:@"artist"] ];
    NSPredicateEditorRowTemplate *text = [[NSPredicateEditorRowTemplate alloc]
        initWithLeftExpressions:keys rightExpressionAttributeType:700 modifier:NSDirectPredicateModifier
                      operators:@[ @(NSContainsPredicateOperatorType), @(NSEqualToPredicateOperatorType) ] options:NSCaseInsensitivePredicateOption];
    NSPredicateEditorRowTemplate *year = [[NSPredicateEditorRowTemplate alloc]
        initWithLeftExpressions:@[ [NSExpression expressionForKeyPath:@"year"] ] rightExpressionAttributeType:200
                       modifier:NSDirectPredicateModifier operators:@[ @(NSLessThanPredicateOperatorType) ] options:0];
    NSPredicateEditorRowTemplate *kind = [[NSPredicateEditorRowTemplate alloc]
        initWithLeftExpressions:@[ [NSExpression expressionForKeyPath:@"kind"] ]
               rightExpressions:@[ [NSExpression expressionForConstantValue:@"song"], [NSExpression expressionForConstantValue:@"film"] ]
                       modifier:NSDirectPredicateModifier operators:@[ @(NSEqualToPredicateOperatorType) ] options:0];
    NSPredicateEditorRowTemplate *group = [[NSPredicateEditorRowTemplate alloc]
        initWithCompoundTypes:@[ @(NSAndPredicateType), @(NSOrPredicateType), @(NSNotPredicateType) ]];
    CHECK(text.templateViews.count == 3 && [text.leftExpressions isEqual:keys] && text.rightExpressionAttributeType == 700 && !text.compoundTypes);
    CHECK([group.compoundTypes count] == 3 && !group.leftExpressions && [kind.rightExpressions count] == 2);
    CHECK([year matchForPredicate:[NSPredicate predicateWithFormat:@"year < 1999"]] == 1 && [year matchForPredicate:[NSPredicate predicateWithFormat:@"year > 1999"]] == 0);

    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 500, 60)];
    NSPredicateEditor *e = [[NSPredicateEditor alloc] initWithFrame:NSMakeRect(0, 0, 500, 60)];
    scroll.documentView = e;
    e.rowTemplates = @[ group, text, year, kind ];
    NSPredicate *p = [NSPredicate predicateWithFormat:@"artist CONTAINS[c] 'bach' AND (year < 1750 OR kind == 'film')"];
    e.objectValue = p;
    CHECK(e.numberOfRows == 5 && [e rowTypeForRow:2] == NSRuleEditorRowTypeCompound && [e parentRowForRow:4] == 2);
    CHECK([[e.objectValue predicateFormat] isEqualToString:p.predicateFormat] && [e.predicate isEqual:p]);
    CHECK(e.frame.size.height == 5 * 25);
    NSDictionary *hit = @{@"artist" : @"J. S. Bach", @"year" : @1720, @"kind" : @"song"};
    CHECK([e.predicate evaluateWithObject:hit]);

    /* one comparison is shown under "All" */
    e.objectValue = [NSPredicate predicateWithFormat:@"year < 5"];
    CHECK(e.numberOfRows == 2 && [e.predicate.predicateFormat isEqualToString:@"year < 5"]);
    /* another template's item in the first menu brings its other views */
    pick(menu(e, @"artist"), @"artist");
    CHECK(menu(e, @"contains"));
    CHECK([e.predicate.predicateFormat isEqualToString:@"artist CONTAINS[c] \"\""]);
    pick(menu(e, @"None"), @"None");
    CHECK([(NSCompoundPredicate *)e.predicate compoundPredicateType] == NSNotPredicateType);
    /* what no template can show stays what it was */
    NSPredicate *odd = [NSPredicate predicateWithFormat:@"colour == 'red'"];
    e.rowTemplates = @[ text ];
    e.objectValue = odd;
    CHECK(e.numberOfRows == 0 && [e.objectValue isEqual:odd]);
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        test_rules();
        test_predicates();
    }
    puts("predicate editor ok");
    return 0;
}
