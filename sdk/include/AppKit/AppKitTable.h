/* Tables: NSTableView and NSOutlineView with their columns, rows, cells
 * and headers (frameworks/AppKit/AppKitTable.m). */
#ifndef BITTEN_APPKIT_TABLE_H
#define BITTEN_APPKIT_TABLE_H
#import <AppKit/AppKitCells.h>

#pragma clang assume_nonnull begin

@class NSTableView, NSOutlineView, NSTableRowView, NSTableHeaderView, NSNib;

typedef NS_ENUM(NSUInteger, NSTableViewDropOperation) { NSTableViewDropOn, NSTableViewDropAbove };
typedef NS_OPTIONS(NSUInteger, NSTableColumnResizingOptions) {
    NSTableColumnNoResizing = 0, NSTableColumnAutoresizingMask = 1, NSTableColumnUserResizingMask = 2,
};
typedef NS_ENUM(NSUInteger, NSTableViewColumnAutoresizingStyle) {
    NSTableViewNoColumnAutoresizing = 0, NSTableViewUniformColumnAutoresizingStyle, NSTableViewSequentialColumnAutoresizingStyle,
    NSTableViewReverseSequentialColumnAutoresizingStyle, NSTableViewLastColumnOnlyAutoresizingStyle,
    NSTableViewFirstColumnOnlyAutoresizingStyle,
};
typedef NS_OPTIONS(NSUInteger, NSTableViewGridLineStyle) {
    NSTableViewGridNone = 0, NSTableViewSolidVerticalGridLineMask = 1, NSTableViewSolidHorizontalGridLineMask = 2,
    NSTableViewDashedHorizontalGridLineMask = 8,
};
typedef NS_ENUM(NSInteger, NSTableViewSelectionHighlightStyle) {
    NSTableViewSelectionHighlightStyleNone = -1, NSTableViewSelectionHighlightStyleRegular = 0,
    NSTableViewSelectionHighlightStyleSourceList = 1,
};
typedef NS_ENUM(NSInteger, NSTableViewStyle) {
    NSTableViewStyleAutomatic, NSTableViewStyleFullWidth, NSTableViewStyleInset, NSTableViewStyleSourceList, NSTableViewStylePlain,
};
typedef NS_OPTIONS(NSUInteger, NSTableViewAnimationOptions) {
    NSTableViewAnimationEffectNone = 0, NSTableViewAnimationEffectFade = 1, NSTableViewAnimationEffectGap = 2,
    NSTableViewAnimationSlideUp = 0x10, NSTableViewAnimationSlideDown = 0x20, NSTableViewAnimationSlideLeft = 0x30,
    NSTableViewAnimationSlideRight = 0x40,
};
enum { NSOutlineViewDropOnItemIndex = -1 };

@interface NSTableColumn : NSObject
- (instancetype)initWithIdentifier:(NSString *)identifier;
@property (copy) NSString *identifier, *title;
@property (nullable, copy) NSString *headerToolTip;
@property (nullable, weak) NSTableView *tableView;
@property CGFloat width, minWidth, maxWidth;
@property NSUInteger resizingMask;
@property (getter=isHidden) BOOL hidden;
@property (getter=isEditable) BOOL editable;
@property (nullable, strong) id sortDescriptorPrototype;
@property (null_resettable, strong) id headerCell, dataCell;
- (id)dataCellForRow:(NSInteger)row;
- (void)sizeToFit;
@end

@interface NSTableHeaderCell : NSTextFieldCell
- (void)drawSortIndicatorWithFrame:(NSRect)cellFrame inView:(NSView *)view ascending:(BOOL)ascending priority:(NSInteger)priority;
- (NSRect)sortIndicatorRectForBounds:(NSRect)rect;
@end

@interface NSTableHeaderView : NSView
@property (nullable, weak) NSTableView *tableView;
@property (readonly) NSInteger draggedColumn, resizedColumn;
@property (readonly) CGFloat draggedDistance;
- (NSRect)headerRectOfColumn:(NSInteger)column;
- (NSInteger)columnAtPoint:(NSPoint)point;
@end

@interface NSTableCellView : NSView
@property (nullable, weak) NSTextField *textField;
@property (nullable, weak) NSImageView *imageView;
@property (nullable, strong) id objectValue;
@property NSInteger backgroundStyle, rowSizeStyle;
@property (readonly, copy) NSArray *draggingImageComponents;
@end

@interface NSTableRowView : NSView
@property NSInteger selectionHighlightStyle, draggingDestinationFeedbackStyle;
@property (getter=isEmphasized) BOOL emphasized;
@property (getter=isGroupRowStyle) BOOL groupRowStyle;
@property (getter=isSelected) BOOL selected;
@property (getter=isPreviousRowSelected) BOOL previousRowSelected;
@property (getter=isNextRowSelected) BOOL nextRowSelected;
@property (getter=isFloating) BOOL floating;
@property (getter=isTargetForDropOperation) BOOL targetForDropOperation;
@property CGFloat indentationForDropOperation;
@property (readonly) NSInteger interiorBackgroundStyle, numberOfColumns;
@property (copy) NSColor *backgroundColor;
- (void)drawBackgroundInRect:(NSRect)dirtyRect;
- (void)drawSelectionInRect:(NSRect)dirtyRect;
- (void)drawSeparatorInRect:(NSRect)dirtyRect;
- (void)drawDraggingDestinationFeedbackInRect:(NSRect)dirtyRect;
- (nullable NSView *)viewAtColumn:(NSInteger)column;
@end

@interface NSTableView : NSControl
@property (nullable, weak) id dataSource, delegate;
@property (nullable, strong) NSTableHeaderView *headerView;
@property (nullable, strong) NSView *cornerView;
@property BOOL allowsColumnReordering, allowsColumnResizing, allowsMultipleSelection, allowsEmptySelection, allowsColumnSelection,
    allowsTypeSelect, usesAlternatingRowBackgroundColors, floatsGroupRows, usesAutomaticRowHeights, usesStaticContents,
    autosaveTableColumns, verticalMotionCanBeginDrag, rowActionsVisible;
@property NSInteger columnAutoresizingStyle, selectionHighlightStyle, style, rowSizeStyle, draggingDestinationFeedbackStyle;
@property (readonly) NSInteger effectiveStyle, effectiveRowSizeStyle;
@property NSUInteger gridStyleMask;
@property NSSize intercellSpacing;
@property (copy) NSColor *backgroundColor, *gridColor;
@property CGFloat rowHeight;
@property (nullable) SEL doubleAction;
@property (copy) NSArray *sortDescriptors;
@property (nullable, copy) NSString *autosaveName;
@property (nullable, weak) NSTableColumn *highlightedTableColumn;
@property (readonly, copy) NSArray<NSTableColumn *> *tableColumns;
@property (readonly) NSInteger numberOfColumns, numberOfRows, selectedRow, selectedColumn, numberOfSelectedRows, numberOfSelectedColumns,
    clickedRow, clickedColumn, editedRow, editedColumn;
@property (readonly, copy) NSIndexSet *selectedRowIndexes, *selectedColumnIndexes, *hiddenRowIndexes;
@property (nullable, readonly, copy) NSDictionary<NSString *, NSNib *> *registeredNibsByIdentifier;

- (void)addTableColumn:(NSTableColumn *)column;
- (void)removeTableColumn:(NSTableColumn *)column;
- (void)moveColumn:(NSInteger)from toColumn:(NSInteger)to;
- (NSInteger)columnWithIdentifier:(NSString *)identifier;
- (nullable NSTableColumn *)tableColumnWithIdentifier:(NSString *)identifier;
- (void)tile;
- (void)sizeToFit;
- (void)sizeLastColumnToFit;
- (void)scrollRowToVisible:(NSInteger)row;
- (void)scrollColumnToVisible:(NSInteger)column;
- (void)reloadData;
- (void)noteNumberOfRowsChanged;
- (void)reloadDataForRowIndexes:(NSIndexSet *)rows columnIndexes:(NSIndexSet *)columns;
- (void)noteHeightOfRowsWithIndexesChanged:(NSIndexSet *)rows;
- (void)setIndicatorImage:(nullable NSImage *)image inTableColumn:(NSTableColumn *)column;
- (nullable NSImage *)indicatorImageInTableColumn:(NSTableColumn *)column;

- (void)selectColumnIndexes:(NSIndexSet *)indexes byExtendingSelection:(BOOL)extend;
- (void)selectRowIndexes:(NSIndexSet *)indexes byExtendingSelection:(BOOL)extend;
- (void)deselectColumn:(NSInteger)column;
- (void)deselectRow:(NSInteger)row;
- (BOOL)isColumnSelected:(NSInteger)column;
- (BOOL)isRowSelected:(NSInteger)row;
- (void)selectAll:(nullable id)sender;
- (void)deselectAll:(nullable id)sender;

- (NSRect)rectOfColumn:(NSInteger)column;
- (NSRect)rectOfRow:(NSInteger)row;
- (NSIndexSet *)columnIndexesInRect:(NSRect)rect;
- (NSRange)rowsInRect:(NSRect)rect;
- (NSInteger)columnAtPoint:(NSPoint)point;
- (NSInteger)rowAtPoint:(NSPoint)point;
- (NSRect)frameOfCellAtColumn:(NSInteger)column row:(NSInteger)row;

- (nullable NSCell *)preparedCellAtColumn:(NSInteger)column row:(NSInteger)row;
- (void)editColumn:(NSInteger)column row:(NSInteger)row withEvent:(nullable NSEvent *)event select:(BOOL)select;
- (void)drawRow:(NSInteger)row clipRect:(NSRect)clipRect;
- (void)highlightSelectionInClipRect:(NSRect)clipRect;
- (void)drawGridInClipRect:(NSRect)clipRect;
- (void)drawBackgroundInClipRect:(NSRect)clipRect;

- (nullable NSView *)viewAtColumn:(NSInteger)column row:(NSInteger)row makeIfNecessary:(BOOL)make;
- (nullable NSTableRowView *)rowViewAtRow:(NSInteger)row makeIfNecessary:(BOOL)make;
- (NSInteger)rowForView:(NSView *)view;
- (NSInteger)columnForView:(NSView *)view;
- (nullable NSView *)makeViewWithIdentifier:(NSString *)identifier owner:(nullable id)owner;
- (void)registerNib:(nullable NSNib *)nib forIdentifier:(NSString *)identifier;
- (void)enumerateAvailableRowViewsUsingBlock:(void(NS_NOESCAPE ^)(NSTableRowView *rowView, NSInteger row))handler;

- (void)beginUpdates;
- (void)endUpdates;
- (void)insertRowsAtIndexes:(NSIndexSet *)indexes withAnimation:(NSUInteger)animation;
- (void)removeRowsAtIndexes:(NSIndexSet *)indexes withAnimation:(NSUInteger)animation;
- (void)moveRowAtIndex:(NSInteger)from toIndex:(NSInteger)to;
- (void)hideRowsAtIndexes:(NSIndexSet *)indexes withAnimation:(NSUInteger)animation;
- (void)unhideRowsAtIndexes:(NSIndexSet *)indexes withAnimation:(NSUInteger)animation;

- (void)setDropRow:(NSInteger)row dropOperation:(NSUInteger)operation;
- (BOOL)canDragRowsWithIndexes:(NSIndexSet *)rows atPoint:(NSPoint)point;
@end

@interface NSOutlineView : NSTableView
@property (nullable, weak) id outlineTableColumn;
@property CGFloat indentationPerLevel;
@property BOOL indentationMarkerFollowsCell, autoresizesOutlineColumn, autosaveExpandedItems, stronglyReferencesItems;
- (BOOL)isExpandable:(nullable id)item;
- (BOOL)isItemExpanded:(nullable id)item;
- (void)expandItem:(nullable id)item;
- (void)expandItem:(nullable id)item expandChildren:(BOOL)children;
- (void)collapseItem:(nullable id)item;
- (void)collapseItem:(nullable id)item collapseChildren:(BOOL)children;
- (void)reloadItem:(nullable id)item;
- (void)reloadItem:(nullable id)item reloadChildren:(BOOL)children;
- (nullable id)itemAtRow:(NSInteger)row;
- (NSInteger)rowForItem:(nullable id)item;
- (NSInteger)levelForItem:(nullable id)item;
- (NSInteger)levelForRow:(NSInteger)row;
- (nullable id)parentForItem:(nullable id)item;
- (NSInteger)childIndexForItem:(id)item;
- (NSInteger)numberOfChildrenOfItem:(nullable id)item;
- (nullable id)child:(NSInteger)index ofItem:(nullable id)item;
- (NSRect)frameOfOutlineCellAtRow:(NSInteger)row;
- (void)insertItemsAtIndexes:(NSIndexSet *)indexes inParent:(nullable id)parent withAnimation:(NSUInteger)animation;
- (void)removeItemsAtIndexes:(NSIndexSet *)indexes inParent:(nullable id)parent withAnimation:(NSUInteger)animation;
- (void)moveItemAtIndex:(NSInteger)from inParent:(nullable id)oldParent toIndex:(NSInteger)to inParent:(nullable id)newParent;
- (void)setDropItem:(nullable id)item dropChildIndex:(NSInteger)index;
@end

APPKIT_EXTERN NSString *const NSTableViewRowViewKey, *const NSOutlineViewDisclosureButtonKey, *const NSOutlineViewShowHideButtonKey;
APPKIT_EXTERN NSNotificationName const NSTableViewSelectionIsChangingNotification, NSTableViewColumnDidMoveNotification,
    NSTableViewColumnDidResizeNotification;
APPKIT_EXTERN NSNotificationName const NSOutlineViewSelectionDidChangeNotification, NSOutlineViewSelectionIsChangingNotification,
    NSOutlineViewColumnDidMoveNotification, NSOutlineViewColumnDidResizeNotification, NSOutlineViewItemWillExpandNotification,
    NSOutlineViewItemDidExpandNotification, NSOutlineViewItemWillCollapseNotification, NSOutlineViewItemDidCollapseNotification;

#pragma clang assume_nonnull end
#endif
