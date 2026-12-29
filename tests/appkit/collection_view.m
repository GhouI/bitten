/* A collection view makes items for what is on screen, uses them again as it
 * scrolls, and keeps items and selection through changes. */
#import <AppKit/AppKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

static int made, reused;
@interface NSCollectionView (Arrows)
- (void)moveDown:(id)sender;
- (void)moveLeft:(id)sender;
@end
@interface Tile : NSCollectionViewItem
@property (copy) NSString *text;
@end
@implementation Tile
- (void)loadView {
    made++;
    self.view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)];
}
- (void)prepareForReuse {
    [super prepareForReuse];
    reused++;
}
@end

@interface Source : NSObject <NSCollectionViewDataSource, NSCollectionViewDelegateFlowLayout>
@property NSMutableArray<NSMutableArray *> *data;
@property int selects, deselects;
@property NSString *refused;
@end
@implementation Source
- (NSInteger)numberOfSectionsInCollectionView:(NSCollectionView *)v { return (NSInteger)self.data.count; }
- (NSInteger)collectionView:(NSCollectionView *)v numberOfItemsInSection:(NSInteger)s { return (NSInteger)self.data[(NSUInteger)s].count; }
- (NSCollectionViewItem *)collectionView:(NSCollectionView *)v itemForRepresentedObjectAtIndexPath:(NSIndexPath *)p {
    Tile *t = [v makeItemWithIdentifier:@"tile" forIndexPath:p];
    t.text = self.data[(NSUInteger)p.section][(NSUInteger)p.item];
    return t;
}
- (NSView *)collectionView:(NSCollectionView *)v viewForSupplementaryElementOfKind:(NSString *)kind atIndexPath:(NSIndexPath *)p {
    return [v makeSupplementaryViewOfKind:kind withIdentifier:@"head" forIndexPath:p];
}
- (NSSet *)collectionView:(NSCollectionView *)v shouldSelectItemsAtIndexPaths:(NSSet *)paths {
    NSIndexPath *p = paths.anyObject;
    return [self.data[(NSUInteger)p.section][(NSUInteger)p.item] isEqual:self.refused] ? [NSSet set] : paths;
}
- (void)collectionView:(NSCollectionView *)v didSelectItemsAtIndexPaths:(NSSet *)p { self.selects++; }
- (void)collectionView:(NSCollectionView *)v didDeselectItemsAtIndexPaths:(NSSet *)p { self.deselects++; }
@end

static NSIndexPath *at(NSInteger s, NSInteger i) { return [NSIndexPath indexPathForItem:i inSection:s]; }
static NSString *text(NSCollectionView *v, NSInteger s, NSInteger i) { return ((Tile *)[v itemAtIndexPath:at(s, i)]).text; }
static void click(NSCollectionView *v, NSIndexPath *p, NSEventModifierFlags flags) {
    NSRect f = [v layoutAttributesForItemAtIndexPath:p].frame;
    NSPoint where = [v convertPoint:NSMakePoint(NSMidX(f), NSMidY(f)) toView:nil];
    for (int up = 0; up < 2; up++) {
        NSEvent *e = [NSEvent mouseEventWithType:up ? NSEventTypeLeftMouseUp : NSEventTypeLeftMouseDown location:where modifierFlags:flags
                                       timestamp:0 windowNumber:v.window.windowNumber context:nil eventNumber:0 clickCount:1 pressure:1];
        [v.window sendEvent:e];
    }
}

int main(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        CHECK(at(2, 5).section == 2 && at(2, 5).item == 5);
        Source *d = [Source new];
        d.data = [NSMutableArray array];
        for (int s = 0; s < 2; s++) {
            NSMutableArray *all = [NSMutableArray array];
            for (int i = 0; i < 40; i++) [all addObject:[NSString stringWithFormat:@"%d.%d", s, i]];
            [d.data addObject:all];
        }
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 340, 200) styleMask:0 backing:NSBackingStoreBuffered defer:NO];
        NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 340, 200)];
        NSCollectionView *v = [[NSCollectionView alloc] initWithFrame:NSMakeRect(0, 0, 340, 200)];
        NSCollectionViewFlowLayout *flow = [NSCollectionViewFlowLayout new];
        CHECK(flow.minimumLineSpacing == 10 && flow.minimumInteritemSpacing == 10 && NSEqualSizes(flow.itemSize, NSMakeSize(50, 50)));
        flow.itemSize = NSMakeSize(100, 40);
        flow.sectionInset = NSEdgeInsetsMake(5, 10, 5, 10);
        flow.headerReferenceSize = NSMakeSize(0, 20);
        v.collectionViewLayout = flow;
        [v registerClass:[Tile class] forItemWithIdentifier:@"tile"];
        [v registerClass:[NSView class] forSupplementaryViewOfKind:NSCollectionElementKindSectionHeader withIdentifier:@"head"];
        v.dataSource = d;
        v.delegate = d;
        v.selectable = YES;
        scroll.documentView = v;
        w.contentView = scroll;
        [w makeKeyAndOrderFront:nil];
        [w.contentView layoutSubtreeIfNeeded];

        CGFloat width = scroll.contentView.bounds.size.width;
        CHECK(width > 320 && v.numberOfSections == 2 && [v numberOfItemsInSection:1] == 40);
        /* three to a line, spread over the width; 14 lines a section */
        NSRect first = [v layoutAttributesForItemAtIndexPath:at(0, 0)].frame, third = [v layoutAttributesForItemAtIndexPath:at(0, 2)].frame,
               fourth = [v layoutAttributesForItemAtIndexPath:at(0, 3)].frame, last = [v layoutAttributesForItemAtIndexPath:at(0, 39)].frame;
        CHECK(NSEqualRects(first, NSMakeRect(10, 25, 100, 40)) && NSMaxX(third) == width - 10 && fourth.origin.y == 75 && last.origin.x == 10);
        CGFloat section = 20 + 5 + 14 * 40 + 13 * 10 + 5;
        CHECK(v.frame.size.height == 2 * section);
        CHECK(NSEqualRects([v layoutAttributesForSupplementaryElementOfKind:NSCollectionElementKindSectionHeader atIndexPath:at(1, 0)].frame,
                           NSMakeRect(0, section, width, 20)));
        CHECK([v supplementaryViewForElementKind:NSCollectionElementKindSectionHeader atIndexPath:at(0, 0)].superview == v);

        /* four lines are on screen */
        CHECK(v.visibleItems.count == 12 && made == 12 && [text(v, 0, 11) isEqual:@"0.11"] && !text(v, 0, 12));
        CHECK(NSEqualRects([v itemAtIndex:0].view.frame, first) && [v itemAtIndex:0].collectionView == v);
        CHECK([[v indexPathForItem:[v itemAtIndex:4]] isEqual:at(0, 4)] && [[v indexPathForItemAtPoint:NSMakePoint(15, 80)] isEqual:at(0, 3)]);
        CHECK(![v indexPathForItemAtPoint:NSMakePoint(15, 70)]);
        [v scrollToItemsAtIndexPaths:[NSSet setWithObject:at(1, 30)] scrollPosition:NSCollectionViewScrollPositionTop];
        CHECK([text(v, 1, 30) isEqual:@"1.30"] && !text(v, 0, 0) && reused > 0 && made <= 15);
        [v scrollToItemsAtIndexPaths:[NSSet setWithObject:at(0, 0)] scrollPosition:NSCollectionViewScrollPositionBottom];
        CHECK([text(v, 0, 0) isEqual:@"0.0"]);

        /* clicks */
        click(v, at(0, 1), 0);
        CHECK([v.selectionIndexPaths isEqual:[NSSet setWithObject:at(0, 1)]] && [v itemAtIndex:1].isSelected && d.selects == 1 && !d.deselects);
        click(v, at(0, 2), 0);
        CHECK([v.selectionIndexes isEqual:[NSIndexSet indexSetWithIndex:2]] && ![v itemAtIndex:1].isSelected && d.selects == 2 && d.deselects == 1);
        d.refused = @"0.4";
        click(v, at(0, 4), 0);
        CHECK([v.selectionIndexes isEqual:[NSIndexSet indexSetWithIndex:2]] && d.selects == 2);
        v.allowsMultipleSelection = YES;
        d.refused = nil;
        click(v, at(0, 5), NSEventModifierFlagShift);
        CHECK(v.selectionIndexPaths.count == 4);
        click(v, at(0, 3), NSEventModifierFlagCommand);
        CHECK(v.selectionIndexPaths.count == 3 && ![v.selectionIndexPaths containsObject:at(0, 3)]);
        v.selectionIndexPaths = [NSSet setWithObject:at(0, 2)];
        [v moveDown:nil];
        CHECK([v.selectionIndexPaths isEqual:[NSSet setWithObject:at(0, 5)]]);
        d.refused = @"0.4";
        [v moveLeft:nil];
        CHECK([v.selectionIndexPaths isEqual:[NSSet setWithObject:at(0, 5)]]); /* 0.4 is refused */

        /* changes: items keep their view and selection under a new number */
        v.selectionIndexPaths = [NSSet setWithObject:at(0, 5)];
        NSCollectionViewItem *five = [v itemAtIndex:5];
        __block BOOL done = NO;
        [v performBatchUpdates:^{
            [d.data[0] removeObjectAtIndex:1];
            [d.data[0] insertObject:@"new" atIndex:0];
            [d.data[0] insertObject:@"newer" atIndex:1];
            [v deleteItemsAtIndexPaths:[NSSet setWithObject:at(0, 1)]];
            [v insertItemsAtIndexPaths:[NSSet setWithObjects:at(0, 0), at(0, 1), nil]];
        } completionHandler:^(BOOL finished) { done = finished; }];
        CHECK([v itemAtIndex:6] == five && [v.selectionIndexes isEqual:[NSIndexSet indexSetWithIndex:6]] && five.isSelected);
        CHECK([text(v, 0, 0) isEqual:@"new"] && [text(v, 0, 2) isEqual:@"0.0"] && [text(v, 0, 3) isEqual:@"0.2"]);
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        CHECK(done);
        id moving = d.data[0][6];
        [d.data[0] removeObjectAtIndex:6];
        [d.data[0] insertObject:moving atIndex:2];
        [v moveItemAtIndexPath:at(0, 6) toIndexPath:at(0, 2)];
        CHECK([v itemAtIndex:2] == five && [text(v, 0, 3) isEqual:@"0.0"] && [v.selectionIndexes containsIndex:2]);
        d.data[0][0] = @"again";
        [v reloadItemsAtIndexPaths:[NSSet setWithObject:at(0, 0)]];
        CHECK([text(v, 0, 0) isEqual:@"again"]);
        [d.data removeObjectAtIndex:0];
        [v deleteSections:[NSIndexSet indexSetWithIndex:0]];
        CHECK(v.numberOfSections == 1 && [text(v, 0, 0) isEqual:@"1.0"] && !v.selectionIndexPaths.count);
        BOOL threw = NO;
        @try { [v deleteItemsAtIndexPaths:[NSSet setWithObject:at(0, 0)]]; }
        @catch (NSException *x) { threw = [x.name isEqual:NSInternalInconsistencyException]; }
        CHECK(threw);

        /* sideways */
        [v reloadData];
        flow.scrollDirection = NSCollectionViewScrollDirectionHorizontal;
        [w.contentView layoutSubtreeIfNeeded];
        CHECK(v.frame.size.width > 1000 && v.frame.size.height == scroll.contentView.bounds.size.height);
        CHECK([v layoutAttributesForItemAtIndexPath:at(0, 1)].frame.origin.x == [v layoutAttributesForItemAtIndexPath:at(0, 0)].frame.origin.x);
    }
    puts("collection view ok");
    return 0;
}
