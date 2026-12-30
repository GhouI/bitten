/* NSPersonNameComponents: swift/PersonNameComponents.swift has the value and
 * the formatter. */
#import "FoundationInternal.h"

NSString *const NSPersonNameComponentKey = @"NSPersonNameComponentKey";
NSString *const NSPersonNameComponentGivenName = @"givenName";
NSString *const NSPersonNameComponentFamilyName = @"familyName";
NSString *const NSPersonNameComponentMiddleName = @"middleName";
NSString *const NSPersonNameComponentPrefix = @"namePrefix";
NSString *const NSPersonNameComponentSuffix = @"nameSuffix";
NSString *const NSPersonNameComponentNickname = @"nickname";
NSString *const NSPersonNameComponentDelimiter = @"delimiter";

@implementation NSPersonNameComponents
static NSArray<NSString *> *parts(void) {
    return @[ @"namePrefix", @"givenName", @"middleName", @"familyName", @"nameSuffix", @"nickname", @"phoneticRepresentation" ];
}
- (id)copyWithZone:(NSZone *)zone {
    NSPersonNameComponents *c = [[self class] new];
    for (NSString *key in parts()) [c setValue:[self valueForKey:key] forKey:key];
    return c;
}
- (BOOL)isEqual:(id)other {
    if (![other isKindOfClass:[NSPersonNameComponents class]]) return NO;
    for (NSString *key in parts()) {
        id mine = [self valueForKey:key], theirs = [other valueForKey:key];
        if (mine != theirs && ![mine isEqual:theirs]) return NO;
    }
    return YES;
}
- (NSUInteger)hash { return self.givenName.hash ^ self.familyName.hash * 31 ^ self.nickname.hash * 961; }
+ (BOOL)supportsSecureCoding { return YES; }
- (void)encodeWithCoder:(NSCoder *)coder {
    for (NSString *key in parts()) [coder encodeObject:[self valueForKey:key] forKey:[@"NS." stringByAppendingString:key]];
}
- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [super init]))
        for (NSString *key in parts())
            [self setValue:[coder decodeObjectOfClass:[key hasPrefix:@"phonetic"] ? [NSPersonNameComponents class] : [NSString class]
                                               forKey:[@"NS." stringByAppendingString:key]]
                    forKey:key];
    return self;
}
- (NSString *)description {
    NSMutableArray *have = [NSMutableArray array];
    for (NSString *key in parts()) if ([self valueForKey:key]) [have addObject:[NSString stringWithFormat:@"%@: %@", key, [self valueForKey:key]]];
    return [NSString stringWithFormat:@"<%@: %p> {%@}", [self class], (void *)self, [have componentsJoinedByString:@", "]];
}
@end
