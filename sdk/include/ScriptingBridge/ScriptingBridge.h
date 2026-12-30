/* ScriptingBridge: other applications as objects. */
#import <Foundation/Foundation.h>

@interface SBObject : NSObject <NSCoding>
- (instancetype)init;
- (instancetype)initWithProperties:(NSDictionary *)properties;
- (instancetype)initWithData:(id)data;
- (id)get;
- (NSError *)lastError;
- (SBObject *)propertyWithCode:(AEKeyword)code;
- (SBObject *)propertyWithClass:(Class)cls code:(AEKeyword)code;
- (id)elementArrayWithCode:(DescType)code;
- (id)sendEvent:(AEEventClass)eventClass id:(AEEventID)eventID parameters:(DescType)firstParamCode, ...;
- (void)setTo:(id)value;
@end
@interface SBElementArray : NSMutableArray
- (id)objectWithName:(NSString *)name;
- (id)objectWithID:(id)identifier;
- (id)objectAtLocation:(id)location;
- (NSArray *)arrayByApplyingSelector:(SEL)selector;
- (NSArray *)arrayByApplyingSelector:(SEL)aSelector withObject:(id)argument;
- (NSArray *)get;
@end

@protocol SBApplicationDelegate <NSObject>
- (id)eventDidFail:(const AppleEvent *)event withError:(NSError *)error;
@end
@interface SBApplication : SBObject
+ (SBApplication *)applicationWithBundleIdentifier:(NSString *)identifier;
+ (SBApplication *)applicationWithURL:(NSURL *)url;
+ (SBApplication *)applicationWithProcessIdentifier:(pid_t)pid;
- (instancetype)initWithBundleIdentifier:(NSString *)identifier;
- (instancetype)initWithURL:(NSURL *)url;
- (instancetype)initWithProcessIdentifier:(pid_t)pid;
- (Class)classForScriptingClass:(NSString *)className;
@property (readonly, getter=isRunning) BOOL running;
@property (retain) id<SBApplicationDelegate> delegate;
@property int32_t launchFlags, sendMode;
@property long timeout;
- (void)activate;
@end
