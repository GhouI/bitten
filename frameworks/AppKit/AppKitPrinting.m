/* Printing: no printers are set up, so an operation runs nothing. */
#import <AppKit/AppKit.h>
#import <objc/message.h>

NSString *const NSPrintSelectionOnly = @"NSPrintSelectionOnly";
NSString *const NSPrintAllPages = @"NSPrintAllPages";
NSString *const NSPrintCopies = @"NSCopies";
NSString *const NSPrintFirstPage = @"NSFirstPage";
NSString *const NSPrintLastPage = @"NSLastPage";
NSString *const NSPrintMustCollate = @"NSMustCollate";
NSString *const NSPrintOrientation = @"NSOrientation";
NSString *const NSPrintSavePath = @"NSSavePath";
NSString *const NSPrintScalingFactor = @"NSScalingFactor";
/* Settings live in the dictionary; there are no printers, so both panels
 * answer "cancelled". */
NSString *const NSPrintJobDisposition = @"NSPrintJobDisposition";
NSString *const NSPrintJobSavingURL = @"NSPrintJobSavingURL";
NSString *const NSPrintSpoolJob = @"NSPrintSpoolJob";
NSString *const NSPrintSaveJob = @"NSPrintSaveJob";
NSString *const NSPrintPreviewJob = @"NSPrintPreviewJob";
NSString *const NSPrintCancelJob = @"NSPrintCancelJob";
@interface NSPrintInfo : NSObject <NSCopying>
+ (NSPrintInfo *)sharedPrintInfo;
@property NSSize paperSize;
@property (copy) NSString *paperName, *jobDisposition;
@property NSInteger orientation;
@property CGFloat scalingFactor, leftMargin, rightMargin, topMargin, bottomMargin;
@property (getter=isHorizontallyCentered) BOOL horizontallyCentered;
@property (getter=isVerticallyCentered) BOOL verticallyCentered;
@property NSUInteger horizontalPagination, verticalPagination;
@property (strong) id printer;
@end

@interface NSPrinter : NSObject
@end
@implementation NSPrinter
+ (NSArray *)printerNames { return @[]; }
+ (NSArray *)printerTypes { return @[]; }
+ (NSPrinter *)printerWithName:(NSString *)name { return nil; }
+ (NSPrinter *)printerWithType:(NSString *)type { return nil; }
@end

@interface NSPrintOperation : NSObject
@property (copy) NSPrintInfo *printInfo;
@property (copy) NSString *jobTitle;
@property BOOL showsPrintPanel, showsProgressPanel, canSpawnSeparateThread;
@property (strong) id printPanel, PDFPanel;
@property (strong) NSView *accessoryView;
@property NSInteger pageOrder, preferredRenderingQuality;
@end
@implementation NSPrintOperation {
    NSView *_view;
}
static NSPrintOperation *current;
+ (NSPrintOperation *)currentOperation { return current; }
+ (void)setCurrentOperation:(NSPrintOperation *)operation { current = operation; }
+ (NSPrintOperation *)printOperationWithView:(NSView *)view { return [self printOperationWithView:view printInfo:[NSPrintInfo sharedPrintInfo]]; }
+ (NSPrintOperation *)printOperationWithView:(NSView *)view printInfo:(NSPrintInfo *)info {
    NSPrintOperation *operation = [self new];
    operation->_view = view;
    operation.printInfo = info;
    operation.showsPrintPanel = operation.showsProgressPanel = YES;
    return operation;
}
- (NSView *)view { return _view; }
- (NSGraphicsContext *)context { return nil; }
- (BOOL)isCopyingOperation { return NO; }
- (NSInteger)currentPage { return 0; }
- (NSRange)pageRange { return NSMakeRange(0, 0); }
- (void)setShowPanels:(BOOL)flag { _showsPrintPanel = _showsProgressPanel = flag; }
- (BOOL)showPanels { return _showsPrintPanel; }
- (NSGraphicsContext *)createContext { return nil; }
- (void)destroyContext {}
- (BOOL)deliverResult { return NO; }
- (void)cleanUpOperation { if (current == self) current = nil; }
- (BOOL)runOperation { return NO; }
- (void)runOperationModalForWindow:(NSWindow *)window delegate:(id)delegate didRunSelector:(SEL)ran contextInfo:(void *)info {
    if (delegate && ran)
        dispatch_async(dispatch_get_main_queue(), ^{
            ((void (*)(id, SEL, id, BOOL, void *))objc_msgSend)(delegate, ran, self, NO, info);
        });
}
@end

@implementation NSView (BittenPrinting)
/* The hooks of a print operation. */
- (void)print:(id)sender {
    [((id (*)(id, SEL, id))objc_msgSend)(NSClassFromString(@"NSPrintOperation"), @selector(printOperationWithView:), self)
        performSelector:@selector(runOperation)];
}
- (void)writeEPSInsideRect:(NSRect)r toPasteboard:(NSPasteboard *)pasteboard {}
- (void)writePDFInsideRect:(NSRect)r toPasteboard:(NSPasteboard *)pasteboard {}
- (BOOL)knowsPageRange:(NSRange *)range { return NO; }
- (CGFloat)heightAdjustLimit { return 0.2; }
- (CGFloat)widthAdjustLimit { return 0.2; }
- (NSRect)rectForPage:(NSInteger)page { return NSZeroRect; }
- (NSPoint)locationOfPrintRect:(NSRect)r { return NSZeroPoint; }
- (void)beginDocument {}
- (void)endDocument {}
- (void)beginPageInRect:(NSRect)r atPlacement:(NSPoint)p {}
- (void)endPage {}
@end

extern int PMCreateSession(void **);

extern int PMCreatePageFormat(void **);

extern int PMCreatePrintSettings(void **);

@implementation NSPrintInfo {
    NSMutableDictionary *_dictionary;
    void *_session, *_format, *_settings;
}
static NSPrintInfo *shared_info;
+ (NSPrintInfo *)sharedPrintInfo { return shared_info ?: (shared_info = [NSPrintInfo new]); }
+ (void)setSharedPrintInfo:(NSPrintInfo *)info { shared_info = info; }
+ (id)defaultPrinter { return nil; }
- (BOOL)isSelectionOnly { return [_dictionary[NSPrintSelectionOnly] boolValue]; }
- (void)setSelectionOnly:(BOOL)flag { _dictionary[NSPrintSelectionOnly] = @(flag); }
- (instancetype)init { return [self initWithDictionary:@{}]; }
- (instancetype)initWithDictionary:(NSDictionary *)d {
    if ((self = [super init])) {
        _dictionary = [d mutableCopy] ?: [NSMutableDictionary dictionary];
        _paperSize = NSMakeSize(612, 792);
        _paperName = @"na-letter";
        _jobDisposition = NSPrintSpoolJob;
        _scalingFactor = 1;
        _leftMargin = _rightMargin = 72;
        _topMargin = _bottomMargin = 90;
        _horizontallyCentered = _verticallyCentered = YES;
    }
    return self;
}
- (id)copyWithZone:(NSZone *)zone {
    NSPrintInfo *c = [[NSPrintInfo alloc] initWithDictionary:_dictionary];
    c.paperSize = _paperSize;
    c.paperName = _paperName;
    c.jobDisposition = _jobDisposition;
    c.orientation = _orientation;
    c.scalingFactor = _scalingFactor;
    c.leftMargin = _leftMargin;
    c.rightMargin = _rightMargin;
    c.topMargin = _topMargin;
    c.bottomMargin = _bottomMargin;
    c.horizontallyCentered = _horizontallyCentered;
    c.verticallyCentered = _verticallyCentered;
    c.horizontalPagination = _horizontalPagination;
    c.verticalPagination = _verticalPagination;
    return c;
}
- (NSMutableDictionary *)dictionary { return _dictionary; }
- (NSMutableDictionary *)printSettings { return _dictionary; }
- (NSRect)imageablePageBounds { return NSMakeRect(18, 18, _paperSize.width - 36, _paperSize.height - 36); }
- (void)setUpPrintOperationDefaultValues {}
- (void *)PMPrintSession {
    if (!_session ) PMCreateSession(&_session);
    return _session;
}
- (void *)PMPageFormat {
    if (!_format ) PMCreatePageFormat(&_format);
    return _format;
}
- (void *)PMPrintSettings {
    if (!_settings ) PMCreatePrintSettings(&_settings);
    return _settings;
}
- (void)updateFromPMPageFormat {}
- (void)updateFromPMPrintSettings {}
- (void)dealloc {
    if (_session) CFRelease(_session);
    if (_format) CFRelease(_format);
    if (_settings) CFRelease(_settings);
}
@end

static void panel_ended(id panel, id delegate, SEL ended, void *info) {
    if (delegate && ended)
        dispatch_async(dispatch_get_main_queue(), ^{
            ((void (*)(id, SEL, id, NSInteger, void *))objc_msgSend)(delegate, ended, panel, NSModalResponseCancel, info);
        });
}

/* What an accessory's summary of its settings is made of. */
NSString *const NSPrintPanelAccessorySummaryItemNameKey = @"name";
NSString *const NSPrintPanelAccessorySummaryItemDescriptionKey = @"description";

@interface NSPrintPanel : NSObject
@property NSUInteger options;
@property (copy) NSString *helpAnchor, *jobStyleHint;
@end

@implementation NSPrintPanel {
    NSMutableArray *_accessories;
}
+ (NSPrintPanel *)printPanel { return [NSPrintPanel new]; }
- (NSArray *)accessoryControllers { return [_accessories copy] ?: @[]; }
- (void)addAccessoryController:(id)c { if (!_accessories) _accessories = [NSMutableArray array]; [_accessories addObject:c]; }
- (void)removeAccessoryController:(id)c { [_accessories removeObject:c]; }
- (NSInteger)runModal { return NSModalResponseCancel; }
- (NSInteger)runModalWithPrintInfo:(NSPrintInfo *)info { return NSModalResponseCancel; }
- (void)beginSheetWithPrintInfo:(NSPrintInfo *)info modalForWindow:(NSWindow *)window delegate:(id)delegate
                 didEndSelector:(SEL)ended contextInfo:(void *)context { panel_ended(self, delegate, ended, context); }
@end

@interface NSPageLayout : NSObject
@end

@implementation NSPageLayout
+ (NSPageLayout *)pageLayout { return [NSPageLayout new]; }
- (NSInteger)runModal { return NSModalResponseCancel; }
- (NSInteger)runModalWithPrintInfo:(NSPrintInfo *)info { return NSModalResponseCancel; }
- (void)beginSheetWithPrintInfo:(NSPrintInfo *)info modalForWindow:(NSWindow *)window delegate:(id)delegate
                 didEndSelector:(SEL)ended contextInfo:(void *)context { panel_ended(self, delegate, ended, context); }
@end
