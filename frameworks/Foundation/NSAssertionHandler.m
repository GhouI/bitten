/* NSAssertionHandler: what NSAssert and NSCAssert call. */
#import "FoundationInternal.h"

@implementation NSAssertionHandler
+ (NSAssertionHandler *)currentHandler {
    NSMutableDictionary *t = [NSThread currentThread].threadDictionary;
    NSAssertionHandler *h = t[@"NSAssertionHandler"];
    if (!h) t[@"NSAssertionHandler"] = h = [NSAssertionHandler new];
    return h;
}
- (void)handleFailureInMethod:(SEL)selector object:(id)object file:(NSString *)file lineNumber:(NSInteger)line
                  description:(NSString *)format, ... {
    va_list ap;
    va_start(ap, format);
    NSString *d = format ? [[NSString alloc] initWithFormat:format arguments:ap] : @"";
    va_end(ap);
    NSLog(@"*** Assertion failure in -[%@ %@], %@:%ld", [object class], NSStringFromSelector(selector), file, (long)line);
    [NSException raise:NSInternalInconsistencyException format:@"%@", d];
}
- (void)handleFailureInFunction:(NSString *)function file:(NSString *)file lineNumber:(NSInteger)line
                    description:(NSString *)format, ... {
    va_list ap;
    va_start(ap, format);
    NSString *d = format ? [[NSString alloc] initWithFormat:format arguments:ap] : @"";
    va_end(ap);
    NSLog(@"*** Assertion failure in %@(), %@:%ld", function, file, (long)line);
    [NSException raise:NSInternalInconsistencyException format:@"%@", d];
}
@end
