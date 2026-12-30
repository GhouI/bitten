/* CoreFoundation's property list calls that take data and streams, over
 * NSPropertyListSerialization. */
#import "FoundationInternal.h"

#define OBJ(type, ref) ((__bridge type *)(ref))
#define GIVE(type, object) ((__bridge_retained type)(object))

static void give_error(CFErrorRef *out, NSError *e) {
    if (out) *out = e ? GIVE(CFErrorRef, e) : NULL;
}
CFTypeRef CFPropertyListCreateWithData(CFAllocatorRef a, CFDataRef data, CFOptionFlags options, CFIndex *format, CFErrorRef *error) {
    NSPropertyListFormat f = 0;
    NSError *e = nil;
    id plist = data ? [NSPropertyListSerialization propertyListWithData:OBJ(NSData, data) options:options format:&f error:&e] : nil;
    if (format) *format = (CFIndex)f;
    give_error(error, plist ? nil : e);
    return GIVE(CFTypeRef, plist);
}
CFTypeRef CFPropertyListCreateWithStream(CFAllocatorRef a, CFReadStreamRef stream, CFIndex length, CFOptionFlags options,
                                         CFIndex *format, CFErrorRef *error) {
    NSMutableData *data = [NSMutableData data];
    uint8_t buf[16384];
    while (!length || (CFIndex)data.length < length) {
        CFIndex want = length ? MIN((CFIndex)sizeof buf, length - (CFIndex)data.length) : (CFIndex)sizeof buf;
        CFIndex n = CFReadStreamRead(stream, buf, want);
        if (n < 0) {
            if (error) *error = CFReadStreamCopyError(stream);
            return NULL;
        }
        if (!n) break;
        [data appendBytes:buf length:(NSUInteger)n];
    }
    return CFPropertyListCreateWithData(a, (__bridge CFDataRef)data, options, format, error);
}
CFTypeRef CFPropertyListCreateFromXMLData(CFAllocatorRef a, CFDataRef data, CFOptionFlags options, CFStringRef *error) {
    CFErrorRef e = NULL;
    CFTypeRef plist = CFPropertyListCreateWithData(a, data, options, NULL, &e);
    if (error) *error = e ? GIVE(CFStringRef, OBJ(NSError, e).localizedDescription) : NULL;
    if (e) CFRelease(e);
    return plist;
}
CFDataRef CFPropertyListCreateData(CFAllocatorRef a, CFTypeRef plist, CFIndex format, CFOptionFlags options, CFErrorRef *error) {
    NSError *e = nil;
    NSData *d = plist ? [NSPropertyListSerialization dataWithPropertyList:(__bridge id)plist format:(NSPropertyListFormat)format
                                                                  options:options error:&e] : nil;
    give_error(error, d ? nil : e);
    return GIVE(CFDataRef, d);
}
/* How many bytes went out, or 0. The stream is open already. */
CFIndex CFPropertyListWrite(CFTypeRef plist, CFWriteStreamRef stream, CFIndex format, CFOptionFlags options, CFErrorRef *error) {
    NSError *e = nil;
    NSInteger n = [NSPropertyListSerialization writePropertyList:(__bridge id)plist toStream:OBJ(NSOutputStream, stream)
                                                          format:(NSPropertyListFormat)format options:options error:&e];
    give_error(error, n ? nil : e);
    return n;
}
CFDataRef CFPropertyListCreateXMLData(CFAllocatorRef a, CFTypeRef plist) {
    return CFPropertyListCreateData(a, plist, NSPropertyListXMLFormat_v1_0, 0, NULL);
}
Boolean CFPropertyListIsValid(CFTypeRef plist, CFIndex format) {
    return plist && [NSPropertyListSerialization propertyList:(__bridge id)plist isValidForFormat:(NSPropertyListFormat)format];
}
CFTypeRef CFPropertyListCreateDeepCopy(CFAllocatorRef a, CFTypeRef plist, CFOptionFlags options) {
    CFDataRef d = CFPropertyListCreateData(a, plist, NSPropertyListBinaryFormat_v1_0, 0, NULL);
    CFTypeRef copy = d ? CFPropertyListCreateWithData(a, d, options, NULL, NULL) : NULL;
    if (d) CFRelease(d);
    return copy;
}
