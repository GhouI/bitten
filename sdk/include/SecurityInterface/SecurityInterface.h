/* bitten SDK: SecurityInterface's panels that show certificates. */
#ifndef BITTEN_SECURITYINTERFACE_H
#define BITTEN_SECURITYINTERFACE_H
#import <AppKit/AppKit.h>

typedef const struct CF_BRIDGED(id) __SecTrust *SecTrustRef;

/* The certificates of a chain, one after another, with a button to close
 * the panel (NSModalResponseOK) and, given a title, another
 * (NSModalResponseCancel). */
@interface SFCertificatePanel : NSPanel
+ (SFCertificatePanel *)sharedCertificatePanel;
- (NSInteger)runModalForCertificates:(NSArray *)certificates showGroup:(BOOL)showGroup;
- (NSInteger)runModalForTrust:(SecTrustRef)trust showGroup:(BOOL)showGroup;
/* The selector takes the panel, the response and the context. */
- (void)beginSheetForWindow:(NSWindow *)window
              modalDelegate:(id)delegate
             didEndSelector:(SEL)selector
                contextInfo:(void *)context
               certificates:(NSArray *)certificates
                  showGroup:(BOOL)showGroup;
- (void)beginSheetForWindow:(NSWindow *)window
              modalDelegate:(id)delegate
             didEndSelector:(SEL)selector
                contextInfo:(void *)context
                      trust:(SecTrustRef)trust
                  showGroup:(BOOL)showGroup;
- (void)setDefaultButtonTitle:(NSString *)title;
- (void)setAlternateButtonTitle:(NSString *)title;
@property (strong) id policies;
@property BOOL showsHelp;
@property (copy) NSString *helpAnchor;
@end

/* The same, asking whether to go on with a chain that is not trusted. */
@interface SFCertificateTrustPanel : SFCertificatePanel
+ (SFCertificateTrustPanel *)sharedCertificateTrustPanel;
- (NSInteger)runModalForTrust:(SecTrustRef)trust message:(NSString *)message;
- (void)beginSheetForWindow:(NSWindow *)window
              modalDelegate:(id)delegate
             didEndSelector:(SEL)selector
                contextInfo:(void *)context
                      trust:(SecTrustRef)trust
                    message:(NSString *)message;
@property (copy) NSString *informativeText;
@end
#endif
