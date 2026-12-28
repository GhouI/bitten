/* Bindings and the controllers between a model and its views
 * (frameworks/AppKit/AppKitBindings.m). */
#ifndef BITTEN_APPKIT_BINDINGS_H
#define BITTEN_APPKIT_BINDINGS_H
#import <AppKit/AppKitCells.h>

#pragma clang assume_nonnull begin

@interface NSObject (NSKeyValueBindingCreation)
@property (readonly, copy) NSArray<NSString *> *exposedBindings;
- (void)bind:(NSString *)binding toObject:(id)observable withKeyPath:(NSString *)keyPath options:(nullable NSDictionary *)options;
- (void)unbind:(NSString *)binding;
- (nullable NSDictionary *)infoForBinding:(NSString *)binding;
@end

@interface NSController : NSObject
- (nullable instancetype)initWithCoder:(NSCoder *)coder;
- (void)objectDidBeginEditing:(id)editor;
- (void)objectDidEndEditing:(id)editor;
- (void)discardEditing;
- (BOOL)commitEditing;
@property (readonly, getter=isEditing) BOOL editing;
@end

@interface NSObjectController : NSController
- (instancetype)initWithContent:(nullable id)content;
@property (nullable, strong) id content;
@property (nullable, readonly, strong) id selection;
@property (readonly, copy) NSArray *selectedObjects;
@property BOOL automaticallyPreparesContent;
@property (null_unspecified) Class objectClass;
@property (getter=isEditable) BOOL editable;
@property (readonly) BOOL canAdd, canRemove;
- (void)prepareContent;
- (id)newObject;
- (void)addObject:(id)object;
- (void)removeObject:(id)object;
- (void)add:(nullable id)sender;
- (void)remove:(nullable id)sender;
@end

@interface NSArrayController : NSObjectController
@property (readonly, strong) id arrangedObjects;
@property (copy) NSArray *sortDescriptors;
@property (nullable, strong) id filterPredicate;
@property BOOL avoidsEmptySelection, preservesSelection, selectsInsertedObjects, clearsFilterPredicateOnInsertion,
    automaticallyRearrangesObjects, alwaysUsesMultipleValuesMarker;
@property (readonly, copy) NSIndexSet *selectionIndexes;
@property (readonly) NSUInteger selectionIndex;
@property (readonly) BOOL canInsert, canSelectNext, canSelectPrevious;
- (void)rearrangeObjects;
- (NSArray *)arrangeObjects:(NSArray *)objects;
- (BOOL)setSelectionIndexes:(NSIndexSet *)indexes;
- (BOOL)setSelectionIndex:(NSUInteger)index;
- (BOOL)addSelectionIndexes:(NSIndexSet *)indexes;
- (BOOL)removeSelectionIndexes:(NSIndexSet *)indexes;
- (BOOL)setSelectedObjects:(NSArray *)objects;
- (BOOL)addSelectedObjects:(NSArray *)objects;
- (BOOL)removeSelectedObjects:(NSArray *)objects;
- (void)insert:(nullable id)sender;
- (void)selectNext:(nullable id)sender;
- (void)selectPrevious:(nullable id)sender;
- (void)addObjects:(NSArray *)objects;
- (void)removeObjects:(NSArray *)objects;
- (void)insertObject:(id)object atArrangedObjectIndex:(NSUInteger)index;
- (void)insertObjects:(NSArray *)objects atArrangedObjectIndexes:(NSIndexSet *)indexes;
- (void)removeObjectAtArrangedObjectIndex:(NSUInteger)index;
- (void)removeObjectsAtArrangedObjectIndexes:(NSIndexSet *)indexes;
@end

@interface NSTreeNode : NSObject
+ (instancetype)treeNodeWithRepresentedObject:(nullable id)object;
- (instancetype)initWithRepresentedObject:(nullable id)object;
@property (nullable, readonly, strong) id representedObject;
@property (readonly, copy) NSIndexPath *indexPath;
@property (readonly, getter=isLeaf) BOOL leaf;
@property (nullable, readonly, copy) NSArray<NSTreeNode *> *childNodes;
@property (readonly, strong) NSMutableArray<NSTreeNode *> *mutableChildNodes;
@property (nullable, readonly, weak) NSTreeNode *parentNode;
- (nullable NSTreeNode *)descendantNodeAtIndexPath:(NSIndexPath *)path;
@end

@interface NSTreeController : NSObjectController
@property (readonly, strong) NSTreeNode *arrangedObjects;
@property (nullable, copy) NSString *childrenKeyPath, *countKeyPath, *leafKeyPath;
@property (copy) NSArray *sortDescriptors;
@property BOOL avoidsEmptySelection, preservesSelection, selectsInsertedObjects, alwaysUsesMultipleValuesMarker;
@property (readonly, copy) NSArray<NSIndexPath *> *selectionIndexPaths;
@property (nullable, readonly, copy) NSIndexPath *selectionIndexPath;
@property (readonly, copy) NSArray<NSTreeNode *> *selectedNodes;
- (void)rearrangeObjects;
- (BOOL)setSelectionIndexPaths:(NSArray<NSIndexPath *> *)paths;
- (BOOL)setSelectionIndexPath:(nullable NSIndexPath *)path;
- (void)addChild:(nullable id)sender;
- (void)insertObject:(nullable id)object atArrangedObjectIndexPath:(NSIndexPath *)path;
- (void)insertObjects:(NSArray *)objects atArrangedObjectIndexPaths:(NSArray<NSIndexPath *> *)paths;
- (void)removeObjectAtArrangedObjectIndexPath:(NSIndexPath *)path;
- (void)removeObjectsAtArrangedObjectIndexPaths:(NSArray<NSIndexPath *> *)paths;
- (void)moveNode:(NSTreeNode *)node toIndexPath:(NSIndexPath *)path;
- (void)moveNodes:(NSArray<NSTreeNode *> *)nodes toIndexPath:(NSIndexPath *)path;
@end

#pragma clang assume_nonnull end
#endif
