/* NSPasteboard: named pasteboards of items, each item data by type. The
 * general pasteboard is this process's own; when $BITTEN_CLIPBOARD names a
 * file, plain text written to it is also saved there and read back from it,
 * so a host can bridge it to a real clipboard. */
#import <AppKit/AppKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include <stdlib.h>

NSString *const NSDragPboard = @"Apple CFPasteboard drag";
NSString *const NSGeneralPboard = @"Apple CFPasteboard general";
NSString *const NSFindPboard = @"Apple CFPasteboard find";
NSString *const NSFontPboard = @"Apple CFPasteboard font";
NSString *const NSRulerPboard = @"Apple CFPasteboard ruler";
NSString *const NSPICTPboardType = @"Apple PICT pasteboard type";
NSString *const NSTIFFPboardType = @"NeXT TIFF v4.0 pasteboard type";
NSString *const NSURLPboardType = @"Apple URL pasteboard type";

NSPasteboardType const NSPasteboardTypeString = @"public.utf8-plain-text";
NSPasteboardType const NSPasteboardTypePNG = @"public.png";
NSPasteboardType const NSPasteboardTypeTIFF = @"public.tiff";
NSPasteboardType const NSPasteboardTypeFileURL = @"public.file-url";
NSPasteboardType const NSPasteboardTypeURL = @"public.url";
NSPasteboardType const NSPasteboardTypeRTF = @"public.rtf";
NSPasteboardType const NSPasteboardTypeRTFD = @"com.apple.flat-rtfd";
NSPasteboardType const NSPasteboardTypeHTML = @"public.html";
NSPasteboardType const NSPasteboardTypePDF = @"com.adobe.pdf";
NSPasteboardType const NSPasteboardTypeColor = @"com.apple.cocoa.pasteboard.color";
NSPasteboardType const NSPasteboardTypeFont = @"com.apple.cocoa.pasteboard.character-formatting";
NSPasteboardType const NSPasteboardTypeRuler = @"com.apple.cocoa.pasteboard.paragraph-formatting";
NSPasteboardType const NSPasteboardTypeSound = @"com.apple.cocoa.pasteboard.sound";
NSPasteboardType const NSPasteboardTypeTabularText = @"public.utf8-tab-separated-values-text";
NSPasteboardType const NSPasteboardTypeMultipleTextSelection = @"com.apple.cocoa.pasteboard.multiple-text-selection";
NSPasteboardType const NSPasteboardTypeFindPanelSearchOptions = @"com.apple.cocoa.pasteboard.find-panel-search-options";
NSPasteboardName const NSPasteboardNameGeneral = @"Apple CFPasteboard general";
NSPasteboardName const NSPasteboardNameFind = @"Apple CFPasteboard find";
NSPasteboardName const NSPasteboardNameFont = @"Apple CFPasteboard font";
NSPasteboardName const NSPasteboardNameRuler = @"Apple CFPasteboard ruler";
NSPasteboardName const NSPasteboardNameDrag = @"Apple CFPasteboard drag";

/* An owner given with declared types, which the pasteboard does not keep. */
@interface BNPasteboardOwner : NSObject {
  @public
    __weak id owner;
}
@end
@implementation BNPasteboardOwner
@end

@implementation NSPasteboardItem {
  @public
    NSMutableDictionary<NSPasteboardType, id> *_values;
    NSMutableArray<NSPasteboardType> *_order;
    NSMutableDictionary<NSPasteboardType, id> *_promises; /* a data provider or an owner */
    NSMutableArray *_givers;                              /* every one there has been */
    __weak NSPasteboard *_board;
}
- (instancetype)init {
    if ((self = [super init])) {
        _values = [NSMutableDictionary dictionary];
        _order = [NSMutableArray array];
        _promises = [NSMutableDictionary dictionary];
        _givers = [NSMutableArray array];
    }
    return self;
}
- (NSArray<NSPasteboardType> *)types { return [_order copy]; }
- (NSPasteboardType)availableTypeFromArray:(NSArray<NSPasteboardType> *)types {
    for (NSPasteboardType t in types) if ([_order containsObject:t]) return t;
    return nil;
}
- (BOOL)_set:(id)v type:(NSPasteboardType)t {
    if (!v || !t) return NO;
    if (![_order containsObject:t]) [_order addObject:t];
    [_promises removeObjectForKey:t];
    _values[t] = v;
    return YES;
}
- (void)_promise:(NSArray<NSPasteboardType> *)types from:(id)giver {
    for (NSPasteboardType t in types) {
        if (![_order containsObject:t]) [_order addObject:t];
        if (giver && !_values[t]) _promises[t] = giver;
    }
    if (giver && [_givers indexOfObjectIdenticalTo:giver] == NSNotFound) [_givers addObject:giver];
}
- (BOOL)setDataProvider:(id<NSPasteboardItemDataProvider>)provider forTypes:(NSArray<NSPasteboardType> *)types {
    if (![provider respondsToSelector:@selector(pasteboard:item:provideDataForType:)]) return NO;
    [self _promise:types from:provider];
    return YES;
}
/* What is there for a type, asked for now if it was only promised. */
- (id)_value:(NSPasteboardType)type {
    id giver = type ? _promises[type] : nil;
    if (giver) {
        [_promises removeObjectForKey:type];
        NSPasteboard *board = _board;
        if (![giver isKindOfClass:[BNPasteboardOwner class]]) {
            [giver pasteboard:board item:self provideDataForType:type];
        } else {
            id owner = ((BNPasteboardOwner *)giver)->owner;
            if ([owner respondsToSelector:@selector(pasteboard:provideDataForType:)]) [owner pasteboard:board provideDataForType:type];
        }
    }
    return type ? _values[type] : nil;
}
/* The pasteboard has other contents now. */
- (void)_leave:(NSPasteboard *)board told:(NSMutableArray *)told {
    _board = nil;
    for (id giver in _givers) {
        id to = [giver isKindOfClass:[BNPasteboardOwner class]] ? ((BNPasteboardOwner *)giver)->owner : giver;
        if (!to || [told indexOfObjectIdenticalTo:to] != NSNotFound) continue;
        [told addObject:to];
        if (to != giver) {
            if ([to respondsToSelector:@selector(pasteboardChangedOwner:)]) [to pasteboardChangedOwner:board];
        } else if ([to respondsToSelector:@selector(pasteboardFinishedWithDataProvider:)]) {
            [to pasteboardFinishedWithDataProvider:board];
        }
    }
}
- (BOOL)setData:(NSData *)data forType:(NSPasteboardType)type { return [self _set:[data copy] type:type]; }
- (BOOL)setString:(NSString *)string forType:(NSPasteboardType)type { return [self _set:[string copy] type:type]; }
- (BOOL)setPropertyList:(id)plist forType:(NSPasteboardType)type { return [self _set:plist type:type]; }
- (NSData *)dataForType:(NSPasteboardType)type {
    id v = [self _value:type];
    if ([v isKindOfClass:[NSData class]]) return v;
    if ([v isKindOfClass:[NSString class]]) return [(NSString *)v dataUsingEncoding:NSUTF8StringEncoding];
    return v ? [NSPropertyListSerialization dataWithPropertyList:v format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL] : nil;
}
- (NSString *)stringForType:(NSPasteboardType)type {
    id v = [self _value:type];
    if ([v isKindOfClass:[NSString class]]) return v;
    if ([v isKindOfClass:[NSData class]]) return [[NSString alloc] initWithData:v encoding:NSUTF8StringEncoding];
    return nil;
}
- (id)propertyListForType:(NSPasteboardType)type { return [self _value:type]; }
- (NSArray<NSPasteboardType> *)writableTypesForPasteboard:(NSPasteboard *)pasteboard { return self.types; }
- (id)pasteboardPropertyListForType:(NSPasteboardType)type { return [self _value:type]; }
+ (NSArray<NSPasteboardType> *)readableTypesForPasteboard:(NSPasteboard *)pasteboard { return @[]; }
@end

static NSMutableDictionary<NSPasteboardName, NSPasteboard *> *boards;

@implementation NSPasteboard {
    NSString *_name;
    NSMutableArray<NSPasteboardItem *> *_items;
    NSInteger _changeCount;
}
+ (NSPasteboard *)pasteboardWithName:(NSPasteboardName)name {
    @synchronized(self) {
        if (!boards) boards = [NSMutableDictionary dictionary];
        NSPasteboard *pb = boards[name];
        if (!pb) {
            pb = [NSPasteboard new];
            pb->_name = [name copy];
            pb->_items = [NSMutableArray array];
            boards[name] = pb;
        }
        return pb;
    }
}
+ (NSPasteboard *)generalPasteboard { return [self pasteboardWithName:NSPasteboardNameGeneral]; }
+ (NSPasteboard *)pasteboardWithUniqueName { return [self pasteboardWithName:[NSUUID UUID].UUIDString]; }
- (NSPasteboardName)name { return _name; }
- (NSInteger)changeCount { return _changeCount; }
- (void)releaseGlobally {
    @synchronized([NSPasteboard class]) { [boards removeObjectForKey:_name]; }
}
- (BOOL)_isGeneral { return [_name isEqualToString:NSPasteboardNameGeneral]; }
/* The host's clipboard file, for the general pasteboard's text. */
- (NSString *)_clipboardPath {
    const char *p = getenv("BITTEN_CLIPBOARD");
    return [self _isGeneral] && p && *p ? @(p) : nil;
}
- (void)_syncOut {
    NSString *path = [self _clipboardPath];
    /* Promised text is wanted by the host now, but not before the program is
     * done with what it is doing. */
    NSPasteboardItem *first = _items.firstObject;
    if (path && first && first->_promises[NSPasteboardTypeString]) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self->_items.firstObject == first && [first _value:NSPasteboardTypeString]) [self _syncOut];
        });
        return;
    }
    NSString *text = [_items.firstObject stringForType:NSPasteboardTypeString];
    if (path && text) [text writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL];
}
- (void)_syncIn {
    NSString *path = [self _clipboardPath];
    if (!path) return;
    NSString *text = [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
    if (!text || [text isEqualToString:[_items.firstObject stringForType:NSPasteboardTypeString]]) return;
    NSPasteboardItem *item = [NSPasteboardItem new];
    [item setString:text forType:NSPasteboardTypeString];
    [self clearContents];
    [self _add:item];
}
- (NSInteger)clearContents {
    NSArray<NSPasteboardItem *> *old = _items;
    _items = [NSMutableArray array];
    _changeCount++;
    NSMutableArray *told = [NSMutableArray array];
    for (NSPasteboardItem *item in old) [item _leave:self told:told];
    return _changeCount;
}
- (void)_add:(NSPasteboardItem *)item {
    item->_board = self;
    [_items addObject:item];
}
- (NSInteger)declareTypes:(NSArray<NSPasteboardType> *)types owner:(id)owner {
    [self clearContents];
    return [self addTypes:types owner:owner];
}
- (NSInteger)addTypes:(NSArray<NSPasteboardType> *)types owner:(id)owner {
    BNPasteboardOwner *kept = nil;
    if (owner) {
        kept = [BNPasteboardOwner new];
        kept->owner = owner;
    }
    [[self _first] _promise:types from:kept];
    if (owner) [self _syncOut];
    return _changeCount;
}
- (NSPasteboardItem *)_first {
    if (!_items.count) [self _add:[NSPasteboardItem new]];
    return _items[0];
}
- (BOOL)writeObjects:(NSArray<id<NSPasteboardWriting>> *)objects {
    for (id o in objects) {
        if ([o isKindOfClass:[NSPasteboardItem class]]) {
            [self _add:o];
            continue;
        }
        NSPasteboardItem *item = [NSPasteboardItem new];
        if ([o isKindOfClass:[NSString class]]) {
            [item setString:o forType:NSPasteboardTypeString];
        } else if ([o isKindOfClass:[NSURL class]]) {
            NSURL *u = o;
            [item setString:u.absoluteString forType:u.isFileURL ? NSPasteboardTypeFileURL : NSPasteboardTypeURL];
            [item setString:u.absoluteString forType:NSPasteboardTypeString];
        } else if ([o respondsToSelector:@selector(writableTypesForPasteboard:)]) {
            for (NSPasteboardType t in [o writableTypesForPasteboard:self]) {
                id v = [o pasteboardPropertyListForType:t];
                if (v) [item setPropertyList:v forType:t];
            }
        }
        [self _add:item];
    }
    [self _syncOut];
    return YES;
}
/* An item as an object of a class that says which types it is made from. */
static id read_as(NSPasteboardItem *item, Class c, NSPasteboard *board, NSDictionary *options) {
    if (c == [NSPasteboardItem class]) return item;
    if (![c respondsToSelector:@selector(readableTypesForPasteboard:)] ||
        ![c instancesRespondToSelector:@selector(initWithPasteboardPropertyList:ofType:)]) return nil;
    BOOL url = [c isSubclassOfClass:[NSURL class]];
    for (NSPasteboardType t in [c readableTypesForPasteboard:board]) {
        if (![item availableTypeFromArray:@[t]]) continue;
        if (url && [options[NSPasteboardURLReadingFileURLsOnlyKey] boolValue] && ![t isEqualToString:NSPasteboardTypeFileURL]) continue;
        NSPasteboardReadingOptions how = [c respondsToSelector:@selector(readingOptionsForType:pasteboard:)]
                                             ? [c readingOptionsForType:t pasteboard:board] : NSPasteboardReadingAsData;
        id v = how & NSPasteboardReadingAsString ? [item stringForType:t]
             : how & NSPasteboardReadingAsPropertyList ? [item propertyListForType:t] : [item dataForType:t];
        if (!v) continue;
        id made = how & NSPasteboardReadingAsKeyedArchive ? [NSKeyedUnarchiver unarchiveObjectWithData:v]
                                                          : [[c alloc] initWithPasteboardPropertyList:v ofType:t];
        if (![made isKindOfClass:c]) continue;
        NSArray<NSString *> *kinds = url ? options[NSPasteboardURLReadingContentsConformToTypesKey] : nil;
        if (kinds) {
            UTType *type = [UTType typeWithFilenameExtension:[made pathExtension]];
            BOOL fits = NO;
            for (NSString *k in kinds) {
                UTType *wanted = [UTType typeWithIdentifier:k];
                if (wanted && [type conformsToType:wanted]) fits = YES;
            }
            if (!fits) continue;
        }
        return made;
    }
    return nil;
}
- (NSArray *)readObjectsForClasses:(NSArray<Class> *)classes options:(NSDictionary *)options {
    [self _syncIn];
    NSMutableArray *out = [NSMutableArray array];
    for (NSPasteboardItem *item in [_items copy]) {
        for (Class c in classes) {
            id v = read_as(item, c, self, options);
            if (v) {
                [out addObject:v];
                break;
            }
        }
    }
    return out;
}
- (NSArray<NSPasteboardItem *> *)pasteboardItems {
    [self _syncIn];
    return [_items copy];
}
- (BOOL)canReadItemWithDataConformingToTypes:(NSArray<NSString *> *)types {
    [self _syncIn];
    for (NSPasteboardItem *i in _items) if ([i availableTypeFromArray:types]) return YES;
    return NO;
}
- (BOOL)canReadObjectForClasses:(NSArray<Class> *)classes options:(NSDictionary *)options {
    return [self readObjectsForClasses:classes options:options].count > 0;
}
- (NSArray<NSPasteboardType> *)types {
    [self _syncIn];
    return _items.count ? _items[0].types : @[];
}
- (NSPasteboardType)availableTypeFromArray:(NSArray<NSPasteboardType> *)types {
    [self _syncIn];
    return [_items.firstObject availableTypeFromArray:types];
}
- (BOOL)setData:(NSData *)data forType:(NSPasteboardType)type {
    BOOL ok = [[self _first] setData:data forType:type];
    return ok;
}
- (BOOL)setPropertyList:(id)plist forType:(NSPasteboardType)type {
    BOOL ok = [[self _first] setPropertyList:plist forType:type];
    return ok;
}
- (BOOL)setString:(NSString *)string forType:(NSPasteboardType)type {
    BOOL ok = [[self _first] setString:string forType:type];
    [self _syncOut];
    return ok;
}
- (NSData *)dataForType:(NSPasteboardType)type {
    [self _syncIn];
    return [_items.firstObject dataForType:type];
}
- (id)propertyListForType:(NSPasteboardType)type {
    [self _syncIn];
    return [_items.firstObject propertyListForType:type];
}
- (NSString *)stringForType:(NSPasteboardType)type {
    [self _syncIn];
    return [_items.firstObject stringForType:type];
}
- (NSUInteger)indexOfPasteboardItem:(NSPasteboardItem *)item { return [self.pasteboardItems indexOfObjectIdenticalTo:item]; }
- (NSInteger)prepareForNewContentsWithOptions:(NSUInteger)options { return [self clearContents]; }
- (BOOL)writeFileContents:(NSString *)path {
    NSData *data = [NSData dataWithContentsOfFile:path];
    return data && [self setData:data forType:@"NXFileContentsPboardType"];
}
- (NSString *)readFileContentsType:(NSPasteboardType)type toFile:(NSString *)path {
    NSData *data = [self dataForType:type ?: @"NXFileContentsPboardType"];
    return [data writeToFile:path atomically:YES] ? path : nil;
}
@end

/* ---- the types from before uniform type identifiers ---- */
NSString *const NSRTFPboardType = @"NeXT Rich Text Format v1.0 pasteboard type";
NSString *const NSRTFDPboardType = @"NeXT RTFD pasteboard type";
NSString *const NSHTMLPboardType = @"Apple HTML pasteboard type";
NSString *const NSPDFPboardType = @"Apple PDF pasteboard type";
NSString *const NSPostScriptPboardType = @"NeXT Encapsulated PostScript v1.2 pasteboard type";
NSString *const NSTabularTextPboardType = @"NeXT tabular text pasteboard type";
NSString *const NSFontPboardType = @"NeXT font pasteboard type";
NSString *const NSRulerPboardType = @"NeXT ruler pasteboard type";
NSString *const NSColorPboardType = @"NeXT NSColor pasteboard type";
NSString *const NSVCardPboardType = @"Apple VCard pasteboard type";
NSString *const NSFilesPromisePboardType = @"Apple files promise pasteboard type";
NSString *const NSInkTextPboardType = @"NSInkTextPboardType";
NSString *const NSMultipleTextSelectionPboardType = @"NSMultipleTextSelectionPboardType";

