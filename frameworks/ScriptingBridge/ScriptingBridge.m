/* ScriptingBridge without applications to script: none is ever found, which
 * is what macOS answers for one that is not installed. */
#import <ScriptingBridge/ScriptingBridge.h>

@implementation SBObject
- (id)get { return nil; }
@end
@implementation SBElementArray
@end
@implementation SBApplication
+ (SBApplication *)applicationWithBundleIdentifier:(NSString *)identifier { return [[self alloc] initWithBundleIdentifier:identifier]; }
+ (SBApplication *)applicationWithURL:(NSURL *)url { return [[self alloc] initWithURL:url]; }
+ (SBApplication *)applicationWithProcessIdentifier:(pid_t)pid { return [[self alloc] initWithProcessIdentifier:pid]; }
- (instancetype)initWithBundleIdentifier:(NSString *)identifier { return nil; }
- (instancetype)initWithURL:(NSURL *)url { return nil; }
- (instancetype)initWithProcessIdentifier:(pid_t)pid { return nil; }
- (BOOL)isRunning { return NO; }
- (void)activate {}
@end
