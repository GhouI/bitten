/* NSSearchField and its cell. */
#import <AppKit/AppKit.h>
#import "AppKitControlsPrivate.h"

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
@end
@implementation NSSearchFieldCell (BittenSearchField)
- (BNSearchFieldState *)_bn_sf {
    id owner = [self.controlView isKindOfClass:[NSSearchField class]] ? self.controlView : self;
    return assoc_box(owner, &kSearchFieldKey, [BNSearchFieldState class]);
}
SEARCH_STATE
@end
