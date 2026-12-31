/* Reading and changing a property's members as scripts name them: by index,
 * by name, by identifier. An object's own method for the key is called when
 * it has one (valueInWordsAtIndex: for "words"); else key-value coding. */
#import "NSScriptingInternal.h"

static SEL own(id object, NSString *before, NSString *key, NSString *after) {
    if (!key.length) return NULL;
    NSString *name = [[key substringToIndex:1].uppercaseString stringByAppendingString:[key substringFromIndex:1]];
    SEL sel = NSSelectorFromString([NSString stringWithFormat:@"%@%@%@", before, name, after]);
    return [object respondsToSelector:sel] ? sel : NULL;
}
static id member_with(id object, NSString *key, NSString *property, id value) {
    id members = [object valueForKey:key];
    if (![members isKindOfClass:[NSArray class]] && ![members isKindOfClass:[NSSet class]]) members = members ? @[members] : @[];
    for (id member in members)
        if (BNHasKey(member, property) && [[member valueForKey:property] isEqual:value]) return member;
    return nil;
}

@implementation NSObject (NSScriptKeyValueCoding)
- (id)valueAtIndex:(NSUInteger)index inPropertyWithKey:(NSString *)key {
    SEL sel = own(self, @"valueIn", key, @"AtIndex:");
    if (sel) return ((id(*)(id, SEL, NSUInteger))objc_msgSend)(self, sel, index);
    id value = [self valueForKey:key];
    /* a property of one value is its own first member */
    if (![value isKindOfClass:[NSArray class]]) return index == 0 ? value : nil;
    return index < [value count] ? [value objectAtIndex:index] : nil;
}
- (id)valueWithName:(NSString *)name inPropertyWithKey:(NSString *)key {
    SEL sel = own(self, @"valueIn", key, @"WithName:");
    return sel ? ((id(*)(id, SEL, id))objc_msgSend)(self, sel, name) : member_with(self, key, @"name", name);
}
- (id)valueWithUniqueID:(id)uniqueID inPropertyWithKey:(NSString *)key {
    SEL sel = own(self, @"valueIn", key, @"WithUniqueID:");
    return sel ? ((id(*)(id, SEL, id))objc_msgSend)(self, sel, uniqueID) : member_with(self, key, @"uniqueID", uniqueID);
}
- (void)replaceValueAtIndex:(NSUInteger)index inPropertyWithKey:(NSString *)key withValue:(id)value {
    SEL sel = own(self, @"replaceIn", key, @":atIndex:");
    if (sel) ((void (*)(id, SEL, id, NSUInteger))objc_msgSend)(self, sel, value, index);
    else [[self mutableArrayValueForKey:key] replaceObjectAtIndex:index withObject:value];
}
- (void)insertValue:(id)value atIndex:(NSUInteger)index inPropertyWithKey:(NSString *)key {
    SEL sel = own(self, @"insertIn", key, @":atIndex:");
    if (sel) ((void (*)(id, SEL, id, NSUInteger))objc_msgSend)(self, sel, value, index);
    else [[self mutableArrayValueForKey:key] insertObject:value atIndex:index];
}
- (void)insertValue:(id)value inPropertyWithKey:(NSString *)key {
    SEL sel = own(self, @"insertIn", key, @":");
    if (sel) ((void (*)(id, SEL, id))objc_msgSend)(self, sel, value);
    else [[self mutableArrayValueForKey:key] addObject:value];
}
- (void)removeValueAtIndex:(NSUInteger)index fromPropertyWithKey:(NSString *)key {
    SEL sel = own(self, @"removeFrom", key, @"AtIndex:");
    if (sel) ((void (*)(id, SEL, NSUInteger))objc_msgSend)(self, sel, index);
    else [[self mutableArrayValueForKey:key] removeObjectAtIndex:index];
}
- (id)coerceValue:(id)value forKey:(NSString *)key {
    SEL sel = own(self, @"coerceValueFor", key, @":");
    return sel ? ((id(*)(id, SEL, id))objc_msgSend)(self, sel, value) : value;
}
@end
