/* The classes and commands of the application's scripting definition (its
 * sdef), and NSClassDescription. */
#import "NSScriptingInternal.h"

/* ---- the scripting definition ---- */

/* A small reader for the sdef: tags with attributes, in order. */
@interface BNSdefTag : NSObject
@property NSString *name;
@property NSDictionary<NSString *, NSString *> *attrs;
@property NSMutableArray<BNSdefTag *> *children;
@property (weak) BNSdefTag *parent;
@end
@implementation BNSdefTag
@end

static NSString *xml_unescape(NSString *s) {
    if ([s rangeOfString:@"&"].location == NSNotFound) return s;
    s = [s stringByReplacingOccurrencesOfString:@"&lt;" withString:@"<"];
    s = [s stringByReplacingOccurrencesOfString:@"&gt;" withString:@">"];
    s = [s stringByReplacingOccurrencesOfString:@"&quot;" withString:@"\""];
    s = [s stringByReplacingOccurrencesOfString:@"&apos;" withString:@"'"];
    return [s stringByReplacingOccurrencesOfString:@"&amp;" withString:@"&"];
}

static BNSdefTag *sdef_parse(NSData *data) {
    const char *p = data.bytes, *end = p + data.length;
    BNSdefTag *root = [BNSdefTag new];
    root.children = [NSMutableArray array];
    BNSdefTag *cur = root;
    while (p < end) {
        const char *lt = memchr(p, '<', (size_t)(end - p));
        if (!lt) break;
        p = lt + 1;
        if (p < end && (*p == '?' || *p == '!')) {
            const char *close = (p + 2 < end && !strncmp(p, "!--", 3)) ? strstr(p, "-->") : memchr(p, '>', (size_t)(end - p));
            if (!close) break;
            p = close + 1;
            continue;
        }
        if (p < end && *p == '/') {
            const char *gt = memchr(p, '>', (size_t)(end - p));
            if (!gt) break;
            if (cur.parent) cur = cur.parent;
            p = gt + 1;
            continue;
        }
        const char *n = p;
        while (p < end && *p != ' ' && *p != '\t' && *p != '\n' && *p != '\r' && *p != '>' && *p != '/') p++;
        BNSdefTag *t = [BNSdefTag new];
        t.name = [[NSString alloc] initWithBytes:n length:(NSUInteger)(p - n) encoding:NSUTF8StringEncoding];
        t.children = [NSMutableArray array];
        NSMutableDictionary *attrs = [NSMutableDictionary dictionary];
        BOOL selfClosing = NO;
        while (p < end && *p != '>') {
            if (*p == '/') { selfClosing = YES; p++; continue; }
            if (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\r') { p++; continue; }
            const char *k = p;
            while (p < end && *p != '=' && *p != ' ' && *p != '>' && *p != '/') p++;
            NSString *key = [[NSString alloc] initWithBytes:k length:(NSUInteger)(p - k) encoding:NSUTF8StringEncoding];
            if (p < end && *p == '=') {
                p++;
                char q = *p;
                if (q != '"' && q != '\'') continue;
                const char *v = ++p;
                while (p < end && *p != q) p++;
                attrs[key] = xml_unescape([[NSString alloc] initWithBytes:v length:(NSUInteger)(p - v)
                                                                 encoding:NSUTF8StringEncoding]);
                p++;
            }
        }
        p++;
        t.attrs = attrs;
        t.parent = cur;
        [cur.children addObject:t];
        if (!selfClosing) cur = t;
    }
    return root;
}

static void sdef_walk(BNSdefTag *t, void (^f)(BNSdefTag *)) {
    f(t);
    for (BNSdefTag *c in t.children) sdef_walk(c, f);
}
static BNSdefTag *child(BNSdefTag *t, NSString *name) {
    for (BNSdefTag *c in t.children) if ([c.name isEqual:name]) return c;
    return nil;
}

NSMutableDictionary<NSString *, NSScriptCommandDescription *> *BNCommandsByCode;   /* "classid" */
static NSMutableDictionary<NSString *, NSScriptClassDescription *> *classesByName;       /* by Cocoa class name */
NSMutableDictionary<NSNumber *, NSScriptClassDescription *> *BNClassesByCode;

@interface NSScriptCommandDescription ()
- (instancetype)initWithBNTag:(BNSdefTag *)t suite:(NSString *)suite;
@end
@interface NSScriptClassDescription ()
- (instancetype)initWithBNTag:(BNSdefTag *)t suite:(NSString *)suite;
- (void)_bn_mergeFrom:(NSScriptClassDescription *)o;
@end

void BNLoadScriptingDefinition(void) {
    static BOOL loaded;
    if (loaded) return;
    loaded = YES;
    BNCommandsByCode = [NSMutableDictionary dictionary];
    classesByName = [NSMutableDictionary dictionary];
    BNClassesByCode = [NSMutableDictionary dictionary];
    NSBundle *b = [NSBundle mainBundle];
    NSString *name = [b objectForInfoDictionaryKey:@"OSAScriptingDefinition"];
    if (!name.length) return;
    NSString *path = [b.resourcePath stringByAppendingPathComponent:name];
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (!data) return;
    BNSdefTag *root = sdef_parse(data);
    sdef_walk(root, ^(BNSdefTag *t) {
        if (![t.name isEqual:@"command"] && ![t.name isEqual:@"class"] && ![t.name isEqual:@"class-extension"]) return;
        NSString *suite = t.parent.attrs[@"name"] ?: @"";
        if ([t.name isEqual:@"command"]) {
            NSScriptCommandDescription *c = [[NSScriptCommandDescription alloc] initWithBNTag:t suite:suite];
            NSString *code = t.attrs[@"code"];
            if (c && code.length == 8) BNCommandsByCode[code] = c;
        } else {
            NSScriptClassDescription *c = [[NSScriptClassDescription alloc] initWithBNTag:t suite:suite];
            if (c.implementationClassName) {
                NSScriptClassDescription *old = classesByName[c.implementationClassName];
                if (old && [t.name isEqual:@"class-extension"]) [old _bn_mergeFrom:c];
                else classesByName[c.implementationClassName] = c;
            }
            if (c.appleEventCode && !BNClassesByCode[@(c.appleEventCode)]) BNClassesByCode[@(c.appleEventCode)] = c;
        }
    });
}

/* ---- class descriptions ---- */

static NSMutableDictionary<NSString *, NSClassDescription *> *registered;

@implementation NSClassDescription
+ (void)registerClassDescription:(NSClassDescription *)d forClass:(Class)c {
    @synchronized(self) {
        if (!registered) registered = [NSMutableDictionary dictionary];
        if (d && c) registered[NSStringFromClass(c)] = d;
    }
}
+ (void)invalidateClassDescriptionCache {
    @synchronized(self) { [registered removeAllObjects]; }
}
+ (NSClassDescription *)classDescriptionForClass:(Class)c {
    @synchronized(self) {
        for (Class k = c; k; k = class_getSuperclass(k)) {
            NSClassDescription *d = registered[NSStringFromClass(k)];
            if (d) return d;
        }
    }
    return nil;
}
- (NSArray<NSString *> *)attributeKeys { return @[]; }
- (NSArray<NSString *> *)toOneRelationshipKeys { return @[]; }
- (NSArray<NSString *> *)toManyRelationshipKeys { return @[]; }
- (NSString *)inverseForRelationshipKey:(NSString *)k { return nil; }
@end

@implementation NSScriptClassDescription {
    NSString *_suiteName, *_className, *_implementationClassName, *_superName;
    FourCharCode _code;
    NSMutableDictionary<NSString *, NSDictionary *> *_keys;          /* cocoa key -> {code, type, access, element} */
    NSMutableDictionary<NSString *, NSString *> *_commands;         /* command name -> method */
}
+ (NSScriptClassDescription *)classDescriptionForClass:(Class)c {
    BNLoadScriptingDefinition();
    for (Class k = c; k; k = class_getSuperclass(k)) {
        NSScriptClassDescription *d = classesByName[NSStringFromClass(k)];
        if (d) return d;
    }
    id r = [NSClassDescription classDescriptionForClass:c];
    return [r isKindOfClass:self] ? r : nil;
}
- (instancetype)initWithSuiteName:(NSString *)suite className:(NSString *)name dictionary:(NSDictionary *)decl {
    if ((self = [super init])) {
        _suiteName = [suite copy];
        _className = [name copy];
        _implementationClassName = decl[@"Name"] ?: name;
        _superName = decl[@"Superclass"];
        _code = BNFourCharCode(decl[@"AppleEventCode"] ?: @"");
        _keys = [NSMutableDictionary dictionary];
        _commands = [NSMutableDictionary dictionary];
        NSDictionary *attrs = decl[@"Attributes"];
        for (NSString *k in attrs) {
            NSDictionary *a = attrs[k];
            _keys[k] = @{@"code" : @(BNFourCharCode(a[@"AppleEventCode"] ?: @"")), @"type" : a[@"Type"] ?: @""};
        }
        NSDictionary *many = decl[@"ToManyRelationships"];
        for (NSString *k in many) {
            NSDictionary *a = many[k];
            _keys[k] = @{@"code" : @(BNFourCharCode(a[@"AppleEventCode"] ?: @"")), @"type" : a[@"Type"] ?: @"", @"element" : @YES};
        }
        NSDictionary *cmds = decl[@"SupportedCommands"];
        for (NSString *k in cmds) _commands[k] = cmds[k];
    }
    return self;
}
- (instancetype)initWithBNTag:(BNSdefTag *)t suite:(NSString *)suite {
    if ((self = [super init])) {
        _suiteName = [suite copy];
        _className = t.attrs[@"name"] ?: t.attrs[@"extends"];
        _implementationClassName = child(t, @"cocoa").attrs[@"class"];
        if (!_implementationClassName && [_className isEqual:@"application"]) _implementationClassName = @"NSApplication";
        _superName = t.attrs[@"inherits"];
        _code = BNFourCharCode(t.attrs[@"code"] ?: @"");
        _keys = [NSMutableDictionary dictionary];
        _commands = [NSMutableDictionary dictionary];
        for (BNSdefTag *c in t.children) {
            NSString *key = child(c, @"cocoa").attrs[@"key"];
            if ([c.name isEqual:@"property"]) {
                if (!key) key = c.attrs[@"name"];
                if (key) _keys[key] = @{@"code" : @(BNFourCharCode(c.attrs[@"code"] ?: @"")), @"type" : c.attrs[@"type"] ?: @"",
                                        @"access" : c.attrs[@"access"] ?: @"rw"};
            } else if ([c.name isEqual:@"element"]) {
                NSString *type = c.attrs[@"type"] ?: @"";
                if (!key) key = [type stringByAppendingString:@"s"];
                _keys[key] = @{@"code" : @0, @"type" : type, @"element" : @YES};
            } else if ([c.name isEqual:@"responds-to"]) {
                NSString *cmd = c.attrs[@"command"] ?: c.attrs[@"name"];
                NSString *method = child(c, @"cocoa").attrs[@"method"];
                if (cmd) _commands[cmd] = method ?: @"";
            }
        }
    }
    return self;
}
- (void)_bn_mergeFrom:(NSScriptClassDescription *)o {
    [_keys addEntriesFromDictionary:o->_keys];
    [_commands addEntriesFromDictionary:o->_commands];
}
- (NSString *)suiteName { return _suiteName; }
- (NSString *)className { return _className; }
- (NSString *)implementationClassName { return _implementationClassName; }
- (NSScriptClassDescription *)superclassDescription {
    if (!_superName) return nil;
    BNLoadScriptingDefinition();
    for (NSScriptClassDescription *d in classesByName.allValues)
        if ([d.className isEqual:_superName]) return d;
    return nil;
}
- (FourCharCode)appleEventCode { return _code; }
- (BOOL)matchesAppleEventCode:(FourCharCode)c {
    for (NSScriptClassDescription *d = self; d; d = d.superclassDescription)
        if (d.appleEventCode == c) return YES;
    return NO;
}
- (BOOL)supportsCommand:(NSScriptCommandDescription *)c {
    for (NSScriptClassDescription *d = self; d; d = d.superclassDescription)
        if (d->_commands[c.commandName]) return YES;
    return NO;
}
- (SEL)selectorForCommand:(NSScriptCommandDescription *)c {
    for (NSScriptClassDescription *d = self; d; d = d.superclassDescription) {
        NSString *m = d->_commands[c.commandName];
        if (m.length) return NSSelectorFromString([m hasSuffix:@":"] ? m : [m stringByAppendingString:@":"]);
    }
    return NULL;
}
- (NSDictionary *)_bn_keyInfo:(NSString *)k {
    for (NSScriptClassDescription *d = self; d; d = d.superclassDescription)
        if (d->_keys[k]) return d->_keys[k];
    return nil;
}
- (NSString *)typeForKey:(NSString *)k { return [self _bn_keyInfo:k][@"type"]; }
- (NSScriptClassDescription *)classDescriptionForKey:(NSString *)k {
    NSString *type = [self typeForKey:k];
    if (!type) return nil;
    BNLoadScriptingDefinition();
    for (NSScriptClassDescription *d in classesByName.allValues)
        if ([d.className isEqual:type]) return d;
    return nil;
}
- (FourCharCode)appleEventCodeForKey:(NSString *)k {
    NSDictionary *i = [self _bn_keyInfo:k];
    if ([i[@"element"] boolValue]) return [self classDescriptionForKey:k].appleEventCode;
    return [i[@"code"] unsignedIntValue];
}
- (NSString *)keyWithAppleEventCode:(FourCharCode)c {
    for (NSScriptClassDescription *d = self; d; d = d.superclassDescription)
        for (NSString *k in d->_keys)
            if ([d appleEventCodeForKey:k] == c) return k;
    return nil;
}
- (NSString *)defaultSubcontainerAttributeKey { return nil; }
- (BOOL)isLocationRequiredToCreateForKey:(NSString *)k { return NO; }
- (BOOL)hasPropertyForKey:(NSString *)k { return [self _bn_keyInfo:k] != nil; }
- (BOOL)hasOrderedToManyRelationshipForKey:(NSString *)k { return [[self _bn_keyInfo:k][@"element"] boolValue]; }
- (BOOL)hasReadablePropertyForKey:(NSString *)k {
    NSString *a = [self _bn_keyInfo:k][@"access"];
    return [self _bn_keyInfo:k] && ![a isEqual:@"w"];
}
- (BOOL)hasWritablePropertyForKey:(NSString *)k {
    NSString *a = [self _bn_keyInfo:k][@"access"];
    return [self _bn_keyInfo:k] && ![a isEqual:@"r"];
}
- (NSArray<NSString *> *)attributeKeys {
    NSMutableArray *a = [NSMutableArray array];
    for (NSString *k in _keys) if (![_keys[k][@"element"] boolValue]) [a addObject:k];
    return a;
}
- (NSArray<NSString *> *)toManyRelationshipKeys {
    NSMutableArray *a = [NSMutableArray array];
    for (NSString *k in _keys) if ([_keys[k][@"element"] boolValue]) [a addObject:k];
    return a;
}
@end

/* ---- command descriptions ---- */

@implementation NSScriptCommandDescription {
    NSString *_suiteName, *_commandName, *_className, *_returnType;
    FourCharCode _classCode, _code, _returnCode;
    NSMutableArray<NSString *> *_argNames;
    NSMutableDictionary<NSString *, NSDictionary *> *_args;   /* name -> {code, type, optional} */
}
- (instancetype)initWithSuiteName:(NSString *)suite commandName:(NSString *)name dictionary:(NSDictionary *)decl {
    if ((self = [super init])) {
        _suiteName = [suite copy];
        _commandName = [name copy];
        _className = decl[@"CommandClass"] ?: @"NSScriptCommand";
        _classCode = BNFourCharCode(decl[@"AppleEventClassCode"] ?: @"");
        _code = BNFourCharCode(decl[@"AppleEventCode"] ?: @"");
        _returnType = decl[@"ResultAppleEventCode"] ? decl[@"Type"] : nil;
        _argNames = [NSMutableArray array];
        _args = [NSMutableDictionary dictionary];
        NSDictionary *args = decl[@"Arguments"];
        for (NSString *k in args) {
            [_argNames addObject:k];
            NSDictionary *a = args[k];
            _args[k] = @{@"code" : @(BNFourCharCode(a[@"AppleEventCode"] ?: @"")), @"type" : a[@"Type"] ?: @"",
                         @"optional" : @([a[@"Optional"] boolValue])};
        }
    }
    return self;
}
- (instancetype)initWithBNTag:(BNSdefTag *)t suite:(NSString *)suite {
    if ((self = [super init])) {
        NSString *code = t.attrs[@"code"] ?: @"";
        if (code.length != 8) return nil;
        _suiteName = [suite copy];
        _commandName = t.attrs[@"name"];
        _className = child(t, @"cocoa").attrs[@"class"] ?: @"NSScriptCommand";
        _classCode = BNFourCharCode([code substringToIndex:4]);
        _code = BNFourCharCode([code substringFromIndex:4]);
        BNSdefTag *result = child(t, @"result");
        _returnType = result.attrs[@"type"];
        _argNames = [NSMutableArray array];
        _args = [NSMutableDictionary dictionary];
        for (BNSdefTag *c in t.children) {
            if (![c.name isEqual:@"parameter"]) continue;
            NSString *key = child(c, @"cocoa").attrs[@"key"] ?: c.attrs[@"name"];
            if (!key) continue;
            [_argNames addObject:key];
            _args[key] = @{@"code" : @(BNFourCharCode(c.attrs[@"code"] ?: @"")), @"type" : c.attrs[@"type"] ?: @"",
                           @"optional" : @([c.attrs[@"optional"] isEqual:@"yes"])};
        }
    }
    return self;
}
- (NSString *)suiteName { return _suiteName; }
- (NSString *)commandName { return _commandName; }
- (FourCharCode)appleEventClassCode { return _classCode; }
- (FourCharCode)appleEventCode { return _code; }
- (NSString *)commandClassName { return _className; }
- (NSString *)returnType { return _returnType; }
- (FourCharCode)appleEventCodeForReturnType { return _returnCode; }
- (NSArray<NSString *> *)argumentNames { return [_argNames copy]; }
- (NSString *)typeForArgumentWithName:(NSString *)n { return _args[n][@"type"]; }
- (FourCharCode)appleEventCodeForArgumentWithName:(NSString *)n { return [_args[n][@"code"] unsignedIntValue]; }
- (BOOL)isOptionalArgumentWithName:(NSString *)n { return [_args[n][@"optional"] boolValue]; }
- (NSScriptCommand *)createCommandInstance {
    Class c = NSClassFromString(_className);
    if (![c isSubclassOfClass:[NSScriptCommand class]]) c = [NSScriptCommand class];
    return [[c alloc] initWithCommandDescription:self];
}
@end
