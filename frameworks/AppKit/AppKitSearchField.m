/* NSSearchField and its cell. */
#import <AppKit/AppKit.h>
#import "AppKitControlsPrivate.h"
#import "AppKitAssociated.h"

@interface NSSearchFieldCell (BittenMenu)
@property (strong) NSMenu *searchMenuTemplate;
@end

@interface BNSearchFieldState : NSObject {
  @public
    BOOL sendsWholeSearchString, sendsSearchStringImmediately;
    NSString *recentsAutosaveName;
    NSArray<NSString *> *recentSearches;
    NSInteger maximumRecents;
}
@end
@implementation BNSearchFieldState
- (instancetype)init {
    if ((self = [super init])) {
        recentSearches = @[];
        maximumRecents = 10;
    }
    return self;
}
@end
static const char kSearchFieldKey;

/* A field and its cell keep one state between them. */
#define SEARCH_STATE \
    -(BOOL)sendsWholeSearchString { return self._bn_sf->sendsWholeSearchString; } \
    -(void)setSendsWholeSearchString:(BOOL)b { self._bn_sf->sendsWholeSearchString = b; } \
    -(BOOL)sendsSearchStringImmediately { return self._bn_sf->sendsSearchStringImmediately; } \
    -(void)setSendsSearchStringImmediately:(BOOL)b { self._bn_sf->sendsSearchStringImmediately = b; } \
    -(NSString *)recentsAutosaveName { return self._bn_sf->recentsAutosaveName; } \
    -(void)setRecentsAutosaveName:(NSString *)n { self._bn_sf->recentsAutosaveName = [n copy]; } \
    -(NSArray<NSString *> *)recentSearches { return self._bn_sf->recentSearches; } \
    -(void)setRecentSearches:(NSArray<NSString *> *)a { self._bn_sf->recentSearches = [a copy] ?: @[]; } \
    -(NSInteger)maximumRecents { return self._bn_sf->maximumRecents; } \
    -(void)setMaximumRecents:(NSInteger)m { self._bn_sf->maximumRecents = m; }

@implementation NSSearchField (BittenSearchField)
- (BNSearchFieldState *)_bn_sf { return assoc_box(self, &kSearchFieldKey, [BNSearchFieldState class]); }
SEARCH_STATE
- (BOOL)centersPlaceholder { return [assoc(self, @selector(centersPlaceholder)) boolValue]; }
- (void)setCentersPlaceholder:(BOOL)flag { set_assoc(self, @selector(centersPlaceholder), @(flag)); }
- (void)setCenteredLook:(BOOL)flag { self.centersPlaceholder = flag; }
- (NSMenu *)searchMenuTemplate { return [(NSSearchFieldCell *)self.cell searchMenuTemplate]; }
- (void)setSearchMenuTemplate:(NSMenu *)menu { [(NSSearchFieldCell *)self.cell setSearchMenuTemplate:menu]; }
@end
@implementation NSSearchFieldCell (BittenSearchField)
- (BNSearchFieldState *)_bn_sf {
    id owner = [self.controlView isKindOfClass:[NSSearchField class]] ? self.controlView : self;
    return assoc_box(owner, &kSearchFieldKey, [BNSearchFieldState class]);
}
SEARCH_STATE
- (NSButtonCell *)_bn_button:(SEL)key symbol:(NSString *)symbol {
    NSButtonCell *cell = assoc(self, key);
    if (cell) return cell;
    cell = [[NSButtonCell alloc] initImageCell:[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:nil]];
    cell.bordered = NO;
    set_assoc(self, key, cell);
    return cell;
}
/* NSNull stands for a button the program took away. */
static NSButtonCell *shown(NSButtonCell *cell) { return (id)cell == NSNull.null ? nil : cell; }
- (NSButtonCell *)searchButtonCell { return shown([self _bn_button:@selector(searchButtonCell) symbol:@"magnifyingglass"]); }
- (void)setSearchButtonCell:(NSButtonCell *)cell { set_assoc(self, @selector(searchButtonCell), cell ?: (id)NSNull.null); }
- (void)resetSearchButtonCell { set_assoc(self, @selector(searchButtonCell), nil); }
- (NSButtonCell *)cancelButtonCell { return shown([self _bn_button:@selector(cancelButtonCell) symbol:@"xmark.circle.fill"]); }
- (void)setCancelButtonCell:(NSButtonCell *)cell { set_assoc(self, @selector(cancelButtonCell), cell ?: (id)NSNull.null); }
- (void)resetCancelButtonCell { set_assoc(self, @selector(cancelButtonCell), nil); }
- (NSMenu *)searchMenuTemplate { return assoc(self, @selector(searchMenuTemplate)); }
- (void)setSearchMenuTemplate:(NSMenu *)menu { set_assoc(self, @selector(searchMenuTemplate), menu); }
- (NSRect)searchButtonRectForBounds:(NSRect)r { return NSMakeRect(NSMinX(r) + 4, NSMidY(r) - 8, 16, 16); }
- (NSRect)cancelButtonRectForBounds:(NSRect)r { return NSMakeRect(NSMaxX(r) - 20, NSMidY(r) - 8, 16, 16); }
- (NSRect)searchTextRectForBounds:(NSRect)r { return NSMakeRect(NSMinX(r) + 22, NSMinY(r), MAX(NSWidth(r) - 44, 0), NSHeight(r)); }
@end
