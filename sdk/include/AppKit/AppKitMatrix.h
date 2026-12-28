/* bitten SDK: NSMatrix, a control that is a grid of cells. */
#import <AppKit/AppKitCells.h>

#pragma clang assume_nonnull begin
typedef NS_ENUM(NSUInteger, NSMatrixMode) {
    NSRadioModeMatrix = 0, NSHighlightModeMatrix = 1, NSListModeMatrix = 2, NSTrackModeMatrix = 3
};

@interface NSMatrix : NSControl
- (instancetype)initWithFrame:(NSRect)frame;
- (instancetype)initWithFrame:(NSRect)frame mode:(NSMatrixMode)mode prototype:(NSCell *)cell
                 numberOfRows:(NSInteger)rows numberOfColumns:(NSInteger)columns;
- (instancetype)initWithFrame:(NSRect)frame mode:(NSMatrixMode)mode cellClass:(nullable Class)cls
                 numberOfRows:(NSInteger)rows numberOfColumns:(NSInteger)columns;
@property Class cellClass;
@property (nullable, copy) NSCell *prototype;
@property NSMatrixMode mode;
@property BOOL allowsEmptySelection, autosizesCells, drawsBackground, drawsCellBackground, selectionByRect;
@property (copy) NSColor *backgroundColor, *cellBackgroundColor;
@property NSSize cellSize, intercellSpacing;
@property (readonly) NSInteger numberOfRows, numberOfColumns;
@property (readonly, copy) NSArray<NSCell *> *cells;
@property (readonly) NSInteger selectedRow, selectedColumn, selectedTag;
@property (nullable, readonly, strong) __kindof NSCell *selectedCell;
@property (readonly, copy) NSArray<NSCell *> *selectedCells;
@property (nullable) SEL doubleAction;
- (NSCell *)makeCellAtRow:(NSInteger)row column:(NSInteger)column;
- (void)renewRows:(NSInteger)rows columns:(NSInteger)columns;
- (void)addRow;
- (void)addColumn;
- (void)addRowWithCells:(NSArray<NSCell *> *)cells;
- (void)insertRow:(NSInteger)row;
- (void)insertRow:(NSInteger)row withCells:(nullable NSArray<NSCell *> *)cells;
- (void)insertColumn:(NSInteger)column;
- (void)insertColumn:(NSInteger)column withCells:(nullable NSArray<NSCell *> *)cells;
- (void)removeRow:(NSInteger)row;
- (void)removeColumn:(NSInteger)column;
- (void)putCell:(NSCell *)cell atRow:(NSInteger)row column:(NSInteger)column;
- (nullable __kindof NSCell *)cellAtRow:(NSInteger)row column:(NSInteger)column;
- (nullable __kindof NSCell *)cellWithTag:(NSInteger)tag;
- (BOOL)getRow:(nullable NSInteger *)row column:(nullable NSInteger *)column ofCell:(NSCell *)cell;
- (BOOL)getRow:(nullable NSInteger *)row column:(nullable NSInteger *)column forPoint:(NSPoint)point;
- (void)getNumberOfRows:(nullable NSInteger *)rows columns:(nullable NSInteger *)columns;
- (NSRect)cellFrameAtRow:(NSInteger)row column:(NSInteger)column;
- (void)selectCellAtRow:(NSInteger)row column:(NSInteger)column;
- (BOOL)selectCellWithTag:(NSInteger)tag;
- (void)selectAll:(nullable id)sender;
- (void)deselectAllCells;
- (void)deselectSelectedCell;
- (void)setState:(NSInteger)state atRow:(NSInteger)row column:(NSInteger)column;
- (void)drawCellAtRow:(NSInteger)row column:(NSInteger)column;
- (void)sizeToCells;
- (BOOL)sendAction;
- (void)setToolTip:(nullable NSString *)toolTip forCell:(NSCell *)cell;
@end
#pragma clang assume_nonnull end
