/* NSAppleEventManager.
 *
 * There is no Apple event transport between processes here: an event
 * sent to this process goes straight to its handler, and nothing else
 * arrives. Handlers are set with setEventHandler:andSelector:...; an event
 * with no handler goes to the scripting commands of the application's
 * scripting definition (the sdef its Info.plist names), which are read on
 * first use: the command's class is made, given its direct parameter,
 * receivers and arguments, and executed, and its result is the reply. */
#import "NSScriptingInternal.h"

NSNotificationName const NSAppleEventManagerWillProcessFirstEventNotification =
    @"NSAppleEventManagerWillProcessFirstEventNotification";

@interface BNAEHandler : NSObject
@property (weak) id target;
@property SEL selector;
@end
@implementation BNAEHandler
@end

@interface BNAESuspension : NSObject
@property NSAppleEventDescriptor *event, *reply;
@property BOOL resumed;
@end
@implementation BNAESuspension
@end

@implementation NSAppleEventManager {
    NSMutableDictionary<NSString *, BNAEHandler *> *_handlers;
    NSAppleEventDescriptor *_current, *_currentReply;
    BNAESuspension *_suspended;
    BOOL _sawFirst;
}
+ (NSAppleEventManager *)sharedAppleEventManager {
    static NSAppleEventManager *m;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ m = [NSAppleEventManager new]; });
    return m;
}
- (instancetype)init {
    if ((self = [super init])) _handlers = [NSMutableDictionary dictionary];
    return self;
}
static NSString *handler_key(AEEventClass c, AEEventID i) { return [NSString stringWithFormat:@"%08x%08x", c, i]; }
- (void)setEventHandler:(id)handler andSelector:(SEL)sel forEventClass:(AEEventClass)c andEventID:(AEEventID)i {
    BNAEHandler *h = [BNAEHandler new];
    h.target = handler;
    h.selector = sel;
    @synchronized(self) { _handlers[handler_key(c, i)] = h; }
}
- (void)removeEventHandlerForEventClass:(AEEventClass)c andEventID:(AEEventID)i {
    @synchronized(self) { [_handlers removeObjectForKey:handler_key(c, i)]; }
}
- (OSErr)dispatchRawAppleEvent:(const AppleEvent *)event withRawReply:(AppleEvent *)reply handlerRefCon:(void *)refCon {
    return errAEEventNotHandled;
}
- (NSAppleEventDescriptor *)currentAppleEvent { return _current; }
- (NSAppleEventDescriptor *)currentReplyAppleEvent { return _currentReply; }
- (NSAppleEventManagerSuspensionID)suspendCurrentAppleEvent {
    if (!_current) return NULL;
    BNAESuspension *s = [BNAESuspension new];
    s.event = _current;
    s.reply = _currentReply;
    _suspended = s;
    return (__bridge_retained NSAppleEventManagerSuspensionID)s;
}
- (NSAppleEventDescriptor *)appleEventForSuspensionID:(NSAppleEventManagerSuspensionID)sid {
    return ((__bridge BNAESuspension *)sid).event;
}
- (NSAppleEventDescriptor *)replyAppleEventForSuspensionID:(NSAppleEventManagerSuspensionID)sid {
    return ((__bridge BNAESuspension *)sid).reply;
}
- (void)setCurrentAppleEventAndReplyEventWithSuspensionID:(NSAppleEventManagerSuspensionID)sid {
    BNAESuspension *s = (__bridge BNAESuspension *)sid;
    _current = s.event;
    _currentReply = s.reply;
}
- (void)resumeWithSuspensionID:(NSAppleEventManagerSuspensionID)sid {
    BNAESuspension *s = (__bridge_transfer BNAESuspension *)sid;
    s.resumed = YES;
}

- (NSAppleEventDescriptor *)_bn_dispatchEvent:(NSAppleEventDescriptor *)event {
    if (!_sawFirst) {
        _sawFirst = YES;
        [[NSNotificationCenter defaultCenter] postNotificationName:NSAppleEventManagerWillProcessFirstEventNotification
                                                            object:self];
    }
    NSAppleEventDescriptor *reply = [NSAppleEventDescriptor appleEventWithEventClass:kCoreEventClass eventID:kAEAnswer
                                                                    targetDescriptor:nil returnID:event.returnID
                                                                       transactionID:event.transactionID];
    NSAppleEventDescriptor *savedEvent = _current, *savedReply = _currentReply;
    _current = event;
    _currentReply = reply;
    BNAEHandler *h;
    @synchronized(self) {
        h = _handlers[handler_key(event.eventClass, event.eventID)] ?: _handlers[handler_key(event.eventClass, typeWildCard)]
                                                                      ?: _handlers[handler_key(typeWildCard, typeWildCard)];
    }
    id target = h.target;
    if (target && h.selector) {
        ((void (*)(id, SEL, id, id))objc_msgSend)(target, h.selector, event, reply);
    } else if (![self _bn_runScriptCommand:event reply:reply]) {
        [reply setParamDescriptor:[NSAppleEventDescriptor descriptorWithInt32:errAEEventNotHandled] forKeyword:keyErrorNumber];
    }
    _current = savedEvent;
    _currentReply = savedReply;
    return reply;
}

/* An event of the scripting definition: its command, executed. */
- (BOOL)_bn_runScriptCommand:(NSAppleEventDescriptor *)event reply:(NSAppleEventDescriptor *)reply {
    BNLoadScriptingDefinition();
    NSString *code = [[BNFourCharString(event.eventClass) stringByAppendingString:BNFourCharString(event.eventID)]
        stringByReplacingOccurrencesOfString:@"'" withString:@""];
    NSScriptCommandDescription *desc = BNCommandsByCode[code];
    if (!desc) return NO;
    NSScriptCommand *cmd = [desc createCommandInstance];
    [cmd _bn_setAppleEvent:event];
    NSAppleEventDescriptor *direct = [event paramDescriptorForKeyword:keyDirectObject];
    id directObject = BNObjectFromDescriptor(direct);
    if ([directObject isKindOfClass:[NSScriptObjectSpecifier class]]) cmd.receiversSpecifier = directObject;
    else cmd.directParameter = directObject;
    NSMutableDictionary *args = [NSMutableDictionary dictionary];
    for (NSString *name in desc.argumentNames) {
        NSAppleEventDescriptor *d = [event paramDescriptorForKeyword:[desc appleEventCodeForArgumentWithName:name]];
        id o = BNObjectFromDescriptor(d);
        if (o) args[name] = o;
    }
    cmd.arguments = args;
    id result = [cmd executeCommand];
    if (cmd.scriptErrorNumber) {
        [reply setParamDescriptor:[NSAppleEventDescriptor descriptorWithInt32:(SInt32)cmd.scriptErrorNumber]
                       forKeyword:keyErrorNumber];
        if (cmd.scriptErrorString)
            [reply setParamDescriptor:[NSAppleEventDescriptor descriptorWithString:cmd.scriptErrorString]
                           forKeyword:keyErrorString];
    } else if (result) {
        [reply setParamDescriptor:BNDescriptorFromObject(result) forKeyword:keyAEResult];
    }
    return YES;
}
@end
