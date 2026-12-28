/* macOS's own frameworks as bundles (NSBundleSystem.m), for NSBundle.m. */
#import <Foundation/Foundation.h>

/* Where the framework with this identifier is on macOS, or nil. */
NSString *bn_system_framework_path(NSString *identifier);
/* The Info.plist of the framework at a path, or nil when it is none of them. */
NSDictionary<NSString *, id> *bn_system_framework_info(NSString *path);
