/* NSScriptCommand and the standard commands. */
#import "NSScriptingInternal.h"

/* ---- commands ---- */

static NSScriptCommand *currentCommand;

@implementation NSScriptCommand {
    NSScriptCommandDescription *_description;
    id _directParameter;
    NSScriptObjectSpecifier *_receivers;
    NSDictionary *_arguments;
    NSAppleEventDescriptor *_appleEvent;
    BOOL _suspended;
    id _result;
}
@synthesize scriptErrorNumber = _scriptErrorNumber, scriptErrorString = _scriptErrorString,
            scriptErrorOffendingObjectDescriptor = _scriptErrorOffendingObjectDescriptor,
            scriptErrorExpectedTypeDescriptor = _scriptErrorExpectedTypeDescriptor;
- (instancetype)init { return [self initWithCommandDescription:(id _Nonnull)nil]; }
- (instancetype)initWithCommandDescription:(NSScriptCommandDescription *)d {
    if ((self = [super init])) _description = d;
    return self;
}
- (NSScriptCommandDescription *)commandDescription { return _description; }
- (id)directParameter { return _directParameter; }
- (void)setDirectParameter:(id)p { _directParameter = p; }
- (NSScriptObjectSpecifier *)receiversSpecifier { return _receivers; }
- (void)setReceiversSpecifier:(NSScriptObjectSpecifier *)r { _receivers = r; }
- (NSDictionary *)arguments { return _arguments; }
- (void)setArguments:(NSDictionary *)a { _arguments = [a copy]; }
- (NSAppleEventDescriptor *)appleEvent { return _appleEvent; }
- (void)_bn_setAppleEvent:(NSAppleEventDescriptor *)e { _appleEvent = e; }

static id evaluate(id o) {
    if ([o isKindOfClass:[NSScriptObjectSpecifier class]]) return [o objectsByEvaluatingSpecifier];
    if ([o isKindOfClass:[NSArray class]]) {
        NSMutableArray *a = [NSMutableArray array];
        for (id e in o) [a addObject:evaluate(e) ?: [NSNull null]];
        return a;
    }
    return o;
}
- (id)evaluatedReceivers { return _receivers ? [_receivers objectsByEvaluatingSpecifier] : nil; }
- (NSDictionary *)evaluatedArguments {
    if (!_arguments) return nil;
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    for (NSString *k in _arguments) {
        id v = evaluate(_arguments[k]);
        if (!v) {
            _scriptErrorNumber = NSArgumentEvaluationScriptError;
            return nil;
        }
        d[k] = v;
    }
    return d;
}
- (BOOL)isWellFormed {
    if (!_description) return YES;
    for (NSString *n in _description.argumentNames)
        if (![_description isOptionalArgumentWithName:n] && !_arguments[n]) return NO;
    return YES;
}
- (id)performDefaultImplementation { return nil; }

/* The receivers' handler for the command if their class description names
 * one, else the command's own default implementation. */
- (id)executeCommand {
    NSScriptCommand *saved = currentCommand;
    currentCommand = self;
    id result = nil;
    if (!self.isWellFormed) {
        _scriptErrorNumber = NSRequiredArgumentsMissingScriptError;
    } else {
        id receivers = self.evaluatedReceivers;
        if (_receivers && !receivers) {
            _scriptErrorNumber = NSReceiverEvaluationScriptError;
        } else {
            NSArray *targets = !receivers ? @[] : [receivers isKindOfClass:[NSArray class]] ? receivers : @[receivers];
            BOOL handled = NO;
            NSMutableArray *results = [NSMutableArray array];
            for (id t in targets) {
                SEL s = [[NSScriptClassDescription classDescriptionForClass:[t class]] selectorForCommand:_description];
                if (s && [t respondsToSelector:s]) {
                    id r = ((id(*)(id, SEL, id))objc_msgSend)(t, s, self);
                    if (r) [results addObject:r];
                    handled = YES;
                }
            }
            if (handled) result = results.count == 1 ? results[0] : results.count ? results : nil;
            else result = [self performDefaultImplementation];
        }
    }
    currentCommand = saved;
    if (_suspended) return _result;
    return result;
}
+ (NSScriptCommand *)currentCommand { return currentCommand; }
- (void)suspendExecution { _suspended = YES; }
- (void)resumeExecutionWithResult:(id)result {
    _suspended = NO;
    _result = result;
}
@end

/* ---- the standard commands ---- */

/* count: the elements of the class asked for ("ObjectClass", a class
 * code) in the receivers, or the receivers themselves. */
@implementation NSCountCommand
- (id)performDefaultImplementation {
    id r = self.evaluatedReceivers;
    if (!r && [self.directParameter isKindOfClass:[NSArray class]]) r = self.directParameter;
    if ([r isKindOfClass:[NSArray class]]) return @([r count]);
    NSNumber *want = self.arguments[@"ObjectClass"];
    if (r && want) {
        NSScriptClassDescription *d = [NSScriptClassDescription classDescriptionForClass:[r class]];
        NSString *key = [d keyWithAppleEventCode:want.unsignedIntValue];
        if (key && BNHasKey(r, key)) {
            id v = [r valueForKey:key];
            return @([v isKindOfClass:[NSArray class]] ? [v count] : v != nil);
        }
    }
    return @(r ? 1 : 0);
}
@end

@implementation NSExistsCommand
- (id)performDefaultImplementation {
    id r = self.evaluatedReceivers;
    if ([r isKindOfClass:[NSArray class]]) return @([r count] > 0);
    return @(r != nil);
}
@end

@implementation NSGetCommand
- (id)performDefaultImplementation {
    id r = self.evaluatedReceivers;
    if (self.receiversSpecifier && !r) self.scriptErrorNumber = errAENoSuchObject;
    return r;
}
@end

/* set: the value ("Value") on the receivers' key, in their container. */
@implementation NSSetCommand
- (NSScriptObjectSpecifier *)keySpecifier { return self.receiversSpecifier; }
- (id)performDefaultImplementation {
    NSScriptObjectSpecifier *spec = self.receiversSpecifier;
    id value = self.evaluatedArguments[@"Value"];
    id container = spec.containerSpecifier ? spec.containerSpecifier.objectsByEvaluatingSpecifier : BNTopContainer();
    if (!spec || !container) {
        self.scriptErrorNumber = NSReceiverEvaluationScriptError;
        return nil;
    }
    NSScriptClassDescription *d = spec.containerClassDescription ?: [NSScriptClassDescription classDescriptionForClass:[container class]];
    if (d && ![d hasWritablePropertyForKey:spec.key]) {
        self.scriptErrorNumber = NSOperationNotSupportedForKeyScriptError;
        return nil;
    }
    [container setValue:value forKey:spec.key];
    return nil;
}
@end

@implementation NSQuitCommand
- (id)performDefaultImplementation {
    id app = BNTopContainer();
    if ([app respondsToSelector:@selector(terminate:)]) [app performSelector:@selector(terminate:) withObject:nil];
    return nil;
}
@end

/* close, delete, make, move and duplicate need the receivers to handle
 * them (their class description names the method); by default they
 * report that the operation is not supported. */
@implementation NSCloseCommand
- (id)performDefaultImplementation {
    id r = self.evaluatedReceivers;
    for (id o in [r isKindOfClass:[NSArray class]] ? r : r ? @[r] : @[])
        if ([o respondsToSelector:@selector(close)]) [o performSelector:@selector(close)];
    return nil;
}
@end
@implementation NSDeleteCommand
- (id)performDefaultImplementation {
    self.scriptErrorNumber = NSOperationNotSupportedForKeyScriptError;
    return nil;
}
@end
@implementation NSCreateCommand
- (NSScriptClassDescription *)createClassDescription {
    NSNumber *c = self.arguments[@"ObjectClass"];
    return c ? BNClassesByCode[c] : nil;
}
- (NSDictionary *)resolvedKeyDictionary { return self.evaluatedArguments[@"KeyDictionary"] ?: @{}; }
- (id)performDefaultImplementation {
    self.scriptErrorNumber = NSOperationNotSupportedForKeyScriptError;
    return nil;
}
@end
@implementation NSMoveCommand
- (id)performDefaultImplementation {
    self.scriptErrorNumber = NSOperationNotSupportedForKeyScriptError;
    return nil;
}
@end
@implementation NSCloneCommand
- (id)performDefaultImplementation {
    self.scriptErrorNumber = NSOperationNotSupportedForKeyScriptError;
    return nil;
}
@end
