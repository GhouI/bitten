/* AppKitApplications.m: the applications there are, what each opens, and
 * starting them. The lists have the best first; roles is an LSRolesMask. */
#import <AppKit/AppKit.h>

BOOL bn_is_application(NSURL *url); /* a bundle with a program in it */
/* Whether a link alone may start it: it is in an Applications folder or in this program's own bundle. */
BOOL bn_link_may_start(NSURL *app);
NSArray<NSURL *> *bn_applications_with_identifier(NSString *identifier);
NSURL *bn_application_named(NSString *name); /* a path, or a name with or without .app */
NSArray<NSURL *> *bn_applications_for_type(NSString *type, uint32_t roles);
NSArray<NSURL *> *bn_applications_for_scheme(NSString *scheme);
NSArray<NSURL *> *bn_applications_for_url(NSURL *url, uint32_t roles);
BOOL bn_application_opens(NSURL *app, NSURL *url, uint32_t roles);
NSString *bn_uti_of_file(NSString *path); /* nil when there is no such file */
NSArray<NSRunningApplication *> *bn_running_applications(void); /* this one first */
/* Starts one, or hands the URLs to this program when it is the one. */
NSRunningApplication *bn_launch(NSURL *app, NSArray<NSURL *> *urls, NSWorkspaceOpenConfiguration *how, NSError **error);
NSArray<NSURL *> *bn_launch_urls(void); /* those this program was started with, once */
void bn_receive_urls(NSArray<NSURL *> *urls);
NSAppleEventDescriptor *bn_launch_event(NSArray<NSURL *> *urls);
