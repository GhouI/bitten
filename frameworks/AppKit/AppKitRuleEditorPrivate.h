/* What NSPredicateEditor changes in the NSRuleEditor under it. */
#import <AppKit/AppKit.h>

@interface NSView (BittenDecoding)
- (nullable instancetype)initWithCoder:(NSCoder *)coder;
@end

/* A row, over the object the program sees. */
@interface BNRuleRow : NSObject {
  @public
    id object;                              /* of rowClass */
    __unsafe_unretained BNRuleRow *parent;
    NSMutableArray<BNRuleRow *> *children;
    NSRuleEditorRowType type;
    NSArray *criteria, *values;
    NSArray<NSView *> *views;               /* what is between the edge and its buttons */
    NSButton *remove, *add;
    NSPredicateEditorRowTemplate *made;     /* a predicate editor's */
}
@end

@interface NSRuleEditor (BittenRows)
- (NSMutableArray<BNRuleRow *> *)_bn_roots;
- (NSArray<BNRuleRow *> *)_bn_rows;
- (BNRuleRow *)_bn_rowAt:(NSInteger)i;
- (void)_bn_setCriteria:(NSArray *)criteria values:(NSArray *)values of:(BNRuleRow *)row;
/* After rows came or went, or one shows something else. */
- (void)_bn_changed:(BOOL)rows byUser:(BOOL)user;
- (NSPredicate *)_bn_compute;
- (void)_bn_showRows;
/* For subclasses: what a new row starts with, its views, its predicate. */
- (void)_bn_fill:(BNRuleRow *)row;
- (NSArray<NSView *> *)_bn_viewsFor:(BNRuleRow *)row;
- (NSPredicate *)_bn_predicateFor:(BNRuleRow *)row;
@end
