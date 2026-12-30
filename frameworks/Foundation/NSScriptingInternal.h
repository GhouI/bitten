/* Shared by Apple events and scripting: NSAppleEventDescriptor.m,
 * NSAppleEventManager.m, NSScriptDescriptions.m, NSScriptCommand.m and
 * NSScriptObjectSpecifier.m. */
#import "FoundationInternal.h"
#import <objc/message.h>

static inline FourCharCode BNFourCharCode(NSString *s) {
    const char *u = s.UTF8String;
    if (!u || strlen(u) < 4) return 0;
    return (FourCharCode)(unsigned char)u[0] << 24 | (FourCharCode)(unsigned char)u[1] << 16 |
           (FourCharCode)(unsigned char)u[2] << 8 | (unsigned char)u[3];
}

NSString *BNFourCharString(FourCharCode c);
/* A command's key in BNCommandsByCode. */
static inline NSString *BNEventCode(FourCharCode eventClass, FourCharCode code) {
    return [NSString stringWithFormat:@"%08x%08x", eventClass, code];
}
id BNObjectFromDescriptor(NSAppleEventDescriptor *d);
NSAppleEventDescriptor *BNDescriptorFromObject(id o);
@interface NSAppleEventDescriptor ()
- (void)_bn_setType:(DescType)t;
@end

/* The scripting definition's commands, by event class and ID together, and
 * its classes by code (NSScriptDescriptions.m). */
void BNLoadScriptingDefinition(void); /* before the tables are used */
extern NSMutableDictionary<NSString *, NSScriptCommandDescription *> *BNCommandsByCode;
extern NSMutableDictionary<NSNumber *, NSScriptClassDescription *> *BNClassesByCode;

@interface NSScriptCommand ()
- (void)_bn_setAppleEvent:(NSAppleEventDescriptor *)e;
@end

/* Whether valueForKey: can answer without raising. */
BOOL BNHasKey(id o, NSString *key);
/* The application, if it has one. */
id BNTopContainer(void);
