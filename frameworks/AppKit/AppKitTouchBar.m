/* Touch Bar's app-side model. No hardware presenter is installed on Linux. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

NSTouchBarItemIdentifier const NSTouchBarItemIdentifierFixedSpaceSmall = @"NSTouchBarItemIdentifierFixedSpaceSmall";
NSTouchBarItemIdentifier const NSTouchBarItemIdentifierFixedSpaceLarge = @"NSTouchBarItemIdentifierFixedSpaceLarge";
NSTouchBarItemIdentifier const NSTouchBarItemIdentifierFlexibleSpace = @"NSTouchBarItemIdentifierFlexibleSpace";
NSTouchBarItemIdentifier const NSTouchBarItemIdentifierOtherItemsProxy = @"NSTouchBarItemIdentifierOtherItemsProxy";
NSImageName const NSImageNameTouchBarPlayTemplate = @"NSTouchBarPlayTemplate";
NSImageName const NSImageNameTouchBarPauseTemplate = @"NSTouchBarPauseTemplate";
NSImageName const NSImageNameTouchBarQuickLookTemplate = @"NSTouchBarQuickLookTemplate";

@interface BNTouchDelegateBox : NSObject
@property(nonatomic, weak) id<NSTouchBarDelegate> delegate;
@end
@implementation BNTouchDelegateBox
@end

static id get(id obj, SEL key) { return objc_getAssociatedObject(obj, key); }
static void put(id obj, SEL key, id value) { objc_setAssociatedObject(obj, key, value, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
static const char touch_items;

@implementation NSResponder (BittenTouchBar)
- (NSTouchBar *)makeTouchBar { return nil; }
- (NSTouchBar *)touchBar {
    NSTouchBar *bar = get(self, @selector(touchBar));
    if (!bar) {
        bar = [self makeTouchBar];
        if (bar) [self setTouchBar:bar];
    }
    return bar;
}
- (void)setTouchBar:(NSTouchBar *)bar { put(self, @selector(touchBar), bar); }
@end

@implementation NSTouchBar (BittenTouchBar)
- (id<NSTouchBarDelegate>)delegate { return ((BNTouchDelegateBox *)get(self, @selector(delegate))).delegate; }
- (void)setDelegate:(id<NSTouchBarDelegate>)delegate {
    BNTouchDelegateBox *box = [BNTouchDelegateBox new];
    box.delegate = delegate;
    put(self, @selector(delegate), box);
    objc_setAssociatedObject(self, &touch_items, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
- (NSArray *)defaultItemIdentifiers { return get(self, @selector(defaultItemIdentifiers)) ?: @[]; }
- (void)setDefaultItemIdentifiers:(NSArray *)ids { put(self, @selector(defaultItemIdentifiers), [ids copy]); }
- (NSArray *)itemIdentifiers { return self.defaultItemIdentifiers; }
- (NSString *)customizationIdentifier { return get(self, @selector(customizationIdentifier)); }
- (void)setCustomizationIdentifier:(NSString *)value { put(self, @selector(customizationIdentifier), [value copy]); }
- (NSArray *)customizationAllowedItemIdentifiers { return get(self, @selector(customizationAllowedItemIdentifiers)) ?: @[]; }
- (void)setCustomizationAllowedItemIdentifiers:(NSArray *)ids {
    put(self, @selector(customizationAllowedItemIdentifiers), [ids copy]);
}
- (NSTouchBarItem *)itemForIdentifier:(NSString *)identifier {
    if (!identifier.length) return nil;
    NSMutableDictionary *cache = objc_getAssociatedObject(self, &touch_items);
    if (!cache) {
        cache = [NSMutableDictionary dictionary];
        objc_setAssociatedObject(self, &touch_items, cache, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSTouchBarItem *item = cache[identifier];
    if (item) return item;
    if ([identifier isEqual:NSTouchBarItemIdentifierFlexibleSpace] ||
        [identifier isEqual:NSTouchBarItemIdentifierFixedSpaceSmall] ||
        [identifier isEqual:NSTouchBarItemIdentifierFixedSpaceLarge] ||
        [identifier isEqual:NSTouchBarItemIdentifierOtherItemsProxy]) {
        item = [[NSTouchBarItem alloc] initWithIdentifier:identifier];
    } else {
        item = [self.delegate touchBar:self makeItemForIdentifier:identifier];
    }
    if (item) cache[identifier] = item;
    return item;
}
@end

@implementation NSTouchBarItem (BittenTouchBar)
- (instancetype)initWithIdentifier:(NSString *)identifier {
    if ((self = [self init])) put(self, @selector(identifier), [identifier copy]);
    return self;
}
- (NSString *)identifier { return get(self, @selector(identifier)) ?: @""; }
- (NSView *)view { return nil; }
@end
@implementation NSCustomTouchBarItem (BittenTouchBar)
- (NSView *)view { return get(self, @selector(view)); }
- (void)setView:(NSView *)view { put(self, @selector(view), view); }
- (NSString *)customizationLabel { return get(self, @selector(customizationLabel)) ?: @""; }
- (void)setCustomizationLabel:(NSString *)label { put(self, @selector(customizationLabel), [label copy]); }
@end
