/* bitten SDK: scripts the user supplies. Included from Foundation.h. */
#ifndef BITTEN_FOUNDATION_NSUSERSCRIPTTASK_H
#define BITTEN_FOUNDATION_NSUSERSCRIPTTASK_H

#pragma clang assume_nonnull begin

@class NSFileHandle;

@interface NSUserScriptTask : NSObject
- (nullable instancetype)initWithURL:(NSURL *)url error:(NSError **)error;
@property (readonly, copy) NSURL *scriptURL;
typedef void (^NSUserScriptTaskCompletionHandler)(NSError *_Nullable error);
- (void)executeWithCompletionHandler:(nullable NSUserScriptTaskCompletionHandler)handler;
@end

@interface NSUserUnixTask : NSUserScriptTask
@property (nullable, retain) NSFileHandle *standardInput, *standardOutput, *standardError;
typedef void (^NSUserUnixTaskCompletionHandler)(NSError *_Nullable error);
- (void)executeWithArguments:(nullable NSArray<NSString *> *)arguments
           completionHandler:(nullable NSUserUnixTaskCompletionHandler)handler;
@end

@interface NSUserAppleScriptTask : NSUserScriptTask
typedef void (^NSUserAppleScriptTaskCompletionHandler)(NSAppleEventDescriptor *_Nullable result, NSError *_Nullable error);
- (void)executeWithAppleEvent:(nullable NSAppleEventDescriptor *)event
            completionHandler:(nullable NSUserAppleScriptTaskCompletionHandler)handler;
@end

@interface NSUserAutomatorTask : NSUserScriptTask
@property (nullable, copy) NSDictionary<NSString *, id> *variables;
typedef void (^NSUserAutomatorTaskCompletionHandler)(id _Nullable result, NSError *_Nullable error);
- (void)executeWithInput:(nullable id<NSSecureCoding>)input
       completionHandler:(nullable NSUserAutomatorTaskCompletionHandler)handler;
@end

#pragma clang assume_nonnull end
#endif
