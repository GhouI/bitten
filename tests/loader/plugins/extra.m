/* A bundle of code for NSBundle to load. */
#import <Foundation/Foundation.h>
#include <stdlib.h>

__attribute__((visibility("default"))) int extra_value = 42;

@interface ExtraFirst : NSObject
@end
@implementation ExtraFirst
+ (void)load { setenv("EXTRA_LOAD", "1", 1); }
+ (void)initialize { setenv("EXTRA_INITIALIZE", "1", 1); }
@end
@interface ExtraPrincipal : NSObject
@end
@implementation ExtraPrincipal
@end
__attribute__((constructor)) static void start(void) { setenv("EXTRA_START", getenv("EXTRA_LOAD") ? "after" : "before", 1); }
