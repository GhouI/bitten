/* NSValueTransformer and the transformers with a name. */
#import "FoundationInternal.h"

NSValueTransformerName const NSNegateBooleanTransformerName = @"NSNegateBoolean";
NSValueTransformerName const NSIsNilTransformerName = @"NSIsNil";
NSValueTransformerName const NSIsNotNilTransformerName = @"NSIsNotNil";
NSValueTransformerName const NSUnarchiveFromDataTransformerName = @"NSUnarchiveFromData";
NSValueTransformerName const NSKeyedUnarchiveFromDataTransformerName = @"NSKeyedUnarchiveFromData";
NSValueTransformerName const NSSecureUnarchiveFromDataTransformerName = @"NSSecureUnarchiveFromData";

@interface NSValueTransformer : NSObject
+ (void)setValueTransformer:(NSValueTransformer *)transformer forName:(NSString *)name;
+ (NSValueTransformer *)valueTransformerForName:(NSString *)name;
+ (NSArray<NSString *> *)valueTransformerNames;
+ (Class)transformedValueClass;
+ (BOOL)allowsReverseTransformation;
- (id)transformedValue:(id)value;
- (id)reverseTransformedValue:(id)value;
@end

@interface BNNegateBoolean : NSValueTransformer
@end
@implementation BNNegateBoolean
+ (Class)transformedValueClass { return [NSNumber class]; }
- (id)transformedValue:(id)value { return @(![value boolValue]); }
@end

@interface BNIsNil : NSValueTransformer
@end
@implementation BNIsNil
+ (Class)transformedValueClass { return [NSNumber class]; }
+ (BOOL)allowsReverseTransformation { return NO; }
- (id)transformedValue:(id)value { return @(value == nil); }
@end

@interface BNIsNotNil : BNIsNil
@end
@implementation BNIsNotNil
- (id)transformedValue:(id)value { return @(value != nil); }
@end

@interface BNUnarchiveFromData : NSValueTransformer
@end
@implementation BNUnarchiveFromData
- (id)transformedValue:(id)value {
    return [value isKindOfClass:[NSData class]] ? [NSKeyedUnarchiver unarchiveObjectWithData:value] : nil;
}
- (id)reverseTransformedValue:(id)value { return value ? [NSKeyedArchiver archivedDataWithRootObject:value] : nil; }
@end

/* What comes out of the data, and goes in, is of a class the program lists;
 * what is inside it is not checked. */
@interface NSSecureUnarchiveFromDataTransformer : NSValueTransformer
@property (class, readonly, copy) NSArray<Class> *allowedTopLevelClasses;
@end
@implementation NSSecureUnarchiveFromDataTransformer
+ (Class)transformedValueClass { return nil; }
+ (NSArray<Class> *)allowedTopLevelClasses {
    Class one = [self transformedValueClass];
    return one ? @[ one ] : @[ [NSArray class], [NSDictionary class], [NSSet class], [NSString class], [NSNumber class], [NSDate class],
                               [NSData class], [NSURL class], [NSUUID class], [NSNull class] ];
}
- (id)transformedValue:(id)value {
    if (![value isKindOfClass:[NSData class]]) return nil;
    return [NSKeyedUnarchiver unarchivedObjectOfClasses:[NSSet setWithArray:[[self class] allowedTopLevelClasses]] fromData:value error:NULL];
}
- (id)reverseTransformedValue:(id)value {
    if (!value) return nil;
    NSArray<Class> *allowed = [[self class] allowedTopLevelClasses];
    BOOL known = NO;
    for (Class cls in allowed) known = known || [value isKindOfClass:cls];
    if (!known)
        [NSException raise:NSInvalidArgumentException format:@"Object of class %@ is not among allowed top level class list %@", [value class], allowed];
    return [NSKeyedArchiver archivedDataWithRootObject:value requiringSecureCoding:YES error:NULL];
}
@end

@implementation NSValueTransformer
static NSMutableDictionary<NSString *, NSValueTransformer *> *vt_registry;
+ (void)setValueTransformer:(NSValueTransformer *)transformer forName:(NSString *)name {
    if (!name) return;
    if (!vt_registry) vt_registry = [NSMutableDictionary dictionary];
    if (transformer) vt_registry[name] = transformer;
    else [vt_registry removeObjectForKey:name];
}
+ (NSValueTransformer *)valueTransformerForName:(NSString *)name {
    if (!name) return nil;
    NSValueTransformer *vt = vt_registry[name];
    if (!vt) {
        Class cls = [name isEqualToString:NSNegateBooleanTransformerName] ? [BNNegateBoolean class]
                    : [name isEqualToString:NSIsNilTransformerName]       ? [BNIsNil class]
                    : [name isEqualToString:NSIsNotNilTransformerName]    ? [BNIsNotNil class]
                    : [name isEqualToString:NSUnarchiveFromDataTransformerName] ||
                              [name isEqualToString:NSKeyedUnarchiveFromDataTransformerName]
                        ? [BNUnarchiveFromData class]
                    : [name isEqualToString:NSSecureUnarchiveFromDataTransformerName] ? [NSSecureUnarchiveFromDataTransformer class]
                        : NSClassFromString(name);
        if (cls && [cls isSubclassOfClass:[NSValueTransformer class]]) {
            vt = [[cls alloc] init];
            if (vt) [self setValueTransformer:vt forName:name];
        }
    }
    return vt;
}
+ (NSArray<NSString *> *)valueTransformerNames {
    return vt_registry ? vt_registry.allKeys : @[];
}
+ (Class)transformedValueClass { return [NSObject class]; }
+ (BOOL)allowsReverseTransformation { return YES; }
- (id)transformedValue:(id)value { return value; }
- (id)reverseTransformedValue:(id)value { return [self transformedValue:value]; }
@end
