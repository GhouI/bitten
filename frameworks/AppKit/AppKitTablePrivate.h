/* What the parts of NSTableView and NSOutlineView share: AppKitTable.m
 * (the table, its columns' geometry and its rows), AppKitTableEvents.m (selection,
 * mouse, keyboard, editing), AppKitTableDrawing.m (cells, dragging),
 * AppKitTableParts.m (columns, headers, cell and row views) and
 * AppKitOutline.m. */
#import <AppKit/AppKit.h>
#import <AppKit/AppKitDragging.h>
#import <objc/message.h>
#import "AppKitFieldEditor.h"

void bn_layout_tree(NSView *root);

@interface NSView (BittenTables)
- (nullable instancetype)initWithCoder:(NSCoder *)c;
- (void)prepareForReuse;
@end
@interface NSCell (BittenTables)
@property NSInteger backgroundStyle;
@end
@interface NSColor (BittenTables)
+ (NSArray<NSColor *> *)alternatingContentBackgroundColors;
@end
@interface NSObject (BittenSorting)
- (id)reversedSortDescriptor;
@end

/* The triangle that opens and closes an item. */
@interface BNDisclosureButton : NSButton
@end
/* Where a drop would go: a line between rows. */
@interface BNDropLine : NSView
@end
/* Edits a cell of a cell-based table. */
@interface BNCellEditor : NSTextField
@end

@interface NSTableView () {
    @public
    __weak id _dataSource, _delegate;
    NSMutableArray<NSTableColumn *> *_columns;
    NSMutableIndexSet *_selection, *_columnSelection;
    NSInteger _lastSelected, _anchor, _count, _clickedRow, _clickedColumn;
    BOOL _loading, _counted, _tiling, _filling, _awaitingFill;
    CGFloat *_tops;                     /* where each row starts, when they differ in height; _count + 1 of them */
    NSMutableDictionary<NSNumber *, NSNumber *> *_measured;     /* automatic row heights */
    NSMutableDictionary<NSNumber *, NSTableRowView *> *_rows;
    NSMutableDictionary<NSString *, NSMutableArray<NSView *> *> *_spare;
    NSMutableDictionary<NSString *, NSNib *> *_nibs;
    NSMapTable *_indicators;
    NSTableHeaderView *_headerView;
    CGFloat _rowHeight, _fittedTo;
    NSSize _spacing;
    NSColor *_backgroundColor, *_gridColor;
    NSArray *_sortDescriptors;
    BNCellEditor *_editor;
    NSInteger _editedRow, _editedColumn, _updates;
    NSInteger _dropRow;
    NSUInteger _dropOperation;
    BNDropLine *_dropLine;
    NSIndexSet *_dragged;
    NSArray *_draggedItems;
    NSString *_typed;
    id _bound;                          /* the content it is bound to: an array, or an outline's root node */
    NSTimeInterval _typedAt;
    BOOL _allowsEmptySelection, _allowsMultipleSelection, _allowsColumnSelection, _allowsTypeSelect,
        _verticalMotionCanBeginDrag, _usesAlternatingRowBackgroundColors;
    NSInteger _selectionHighlightStyle;
    NSUInteger _gridStyleMask;
    SEL _doubleAction;
}
- (void)_bn_columnsChanged;
- (void)_bn_postColumnResize:(NSTableColumn *)column from:(CGFloat)old;
- (void)_bn_clipChanged:(BOOL)resized;
- (BOOL)_bn_isEmphasized;
- (void)_bn_pushSelection;
- (void)_bn_pushSorting;
- (void)_bn_headerClicked:(NSInteger)column;
- (void)_bn_tellColumn:(SEL)table outline:(SEL)outline column:(NSInteger)column;
- (BOOL)_bn_mayMoveColumn:(NSInteger)from to:(NSInteger)to;
@end
@interface NSTableColumn (BittenBindings)
- (NSString *)_bn_boundPath;
- (id)_bn_boundValueOf:(id)object;
- (id)_bn_boundContent;
@end
@interface NSTableRowView () {
    @public
    NSMutableArray *_cells;     /* per column of the table: its view, or NSNull */
    NSView *_groupCell, *_disclosure;
    BOOL _onceAdded;
}
@end

/* The selector a table asks with, or the form an outline uses. */
static inline SEL pick(NSTableView *t, SEL table, SEL outline) { return [t isKindOfClass:[NSOutlineView class]] ? outline : table; }

@interface NSTableView (BittenParts)
- (void)_bn_popUpCellChose:(NSPopUpButtonCell *)cell;
- (void)_bn_endCellEditing:(BOOL)keep;
- (BOOL)_bn_select:(NSIndexSet *)set;
- (void)_bn_styleRow:(NSTableRowView *)rv row:(NSInteger)row;
- (void)_bn_post:(NSString *)name method:(SEL)method info:(NSDictionary *)info;
- (BOOL)_bn_ask:(SEL)q row:(NSInteger)row otherwise:(BOOL)otherwise;
- (BOOL)_bn_isViewBased;
- (void)_bn_setValue:(id)v column:(NSTableColumn *)c row:(NSInteger)row;
- (void *)_bn_key:(NSInteger)row;
- (BOOL)_bn_dragRow:(NSInteger)row at:(NSPoint)start event:(NSEvent *)event;
- (NSView *)_bn_makeCell:(NSTableColumn *)c row:(NSInteger)row;
- (void)_bn_spare:(NSView *)v;
- (id)_bn_valueOf:(NSTableColumn *)c row:(NSInteger)row;
- (BOOL)_bn_ask:(SEL)q column:(NSTableColumn *)c row:(NSInteger)row otherwise:(BOOL)otherwise;
- (BOOL)_bn_isSourceList;
- (CGFloat)_bn_sideInset;
- (CGFloat)_bn_topOf:(NSInteger)row;
- (BOOL)_bn_isGroup:(NSInteger)row;
- (void)_bn_setUp;
- (void)_bn_reload;
- (void)_bn_forgetRows;
- (void)_bn_renumber:(NSInteger (^)(NSInteger))to count:(NSInteger)count;
- (void)_bn_finishUpdate;
- (void)_bn_retire:(NSTableRowView *)rv row:(NSInteger)row;
- (void)_bn_heightsChanged;
- (void)_bn_fillRows;
- (void)_bn_placeRow:(NSTableRowView *)rv row:(NSInteger)row;
- (BOOL)_bn_selectByUser:(NSIndexSet *)wanted;
- (void)_bn_proposeDropAt:(NSPoint)p;
@end
