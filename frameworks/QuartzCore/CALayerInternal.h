/* What the layer classes share. */
#pragma once
#import <QuartzCore/QuartzCore.h>

/* Stores a CoreFoundation value, retained, in place of the one before. */
static inline void ca_set_retained(CFTypeRef *slot, CFTypeRef value) {
    if (value) CFRetain(value);
    if (*slot) CFRelease(*slot);
    *slot = value;
}

@interface CALayer (BittenContents)
- (void)_bn_storeContents:(id)contents;
@end
