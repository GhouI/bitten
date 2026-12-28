/* What a key press means: the key bindings, NSResponder's interpretKeyEvents:,
 * and NSTextInputContext for NSTextInputClient views. */
#import <AppKit/AppKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#include <stdio.h>
#include <stdlib.h>

/* ---- key bindings: what a key press means to the text system ---- */

enum {
    K_UP = 0xF700, K_DOWN = 0xF701, K_LEFT = 0xF702, K_RIGHT = 0xF703, K_DELETE_FWD = 0xF728, K_HOME = 0xF729,
    K_END = 0xF72B, K_PGUP = 0xF72C, K_PGDN = 0xF72D,
};
/* The command a key means, or NULL for text to insert. */
static SEL command_for(NSEvent *e) {
    NSString *chars = e.charactersIgnoringModifiers;
    if (!chars.length) return NULL;
    unichar c = [chars characterAtIndex:0];
    NSEventModifierFlags m = e.modifierFlags;
    BOOL shift = (m & NSEventModifierFlagShift) != 0, cmd = (m & NSEventModifierFlagCommand) != 0,
         opt = (m & NSEventModifierFlagOption) != 0, ctl = (m & NSEventModifierFlagControl) != 0;
#define S(plain, shifted) (shift ? @selector(shifted) : @selector(plain))
    switch (c) {
    case '\r': case 3: return opt ? @selector(insertNewlineIgnoringFieldEditor:) : @selector(insertNewline:);
    case '\n': return @selector(insertLineBreak:);
    case '\t': return shift ? @selector(insertBacktab:) : @selector(insertTab:);
    case 25: return @selector(insertBacktab:);
    case 27: return @selector(cancelOperation:);
    case 127: case 8:
        return opt ? @selector(deleteWordBackward:) : cmd ? @selector(deleteToBeginningOfLine:) : @selector(deleteBackward:);
    case K_DELETE_FWD: return opt ? @selector(deleteWordForward:) : @selector(deleteForward:);
    case K_LEFT:
        if (cmd) return S(moveToBeginningOfLine:, moveToBeginningOfLineAndModifySelection:);
        if (opt) return S(moveWordLeft:, moveWordLeftAndModifySelection:);
        return S(moveLeft:, moveLeftAndModifySelection:);
    case K_RIGHT:
        if (cmd) return S(moveToEndOfLine:, moveToEndOfLineAndModifySelection:);
        if (opt) return S(moveWordRight:, moveWordRightAndModifySelection:);
        return S(moveRight:, moveRightAndModifySelection:);
    case K_UP:
        if (cmd) return S(moveToBeginningOfDocument:, moveToBeginningOfDocumentAndModifySelection:);
        return S(moveUp:, moveUpAndModifySelection:);
    case K_DOWN:
        if (cmd) return S(moveToEndOfDocument:, moveToEndOfDocumentAndModifySelection:);
        return S(moveDown:, moveDownAndModifySelection:);
    case K_HOME: return @selector(scrollToBeginningOfDocument:);
    case K_END: return @selector(scrollToEndOfDocument:);
    case K_PGUP: return @selector(scrollPageUp:);
    case K_PGDN: return @selector(scrollPageDown:);
    default: break;
    }
#undef S
    if (ctl) {
        switch (c) {
        case 'a': return @selector(moveToBeginningOfParagraph:);
        case 'e': return @selector(moveToEndOfParagraph:);
        case 'b': return @selector(moveBackward:);
        case 'f': return @selector(moveForward:);
        case 'p': return @selector(moveUp:);
        case 'n': return @selector(moveDown:);
        case 'd': return @selector(deleteForward:);
        case 'h': return @selector(deleteBackward:);
        case 'k': return @selector(deleteToEndOfParagraph:);
        case 'o': return @selector(insertNewlineIgnoringFieldEditor:);
        case 't': return @selector(transpose:);
        case 'l': return @selector(centerSelectionInVisibleArea:);
        default: return @selector(noop:);
        }
    }
    if (cmd) return @selector(noop:);
    if (c >= 0xF700 && c <= 0xF8FF) return @selector(noop:);
    return NULL;
}

/* The bindings above, or a dictionary a program put in their place. Its
 * keys are a character after any of ^ (control), ~ (option), $ (shift),
 * @ (command) and # (numeric keypad); a value is a command, an array of
 * commands, or a dictionary for the key pressed next. */
@implementation NSKeyBindingManager {
    NSDictionary *_dictionary, *_parsed, *_next; /* _next: after the first key of a sequence */
}
+ (NSKeyBindingManager *)sharedKeyBindingManager {
    static NSKeyBindingManager *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [self new]; });
    return shared;
}
enum { M_CTRL = 1, M_OPT = 2, M_SHIFT = 4, M_CMD = 8, M_PAD = 16 };
static NSString *key_name(unichar c, unsigned mods) { return [NSString stringWithFormat:@"%u %u", mods, c]; }
static NSDictionary *parse_bindings(NSDictionary *d) {
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    for (NSString *key in d) {
        if (![key isKindOfClass:[NSString class]] || !key.length) continue;
        unsigned mods = 0;
        for (NSUInteger i = 0; i + 1 < key.length; i++) {
            unichar m = [key characterAtIndex:i];
            mods |= m == '^' ? M_CTRL : m == '~' ? M_OPT : m == '$' ? M_SHIFT : m == '@' ? M_CMD : m == '#' ? M_PAD : 0;
        }
        unichar c = [key characterAtIndex:key.length - 1];
        if (c >= 'A' && c <= 'Z') {
            c += 'a' - 'A';
            mods |= M_SHIFT;
        }
        id v = d[key];
        out[key_name(c, mods)] = [v isKindOfClass:[NSDictionary class]] ? parse_bindings(v) : v;
    }
    return out;
}
- (NSDictionary *)dictionary { return _dictionary; }
- (void)setDictionary:(NSDictionary *)d {
    _dictionary = [d copy];
    _parsed = d ? parse_bindings(d) : nil;
    _next = nil;
}
/* Whether the key means commands (then performed), and not text. */
- (BOOL)_bn_performCommandsFor:(NSEvent *)e with:(void (NS_NOESCAPE ^)(SEL))perform {
    if (!_parsed) {
        SEL cmd = command_for(e);
        if (cmd) perform(cmd);
        return cmd != NULL;
    }
    NSString *chars = e.charactersIgnoringModifiers;
    if (!chars.length) return NO;
    unichar c = [chars characterAtIndex:0];
    NSEventModifierFlags m = e.modifierFlags;
    unsigned mods = (m & NSEventModifierFlagControl ? M_CTRL : 0) | (m & NSEventModifierFlagOption ? M_OPT : 0) |
                    (m & NSEventModifierFlagShift ? M_SHIFT : 0) | (m & NSEventModifierFlagCommand ? M_CMD : 0);
    if (c >= 'A' && c <= 'Z') c += 'a' - 'A';
    NSDictionary *from = _next ?: _parsed;
    _next = nil;
    id v = nil;
    if (m & NSEventModifierFlagNumericPad) v = from[key_name(c, mods | M_PAD)];
    if (!v) v = from[key_name(c, mods)];
    /* "?" already says shift */
    if (!v && !(c >= 'a' && c <= 'z')) v = from[key_name(c, mods & ~(unsigned)M_SHIFT)];
    if ([v isKindOfClass:[NSDictionary class]]) {
        _next = v;
        return YES;
    }
    if (v) {
        for (NSString *name in [v isKindOfClass:[NSArray class]] ? v : @[ v ]) perform(NSSelectorFromString(name));
        return YES;
    }
    if (from != _parsed) return YES; /* no such sequence */
    if ((mods & (M_CTRL | M_CMD)) || (c >= 0xF700 && c <= 0xF8FF)) {
        perform(@selector(noop:));
        return YES;
    }
    return NO;
}
@end

@implementation NSResponder (BittenTextInput)
- (void)interpretKeyEvents:(NSArray<NSEvent *> *)events {
    for (NSEvent *e in events) {
        if (e.type != NSEventTypeKeyDown) continue;
        if ([[NSKeyBindingManager sharedKeyBindingManager] _bn_performCommandsFor:e
                                                                             with:^(SEL cmd) { [self doCommandBySelector:cmd]; }])
            continue;
        if (!e.characters.length) continue;
        if ([self conformsToProtocol:@protocol(NSTextInputClient)])
            [(id<NSTextInputClient>)self insertText:e.characters replacementRange:NSMakeRange(NSNotFound, 0)];
        else [self insertText:e.characters];
    }
}
- (void)doCommandBySelector:(SEL)sel {
    if (sel == @selector(noop:)) return;
    if (getenv("BITTEN_EVENT_DEBUG"))
        fprintf(stderr, "bitten: command %s at %s%s\n", sel_getName(sel), object_getClassName(self),
                [self respondsToSelector:sel] ? " (handled)" : "");
    if ([self respondsToSelector:sel]) ((void (*)(id, SEL, id))objc_msgSend)(self, sel, nil);
    else [self.nextResponder doCommandBySelector:sel];
}
- (void)insertText:(id)text { [self.nextResponder insertText:text]; }
- (void)flushBufferedKeyEvents {}
@end

/* ---- NSTextInputContext ---- */

static NSTextInputContext *current_context;

@implementation NSTextInputContext {
    __weak id<NSTextInputClient> _client;
    BOOL _acceptsGlyphInfo;
    NSArray<NSString *> *_allowedLocales;
    NSString *_selectedSource;
}
+ (NSTextInputContext *)currentInputContext { return current_context; }
- (instancetype)initWithClient:(id<NSTextInputClient>)client {
    self = [super init];
    _client = client;
    _selectedSource = @"com.apple.keylayout.US";
    return self;
}
- (id<NSTextInputClient>)client { return _client; }
- (BOOL)acceptsGlyphInfo { return _acceptsGlyphInfo; }
- (void)setAcceptsGlyphInfo:(BOOL)b { _acceptsGlyphInfo = b; }
- (NSArray<NSString *> *)allowedInputSourceLocales { return _allowedLocales; }
- (void)setAllowedInputSourceLocales:(NSArray<NSString *> *)a { _allowedLocales = [a copy]; }
- (NSArray<NSTextInputSourceIdentifier> *)keyboardInputSources { return @[ _selectedSource ]; }
- (NSTextInputSourceIdentifier)selectedKeyboardInputSource { return _selectedSource; }
- (void)setSelectedKeyboardInputSource:(NSTextInputSourceIdentifier)s { _selectedSource = [s copy]; }
+ (NSString *)localizedNameForInputSource:(NSTextInputSourceIdentifier)s { return @"U.S."; }
- (void)activate { current_context = self; }
- (void)deactivate {
    if (current_context == self) current_context = nil;
}
/* Key presses become insertText:replacementRange: or doCommandBySelector:
 * on the client. There is no input method, so no marked text. */
- (BOOL)handleEvent:(NSEvent *)event {
    id<NSTextInputClient> c = _client;
    if (!c || event.type != NSEventTypeKeyDown) return NO;
    __block BOOL handled = YES;
    if ([[NSKeyBindingManager sharedKeyBindingManager] _bn_performCommandsFor:event with:^(SEL cmd) {
            if (cmd != @selector(noop:)) [c doCommandBySelector:cmd];
            else handled = NO;
        }]) {
        return handled;
    } else if (event.characters.length) {
        [c insertText:event.characters replacementRange:NSMakeRange(NSNotFound, 0)];
    } else {
        return NO;
    }
    return YES;
}
- (void)discardMarkedText {
    id<NSTextInputClient> c = _client;
    if ([c hasMarkedText]) [c unmarkText];
}
- (void)invalidateCharacterCoordinates {}
@end

@implementation NSView (BittenInputContext)
- (NSTextInputContext *)inputContext {
    if (![self conformsToProtocol:@protocol(NSTextInputClient)]) return nil;
    NSTextInputContext *c = objc_getAssociatedObject(self, @selector(inputContext));
    if (!c) {
        c = [[NSTextInputContext alloc] initWithClient:(id<NSTextInputClient>)self];
        objc_setAssociatedObject(self, @selector(inputContext), c, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return c;
}
@end

/* The input manager of before NSTextInputContext takes no events. */
@interface NSInputManager : NSObject
@end

@implementation NSInputManager
+ (NSInputManager *)currentInputManager {
    static NSInputManager *shared;
    return shared ?: (shared = [self new]);
}
- (BOOL)wantsToHandleMouseEvents { return NO; }
- (BOOL)handleMouseEvent:(NSEvent *)event { return NO; }
- (BOOL)wantsToInterpretAllKeystrokes { return NO; }
- (BOOL)wantsToDelayTextChangeNotifications { return NO; }
- (void)markedTextAbandoned:(id)client {}
- (void)markedTextSelectionChanged:(NSRange)selection client:(id)client {}
- (NSString *)localizedInputManagerName { return nil; }
- (NSString *)language { return nil; }
@end
