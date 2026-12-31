/* NSAppleEventManager.
 *
 * There is no Apple event transport between processes here: an event
 * sent to this process goes straight to its handler, and nothing else
 * arrives. Handlers are set with setEventHandler:andSelector:... and stand
 * in the C Apple Event Manager's table with those a program installs there,
 * so either interface finds, replaces and calls the other's. An event
 * with no handler goes to the scripting commands of the application's
 * scripting definition (the sdef its Info.plist names), which are read on
 * first use: the command's class is made, given its direct parameter,
 * receivers and arguments, and executed, and its result is the reply. */
#import "NSScriptingInternal.h"

typedef OSErr (*AEHandler)(const AppleEvent *event, AppleEvent *reply, void *refCon);
OSErr AEInstallEventHandler(AEEventClass c, AEEventID i, AEHandler handler, void *refCon, Boolean system);
OSErr AERemoveEventHandler(AEEventClass c, AEEventID i, AEHandler handler, Boolean system);
OSErr AEGetEventHandler(AEEventClass c, AEEventID i, AEHandler *handler, void **refCon, Boolean system);
OSErr AEDuplicateDesc(const AEDesc *desc, AEDesc *result);
OSErr AEDisposeDesc(AEDesc *desc);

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
static OSErr handle_raw(const AppleEvent *event, AppleEvent *reply, void *refCon) {
    return [[NSAppleEventManager sharedAppleEventManager] dispatchRawAppleEvent:event withRawReply:reply handlerRefCon:refCon];
}
static NSAppleEventDescriptor *copy_of(const AEDesc *desc) {
    AEDesc copy;
    return desc && !AEDuplicateDesc(desc, &copy) ? [[NSAppleEventDescriptor alloc] initWithAEDescNoCopy:&copy] : nil;
}
static NSString *handler_key(AEEventClass c, AEEventID i) { return [NSString stringWithFormat:@"%08x%08x", c, i]; }
- (void)setEventHandler:(id)handler andSelector:(SEL)sel forEventClass:(AEEventClass)c andEventID:(AEEventID)i {
    BNAEHandler *h = [BNAEHandler new];
    h.target = handler;
    h.selector = sel;
    @synchronized(self) { _handlers[handler_key(c, i)] = h; }
    AEInstallEventHandler(c, i, handle_raw, NULL, false);
}
- (void)removeEventHandlerForEventClass:(AEEventClass)c andEventID:(AEEventID)i {
    @synchronized(self) { [_handlers removeObjectForKey:handler_key(c, i)]; }
    AERemoveEventHandler(c, i, handle_raw, false);
}
- (OSErr)dispatchRawAppleEvent:(const AppleEvent *)event withRawReply:(AppleEvent *)reply handlerRefCon:(void *)refCon {
    NSAppleEventDescriptor *e = copy_of(event), *r = copy_of(reply);
    if (!e) return errAEEventNotHandled;
    if (r.descriptorType != typeAppleEvent) r = [self _bn_replyTo:e];
    if (![self _bn_handle:e reply:r]) return errAEEventNotHandled;
    if (reply) {
        AEDisposeDesc(reply);
        AEDuplicateDesc(r.aeDesc, reply);
    }
    return 0;
}
- (NSAppleEventDescriptor *)_bn_replyTo:(NSAppleEventDescriptor *)event {
    return [NSAppleEventDescriptor appleEventWithEventClass:kCoreEventClass eventID:kAEAnswer targetDescriptor:nil
                                                   returnID:event.returnID transactionID:event.transactionID];
}
/* The object that handles it, asked to; NO when there is none. */
- (BOOL)_bn_handle:(NSAppleEventDescriptor *)event reply:(NSAppleEventDescriptor *)reply {
    BNAEHandler *h;
    @synchronized(self) {
        h = _handlers[handler_key(event.eventClass, event.eventID)] ?: _handlers[handler_key(event.eventClass, typeWildCard)]
                                                                      ?: _handlers[handler_key(typeWildCard, typeWildCard)];
    }
    id target = h.target;
    if (!target || !h.selector) return NO;
    NSAppleEventDescriptor *savedEvent = _current, *savedReply = _currentReply;
    _current = event;
    _currentReply = reply;
    ((void (*)(id, SEL, id, id))objc_msgSend)(target, h.selector, event, reply);
    _current = savedEvent;
    _currentReply = savedReply;
    return YES;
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

- (void)_bn_handling:(NSAppleEventDescriptor *)event run:(void (^)(void))work {
    NSAppleEventDescriptor *savedEvent = _current, *savedReply = _currentReply;
    _current = event;
    _currentReply = nil;
    work();
    _current = savedEvent;
    _currentReply = savedReply;
}
- (NSAppleEventDescriptor *)_bn_dispatchEvent:(NSAppleEventDescriptor *)event {
    if (!_sawFirst) {
        _sawFirst = YES;
        [[NSNotificationCenter defaultCenter] postNotificationName:NSAppleEventManagerWillProcessFirstEventNotification
                                                            object:self];
    }
    NSAppleEventDescriptor *reply = [self _bn_replyTo:event];
    AEEventClass c = event.eventClass;
    AEHandler call = NULL;
    void *refCon = NULL;
    if (AEGetEventHandler(c, event.eventID, &call, &refCon, false) && AEGetEventHandler(c, typeWildCard, &call, &refCon, false))
        AEGetEventHandler(typeWildCard, typeWildCard, &call, &refCon, false);
    OSErr error = 0;
    if (call && call != handle_raw) { /* one the program installed in C */
        AEDesc raw;
        error = AEDuplicateDesc(reply.aeDesc, &raw);
        if (!error) {
            error = call(event.aeDesc, &raw, refCon);
            reply = [[NSAppleEventDescriptor alloc] initWithAEDescNoCopy:&raw];
        }
    } else if (![self _bn_handle:event reply:reply] && ![self _bn_runScriptCommand:event reply:reply]) {
        error = errAEEventNotHandled;
    }
    if (error && ![reply paramDescriptorForKeyword:keyErrorNumber])
        [reply setParamDescriptor:[NSAppleEventDescriptor descriptorWithInt32:error] forKeyword:keyErrorNumber];
    return reply;
}

/* An event of the scripting definition: its command, executed. */
- (BOOL)_bn_runScriptCommand:(NSAppleEventDescriptor *)event reply:(NSAppleEventDescriptor *)reply {
    BNLoadScriptingDefinition();
    NSScriptCommandDescription *desc = BNCommandsByCode[BNEventCode(event.eventClass, event.eventID)];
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
