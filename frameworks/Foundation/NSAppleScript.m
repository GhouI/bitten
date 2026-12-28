/* NSAppleScript. There is no AppleScript component, so a script holds its
 * source, and compiling or running it fails with the error a Mac gives when
 * it cannot open the scripting component. */
#import "FoundationInternal.h"

NSString *const NSAppleScriptErrorMessage = @"NSAppleScriptErrorMessage";
NSString *const NSAppleScriptErrorNumber = @"NSAppleScriptErrorNumber";
NSString *const NSAppleScriptErrorAppName = @"NSAppleScriptErrorAppName";
NSString *const NSAppleScriptErrorBriefMessage = @"NSAppleScriptErrorBriefMessage";
NSString *const NSAppleScriptErrorRange = @"NSAppleScriptErrorRange";

enum { errOSACantOpenComponent = -1762 };

static void no_component(NSDictionary **error) {
    if (!error) return;
    NSString *message = @"AppleScript is not available.";
    *error = @{NSAppleScriptErrorNumber : @(errOSACantOpenComponent), NSAppleScriptErrorMessage : message,
               NSAppleScriptErrorBriefMessage : message};
}

@implementation NSAppleScript {
    NSString *_source;
}
- (instancetype)initWithSource:(NSString *)source {
    if ((self = [super init])) _source = [source copy];
    return self;
}
- (instancetype)initWithContentsOfURL:(NSURL *)url error:(NSDictionary<NSString *, id> *_Nullable *_Nullable)errorInfo {
    NSError *error = nil;
    NSData *data = [NSData dataWithContentsOfURL:url options:0 error:&error];
    if (!data) {
        if (errorInfo)
            *errorInfo = @{NSAppleScriptErrorNumber : @-43 /* fnfErr */,
                           NSAppleScriptErrorMessage : error.localizedDescription ?: @"The script could not be read."};
        return nil;
    }
    /* A compiled script starts "FasdUAS"; only the component can read one. */
    NSString *source = data.length >= 4 && !memcmp(data.bytes, "Fasd", 4)
                           ? nil : [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!source) {
        no_component(errorInfo);
        return nil;
    }
    return [self initWithSource:source];
}
- (id)copyWithZone:(NSZone *)zone { return [[NSAppleScript alloc] initWithSource:_source]; }
- (NSString *)source { return _source; }
- (BOOL)isCompiled { return NO; }
- (BOOL)compileAndReturnError:(NSDictionary<NSString *, id> *_Nullable *_Nullable)errorInfo {
    no_component(errorInfo);
    return NO;
}
- (NSAppleEventDescriptor *)executeAndReturnError:(NSDictionary<NSString *, id> *_Nullable *_Nullable)errorInfo {
    no_component(errorInfo);
    return nil;
}
- (NSAppleEventDescriptor *)executeAppleEvent:(NSAppleEventDescriptor *)event error:(NSDictionary<NSString *, id> *_Nullable *_Nullable)errorInfo {
    no_component(errorInfo);
    return nil;
}
@end
