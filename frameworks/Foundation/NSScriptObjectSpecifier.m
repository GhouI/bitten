/* Object specifiers, and what NSObject answers to scripting. */
#import "NSScriptingInternal.h"

/* ---- object specifiers ---- */

/* Whether valueForKey: can answer without raising: a getter, or an
 * instance variable with the key's name. */
BOOL BNHasKey(id o, NSString *key) {
    if (!o || !key.length) return NO;
    if ([o respondsToSelector:NSSelectorFromString(key)]) return YES;
    NSString *is = [@"is" stringByAppendingString:[[key substringToIndex:1].uppercaseString stringByAppendingString:[key substringFromIndex:1]]];
    if ([o respondsToSelector:NSSelectorFromString(is)]) return YES;
    if ([o respondsToSelector:@selector(objectForKey:)]) return YES;
    return class_getInstanceVariable([o class], key.UTF8String) ||
           class_getInstanceVariable([o class], [@"_" stringByAppendingString:key].UTF8String);
}

id BNTopContainer(void) {
    Class app = NSClassFromString(@"NSApplication");
    return app ? ((id(*)(id, SEL))objc_msgSend)(app, @selector(sharedApplication)) : nil;
}

@implementation NSScriptObjectSpecifier {
    NSScriptObjectSpecifier *_container;
    __weak NSScriptObjectSpecifier *_child;
    NSString *_key;
    NSScriptClassDescription *_containerClass;
    BOOL _testing, _range;
    NSInteger _evaluationError;
}
- (instancetype)initWithContainerSpecifier:(NSScriptObjectSpecifier *)container key:(NSString *)key {
    return [self initWithContainerClassDescription:container.keyClassDescription containerSpecifier:container key:key];
}
- (instancetype)initWithContainerClassDescription:(NSScriptClassDescription *)desc
                               containerSpecifier:(NSScriptObjectSpecifier *)container
                                              key:(NSString *)key {
    if ((self = [super init])) {
        _containerClass = desc;
        _container = container;
        container.childSpecifier = self;
        _key = [key copy];
    }
    return self;
}
- (NSScriptObjectSpecifier *)childSpecifier { return _child; }
- (void)setChildSpecifier:(NSScriptObjectSpecifier *)c { _child = c; }
- (NSScriptObjectSpecifier *)containerSpecifier { return _container; }
- (void)setContainerSpecifier:(NSScriptObjectSpecifier *)c { _container = c; }
- (BOOL)containerIsObjectBeingTested { return _testing; }
- (void)setContainerIsObjectBeingTested:(BOOL)b { _testing = b; }
- (BOOL)containerIsRangeContainerObject { return _range; }
- (void)setContainerIsRangeContainerObject:(BOOL)b { _range = b; }
- (NSString *)key { return _key; }
- (void)setKey:(NSString *)k { _key = [k copy]; }
- (NSScriptClassDescription *)containerClassDescription { return _containerClass; }
- (void)setContainerClassDescription:(NSScriptClassDescription *)d { _containerClass = d; }
- (NSScriptClassDescription *)keyClassDescription { return [_containerClass classDescriptionForKey:_key]; }
- (NSInteger)evaluationErrorNumber { return _evaluationError; }
- (void)setEvaluationErrorNumber:(NSInteger)e { _evaluationError = e; }
- (NSScriptObjectSpecifier *)evaluationErrorSpecifier { return _evaluationError ? self : nil; }

- (NSInteger *)indicesOfObjectsByEvaluatingWithContainer:(id)container count:(NSInteger *)n {
    if (n) *n = -1;
    return NULL;
}
/* The key's value in each container; a subclass picks among the elements. */
- (id)_bn_pick:(id)value { return value; }
- (id)objectsByEvaluatingWithContainers:(id)containers {
    if ([containers isKindOfClass:[NSArray class]]) {
        NSMutableArray *out = [NSMutableArray array];
        for (id c in containers) {
            id v = [self objectsByEvaluatingWithContainers:c];
            if (v) [out addObject:v];
        }
        return out;
    }
    if (!BNHasKey(containers, _key)) {
        _evaluationError = NSUnknownKeySpecifierError;
        return nil;
    }
    return [self _bn_pick:[containers valueForKey:_key]];
}
- (id)objectsByEvaluatingSpecifier {
    id containers = _container ? _container.objectsByEvaluatingSpecifier : BNTopContainer();
    if (!containers) {
        _evaluationError = _container ? NSContainerSpecifierError : NSNoTopLevelContainersSpecifierError;
        return nil;
    }
    return [self objectsByEvaluatingWithContainers:containers];
}

/* 'obj ' records: want (class), from (container), form, seld. */
+ (NSScriptObjectSpecifier *)objectSpecifierWithDescriptor:(NSAppleEventDescriptor *)d {
    if (d.descriptorType != typeObjectSpecifier && d.descriptorType != typeAERecord) return nil;
    NSAppleEventDescriptor *from = [d descriptorForKeyword:keyAEContainer];
    NSScriptObjectSpecifier *container = from.descriptorType == typeObjectSpecifier
                                             ? [self objectSpecifierWithDescriptor:from] : nil;
    NSScriptClassDescription *cdesc = container ? container.keyClassDescription
                                                : [NSScriptClassDescription classDescriptionForClass:[BNTopContainer() class]];
    FourCharCode want = [d descriptorForKeyword:keyAEDesiredClass].typeCodeValue;
    FourCharCode form = [d descriptorForKeyword:keyAEKeyForm].enumCodeValue;
    NSAppleEventDescriptor *seld = [d descriptorForKeyword:keyAEKeyData];
    NSString *key;
    if (form == 'prop') key = [cdesc keyWithAppleEventCode:seld.typeCodeValue];
    else key = [cdesc keyWithAppleEventCode:want];
    if (!key) return nil;
    switch (form) {
    case 'prop': return [[NSPropertySpecifier alloc] initWithContainerClassDescription:cdesc containerSpecifier:container key:key];
    case 'indx': {
        NSInteger i = seld.int32Value;
        return [[NSIndexSpecifier alloc] initWithContainerClassDescription:cdesc containerSpecifier:container key:key
                                                                     index:i > 0 ? i - 1 : i];
    }
    case 'name':
        return [[NSNameSpecifier alloc] initWithContainerClassDescription:cdesc containerSpecifier:container key:key
                                                                     name:seld.stringValue ?: @""];
    case 'ID  ':
        return [[NSUniqueIDSpecifier alloc] initWithContainerClassDescription:cdesc containerSpecifier:container key:key
                                                                     uniqueID:BNObjectFromDescriptor(seld) ?: [NSNull null]];
    }
    return nil;
}
- (FourCharCode)_bn_form { return 'prop'; }
- (NSAppleEventDescriptor *)_bn_seld { return [NSAppleEventDescriptor descriptorWithTypeCode:[_containerClass appleEventCodeForKey:_key]]; }
- (NSAppleEventDescriptor *)descriptor {
    NSAppleEventDescriptor *d = [[NSAppleEventDescriptor alloc] initRecordDescriptor];
    FourCharCode want = [self _bn_form] == 'prop' ? 'prop' : self.keyClassDescription.appleEventCode;
    [d setDescriptor:[NSAppleEventDescriptor descriptorWithTypeCode:want] forKeyword:keyAEDesiredClass];
    [d setDescriptor:_container.descriptor ?: [NSAppleEventDescriptor nullDescriptor] forKeyword:keyAEContainer];
    [d setDescriptor:[NSAppleEventDescriptor descriptorWithEnumCode:[self _bn_form]] forKeyword:keyAEKeyForm];
    [d setDescriptor:[self _bn_seld] ?: [NSAppleEventDescriptor nullDescriptor] forKeyword:keyAEKeyData];
    [d _bn_setType:typeObjectSpecifier];
    return d;
}
@end

@implementation NSPropertySpecifier
@end

@implementation NSIndexSpecifier
@synthesize index = _index;
- (instancetype)initWithContainerClassDescription:(NSScriptClassDescription *)d containerSpecifier:(NSScriptObjectSpecifier *)c
                                              key:(NSString *)k index:(NSInteger)i {
    if ((self = [super initWithContainerClassDescription:d containerSpecifier:c key:k])) _index = i;
    return self;
}
- (id)_bn_pick:(id)v {
    if (![v isKindOfClass:[NSArray class]]) return nil;
    NSArray *a = v;
    NSInteger i = _index < 0 ? (NSInteger)a.count + _index : _index;
    if (i < 0 || i >= (NSInteger)a.count) {
        self.evaluationErrorNumber = NSInvalidIndexSpecifierError;
        return nil;
    }
    return a[(NSUInteger)i];
}
- (FourCharCode)_bn_form { return 'indx'; }
- (NSAppleEventDescriptor *)_bn_seld { return [NSAppleEventDescriptor descriptorWithInt32:(SInt32)(_index >= 0 ? _index + 1 : _index)]; }
@end

@implementation NSNameSpecifier
@synthesize name = _name;
- (instancetype)initWithContainerClassDescription:(NSScriptClassDescription *)d containerSpecifier:(NSScriptObjectSpecifier *)c
                                              key:(NSString *)k name:(NSString *)n {
    if ((self = [super initWithContainerClassDescription:d containerSpecifier:c key:k])) _name = [n copy];
    return self;
}
- (id)_bn_pick:(id)v {
    for (id e in [v isKindOfClass:[NSArray class]] ? v : @[])
        if (BNHasKey(e, @"name") && [[e valueForKey:@"name"] isEqual:_name]) return e;
    return nil;
}
- (FourCharCode)_bn_form { return 'name'; }
- (NSAppleEventDescriptor *)_bn_seld { return [NSAppleEventDescriptor descriptorWithString:_name ?: @""]; }
@end

@implementation NSUniqueIDSpecifier
@synthesize uniqueID = _uniqueID;
- (instancetype)initWithContainerClassDescription:(NSScriptClassDescription *)d containerSpecifier:(NSScriptObjectSpecifier *)c
                                              key:(NSString *)k uniqueID:(id)u {
    if ((self = [super initWithContainerClassDescription:d containerSpecifier:c key:k])) _uniqueID = [u copy];
    return self;
}
- (id)_bn_pick:(id)v {
    for (id e in [v isKindOfClass:[NSArray class]] ? v : @[]) {
        id u = BNHasKey(e, @"uniqueID") ? [e valueForKey:@"uniqueID"] : nil;
        if ([u isEqual:_uniqueID] || ([u description] && [[u description] isEqual:[_uniqueID description]])) return e;
    }
    return nil;
}
- (FourCharCode)_bn_form { return 'ID  '; }
- (NSAppleEventDescriptor *)_bn_seld { return BNDescriptorFromObject(_uniqueID); }
@end

/* ---- NSObject's scripting ---- */

@implementation NSObject (NSScriptObjectSpecifiers)
- (NSScriptObjectSpecifier *)objectSpecifier { return nil; }
- (NSArray<NSNumber *> *)indicesOfObjectsByEvaluatingObjectSpecifier:(NSScriptObjectSpecifier *)s { return nil; }
@end

@implementation NSObject (NSScriptClassDescription)
- (FourCharCode)classCode { return [NSScriptClassDescription classDescriptionForClass:[self class]].appleEventCode; }
- (NSString *)className { return NSStringFromClass([self class]); }
@end

@implementation NSObject (NSScripting)
- (id)scriptingValueForSpecifier:(NSScriptObjectSpecifier *)s { return [s objectsByEvaluatingWithContainers:self]; }
- (NSDictionary *)scriptingProperties {
    NSScriptClassDescription *d = [NSScriptClassDescription classDescriptionForClass:[self class]];
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    for (NSString *k in d.attributeKeys) {
        id v = BNHasKey(self, k) ? [self valueForKey:k] : nil;
        if (v) out[k] = v;
    }
    return out;
}
- (void)setScriptingProperties:(NSDictionary *)props {
    for (NSString *k in props) [self setValue:props[k] forKey:k];
}
@end
