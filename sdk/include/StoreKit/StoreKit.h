/* StoreKit where there is no App Store: payments cannot be made, and what
 * is asked of the store fails with SKErrorPaymentNotAllowed. */
#ifndef BITTEN_STOREKIT_H
#define BITTEN_STOREKIT_H
#import <Foundation/Foundation.h>

#pragma clang assume_nonnull begin

extern NSErrorDomain const SKErrorDomain;
typedef NS_ENUM(NSInteger, SKErrorCode) {
    SKErrorUnknown,
    SKErrorClientInvalid,
    SKErrorPaymentCancelled,
    SKErrorPaymentInvalid,
    SKErrorPaymentNotAllowed,
    SKErrorStoreProductNotAvailable,
};

@class SKPaymentQueue, SKPaymentTransaction, SKProduct, SKRequest, SKProductsRequest, SKProductsResponse;

@interface SKPayment : NSObject <NSCopying, NSMutableCopying>
@property (readonly, copy) NSString *productIdentifier;
@property (readonly) NSInteger quantity;
@property (nullable, readonly, copy) NSString *applicationUsername;
@end
@interface SKMutablePayment : SKPayment
@property (copy) NSString *productIdentifier;
@property NSInteger quantity;
@property (nullable, copy) NSString *applicationUsername;
@end

@protocol SKPaymentTransactionObserver <NSObject>
- (void)paymentQueue:(SKPaymentQueue *)queue updatedTransactions:(NSArray<SKPaymentTransaction *> *)transactions;
@optional
- (void)paymentQueue:(SKPaymentQueue *)queue restoreCompletedTransactionsFailedWithError:(NSError *)error;
- (void)paymentQueueRestoreCompletedTransactionsFinished:(SKPaymentQueue *)queue;
@end

typedef NS_ENUM(NSInteger, SKPaymentTransactionState) {
    SKPaymentTransactionStatePurchasing,
    SKPaymentTransactionStatePurchased,
    SKPaymentTransactionStateFailed,
    SKPaymentTransactionStateRestored,
    SKPaymentTransactionStateDeferred,
};
@interface SKPaymentTransaction : NSObject
@property (readonly) SKPayment *payment;
@property (readonly) SKPaymentTransactionState transactionState;
@property (nullable, readonly) NSError *error;
@property (nullable, readonly) NSString *transactionIdentifier;
@property (nullable, readonly) NSDate *transactionDate;
@property (nullable, readonly) SKPaymentTransaction *originalTransaction;
@end

@interface SKPaymentQueue : NSObject
+ (instancetype)defaultQueue;
+ (BOOL)canMakePayments;
@property (readonly) NSArray<SKPaymentTransaction *> *transactions;
- (void)addTransactionObserver:(id<SKPaymentTransactionObserver>)observer;
- (void)removeTransactionObserver:(id<SKPaymentTransactionObserver>)observer;
- (void)addPayment:(SKPayment *)payment;
- (void)finishTransaction:(SKPaymentTransaction *)transaction;
- (void)restoreCompletedTransactions;
@end

@protocol SKRequestDelegate <NSObject>
@optional
- (void)requestDidFinish:(SKRequest *)request;
- (void)request:(SKRequest *)request didFailWithError:(NSError *)error;
@end
@interface SKRequest : NSObject
@property (nullable, weak) id<SKRequestDelegate> delegate;
- (void)start;
- (void)cancel;
@end
@protocol SKProductsRequestDelegate <SKRequestDelegate>
- (void)productsRequest:(SKProductsRequest *)request didReceiveResponse:(SKProductsResponse *)response;
@end
@interface SKProductsRequest : SKRequest
- (instancetype)initWithProductIdentifiers:(NSSet<NSString *> *)identifiers;
@property (nullable, weak) id<SKProductsRequestDelegate> delegate;
@end

#pragma clang assume_nonnull end
#endif
