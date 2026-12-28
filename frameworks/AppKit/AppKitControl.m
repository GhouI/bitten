/* NSControl: a value, its text and formatter, and a target and action. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "AppKitFieldEditor.h"
#import "AppKitNibCoder.h"
#import "AppKitAssociated.h"

NSString *const NSControlTextDidChangeNotification = @"NSControlTextDidChangeNotification";

@implementation NSControl {
    NSString *_stringValue;
    id _objectValue;                   /* what the string stands for, once known */
    NSFont *_font;
    BOOL _disabled;
    NSEventMask _actionMask;
    id _formatter;
    NSInteger _baseWritingDirection;
}
@synthesize target = _target, action = _action;
- (NSFormatter *)formatter { return _formatter; }
- (void)setFormatter:(NSFormatter *)f { _formatter = f; }
- (NSInteger)baseWritingDirection { return _baseWritingDirection; }
- (void)setBaseWritingDirection:(NSInteger)d { _baseWritingDirection = d; }
- (NSInteger)sendActionOn:(NSEventMask)mask {
    NSInteger prev = (NSInteger)_actionMask;
    _actionMask = mask;
    return prev;
}
- (NSEventMask)_bn_actionMask { return _actionMask; }
- (BOOL)isEnabled { return !_disabled; }
- (void)setEnabled:(BOOL)enabled {
    if (_disabled == !enabled) return;
    _disabled = !enabled;
    self.needsDisplay = YES;
}
- (NSString *)stringValue { return _stringValue ?: @""; }
- (void)setStringValue:(NSString *)s {
    _stringValue = [s copy];
    _objectValue = nil;
    self.needsDisplay = YES;
}
/* The value itself. A formatter makes the string shown for it, and reads
 * it back from a string. */
- (id)objectValue {
    NSString *s = self.stringValue;
    if (_objectValue) return _objectValue;
    id value = nil;
    if (_formatter && [_formatter respondsToSelector:@selector(getObjectValue:forString:errorDescription:)] &&
        [(NSObject *)_formatter getObjectValue:&value forString:s errorDescription:NULL] && value)
        return value;
    return s;
}
- (void)setObjectValue:(id)v {
    if ([v isKindOfClass:[NSAttributedString class]]) {
        self.attributedStringValue = v;
        return;
    }
    NSString *s = v && _formatter ? [(id)_formatter stringForObjectValue:v] : nil;
    if (!s) s = [v isKindOfClass:[NSString class]] ? v : [v description] ?: @"";
    self.stringValue = s;
    _objectValue = [v isKindOfClass:[NSString class]] ? nil
                 : [v respondsToSelector:@selector(copyWithZone:)] ? [v copy] : v;
}
- (void)_bn_storeObject:(id)object string:(NSString *)string {
    self.stringValue = string;
    _objectValue = [object isKindOfClass:[NSString class]] ? nil : object;
}
- (id)_bn_number {
    id v = self.objectValue;
    return [v respondsToSelector:@selector(doubleValue)] ? v : self.stringValue;
}
- (double)doubleValue { return [[self _bn_number] doubleValue]; }
- (void)setDoubleValue:(double)v { self.objectValue = @(v); }
- (float)floatValue { return [[self _bn_number] floatValue]; }
- (void)setFloatValue:(float)v { self.objectValue = @(v); }
- (NSInteger)integerValue { return [[self _bn_number] integerValue]; }
- (void)setIntegerValue:(NSInteger)v { self.objectValue = @(v); }
- (int)intValue { return [[self _bn_number] intValue]; }
- (void)setIntValue:(int)v { self.objectValue = @(v); }
- (void)takeStringValueFrom:(id)sender { self.stringValue = [sender stringValue]; }
- (void)takeObjectValueFrom:(id)sender { self.objectValue = [sender objectValue]; }
- (void)takeDoubleValueFrom:(id)sender { self.doubleValue = [sender doubleValue]; }
- (void)takeFloatValueFrom:(id)sender { self.doubleValue = [sender floatValue]; }
- (void)takeIntegerValueFrom:(id)sender { self.integerValue = [sender integerValue]; }
- (void)takeIntValueFrom:(id)sender { self.integerValue = [sender intValue]; }
- (NSFont *)font { return _font ?: [NSFont systemFontOfSize:[NSFont systemFontSize]]; }
- (void)setFont:(NSFont *)font { _font = font; }
/* The size the control wants within `size` (its fitting size). */
- (NSSize)sizeThatFits:(NSSize)size {
    NSSize s = self.fittingSize;
    return NSMakeSize(MIN(s.width, size.width), MIN(s.height, size.height));
}
@end

/* The cell class set for a control class (cells: AppKitCells.m). */
@implementation NSControl (BittenCellClass)
+ (void)setCellClass:(Class)c { objc_setAssociatedObject(self, @selector(cellClass), c, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (BOOL)isContinuous { return [objc_getAssociatedObject(self, @selector(isContinuous)) boolValue]; }
- (void)setContinuous:(BOOL)b {
    objc_setAssociatedObject(self, @selector(isContinuous), @(b), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
@end

@implementation NSTokenField (BittenControl)
ASSOC_PROPERTY(NSCharacterSet *, _bn_tokenizing, _bn_setTokenizing, OBJC_ASSOCIATION_RETAIN_NONATOMIC)
- (NSCharacterSet *)tokenizingCharacterSet { return [self _bn_tokenizing] ?: [[self class] defaultTokenizingCharacterSet]; }
- (void)setTokenizingCharacterSet:(NSCharacterSet *)s { [self _bn_setTokenizing:s]; }
+ (NSCharacterSet *)defaultTokenizingCharacterSet { return [NSCharacterSet characterSetWithCharactersInString:@","]; }
ASSOC_PROPERTY(NSNumber *, _bn_delay, _bn_setDelay, OBJC_ASSOCIATION_RETAIN_NONATOMIC)
- (NSTimeInterval)completionDelay { return [self _bn_delay].doubleValue; }
- (void)setCompletionDelay:(NSTimeInterval)d { [self _bn_setDelay:@(d)]; }
+ (NSTimeInterval)defaultCompletionDelay { return 0; }
@end
