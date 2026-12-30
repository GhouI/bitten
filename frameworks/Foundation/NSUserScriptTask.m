/* NSUserScriptTask and its kinds. Shell scripts and programs run; there is no
 * AppleScript component and no Automator to run the others, which fail as
 * they do where those cannot be opened. */
#import "FoundationInternal.h"
#include <errno.h>

@implementation NSUserScriptTask {
    NSURL *_url;
    BOOL _executed;
}
static Class kind_for(NSURL *url) {
    NSString *type = url.pathExtension.lowercaseString;
    if ([@[ @"scpt", @"scptd", @"applescript" ] containsObject:type]) return [NSUserAppleScriptTask class];
    return [type isEqualToString:@"workflow"] ? [NSUserAutomatorTask class] : [NSUserUnixTask class];
}
/* The general class gives the kind the file is of. */
- (instancetype)initWithURL:(NSURL *)url error:(NSError **)error {
    if ([self class] == [NSUserScriptTask class]) return (id)[[kind_for(url) alloc] initWithURL:url error:error];
    if (![url checkResourceIsReachableAndReturnError:error]) return nil;
    if ((self = [super init])) _url = [url copy];
    return self;
}
- (NSURL *)scriptURL { return _url; }
/* Once only: what a second call is told. */
- (NSError *)_bn_begin {
    @synchronized(self) {
        if (_executed) return [NSError errorWithDomain:NSPOSIXErrorDomain code:EALREADY userInfo:@{NSURLErrorKey : _url}];
        _executed = YES;
    }
    return nil;
}
- (void)executeWithCompletionHandler:(NSUserScriptTaskCompletionHandler)handler {
    NSError *none = [NSError errorWithDomain:NSCocoaErrorDomain code:NSFeatureUnsupportedError userInfo:nil];
    if (handler) dispatch_async(dispatch_get_global_queue(0, 0), ^{ handler(none); });
}
@end

@implementation NSUserUnixTask
@synthesize standardInput = _standardInput, standardOutput = _standardOutput, standardError = _standardError;
- (void)executeWithArguments:(NSArray<NSString *> *)arguments completionHandler:(NSUserUnixTaskCompletionHandler)handler {
    NSTask *task = [NSTask new];
    task.executableURL = self.scriptURL;
    task.arguments = arguments ?: @[];
    task.standardInput = _standardInput ?: NSFileHandle.fileHandleWithNullDevice;
    task.standardOutput = _standardOutput ?: NSFileHandle.fileHandleWithNullDevice;
    task.standardError = _standardError ?: NSFileHandle.fileHandleWithNullDevice;
    NSURL *url = self.scriptURL;
    task.terminationHandler = ^(NSTask *done) {
        int status = done.terminationStatus;
        NSError *error = status || done.terminationReason != NSTaskTerminationReasonExit
                             ? [NSError errorWithDomain:NSPOSIXErrorDomain code:status userInfo:@{NSURLErrorKey : url}] : nil;
        if (handler) handler(error);
    };
    NSError *error = [self _bn_begin];
    if (!error && [task launchAndReturnError:&error]) return;
    if (handler) dispatch_async(dispatch_get_global_queue(0, 0), ^{ handler(error); });
}
- (void)executeWithCompletionHandler:(NSUserScriptTaskCompletionHandler)handler {
    [self executeWithArguments:nil completionHandler:handler];
}
@end

@implementation NSUserAppleScriptTask
- (void)executeWithAppleEvent:(NSAppleEventDescriptor *)event completionHandler:(NSUserAppleScriptTaskCompletionHandler)handler {
    NSError *error = [self _bn_begin];
    NSURL *url = self.scriptURL;
    dispatch_async(dispatch_get_global_queue(0, 0), ^{
        NSDictionary *info = nil;
        NSAppleScript *script = error ? nil : [[NSAppleScript alloc] initWithContentsOfURL:url error:&info];
        NSAppleEventDescriptor *result = event ? [script executeAppleEvent:event error:&info] : [script executeAndReturnError:&info];
        NSError *failed = error;
        if (!failed && !result)
            failed = [NSError errorWithDomain:NSOSStatusErrorDomain code:[info[NSAppleScriptErrorNumber] integerValue]
                                     userInfo:@{NSURLErrorKey : url, NSLocalizedDescriptionKey : info[NSAppleScriptErrorMessage] ?: @""}];
        if (handler) handler(result, failed);
    });
}
- (void)executeWithCompletionHandler:(NSUserScriptTaskCompletionHandler)handler {
    [self executeWithAppleEvent:nil completionHandler:^(NSAppleEventDescriptor *result, NSError *error) {
        if (handler) handler(error);
    }];
}
@end

@implementation NSUserAutomatorTask
@synthesize variables = _variables;
- (void)executeWithInput:(id<NSSecureCoding>)input completionHandler:(NSUserAutomatorTaskCompletionHandler)handler {
    NSError *error = [self _bn_begin] ?: [NSError errorWithDomain:NSCocoaErrorDomain code:NSFeatureUnsupportedError
                                                         userInfo:@{NSURLErrorKey : self.scriptURL}];
    if (handler) dispatch_async(dispatch_get_global_queue(0, 0), ^{ handler(nil, error); });
}
- (void)executeWithCompletionHandler:(NSUserScriptTaskCompletionHandler)handler {
    [self executeWithInput:nil completionHandler:^(id result, NSError *error) {
        if (handler) handler(error);
    }];
}
@end
