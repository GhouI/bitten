/* NSColorList, and the system colours by catalog name. */
#import <AppKit/AppKit.h>
#import <objc/message.h>

@interface NSColorList : NSObject
@property (readonly, copy) NSString *name;
@end
@implementation NSColorList {
    NSMutableArray<NSString *> *_keys;
    NSMutableDictionary<NSString *, NSColor *> *_colors;
}
+ (NSArray<NSColorList *> *)availableColorLists { return @[]; }
+ (NSColorList *)colorListNamed:(NSString *)name { return nil; }
- (instancetype)init { return [self initWithName:@""]; }
- (instancetype)initWithName:(NSString *)name {
    if ((self = [super init])) {
        _name = [name copy];
        _keys = [NSMutableArray array];
        _colors = [NSMutableDictionary dictionary];
    }
    return self;
}
- (NSArray<NSString *> *)allKeys { return [_keys copy]; }
- (BOOL)isEditable { return YES; }
- (NSColor *)colorWithKey:(NSString *)key { return key ? _colors[key] : nil; }
- (void)setColor:(NSColor *)color forKey:(NSString *)key {
    if (!_colors[key]) [_keys addObject:key];
    _colors[key] = color;
}
- (void)insertColor:(NSColor *)color key:(NSString *)key atIndex:(NSUInteger)index {
    [_keys removeObject:key];
    [_keys insertObject:key atIndex:MIN(index, _keys.count)];
    _colors[key] = color;
}
- (void)removeColorWithKey:(NSString *)key {
    [_keys removeObject:key];
    [_colors removeObjectForKey:key];
}
@end

@implementation NSColor (BittenCatalog)
/* The System catalog's names are the names of the class methods. */
+ (NSColor *)colorWithCatalogName:(NSString *)list colorName:(NSString *)name {
    if (![list isEqualToString:@"System"]) return [[NSColorList colorListNamed:list] colorWithKey:name];
    SEL get = NSSelectorFromString(name);
    if (![name hasSuffix:@"Color"] || ![self respondsToSelector:get]) return nil;
    return ((NSColor * (*)(id, SEL))objc_msgSend)(self, get);
}
@end
