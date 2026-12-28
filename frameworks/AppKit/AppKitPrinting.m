/* Printing: no printers are set up, so an operation runs nothing. */
#import <AppKit/AppKit.h>
#import <objc/message.h>

@interface NSPrintInfo : NSObject <NSCopying>
+ (NSPrintInfo *)sharedPrintInfo;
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
