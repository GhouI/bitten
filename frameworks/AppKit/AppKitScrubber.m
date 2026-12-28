/* NSScrubber and the Touch Bar items that hold controls. There is no Touch
 * Bar to show them on; they keep what the program sets and call back when it
 * changes the selection, so an app can build its bar. */
#import <AppKit/AppKit.h>
#import <objc/message.h>

@class NSColorList;

@interface NSScrubberSelectionStyle : NSObject <NSCoding>
@end
@implementation NSScrubberSelectionStyle
+ (NSScrubberSelectionStyle *)outlineOverlayStyle {
    static NSScrubberSelectionStyle *style;
    if (!style) style = [NSScrubberSelectionStyle new];
    return style;
}
+ (NSScrubberSelectionStyle *)roundedBackgroundStyle {
    static NSScrubberSelectionStyle *style;
    if (!style) style = [NSScrubberSelectionStyle new];
    return style;
}
- (instancetype)initWithCoder:(NSCoder *)coder { return [self init]; }
- (void)encodeWithCoder:(NSCoder *)coder {}
- (NSView *)makeSelectionView { return nil; }
@end

@interface NSScrubberArrangedView : NSView
@property (getter=isSelected) BOOL selected;
@property (getter=isHighlighted) BOOL highlighted;
@end
@implementation NSScrubberArrangedView
- (void)applyLayoutAttributes:(id)attributes {}
@end
@interface NSScrubberSelectionView : NSScrubberArrangedView
@end
@implementation NSScrubberSelectionView
@end
@interface NSScrubberItemView : NSScrubberArrangedView
@end
@implementation NSScrubberItemView
@end
@interface NSScrubberTextItemView : NSScrubberItemView
@property (readonly, strong) NSTextField *textField;
@end
@implementation NSScrubberTextItemView
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _textField = [NSTextField labelWithString:@""];
        [self addSubview:_textField];
    }
    return self;
}
- (NSString *)title { return _textField.stringValue; }
- (void)setTitle:(NSString *)title { _textField.stringValue = title ?: @""; }
@end
@interface NSScrubberImageItemView : NSScrubberItemView
@property (readonly, strong) NSImageView *imageView;
@property NSInteger imageAlignment;
@end
@implementation NSScrubberImageItemView
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _imageView = [[NSImageView alloc] initWithFrame:self.bounds];
        [self addSubview:_imageView];
    }
    return self;
}
- (NSImage *)image { return _imageView.image; }
- (void)setImage:(NSImage *)image { _imageView.image = image; }
@end

@interface NSScrubber : NSView
@property (weak) id dataSource, delegate;
@property (strong) id scrubberLayout;
@property NSInteger mode, itemAlignment;
@property (getter=isContinuous) BOOL continuous;
@property BOOL floatsSelectionViews, showsArrowButtons, showsAdditionalContentIndicators;
@property (strong) NSScrubberSelectionStyle *selectionBackgroundStyle, *selectionOverlayStyle;
@property (copy) NSColor *backgroundColor;
@property (strong) NSView *backgroundView;
@property (nonatomic) NSInteger selectedIndex;
@property (readonly) NSInteger highlightedIndex;
@end
@implementation NSScrubber {
    NSMutableDictionary<NSString *, Class> *_classes;
    NSInteger _count;
}
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _classes = [NSMutableDictionary dictionary];
        _selectedIndex = _highlightedIndex = -1;
    }
    return self;
}
- (void)registerClass:(Class)cls forItemIdentifier:(NSString *)identifier {
    if (identifier) _classes[identifier] = cls;
}
- (void)registerNib:(NSNib *)nib forItemIdentifier:(NSString *)identifier {}
- (NSScrubberItemView *)makeItemWithIdentifier:(NSString *)identifier owner:(id)owner {
    NSScrubberItemView *view = [[_classes[identifier] alloc] initWithFrame:NSZeroRect];
    view.identifier = identifier;
    return view;
}
- (void)reloadData {
    id source = _dataSource;
    _count = [source respondsToSelector:@selector(numberOfItemsForScrubber:)]
                 ? ((NSInteger (*)(id, SEL, id))objc_msgSend)(source, @selector(numberOfItemsForScrubber:), self) : 0;
    if (_selectedIndex >= _count) _selectedIndex = -1;
}
- (NSInteger)numberOfItems { return _count; }
- (void)setSelectedIndex:(NSInteger)index { _selectedIndex = index >= 0 && index < _count ? index : -1; }
- (void)performSequentialBatchUpdates:(void (^)(void))updates { if (updates) updates(); }
- (void)insertItemsAtIndexes:(NSIndexSet *)indexes { _count += (NSInteger)indexes.count; }
- (void)removeItemsAtIndexes:(NSIndexSet *)indexes { _count -= (NSInteger)indexes.count; }
- (void)reloadItemsAtIndexes:(NSIndexSet *)indexes {}
- (void)scrollItemAtIndex:(NSInteger)index toAlignment:(NSInteger)alignment {}
- (id)itemViewForItemAtIndex:(NSInteger)index { return nil; }
@end

@interface NSSliderTouchBarItem : NSTouchBarItem
@property (strong) NSView *view;
@property (strong) NSSlider *slider;
@property (copy) NSString *label, *customizationLabel;
@property (weak) id target;
@property SEL action;
@end
@implementation NSSliderTouchBarItem
@synthesize view = _view, customizationLabel = _customizationLabel;
- (instancetype)initWithIdentifier:(NSTouchBarItemIdentifier)identifier {
    if ((self = [super initWithIdentifier:identifier])) {
        _slider = [[NSSlider alloc] initWithFrame:NSMakeRect(0, 0, 200, 30)];
        _slider.target = self;
        _slider.action = @selector(_bnSlid:);
        _view = _slider;
    }
    return self;
}
- (void)_bnSlid:(id)sender {
    if (_action) [NSApp sendAction:_action to:_target from:self];
}
- (double)doubleValue { return _slider.doubleValue; }
- (void)setDoubleValue:(double)v { _slider.doubleValue = v; }
@end

@interface NSColorPickerTouchBarItem : NSTouchBarItem
@property (copy) NSColor *color;
@property (copy) NSString *customizationLabel;
@property (getter=isEnabled) BOOL enabled;
@property BOOL showsAlpha;
@property (strong) NSColorList *colorList;
@property (weak) id target;
@property SEL action;
@end
@implementation NSColorPickerTouchBarItem
@synthesize customizationLabel = _customizationLabel;
+ (instancetype)colorPickerWithIdentifier:(NSString *)identifier { return [[self alloc] initWithIdentifier:identifier]; }
+ (instancetype)textColorPickerWithIdentifier:(NSString *)identifier { return [self colorPickerWithIdentifier:identifier]; }
+ (instancetype)strokeColorPickerWithIdentifier:(NSString *)identifier { return [self colorPickerWithIdentifier:identifier]; }
+ (instancetype)colorPickerWithIdentifier:(NSString *)identifier buttonImage:(NSImage *)image {
    return [self colorPickerWithIdentifier:identifier];
}
- (instancetype)initWithIdentifier:(NSTouchBarItemIdentifier)identifier {
    if ((self = [super initWithIdentifier:identifier])) {
        _color = [NSColor blackColor];
        _enabled = YES;
    }
    return self;
}
@end

@interface NSCandidateListTouchBarItem : NSTouchBarItem
@property (weak) id client, delegate;
@property (getter=isCollapsed) BOOL collapsed;
@property BOOL allowsCollapsing, allowsTextInputContextCandidates;
@property (copy) NSString *customizationLabel;
@property (copy) NSAttributedString * (^attributedStringForCandidate)(id, NSInteger);
@property (readonly, copy) NSArray *candidates;
@end
@implementation NSCandidateListTouchBarItem
@synthesize customizationLabel = _customizationLabel;
- (BOOL)isCandidateListVisible { return NO; }
- (void)updateWithInsertionPointVisibility:(BOOL)visible {}
- (void)setCandidates:(NSArray *)candidates forSelectedRange:(NSRange)range inString:(NSString *)s {
    _candidates = [candidates copy];
}
@end
