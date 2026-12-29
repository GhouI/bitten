/* bitten SDK: NSRuleEditor, NSPredicateEditor and its row templates. */
#ifndef BITTEN_APPKIT_RULE_EDITOR_H
#define BITTEN_APPKIT_RULE_EDITOR_H
#import <AppKit/AppKitCore.h>
#import <Foundation/NSPredicate.h>

#pragma clang assume_nonnull begin

@class NSRuleEditor;
typedef NS_ENUM(NSUInteger, NSRuleEditorNestingMode) {
    NSRuleEditorNestingModeSingle,
    NSRuleEditorNestingModeList,
    NSRuleEditorNestingModeCompound,
    NSRuleEditorNestingModeSimple,
};
typedef NS_ENUM(NSUInteger, NSRuleEditorRowType) { NSRuleEditorRowTypeSimple, NSRuleEditorRowTypeCompound };
typedef NSString *NSRuleEditorPredicatePartKey NS_TYPED_ENUM;
APPKIT_EXTERN NSRuleEditorPredicatePartKey const NSRuleEditorPredicateLeftExpression, NSRuleEditorPredicateRightExpression,
    NSRuleEditorPredicateComparisonModifier, NSRuleEditorPredicateOptions, NSRuleEditorPredicateOperatorType,
    NSRuleEditorPredicateCustomSelector, NSRuleEditorPredicateCompoundType;

@protocol NSRuleEditorDelegate <NSObject>
@required
- (NSInteger)ruleEditor:(NSRuleEditor *)editor numberOfChildrenForCriterion:(nullable id)criterion
            withRowType:(NSRuleEditorRowType)rowType;
- (id)ruleEditor:(NSRuleEditor *)editor child:(NSInteger)index forCriterion:(nullable id)criterion withRowType:(NSRuleEditorRowType)rowType;
- (id)ruleEditor:(NSRuleEditor *)editor displayValueForCriterion:(id)criterion inRow:(NSInteger)row;
@optional
- (nullable NSDictionary<NSRuleEditorPredicatePartKey, id> *)ruleEditor:(NSRuleEditor *)editor
                                             predicatePartsForCriterion:(id)criterion
                                                       withDisplayValue:(id)value
                                                                  inRow:(NSInteger)row;
- (void)ruleEditorRowsDidChange:(NSNotification *)notification;
@end

@interface NSRuleEditor : NSControl
@property (nullable, weak) id<NSRuleEditorDelegate> delegate;
@property NSRuleEditorNestingMode nestingMode;
@property CGFloat rowHeight;
@property (getter=isEditable) BOOL editable;
@property BOOL canRemoveAllRows;
@property (nullable, readonly, strong) NSPredicate *predicate;
- (void)reloadCriteria;
- (void)reloadPredicate;
- (nullable NSPredicate *)predicateForRow:(NSInteger)row;
@property (readonly) NSInteger numberOfRows;
- (NSIndexSet *)subrowIndexesForRow:(NSInteger)rowIndex;
- (NSArray *)criteriaForRow:(NSInteger)row;
- (NSArray *)displayValuesForRow:(NSInteger)row;
- (NSInteger)rowForDisplayValue:(id)displayValue;
- (NSRuleEditorRowType)rowTypeForRow:(NSInteger)rowIndex;
- (NSInteger)parentRowForRow:(NSInteger)rowIndex;
- (void)addRow:(nullable id)sender;
- (void)insertRowAtIndex:(NSInteger)rowIndex withType:(NSRuleEditorRowType)rowType asSubrowOfRow:(NSInteger)parentRow
                 animate:(BOOL)shouldAnimate;
- (void)setCriteria:(NSArray *)criteria andDisplayValues:(NSArray *)values forRowAtIndex:(NSInteger)rowIndex;
- (void)removeRowAtIndex:(NSInteger)rowIndex;
- (void)removeRowsAtIndexes:(NSIndexSet *)rowIndexes includeSubrows:(BOOL)includeSubrows;
@property (readonly, copy) NSIndexSet *selectedRowIndexes;
- (void)selectRowIndexes:(NSIndexSet *)indexes byExtendingSelection:(BOOL)extend;
@property Class rowClass;
@property (copy) NSString *rowTypeKeyPath, *subrowsKeyPath, *criteriaKeyPath, *displayValuesKeyPath;
@end

@interface NSPredicateEditorRowTemplate : NSObject <NSCoding, NSCopying>
- (double)matchForPredicate:(NSPredicate *)predicate;
@property (readonly, copy) NSArray<NSView *> *templateViews;
- (void)setPredicate:(NSPredicate *)predicate;
- (NSPredicate *)predicateWithSubpredicates:(nullable NSArray<NSPredicate *> *)subpredicates;
- (nullable NSArray<NSPredicate *> *)displayableSubpredicatesOfPredicate:(NSPredicate *)predicate;
- (instancetype)initWithLeftExpressions:(NSArray<NSExpression *> *)leftExpressions
                       rightExpressions:(NSArray<NSExpression *> *)rightExpressions
                               modifier:(NSComparisonPredicateModifier)modifier
                              operators:(NSArray<NSNumber *> *)operators
                                options:(NSUInteger)options;
- (instancetype)initWithLeftExpressions:(NSArray<NSExpression *> *)leftExpressions
           rightExpressionAttributeType:(NSUInteger)attributeType
                               modifier:(NSComparisonPredicateModifier)modifier
                              operators:(NSArray<NSNumber *> *)operators
                                options:(NSUInteger)options;
- (instancetype)initWithCompoundTypes:(NSArray<NSNumber *> *)compoundTypes;
@property (nullable, readonly, copy) NSArray<NSExpression *> *leftExpressions, *rightExpressions;
@property (readonly) NSUInteger rightExpressionAttributeType; /* an NSAttributeType */
@property (readonly) NSComparisonPredicateModifier modifier;
@property (nullable, readonly, copy) NSArray<NSNumber *> *operators, *compoundTypes;
@property (readonly) NSUInteger options;
@end

@interface NSPredicateEditor : NSRuleEditor
@property (copy) NSArray<NSPredicateEditorRowTemplate *> *rowTemplates;
@end

#pragma clang assume_nonnull end
#endif
