/* AppKit Touch Bar object model (NSTouchBar and NSTouchBarItem hierarchy).
 * No hardware Touch Bar presenter is attached on Linux; responder provision,
 * template/delegate item lookup, caching and coding follow AppKit semantics. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

NSTouchBarItemIdentifier const NSTouchBarItemIdentifierFixedSpaceSmall = @"NSTouchBarItemIdentifierFixedSpaceSmall";
NSTouchBarItemIdentifier const NSTouchBarItemIdentifierFixedSpaceLarge = @"NSTouchBarItemIdentifierFixedSpaceLarge";
NSTouchBarItemIdentifier const NSTouchBarItemIdentifierFlexibleSpace = @"NSTouchBarItemIdentifierFlexibleSpace";
NSTouchBarItemIdentifier const NSTouchBarItemIdentifierOtherItemsProxy = @"NSTouchBarItemIdentifierOtherItemsProxy";

static const char kResponderTouchBarKey;

@implementation NSResponder (NSTouchBarProvider)
- (NSTouchBar *)makeTouchBar { return nil; }
- (NSTouchBar *)touchBar {
    NSTouchBar *bar = objc_getAssociatedObject(self, &kResponderTouchBarKey);
    if (!bar) {
        bar = [self makeTouchBar];
        if (bar) objc_setAssociatedObject(self, &kResponderTouchBarKey, bar, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return bar;
}
- (void)setTouchBar:(NSTouchBar *)bar {
    objc_setAssociatedObject(self, &kResponderTouchBarKey, bar, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end

@implementation NSTouchBar {
    __weak id<NSTouchBarDelegate> _delegate;
    NSArray<NSTouchBarItemIdentifier> *_defaultItemIdentifiers;
    NSTouchBarItemIdentifier _principalItemIdentifier;
    NSTouchBarItemIdentifier _escapeKeyReplacementItemIdentifier;
    NSSet<NSTouchBarItem *> *_templateItems;
    NSTouchBarCustomizationIdentifier _customizationIdentifier;
    NSArray<NSTouchBarItemIdentifier> *_customizationAllowedItemIdentifiers;
    NSArray<NSTouchBarItemIdentifier> *_customizationRequiredItemIdentifiers;
    NSMutableDictionary<NSTouchBarItemIdentifier, NSTouchBarItem *> *_cache;
}
- (instancetype)init {
    if ((self = [super init])) {
        _defaultItemIdentifiers = @[];
        _templateItems = [NSSet set];
        _customizationAllowedItemIdentifiers = @[];
        _customizationRequiredItemIdentifiers = @[];
        _cache = [NSMutableDictionary dictionary];
    }
    return self;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    if (!coder.allowsKeyedCoding) return;
    [coder encodeObject:_defaultItemIdentifiers ?: @[] forKey:@"NSDefaultItemIdentifiers"];
    if (_principalItemIdentifier) [coder encodeObject:_principalItemIdentifier forKey:@"NSPrincipalItemIdentifier"];
    if (_escapeKeyReplacementItemIdentifier)
        [coder encodeObject:_escapeKeyReplacementItemIdentifier forKey:@"NSEscapeKeyReplacementItemIdentifier"];
    if (_templateItems.count) [coder encodeObject:_templateItems forKey:@"NSTemplateItems"];
    if (_customizationIdentifier) [coder encodeObject:_customizationIdentifier forKey:@"NSCustomizationIdentifier"];
    if (_customizationAllowedItemIdentifiers.count)
        [coder encodeObject:_customizationAllowedItemIdentifiers forKey:@"NSCustomizationAllowedItemIdentifiers"];
    if (_customizationRequiredItemIdentifiers.count)
        [coder encodeObject:_customizationRequiredItemIdentifiers forKey:@"NSCustomizationRequiredItemIdentifiers"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if (!(self = [self init])) return nil;
    if (!coder.allowsKeyedCoding) return self;
    id defIds = [coder containsValueForKey:@"NSDefaultItemIdentifiers"]
                    ? [coder decodeObjectForKey:@"NSDefaultItemIdentifiers"] : nil;
    if ([defIds isKindOfClass:[NSArray class]]) _defaultItemIdentifiers = [defIds copy];
    id principal = [coder containsValueForKey:@"NSPrincipalItemIdentifier"]
                       ? [coder decodeObjectForKey:@"NSPrincipalItemIdentifier"] : nil;
    if ([principal isKindOfClass:[NSString class]]) _principalItemIdentifier = [principal copy];
    id esc = [coder containsValueForKey:@"NSEscapeKeyReplacementItemIdentifier"]
                 ? [coder decodeObjectForKey:@"NSEscapeKeyReplacementItemIdentifier"] : nil;
    if ([esc isKindOfClass:[NSString class]]) _escapeKeyReplacementItemIdentifier = [esc copy];
    id tmpl = [coder containsValueForKey:@"NSTemplateItems"] ? [coder decodeObjectForKey:@"NSTemplateItems"] : nil;
    if ([tmpl isKindOfClass:[NSSet class]]) _templateItems = [tmpl copy];
    id custId = [coder containsValueForKey:@"NSCustomizationIdentifier"]
                    ? [coder decodeObjectForKey:@"NSCustomizationIdentifier"] : nil;
    if ([custId isKindOfClass:[NSString class]]) _customizationIdentifier = [custId copy];
    id allowed = [coder containsValueForKey:@"NSCustomizationAllowedItemIdentifiers"]
                     ? [coder decodeObjectForKey:@"NSCustomizationAllowedItemIdentifiers"] : nil;
    if ([allowed isKindOfClass:[NSArray class]]) _customizationAllowedItemIdentifiers = [allowed copy];
    id required = [coder containsValueForKey:@"NSCustomizationRequiredItemIdentifiers"]
                      ? [coder decodeObjectForKey:@"NSCustomizationRequiredItemIdentifiers"] : nil;
    if ([required isKindOfClass:[NSArray class]]) _customizationRequiredItemIdentifiers = [required copy];
    return self;
}
- (id<NSTouchBarDelegate>)delegate { return _delegate; }
- (void)setDelegate:(id<NSTouchBarDelegate>)delegate {
    _delegate = delegate;
    [_cache removeAllObjects];
}
- (NSArray<NSTouchBarItemIdentifier> *)defaultItemIdentifiers { return _defaultItemIdentifiers ?: @[]; }
- (void)setDefaultItemIdentifiers:(NSArray<NSTouchBarItemIdentifier> *)ids {
    _defaultItemIdentifiers = [ids copy] ?: @[];
}
- (NSArray<NSTouchBarItemIdentifier> *)itemIdentifiers { return self.defaultItemIdentifiers; }
- (NSTouchBarItemIdentifier)principalItemIdentifier { return _principalItemIdentifier; }
- (void)setPrincipalItemIdentifier:(NSTouchBarItemIdentifier)ident { _principalItemIdentifier = [ident copy]; }
- (NSTouchBarItemIdentifier)escapeKeyReplacementItemIdentifier { return _escapeKeyReplacementItemIdentifier; }
- (void)setEscapeKeyReplacementItemIdentifier:(NSTouchBarItemIdentifier)ident {
    _escapeKeyReplacementItemIdentifier = [ident copy];
}
- (NSSet<NSTouchBarItem *> *)templateItems { return _templateItems ?: [NSSet set]; }
- (void)setTemplateItems:(NSSet<NSTouchBarItem *> *)items {
    _templateItems = [items copy] ?: [NSSet set];
    [_cache removeAllObjects];
}
- (NSTouchBarCustomizationIdentifier)customizationIdentifier { return _customizationIdentifier; }
- (void)setCustomizationIdentifier:(NSTouchBarCustomizationIdentifier)value { _customizationIdentifier = [value copy]; }
- (NSArray<NSTouchBarItemIdentifier> *)customizationAllowedItemIdentifiers {
    return _customizationAllowedItemIdentifiers ?: @[];
}
- (void)setCustomizationAllowedItemIdentifiers:(NSArray<NSTouchBarItemIdentifier> *)ids {
    _customizationAllowedItemIdentifiers = [ids copy] ?: @[];
}
- (NSArray<NSTouchBarItemIdentifier> *)customizationRequiredItemIdentifiers {
    return _customizationRequiredItemIdentifiers ?: @[];
}
- (void)setCustomizationRequiredItemIdentifiers:(NSArray<NSTouchBarItemIdentifier> *)ids {
    _customizationRequiredItemIdentifiers = [ids copy] ?: @[];
}
- (BOOL)isVisible { return NO; }
- (NSTouchBarItem *)itemForIdentifier:(NSTouchBarItemIdentifier)identifier {
    if (!identifier.length) return nil;
    NSTouchBarItem *item = _cache[identifier];
    if (item) return item;
    for (NSTouchBarItem *tmpl in _templateItems) {
        if ([tmpl.identifier isEqualToString:identifier]) {
            _cache[identifier] = tmpl;
            return tmpl;
        }
    }
    if ([identifier isEqualToString:NSTouchBarItemIdentifierFlexibleSpace] ||
        [identifier isEqualToString:NSTouchBarItemIdentifierFixedSpaceSmall] ||
        [identifier isEqualToString:NSTouchBarItemIdentifierFixedSpaceLarge] ||
        [identifier isEqualToString:NSTouchBarItemIdentifierOtherItemsProxy]) {
        item = [[NSTouchBarItem alloc] initWithIdentifier:identifier];
    } else {
        id<NSTouchBarDelegate> d = _delegate;
        if ([d respondsToSelector:@selector(touchBar:makeItemForIdentifier:)])
            item = [d touchBar:self makeItemForIdentifier:identifier];
    }
    if (item) _cache[identifier] = item;
    return item;
}
@end

@implementation NSTouchBarItem {
    NSTouchBarItemIdentifier _identifier;
    NSTouchBarItemPriority _visibilityPriority;
}
- (instancetype)init { return [self initWithIdentifier:@""]; }
- (instancetype)initWithIdentifier:(NSTouchBarItemIdentifier)identifier {
    if ((self = [super init])) {
        _identifier = [identifier copy] ?: @"";
        _visibilityPriority = NSTouchBarItemPriorityNormal;
    }
    return self;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    if (!coder.allowsKeyedCoding) return;
    [coder encodeObject:_identifier ?: @"" forKey:@"NSTouchBarItemIdentifier"];
    [coder encodeFloat:_visibilityPriority forKey:@"NSVisibilityPriority"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    NSString *ident = @"";
    if (coder.allowsKeyedCoding && [coder containsValueForKey:@"NSTouchBarItemIdentifier"]) {
        id s = [coder decodeObjectForKey:@"NSTouchBarItemIdentifier"];
        if ([s isKindOfClass:[NSString class]]) ident = s;
    }
    if (!(self = [self initWithIdentifier:ident])) return nil;
    if (coder.allowsKeyedCoding && [coder containsValueForKey:@"NSVisibilityPriority"])
        _visibilityPriority = [coder decodeFloatForKey:@"NSVisibilityPriority"];
    return self;
}
- (NSTouchBarItemIdentifier)identifier { return _identifier ?: @""; }
- (NSTouchBarItemPriority)visibilityPriority { return _visibilityPriority; }
- (void)setVisibilityPriority:(NSTouchBarItemPriority)priority { _visibilityPriority = priority; }
- (NSView *)view { return nil; }
- (NSViewController *)viewController { return nil; }
- (NSString *)customizationLabel { return @""; }
- (BOOL)isVisible { return NO; }
@end

@implementation NSCustomTouchBarItem {
    NSView *_view;
    NSViewController *_viewController;
    NSString *_customizationLabel;
}
- (NSView *)view { return _view ?: _viewController.view; }
- (void)setView:(NSView *)view { _view = view; }
- (NSViewController *)viewController { return _viewController; }
- (void)setViewController:(NSViewController *)viewController { _viewController = viewController; }
- (NSString *)customizationLabel { return _customizationLabel ?: @""; }
- (void)setCustomizationLabel:(NSString *)label { _customizationLabel = [label copy]; }
- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    if (!coder.allowsKeyedCoding) return;
    if (_customizationLabel) [coder encodeObject:_customizationLabel forKey:@"NSCustomizationLabel"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if (!(self = [super initWithCoder:coder])) return nil;
    if (coder.allowsKeyedCoding && [coder containsValueForKey:@"NSCustomizationLabel"])
        _customizationLabel = [[coder decodeObjectForKey:@"NSCustomizationLabel"] copy];
    return self;
}
@end

@implementation NSGroupTouchBarItem {
    NSTouchBar *_groupTouchBar;
    NSString *_customizationLabel;
    BOOL _prefersEqualWidths;
    CGFloat _preferredItemWidth;
    NSUserInterfaceLayoutDirection _groupUserInterfaceLayoutDirection;
}
+ (instancetype)groupItemWithIdentifier:(NSTouchBarItemIdentifier)identifier
                                  items:(NSArray<NSTouchBarItem *> *)items {
    NSGroupTouchBarItem *group = [[self alloc] initWithIdentifier:identifier];
    NSTouchBar *bar = [[NSTouchBar alloc] init];
    NSMutableArray<NSTouchBarItemIdentifier> *ids = [NSMutableArray arrayWithCapacity:items.count];
    for (NSTouchBarItem *item in items)
        if (item.identifier.length) [ids addObject:item.identifier];
    bar.templateItems = [NSSet setWithArray:items ?: @[]];
    bar.defaultItemIdentifiers = ids;
    group.groupTouchBar = bar;
    return group;
}
+ (instancetype)alertStyleGroupItemWithIdentifier:(NSTouchBarItemIdentifier)identifier {
    NSGroupTouchBarItem *group = [[self alloc] initWithIdentifier:identifier];
    group.prefersEqualWidths = YES;
    return group;
}
- (instancetype)initWithIdentifier:(NSTouchBarItemIdentifier)identifier {
    if ((self = [super initWithIdentifier:identifier])) {
        _groupTouchBar = [[NSTouchBar alloc] init];
    }
    return self;
}
- (NSTouchBar *)groupTouchBar {
    if (!_groupTouchBar) _groupTouchBar = [[NSTouchBar alloc] init];
    return _groupTouchBar;
}
- (void)setGroupTouchBar:(NSTouchBar *)bar { _groupTouchBar = bar ?: [[NSTouchBar alloc] init]; }
- (NSString *)customizationLabel { return _customizationLabel ?: @""; }
- (void)setCustomizationLabel:(NSString *)label { _customizationLabel = [label copy]; }
- (BOOL)prefersEqualWidths { return _prefersEqualWidths; }
- (void)setPrefersEqualWidths:(BOOL)flag { _prefersEqualWidths = flag; }
- (CGFloat)preferredItemWidth { return _preferredItemWidth; }
- (void)setPreferredItemWidth:(CGFloat)width { _preferredItemWidth = width; }
- (NSUserInterfaceLayoutDirection)groupUserInterfaceLayoutDirection { return _groupUserInterfaceLayoutDirection; }
- (void)setGroupUserInterfaceLayoutDirection:(NSUserInterfaceLayoutDirection)dir {
    _groupUserInterfaceLayoutDirection = dir;
}
- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    if (!coder.allowsKeyedCoding) return;
    if (_groupTouchBar) [coder encodeObject:_groupTouchBar forKey:@"NSGroupTouchBar"];
    if (_customizationLabel) [coder encodeObject:_customizationLabel forKey:@"NSCustomizationLabel"];
    [coder encodeBool:_prefersEqualWidths forKey:@"NSPrefersEqualWidths"];
    [coder encodeDouble:_preferredItemWidth forKey:@"NSPreferredItemWidth"];
    [coder encodeInteger:(NSInteger)_groupUserInterfaceLayoutDirection forKey:@"NSGroupUserInterfaceLayoutDirection"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if (!(self = [super initWithCoder:coder])) return nil;
    if (!coder.allowsKeyedCoding) return self;
    id bar = [coder containsValueForKey:@"NSGroupTouchBar"] ? [coder decodeObjectForKey:@"NSGroupTouchBar"] : nil;
    if ([bar isKindOfClass:[NSTouchBar class]]) _groupTouchBar = bar;
    if ([coder containsValueForKey:@"NSCustomizationLabel"])
        _customizationLabel = [[coder decodeObjectForKey:@"NSCustomizationLabel"] copy];
    if ([coder containsValueForKey:@"NSPrefersEqualWidths"])
        _prefersEqualWidths = [coder decodeBoolForKey:@"NSPrefersEqualWidths"];
    if ([coder containsValueForKey:@"NSPreferredItemWidth"])
        _preferredItemWidth = [coder decodeDoubleForKey:@"NSPreferredItemWidth"];
    if ([coder containsValueForKey:@"NSGroupUserInterfaceLayoutDirection"])
        _groupUserInterfaceLayoutDirection =
            (NSUserInterfaceLayoutDirection)[coder decodeIntegerForKey:@"NSGroupUserInterfaceLayoutDirection"];
    return self;
}
@end

@implementation NSPopoverTouchBarItem {
    NSTouchBar *_popoverTouchBar;
    NSTouchBar *_pressAndHoldTouchBar;
    NSString *_customizationLabel;
    NSView *_collapsedRepresentation;
    NSImage *_collapsedRepresentationImage;
    NSString *_collapsedRepresentationLabel;
    BOOL _showsCloseButton;
}
- (instancetype)initWithIdentifier:(NSTouchBarItemIdentifier)identifier {
    if ((self = [super initWithIdentifier:identifier])) {
        _popoverTouchBar = [[NSTouchBar alloc] init];
        _showsCloseButton = YES;
    }
    return self;
}
- (NSTouchBar *)popoverTouchBar {
    if (!_popoverTouchBar) _popoverTouchBar = [[NSTouchBar alloc] init];
    return _popoverTouchBar;
}
- (void)setPopoverTouchBar:(NSTouchBar *)bar { _popoverTouchBar = bar ?: [[NSTouchBar alloc] init]; }
- (NSTouchBar *)pressAndHoldTouchBar { return _pressAndHoldTouchBar; }
- (void)setPressAndHoldTouchBar:(NSTouchBar *)bar { _pressAndHoldTouchBar = bar; }
- (NSString *)customizationLabel { return _customizationLabel ?: @""; }
- (void)setCustomizationLabel:(NSString *)label { _customizationLabel = [label copy]; }
- (NSView *)collapsedRepresentation {
    if (!_collapsedRepresentation) {
        NSButton *b = [NSButton buttonWithTitle:_collapsedRepresentationLabel ?: @""
                                         target:self action:@selector(showPopover:)];
        if (_collapsedRepresentationImage) b.image = _collapsedRepresentationImage;
        _collapsedRepresentation = b;
    }
    return _collapsedRepresentation;
}
- (void)setCollapsedRepresentation:(NSView *)view { _collapsedRepresentation = view; }
- (NSImage *)collapsedRepresentationImage { return _collapsedRepresentationImage; }
- (void)setCollapsedRepresentationImage:(NSImage *)image {
    _collapsedRepresentationImage = image;
    if ([_collapsedRepresentation isKindOfClass:[NSButton class]])
        ((NSButton *)_collapsedRepresentation).image = image;
}
- (NSString *)collapsedRepresentationLabel { return _collapsedRepresentationLabel; }
- (void)setCollapsedRepresentationLabel:(NSString *)label {
    _collapsedRepresentationLabel = [label copy];
    if ([_collapsedRepresentation isKindOfClass:[NSButton class]])
        ((NSButton *)_collapsedRepresentation).title = _collapsedRepresentationLabel ?: @"";
}
- (BOOL)showsCloseButton { return _showsCloseButton; }
- (void)setShowsCloseButton:(BOOL)flag { _showsCloseButton = flag; }
- (void)showPopover:(id)sender { (void)sender; }
- (void)dismissPopover:(id)sender { (void)sender; }
- (NSGestureRecognizer *)makeStandardActivatePopoverGestureRecognizer {
    return [[NSClickGestureRecognizer alloc] initWithTarget:self action:@selector(showPopover:)];
}
- (void)encodeWithCoder:(NSCoder *)coder {
    [super encodeWithCoder:coder];
    if (!coder.allowsKeyedCoding) return;
    if (_popoverTouchBar) [coder encodeObject:_popoverTouchBar forKey:@"NSPopoverTouchBar"];
    if (_pressAndHoldTouchBar) [coder encodeObject:_pressAndHoldTouchBar forKey:@"NSPressAndHoldTouchBar"];
    if (_customizationLabel) [coder encodeObject:_customizationLabel forKey:@"NSCustomizationLabel"];
    if (_collapsedRepresentationLabel)
        [coder encodeObject:_collapsedRepresentationLabel forKey:@"NSCollapsedRepresentationLabel"];
    [coder encodeBool:_showsCloseButton forKey:@"NSShowsCloseButton"];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if (!(self = [super initWithCoder:coder])) return nil;
    if (!coder.allowsKeyedCoding) return self;
    id pop = [coder containsValueForKey:@"NSPopoverTouchBar"] ? [coder decodeObjectForKey:@"NSPopoverTouchBar"] : nil;
    if ([pop isKindOfClass:[NSTouchBar class]]) _popoverTouchBar = pop;
    id pah = [coder containsValueForKey:@"NSPressAndHoldTouchBar"]
                 ? [coder decodeObjectForKey:@"NSPressAndHoldTouchBar"] : nil;
    if ([pah isKindOfClass:[NSTouchBar class]]) _pressAndHoldTouchBar = pah;
    if ([coder containsValueForKey:@"NSCustomizationLabel"])
        _customizationLabel = [[coder decodeObjectForKey:@"NSCustomizationLabel"] copy];
    if ([coder containsValueForKey:@"NSCollapsedRepresentationLabel"])
        _collapsedRepresentationLabel = [[coder decodeObjectForKey:@"NSCollapsedRepresentationLabel"] copy];
    if ([coder containsValueForKey:@"NSShowsCloseButton"])
        _showsCloseButton = [coder decodeBoolForKey:@"NSShowsCloseButton"];
    return self;
}
@end

/* ---- the names of its images ---- */

NSImageName const NSImageNameTouchBarAddDetailTemplate = @"NSTouchBarAddDetailTemplate";
NSImageName const NSImageNameTouchBarAddTemplate = @"NSTouchBarAddTemplate";
NSImageName const NSImageNameTouchBarAlarmTemplate = @"NSTouchBarAlarmTemplate";
NSImageName const NSImageNameTouchBarAudioInputMuteTemplate = @"NSTouchBarAudioInputMuteTemplate";
NSImageName const NSImageNameTouchBarAudioInputTemplate = @"NSTouchBarAudioInputTemplate";
NSImageName const NSImageNameTouchBarAudioOutputMuteTemplate = @"NSTouchBarAudioOutputMuteTemplate";
NSImageName const NSImageNameTouchBarAudioOutputVolumeHighTemplate = @"NSTouchBarAudioOutputVolumeHighTemplate";
NSImageName const NSImageNameTouchBarAudioOutputVolumeLowTemplate = @"NSTouchBarAudioOutputVolumeLowTemplate";
NSImageName const NSImageNameTouchBarAudioOutputVolumeMediumTemplate = @"NSTouchBarAudioOutputVolumeMediumTemplate";
NSImageName const NSImageNameTouchBarAudioOutputVolumeOffTemplate = @"NSTouchBarAudioOutputVolumeOffTemplate";
NSImageName const NSImageNameTouchBarBookmarksTemplate = @"NSTouchBarBookmarksTemplate";
NSImageName const NSImageNameTouchBarColorPickerFill = @"NSTouchBarColorPickerFill";
NSImageName const NSImageNameTouchBarCommunicationAudioTemplate = @"NSTouchBarCommunicationAudioTemplate";
NSImageName const NSImageNameTouchBarComposeTemplate = @"NSTouchBarComposeTemplate";
NSImageName const NSImageNameTouchBarDeleteTemplate = @"NSTouchBarDeleteTemplate";
NSImageName const NSImageNameTouchBarDownloadTemplate = @"NSTouchBarDownloadTemplate";
NSImageName const NSImageNameTouchBarEnterFullScreenTemplate = @"NSTouchBarEnterFullScreenTemplate";
NSImageName const NSImageNameTouchBarExitFullScreenTemplate = @"NSTouchBarExitFullScreenTemplate";
NSImageName const NSImageNameTouchBarFastForwardTemplate = @"NSTouchBarFastForwardTemplate";
NSImageName const NSImageNameTouchBarFolderCopyToTemplate = @"NSTouchBarFolderCopyToTemplate";
NSImageName const NSImageNameTouchBarFolderMoveToTemplate = @"NSTouchBarFolderMoveToTemplate";
NSImageName const NSImageNameTouchBarFolderTemplate = @"NSTouchBarFolderTemplate";
NSImageName const NSImageNameTouchBarGetInfoTemplate = @"NSTouchBarGetInfoTemplate";
NSImageName const NSImageNameTouchBarGoBackTemplate = @"NSTouchBarGoBackTemplate";
NSImageName const NSImageNameTouchBarGoDownTemplate = @"NSTouchBarGoDownTemplate";
NSImageName const NSImageNameTouchBarGoForwardTemplate = @"NSTouchBarGoForwardTemplate";
NSImageName const NSImageNameTouchBarGoUpTemplate = @"NSTouchBarGoUpTemplate";
NSImageName const NSImageNameTouchBarHistoryTemplate = @"NSTouchBarHistoryTemplate";
NSImageName const NSImageNameTouchBarListViewTemplate = @"NSTouchBarListViewTemplate";
NSImageName const NSImageNameTouchBarNewFolderTemplate = @"NSTouchBarNewFolderTemplate";
NSImageName const NSImageNameTouchBarOpenInBrowserTemplate = @"NSTouchBarOpenInBrowserTemplate";
NSImageName const NSImageNameTouchBarPauseTemplate = @"NSTouchBarPauseTemplate";
NSImageName const NSImageNameTouchBarPlayheadTemplate = @"NSTouchBarPlayheadTemplate";
NSImageName const NSImageNameTouchBarPlayPauseTemplate = @"NSTouchBarPlayPauseTemplate";
NSImageName const NSImageNameTouchBarPlayTemplate = @"NSTouchBarPlayTemplate";
NSImageName const NSImageNameTouchBarQuickLookTemplate = @"NSTouchBarQuickLookTemplate";
NSImageName const NSImageNameTouchBarRecordStartTemplate = @"NSTouchBarRecordStartTemplate";
NSImageName const NSImageNameTouchBarRecordStopTemplate = @"NSTouchBarRecordStopTemplate";
NSImageName const NSImageNameTouchBarRefreshTemplate = @"NSTouchBarRefreshTemplate";
NSImageName const NSImageNameTouchBarRewindTemplate = @"NSTouchBarRewindTemplate";
NSImageName const NSImageNameTouchBarRotateLeftTemplate = @"NSTouchBarRotateLeftTemplate";
NSImageName const NSImageNameTouchBarRotateRightTemplate = @"NSTouchBarRotateRightTemplate";
NSImageName const NSImageNameTouchBarSearchTemplate = @"NSTouchBarSearchTemplate";
NSImageName const NSImageNameTouchBarShareTemplate = @"NSTouchBarShareTemplate";
NSImageName const NSImageNameTouchBarSidebarTemplate = @"NSTouchBarSidebarTemplate";
NSImageName const NSImageNameTouchBarSkipAheadTemplate = @"NSTouchBarSkipAheadTemplate";
NSImageName const NSImageNameTouchBarSkipBackTemplate = @"NSTouchBarSkipBackTemplate";
NSImageName const NSImageNameTouchBarSkipToEndTemplate = @"NSTouchBarSkipToEndTemplate";
NSImageName const NSImageNameTouchBarSkipToStartTemplate = @"NSTouchBarSkipToStartTemplate";
NSImageName const NSImageNameTouchBarSlideshowTemplate = @"NSTouchBarSlideshowTemplate";
NSImageName const NSImageNameTouchBarTagIconTemplate = @"NSTouchBarTagIconTemplate";
NSImageName const NSImageNameTouchBarTextBoldTemplate = @"NSTouchBarTextBoldTemplate";
NSImageName const NSImageNameTouchBarTextBoxTemplate = @"NSTouchBarTextBoxTemplate";
NSImageName const NSImageNameTouchBarTextCenterAlignTemplate = @"NSTouchBarTextCenterAlignTemplate";
NSImageName const NSImageNameTouchBarTextItalicTemplate = @"NSTouchBarTextItalicTemplate";
NSImageName const NSImageNameTouchBarTextJustifiedAlignTemplate = @"NSTouchBarTextJustifiedAlignTemplate";
NSImageName const NSImageNameTouchBarTextLeftAlignTemplate = @"NSTouchBarTextLeftAlignTemplate";
NSImageName const NSImageNameTouchBarTextListTemplate = @"NSTouchBarTextListTemplate";
NSImageName const NSImageNameTouchBarTextRightAlignTemplate = @"NSTouchBarTextRightAlignTemplate";
NSImageName const NSImageNameTouchBarTextStrikethroughTemplate = @"NSTouchBarTextStrikethroughTemplate";
NSImageName const NSImageNameTouchBarTextUnderlineTemplate = @"NSTouchBarTextUnderlineTemplate";
NSImageName const NSImageNameTouchBarUserAddTemplate = @"NSTouchBarUserAddTemplate";
NSImageName const NSImageNameTouchBarUserGroupTemplate = @"NSTouchBarUserGroupTemplate";
NSImageName const NSImageNameTouchBarUserTemplate = @"NSTouchBarUserTemplate";
NSImageName const NSImageNameTouchBarVolumeDownTemplate = @"NSTouchBarVolumeDownTemplate";
NSImageName const NSImageNameTouchBarVolumeUpTemplate = @"NSTouchBarVolumeUpTemplate";
