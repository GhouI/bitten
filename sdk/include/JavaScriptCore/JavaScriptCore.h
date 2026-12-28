/* JavaScriptCore's Objective-C API: contexts and the values in them. There
 * is no JavaScript engine: values are made, stored and read back, and a
 * script or a call into one fails with an exception that says so. */
#ifndef BITTEN_JAVASCRIPTCORE_H
#define BITTEN_JAVASCRIPTCORE_H
#import <Foundation/Foundation.h>
#include <CoreGraphics/CoreGraphics.h>

typedef const struct OpaqueJSContext *JSContextRef;
typedef struct OpaqueJSContext *JSGlobalContextRef;
typedef const struct OpaqueJSValue *JSValueRef;
typedef struct OpaqueJSValue *JSObjectRef;
typedef enum {
    kJSTypedArrayTypeInt8Array, kJSTypedArrayTypeInt16Array, kJSTypedArrayTypeInt32Array, kJSTypedArrayTypeUint8Array,
    kJSTypedArrayTypeUint8ClampedArray, kJSTypedArrayTypeUint16Array, kJSTypedArrayTypeUint32Array,
    kJSTypedArrayTypeFloat32Array, kJSTypedArrayTypeFloat64Array, kJSTypedArrayTypeArrayBuffer, kJSTypedArrayTypeNone,
} JSTypedArrayType;
typedef void (*JSTypedArrayBytesDeallocator)(void *bytes, void *context);

@class JSContext, JSValue;

@protocol JSExport
@end

@interface JSManagedValue : NSObject
+ (JSManagedValue *)managedValueWithValue:(JSValue *)value;
+ (JSManagedValue *)managedValueWithValue:(JSValue *)value andOwner:(id)owner;
- (instancetype)initWithValue:(JSValue *)value;
@property (readonly, strong) JSValue *value;
@end

@interface JSVirtualMachine : NSObject
- (void)addManagedReference:(id)object withOwner:(id)owner;
- (void)removeManagedReference:(id)object withOwner:(id)owner;
@end

@interface JSContext : NSObject
- (instancetype)initWithVirtualMachine:(JSVirtualMachine *)machine;
+ (JSContext *)currentContext;
+ (JSValue *)currentCallee;
+ (JSValue *)currentThis;
+ (NSArray *)currentArguments;
- (JSValue *)evaluateScript:(NSString *)script;
- (JSValue *)evaluateScript:(NSString *)script withSourceURL:(NSURL *)url;
@property (readonly, strong) JSValue *globalObject;
@property (strong) JSValue *exception;
@property (copy) void (^exceptionHandler)(JSContext *context, JSValue *exception);
@property (readonly, strong) JSVirtualMachine *virtualMachine;
@property (copy) NSString *name;
@property (getter=isInspectable) BOOL inspectable;
@property (readonly) JSGlobalContextRef JSGlobalContextRef;
- (JSValue *)objectForKeyedSubscript:(id)key;
- (void)setObject:(id)object forKeyedSubscript:(id<NSCopying>)key;
@end

@interface JSValue : NSObject
+ (JSValue *)valueWithObject:(id)object inContext:(JSContext *)context;
+ (JSValue *)valueWithBool:(BOOL)value inContext:(JSContext *)context;
+ (JSValue *)valueWithDouble:(double)value inContext:(JSContext *)context;
+ (JSValue *)valueWithInt32:(int32_t)value inContext:(JSContext *)context;
+ (JSValue *)valueWithUInt32:(uint32_t)value inContext:(JSContext *)context;
+ (JSValue *)valueWithNewObjectInContext:(JSContext *)context;
+ (JSValue *)valueWithNewArrayInContext:(JSContext *)context;
+ (JSValue *)valueWithNewErrorFromMessage:(NSString *)message inContext:(JSContext *)context;
+ (JSValue *)valueWithNullInContext:(JSContext *)context;
+ (JSValue *)valueWithUndefinedInContext:(JSContext *)context;
+ (JSValue *)valueWithJSValueRef:(JSValueRef)value inContext:(JSContext *)context;
@property (readonly, strong) JSContext *context;
@property (readonly) JSValueRef JSValueRef;
@property (readonly) BOOL isUndefined, isNull, isBoolean, isNumber, isString, isObject, isArray, isDate, isSymbol;
- (id)toObject;
- (id)toObjectOfClass:(Class)expected;
- (BOOL)toBool;
- (double)toDouble;
- (int32_t)toInt32;
- (uint32_t)toUInt32;
- (NSNumber *)toNumber;
- (NSString *)toString;
- (NSDate *)toDate;
- (NSArray *)toArray;
- (NSDictionary *)toDictionary;
- (BOOL)isEqualToObject:(id)value;
- (BOOL)isEqualWithTypeCoercionToObject:(id)value;
- (JSValue *)callWithArguments:(NSArray *)arguments;
- (JSValue *)constructWithArguments:(NSArray *)arguments;
- (JSValue *)invokeMethod:(NSString *)method withArguments:(NSArray *)arguments;
- (JSValue *)valueForProperty:(id)property;
- (void)setValue:(id)value forProperty:(id)property;
- (BOOL)hasProperty:(id)property;
- (BOOL)deleteProperty:(id)property;
- (JSValue *)valueAtIndex:(NSUInteger)index;
- (void)setValue:(id)value atIndex:(NSUInteger)index;
- (JSValue *)objectForKeyedSubscript:(id)key;
- (JSValue *)objectAtIndexedSubscript:(NSUInteger)index;
- (void)setObject:(id)object forKeyedSubscript:(id)key;
- (void)setObject:(id)object atIndexedSubscript:(NSUInteger)index;
@end

JSObjectRef JSObjectMakeTypedArrayWithBytesNoCopy(JSContextRef context, JSTypedArrayType type, void *bytes, size_t length,
                                                  JSTypedArrayBytesDeallocator release, void *info, JSValueRef *exception);
#endif
