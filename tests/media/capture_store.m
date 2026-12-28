/* What is not there: cameras, screen sharing, an App Store. Programs hear
 * so in the way each framework tells them. */
#import <AVFoundation/AVFoundation.h>
#import <ScreenCaptureKit/ScreenCaptureKit.h>
#import <StoreKit/StoreKit.h>
#include <stdio.h>
#include <stdlib.h>

#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); exit(1); } } while (0)

static BOOL spin_until(BOOL (^done)(void)) {
    for (int i = 0; i < 500 && !done(); i++) [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    return done();
}

@interface Listener : NSObject <SCContentSharingPickerObserver, SKPaymentTransactionObserver, SKProductsRequestDelegate>
@property NSError *picker, *restore, *products;
@property SKPaymentTransaction *transaction;
@end
@implementation Listener
- (void)contentSharingPicker:(SCContentSharingPicker *)picker didCancelForStream:(SCStream *)stream {}
- (void)contentSharingPicker:(SCContentSharingPicker *)picker didUpdateWithFilter:(SCContentFilter *)filter forStream:(SCStream *)stream {}
- (void)contentSharingPickerStartDidFailWithError:(NSError *)error { self.picker = error; }
- (void)paymentQueue:(SKPaymentQueue *)queue updatedTransactions:(NSArray<SKPaymentTransaction *> *)transactions {
    self.transaction = transactions.firstObject;
}
- (void)paymentQueue:(SKPaymentQueue *)queue restoreCompletedTransactionsFailedWithError:(NSError *)error { self.restore = error; }
- (void)productsRequest:(SKProductsRequest *)request didReceiveResponse:(SKProductsResponse *)response { CHECK(0); }
- (void)request:(SKRequest *)request didFailWithError:(NSError *)error { self.products = error; }
@end

int main(void) {
    @autoreleasepool {
        AVCaptureDeviceDiscoverySession *search =
            [AVCaptureDeviceDiscoverySession discoverySessionWithDeviceTypes:@[ AVCaptureDeviceTypeBuiltInWideAngleCamera ]
                                                                   mediaType:AVMediaTypeVideo
                                                                    position:AVCaptureDevicePositionUnspecified];
        CHECK(search.devices.count == 0 && [AVCaptureDevice devicesWithMediaType:AVMediaTypeVideo].count == 0);
        CHECK(![AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo]);
        CHECK(AVCaptureDevice.activeMicrophoneMode == AVCaptureMicrophoneModeStandard);
        AVCaptureSession *session = [AVCaptureSession new];
        AVCaptureVideoDataOutput *output = [AVCaptureVideoDataOutput new];
        CHECK([session canAddOutput:output]);
        [session addOutput:output];
        CHECK(session.outputs.count == 1 && ![session canAddOutput:output]);
        __block int started = 0;
        id token = [[NSNotificationCenter defaultCenter] addObserverForName:AVCaptureSessionDidStartRunningNotification
                                                                     object:session
                                                                      queue:nil
                                                                 usingBlock:^(NSNotification *n) { started++; }];
        [session startRunning];
        [session startRunning];
        CHECK(session.running && started == 1);
        [session stopRunning];
        CHECK(!session.running);
        [[NSNotificationCenter defaultCenter] removeObserver:token];

        Listener *listener = [Listener new];
        [SCContentSharingPicker.sharedPicker addObserver:listener];
        [SCContentSharingPicker.sharedPicker present];
        CHECK(spin_until(^{ return (BOOL)(listener.picker != nil); }));
        CHECK(listener.picker.code == SCStreamErrorUserDeclined);

        SKPaymentQueue *queue = [SKPaymentQueue defaultQueue];
        CHECK(queue && ![SKPaymentQueue canMakePayments]);
        [queue addTransactionObserver:listener];
        SKMutablePayment *payment = [SKMutablePayment new];
        payment.productIdentifier = @"test.product";
        payment.quantity = 2;
        [queue addPayment:payment];
        [queue restoreCompletedTransactions];
        SKProductsRequest *request = [[SKProductsRequest alloc] initWithProductIdentifiers:[NSSet setWithObject:@"test.product"]];
        request.delegate = listener;
        [request start];
        CHECK(spin_until(^{ return (BOOL)(listener.transaction && listener.restore && listener.products); }));
        CHECK(listener.transaction.transactionState == SKPaymentTransactionStateFailed);
        CHECK(listener.transaction.payment.quantity == 2 && [listener.transaction.payment.productIdentifier isEqualToString:@"test.product"]);
        CHECK(queue.transactions.count == 1);
        [queue finishTransaction:listener.transaction];
        CHECK(queue.transactions.count == 0 && listener.products.code == SKErrorPaymentNotAllowed);
    }
    puts("capture and store ok");
    return 0;
}
