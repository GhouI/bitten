/* bitten SDK: NSCollectionView, its items and its layouts. */
#ifndef BITTEN_APPKIT_COLLECTION_H
#define BITTEN_APPKIT_COLLECTION_H
#import <AppKit/AppKitCore.h>

#pragma clang assume_nonnull begin

@class NSCollectionView, NSCollectionViewItem, NSCollectionViewLayout, NSCollectionViewLayoutAttributes;
typedef NSString *NSCollectionViewSupplementaryElementKind;
APPKIT_EXTERN NSCollectionViewSupplementaryElementKind const NSCollectionElementKindSectionHeader, NSCollectionElementKindSectionFooter;

typedef NS_ENUM(NSInteger, NSCollectionViewItemHighlightState) {
    NSCollectionViewItemHighlightNone = 0,
    NSCollectionViewItemHighlightForSelection,
    NSCollectionViewItemHighlightForDeselection,
    NSCollectionViewItemHighlightAsDropTarget,
};
typedef NS_ENUM(NSInteger, NSCollectionViewScrollDirection) {
    NSCollectionViewScrollDirectionVertical,
    NSCollectionViewScrollDirectionHorizontal,
};
typedef NS_ENUM(NSInteger, NSCollectionElementCategory) {
    NSCollectionElementCategoryItem,
    NSCollectionElementCategorySupplementaryView,
    NSCollectionElementCategoryDecorationView,
    NSCollectionElementCategoryInterItemGap,
};
typedef NS_OPTIONS(NSUInteger, NSCollectionViewScrollPosition) {
    NSCollectionViewScrollPositionNone = 0,
    NSCollectionViewScrollPositionTop = 1 << 0,
    NSCollectionViewScrollPositionCenteredVertically = 1 << 1,
    NSCollectionViewScrollPositionBottom = 1 << 2,
    NSCollectionViewScrollPositionLeft = 1 << 3,
    NSCollectionViewScrollPositionCenteredHorizontally = 1 << 4,
    NSCollectionViewScrollPositionRight = 1 << 5,
    NSCollectionViewScrollPositionLeadingEdge = 1 << 6,
    NSCollectionViewScrollPositionTrailingEdge = 1 << 7,
    NSCollectionViewScrollPositionNearestVerticalEdge = 1 << 8,
    NSCollectionViewScrollPositionNearestHorizontalEdge = 1 << 9,
};

@interface NSIndexPath (NSCollectionViewAdditions)
+ (NSIndexPath *)indexPathForItem:(NSInteger)item inSection:(NSInteger)section;
@property (readonly) NSInteger item;
@property (readonly) NSInteger section;
@end

@protocol NSCollectionViewElement <NSObject>
@optional
- (void)prepareForReuse;
- (void)applyLayoutAttributes:(NSCollectionViewLayoutAttributes *)layoutAttributes;
@end

@interface NSCollectionViewItem : NSViewController <NSCopying, NSCollectionViewElement>
@property (nullable, readonly, weak) NSCollectionView *collectionView;
@property (getter=isSelected) BOOL selected;
@property NSCollectionViewItemHighlightState highlightState;
@property (nullable, assign) NSImageView *imageView;
@property (nullable, assign) NSTextField *textField;
@end

@protocol NSCollectionViewDataSource <NSObject>
@required
- (NSInteger)collectionView:(NSCollectionView *)collectionView numberOfItemsInSection:(NSInteger)section;
- (NSCollectionViewItem *)collectionView:(NSCollectionView *)collectionView
     itemForRepresentedObjectAtIndexPath:(NSIndexPath *)indexPath;
@optional
- (NSInteger)numberOfSectionsInCollectionView:(NSCollectionView *)collectionView;
- (NSView *)collectionView:(NSCollectionView *)collectionView
    viewForSupplementaryElementOfKind:(NSCollectionViewSupplementaryElementKind)kind
                          atIndexPath:(NSIndexPath *)indexPath;
@end

@protocol NSCollectionViewDelegate <NSObject>
@optional
- (NSSet<NSIndexPath *> *)collectionView:(NSCollectionView *)collectionView
             shouldSelectItemsAtIndexPaths:(NSSet<NSIndexPath *> *)indexPaths;
- (NSSet<NSIndexPath *> *)collectionView:(NSCollectionView *)collectionView
           shouldDeselectItemsAtIndexPaths:(NSSet<NSIndexPath *> *)indexPaths;
- (void)collectionView:(NSCollectionView *)collectionView didSelectItemsAtIndexPaths:(NSSet<NSIndexPath *> *)indexPaths;
- (void)collectionView:(NSCollectionView *)collectionView didDeselectItemsAtIndexPaths:(NSSet<NSIndexPath *> *)indexPaths;
- (void)collectionView:(NSCollectionView *)collectionView willDisplayItem:(NSCollectionViewItem *)item
    forRepresentedObjectAtIndexPath:(NSIndexPath *)indexPath;
- (void)collectionView:(NSCollectionView *)collectionView didEndDisplayingItem:(NSCollectionViewItem *)item
    forRepresentedObjectAtIndexPath:(NSIndexPath *)indexPath;
@end

@interface NSCollectionView : NSView
@property (nullable, weak) id<NSCollectionViewDataSource> dataSource;
@property (nullable, weak) id<NSCollectionViewDelegate> delegate;
@property (nullable, strong) __kindof NSCollectionViewLayout *collectionViewLayout;
@property (null_resettable, copy) NSArray<NSColor *> *backgroundColors;
@property (nullable, strong) NSView *backgroundView;
@property (getter=isSelectable) BOOL selectable;
@property BOOL allowsEmptySelection, allowsMultipleSelection;
@property (readonly, getter=isFirstResponder) BOOL firstResponder;
@property (copy) NSIndexSet *selectionIndexes;
@property (copy) NSSet<NSIndexPath *> *selectionIndexPaths;
- (void)selectItemsAtIndexPaths:(NSSet<NSIndexPath *> *)indexPaths scrollPosition:(NSCollectionViewScrollPosition)scrollPosition;
- (void)deselectItemsAtIndexPaths:(NSSet<NSIndexPath *> *)indexPaths;
- (void)selectAll:(nullable id)sender;
- (void)deselectAll:(nullable id)sender;
- (void)reloadData;
- (void)registerClass:(nullable Class)itemClass forItemWithIdentifier:(NSString *)identifier;
- (void)registerNib:(nullable NSNib *)nib forItemWithIdentifier:(NSString *)identifier;
- (void)registerClass:(nullable Class)viewClass
    forSupplementaryViewOfKind:(NSCollectionViewSupplementaryElementKind)kind
                withIdentifier:(NSString *)identifier;
- (void)registerNib:(nullable NSNib *)nib
    forSupplementaryViewOfKind:(NSCollectionViewSupplementaryElementKind)kind
                withIdentifier:(NSString *)identifier;
- (__kindof NSCollectionViewItem *)makeItemWithIdentifier:(NSString *)identifier forIndexPath:(NSIndexPath *)indexPath;
- (__kindof NSView *)makeSupplementaryViewOfKind:(NSCollectionViewSupplementaryElementKind)elementKind
                                  withIdentifier:(NSString *)identifier
                                    forIndexPath:(NSIndexPath *)indexPath;
@property (readonly) NSInteger numberOfSections;
- (NSInteger)numberOfItemsInSection:(NSInteger)section;
- (nullable NSCollectionViewItem *)itemAtIndex:(NSUInteger)index;
- (nullable NSCollectionViewItem *)itemAtIndexPath:(NSIndexPath *)indexPath;
- (NSArray<NSCollectionViewItem *> *)visibleItems;
- (NSSet<NSIndexPath *> *)indexPathsForVisibleItems;
- (nullable NSIndexPath *)indexPathForItem:(NSCollectionViewItem *)item;
- (nullable NSIndexPath *)indexPathForItemAtPoint:(NSPoint)point;
- (NSRect)frameForItemAtIndex:(NSUInteger)index;
- (nullable NSCollectionViewLayoutAttributes *)layoutAttributesForItemAtIndexPath:(NSIndexPath *)indexPath;
- (nullable NSCollectionViewLayoutAttributes *)
    layoutAttributesForSupplementaryElementOfKind:(NSCollectionViewSupplementaryElementKind)kind
                                      atIndexPath:(NSIndexPath *)indexPath;
- (nullable NSView *)supplementaryViewForElementKind:(NSCollectionViewSupplementaryElementKind)elementKind
                                         atIndexPath:(NSIndexPath *)indexPath;
- (void)insertSections:(NSIndexSet *)sections;
- (void)deleteSections:(NSIndexSet *)sections;
- (void)reloadSections:(NSIndexSet *)sections;
- (void)insertItemsAtIndexPaths:(NSSet<NSIndexPath *> *)indexPaths;
- (void)deleteItemsAtIndexPaths:(NSSet<NSIndexPath *> *)indexPaths;
- (void)reloadItemsAtIndexPaths:(NSSet<NSIndexPath *> *)indexPaths;
- (void)moveItemAtIndexPath:(NSIndexPath *)indexPath toIndexPath:(NSIndexPath *)newIndexPath;
- (void)performBatchUpdates:(void (^_Nullable NS_NOESCAPE)(void))updates
          completionHandler:(void (^_Nullable)(BOOL finished))completionHandler;
- (void)scrollToItemsAtIndexPaths:(NSSet<NSIndexPath *> *)indexPaths scrollPosition:(NSCollectionViewScrollPosition)scrollPosition;
@end

@interface NSCollectionViewLayoutAttributes : NSObject <NSCopying>
@property NSRect frame;
@property NSSize size;
@property CGFloat alpha;
@property NSInteger zIndex;
@property (getter=isHidden) BOOL hidden;
@property (nullable, strong) NSIndexPath *indexPath;
@property (readonly) NSCollectionElementCategory representedElementCategory;
@property (nullable, readonly) NSString *representedElementKind;
+ (instancetype)layoutAttributesForItemWithIndexPath:(NSIndexPath *)indexPath;
+ (instancetype)layoutAttributesForSupplementaryViewOfKind:(NSCollectionViewSupplementaryElementKind)elementKind
                                             withIndexPath:(NSIndexPath *)indexPath;
@end

@interface NSCollectionViewLayout : NSObject
@property (nullable, readonly, weak) NSCollectionView *collectionView;
@property (class, readonly) Class layoutAttributesClass;
- (void)invalidateLayout;
- (void)prepareLayout;
@property (readonly) NSSize collectionViewContentSize;
- (NSArray<__kindof NSCollectionViewLayoutAttributes *> *)layoutAttributesForElementsInRect:(NSRect)rect;
- (nullable NSCollectionViewLayoutAttributes *)layoutAttributesForItemAtIndexPath:(NSIndexPath *)indexPath;
- (nullable NSCollectionViewLayoutAttributes *)
    layoutAttributesForSupplementaryViewOfKind:(NSCollectionViewSupplementaryElementKind)elementKind
                                   atIndexPath:(NSIndexPath *)indexPath;
- (BOOL)shouldInvalidateLayoutForBoundsChange:(NSRect)newBounds;
@end

@interface NSCollectionViewFlowLayout : NSCollectionViewLayout
@property (nonatomic) CGFloat minimumLineSpacing, minimumInteritemSpacing;
@property (nonatomic) NSSize itemSize, estimatedItemSize;
@property (nonatomic) NSCollectionViewScrollDirection scrollDirection;
@property (nonatomic) NSSize headerReferenceSize, footerReferenceSize;
@property (nonatomic) NSEdgeInsets sectionInset;
@end

@protocol NSCollectionViewDelegateFlowLayout <NSCollectionViewDelegate>
@optional
- (NSSize)collectionView:(NSCollectionView *)collectionView layout:(NSCollectionViewLayout *)layout
    sizeForItemAtIndexPath:(NSIndexPath *)indexPath;
- (NSEdgeInsets)collectionView:(NSCollectionView *)collectionView layout:(NSCollectionViewLayout *)layout
        insetForSectionAtIndex:(NSInteger)section;
- (CGFloat)collectionView:(NSCollectionView *)collectionView layout:(NSCollectionViewLayout *)layout
    minimumLineSpacingForSectionAtIndex:(NSInteger)section;
- (CGFloat)collectionView:(NSCollectionView *)collectionView layout:(NSCollectionViewLayout *)layout
    minimumInteritemSpacingForSectionAtIndex:(NSInteger)section;
- (NSSize)collectionView:(NSCollectionView *)collectionView layout:(NSCollectionViewLayout *)layout
    referenceSizeForHeaderInSection:(NSInteger)section;
- (NSSize)collectionView:(NSCollectionView *)collectionView layout:(NSCollectionViewLayout *)layout
    referenceSizeForFooterInSection:(NSInteger)section;
@end

#pragma clang assume_nonnull end
#endif
