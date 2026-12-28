/* StoreKit without an App Store (see the header). */
#import <StoreKit/StoreKit.h>

NSErrorDomain const SKErrorDomain = @"SKErrorDomain";

static NSError *no_store(void) {
    return [NSError errorWithDomain:SKErrorDomain
                               code:SKErrorPaymentNotAllowed
                           userInfo:@{NSLocalizedDescriptionKey : @"There is no App Store on this machine."}];
}

@implementation SKPayment {
@protected
    NSString *_productIdentifier, *_applicationUsername;
    NSInteger _quantity;
}
- (instancetype)init {
    if ((self = [super init])) {
        _productIdentifier = @"";
        _quantity = 1;
    }
    return self;
}
- (NSString *)productIdentifier { return _productIdentifier; }
- (NSInteger)quantity { return _quantity; }
- (NSString *)applicationUsername { return _applicationUsername; }
static id copied(SKPayment *from, Class class) {
    SKPayment *copy = [class new];
    copy->_productIdentifier = from->_productIdentifier;
    copy->_applicationUsername = from->_applicationUsername;
    copy->_quantity = from->_quantity;
    return copy;
}
- (id)copyWithZone:(NSZone *)zone { return copied(self, [SKPayment class]); }
- (id)mutableCopyWithZone:(NSZone *)zone { return copied(self, [SKMutablePayment class]); }
@end
@implementation SKMutablePayment
@dynamic productIdentifier, quantity, applicationUsername;
- (void)setProductIdentifier:(NSString *)identifier { _productIdentifier = [identifier copy]; }
- (void)setQuantity:(NSInteger)quantity { _quantity = quantity; }
- (void)setApplicationUsername:(NSString *)name { _applicationUsername = [name copy]; }
@end

@interface SKPaymentTransaction ()
- (instancetype)initFailed:(SKPayment *)payment;
@end
@implementation SKPaymentTransaction
- (instancetype)initFailed:(SKPayment *)payment {
    if ((self = [super init])) {
        _payment = [payment copy];
        _transactionState = SKPaymentTransactionStateFailed;
        _error = no_store();
        _transactionDate = [NSDate date];
        _transactionIdentifier = [NSUUID UUID].UUIDString;
    }
    return self;
}
@end

@implementation SKPaymentQueue {
    NSHashTable<id<SKPaymentTransactionObserver>> *_observers;
    NSMutableArray<SKPaymentTransaction *> *_transactions;
}
+ (instancetype)defaultQueue {
    static SKPaymentQueue *queue;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ queue = [self new]; });
    return queue;
}
+ (BOOL)canMakePayments { return NO; }
- (instancetype)init {
    if ((self = [super init])) {
        _observers = [NSHashTable weakObjectsHashTable];
        _transactions = [NSMutableArray array];
    }
    return self;
}
- (NSArray<SKPaymentTransaction *> *)transactions {
    @synchronized(self) { return [_transactions copy]; }
}
- (void)addTransactionObserver:(id<SKPaymentTransactionObserver>)observer {
    @synchronized(self) { [_observers addObject:observer]; }
}
- (void)removeTransactionObserver:(id<SKPaymentTransactionObserver>)observer {
    @synchronized(self) { [_observers removeObject:observer]; }
}
- (void)_bn_tell:(void (^)(id<SKPaymentTransactionObserver> observer))tell {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSArray *observers;
        @synchronized(self) { observers = self->_observers.allObjects; }
        for (id<SKPaymentTransactionObserver> observer in observers) tell(observer);
    });
}
- (void)addPayment:(SKPayment *)payment {
    SKPaymentTransaction *failed = [[SKPaymentTransaction alloc] initFailed:payment];
    @synchronized(self) { [_transactions addObject:failed]; }
    [self _bn_tell:^(id<SKPaymentTransactionObserver> observer) { [observer paymentQueue:self updatedTransactions:@[ failed ]]; }];
}
- (void)finishTransaction:(SKPaymentTransaction *)transaction {
    @synchronized(self) { [_transactions removeObject:transaction]; }
}
- (void)restoreCompletedTransactions {
    [self _bn_tell:^(id<SKPaymentTransactionObserver> observer) {
        if ([observer respondsToSelector:@selector(paymentQueue:restoreCompletedTransactionsFailedWithError:)])
            [observer paymentQueue:self restoreCompletedTransactionsFailedWithError:no_store()];
    }];
}
@end

@implementation SKRequest {
    BOOL _cancelled;
}
- (void)start {
    _cancelled = NO;
    dispatch_async(dispatch_get_main_queue(), ^{
        id<SKRequestDelegate> delegate = self.delegate;
        if (!self->_cancelled && [delegate respondsToSelector:@selector(request:didFailWithError:)])
            [delegate request:self didFailWithError:no_store()];
    });
}
- (void)cancel { _cancelled = YES; }
@end
@implementation SKProductsRequest
@dynamic delegate;
- (instancetype)initWithProductIdentifiers:(NSSet<NSString *> *)identifiers { return [super init]; }
@end
