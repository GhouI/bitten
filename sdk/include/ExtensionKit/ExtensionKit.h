/* ExtensionKit's view controllers. Their configuration, and the scenes an
 * extension offers, are Swift (frameworks/ExtensionKit). */
#ifndef BITTEN_EXTENSIONKIT_H
#define BITTEN_EXTENSIONKIT_H
#import <AppKit/AppKit.h>

#pragma clang assume_nonnull begin
@class EXHostViewController;

@protocol EXHostViewControllerDelegate <NSObject>
@optional
- (void)hostViewControllerDidActivate:(EXHostViewController *)viewController;
- (void)hostViewControllerWillDeactivate:(EXHostViewController *)viewController error:(nullable NSError *)error;
@end

/* Shows an extension's view. */
@interface EXHostViewController : NSViewController
@property (nullable, weak) id<EXHostViewControllerDelegate> delegate;
/* Shown while no extension is. */
@property (null_resettable, nonatomic, strong) NSView *placeholderView;
/* For the Swift part: its configuration. */
@property (nullable, strong) id _bn_configuration;
@end

/* Lists the extensions for the app's extension points. */
@interface EXAppExtensionBrowserViewController : NSViewController
@end
#pragma clang assume_nonnull end
#endif
