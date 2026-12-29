/* SMAppService with no launchd to register anything with: registering is not
 * permitted, and a service's status says whether the bundle has it. */
#import <ServiceManagement/ServiceManagement.h>

@implementation SMAppService {
    NSString *_file; /* in the main bundle; nil for the program itself */
}
+ (instancetype)serviceAt:(NSString *)file {
    SMAppService *s = [self new];
    s->_file = file;
    return s;
}
+ (SMAppService *)mainAppService { return [self serviceAt:nil]; }
+ (instancetype)loginItemServiceWithIdentifier:(NSString *)identifier {
    NSString *items = @"Contents/Library/LoginItems", *file = items;
    NSString *folder = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:items];
    for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:folder error:NULL])
        if ([[NSBundle bundleWithPath:[folder stringByAppendingPathComponent:name]].bundleIdentifier isEqual:identifier])
            file = [items stringByAppendingPathComponent:name];
    return [self serviceAt:file == items ? [items stringByAppendingPathComponent:identifier] : file];
}
+ (instancetype)agentServiceWithPlistName:(NSString *)name {
    return [self serviceAt:[@"Contents/Library/LaunchAgents" stringByAppendingPathComponent:name]];
}
+ (instancetype)daemonServiceWithPlistName:(NSString *)name {
    return [self serviceAt:[@"Contents/Library/LaunchDaemons" stringByAppendingPathComponent:name]];
}
- (SMAppServiceStatus)status {
    BOOL there = !_file || [NSFileManager.defaultManager fileExistsAtPath:[NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:_file]];
    return there ? SMAppServiceStatusNotRegistered : SMAppServiceStatusNotFound;
}
static NSError *not_permitted(void) {
    return [NSError errorWithDomain:@"SMAppServiceErrorDomain" code:1 userInfo:@{NSLocalizedDescriptionKey : @"Operation not permitted"}];
}
- (BOOL)registerAndReturnError:(NSError **)error {
    if (error) *error = not_permitted();
    return NO;
}
- (BOOL)unregisterAndReturnError:(NSError **)error {
    if (error) *error = not_permitted();
    return NO;
}
- (void)unregisterWithCompletionHandler:(void (^)(NSError *))handler {
    dispatch_async(dispatch_get_global_queue(0, 0), ^{ handler(not_permitted()); });
}
+ (SMAppServiceStatus)statusForLegacyURL:(NSURL *)url {
    return [NSFileManager.defaultManager fileExistsAtPath:url.path] ? SMAppServiceStatusNotRegistered : SMAppServiceStatusNotFound;
}
/* There is no such pane here to open. */
+ (void)openSystemSettingsLoginItems { NSLog(@"SMAppService: there are no login item settings on this system"); }
@end
