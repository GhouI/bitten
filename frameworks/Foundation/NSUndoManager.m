/* NSUndoManager: groups of recorded actions on an undo and a redo stack.
 * Actions registered while undoing land on the redo stack and vice versa.
 * Groups made by event close at the end of each run loop turn. */
#import "FoundationInternal.h"
#import <objc/message.h>

NSNotificationName const NSUndoManagerCheckpointNotification = @"NSUndoManagerCheckpointNotification";
NSNotificationName const NSUndoManagerWillUndoChangeNotification = @"NSUndoManagerWillUndoChangeNotification";
NSNotificationName const NSUndoManagerWillRedoChangeNotification = @"NSUndoManagerWillRedoChangeNotification";
NSNotificationName const NSUndoManagerDidUndoChangeNotification = @"NSUndoManagerDidUndoChangeNotification";
NSNotificationName const NSUndoManagerDidRedoChangeNotification = @"NSUndoManagerDidRedoChangeNotification";
NSNotificationName const NSUndoManagerDidOpenUndoGroupNotification = @"NSUndoManagerDidOpenUndoGroupNotification";
NSNotificationName const NSUndoManagerWillCloseUndoGroupNotification = @"NSUndoManagerWillCloseUndoGroupNotification";
NSNotificationName const NSUndoManagerDidCloseUndoGroupNotification = @"NSUndoManagerDidCloseUndoGroupNotification";

@interface NSInvocation (BittenUndoReplay)
- (void)_bn_invokeOnTarget:(id)target;
@end

@interface _BNUndoAction : NSObject {
  @public
    __unsafe_unretained id _target;
    SEL _selector;
    id _object;
    void (^_handler)(id);
    NSInvocation *_invocation;
    __weak id _invocationTarget;
}
@end
@implementation _BNUndoAction
- (BOOL)hasTarget:(id)target {
    return (_invocation ? _invocationTarget : _target) == target;
}
- (void)perform {
    if (_invocation) {
        id target = _invocationTarget;
        if (target) [_invocation _bn_invokeOnTarget:target];
    } else if (_handler) _handler(_target);
    else ((void (*)(id, SEL, id))objc_msgSend)(_target, _selector, _object);
}
@end

@interface _BNUndoGroup : NSObject {
  @public
    NSMutableArray<_BNUndoAction *> *_actions;
    NSString *_name;
    BOOL _discardable;
    NSMutableDictionary<NSUndoManagerUserInfoKey, id> *_info;
}
@end
@implementation _BNUndoGroup
- (instancetype)init {
    if ((self = [super init])) {
        _actions = [NSMutableArray array];
        _name = @"";
    }
    return self;
}
@end

@interface NSUndoManager (BittenInvocationRegistration)
- (void)_bn_recordInvocation:(NSInvocation *)invocation target:(id)target;
@end

/* True NSProxy subclass so NSObject methods (such as -setValue:forKey:)
 * forward into undo recording instead of executing on the proxy itself. */
@interface _BNUndoInvocationProxy : NSProxy {
    __weak NSUndoManager *_bn_manager;
    __weak id _bn_target;
}
- (instancetype)_bn_initWithManager:(NSUndoManager *)manager target:(id)target;
@end

@implementation _BNUndoInvocationProxy
- (instancetype)_bn_initWithManager:(NSUndoManager *)manager target:(id)target {
    _bn_manager = manager;
    _bn_target = target;
    return self;
}
- (NSMethodSignature *)methodSignatureForSelector:(SEL)selector {
    return [_bn_target methodSignatureForSelector:selector];
}
- (void)forwardInvocation:(NSInvocation *)invocation {
    [_bn_manager _bn_recordInvocation:invocation target:_bn_target];
}
@end

@implementation NSUndoManager {
    NSMutableArray<_BNUndoGroup *> *_undo, *_redo;
    _BNUndoGroup *_open;
    NSInteger _level, _disabled;
    BOOL _undoing, _redoing, _groupsByEvent, _autoGroupScheduled;
    NSUInteger _levels;
    NSArray *_modes;
}
- (instancetype)init {
    if ((self = [super init])) {
        _undo = [NSMutableArray array];
        _redo = [NSMutableArray array];
        _groupsByEvent = YES;
        _modes = @[ NSDefaultRunLoopMode ];
    }
    return self;
}
- (void)_post:(NSNotificationName)n { [[NSNotificationCenter defaultCenter] postNotificationName:n object:self]; }

- (void)beginUndoGrouping {
    if (_level == 0) _open = [_BNUndoGroup new];
    _level++;
    [self _post:NSUndoManagerDidOpenUndoGroupNotification];
}
- (void)endUndoGrouping {
    if (_level <= 0) return;
    [self _post:NSUndoManagerWillCloseUndoGroupNotification];
    _level--;
    if (_level == 0 && _open) {
        if (_open->_actions.count) {
            NSMutableArray *stack = _undoing ? _redo : _undo;
            [stack addObject:_open];
            if (!_undoing && !_redoing) [_redo removeAllObjects];
            if (_levels && stack.count > _levels) [stack removeObjectAtIndex:0];
        }
        _open = nil;
    }
    [self _post:NSUndoManagerDidCloseUndoGroupNotification];
}
- (NSInteger)groupingLevel { return _level; }
- (void)disableUndoRegistration { _disabled++; }
- (void)enableUndoRegistration {
    if (_disabled > 0) _disabled--;
}
- (BOOL)isUndoRegistrationEnabled { return _disabled == 0; }
- (BOOL)groupsByEvent { return _groupsByEvent; }
- (void)setGroupsByEvent:(BOOL)g { _groupsByEvent = g; }
- (NSUInteger)levelsOfUndo { return _levels; }
- (void)setLevelsOfUndo:(NSUInteger)l { _levels = l; }
- (NSArray *)runLoopModes { return _modes; }
- (void)setRunLoopModes:(NSArray *)m { _modes = [m copy]; }

/* Registration outside a group opens one that closes after this turn. */
- (void)_autoGroup {
    if (_level > 0 || !_groupsByEvent || _undoing || _redoing) return;
    [self beginUndoGrouping];
    if (_autoGroupScheduled) return;
    _autoGroupScheduled = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        self->_autoGroupScheduled = NO;
        while (self->_level > 0) [self endUndoGrouping];
    });
}
- (void)_add:(_BNUndoAction *)a {
    if (_disabled) return;
    if (_undoing || _redoing) {
        if (!_open) {
            _open = [_BNUndoGroup new];
            _level = 1;
        }
    } else {
        [self _autoGroup];
    }
    if (!_open) return;
    [_open->_actions addObject:a];
}
- (id)prepareWithInvocationTarget:(id)target {
    if (!target) return nil;
    return [[_BNUndoInvocationProxy alloc] _bn_initWithManager:self target:target];
}
- (void)_bn_recordInvocation:(NSInvocation *)invocation target:(id)target {
    if (!target || _disabled) return;
    /* Retain the invocation's arguments without retaining its target, which
     * commonly owns this undo manager. */
    invocation.target = nil;
    [invocation retainArguments];
    _BNUndoAction *action = [_BNUndoAction new];
    action->_invocationTarget = target;
    action->_invocation = invocation;
    [self _add:action];
}
- (void)registerUndoWithTarget:(id)target selector:(SEL)selector object:(id)object {
    _BNUndoAction *a = [_BNUndoAction new];
    a->_target = target;
    a->_selector = selector;
    a->_object = object;
    [self _add:a];
}
- (void)registerUndoWithTarget:(id)target handler:(void (^)(id))handler {
    _BNUndoAction *a = [_BNUndoAction new];
    a->_target = target;
    a->_handler = [handler copy];
    [self _add:a];
}
- (void)setActionName:(NSString *)name {
    if (_open) _open->_name = [name copy];
    else [_undo lastObject]->_name = [name copy];
}

- (_BNUndoGroup *)_bn_named { return _open ?: _undo.lastObject; }
- (void)setActionIsDiscardable:(BOOL)discardable {
    _BNUndoGroup *g = [self _bn_named];
    if (g) g->_discardable = discardable;
}
- (BOOL)undoActionIsDiscardable { return _undo.lastObject && _undo.lastObject->_discardable; }
- (BOOL)redoActionIsDiscardable { return _redo.lastObject && _redo.lastObject->_discardable; }
- (void)setActionUserInfoValue:(id)value forKey:(NSUndoManagerUserInfoKey)key {
    _BNUndoGroup *g = [self _bn_named];
    if (!g || !key) return;
    if (!g->_info) g->_info = [NSMutableDictionary dictionary];
    g->_info[key] = value;
}
- (id)undoActionUserInfoValueForKey:(NSUndoManagerUserInfoKey)key {
    _BNUndoGroup *g = _open && !_undoing && !_redoing ? _open : _undo.lastObject;
    return g && key ? g->_info[key] : nil;
}
- (id)redoActionUserInfoValueForKey:(NSUndoManagerUserInfoKey)key {
    _BNUndoGroup *g = _redo.lastObject;
    return g && key ? g->_info[key] : nil;
}
- (NSUInteger)undoCount { return _undo.count + (_open && _open->_actions.count && !_undoing && !_redoing); }
- (NSUInteger)redoCount { return _redo.count; }

/* Runs the last group's actions in reverse; what they register while
 * undoing becomes one redo group (and the other way round). */
- (void)_run:(NSMutableArray<_BNUndoGroup *> *)from undoing:(BOOL)undoing {
    while (_level > 0) [self endUndoGrouping];
    _BNUndoGroup *g = from.lastObject;
    if (!g) return;
    [from removeLastObject];
    [self _post:undoing ? NSUndoManagerWillUndoChangeNotification : NSUndoManagerWillRedoChangeNotification];
    if (undoing) _undoing = YES;
    else _redoing = YES;
    _open = [_BNUndoGroup new];
    _open->_name = g->_name;
    _open->_discardable = g->_discardable;
    _open->_info = [g->_info mutableCopy];
    _level = 1;
    for (_BNUndoAction *a in g->_actions.reverseObjectEnumerator) [a perform];
    _BNUndoGroup *made = _open;
    _open = nil;
    _level = 0;
    if (made->_actions.count) [undoing ? _redo : _undo addObject:made];
    _undoing = _redoing = NO;
    [self _post:undoing ? NSUndoManagerDidUndoChangeNotification : NSUndoManagerDidRedoChangeNotification];
}
- (void)undo { [self _run:_undo undoing:YES]; }
- (void)redo { [self _run:_redo undoing:NO]; }
- (void)undoNestedGroup { [self undo]; }
- (BOOL)canUndo { return _undo.count > 0 || (_open && _open->_actions.count && !_undoing); }
- (BOOL)canRedo { return _redo.count > 0; }
- (BOOL)isUndoing { return _undoing; }
- (BOOL)isRedoing { return _redoing; }
- (void)removeAllActions {
    [_undo removeAllObjects];
    [_redo removeAllObjects];
    _open = nil;
    _level = 0;
}
static void remove_actions_for_target(_BNUndoGroup *group, id target) {
    NSMutableArray *keep = [NSMutableArray array];
    for (_BNUndoAction *action in group->_actions)
        if (![action hasTarget:target]) [keep addObject:action];
    group->_actions = keep;
}
- (void)removeAllActionsWithTarget:(id)target {
    if (_open) remove_actions_for_target(_open, target);
    for (NSMutableArray<_BNUndoGroup *> *stack in @[ _undo, _redo ]) {
        for (NSUInteger i = stack.count; i > 0; i--) {
            _BNUndoGroup *group = stack[i - 1];
            remove_actions_for_target(group, target);
            if (!group->_actions.count) [stack removeObjectAtIndex:i - 1];
        }
    }
}
- (NSString *)undoActionName { return _undo.lastObject->_name ?: @""; }
- (NSString *)redoActionName { return _redo.lastObject->_name ?: @""; }
- (NSString *)undoMenuTitleForUndoActionName:(NSString *)name {
    return name.length ? [@"Undo " stringByAppendingString:name] : @"Undo";
}
- (NSString *)redoMenuTitleForUndoActionName:(NSString *)name {
    return name.length ? [@"Redo " stringByAppendingString:name] : @"Redo";
}
- (NSString *)undoMenuItemTitle { return [self undoMenuTitleForUndoActionName:self.undoActionName]; }
- (NSString *)redoMenuItemTitle { return [self redoMenuTitleForUndoActionName:self.redoActionName]; }
@end
