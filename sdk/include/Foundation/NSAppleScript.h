/* bitten SDK: AppleScript. Included from Foundation.h. */
#ifndef BITTEN_FOUNDATION_NSAPPLESCRIPT_H
#define BITTEN_FOUNDATION_NSAPPLESCRIPT_H

#pragma clang assume_nonnull begin

extern NSString *const NSAppleScriptErrorMessage, *const NSAppleScriptErrorNumber, *const NSAppleScriptErrorAppName,
    *const NSAppleScriptErrorBriefMessage, *const NSAppleScriptErrorRange;

@interface NSAppleScript : NSObject <NSCopying>
- (nullable instancetype)initWithContentsOfURL:(NSURL *)url
                                         error:(NSDictionary<NSString *, id> *_Nullable *_Nullable)errorInfo;
- (nullable instancetype)initWithSource:(NSString *)source;
@property (nullable, readonly, copy) NSString *source;
@property (readonly, getter=isCompiled) BOOL compiled;
- (BOOL)compileAndReturnError:(NSDictionary<NSString *, id> *_Nullable *_Nullable)errorInfo;
- (nullable NSAppleEventDescriptor *)executeAndReturnError:(NSDictionary<NSString *, id> *_Nullable *_Nullable)errorInfo;
- (nullable NSAppleEventDescriptor *)executeAppleEvent:(NSAppleEventDescriptor *)event
                                                 error:(NSDictionary<NSString *, id> *_Nullable *_Nullable)errorInfo;
@end

#pragma clang assume_nonnull end
#endif
