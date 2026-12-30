/* Shared by NSPort.m and NSConnection.m. */
#import <Foundation/Foundation.h>
#import <Foundation/NSConnection.h>
#import <objc/runtime.h>
#include <stdatomic.h>

@interface NSPort (BittenPort)
/* The port with this number at a process's address; nil for one of this
 * process that no longer exists. */
+ (NSPort *)_bn_portWithNumber:(uint64_t)number address:(NSString *)address;
- (uint64_t)_bn_number;
- (NSString *)_bn_address;
- (BOOL)_bn_isLocal;
/* A run loop has the port now, or no longer. */
- (void)_bn_watchIn:(NSRunLoop *)loop;
- (void)_bn_leave:(NSRunLoop *)loop;
@end

/* This process's address, listening from the first call on. */
NSString *BNPortListen(int *listener);
/* A socket connected to a process, or -1 with errno. */
int BNPortConnect(NSString *address);

@interface NSPortCoder ()
- (instancetype)_bn_initWriting:(NSConnection *)connection __attribute__((objc_method_family(init)));
- (instancetype)_bn_initReading:(NSData *)data at:(size_t)offset connection:(NSConnection *)connection
    __attribute__((objc_method_family(init)));
@end
