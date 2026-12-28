/* NSColorList, and the System catalog of colours by name. */
#import <AppKit/AppKit.h>
#import <objc/message.h>

@interface NSColorList : NSObject
@end

@implementation NSColorList {
    NSString *_name;
    NSMutableArray<NSString *> *_keys;
    NSMutableDictionary<NSString *, NSColor *> *_colors;
}
static NSMutableArray<NSColorList *> *color_lists(void) {
    static NSMutableArray *lists;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        lists = [NSMutableArray array];
        NSColorList *system = [[NSColorList alloc] initWithName:@"System"];
        NSArray *names = @[ @"blackColor", @"whiteColor", @"grayColor", @"lightGrayColor", @"darkGrayColor", @"redColor",
                            @"greenColor", @"blueColor", @"cyanColor", @"magentaColor", @"yellowColor", @"orangeColor",
                            @"purpleColor", @"brownColor", @"labelColor", @"controlColor", @"windowBackgroundColor",
                            @"selectedContentBackgroundColor", @"textColor", @"textBackgroundColor" ];
        for (NSString *n in names) {
            SEL s = NSSelectorFromString(n);
            if ([NSColor respondsToSelector:s])
                [system setColor:((id (*)(id, SEL))objc_msgSend)([NSColor class], s) forKey:n];
        }
        [lists addObject:system];
    });
    return lists;
}
+ (NSArray *)availableColorLists { return [color_lists() copy]; }
+ (NSColorList *)colorListNamed:(NSString *)name {
    for (NSColorList *l in color_lists())
        if ([l->_name isEqualToString:name]) return l;
    return nil;
}
- (instancetype)initWithName:(NSString *)name {
    if ((self = [super init])) {
        _name = [name copy];
        _keys = [NSMutableArray array];
        _colors = [NSMutableDictionary dictionary];
    }
    return self;
}
- (instancetype)initWithName:(NSString *)name fromFile:(NSString *)path { return [self initWithName:name]; }
- (NSString *)name { return _name; }
- (NSArray<NSString *> *)allKeys { return [_keys copy]; }
- (BOOL)isEditable { return YES; }
- (NSColor *)colorWithKey:(NSString *)key { return _colors[key]; }
- (void)insertColor:(NSColor *)color key:(NSString *)key atIndex:(NSUInteger)i {
    if (!color || !key) return;
    [_keys removeObject:key];
    [_keys insertObject:key atIndex:MIN(i, _keys.count)];
    _colors[key] = color;
}
- (void)setColor:(NSColor *)color forKey:(NSString *)key {
    if (!_colors[key]) [self insertColor:color key:key atIndex:_keys.count];
    else if (color) _colors[key] = color;
}
- (void)removeColorWithKey:(NSString *)key {
    [_keys removeObject:key];
    [_colors removeObjectForKey:key];
}
@end

@implementation NSColor (BittenColorList)
/* The System catalog's names are the names of the class methods. */
+ (NSColor *)colorWithCatalogName:(NSString *)list colorName:(NSString *)name {
    if (![list isEqualToString:@"System"]) return [[NSColorList colorListNamed:list] colorWithKey:name];
    SEL get = NSSelectorFromString(name);
    if (![name hasSuffix:@"Color"] || ![self respondsToSelector:get]) return nil;
    return ((NSColor * (*)(id, SEL))objc_msgSend)(self, get);
}
@end
