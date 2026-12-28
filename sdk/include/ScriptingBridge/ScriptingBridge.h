/* ScriptingBridge: other applications as objects. */
#import <Foundation/Foundation.h>

@interface SBObject : NSObject
- (id)get;
@end
@interface SBElementArray : NSMutableArray
@end
@interface SBApplication : SBObject
+ (SBApplication *)applicationWithBundleIdentifier:(NSString *)identifier;
+ (SBApplication *)applicationWithURL:(NSURL *)url;
+ (SBApplication *)applicationWithProcessIdentifier:(pid_t)pid;
- (instancetype)initWithBundleIdentifier:(NSString *)identifier;
- (instancetype)initWithURL:(NSURL *)url;
- (instancetype)initWithProcessIdentifier:(pid_t)pid;
@property (readonly, getter=isRunning) BOOL running;
- (void)activate;
@end
