#import "FoundationInternal.h"

NSExceptionName const NSGenericException = @"NSGenericException";
NSExceptionName const NSUndefinedKeyException = @"NSUnknownKeyException";
NSExceptionName const NSRangeException = @"NSRangeException";
NSExceptionName const NSInvalidArgumentException = @"NSInvalidArgumentException";
NSExceptionName const NSInternalInconsistencyException = @"NSInternalInconsistencyException";
NSExceptionName const NSMallocException = @"NSMallocException";

typedef void NSUncaughtExceptionHandler(NSException *exception);
static NSUncaughtExceptionHandler *bn_uncaught_handler;

void NSSetUncaughtExceptionHandler(NSUncaughtExceptionHandler *handler) {
    bn_uncaught_handler = handler;
}

NSUncaughtExceptionHandler *NSGetUncaughtExceptionHandler(void) {
    return bn_uncaught_handler;
}

/* The runtime calls this once an exception turns out to have no handler,
 * with the stack that threw it still in place. The reason is written before
 * the program's own handler has its turn: one that reports crashes may end
 * the process, and nothing would say why it closed. */
static void bn_report_uncaught(id exception) {
    if ([exception isKindOfClass:[NSException class]]) {
        NSException *e = exception;
        dprintf(2, "*** Terminating app due to uncaught exception '%s', reason: '%s'\n",
                e.name.UTF8String, e.reason.UTF8String);
        dprintf(2, "*** First throw call stack:\n");
        for (NSString *line in e.callStackSymbols) dprintf(2, "%s\n", line.UTF8String);
        if (bn_uncaught_handler) bn_uncaught_handler(e);
    } else dprintf(2, "*** Terminating app due to uncaught exception of class '%s'\n", object_getClassName(exception));
}
static void bn_mutated(id collection) {
    BNRaise("NSGenericException", "*** Collection <%s: %p> was mutated while being enumerated.",
            object_getClassName(collection), collection);
}
__attribute__((constructor)) static void bn_install_handlers(void) {
    objc_setUncaughtExceptionHandler(bn_report_uncaught);
    objc_setEnumerationMutationHandler(bn_mutated);
}

/* Where it was made, which is nearly always where it is thrown. */
@implementation NSException
@synthesize callStackReturnAddresses = _callStackReturnAddresses;
+ (NSException *)exceptionWithName:(NSExceptionName)name reason:(NSString *)reason userInfo:(NSDictionary *)userInfo {
    return [[self alloc] initWithName:name reason:reason userInfo:userInfo];
}
+ (void)raise:(NSExceptionName)name format:(NSString *)format, ... {
    va_list ap;
    va_start(ap, format);
    NSString *reason = [[NSString alloc] initWithFormat:format arguments:ap];
    va_end(ap);
    @throw [self exceptionWithName:name reason:reason userInfo:nil];
}
- (instancetype)initWithName:(NSExceptionName)name reason:(NSString *)reason userInfo:(NSDictionary *)userInfo {
    if ((self = [super init])) {
        _name = [name copy];
        _reason = [reason copy];
        _userInfo = [userInfo copy];
        _callStackReturnAddresses = NSThread.callStackReturnAddresses;
    }
    return self;
}
- (NSArray<NSString *> *)callStackSymbols { return _bn_call_stack_symbols(_callStackReturnAddresses); }
- (void)raise { @throw self; }
- (id)copyWithZone:(NSZone *)zone { return self; }
- (NSString *)description { return _reason ?: _name; }
+ (void)raise:(NSExceptionName)name format:(NSString *)format arguments:(va_list)args {
    [[NSException exceptionWithName:name reason:[[NSString alloc] initWithFormat:format arguments:args] userInfo:nil] raise];
}
@end
