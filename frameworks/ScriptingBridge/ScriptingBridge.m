/* ScriptingBridge without applications to script: none is ever found, which
 * is what macOS answers for one that is not installed. An object a program
 * makes itself is of no application: it holds its properties, and what is
 * asked of it fails, as nothing is there to answer. */
#import <ScriptingBridge/ScriptingBridge.h>

@implementation SBObject {
    NSDictionary *_properties;
    id _data;
    NSError *_error;
}
- (instancetype)initWithProperties:(NSDictionary *)properties {
    if ((self = [super init])) _properties = [properties copy];
    return self;
}
- (instancetype)init { return [self initWithProperties:nil]; }
- (instancetype)initWithData:(id)data {
    if ((self = [self initWithProperties:nil])) _data = data;
    return self;
}
- (instancetype)initWithCoder:(NSCoder *)coder { return [self initWithProperties:nil]; }
- (void)encodeWithCoder:(NSCoder *)coder {}
- (id)_bn_fail {
    _error = [NSError errorWithDomain:NSOSStatusErrorDomain code:procNotFound userInfo:nil];
    return nil;
}
- (NSError *)lastError { return _error; }
- (id)get { return [self _bn_fail]; }
- (SBObject *)propertyWithCode:(AEKeyword)code { return [SBObject new]; }
- (SBObject *)propertyWithClass:(Class)cls code:(AEKeyword)code { return [cls new]; }
- (id)elementArrayWithCode:(DescType)code { return [SBElementArray new]; }
- (id)sendEvent:(AEEventClass)eventClass id:(AEEventID)eventID parameters:(DescType)firstParamCode, ... { return [self _bn_fail]; }
- (void)setTo:(id)value { [self _bn_fail]; }
@end

/* The elements of an object that is not there. */
@implementation SBElementArray
- (instancetype)init { return self; }
- (instancetype)initWithCapacity:(NSUInteger)capacity { return self; }
- (NSUInteger)count { return 0; }
- (id)objectAtIndex:(NSUInteger)index { return [SBObject new]; /* a reference, good or not */ }
- (void)insertObject:(id)object atIndex:(NSUInteger)index {}
- (void)removeObjectAtIndex:(NSUInteger)index {}
- (void)addObject:(id)object {}
- (void)removeLastObject {}
- (void)replaceObjectAtIndex:(NSUInteger)index withObject:(id)object {}
- (id)objectWithName:(NSString *)name { return [SBObject new]; }
- (id)objectWithID:(id)identifier { return [SBObject new]; }
- (id)objectAtLocation:(id)location { return [SBObject new]; }
- (NSArray *)arrayByApplyingSelector:(SEL)selector { return @[]; }
- (NSArray *)arrayByApplyingSelector:(SEL)selector withObject:(id)argument { return @[]; }
- (NSArray *)get { return nil; }
@end

@implementation SBApplication
+ (SBApplication *)applicationWithBundleIdentifier:(NSString *)identifier { return [[self alloc] initWithBundleIdentifier:identifier]; }
+ (SBApplication *)applicationWithURL:(NSURL *)url { return [[self alloc] initWithURL:url]; }
+ (SBApplication *)applicationWithProcessIdentifier:(pid_t)pid { return [[self alloc] initWithProcessIdentifier:pid]; }
- (instancetype)initWithBundleIdentifier:(NSString *)identifier { return nil; }
- (instancetype)initWithURL:(NSURL *)url { return nil; }
- (instancetype)initWithProcessIdentifier:(pid_t)pid { return nil; }
- (Class)classForScriptingClass:(NSString *)className { return Nil; }
- (BOOL)isRunning { return NO; }
- (void)activate {}
@end
