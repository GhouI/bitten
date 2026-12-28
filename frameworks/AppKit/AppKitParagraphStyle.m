/* NSParagraphStyle, its mutable form and NSTextTab. */
#import <AppKit/AppKit.h>
#import "AppKitAssociated.h"

NSTextTabOptionKey const NSTabColumnTerminatorsAttributeName = @"NSTabColumnTerminatorsAttributeName";

@implementation NSTextTab {
    NSTextAlignment _alignment;
    CGFloat _location;
    NSDictionary *_options;
}
+ (BOOL)supportsSecureCoding { return YES; }
+ (NSCharacterSet *)columnTerminatorsForLocale:(NSLocale *)locale {
    NSNumberFormatter *formatter = [NSNumberFormatter new];
    if (locale) formatter.locale = locale;
    NSString *point = formatter.decimalSeparator;
    return [NSCharacterSet characterSetWithCharactersInString:point.length ? point : @"."];
}
- (instancetype)initWithTextAlignment:(NSTextAlignment)alignment location:(CGFloat)location options:(NSDictionary *)options {
    if ((self = [super init])) {
        _alignment = alignment;
        _location = location;
        _options = [options copy] ?: @{};
    }
    return self;
}
/* A decimal tab is a right-aligned one that ends its column at the decimal point. */
- (instancetype)initWithType:(NSTextTabType)type location:(CGFloat)location {
    NSTextAlignment alignment = type == NSLeftTabStopType     ? NSTextAlignmentLeft
                                : type == NSCenterTabStopType ? NSTextAlignmentCenter
                                                              : NSTextAlignmentRight;
    return [self initWithTextAlignment:alignment location:location
                               options:type == NSDecimalTabStopType
                                           ? @{NSTabColumnTerminatorsAttributeName : [NSTextTab columnTerminatorsForLocale:nil]}
                                           : @{}];
}
/* The type says less than the alignment does, and is there for archives that
 * have only it. Terminators, the one option there is, go as their characters. */
- (instancetype)initWithCoder:(NSCoder *)c {
    NSTextTabType type = (NSTextTabType)[c decodeIntegerForKey:@"NSTabType"];
    CGFloat location = [c decodeDoubleForKey:@"NSLocation"];
    if (![c containsValueForKey:@"BNAlignment"]) return [self initWithType:type location:location];
    NSString *ends = [c decodeObjectOfClass:NSString.class forKey:@"BNTerminators"];
    return [self initWithTextAlignment:(NSTextAlignment)[c decodeIntegerForKey:@"BNAlignment"] location:location
                               options:ends ? @{NSTabColumnTerminatorsAttributeName : [NSCharacterSet characterSetWithCharactersInString:ends]}
                                            : @{}];
}
- (void)encodeWithCoder:(NSCoder *)c {
    [c encodeInteger:(NSInteger)self.tabStopType forKey:@"NSTabType"];
    [c encodeDouble:_location forKey:@"NSLocation"];
    [c encodeInteger:(NSInteger)_alignment forKey:@"BNAlignment"];
    NSCharacterSet *ends = _options[NSTabColumnTerminatorsAttributeName];
    if (!ends) return;
    NSMutableString *characters = [NSMutableString string];
    for (unsigned u = 0; u < 0x10000; u++) {
        unichar one = (unichar)u;
        if ((one < 0xd800 || one > 0xdfff) && [ends characterIsMember:one])
            [characters appendString:[NSString stringWithCharacters:&one length:1]];
    }
    [c encodeObject:characters forKey:@"BNTerminators"];
}
- (NSTextAlignment)alignment { return _alignment; }
- (CGFloat)location { return _location; }
- (NSDictionary *)options { return _options; }
- (NSTextTabType)tabStopType {
    if (_alignment == NSTextAlignmentCenter) return NSCenterTabStopType;
    if (_alignment != NSTextAlignmentRight) return NSLeftTabStopType;
    return _options[NSTabColumnTerminatorsAttributeName] ? NSDecimalTabStopType : NSRightTabStopType;
}
- (id)copyWithZone:(NSZone *)zone { return self; } /* immutable */
- (BOOL)isEqual:(id)object {
    if (![object isKindOfClass:NSTextTab.class]) return NO;
    NSTextTab *tab = object;
    return tab->_alignment == _alignment && tab->_location == _location && [tab->_options isEqual:_options];
}
- (NSUInteger)hash { return (NSUInteger)_location * 31 + (NSUInteger)_alignment; }
@end

@implementation NSParagraphStyle {
  @protected
    NSTextAlignment _alignment;
    NSLineBreakMode _lineBreakMode;
    CGFloat _lineSpacing, _paragraphSpacing, _paragraphSpacingBefore, _headIndent, _tailIndent, _firstLineHeadIndent,
        _minimumLineHeight, _maximumLineHeight, _lineHeightMultiple, _defaultTabInterval, _hyphenationFactor;
    NSWritingDirection _baseWritingDirection;
    NSArray *_tabStops;
    BOOL _allowsDefaultTighteningForTruncation;
}
+ (NSParagraphStyle *)defaultParagraphStyle {
    static NSParagraphStyle *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [[NSParagraphStyle alloc] init]; });
    return s;
}
+ (NSWritingDirection)defaultWritingDirectionForLanguage:(NSString *)language { return NSWritingDirectionLeftToRight; }
- (instancetype)init {
    self = [super init];
    _alignment = NSTextAlignmentNatural;
    _baseWritingDirection = NSWritingDirectionNatural;
    _tabStops = @[];
    _defaultTabInterval = 28;
    return self;
}
#define GET(type, name, ivar) - (type)name { return ivar; }
GET(NSTextAlignment, alignment, _alignment)
GET(NSLineBreakMode, lineBreakMode, _lineBreakMode)
GET(CGFloat, lineSpacing, _lineSpacing)
GET(CGFloat, paragraphSpacing, _paragraphSpacing)
GET(CGFloat, paragraphSpacingBefore, _paragraphSpacingBefore)
GET(CGFloat, headIndent, _headIndent)
GET(CGFloat, tailIndent, _tailIndent)
GET(CGFloat, firstLineHeadIndent, _firstLineHeadIndent)
GET(CGFloat, minimumLineHeight, _minimumLineHeight)
GET(CGFloat, maximumLineHeight, _maximumLineHeight)
GET(CGFloat, lineHeightMultiple, _lineHeightMultiple)
GET(CGFloat, defaultTabInterval, _defaultTabInterval)
GET(float, hyphenationFactor, (float)_hyphenationFactor)
GET(NSWritingDirection, baseWritingDirection, _baseWritingDirection)
GET(NSArray *, tabStops, _tabStops)
GET(BOOL, allowsDefaultTighteningForTruncation, _allowsDefaultTighteningForTruncation)
#undef GET
- (id)copyWithZone:(NSZone *)zone {
    NSParagraphStyle *p = [[NSParagraphStyle alloc] init];
    [p _bn_take:self];
    return p;
}
- (id)mutableCopyWithZone:(NSZone *)zone {
    NSMutableParagraphStyle *p = [[NSMutableParagraphStyle alloc] init];
    [p _bn_take:self];
    return p;
}
- (void)_bn_take:(NSParagraphStyle *)o {
    _alignment = o->_alignment;
    _lineBreakMode = o->_lineBreakMode;
    _lineSpacing = o->_lineSpacing;
    _paragraphSpacing = o->_paragraphSpacing;
    _paragraphSpacingBefore = o->_paragraphSpacingBefore;
    _headIndent = o->_headIndent;
    _tailIndent = o->_tailIndent;
    _firstLineHeadIndent = o->_firstLineHeadIndent;
    _minimumLineHeight = o->_minimumLineHeight;
    _maximumLineHeight = o->_maximumLineHeight;
    _lineHeightMultiple = o->_lineHeightMultiple;
    _defaultTabInterval = o->_defaultTabInterval;
    _hyphenationFactor = o->_hyphenationFactor;
    _baseWritingDirection = o->_baseWritingDirection;
    _tabStops = [o->_tabStops copy];
    _allowsDefaultTighteningForTruncation = o->_allowsDefaultTighteningForTruncation;
}
- (BOOL)isEqual:(id)o {
    if (![o isKindOfClass:[NSParagraphStyle class]]) return NO;
    NSParagraphStyle *p = o;
    return p->_alignment == _alignment && p->_lineBreakMode == _lineBreakMode && p->_lineSpacing == _lineSpacing &&
           p->_paragraphSpacing == _paragraphSpacing && p->_headIndent == _headIndent &&
           p->_tailIndent == _tailIndent && p->_firstLineHeadIndent == _firstLineHeadIndent &&
           p->_minimumLineHeight == _minimumLineHeight && p->_maximumLineHeight == _maximumLineHeight &&
           p->_lineHeightMultiple == _lineHeightMultiple && [p->_tabStops isEqual:_tabStops];
}
- (NSUInteger)hash { return (NSUInteger)_alignment * 31 + (NSUInteger)_lineBreakMode; }
- (float)tighteningFactorForTruncation {
    NSNumber *n = assoc(self, @selector(tighteningFactorForTruncation));
    return n ? n.floatValue : 0.05f;
}
@end

@implementation NSMutableParagraphStyle
#define SET(type, sel, ivar) - (void)sel:(type)v { ivar = v; }
SET(NSTextAlignment, setAlignment, _alignment)
SET(NSLineBreakMode, setLineBreakMode, _lineBreakMode)
SET(CGFloat, setLineSpacing, _lineSpacing)
SET(CGFloat, setParagraphSpacing, _paragraphSpacing)
SET(CGFloat, setParagraphSpacingBefore, _paragraphSpacingBefore)
SET(CGFloat, setHeadIndent, _headIndent)
SET(CGFloat, setTailIndent, _tailIndent)
SET(CGFloat, setFirstLineHeadIndent, _firstLineHeadIndent)
SET(CGFloat, setMinimumLineHeight, _minimumLineHeight)
SET(CGFloat, setMaximumLineHeight, _maximumLineHeight)
SET(CGFloat, setLineHeightMultiple, _lineHeightMultiple)
SET(CGFloat, setDefaultTabInterval, _defaultTabInterval)
SET(NSWritingDirection, setBaseWritingDirection, _baseWritingDirection)
SET(BOOL, setAllowsDefaultTighteningForTruncation, _allowsDefaultTighteningForTruncation)
#undef SET
- (void)setHyphenationFactor:(float)f { _hyphenationFactor = f; }
- (void)setTabStops:(NSArray *)t { _tabStops = [t copy] ?: @[]; }
- (void)addTabStop:(NSTextTab *)tab {
    NSUInteger at = 0;
    while (at < _tabStops.count && ((NSTextTab *)_tabStops[at]).location <= tab.location) at++;
    NSMutableArray *stops = [_tabStops mutableCopy];
    [stops insertObject:tab atIndex:at];
    _tabStops = [stops copy];
}
- (void)removeTabStop:(NSTextTab *)tab {
    NSMutableArray *stops = [_tabStops mutableCopy];
    [stops removeObject:tab];
    _tabStops = [stops copy];
}
- (void)setParagraphStyle:(NSParagraphStyle *)p { [self _bn_take:p]; }
- (void)setTighteningFactorForTruncation:(float)f { set_assoc(self, @selector(tighteningFactorForTruncation), @(f)); }
@end
