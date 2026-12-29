// What programs hear of services that need what is not here: Vision's
// detectors, cameras on cables, Safari and its extensions, kept passkeys.
#import <AuthenticationServices/AuthenticationServices.h>
#import <CoreML/CoreML.h>
#import <IOBluetooth/IOBluetooth.h>
#import <ImageCaptureCore/ImageCaptureCore.h>
#import <SafariServices/SafariServices.h>
#import <Vision/Vision.h>
#include <dispatch/dispatch.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)
static BOOL wait_for(BOOL (^done)(void)) {
    for (int i = 0; i < 500 && !done(); i++) [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    return done();
}

@interface Listener : NSObject <ICDeviceBrowserDelegate, ASAuthorizationControllerDelegate>
@property BOOL enumerated;
@property NSError *error;
@end
@implementation Listener
- (void)deviceBrowser:(ICDeviceBrowser *)b didAddDevice:(ICDevice *)d moreComing:(BOOL)more { CHECK(!"a device"); }
- (void)deviceBrowser:(ICDeviceBrowser *)b didRemoveDevice:(ICDevice *)d moreGoing:(BOOL)more { CHECK(!"a device"); }
- (void)deviceBrowserDidEnumerateLocalDevices:(ICDeviceBrowser *)browser { self.enumerated = YES; }
- (void)authorizationController:(ASAuthorizationController *)controller didCompleteWithError:(NSError *)error { self.error = error; }
@end

int main(void) {
    @autoreleasepool {
        // Vision says it finds no codes, and fails a request in both places
        CHECK(VNDetectBarcodesRequest.supportedSymbologies.count == 0);
        __block NSError *heard = nil;
        VNDetectBarcodesRequest *codes = [[VNDetectBarcodesRequest alloc] initWithCompletionHandler:^(VNRequest *r, NSError *e) { heard = r.results ? nil : e; }];
        codes.symbologies = @[VNBarcodeSymbologyQR];
        VNDetectBarcodesRequest *copy = [codes copy];
        CHECK([copy.symbologies isEqual:@[@"VNBarcodeSymbologyQR"]] && copy.regionOfInterest.size.width == 1 && copy.completionHandler);
        NSError *error = nil;
        VNImageRequestHandler *handler = [[VNImageRequestHandler alloc] initWithData:[NSData data] options:@{}];
        CHECK(![handler performRequests:@[codes] error:&error] && error.code == VNErrorInternalError && [error.domain isEqual:VNErrorDomain] && heard == error);
        CHECK([handler performRequests:@[] error:NULL]);

        // no camera, once all have been looked for
        Listener *listener = [Listener new];
        ICDeviceBrowser *browser = [ICDeviceBrowser new];
        browser.delegate = listener;
        [browser start];
        CHECK(browser.browsing && !listener.enumerated && wait_for(^{ return listener.enumerated; }) && browser.devices.count == 0);
        [browser stop];
        CHECK(!browser.browsing);

        // no extension that Safari knows, and no windows of it
        __block NSError *unknown = nil;
        __block NSArray *windows = nil;
        [SFSafariApplication showPreferencesForExtensionWithIdentifier:@"org.example.x" completionHandler:^(NSError *e) { unknown = e; }];
        [SFSafariApplication getAllWindowsWithCompletionHandler:^(NSArray *w) { windows = w; }];
        CHECK(wait_for(^{ return (BOOL)(unknown && windows); }) && unknown.code == SFErrorNoExtensionFound && windows.count == 0);
        __block BOOL enabled = NO;
        [[SFSafariExtensionHandler new] validateToolbarItemInWindow:@"" validationHandler:^(BOOL on, NSString *badge) { enabled = on && !badge.length; }];
        CHECK(enabled);

        // passkeys: made as asked, not there when performed
        ASAuthorizationPlatformPublicKeyCredentialProvider *provider =
            [[ASAuthorizationPlatformPublicKeyCredentialProvider alloc] initWithRelyingPartyIdentifier:@"example.org"];
        NSData *some = [@"some" dataUsingEncoding:NSUTF8StringEncoding];
        ASAuthorizationPlatformPublicKeyCredentialRegistrationRequest *make = [provider createCredentialRegistrationRequestWithChallenge:some name:@"me" userID:some];
        CHECK([make.challenge isEqual:some] && [make.userVerificationPreference isEqual:@"preferred"] && [make.attestationPreference isEqual:@"none"]);
        ASAuthorizationPlatformPublicKeyCredentialAssertionRequest *use = [provider createCredentialAssertionRequestWithChallenge:some];
        use.allowedCredentials = @[[[ASAuthorizationPlatformPublicKeyCredentialDescriptor alloc] initWithCredentialID:some]];
        CHECK([use.relyingPartyIdentifier isEqual:@"example.org"] && [use.allowedCredentials[0].credentialID isEqual:some]);
        ASAuthorizationController *controller = [[ASAuthorizationController alloc] initWithAuthorizationRequests:@[use]];
        controller.delegate = listener;
        [controller performRequests];
        CHECK(!listener.error && wait_for(^{ return (BOOL)!!listener.error; }) && listener.error.code == ASAuthorizationErrorFailed);
        listener.error = nil;
        [controller performRequestsWithOptions:ASAuthorizationControllerRequestOptionPreferImmediatelyAvailableCredentials];
        CHECK(wait_for(^{ return (BOOL)!!listener.error; }) && listener.error.code == ASAuthorizationErrorCanceled);
        listener.error = nil;
        [controller performAutoFillAssistedRequests];
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        CHECK(!listener.error); // it waits for the user
        [controller cancel];
        CHECK(wait_for(^{ return (BOOL)!!listener.error; }) && listener.error.code == ASAuthorizationErrorCanceled);
        ASAuthorizationWebBrowserPublicKeyCredentialManager *manager = [ASAuthorizationWebBrowserPublicKeyCredentialManager new];
        __block NSInteger state = -1;
        [manager requestAuthorizationForPublicKeyCredentials:^(ASAuthorizationWebBrowserPublicKeyCredentialManagerAuthorizationState s) { state = s; }];
        CHECK(wait_for(^{ return (BOOL)(state >= 0); }) && state == manager.authorizationStateForPlatformCredentials &&
              state == ASAuthorizationWebBrowserPublicKeyCredentialManagerAuthorizationStateDenied);
        CHECK(![[ASAuthorizationPublicKeyCredentialPRFAssertionInput alloc] initWithInputValues:nil perCredentialInputValues:nil]);
        CHECK([ASAuthorizationPublicKeyCredentialPRFRegistrationInput checkForSupport].shouldCheckForSupport);

        // Bluetooth without a controller
        CHECK(![IOBluetoothHostController defaultController] && ![IOBluetoothDevice pairedDevices].count);
        IOBluetoothDevice *device = [IOBluetoothDevice deviceWithAddressString:@"00:1B-dcAABBCC"];
        CHECK([device.addressString isEqual:@"00-1b-dc-aa-bb-cc"] && !device.isConnected && [device openConnection] != 0);
        CHECK(![IOBluetoothDevice deviceWithAddressString:@"00-11"] && [[IOBluetoothDeviceInquiry inquiryWithDelegate:nil] start] != 0);
        IOBluetoothSDPUUID *serial = [IOBluetoothSDPUUID uuid16:0x1101];
        CHECK(serial.length == 2 && [serial getUUIDWithLength:16].length == 16 && [serial isEqualToUUID:[IOBluetoothSDPUUID uuid32:0x1101]]);
        CHECK([[[serial getUUIDWithLength:16] getUUIDWithLength:2] isEqualToData:serial] && ![[IOBluetoothSDPUUID uuid32:0x10000] getUUIDWithLength:2]);

        // CoreML: its values are real, its models are not run
        MLMultiArray *a = [[MLMultiArray alloc] initWithShape:@[@2, @3] dataType:MLMultiArrayDataTypeFloat32 error:&error];
        a[@[@1, @2]] = @2.5;
        CHECK(a.count == 6 && [a.strides isEqual:@[@3, @1]] && ((float *)a.dataPointer)[5] == 2.5f && [a[5] isEqual:@2.5] && [a[0] isEqual:@0]);
        CHECK(![[MLMultiArray alloc] initWithShape:@[@2] dataType:(MLMultiArrayDataType)7 error:&error] && [error.domain isEqual:MLModelErrorDomain]);
        MLFeatureValue *v = [MLFeatureValue featureValueWithMultiArray:a];
        CHECK(v.type == MLFeatureTypeMultiArray && v.multiArrayValue == a && v.int64Value == 0 && !v.isUndefined);
        CHECK([[MLFeatureValue featureValueWithInt64:7] isEqual:[MLFeatureValue featureValueWithInt64:7]]);
        CHECK(![MLModel modelWithContentsOfURL:[NSURL fileURLWithPath:@"/nowhere.mlmodelc"] error:&error] && error.code == MLModelErrorIO);
        CHECK(MLModel.availableComputeDevices.count == 1);
        puts("absent services ok");
    }
    return 0;
}
