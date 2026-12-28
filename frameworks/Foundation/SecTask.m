/* SecTask: what a process's code signature claims. The running program's
 * entitlements are read from its own Mach-O signature; other processes are
 * described by nothing but their existence. */
#import <Foundation/Foundation.h>
#include <string.h>
#include <unistd.h>

struct mach_header_64 { uint32_t magic, cputype, cpusubtype, filetype, ncmds, sizeofcmds, flags, reserved; };
struct load_command { uint32_t cmd, cmdsize; };
struct segment_command_64 {
    uint32_t cmd, cmdsize;
    char segname[16];
    uint64_t vmaddr, vmsize, fileoff, filesize;
};
struct linkedit_data_command { uint32_t cmd, cmdsize, dataoff, datasize; };
enum { LC_SEGMENT_64 = 0x19, LC_CODE_SIGNATURE = 0x1d };

extern const struct mach_header_64 *_dyld_get_image_header(uint32_t index);
extern intptr_t _dyld_get_image_vmaddr_slide(uint32_t index);

@interface BNSecTask : NSObject {
  @public
    NSDictionary *_entitlements;
    NSString *_identifier;
}
@end
@implementation BNSecTask
@end

struct blob { uint32_t magic, length; };
struct blob_index { uint32_t type, offset; };

/* The signature lies in __LINKEDIT, which is mapped with the program. */
static void read_signature(BNSecTask *task) {
    const struct mach_header_64 *mh = _dyld_get_image_header(0);
    if (!mh) return;
    const struct load_command *lc = (const void *)(mh + 1);
    const struct linkedit_data_command *signature = NULL;
    const struct segment_command_64 *linkedit = NULL;
    for (uint32_t i = 0; i < mh->ncmds; i++, lc = (const void *)((const char *)lc + lc->cmdsize)) {
        if (lc->cmd == LC_CODE_SIGNATURE) signature = (const void *)lc;
        else if (lc->cmd == LC_SEGMENT_64 && !strcmp(((const struct segment_command_64 *)lc)->segname, "__LINKEDIT"))
            linkedit = (const void *)lc;
    }
    if (!signature || !linkedit || signature->dataoff < linkedit->fileoff ||
        signature->dataoff + (uint64_t)signature->datasize > linkedit->fileoff + linkedit->filesize ||
        signature->datasize < 12) return;
    const char *base = (const char *)linkedit->vmaddr + _dyld_get_image_vmaddr_slide(0) +
                       (signature->dataoff - linkedit->fileoff);
    const uint32_t *super = (const void *)base;
    uint32_t size = signature->datasize, count = __builtin_bswap32(super[2]);
    if (__builtin_bswap32(super[0]) != 0xfade0cc0 || count > (size - 12) / 8) return;
    const struct blob_index *index = (const void *)(super + 3);
    for (uint32_t i = 0; i < count; i++) {
        uint32_t offset = __builtin_bswap32(index[i].offset);
        if (offset > size - 8) continue;
        const struct blob *b = (const void *)(base + offset);
        uint32_t length = __builtin_bswap32(b->length), magic = __builtin_bswap32(b->magic);
        if (length < 8 || length > size - offset) continue;
        if (magic == 0xfade7171) {
            NSData *plist = [NSData dataWithBytes:b + 1 length:length - 8];
            id read = [NSPropertyListSerialization propertyListWithData:plist options:0 format:NULL error:NULL];
            if ([read isKindOfClass:[NSDictionary class]]) task->_entitlements = read;
        } else if (magic == 0xfade0c02 && !task->_identifier && length > 24) {
            uint32_t at = __builtin_bswap32(((const uint32_t *)b)[5]);
            if (at < length && memchr((const char *)b + at, 0, length - at))
                task->_identifier = [NSString stringWithUTF8String:(const char *)b + at];
        }
    }
}

#define TASK(t) ((__bridge BNSecTask *)(t))
void *SecTaskCreateFromSelf(CFAllocatorRef allocator) {
    static BNSecTask *me;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        me = [BNSecTask new];
        read_signature(me);
    });
    return (__bridge_retained void *)me;
}
struct audit { uint32_t val[8]; };
void *SecTaskCreateWithAuditToken(CFAllocatorRef allocator, struct audit token) {
    if (token.val[5] == (uint32_t)getpid()) return SecTaskCreateFromSelf(allocator);
    return (__bridge_retained void *)[BNSecTask new];
}
CFTypeID SecTaskGetTypeID(void) {
    static void *any;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ any = SecTaskCreateFromSelf(NULL); });
    return CFGetTypeID(any);
}
CFTypeRef SecTaskCopyValueForEntitlement(void *task, CFStringRef name, CFErrorRef *error) {
    if (error) *error = NULL;
    return task && name ? (__bridge_retained CFTypeRef)TASK(task)->_entitlements[(__bridge NSString *)name] : NULL;
}
CFDictionaryRef SecTaskCopyValuesForEntitlements(void *task, CFArrayRef names, CFErrorRef *error) {
    if (error) *error = NULL;
    if (!task) return NULL;
    NSMutableDictionary *found = [NSMutableDictionary dictionary];
    for (NSString *name in (__bridge NSArray *)names) {
        id value = TASK(task)->_entitlements[name];
        if (value) found[name] = value;
    }
    return (__bridge_retained CFDictionaryRef)found;
}
CFStringRef SecTaskCopySigningIdentifier(void *task, CFErrorRef *error) {
    if (error) *error = NULL;
    return task ? (__bridge_retained CFStringRef)TASK(task)->_identifier : NULL;
}
/* Signatures are read, never checked: no CS_VALID here. */
uint32_t SecTaskGetCodeSignStatus(void *task) { return 0; }
